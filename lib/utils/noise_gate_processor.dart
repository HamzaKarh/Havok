import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStreamTrack, StatsReport;
import 'package:livekit_client/livekit_client.dart';

// FFI bindings — Linux only. Loaded lazily so the file is safe to import on Windows.
bool Function()? _nativeIsGateOpen;
double Function()? _nativeGetLevel;

void _initFFI() {
  if (_nativeIsGateOpen != null || !Platform.isLinux) return;
  final lib = DynamicLibrary.open('liblivekit_client_plugin.so');
  _nativeIsGateOpen =
      lib.lookupFunction<Bool Function(), bool Function()>('pulse_noise_gate_is_open');
  _nativeGetLevel =
      lib.lookupFunction<Double Function(), double Function()>('pulse_noise_gate_get_level');
}

/// Shared media-constraints builder for microphone capture. Used by the live
/// capture path (`VoiceController`) and the stats/monitor path here, so the
/// two can't drift.
Map<String, dynamic> buildAudioConstraints({
  required bool noiseSuppression,
  bool autoGainControl = true,
  String? deviceId,
}) =>
    {
      'echoCancellation': false,
      'noiseSuppression': noiseSuppression,
      'autoGainControl': autoGainControl,
      'deviceId': ?deviceId,
    };

/// A noise gate that silences the microphone when audio drops below threshold.
///
/// Linux: audio level monitoring runs in native C++ via PulseAudio
/// (completely independent of WebRTC's ADM). When the gate closes, we call
/// mediaStreamTrack.set_enabled(false) to mute outbound audio. Even though
/// this kills the WebRTC ADM on Linux, PulseAudio keeps monitoring, so the
/// gate can detect when to reopen and call set_enabled(true).
///
/// Gate state is read via FFI (microsecond latency) instead of platform
/// channels (which suffer from GLib main loop congestion).
///
/// Windows/other desktops: there's no native monitor, so we instead open a
/// second (unpublished) getUserMedia capture, feed it through a loopback
/// peer connection, and poll `totalAudioEnergy` from WebRTC stats. Gating
/// is done at the RTP sender via replaceTrack(null) — toggling
/// mediaStreamTrack.enabled would silence the shared Windows ADM input,
/// which makes the stats stream also report zero and freezes the gate
/// closed permanently.
class NoiseGateProcessor {
  static const _channel = MethodChannel('livekit_client');
  static const _emptyIceServers = {'iceServers': <Map<String, dynamic>>[]};

  final double threshold;
  final Duration holdDuration;
  final Map<String, dynamic> audioConstraints;
  final VoidCallback? onStateChanged;

  NoiseGateProcessor({
    this.threshold = 0.025,
    this.holdDuration = const Duration(milliseconds: 300),
    this.audioConstraints = const {},
    this.onStateChanged,
  });

  Timer? _pollTimer;
  bool _gateOpen = true;
  double _currentLevel = 0.0;
  bool _destroyed = false;
  MediaStreamTrack? _micMediaTrack;

  // Non-Linux gating uses the published audio sender's replaceTrack() so
  // the underlying mic capture (shared with the stats stream on Windows)
  // is never disabled.
  rtc.RTCRtpSender? _micSender;

  // Stats-based monitoring state (non-Linux platforms).
  rtc.RTCPeerConnection? _statsPc1;
  rtc.RTCPeerConnection? _statsPc2;
  rtc.MediaStream? _statsStream;
  double _statsPrevEnergy = 0;
  double _statsPrevDuration = 0;
  DateTime? _lastAboveThreshold;
  bool _evaluating = false;

  bool get isGateOpen => _gateOpen;
  double get currentLevel => _currentLevel;

  /// Start the level monitor and begin polling. On Linux this spawns the
  /// native PulseAudio monitor and reads via FFI; elsewhere it sets up a
  /// WebRTC-stats loopback.
  Future<void> attach(Room room) async {
    await detach();
    _destroyed = false;

    // Cache mic track for fast enable/disable toggling
    final lp = room.localParticipant;
    if (lp != null) {
      for (final pub in lp.audioTrackPublications) {
        if (pub.source == TrackSource.microphone && pub.track != null) {
          final localTrack = pub.track!;
          _micMediaTrack = localTrack.mediaStreamTrack;
          _micSender = localTrack.sender;
          break;
        }
      }
    }

    if (Platform.isLinux) {
      _initFFI();
      debugPrint('[NoiseGate] attach(linux): starting PulseAudio monitor threshold=$threshold holdMs=${holdDuration.inMilliseconds} micTrack=${_micMediaTrack != null}');
      await _channel.invokeMethod('startPulseNoiseGate', <String, dynamic>{
        'threshold': threshold,
        'holdMs': holdDuration.inMilliseconds,
      });

      // Poll native gate state via FFI (~50Hz). Each call reads an atomic
      // variable directly — microsecond latency, no platform channel.
      _pollTimer = Timer.periodic(
          const Duration(milliseconds: 20), (_) => _pollFFI());
    } else {
      debugPrint('[NoiseGate] attach(stats): starting WebRTC-stats monitor threshold=$threshold holdMs=${holdDuration.inMilliseconds} micTrack=${_micMediaTrack != null}');
      await _startStatsMonitor();
    }
  }

