import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:matrix/matrix.dart';

import '../controllers/room_controller.dart';

class NotificationService {
  NotificationService._internal();

  static final NotificationService instance = NotificationService._internal();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final AudioPlayer _audioPlayer = AudioPlayer();

  static const _enabledKey = 'notifications_enabled';
  static const _soundEnabledKey = 'notifications_sound_enabled';

  bool _initialized = false;
  bool _enabled = true;
  bool get enabled => _enabled;

  bool _soundEnabled = true;
  bool get soundEnabled => _soundEnabled;

  BytesSource? _toneSource;

  RoomController? _roomController;
  Client? _client;
  StreamSubscription? _notifSub;

  Future<void> init(Client client, RoomController roomController) async {
    if (_initialized) return;

    _roomController = roomController;
    _client = client;

    const linuxSettings =
        LinuxInitializationSettings(defaultActionName: 'Open');
    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings();

    const initSettings = InitializationSettings(
      linux: linuxSettings,
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
    );

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationTap,
    );

    // Request notification permission on Android 13+ (API 33)
    final androidPlugin =
        _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      await androidPlugin.requestNotificationsPermission();
    }

    final results = await Future.wait([
      _storage.read(key: _enabledKey),
      _storage.read(key: _soundEnabledKey),
    ]);
    if (results[0] != null) _enabled = results[0] == 'true';
    if (results[1] != null) _soundEnabled = results[1] == 'true';

    _notifSub = client.onNotification.stream.listen(_onNotification);
    _initialized = true;
  }

  void _onNotification(Event event) {
    if (!_enabled) return;
    if (event.type != EventTypes.Message) return;

    final roomId = event.roomId;
    if (roomId == null) return;
    if (roomId == _roomController?.selectedRoom?.id) return;

    final body = event.body;
    if (body.isEmpty) return;

    final senderName = event.senderFromMemoryOrFallback.calcDisplayname();
    final roomName = event.room.getLocalizedDisplayname();

    _showNotification(
      id: roomId.hashCode,
      title: roomName,
      body: '$senderName: $body',
      payload: roomId,
    );

    if (_soundEnabled) {
      _playSound();
    }
  }

  void _onNotificationTap(NotificationResponse response) {
    final roomId = response.payload;
    if (roomId == null || roomId.isEmpty) return;

    final client = _client;
    final rc = _roomController;
    if (client == null || rc == null) return;

    final room = client.getRoomById(roomId);
    if (room == null) return;

    rc.selectRoom(room);
  }

  Future<void> _showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    const linuxDetails = LinuxNotificationDetails(
      category: LinuxNotificationCategory.imReceived,
      suppressSound: true,
    );
    const androidDetails = AndroidNotificationDetails(
      'messages',
      'Messages',
      importance: Importance.high,
      priority: Priority.high,
      playSound: false,
    );

    const details = NotificationDetails(
      linux: linuxDetails,
      android: androidDetails,
    );

    try {
      await _plugin.show(id, title, body, details, payload: payload);
    } catch (e) {
      debugPrint('Failed to show notification: $e');
    }
  }

  Future<void> _playSound() async {
    _toneSource ??= BytesSource(_generateNotificationTone());

    try {
      await _audioPlayer.play(_toneSource!);
    } catch (e) {
      debugPrint('Failed to play notification sound: $e');
    }
  }

  /// Generates a short two-tone notification chime as a WAV in memory.
  static Uint8List _generateNotificationTone() {
    const sampleRate = 44100;
    const volume = 0.25;

    // Two short tones: 80ms each with a 20ms gap
    const tone1Freq = 880.0; // A5
    const tone2Freq = 1174.66; // D6
    const tone1Duration = 0.08;
    const gapDuration = 0.02;
    const tone2Duration = 0.08;

    final totalDuration = tone1Duration + gapDuration + tone2Duration;
    final numSamples = (sampleRate * totalDuration).toInt();
    final samples = Int16List(numSamples);

    final tone1Samples = (sampleRate * tone1Duration).toInt();
    final gapSamples = (sampleRate * gapDuration).toInt();
    final tone2Start = tone1Samples + gapSamples;

    for (var i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      double sample = 0;

      if (i < tone1Samples) {
        final progress = i / tone1Samples;
        final envelope = _envelope(progress);
        sample = sin(2 * pi * tone1Freq * t) * volume * envelope;
      } else if (i >= tone2Start) {
        final localI = i - tone2Start;
        final tone2Len = numSamples - tone2Start;
        final progress = localI / tone2Len;
        final envelope = _envelope(progress);
        final localT = localI / sampleRate;
        sample = sin(2 * pi * tone2Freq * localT) * volume * envelope;
      }

      samples[i] = (sample * 32767).toInt().clamp(-32768, 32767);
    }

    return _buildWav(samples, sampleRate);
  }

  /// Smooth fade-in/fade-out envelope to avoid clicks.
  static double _envelope(double progress) {
    const fadeIn = 0.1;
    const fadeOut = 0.3;
    if (progress < fadeIn) return progress / fadeIn;
    if (progress > 1.0 - fadeOut) return (1.0 - progress) / fadeOut;
    return 1.0;
  }

  static Uint8List _buildWav(Int16List samples, int sampleRate) {
    final dataSize = samples.length * 2;
    final buffer = ByteData(44 + dataSize);

    // RIFF header
    _writeString(buffer, 0, 'RIFF');
    buffer.setUint32(4, 36 + dataSize, Endian.little);
    _writeString(buffer, 8, 'WAVE');

    // fmt chunk
    _writeString(buffer, 12, 'fmt ');
    buffer.setUint32(16, 16, Endian.little);
    buffer.setUint16(20, 1, Endian.little); // PCM
    buffer.setUint16(22, 1, Endian.little); // mono
    buffer.setUint32(24, sampleRate, Endian.little);
    buffer.setUint32(28, sampleRate * 2, Endian.little);
    buffer.setUint16(32, 2, Endian.little);
    buffer.setUint16(34, 16, Endian.little);

    // data chunk
    _writeString(buffer, 36, 'data');
    buffer.setUint32(40, dataSize, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      buffer.setInt16(44 + i * 2, samples[i], Endian.little);
    }

    return buffer.buffer.asUint8List();
  }

  static void _writeString(ByteData buffer, int offset, String str) {
    for (var i = 0; i < str.length; i++) {
      buffer.setUint8(offset + i, str.codeUnitAt(i));
    }
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    await _storage.write(key: _enabledKey, value: value.toString());
  }

  Future<void> setSoundEnabled(bool value) async {
    if (_soundEnabled == value) return;
    _soundEnabled = value;
    await _storage.write(key: _soundEnabledKey, value: value.toString());
  }

  void dispose() {
    _notifSub?.cancel();
    _notifSub = null;
    _roomController = null;
    _client = null;
    _audioPlayer.dispose();
    _toneSource = null;
    _initialized = false;
  }
}
