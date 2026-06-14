import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' hide ScreenSelectDialog;

import '../services/matrix_service.dart';
import '../services/session_service.dart';
import '../services/soundboard_service.dart';
import '../services/voice_sound_service.dart';
import '../utils/ffmpeg_bin.dart';
import '../utils/noise_gate_processor.dart';
import '../utils/voice_participants.dart';
import '../widgets/screen_picker_dialog.dart';

/// Represents a remote screen share that we know about but may not be subscribed to
class RemoteScreenShare {
  final RemoteParticipant participant;
  final RemoteTrackPublication publication;

  RemoteScreenShare({required this.participant, required this.publication});

  String get label => '${participant.identity.split('_').first}\'s screen';

  bool get isSubscribed => publication.subscribed;

  VideoTrack? get track => isSubscribed && publication.track is VideoTrack
      ? publication.track as VideoTrack
      : null;
}

class VoiceController extends ChangeNotifier {
  Room? _liveKitRoom;
  String? _currentMatrixRoomId;

  String? get currentMatrixRoomId => _currentMatrixRoomId;
  bool _leavingVoice = false;
  EventsListener<RoomEvent>? _listener;
  bool _disposed = false;
  bool _deafened = false;
  bool _sharingScreen = false;
  bool _cameraEnabled = false;

  // Participant identities whose screen share the local user has explicitly
  // chosen to watch — the single source of truth. The reconciler
  // ([_reconcileScreenSubscriptions]) walks current screen-share publications
  // and (un)subscribes to match this set, serialized via [_screenReconcile]
  // so user clicks and incoming track events can't race each other.
  final Set<String> _watchedScreenParticipantIds = {};
  Future<void> _screenReconcile = Future.value();
  bool _screenReconcilePending = false;

  // Per-screen-share audio volume (0.0-1.0) and mute state, keyed by
  // participant identity so they persist across resubscribes.
  final Map<String, double> _screenShareVolumes = {};
  final Map<String, bool> _screenShareMuted = {};

  // Per-user audio volume (0.0-1.0) and locally-applied mute, keyed by Matrix
  // mxid so they persist across reconnects (LK identity hashes can rotate).
  final Map<String, double> _userVolumes = {};
  final Map<String, bool> _userMutedByMe = {};

  // mxid → RemoteParticipant memo. findLkParticipantForUser hashes SHA-256
  // over every active membership, so calling it per slider tick visibly jitters
  // the volume drag. Cleared on ParticipantConnected/Disconnected so a rejoin
  // (which can rotate identity hashes) forces a fresh resolve. Negative
  // results aren't cached — late-arriving MSC3401 state can resolve them.
  final Map<String, RemoteParticipant> _lkParticipantByMxid = {};

  bool _noiseCancellationEnabled = false;
  bool _soundboardMuted = false;
  double _noiseGateSlider = 0.4;
  bool _manuallyMuted = false;
  NoiseGateProcessor? _noiseGateProcessor;

  Timer? _pingTimer;
  int? _pingMs;
  bool _evaluatingPing = false;

  // Refreshes our MSC3401 call.member state event so `expires_ts` stays in
  // the future for remote readers. Without this, our membership expires
  // (_callMemberTtl) after join and we silently vanish from every other
  // client's sidebar.
  Timer? _callMemberRefreshTimer;
  static const Duration _callMemberTtl = Duration(hours: 1);
  static const Duration _callMemberRefreshInterval = Duration(minutes: 10);

  // Mic test state
  bool _testing = false;
  rtc.RTCPeerConnection? _statsPc1;
  rtc.RTCPeerConnection? _statsPc2;
  rtc.MediaStream? _statsStream;
  rtc.RTCPeerConnection? _testPc1;
  rtc.RTCPeerConnection? _testPc2;
  rtc.MediaStream? _testStream;
  rtc.MediaStreamTrack? _realMicTrack;
  bool _testGateReconnecting = false;
  Timer? _testTimer;
  double _testPrevEnergy = 0;
  double _testPrevDuration = 0;
  bool _evaluatingTestLevel = false;
  // Mic test gate state (independent from NoiseGateProcessor)
  bool _testGateOpen = true;
  double _testAudioLevel = 0.0;
  DateTime? _testLastAboveThreshold;
  static const _speakingHoldDuration = Duration(milliseconds: 300);

  Map<String, dynamic> get _audioConstraints => buildAudioConstraints(
        noiseSuppression: _noiseCancellationEnabled,
        deviceId: selectedAudioInputId,
      );

  static const _emptyIceServers = {'iceServers': <Map<String, dynamic>>[]};

  /// Create a fully connected loopback pair. Received audio is silenced
  /// if [silenceReceiver] is true (stats-only loopback).
  static Future<(rtc.RTCPeerConnection, rtc.RTCPeerConnection)> _createLoopback(
    rtc.MediaStreamTrack track,
    rtc.MediaStream stream, {
    bool silenceReceiver = false,
  }) async {
    final pc1 = await rtc.createPeerConnection(_emptyIceServers);
    final pc2 = await rtc.createPeerConnection(_emptyIceServers);
    await pc1.addTrack(track, stream);
    if (silenceReceiver) {
      pc2.onTrack = (event) { event.track.enabled = false; };
    }
    pc1.onIceCandidate = (c) { if (c.candidate != null) pc2.addCandidate(c); };
    pc2.onIceCandidate = (c) { if (c.candidate != null) pc1.addCandidate(c); };
    final offer = await pc1.createOffer();
    await pc1.setLocalDescription(offer);
    await pc2.setRemoteDescription(offer);
    final answer = await pc2.createAnswer();
    await pc2.setLocalDescription(answer);
    await pc1.setRemoteDescription(answer);
    return (pc1, pc2);
  }

  /// Close PCs and stop/dispose a stream.
  static Future<void> _cleanupLoopback(
    rtc.RTCPeerConnection? pc1,
    rtc.RTCPeerConnection? pc2,
    rtc.MediaStream? stream,
  ) async {
    await pc2?.close();
    await pc1?.close();
    for (final track in stream?.getAudioTracks() ?? <rtc.MediaStreamTrack>[]) {
      await track.stop();
    }
    await stream?.dispose();
  }

  String? selectedAudioInputId;
  String? selectedAudioOutputId;
  String? selectedVideoInputId;

  bool get noiseCancellationEnabled => _noiseCancellationEnabled;

