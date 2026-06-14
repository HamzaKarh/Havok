import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Resolves the paths to `ffmpeg` and `ffprobe`. Prefers binaries bundled
/// in `assets/bin/`, extracted to the app support dir on first use. Falls
/// back to whatever is on PATH if no bundled copy ships in the build.
class FfmpegBin {
  static String? _ffmpegPath;
  static String? _ffprobePath;
  static bool? _bundledMissingLogged;

  static Future<String> ffmpegPath() async =>
      _ffmpegPath ??= await _resolve('ffmpeg');

  static Future<String> ffprobePath() async =>
      _ffprobePath ??= await _resolve('ffprobe');

  static Future<String> _resolve(String tool) async {
    final assetName = _assetNameFor(tool);
    if (assetName != null) {
      final extracted = await _extractFromAssets(tool, assetName);
      if (extracted != null) return extracted;
    }
    // Fall back to PATH lookup — user may have a system install.
    if (_bundledMissingLogged != true) {
      debugPrint(
        '[FfmpegBin] bundled ffmpeg/ffprobe not found in assets/bin/; '
        'falling back to system PATH',
      );
      _bundledMissingLogged = true;
    }
    return tool;
  }

  static String? _assetNameFor(String tool) {
    if (Platform.isLinux) return '$tool-linux';
    if (Platform.isWindows) return '$tool.exe';
    return null;
  }

  static Future<String?> _extractFromAssets(
    String tool,
    String assetName,
  ) async {
    final assetPath = 'assets/bin/$assetName';
    final ByteData data;
    try {
      data = await rootBundle.load(assetPath);
    } catch (_) {
      return null;
    }

    final supportDir = await getApplicationSupportDirectory();
    final binDir = Directory(p.join(supportDir.path, 'bin'));
    if (!await binDir.exists()) {
      await binDir.create(recursive: true);
    }
    final outFile = File(p.join(binDir.path, assetName));
    final expectedSize = data.lengthInBytes;
    if (!await outFile.exists() || (await outFile.length()) != expectedSize) {
      await outFile.writeAsBytes(data.buffer.asUint8List(), flush: true);
      if (!Platform.isWindows) {
        await Process.run('chmod', ['+x', outFile.path]);
      }
    }
    return outFile.path;
  }
}
