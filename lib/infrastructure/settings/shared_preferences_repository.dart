import 'package:shared_preferences/shared_preferences.dart';

import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';

class SharedPreferencesRepository implements PreferencesRepository {
  @override
  Future<Object?> get(String key) async =>
      (await SharedPreferences.getInstance()).get(key);

  @override
  Future<void> set(String key, Object? value) async {
    final p = await SharedPreferences.getInstance();
    // null has no SharedPreferences slot — removing keeps parity with
    // JsonFilePreferencesRepository, where a null write reads back as
    // null instead of resurrecting the previous value.
    if (value == null) {
      await p.remove(key);
      return;
    }
    if (value is String) await p.setString(key, value);
    if (value is int) await p.setInt(key, value);
    if (value is bool) await p.setBool(key, value);
    if (value is double) await p.setDouble(key, value);
    if (value is List<String>) await p.setStringList(key, value);
  }

  @override
  Future<void> remove(String key) async {
    final p = await SharedPreferences.getInstance();
    await p.remove(key);
  }

  @override
  Future<Set<String>> keys() async =>
      (await SharedPreferences.getInstance()).getKeys();
}
