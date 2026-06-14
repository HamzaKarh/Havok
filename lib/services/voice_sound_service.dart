import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../utils/tone_generator.dart';

/// Plays short programmatic tones for voice channel join/leave events.
class VoiceSoundService {
  VoiceSoundService._();
  static final VoiceSoundService instance = VoiceSoundService._();

  final AudioPlayer _player = AudioPlayer();
  BytesSource? _joinSource;
  BytesSource? _leaveSource;

  Future<void> playJoin() async {
    _joinSource ??= BytesSource(
      ToneGenerator.generateTwoTone(freq1: 330.0, freq2: 495.0),
    );
    try {
      await _player.play(_joinSource!);
    } catch (e) {
      debugPrint('Failed to play join sound: $e');
    }
  }

  Future<void> playLeave() async {
    _leaveSource ??= BytesSource(
      ToneGenerator.generateTwoTone(freq1: 495.0, freq2: 330.0),
    );
    try {
      await _player.play(_leaveSource!);
    } catch (e) {
      debugPrint('Failed to play leave sound: $e');
    }
  }
}
