import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'ffmpeg_bin.dart';

class TrimResult {
  final String path;
  final double durationSec;
  final bool wasTrimmed;

  const TrimResult({
    required this.path,
    required this.durationSec,
    required this.wasTrimmed,
  });
}

class AudioTrim {
  static const double maxDurationSec = 6.0;
  static const double fadeOutSec = 0.1;

  static bool? _toolsAvailable;

  /// Returns true if `ffmpeg` and `ffprobe` are both available (bundled or
  /// on PATH).
  static Future<bool> toolsAvailable() async {
    if (_toolsAvailable != null) return _toolsAvailable!;
    try {
      final ffmpegPath = await FfmpegBin.ffmpegPath();
      final ffprobePath = await FfmpegBin.ffprobePath();
      final ffmpeg = await Process.run(ffmpegPath, ['-version']);
      final ffprobe = await Process.run(ffprobePath, ['-version']);
      _toolsAvailable = ffmpeg.exitCode == 0 && ffprobe.exitCode == 0;
    } catch (_) {
      _toolsAvailable = false;
    }
    return _toolsAvailable!;
  }

  /// Probes [inputPath] with `ffprobe` and returns the duration in seconds.
  /// Throws [AudioTrimException] with the underlying ffprobe diagnostic
  /// (stderr + exit code) when probing fails — surfacing the real cause is
  /// important on Windows where path/codec issues are common.
  static Future<double> probeDuration(String inputPath) async {
    final ProcessResult result;
    try {
      result = await Process.run(await FfmpegBin.ffprobePath(), [
        '-v', 'error',
        '-show_entries', 'format=duration',
        '-of', 'json',
        inputPath,
      ]);
    } catch (e) {
      throw AudioTrimException('Could not invoke ffprobe: $e');
    }
    if (result.exitCode != 0) {
      final stderr = (result.stderr as String).trim();
      throw AudioTrimException(
        'ffprobe exited ${result.exitCode}'
        '${stderr.isEmpty ? '' : ': $stderr'}',
      );
    }
    final stdout = (result.stdout as String).trim();
    try {
      final json = jsonDecode(stdout) as Map<String, dynamic>;
      final format = json['format'] as Map<String, dynamic>?;
      final dur = format?['duration'];
      if (dur is String) {
        final parsed = double.tryParse(dur);
        if (parsed != null) return parsed;
      }
      if (dur is num) return dur.toDouble();
      throw AudioTrimException(
        'ffprobe returned no duration; output was: $stdout',
      );
    } on FormatException catch (e) {
      throw AudioTrimException(
        'Could not parse ffprobe output: ${e.message} — raw: $stdout',
      );
    }
  }

  /// Normalizes [inputPath] into an MP3 file at [outputPath], cutting from
  /// [startSec] to [endSec] (defaults: 0 → end of source). The cut length is
  /// clamped to [maxDurationSec]. A short fade-out is always applied — it's
  /// inaudible on natural endings and prevents clicks on hard cuts, so the
  /// "should we fade?" branch isn't worth keeping.
  ///
  /// If [sourceDurationSec] is supplied (e.g. probed earlier for a UI
  /// picker), the redundant ffprobe call is skipped.
  ///
  /// Throws [AudioTrimException] on failure.
  static Future<TrimResult> trimAndTranscode({
    required String inputPath,
    required String outputPath,
    double startSec = 0.0,
    double? endSec,
    double? sourceDurationSec,
  }) async {
    if (!await toolsAvailable()) {
      throw const AudioTrimException(
        'ffmpeg/ffprobe not available. Bundled binaries are missing from '
        'assets/bin/ and none were found on PATH.',
      );
    }
    final duration = sourceDurationSec ?? await probeDuration(inputPath);
    final clampedStart = startSec.clamp(0.0, duration);
    final clampedEnd = (endSec ?? duration).clamp(clampedStart, duration);
    final cutDuration =
        (clampedEnd - clampedStart).clamp(0.0, maxDurationSec).toDouble();
    final wasTrimmed = cutDuration < duration - 0.005;

    final fadeStart =
        (cutDuration - fadeOutSec).clamp(0.0, cutDuration).toStringAsFixed(3);
    final args = <String>[
      '-y',
      if (clampedStart > 0.0) ...['-ss', clampedStart.toStringAsFixed(3)],
      '-i', inputPath,
      '-vn',
      '-t', cutDuration.toStringAsFixed(3),
      '-af', 'afade=t=out:st=$fadeStart:d=${fadeOutSec.toStringAsFixed(3)}',
    ];
    args.addAll([
      '-c:a', 'libmp3lame',
      '-q:a', '4',
      '-ar', '48000',
      '-ac', '2',
      outputPath,
    ]);

    final result = await Process.run(await FfmpegBin.ffmpegPath(), args);
    if (result.exitCode != 0) {
      throw AudioTrimException(
        'ffmpeg failed (exit ${result.exitCode}): ${result.stderr}',
      );
    }

    return TrimResult(
      path: outputPath,
      durationSec: cutDuration,
      wasTrimmed: wasTrimmed,
    );
  }
}

class AudioTrimException implements Exception {
  final String message;
  const AudioTrimException(this.message);
  @override
  String toString() => 'AudioTrimException: $message';
}
