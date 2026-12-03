import 'package:shared_preferences/shared_preferences.dart';

import '../application/store.dart';

class Preferences implements LocalStore {
  final _store = SharedPreferencesAsync();

  @override
  Future<String?> getString(String key) => _store.getString(key);
  @override
  Future<List<String>?> getStringList(String key) => _store.getStringList(key);
  @override
  Future<int?> getInt(String key) => _store.getInt(key);
  @override
  Future<void> setString(String key, String value) =>
      _store.setString(key, value);
  @override
  Future<void> setStringList(String key, List<String> value) =>
      _store.setStringList(key, value);
  @override
  Future<void> setInt(String key, int value) => _store.setInt(key, value);
}
