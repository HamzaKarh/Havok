import 'dart:math';
import 'dart:typed_data';

/// Generates short two-tone WAV audio in memory.
class ToneGenerator {
  ToneGenerator._();

  /// Generates a two-tone WAV with the given frequencies.
  static Uint8List generateTwoTone({
    required double freq1,
    required double freq2,
    double volume = 0.20,
    double toneDuration = 0.08,
    double gapDuration = 0.03,
    int sampleRate = 44100,
  }) {
    final totalDuration = toneDuration + gapDuration + toneDuration;
    final numSamples = (sampleRate * totalDuration).toInt();
    final samples = Int16List(numSamples);

    final tone1Samples = (sampleRate * toneDuration).toInt();
    final gapSamples = (sampleRate * gapDuration).toInt();
    final tone2Start = tone1Samples + gapSamples;

    for (var i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      double sample = 0;

      if (i < tone1Samples) {
        final progress = i / tone1Samples;
        final envelope = _envelope(progress);
        sample = sin(2 * pi * freq1 * t) * volume * envelope;
      } else if (i >= tone2Start) {
        final localI = i - tone2Start;
        final tone2Len = numSamples - tone2Start;
        final progress = localI / tone2Len;
        final envelope = _envelope(progress);
        final localT = localI / sampleRate;
        sample = sin(2 * pi * freq2 * localT) * volume * envelope;
      }

      samples[i] = (sample * 32767).toInt().clamp(-32768, 32767);
    }

    return _buildWav(samples, sampleRate);
  }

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

    _writeString(buffer, 0, 'RIFF');
    buffer.setUint32(4, 36 + dataSize, Endian.little);
    _writeString(buffer, 8, 'WAVE');

    _writeString(buffer, 12, 'fmt ');
    buffer.setUint32(16, 16, Endian.little);
    buffer.setUint16(20, 1, Endian.little); // PCM
    buffer.setUint16(22, 1, Endian.little); // mono
    buffer.setUint32(24, sampleRate, Endian.little);
    buffer.setUint32(28, sampleRate * 2, Endian.little);
    buffer.setUint16(32, 2, Endian.little);
    buffer.setUint16(34, 16, Endian.little);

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
}
