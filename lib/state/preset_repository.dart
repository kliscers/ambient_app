/// Local persistence repository for custom user presets using SharedPreferences.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/preset.dart';

/// Persists user-created presets locally across Web (`localStorage`) and Android.
class PresetRepository {
  PresetRepository({this._prefs});

  static const String _customPresetsKey = 'ambient_app_custom_presets_v1';

  SharedPreferences? _prefs;

  Future<SharedPreferences> _ensurePrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  /// Loads all saved custom presets from local storage.
  Future<List<AppPreset>> loadCustomPresets() async {
    final prefs = await _ensurePrefs();
    final raw = prefs.getString(_customPresetsKey);
    if (raw == null || raw.isEmpty) return const [];

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<dynamic, dynamic>>()
          .map((item) => AppPreset.fromJson(Map<String, Object?>.from(item)))
          .where((p) => p.id.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Saves the full list of custom presets to local storage.
  Future<void> saveCustomPresets(List<AppPreset> presets) async {
    final prefs = await _ensurePrefs();
    final encoded = jsonEncode([for (final p in presets) p.toJson()]);
    await prefs.setString(_customPresetsKey, encoded);
  }
}