  /// Stop the monitor, re-enable the track, and clean up.
  Future<void> detach() async {
    debugPrint('[NoiseGate] detach');
    _destroyed = true;

    _pollTimer?.cancel();
    _pollTimer = null;

    // Re-enable the mic track before stopping the monitor
    _setTrackEnabled(true);

    if (Platform.isLinux) {
      try {
        await _channel.invokeMethod('stopPulseNoiseGate');
      } catch (e) {
        debugPrint('[NoiseGate] detach stopPulseNoiseGate error: $e');
      }
    } else {
      await _stopStatsMonitor();
    }

    _micMediaTrack = null;
    _micSender = null;
    _gateOpen = true;
    _currentLevel = 0.0;
    _lastAboveThreshold = null;
  }

  void _setTrackEnabled(bool enabled) {
    if (Platform.isLinux) {
      final track = _micMediaTrack;
      if (track == null) return;
      debugPrint('[NoiseGate] set_enabled($enabled)');
      track.enabled = enabled;
      return;
    }
    // Non-Linux: gate via sender.replaceTrack so the shared mic capture
    // keeps producing samples for the stats loopback.
    final sender = _micSender;
    final track = _micMediaTrack;
    if (sender == null || track == null) return;
    debugPrint('[NoiseGate] sender.replaceTrack(${enabled ? "track" : "null"})');
    sender.replaceTrack(enabled ? track : null);
  }

  void _pollFFI() {
    if (_destroyed) return;

    final newOpen = _nativeIsGateOpen?.call() ?? true;
    final newLevel = _nativeGetLevel?.call() ?? 0.0;

    final changed = newOpen != _gateOpen;
    _gateOpen = newOpen;
    _currentLevel = newLevel;

    if (changed) {
      debugPrint(
          '[NoiseGate] Gate ${_gateOpen ? "OPEN" : "CLOSED"} (rms=$_currentLevel threshold=$threshold)');
      _setTrackEnabled(_gateOpen);
      onStateChanged?.call();
    }
  }

  Future<void> _startStatsMonitor() async {
    try {
      final constraints = audioConstraints.isEmpty
          ? buildAudioConstraints(noiseSuppression: false, autoGainControl: false)
          : Map<String, dynamic>.from(audioConstraints);
      _statsStream = await rtc.navigator.mediaDevices.getUserMedia({
        'audio': constraints,
        'video': false,
      });
      final track = _statsStream!.getAudioTracks().first;

      final pc1 = await rtc.createPeerConnection(_emptyIceServers);
      final pc2 = await rtc.createPeerConnection(_emptyIceServers);
      await pc1.addTrack(track, _statsStream!);
      // Silence the receiver end — we only need stats, not playback.
      pc2.onTrack = (event) { event.track.enabled = false; };
      pc1.onIceCandidate = (c) { if (c.candidate != null) pc2.addCandidate(c); };
      pc2.onIceCandidate = (c) { if (c.candidate != null) pc1.addCandidate(c); };
      final offer = await pc1.createOffer();
      await pc1.setLocalDescription(offer);
      await pc2.setRemoteDescription(offer);
      final answer = await pc2.createAnswer();
      await pc2.setLocalDescription(answer);
      await pc1.setRemoteDescription(answer);

      _statsPc1 = pc1;
      _statsPc2 = pc2;
      _statsPrevEnergy = 0;
      _statsPrevDuration = 0;

      _pollTimer = Timer.periodic(
          const Duration(milliseconds: 50), (_) => _evaluateStats());
    } catch (e, st) {
      debugPrint('[NoiseGate] _startStatsMonitor error: $e\n$st');
      await _stopStatsMonitor();
    }
  }

