import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class _Keys {
  static const homeserver = 'homeserver';
  static const homeservers = 'homeservers';
  static const noiseCancellationEnabled = 'noise_cancellation_enabled';
  static const noiseGateThreshold = 'noise_gate_threshold';
  static const userVolumes = 'user_volumes';
  static const userMuted = 'user_muted';
  static const soundboardMuted = 'soundboard_muted';
  static const giphyApiKey = 'giphy_api_key';
}

class SessionService {
  SessionService._();

  static final instance = SessionService._();

  final _storage = const FlutterSecureStorage();

  Future<void> save({required String homeserver}) async {
    try {
      await _storage.write(key: _Keys.homeserver, value: homeserver);
    } catch (e) {
      debugPrint('Failed to save session: $e');
    }
  }

  Future<String?> load() async {
    try {
      return await _storage.read(key: _Keys.homeserver);
    } catch (e) {
      debugPrint('Failed to load session: $e');
      return null;
    }
  }

  Future<void> saveNoiseCancellationEnabled(bool enabled) async {
    try {
      await _storage.write(
          key: _Keys.noiseCancellationEnabled, value: enabled.toString());
    } catch (e) {
      debugPrint('Failed to save noise cancellation enabled: $e');
    }
  }

  Future<bool> loadNoiseCancellationEnabled() async {
    try {
      final value = await _storage.read(key: _Keys.noiseCancellationEnabled);
      return value == 'true';
    } catch (e) {
      debugPrint('Failed to load noise cancellation enabled: $e');
      return false;
    }
  }

  Future<void> saveSoundboardMuted(bool muted) async {
    try {
      await _storage.write(
          key: _Keys.soundboardMuted, value: muted.toString());
    } catch (e) {
      debugPrint('Failed to save soundboard muted: $e');
    }
  }

  Future<bool> loadSoundboardMuted() async {
    try {
      final value = await _storage.read(key: _Keys.soundboardMuted);
      return value == 'true';
    } catch (e) {
      debugPrint('Failed to load soundboard muted: $e');
      return false;
    }
  }

  Future<void> saveGiphyApiKey(String? key) async {
    try {
      if (key == null || key.isEmpty) {
        await _storage.delete(key: _Keys.giphyApiKey);
      } else {
        await _storage.write(key: _Keys.giphyApiKey, value: key);
      }
    } catch (e) {
      debugPrint('Failed to save giphy api key: $e');
    }
  }

  Future<String?> loadGiphyApiKey() async {
    try {
      return await _storage.read(key: _Keys.giphyApiKey);
    } catch (e) {
      debugPrint('Failed to load giphy api key: $e');
      return null;
    }
  }

  Future<void> saveNoiseGateThreshold(double sliderValue) async {
    try {
      await _storage.write(
          key: _Keys.noiseGateThreshold, value: sliderValue.toString());
    } catch (e) {
      debugPrint('Failed to save noise gate threshold: $e');
    }
  }

  Future<double> loadNoiseGateThreshold() async {
    try {
      final value = await _storage.read(key: _Keys.noiseGateThreshold);
      if (value != null) return double.parse(value);
    } catch (e) {
      debugPrint('Failed to load noise gate threshold: $e');
    }
    return 0.4; // default slider position (~0.025 raw)
  }

  Future<List<String>> loadHomeservers() async {
    try {
      final raw = await _storage.read(key: _Keys.homeservers);
      if (raw != null) {
        return List<String>.from(jsonDecode(raw) as List);
      }
    } catch (e) {
      debugPrint('Failed to load homeservers: $e');
    }
    return [];
  }

  Future<void> saveHomeservers(List<String> urls) async {
    try {
      await _storage.write(key: _Keys.homeservers, value: jsonEncode(urls));
    } catch (e) {
      debugPrint('Failed to save homeservers: $e');
    }
  }

  Future<void> addHomeserver(String url) async {
    final list = await loadHomeservers();
    if (!list.contains(url)) {
      list.add(url);
      await saveHomeservers(list);
    }
  }

  Future<void> removeHomeserver(String url) async {
    final list = await loadHomeservers();
    list.remove(url);
    await saveHomeservers(list);
  }

  Future<Map<String, double>> loadUserVolumes() async {
    try {
      final raw = await _storage.read(key: _Keys.userVolumes);
      if (raw != null) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        return decoded.map((k, v) => MapEntry(k, (v as num).toDouble()));
      }
    } catch (e) {
      debugPrint('Failed to load user volumes: $e');
    }
    return {};
  }

  Future<void> saveUserVolumes(Map<String, double> volumes) {
    return _storage.write(key: _Keys.userVolumes, value: jsonEncode(volumes));
  }

  Future<Map<String, bool>> loadUserMuted() async {
    try {
      final raw = await _storage.read(key: _Keys.userMuted);
      if (raw != null) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        return decoded.map((k, v) => MapEntry(k, v as bool));
      }
    } catch (e) {
      debugPrint('Failed to load user muted: $e');
    }
    return {};
  }

  Future<void> saveUserMuted(Map<String, bool> muted) async {
    try {
      await _storage.write(key: _Keys.userMuted, value: jsonEncode(muted));
    } catch (e) {
      debugPrint('Failed to save user muted: $e');
    }
  }

  Future<void> clear() async {
    try {
      await _storage.deleteAll();
    } catch (e) {
      debugPrint('Failed to clear session: $e');
    }
  }
}
