import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../utils/audio_trim.dart';

/// Raised by [SoundboardService.addSound] when the picked file fails a
/// pre-ffmpeg guard (e.g. exceeds the import size cap). Distinguishes user-
/// fixable rejections from generic ffmpeg/IO errors so the UI can show a
/// clean message.
class SoundboardImportException implements Exception {
  final String message;
  const SoundboardImportException(this.message);
  @override
  String toString() => message;
}

/// Default emoji shown when an entry has none — used as the on-disk
/// fallback rather than persisting "🔊" so a future default change picks up
/// for free.
const String kDefaultSoundEmoji = '🔊';

class SoundboardEntry {
  final String id;
  final String displayName;
  final String filename;
  final double durationSec;
  final DateTime addedAt;
  final String? emoji;

  const SoundboardEntry({
    required this.id,
    required this.displayName,
    required this.filename,
    required this.durationSec,
    required this.addedAt,
    this.emoji,
  });

  String get displayEmoji => emoji ?? kDefaultSoundEmoji;

  SoundboardEntry copyWith({String? displayName, String? emoji}) =>
      SoundboardEntry(
        id: id,
        displayName: displayName ?? this.displayName,
        filename: filename,
        durationSec: durationSec,
        addedAt: addedAt,
        emoji: emoji ?? this.emoji,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        'filename': filename,
        'durationSec': durationSec,
        'addedAt': addedAt.toIso8601String(),
        if (emoji != null) 'emoji': emoji,
      };

  static SoundboardEntry fromJson(Map<String, dynamic> j) => SoundboardEntry(
        id: j['id'] as String,
        displayName: j['displayName'] as String,
        filename: j['filename'] as String,
        durationSec: (j['durationSec'] as num).toDouble(),
        addedAt: DateTime.parse(j['addedAt'] as String),
        emoji: j['emoji'] as String?,
      );
}

/// On-disk soundboard library. Sounds live in
/// `<app support>/soundboard/<id>.mp3` and metadata in
/// `<app support>/soundboard/index.json`.
class SoundboardService extends ChangeNotifier {
  SoundboardService._();
  static final SoundboardService instance = SoundboardService._();

  Directory? _dir;
  final List<SoundboardEntry> _entries = [];
  bool _loaded = false;

  List<SoundboardEntry> get sounds => List.unmodifiable(_entries);
  bool get loaded => _loaded;

  Future<Directory> _resolveDir() async {
    if (_dir != null) return _dir!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'soundboard'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _dir = dir;
    return dir;
  }

  File _indexFile(Directory dir) => File(p.join(dir.path, 'index.json'));

  Future<void> load() async {
    if (_loaded) return;
    try {
      final dir = await _resolveDir();
      final index = _indexFile(dir);
      if (await index.exists()) {
        final raw = await index.readAsString();
        final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
        _entries
          ..clear()
          ..addAll(list.map(SoundboardEntry.fromJson));
      }
    } catch (e) {
      debugPrint('[Soundboard] load failed: $e');
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final dir = await _resolveDir();
    final index = _indexFile(dir);
    final json = jsonEncode(_entries.map((e) => e.toJson()).toList());
    await index.writeAsString(json);
  }

  /// Absolute filesystem path for [entry].
  Future<String> resolvePath(SoundboardEntry entry) async {
    final dir = await _resolveDir();
    return p.join(dir.path, entry.filename);
  }

  /// Imports a source file, transcoding/trimming to ≤6s Opus. Returns the
  /// new entry. Display name defaults to the source filename (sans extension).
  /// Hard cap on the file the user can pick. ffmpeg would happily chew on a
  /// multi-GB video for minutes before producing the trimmed clip — well past
  /// what's reasonable for a soundboard import. 50 MB is ~1 hr at 128 kbps,
  /// far more than any legitimate sound clip needs.
  static const int _maxImportBytes = 50 * 1024 * 1024;

  Future<SoundboardEntry> addSound(
    File source, {
    String? displayName,
    String? emoji,
    double startSec = 0.0,
    double? endSec,
    double? sourceDurationSec,
  }) async {
    await load();
    final size = await source.length();
    if (size > _maxImportBytes) {
      final mb = (size / 1024 / 1024).toStringAsFixed(1);
      final maxMb = _maxImportBytes ~/ 1024 ~/ 1024;
      throw SoundboardImportException(
        'File is too large ($mb MB). Max $maxMb MB.',
      );
    }
    final dir = await _resolveDir();
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final filename = '$id.mp3';
    final outPath = p.join(dir.path, filename);

    final result = await AudioTrim.trimAndTranscode(
      inputPath: source.path,
      outputPath: outPath,
      startSec: startSec,
      endSec: endSec,
      sourceDurationSec: sourceDurationSec,
    );

    final entry = SoundboardEntry(
      id: id,
      displayName: displayName?.trim().isNotEmpty == true
          ? displayName!.trim()
          : p.basenameWithoutExtension(source.path),
      filename: filename,
      durationSec: result.durationSec,
      addedAt: DateTime.now(),
      emoji: emoji,
    );
    _entries.add(entry);
    await _persist();
    notifyListeners();
    return entry;
  }

  Future<void> removeSound(String id) async {
    await load();
    final idx = _entries.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final entry = _entries.removeAt(idx);
    try {
      final dir = await _resolveDir();
      final f = File(p.join(dir.path, entry.filename));
      if (await f.exists()) await f.delete();
    } catch (e) {
      debugPrint('[Soundboard] failed to delete file: $e');
    }
    await _persist();
    notifyListeners();
  }

  /// Updates display name and/or emoji. Pass an empty-string emoji to clear
  /// (entry falls back to [kDefaultSoundEmoji] on read).
  Future<void> editSound(
    String id, {
    String? newName,
    String? newEmoji,
  }) async {
    await load();
    final idx = _entries.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final current = _entries[idx];
    final trimmedName = newName?.trim();
    final clearEmoji = newEmoji == '';
    _entries[idx] = SoundboardEntry(
      id: current.id,
      displayName: (trimmedName != null && trimmedName.isNotEmpty)
          ? trimmedName
          : current.displayName,
      filename: current.filename,
      durationSec: current.durationSec,
      addedAt: current.addedAt,
      emoji: clearEmoji ? null : (newEmoji ?? current.emoji),
    );
    await _persist();
    notifyListeners();
  }
}
