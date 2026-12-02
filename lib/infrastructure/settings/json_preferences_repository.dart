import 'dart:convert';
import 'dart:io';

import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';

/// File-backed [PreferencesRepository] using the same
/// `shared_preferences.json` layout the desktop plugin writes
/// (`flutter.<key>` → typed JSON value), so the app, the CLI and
/// profiles all agree on one format (PLAT-06).
///
/// Used when `QUICKGUI_PROFILE` selects a non-default data root —
/// the platform plugin cannot be redirected at runtime, so the
/// profile store is read/written directly. Reads are cheap (the map
/// is small) and writes are atomic via temp+rename, matching the
/// CLI's `_writePrefs`.
class JsonFilePreferencesRepository implements PreferencesRepository {
  JsonFilePreferencesRepository(this._file);

  final File _file;

  Future<Map<String, Object?>> _read() async {
    try {
      final decoded = jsonDecode(await _file.readAsString());
      return decoded is Map
          ? decoded.cast<String, Object?>()
          : <String, Object?>{};
    } catch (_) {
      return <String, Object?>{};
    }
  }

  Future<void> _write(Map<String, Object?> prefs) async {
    await _file.parent.create(recursive: true);
    final tmp = File('${_file.path}.quickgui-tmp');
    await tmp.writeAsString(jsonEncode(prefs), flush: true);
    await tmp.rename(_file.path);
  }

  @override
  Future<Object?> get(String key) async => (await _read())['flutter.$key'];

  @override
  Future<void> set(String key, Object? value) async {
    final prefs = await _read();
    prefs['flutter.$key'] = value;
    await _write(prefs);
  }

  @override
  Future<void> remove(String key) async {
    final prefs = await _read();
    if (!prefs.containsKey('flutter.$key')) return;
    prefs.remove('flutter.$key');
    await _write(prefs);
  }
}