  bool get isSoundboardMuted => _soundboardMuted;

  double get noiseGateSlider => _noiseGateSlider;

  bool get isGateOpen =>
      _testing ? _testGateOpen : (_noiseGateProcessor?.isGateOpen ?? true);

  double get currentAudioLevel =>
      _testing ? _testAudioLevel : (_noiseGateProcessor?.currentLevel ?? 0.0);

  bool get isTesting => _testing;

  bool get isDeafened => _deafened;

  bool get isSharingScreen => _sharingScreen;

  bool get isCameraEnabled => _cameraEnabled;

  bool get isConnected =>
      _liveKitRoom?.connectionState == ConnectionState.connected;

  int? get pingMs => _pingMs;

  bool get isMuted => _manuallyMuted;

  List<RemoteParticipant> get participants {
    final room = _liveKitRoom;
    if (room == null) return const [];
    return UnmodifiableListView(room.remoteParticipants.values);
  }

  VideoTrack? _findLocalVideoBySource(
    TrackSource source, {
    bool excludeMuted = false,
  }) {
    final pubs = _liveKitRoom?.localParticipant?.videoTrackPublications;
    if (pubs == null) return null;
    for (final pub in pubs) {
      if (pub.source != source) continue;
      if (excludeMuted && pub.muted) continue;
      final track = pub.track;
      return (track is VideoTrack) ? track : null;
    }
    return null;
  }

  VideoTrack? get localScreenTrack =>
      _findLocalVideoBySource(TrackSource.screenShareVideo);

  VideoTrack? get localCameraTrack {
    if (!_cameraEnabled) return null;
    return _findLocalVideoBySource(TrackSource.camera, excludeMuted: true);
  }

  /// All known remote screen shares (subscribed or not)
  List<RemoteScreenShare> get remoteScreenShares {
    final room = _liveKitRoom;
    if (room == null) return const [];

    final shares = <RemoteScreenShare>[];
    for (final participant in room.remoteParticipants.values) {
      for (final pub in participant.videoTrackPublications) {
        if (pub.source == TrackSource.screenShareVideo) {
          shares.add(
            RemoteScreenShare(participant: participant, publication: pub),
          );
        }
      }
    }
    return UnmodifiableListView(shares);
  }

  /// Only subscribed remote screen shares (have an actual VideoTrack)
  List<RemoteScreenShare> get subscribedScreenShares =>
      remoteScreenShares.where((s) => s.isSubscribed).toList();

  Future<void> initNoiseCancellationSettings() async {
    _noiseCancellationEnabled =
        await SessionService.instance.loadNoiseCancellationEnabled();
    _noiseGateSlider =
        await SessionService.instance.loadNoiseGateThreshold();
    _soundboardMuted = await SessionService.instance.loadSoundboardMuted();
    _userVolumes
      ..clear()
      ..addAll(await SessionService.instance.loadUserVolumes());
    _userMutedByMe
      ..clear()
      ..addAll(await SessionService.instance.loadUserMuted());
  }

  void setNoiseCancellationEnabled(bool enabled) {
    debugPrint('[NoiseGate] setNoiseCancellationEnabled($enabled) isConnected=$isConnected');
    _noiseCancellationEnabled = enabled;
    if (enabled && isConnected) {
      _attachNoiseGate();
    } else if (!enabled) {
      _detachNoiseGate();
    }
    notifyListeners();
  }

  Future<void> toggleSoundboardMute() async {
    _soundboardMuted = !_soundboardMuted;
    await SessionService.instance.saveSoundboardMuted(_soundboardMuted);
    if (_soundboardMuted) {
      // Cut any in-flight remote clips immediately — the user's intent is
      // "stop hearing soundboards now," not "stop the next one."
      await _disposeRemoteSoundPlayers();
    }
    if (!_disposed) notifyListeners();
  }

  void setNoiseGateThreshold(double sliderValue) {
    _noiseGateSlider = sliderValue;
    if (_noiseCancellationEnabled && isConnected) {
      _attachNoiseGate();
    }
    notifyListeners();
  }

  Future<void> _attachNoiseGate() async {
    debugPrint('[NoiseGate] _attachNoiseGate');
    await _detachNoiseGate();
    final room = _liveKitRoom;
    if (room == null) {
      debugPrint('[NoiseGate] _attachNoiseGate: room is null, aborting');
      return;
    }
    _noiseGateProcessor = NoiseGateProcessor(
      threshold: NoiseGateProcessor.sliderToRaw(_noiseGateSlider),
      audioConstraints: _audioConstraints,
      onStateChanged: () {
        if (!_disposed) notifyListeners();
      },
    );
    await _noiseGateProcessor!.attach(room);
    debugPrint('[NoiseGate] _attachNoiseGate: done');
  }

  Future<void> _detachNoiseGate() async {
    // Capture-and-nullify so concurrent callers (dispose + leaveVoice both
    // detach) don't double-detach the same processor.
    final processor = _noiseGateProcessor;
    if (processor == null) return;
    _noiseGateProcessor = null;
    debugPrint('[NoiseGate] _detachNoiseGate');
    await processor.detach();
  }

  Future<void> startMicTest() async {
    await stopMicTest();
    _testing = true;

    // Pause noise gate during test
    await _detachNoiseGate();

    // --- STATS LOOPBACK (always alive, never gated) ---
    _statsStream = await rtc.navigator.mediaDevices.getUserMedia({
      'audio': _audioConstraints,
      'video': false,
    });
    final (spc1, spc2) = await _createLoopback(
      _statsStream!.getAudioTracks().first,
      _statsStream!,
      silenceReceiver: true,
    );
    _statsPc1 = spc1;
    _statsPc2 = spc2;

    // --- PLAYBACK LOOPBACK (destroyed/recreated for gating) ---
    _testStream = await rtc.navigator.mediaDevices.getUserMedia({
      'audio': _audioConstraints,
      'video': false,
    });
    _realMicTrack = _testStream!.getAudioTracks().first;
    await _connectTestLoopback();

    _testLastAboveThreshold = null;
    _testGateOpen = true;
    _testPrevEnergy = 0;
    _testPrevDuration = 0;
    _testTimer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => _evaluateTestAudioLevel(),
    );

