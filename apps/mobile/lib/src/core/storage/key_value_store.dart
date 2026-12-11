import 'package:shared_preferences/shared_preferences.dart';

/// Lưu local qua interface để web và mobile dùng cài đặt khác nhau (ADR-0004).
/// Web: SharedPreferences. Mobile có thể đổi sang Isar/Hive mà không sửa feature.
abstract class KeyValueStore {
  String? read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

class PrefsKeyValueStore implements KeyValueStore {
  PrefsKeyValueStore(this._prefs);
  final SharedPreferences _prefs;

  @override
  String? read(String key) => _prefs.getString(key);
  @override
  Future<void> write(String key, String value) => _prefs.setString(key, value);
  @override
  Future<void> remove(String key) => _prefs.remove(key);
}
