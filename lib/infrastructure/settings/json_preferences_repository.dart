import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';

import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';
import 'package:quickgui/core/io/atomic_file_io.dart';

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
    final String raw;
    try {
      // Sync IO: the prefs file is KB-scale and read on the UI
      // thread at bootstrap anyway — async here only made
      // the real implementation untestable under FakeAsync.
      raw = _file.readAsStringSync();
    } catch (_) {
      // Missing or unreadable file — the normal first-run case.
      return <String, Object?>{};
    }
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map
          ? decoded.cast<String, Object?>()
          : <String, Object?>{};
    } catch (_) {
      // QGUI-P0-061 corrupt-data recovery: a file that exists but does
      // not parse is corruption, not emptiness. Silently treating it as
      // empty would lose every setting AND let the next write destroy
      // the evidence. Quarantine the file instead — the user starts
      // fresh but nothing is destroyed unrecoverably.
      await _quarantineCorrupt(raw);
      return <String, Object?>{};
    }
  }

  /// Renames the unreadable file aside so recovery is possible by
  /// hand, exactly once — after the rename the original path no longer
  /// exists, so later reads take the normal absent-file branch. A
  /// failed quarantine (race, permissions) must not sink the read:
  /// corruption recovery degrades to the old silent-empty behaviour
  /// rather than crashing the app at startup.
  Future<void> _quarantineCorrupt(String raw) async {
    try {
      final stamp = clock.now().toUtc().toIso8601String().replaceAll(':', '-');
      _file.renameSync('${_file.path}.corrupt-$stamp');
      AppLog.preferences.warning(
        'preferences file was corrupt (${raw.length} bytes) — quarantined '
        'to ${_file.path}.corrupt-$stamp; starting with fresh settings',
      );
    } catch (_) {}
  }

  Future<void> _write(Map<String, Object?> prefs) async {
    _file.parent.createSync(recursive: true);
    writeStringAtomicSync(_file.path, jsonEncode(prefs));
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

  @override
  Future<Set<String>> keys() async => {
    for (final stored in (await _read()).keys)
      if (stored.startsWith('flutter.')) stored.substring('flutter.'.length),
  };
}