  Future<void> _stopStatsMonitor() async {
    try {
      await _statsPc2?.close();
      await _statsPc1?.close();
      for (final t in _statsStream?.getAudioTracks() ?? <rtc.MediaStreamTrack>[]) {
        await t.stop();
      }
      await _statsStream?.dispose();
    } catch (e) {
      debugPrint('[NoiseGate] _stopStatsMonitor error: $e');
    }
    _statsPc1 = null;
    _statsPc2 = null;
    _statsStream = null;
  }

  Future<void> _evaluateStats() async {
    if (_destroyed || _evaluating) return;
    final pc = _statsPc1;
    if (pc == null) return;
    _evaluating = true;
    try {
      final stats = await pc.getStats();
      final (rawLevel, newEnergy, newDuration) =
          extractRawAudioLevel(stats, _statsPrevEnergy, _statsPrevDuration);
      _statsPrevEnergy = newEnergy;
      _statsPrevDuration = newDuration;
      _currentLevel = rawLevel;

      final now = DateTime.now();
      bool shouldOpen = _gateOpen;
      if (rawLevel >= threshold) {
        _lastAboveThreshold = now;
        shouldOpen = true;
      } else if (_lastAboveThreshold == null ||
          now.difference(_lastAboveThreshold!) > holdDuration) {
        shouldOpen = false;
      }

      if (shouldOpen != _gateOpen) {
        _gateOpen = shouldOpen;
        debugPrint(
            '[NoiseGate] Gate ${_gateOpen ? "OPEN" : "CLOSED"} (rms=$rawLevel threshold=$threshold)');
        _setTrackEnabled(_gateOpen);
        onStateChanged?.call();
      }
    } catch (e) {
      debugPrint('[NoiseGate] _evaluateStats error: $e');
    } finally {
      _evaluating = false;
    }
  }

  /// Extract raw audio level from WebRTC stats (for mic test loopback).
  /// Returns (rawLevel, newTotalEnergy, newTotalDuration).
  static (double, double, double) extractRawAudioLevel(
    List<StatsReport> stats,
    double prevEnergy,
    double prevDuration,
  ) {
    for (final report in stats) {
      final kind = report.values['kind']?.toString() ??
          report.values['mediaType']?.toString();
      if (report.type == 'media-source' && kind == 'audio') {
        final totalEnergy =
            (report.values['totalAudioEnergy'] as num?)?.toDouble();
        final totalDuration =
            (report.values['totalSamplesDuration'] as num?)?.toDouble();
        if (totalEnergy != null && totalDuration != null) {
          final dEnergy = totalEnergy - prevEnergy;
          final dDuration = totalDuration - prevDuration;
          final level = dDuration > 0 ? math.sqrt(dEnergy / dDuration) : 0.0;
          return (level, totalEnergy, totalDuration);
        }
      }
    }
    return (0.0, prevEnergy, prevDuration);
  }

  /// Converts a 0–1 slider value to a raw RMS threshold.
  ///
  /// Two-term curve: the first term gives a gentle ramp for normal use,
  /// the second term (pow 20) kicks in during the last ~10% of the slider
  /// to drive the threshold exponentially toward 1.0 (blocks everything).
  static double sliderToRaw(double slider) {
    final s = slider.clamp(0.0, 1.0);
    return 0.10 * math.pow(s, 1.3) + 0.90 * math.pow(s, 20);
  }

  /// Inverse of [sliderToRaw]: finds the slider value that produces [raw].
  /// Uses binary search (20 iterations ≈ 6 decimal places of precision).
  static double rawToSlider(double raw) {
    if (raw <= 0) return 0.0;
    if (raw >= 1) return 1.0;
    double lo = 0, hi = 1;
    for (int i = 0; i < 20; i++) {
      final mid = (lo + hi) / 2;
      if (sliderToRaw(mid) < raw) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return (lo + hi) / 2;
  }

  /// Maps linear amplitude to perceptual dB scale: -40dB->0.0, 0dB->1.0.
  static double linearToNormalized(double linear) {
    if (linear <= 0) return 0.0;
    final dB = 20 * math.log(linear) / math.ln10;
    return ((dB + 40) / 40).clamp(0.0, 1.0);
  }

  /// Inverse of [linearToNormalized]: converts normalized 0–1 back to linear amplitude.
  static double normalizedToLinear(double normalized) {
    if (normalized <= 0) return 0.0;
    if (normalized >= 1) return 1.0;
    return math.pow(10, normalized * 2 - 2).toDouble();
  }
}
