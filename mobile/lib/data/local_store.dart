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
}
