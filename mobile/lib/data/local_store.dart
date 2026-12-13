import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Small key-value storage on the phone (SharedPreferences) with JSON helpers.
class LocalStore {
  final SharedPreferences prefs;
  LocalStore(this.prefs);

  // ----- generic JSON -----
  T? readJson<T>(String key) {
    final raw = prefs.getString(key);
    return raw == null ? null : jsonDecode(raw) as T;
  }

  Future<void> writeJson(String key, Object? value) =>
      value == null ? prefs.remove(key) : prefs.setString(key, jsonEncode(value));

  // ----- names the backend doesn't store -----
  String? itemName(int id) => readJson<Map<String, dynamic>>('item_names')?['$id'] as String?;

  Future<void> setItemName(int id, String? name) async {
    final map = readJson<Map<String, dynamic>>('item_names') ?? {};
    if (name == null || name.trim().isEmpty) {
      map.remove('$id');
    } else {
      map['$id'] = name.trim();
    }
    await writeJson('item_names', map);
  }

  String? lookName(int id) => readJson<Map<String, dynamic>>('look_names')?['$id'] as String?;

  Future<void> setLookName(int id, String? name) async {
    final map = readJson<Map<String, dynamic>>('look_names') ?? {};
    if (name == null) {
      map.remove('$id');
    } else {
      map['$id'] = name;
    }
    await writeJson('look_names', map);
  }
}
