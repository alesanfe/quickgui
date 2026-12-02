import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';

/// Use case: load persisted app settings, normalising the locale against
/// the locales quickgui ships translations for.
class LoadSettings {
  LoadSettings(
    this._prefs, {
    required this.supportedLocales,
    required this.systemLocale,
  });
  final PreferencesRepository _prefs;
  final List<String> supportedLocales;
  final String systemLocale;

  Future<Result<SettingsState>> call() async {
    final raw = await _prefs.get(SettingsKeys.darkMode);
    final locale = await _prefs.get(SettingsKeys.locale);
    return Ok(
      SettingsState(
        // QG-UX-001 migration: the legacy key stored a bool. Preserve
        // the visible choice (true→dark, false→light); a missing key
        // means a new install and defaults to following the OS.
        themeMode: _themeModeFrom(raw),
        locale: SettingsState.normalizeLocale(
          locale is String ? locale : systemLocale,
          supportedLocales,
        ),
      ),
    );
  }
}

/// Resolves the persisted `themeMode` value: legacy bool → mapped
/// preference, enum name → itself, anything else → system default.
AppThemePreference _themeModeFrom(Object? raw) {
  if (raw is bool) {
    return raw ? AppThemePreference.dark : AppThemePreference.light;
  }
  if (raw is String) {
    return AppThemePreference.values.asNameMap()[raw] ??
        AppThemePreference.system;
  }
  return AppThemePreference.system;
}
