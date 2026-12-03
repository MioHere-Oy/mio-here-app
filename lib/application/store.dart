abstract interface class LocalStore {
  Future<String?> getString(String key);
  Future<List<String>?> getStringList(String key);
  Future<int?> getInt(String key);
  Future<void> setString(String key, String value);
  Future<void> setStringList(String key, List<String> value);
  Future<void> setInt(String key, int value);
}