    if (!_disposed) notifyListeners();
  }

  /// Create fresh pc1+pc2 loopback so audio plays.
  /// The track/stream survive — only the PCs are recreated.
  Future<void> _connectTestLoopback() async {
    await _testPc1?.close();
    await _testPc2?.close();
    final (tpc1, tpc2) = await _createLoopback(_realMicTrack!, _testStream!);
    _testPc1 = tpc1;
    _testPc2 = tpc2;
  }

  /// Close both PCs so audio stops. Track/stream stay alive for stats
  /// to resume once we reconnect.
  Future<void> _disconnectTestLoopback() async {
    await _testPc2?.close();
    await _testPc1?.close();
    _testPc2 = null;
    _testPc1 = null;
  }

  Future<void> stopMicTest() async {
    if (!_testing) return;
    _testing = false;

    _testTimer?.cancel();
    _testTimer = null;

    await _cleanupLoopback(_statsPc1, _statsPc2, _statsStream);
    _statsPc1 = null;
    _statsPc2 = null;
    _statsStream = null;

    _realMicTrack = null;
    await _cleanupLoopback(_testPc1, _testPc2, _testStream);
    _testPc1 = null;
    _testPc2 = null;
    _testStream = null;

    _testGateReconnecting = false;
    _evaluatingTestLevel = false;
    _testAudioLevel = 0.0;
    _testGateOpen = true;

    // Resume noise gate if applicable
    if (_noiseCancellationEnabled && isConnected) {
      _attachNoiseGate();
    }

    if (!_disposed) notifyListeners();
  }

  Future<void> _evaluateTestAudioLevel() async {
    if (_evaluatingTestLevel) return;
    if (!_testing || _statsPc1 == null) return;

    _evaluatingTestLevel = true;
    try {
      // Stats from the dedicated stats PC — its track is NEVER disabled
      // and the loopback is NEVER destroyed, so levels always work.
      final stats = await _statsPc1!.getStats();
      final (rawLevel, newEnergy, newDuration) =
          NoiseGateProcessor.extractRawAudioLevel(stats, _testPrevEnergy, _testPrevDuration);
      _testPrevEnergy = newEnergy;
      _testPrevDuration = newDuration;
      final level = NoiseGateProcessor.linearToNormalized(rawLevel);

      // Only notify if level changed meaningfully
      final levelChanged = (level - _testAudioLevel).abs() > 0.005;
      _testAudioLevel = level;

      // Gate by destroying/recreating the receiver PC.
      // No track manipulation = no stats interference.
      if (_noiseCancellationEnabled && !_testGateReconnecting) {
        final testThreshold = NoiseGateProcessor.linearToNormalized(
            NoiseGateProcessor.sliderToRaw(_noiseGateSlider));
        if (level >= testThreshold) {
          _testLastAboveThreshold = DateTime.now();
          if (!_testGateOpen) {
            _testGateOpen = true;
            _testGateReconnecting = true;
            try {
              await _connectTestLoopback();
            } finally {
              _testGateReconnecting = false;
            }
          }
        } else {
          if (_testGateOpen && _testLastAboveThreshold != null) {
            final elapsed = DateTime.now().difference(_testLastAboveThreshold!);
            if (elapsed > _speakingHoldDuration) {
              _testGateOpen = false;
              await _disconnectTestLoopback();
            }
          } else if (_testGateOpen && _testLastAboveThreshold == null) {
            _testGateOpen = false;
            await _disconnectTestLoopback();
          }
        }
      }

      if (!_disposed && levelChanged) notifyListeners();
    } catch (e) {
      debugPrint('Test audio level error: $e');
    } finally {
      _evaluatingTestLevel = false;
    }
  }

  void _startPingMonitor() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      // Reentrancy guard — getStats() can occasionally take longer than the
      // tick interval, and overlapping evaluations would race on _pingMs.
      if (_evaluatingPing) return;
      final pubs = _liveKitRoom?.localParticipant?.audioTrackPublications;
      if (pubs == null || pubs.isEmpty) return;
      final track = pubs.first.track;
      if (track is! LocalAudioTrack) return;
      final sender = track.sender;
      if (sender == null) return;
      _evaluatingPing = true;
      try {
        final reports = await sender.getStats();
        // candidate-pair carries ICE-level RTT — most reliable across platforms;
        // the remote-inbound-rtp / outbound-rtp lookups are fallbacks.
        final rtt = _firstRtt(reports, 'candidate-pair', 'currentRoundTripTime') ??
            _firstRtt(reports, 'remote-inbound-rtp', 'roundTripTime') ??
            _firstRtt(reports, 'outbound-rtp', 'roundTripTime');
        debugPrint('[Ping] rtt=$rtt types=${reports.map((r) => r.type).toSet()}');
        if (rtt != null && !_disposed) {
          final newPing = (rtt * 1000).round();
          if (newPing != _pingMs) {
            _pingMs = newPing;
            notifyListeners();
          }
        }
      } catch (e) {
        debugPrint('[Ping] error: $e');
      } finally {
        _evaluatingPing = false;
      }
    });
  }

  void _stopPingMonitor() {
    _pingTimer?.cancel();
    _pingTimer = null;
    _pingMs = null;
  }

  Future<void> joinVoice(String url, String token, String roomId) async {
    await leaveVoice();
    _currentMatrixRoomId = roomId;

    _liveKitRoom = Room(
      roomOptions: RoomOptions(
        adaptiveStream: false,
        dynacast: false,
        defaultAudioCaptureOptions: AudioCaptureOptions(
          deviceId: selectedAudioInputId,
        ),
        defaultAudioOutputOptions: AudioOutputOptions(
          deviceId: selectedAudioOutputId,
        ),
        defaultVideoPublishOptions: VideoPublishOptions(),
        defaultScreenShareCaptureOptions: const ScreenShareCaptureOptions(
          maxFrameRate: 30,
        ),
      ),
    );

    _listener = _liveKitRoom!.createListener();
    _listener!
      ..on<TrackSubscribedEvent>((event) {
        if (_disposed) return;
        final pub = event.publication;
        if (pub.source == TrackSource.screenShareVideo ||
            pub.source == TrackSource.screenShareAudio) {
          // Hand off to the serialized reconciler — it decides keep vs drop
          // based on _watchedScreenParticipantIds, so this event can't race
          // a concurrent subscribeToScreen / unsubscribeFromScreen call.
          _enqueueScreenReconcile();
          notifyListeners();
          return;
        }
        if (event.track is RemoteAudioTrack) {
          final track = event.track as RemoteAudioTrack;
          // Always start() so the track becomes active (_active = true).
          // Then disable() if deafened — disable() requires _active to be
          // true, so it must run after start() completes.
          track.start().then((_) {
            if (_disposed) return;
            if (_deafened) {
              track.disable();
            } else {
              _applyUserAudioStateForLkParticipant(event.participant);
            }
          });
        }
        notifyListeners();
      })
      ..on<TrackUnsubscribedEvent>((event) {
        if (_disposed) return;
        if (event.track is RemoteAudioTrack) {
          (event.track as RemoteAudioTrack).stop();
        }
        notifyListeners();
      })
      ..on<ParticipantConnectedEvent>((_) {
        if (!_disposed) {
          _lkParticipantByMxid.clear();
          VoiceSoundService.instance.playJoin();
          notifyListeners();
        }
      })
      ..on<ParticipantDisconnectedEvent>((event) {
        if (_disposed) return;
        _lkParticipantByMxid.clear();
        VoiceSoundService.instance.playLeave();
        // Drop any watch intent + cached audio state for this identity so a
        // future reconnect with the same id doesn't auto-resubscribe with
        // stale volume/mute applied.
        _forgetScreenShareState(event.participant.identity);
        _enqueueScreenReconcile();
        notifyListeners();
      })
      ..on<TrackPublishedEvent>((_) {
        if (!_disposed) notifyListeners();
      })
      ..on<TrackUnpublishedEvent>((event) {
        if (_disposed) return;
        final pub = event.publication;
        if (pub.source == TrackSource.screenShareVideo ||
            pub.source == TrackSource.screenShareAudio) {
          // Presenter stopped sharing — clear intent so a fresh share from
          // them requires an explicit subscribe rather than auto-attaching.
          _forgetScreenShareState(event.participant.identity);
          _enqueueScreenReconcile();
        }
        notifyListeners();
      })
      ..on<ActiveSpeakersChangedEvent>((_) {
        if (!_disposed) notifyListeners();
      })
      ..on<TrackMutedEvent>((event) {
        if (_disposed) return;
        notifyListeners();
      })
      ..on<TrackUnmutedEvent>((event) {
        if (_disposed) return;
        notifyListeners();
      })
      ..on<RoomDisconnectedEvent>((event) {
        _currentMatrixRoomId = null;
        _liveKitRoom = null;
        _lkParticipantByMxid.clear();
        if (!_disposed) notifyListeners();
      });

    // Fix #2: Clean up listener and room on connect failure
    try {
      await _liveKitRoom!.connect(
        url,
        token,
        connectOptions: const ConnectOptions(autoSubscribe: true),
        fastConnectOptions: FastConnectOptions(
          microphone: TrackOption(enabled: true),
        ),
      );
    } catch (e) {
      await _listener?.dispose();
      _listener = null;
      _liveKitRoom?.dispose();
      _liveKitRoom = null;
      _currentMatrixRoomId = null;
      rethrow;
    }

    _startPingMonitor();
    await _publishCallMember(roomId, url, deafened: _deafened);
    _startCallMemberRefresh(roomId, url);
    VoiceSoundService.instance.playJoin();
    debugPrint('[NoiseGate] joinVoice: noiseCancellationEnabled=$_noiseCancellationEnabled connectionState=${_liveKitRoom?.connectionState}');
    if (_noiseCancellationEnabled) {
      await _attachNoiseGate();
    }
    _liveKitRoom!.registerByteStreamHandler(
      _soundboardTopic,
      _onSoundboardReceived,
    );
    if (!_disposed) notifyListeners();
  }

  /// Subscribe to a specific screen share (video + audio). Updates intent
  /// and returns when the serialized reconciler has applied it.
  Future<void> subscribeToScreen(RemoteScreenShare share) {
    _watchedScreenParticipantIds.add(share.participant.identity);
    return _enqueueScreenReconcile();
  }

  void _forgetScreenShareState(String identity) {
    _watchedScreenParticipantIds.remove(identity);
    _screenShareVolumes.remove(identity);
    _screenShareMuted.remove(identity);
  }

  Future<void> _enqueueScreenReconcile() {
    // Coalesce: if a reconcile is already queued behind the running one,
    // the pending one will observe the latest intent — no need to chain
    // another redundant pass for each event in a burst.
    if (_screenReconcilePending) return _screenReconcile;
    _screenReconcilePending = true;
    _screenReconcile = _screenReconcile.then((_) {
      _screenReconcilePending = false;
      return _reconcileScreenSubscriptions();
    }).catchError((Object e) {
      _screenReconcilePending = false;
      debugPrint('Screen reconcile error: $e');
    });
    return _screenReconcile;
  }

  /// Walk all remote participants' screen-share publications and (un)subscribe
  /// to match [_watchedScreenParticipantIds]. Idempotent.
  Future<void> _reconcileScreenSubscriptions() async {
    final room = _liveKitRoom;
    if (room == null || _disposed) return;
    for (final p in room.remoteParticipants.values) {
      final shouldWatch = _watchedScreenParticipantIds.contains(p.identity);
      for (final pub in p.videoTrackPublications) {
        if (pub.source != TrackSource.screenShareVideo) continue;
        if (shouldWatch && !pub.subscribed) {
          await pub.subscribe();
        } else if (!shouldWatch && pub.subscribed) {
          await pub.unsubscribe();
        }
      }
      RemoteAudioTrack? audio;
      for (final pub in p.audioTrackPublications) {
        if (pub.source != TrackSource.screenShareAudio) continue;
        if (shouldWatch && !pub.subscribed) {
          await pub.subscribe();
        } else if (!shouldWatch && pub.subscribed) {
          await pub.unsubscribe();
        }
        final track = pub.track;
        if (track is RemoteAudioTrack) audio = track;
      }
      if (shouldWatch && audio != null) {
        await audio.start();
        final id = p.identity;
        final vol = _screenShareVolumes[id];
        if (vol != null) {
          try {
            await rtc.Helper.setVolume(vol, audio.mediaStreamTrack);
          } catch (e) {
            debugPrint('Failed to apply screen share volume: $e');
          }
        }
        if (_screenShareMuted[id] == true) {
          await audio.disable();
        } else {
          await audio.enable();
        }
      }
    }
    if (!_disposed) notifyListeners();
  }

  RemoteAudioTrack? _screenShareAudioTrack(RemoteScreenShare share) {
    for (final pub in share.participant.audioTrackPublications) {
      if (pub.source == TrackSource.screenShareAudio) {
        final track = pub.track;
        if (track is RemoteAudioTrack) return track;
      }
    }
    return null;
  }

  double screenShareVolume(RemoteScreenShare share) =>
      _screenShareVolumes[share.participant.identity] ?? 1.0;

  bool isScreenShareMuted(RemoteScreenShare share) =>
      _screenShareMuted[share.participant.identity] ?? false;

  Future<void> setScreenShareVolume(
    RemoteScreenShare share,
    double volume,
  ) async {
    final clamped = volume.clamp(0.0, 1.0);
    final id = share.participant.identity;
    _screenShareVolumes[id] = clamped;
    final audio = _screenShareAudioTrack(share);
    if (audio != null && !(_screenShareMuted[id] ?? false)) {
      try {
        await rtc.Helper.setVolume(clamped, audio.mediaStreamTrack);
      } catch (e) {
        debugPrint('Failed to set screen share volume: $e');
      }
    }
    if (!_disposed) notifyListeners();
  }

  double userVolume(String mxid) => _userVolumes[mxid] ?? 1.0;

  bool isUserMutedByMe(String mxid) => _userMutedByMe[mxid] ?? false;

  List<RemoteAudioTrack> _userAudioTracks(RemoteParticipant p) {
    final tracks = <RemoteAudioTrack>[];
    for (final pub in p.audioTrackPublications) {
      if (pub.source == TrackSource.screenShareAudio) continue;
      final t = pub.track;
      if (t is RemoteAudioTrack) tracks.add(t);
    }
    return tracks;
  }

  Future<void> _applyUserAudioState(
    RemoteParticipant participant,
    String mxid,
  ) async {
    final muted = _userMutedByMe[mxid] ?? false;
    final vol = _userVolumes[mxid] ?? 1.0;
    await Future.wait(
      _userAudioTracks(participant).map((track) async {
        try {
          if (muted) {
            await track.disable();
          } else {
            await track.enable();
            await rtc.Helper.setVolume(vol, track.mediaStreamTrack);
          }
        } catch (e) {
          debugPrint('Failed to apply user audio state for $mxid: $e');
        }
      }),
    );
  }

  Future<void> _applyUserAudioStateForLkParticipant(
    RemoteParticipant participant,
  ) async {
    final roomId = _currentMatrixRoomId;
    if (roomId == null) return;
    final mxRoom = MatrixService.instance.client.getRoomById(roomId);
    if (mxRoom == null) return;
    final mxid = findUserIdForLkParticipant(mxRoom, participant.identity);
    if (mxid == null) return;
    if (!_userVolumes.containsKey(mxid) && !_userMutedByMe.containsKey(mxid)) {
      return;
    }
    await _applyUserAudioState(participant, mxid);
  }

  /// Memoised wrapper around [findLkParticipantForUser]. Hot paths like slider
  /// drag hit this per pointer move; the underlying lookup hashes SHA-256 over
  /// every active membership, which is what we want to avoid.
  RemoteParticipant? _lkParticipantForMxid(String mxid) {
    final cached = _lkParticipantByMxid[mxid];
    if (cached != null) return cached;
    final roomId = _currentMatrixRoomId;
    if (roomId == null) return null;
    final mxRoom = MatrixService.instance.client.getRoomById(roomId);
    if (mxRoom == null) return null;
    final lk = findLkParticipantForUser(mxRoom, mxid, participants);
    if (lk != null) _lkParticipantByMxid[mxid] = lk;
    return lk;
  }

  /// Apply volume live (no persistence). Use during slider drag.
  Future<void> setUserVolume(String mxid, double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    _userVolumes[mxid] = clamped;
    final lk = _lkParticipantForMxid(mxid);
    if (lk != null && !(_userMutedByMe[mxid] ?? false)) {
      await Future.wait(
        _userAudioTracks(lk).map((track) async {
          try {
            await rtc.Helper.setVolume(clamped, track.mediaStreamTrack);
          } catch (e) {
            debugPrint('Failed to set user volume: $e');
          }
        }),
      );
    }
    if (!_disposed) notifyListeners();
  }

  /// Persist current per-user volumes. Call on slider release. Returns false
  /// if the write failed so the caller can surface a warning — the in-memory
  /// volumes still apply for this session either way.
  Future<bool> commitUserVolumes() async {
    try {
      await SessionService.instance.saveUserVolumes(_userVolumes);
      return true;
    } catch (e) {
      debugPrint('Failed to save user volumes: $e');
      return false;
    }
  }

  Future<void> setUserMutedByMe(String mxid, bool muted) async {
    _userMutedByMe[mxid] = muted;
    await SessionService.instance.saveUserMuted(_userMutedByMe);
    final lk = _lkParticipantForMxid(mxid);
    if (lk != null) {
      await _applyUserAudioState(lk, mxid);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> toggleScreenShareMute(RemoteScreenShare share) async {
    final id = share.participant.identity;
    final newMuted = !(_screenShareMuted[id] ?? false);
    _screenShareMuted[id] = newMuted;
    final audio = _screenShareAudioTrack(share);
    if (audio != null) {
      if (newMuted) {
        await audio.disable();
      } else {
        await audio.enable();
      }
    }
    if (!_disposed) notifyListeners();
  }

  /// Unsubscribe from a specific screen share (video + audio). Updates intent
  /// and returns when the serialized reconciler has applied it.
  Future<void> unsubscribeFromScreen(RemoteScreenShare share) {
    _watchedScreenParticipantIds.remove(share.participant.identity);
    return _enqueueScreenReconcile();
  }

  // Fix #3: Capture local references before await to avoid race conditions
  Future<void> toggleMute() async {
    final lp = _liveKitRoom?.localParticipant;
    if (lp == null) return;
    final enabled = lp.isMicrophoneEnabled();
    _manuallyMuted = enabled; // If currently enabled, we're muting
    await lp.setMicrophoneEnabled(!enabled);
    if (!_disposed) notifyListeners();
  }

  Future<void> toggleDeafen() async {
    _deafened = !_deafened;
    final room = _liveKitRoom;
    if (room != null) {
      for (final participant in room.remoteParticipants.values) {
        for (final pub in participant.audioTrackPublications) {
          // Screen share audio is independent — the user still hears a watched
          // stream even while deafened.
          if (pub.source == TrackSource.screenShareAudio) continue;
          // disable()/enable() toggle mediaStreamTrack.enabled without
          // destroying the track.  stop()/start() are destructive on native
          // (stop() calls mediaStreamTrack.stop() which terminates the track
          // permanently) and cannot be used for reversible muting.
          if (_deafened) {
            pub.track?.disable();
          } else {
            pub.track?.enable();
          }
        }
      }
    }
    final lp = _liveKitRoom?.localParticipant;
    if (_deafened) {
      if (lp?.isMicrophoneEnabled() == true) {
        _manuallyMuted = true;
        await lp?.setMicrophoneEnabled(false);
      }
    } else {
      _manuallyMuted = false;
      await lp?.setMicrophoneEnabled(true);
    }
    await _republishCallMemberDeafen();
    if (!_disposed) notifyListeners();
  }

  Future<void> toggleCamera() async {
    final lp = _liveKitRoom?.localParticipant;
    if (lp == null) return;
    try {
      _cameraEnabled = !_cameraEnabled;
      await lp.setCameraEnabled(
        _cameraEnabled,
        cameraCaptureOptions: CameraCaptureOptions(
          deviceId: selectedVideoInputId,
        ),
      );
    } catch (e) {
      debugPrint('Camera toggle failed: $e');
      _cameraEnabled = false;
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> toggleScreenShare({
    required ScaffoldMessengerState messenger,
    required Future<ScreenShareSettings?> Function() showPicker,
  }) async {
    final lp = _liveKitRoom?.localParticipant;
    if (lp == null) return;
    try {
      if (_sharingScreen) {
        await lp.setScreenShareEnabled(false);
        _sharingScreen = false;
      } else {
        // Ask first — if user cancels, do nothing
        final settings = await showPicker();
        if (settings == null || _disposed || _liveKitRoom == null) return;

        final hasAudio = settings.audioSourceId != null;
        // audioSourceId: null=no audio, ''=system audio, 'X'=specific app
        final specificAppId = (settings.audioSourceId?.isNotEmpty ?? false)
            ? settings.audioSourceId
            : null;
        await lp.setScreenShareEnabled(
          true,
          captureScreenAudio: hasAudio,
          screenShareCaptureOptions: ScreenShareCaptureOptions(
            sourceId: settings.source.id,
            maxFrameRate: settings.fps,
            captureScreenAudio: hasAudio,
            audioSourceId: specificAppId,
          ),
        );
        _sharingScreen = true;
      }
    } catch (e) {
      debugPrint('Screen share failed: $e');
      _sharingScreen = false;
    }
    if (!_disposed) notifyListeners();
  }

  // Fix #1: Guard against double-cleanup when called from dispose
  bool isConnectedToRoom(String roomId) =>
      isConnected && _currentMatrixRoomId == roomId;

  Future<void> leaveVoice() async {
    if (_leavingVoice) return;
    _leavingVoice = true;
    _watchedScreenParticipantIds.clear();
    _lkParticipantByMxid.clear();
    _stopPingMonitor();
    try {
    if (isConnected) {
      VoiceSoundService.instance.playLeave();
    }
    await _detachNoiseGate();
    _manuallyMuted = false;

    if (_cameraEnabled && _liveKitRoom != null) {
      try {
        await _liveKitRoom!.localParticipant?.setCameraEnabled(false);
      } catch (e) {
        debugPrint('Failed to disable camera on leave: $e');
      }
      _cameraEnabled = false;
    }

    if (_sharingScreen && _liveKitRoom != null) {
      try {
        await _liveKitRoom!.localParticipant?.setScreenShareEnabled(false);
      } catch (e) {
        debugPrint('Failed to disable screen share on leave: $e');
      }
      _sharingScreen = false;
    }

    _callMemberRefreshTimer?.cancel();
    _callMemberRefreshTimer = null;

    try {
      _liveKitRoom?.unregisterByteStreamHandler(_soundboardTopic);
    } catch (_) {}
    await _disposeRemoteSoundPlayers();
    await _clearWavCache();
    _soundboardBuckets.clear();

    if (_currentMatrixRoomId != null) {
      await _clearCallMember(_currentMatrixRoomId!);
      _currentMatrixRoomId = null;
    }

    if (_liveKitRoom != null) {
      for (final participant in _liveKitRoom!.remoteParticipants.values) {
        for (final pub in participant.audioTrackPublications) {
          pub.track?.stop();
        }
      }
    }

    final room = _liveKitRoom;
    final listener = _listener;
    _liveKitRoom = null;
    _listener = null;

    await room?.disconnect();
    room?.dispose();
    await listener?.dispose();

    if (!_disposed) notifyListeners();
    } finally {
      _leavingVoice = false;
    }
  }

  // Fix #11: Validate userID/deviceID before force-unwrapping
  Future<void> _publishCallMember(
    String roomId,
    String livekitUrl, {
    required bool deafened,
  }) async {
    final client = MatrixService.instance.client;
    final userId = client.userID;
    final deviceId = client.deviceID;
    if (userId == null || deviceId == null) {
      debugPrint('Cannot publish call member: not logged in');
      return;
    }
    final expiresTs = DateTime.now().add(_callMemberTtl).millisecondsSinceEpoch;

    await client.setRoomStateWithKey(
      roomId,
      kCallMemberEventType,
      userId,
      {
        'memberships': [
          {
            'call_id': '',
            'scope': 'm.room',
            'application': 'm.call',
            'device_id': deviceId,
            'expires_ts': expiresTs,
            'foci_active': [
              {'type': 'livekit', 'livekit_service_url': livekitUrl},
            ],
            'io.havok.deafened': deafened,
          },
        ],
      },
    );
  }

  void _startCallMemberRefresh(String roomId, String livekitUrl) {
    _callMemberRefreshTimer?.cancel();
    _callMemberRefreshTimer =
        Timer.periodic(_callMemberRefreshInterval, (_) async {
      if (_disposed || _currentMatrixRoomId != roomId) return;
      try {
        await _publishCallMember(roomId, livekitUrl, deafened: _deafened);
      } catch (e) {
        debugPrint('Failed to refresh call member state: $e');
      }
    });
  }

  Future<void> _republishCallMemberDeafen() async {
    final roomId = _currentMatrixRoomId;
    final liveKit = MatrixService.instance.liveKit;
    if (roomId == null || liveKit == null) return;
    try {
      await _publishCallMember(
        roomId,
        liveKit.livekitServiceUrl.toString(),
        deafened: _deafened,
      );
    } catch (e) {
      debugPrint('Failed to republish call member deafen state: $e');
    }
  }

  Future<void> _clearCallMember(String roomId) async {
    final client = MatrixService.instance.client;
    final userId = client.userID;
    if (userId == null) return;
    try {
      await client.setRoomStateWithKey(
        roomId,
        kCallMemberEventType,
        userId,
        {'memberships': []},
      );
    } catch (e) {
      debugPrint('Failed to clear call member state: $e');
    }
  }

  // Soundboard ---------------------------------------------------------------
  //
  // Local user plays the clip through audioplayers. The same file is also
  // transmitted to every other Havok participant in the call via LiveKit's
  // byte-stream data channel under [_soundboardTopic]; receivers decode and
  // play through their own audioplayers instance. No WebRTC audio track is
  // involved, so the noise gate, mic mute, and per-user volume sliders do
  // not affect soundboard playback.

  static const String _soundboardTopic = 'havok.soundboard';
  // A trimmed 6s MP3 at ~q4 VBR is ~120KB. 2MB leaves ample headroom for
  // longer/legitimate edge cases while preventing a hostile sender from
  // filling the disk.
  static const int _maxSoundboardSizeBytes = 2 * 1024 * 1024;
  // Cap the transcode cache so a stream of unique clips can't fill /tmp.
  // 32 × ~1.2MB WAV ≈ 38MB headroom.
  static const int _wavCacheMaxEntries = 32;
  // Aggregate cap across all senders. Bounds AudioPlayer instances so a
  // burst from one or many peers can't OOM the audio subsystem. Pairs with
  // [_senderBucketCapacity] which bounds per-sender rate.
  static const int _maxConcurrentRemotePlayers = 8;
  // Token bucket per sender: capacity [_senderBucketCapacity] tokens, refill
  // 1 token every [_senderBucketRefill]. Allows a short burst then ~30
  // clips/min steady-state per peer.
  static const int _senderBucketCapacity = 2;
  static const Duration _senderBucketRefill = Duration(seconds: 2);

  final AudioPlayer _soundboardPlayer = AudioPlayer();
  final List<AudioPlayer> _remoteSoundPlayers = [];
  // Cache: SHA-256(mp3 bytes) → transcoded WAV file. LinkedHashMap preserves
  // insertion order so we can evict oldest entries.
  final LinkedHashMap<String, File> _wavCache = LinkedHashMap();
  final Random _rand = Random.secure();
  final Map<String, _SenderBucket> _soundboardBuckets = {};
  SoundboardEntry? _playingSound;

  SoundboardEntry? get playingSound => _playingSound;

  Future<void> playSound(SoundboardEntry entry) async {
    final path = await SoundboardService.instance.resolvePath(entry);
    _playingSound = entry;
    if (!_disposed) notifyListeners();

    unawaited(_playLocal(path));
    final lp = _liveKitRoom?.localParticipant;
    if (lp != null) {
      try {
        await lp.sendFile(
          File(path),
          options: SendFileOptions(topic: _soundboardTopic),
        );
      } catch (e) {
        debugPrint('[Soundboard] sendFile failed: $e');
      }
    }
    if (_playingSound?.id == entry.id) {
      _playingSound = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _playLocal(String path) async {
    try {
      await _soundboardPlayer.stop();
      await _soundboardPlayer.play(DeviceFileSource(path));
    } catch (e) {
      debugPrint('[Soundboard] local play failed: $e');
    }
  }

  Future<void> stopSound() async {
    try {
      await _soundboardPlayer.stop();
    } catch (_) {}
    _playingSound = null;
    if (!_disposed) notifyListeners();
  }

  /// Returns true if [bytes]'s first 3 bytes look like a valid MP3 stream —
  /// either an ID3v2 tag ("ID3") or an MPEG audio frame sync (0xFF followed
  /// by 11 set sync bits).
  static bool _looksLikeMp3(Uint8List bytes) {
    if (bytes.length < 3) return false;
    if (bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) return true;
    if (bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0) return true;
    return false;
  }

  /// Random hex string (32 chars / 128 bits) used as the unique component of
  /// every soundboard temp filename. Random.secure() is used so a peer can't
  /// predict the name of an in-flight clip.
  String _soundboardUuid() {
    final bytes = List<int>.generate(16, (_) => _rand.nextInt(256));
    final hex = StringBuffer();
    for (final b in bytes) {
      hex.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return hex.toString();
  }

  Future<void> _onSoundboardReceived(
    ByteStreamReader reader,
    String participantIdentity,
  ) async {
    // User has muted soundboards locally — drop before touching anything else.
    if (_soundboardMuted) return;

    // Per-sender token bucket — drop early so a flooder pays minimum cost on
    // our side (we never start draining their byte stream).
    if (!_consumeSoundboardToken(participantIdentity)) {
      debugPrint('[Soundboard] rate-limited $participantIdentity');
      return;
    }

    // Refuse upfront on announced size — saves draining 2 MB of chunks just
    // to hit the per-chunk cap. The chunk-loop bound below remains the
    // authoritative guard in case the sender lies in the header.
    final announced = reader.info?.size;
    if (announced != null && announced > _maxSoundboardSizeBytes) {
      debugPrint(
        '[Soundboard] refusing clip from $participantIdentity: '
        'announced size $announced > $_maxSoundboardSizeBytes',
      );
      return;
    }

    // Buffer the whole clip in memory (bounded by [_maxSoundboardSizeBytes])
    // so a malicious or malformed clip never lands on disk. Validate the
    // MP3 magic on the first 3 bytes; abort on cap exceeded or invalid magic.
    final builder = BytesBuilder(copy: false);
    bool magicChecked = false;
    bool aborted = false;
    String? abortReason;

    try {
      await for (final chunk in reader) {
        builder.add(chunk.content);

        if (!magicChecked && builder.length >= 3) {
          final preview = Uint8List.sublistView(builder.toBytes(), 0, 3);
          if (!_looksLikeMp3(preview)) {
            aborted = true;
            abortReason = 'invalid MP3 magic';
            break;
          }
          magicChecked = true;
        }

        if (builder.length > _maxSoundboardSizeBytes) {
          aborted = true;
          abortReason = 'exceeded $_maxSoundboardSizeBytes bytes';
          break;
        }
      }
    } catch (e) {
      debugPrint('[Soundboard] receive failed: $e');
      return;
    }

    if (aborted) {
      debugPrint(
        '[Soundboard] dropping clip from $participantIdentity: $abortReason',
      );
      return;
    }
    if (!magicChecked || _disposed) return;

    final mp3Bytes = builder.toBytes();
    final hash = sha256.convert(mp3Bytes).toString();

    // Cache hit: skip transcode entirely and play the cached WAV. Re-insert
    // to refresh LRU position.
    File? wav = _wavCache.remove(hash);
    if (wav != null && await wav.exists()) {
      _wavCache[hash] = wav;
    } else {
      wav = await _transcodeToWav(mp3Bytes, participantIdentity);
      if (wav == null) return;
      _wavCache[hash] = wav;
      await _evictWavCacheIfNeeded();
    }

    if (_disposed) return;

    // Aggregate cap: drop rather than queue when every audio slot is busy.
    if (_remoteSoundPlayers.length >= _maxConcurrentRemotePlayers) {
      debugPrint(
        '[Soundboard] concurrent cap reached '
        '($_maxConcurrentRemotePlayers); dropping clip from $participantIdentity',
      );
      return;
    }

    final player = AudioPlayer();
    _remoteSoundPlayers.add(player);
    try {
      await player.play(DeviceFileSource(wav.path));
      await player.onPlayerComplete.first;
    } catch (e) {
      debugPrint('[Soundboard] remote play failed: $e');
    } finally {
      _remoteSoundPlayers.remove(player);
      try { await player.dispose(); } catch (_) {}
    }
  }

  /// Transcodes [mp3Bytes] to a 48kHz stereo s16le WAV on disk via the
  /// bundled ffmpeg. Returns the WAV file, or null on failure. The platform
  /// MP3 decoder (Media Foundation / GStreamer / etc.) is never invoked on
  /// received clips — only ffmpeg, which we ship a known version of.
  Future<File?> _transcodeToWav(
    Uint8List mp3Bytes,
    String participantIdentity,
  ) async {
    final sep = Platform.pathSeparator;
    final tmpDir = Directory.systemTemp.path;
    final mp3 = File('$tmpDir${sep}havok_sb_${_soundboardUuid()}.mp3');
    final wav = File('$tmpDir${sep}havok_sb_${_soundboardUuid()}.wav');

    try {
      await mp3.writeAsBytes(mp3Bytes, flush: true);
    } catch (e) {
      debugPrint('[Soundboard] tmp write failed: $e');
      return null;
    }

    try {
      final ffmpeg = await FfmpegBin.ffmpegPath();
      final result = await Process.run(ffmpeg, [
        '-y',
        '-i', mp3.path,
        '-vn',
        '-c:a', 'pcm_s16le',
        '-ar', '48000',
        '-ac', '2',
        wav.path,
      ]);
      if (result.exitCode != 0) {
        debugPrint(
          '[Soundboard] transcode failed from $participantIdentity '
          '(exit ${result.exitCode}): ${result.stderr}',
        );
        try { await wav.delete(); } catch (_) {}
        return null;
      }
      return wav;
    } catch (e) {
      debugPrint('[Soundboard] transcode error: $e');
      try { await wav.delete(); } catch (_) {}
      return null;
    } finally {
      // MP3 input is no longer needed once transcode has run (or failed) —
      // the WAV is the only artifact we keep around.
      try { await mp3.delete(); } catch (_) {}
    }
  }

  Future<void> _evictWavCacheIfNeeded() async {
    while (_wavCache.length > _wavCacheMaxEntries) {
      final oldestKey = _wavCache.keys.first;
      final f = _wavCache.remove(oldestKey);
      if (f != null) {
        try { await f.delete(); } catch (_) {}
      }
    }
  }

  Future<void> _clearWavCache() async {
    final files = _wavCache.values.toList();
    _wavCache.clear();
    for (final f in files) {
      try { await f.delete(); } catch (_) {}
    }
  }

  /// Refills the sender's bucket based on elapsed time, then attempts to
  /// consume 1 token. Returns true iff a token was available.
  bool _consumeSoundboardToken(String identity) {
    final now = DateTime.now();
    final bucket = _soundboardBuckets.putIfAbsent(
      identity,
      () => _SenderBucket(
        tokens: _senderBucketCapacity.toDouble(),
        lastRefill: now,
      ),
    );
    final elapsedMs = now.difference(bucket.lastRefill).inMilliseconds;
    final refillMs = _senderBucketRefill.inMilliseconds;
    bucket.tokens = (bucket.tokens + elapsedMs / refillMs)
        .clamp(0.0, _senderBucketCapacity.toDouble());
    bucket.lastRefill = now;
    if (bucket.tokens < 1.0) return false;
    bucket.tokens -= 1.0;
    return true;
  }

  Future<void> _disposeRemoteSoundPlayers() async {
    final players = List<AudioPlayer>.from(_remoteSoundPlayers);
    _remoteSoundPlayers.clear();
    for (final p in players) {
      try { await p.stop(); } catch (_) {}
      try { await p.dispose(); } catch (_) {}
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _testTimer?.cancel();
    _pingTimer?.cancel();
    _callMemberRefreshTimer?.cancel();
    unawaited(_soundboardPlayer.dispose());
    unawaited(_disposeRemoteSoundPlayers());
    unawaited(_clearWavCache());
    unawaited(_disposeAsync());
    super.dispose();
  }

  /// Sequence async teardown so the noise-gate detach, mic-test cleanup,
  /// and leaveVoice can't race against each other. _detachNoiseGate is
  /// idempotent, so leaveVoice's internal call is a safe no-op.
  Future<void> _disposeAsync() async {
    await _detachNoiseGate();
    await stopMicTest();
    await leaveVoice();
  }
}

class _SenderBucket {
  double tokens;
  DateTime lastRefill;
  _SenderBucket({required this.tokens, required this.lastRefill});
}

num? _firstRtt(Iterable<rtc.StatsReport> reports, String type, String key) {
  for (final r in reports) {
    if (r.type == type) {
      final v = r.values[key];
      if (v != null) return v as num;
    }
  }
  return null;
}
