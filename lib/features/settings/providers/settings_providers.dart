import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/infrastructure/app_paths.dart';
import 'package:quickgui/features/settings/application/update_settings.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

/// Settings loaded before `runApp` (see main.dart) so the first frame
/// already has the right theme and locale.
final Provider<SettingsState> initialSettingsProvider = Provider<SettingsState>(
  (ref) => const SettingsState(),
);

/// App settings state + mutations; every change is persisted.
class SettingsController extends Notifier<SettingsState> {
  @override
  SettingsState build() => ref.read(initialSettingsProvider);

  void setThemeMode(AppThemePreference mode) =>
      _update(state.copyWith(themeMode: mode));

  void setLocale(String locale) => _update(state.copyWith(locale: locale));

  /// Replaces the in-memory snapshot with the persisted one — the
  /// settings-backup restore writes keys behind the controller's
  /// back (QGUI-P1-063). Does not persist: the store already holds
  /// exactly these values, and writing them back would only race
  /// the restore.
  void applyRestored(SettingsState restored) {
    if (restored != state) state = restored;
  }

  void _update(SettingsState next) {
    if (next == state) return;
    state = next;
    unawaitedLogged(
      UpdateSettings(ref.read(preferencesRepositoryProvider))(next),
      AppLog.preferences,
      'persist settings',
    );
  }
}

final NotifierProvider<SettingsController, SettingsState> settingsProvider =
    NotifierProvider<SettingsController, SettingsState>(SettingsController.new);

/// Directory holding the automatic settings-backup snapshots
/// (QGUI-P1-063) — overridable in tests so the backup dialogs never
/// touch the real app-data tree.
final settingsBackupsDirProvider = Provider<Directory>(
  (ref) => Directory(p.join(appDataDir(), 'settings-backups')),
);
