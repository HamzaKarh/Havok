import 'dart:convert';
import 'package:http/http.dart' as http;

import 'session_service.dart';

class GiphyService {
  GiphyService._internal();
  static final GiphyService instance = GiphyService._internal();

  // Build-time key. Pass via `--dart-define=GIPHY_API_KEY=...` to bake a key
  // into the build so users don't need to provide one. Empty string when the
  // flag isn't supplied — we then fall back to the per-user key in settings.
  static const _bakedKey = String.fromEnvironment('GIPHY_API_KEY');
  static const _baseUrl = 'https://api.giphy.com/v1/gifs';

  String? _resolvedKey;
  bool _resolved = false;

  /// True iff a key is available (baked or user-provided). UI uses this to
  /// gate the GIF picker behind a "set up Giphy in settings" message.
  bool get hasKey => _resolvedKey != null && _resolvedKey!.isNotEmpty;

  /// True iff the build was compiled with `--dart-define=GIPHY_API_KEY=...`.
  /// Settings UI hides the override field when this is set so a friend using
  /// the build can't break it by clearing the key.
  bool get hasBakedKey => _bakedKey.isNotEmpty;

  /// Resolve once on first use; re-resolve after [refresh] (called when the
  /// user saves or clears a key in settings).
  Future<String?> _key() async {
    if (_resolved) return _resolvedKey;
    if (_bakedKey.isNotEmpty) {
      _resolvedKey = _bakedKey;
    } else {
      _resolvedKey = await SessionService.instance.loadGiphyApiKey();
    }
    _resolved = true;
    return _resolvedKey;
  }

  /// Drop the cached key and re-resolve on the next request.
  void refresh() {
    _resolved = false;
    _resolvedKey = null;
  }

  Future<List<GiphyGif>> trending({int limit = 25}) async {
    final key = await _key();
    if (key == null) return [];
    final uri = Uri.parse('$_baseUrl/trending').replace(queryParameters: {
      'api_key': key,
      'limit': '$limit',
      'rating': 'g',
    });
    return _fetch(uri);
  }

  Future<List<GiphyGif>> search(String query, {int limit = 25}) async {
    if (query.trim().isEmpty) return trending(limit: limit);
    final key = await _key();
    if (key == null) return [];
    final uri = Uri.parse('$_baseUrl/search').replace(queryParameters: {
      'api_key': key,
      'q': query,
      'limit': '$limit',
      'rating': 'g',
    });
    return _fetch(uri);
  }

  Future<List<GiphyGif>> _fetch(Uri uri) async {
    try {
      final response = await http.get(uri);
      if (response.statusCode != 200) return [];
      final json = jsonDecode(response.body);
      final data = json['data'] as List?;
      if (data == null) return [];
      return data
          .whereType<Map<String, dynamic>>()
          .map((item) => GiphyGif.fromJson(item))
          .toList();
    } catch (_) {
      return [];
    }
  }
}

class GiphyGif {
  final String id;
  final String title;
  final String previewUrl;
  final String fullUrl;
  final int width;
  final int height;

  GiphyGif({
    required this.id,
    required this.title,
    required this.previewUrl,
    required this.fullUrl,
    required this.width,
    required this.height,
  });

  factory GiphyGif.fromJson(Map<String, dynamic> json) {
    final images = json['images'] as Map<String, dynamic>?;
    final fixedWidthSmall = images?['fixed_width_small'] as Map<String, dynamic>?;
    final original = images?['original'] as Map<String, dynamic>?;
    return GiphyGif(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      previewUrl: fixedWidthSmall?['url'] as String? ?? '',
      fullUrl: original?['url'] as String? ?? '',
      width: int.tryParse(original?['width']?.toString() ?? '0') ?? 0,
      height: int.tryParse(original?['height']?.toString() ?? '0') ?? 0,
    );
  }
}
