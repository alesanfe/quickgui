import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/settings/application/load_settings.dart';
import 'package:quickgui/features/settings/domain/ui_preferences.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/features/settings/providers/settings_providers.dart';

import '../../../support/fakes/fake_preferences_repository.dart';

void main() {
  const supported = ['en', 'es', 'fr', 'pt_BR'];

  group('SettingsState.normalizeLocale', () {
    test('strips the encoding and keeps an exact match', () {
      expect(SettingsState.normalizeLocale('pt_BR.UTF-8', supported), 'pt_BR');
    });
    test('falls back to the language code', () {
      expect(SettingsState.normalizeLocale('es_ES.UTF-8', supported), 'es');
    });
    test('falls back to en for unsupported locales', () {
      expect(SettingsState.normalizeLocale('xx_YY', supported), 'en');
    });
    test('exposes language and country codes', () {
      const s = SettingsState(locale: 'pt_BR');
      expect(s.languageCode, 'pt');
      expect(s.countryCode, 'BR');
      expect(const SettingsState().countryCode, isNull);
    });
  });

  group('LoadSettings themeMode', () {
    Future<SettingsState> load(FakePreferencesRepository prefs) async {
      final r = await LoadSettings(
        prefs,
        supportedLocales: supported,
        systemLocale: 'en_US.UTF-8',
      )();
      return (r as Ok<SettingsState>).value;
    }

    test('defaults to system when nothing is stored (new install)', () async {
      final s = await load(FakePreferencesRepository());
      expect(s.themeMode, AppThemePreference.system);
    });

    test('migrates legacy bool true to dark', () async {
      final prefs = FakePreferencesRepository()
        ..store[SettingsKeys.darkMode] = true;
      expect((await load(prefs)).themeMode, AppThemePreference.dark);
    });

    test('migrates legacy bool false to light (visible choice kept)', () async {
      final prefs = FakePreferencesRepository()
        ..store[SettingsKeys.darkMode] = false;
      expect((await load(prefs)).themeMode, AppThemePreference.light);
    });

    test('reads persisted enum names', () async {
      for (final (raw, expected) in const [
        ('system', AppThemePreference.system),
        ('light', AppThemePreference.light),
        ('dark', AppThemePreference.dark),
      ]) {
        final prefs = FakePreferencesRepository()
          ..store[SettingsKeys.darkMode] = raw;
        expect((await load(prefs)).themeMode, expected, reason: raw);
      }
    });

    test('unknown stored values fall back to system', () async {
      final prefs = FakePreferencesRepository()
        ..store[SettingsKeys.darkMode] = 'neon';
      expect((await load(prefs)).themeMode, AppThemePreference.system);
    });
  });

  group('LoadSettings', () {
    test('reads persisted values', () async {
      final prefs = FakePreferencesRepository()
        ..store[SettingsKeys.darkMode] = 'dark'
        ..store[SettingsKeys.locale] = 'fr';
      final r = await LoadSettings(
        prefs,
        supportedLocales: supported,
        systemLocale: 'en_US.UTF-8',
      )();
      expect(
        (r as Ok<SettingsState>).value,
        const SettingsState(themeMode: AppThemePreference.dark, locale: 'fr'),
      );
    });

    test('uses the normalised system locale when nothing is stored', () async {
      final r = await LoadSettings(
        FakePreferencesRepository(),
        supportedLocales: supported,
        systemLocale: 'es_MX.UTF-8',
      )();
      expect((r as Ok<SettingsState>).value, const SettingsState(locale: 'es'));
    });
  });

  group('SettingsController', () {
    late FakePreferencesRepository prefs;
    late ProviderContainer container;

    setUp(() {
      prefs = FakePreferencesRepository();
      container = ProviderContainer(
        overrides: [
          preferencesRepositoryProvider.overrideWithValue(prefs),
          initialSettingsProvider.overrideWithValue(
            const SettingsState(locale: 'es'),
          ),
        ],
      );
      addTearDown(container.dispose);
    });

    test('starts from the initial settings', () {
      expect(container.read(settingsProvider).locale, 'es');
    });

    test('setThemeMode updates state and persists the enum name', () async {
      container
          .read(settingsProvider.notifier)
          .setThemeMode(AppThemePreference.dark);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(settingsProvider).themeMode,
        AppThemePreference.dark,
      );
      expect(prefs.store[SettingsKeys.darkMode], 'dark');
      expect(prefs.store[SettingsKeys.locale], 'es');
    });

    test('setLocale updates state and persists', () async {
      container.read(settingsProvider.notifier).setLocale('fr');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(settingsProvider).locale, 'fr');
      expect(prefs.store[SettingsKeys.locale], 'fr');
    });
  });

  group('resolveStartupView', () {
    test('restore wins with a valid persisted route', () {
      expect(
        resolveStartupView(
          configured: 'machines',
          restoreEnabled: true,
          lastRoute: 'activity',
        ),
        'activity',
      );
    });

    test('no persisted route falls back to the configured view, not home', () {
      // Regression: a fresh install (or a session that never
      // navigated) used to land on the dashboard even when the user
      // configured a different initial view.
      expect(
        resolveStartupView(
          configured: 'machines',
          restoreEnabled: true,
          lastRoute: null,
        ),
        'machines',
      );
    });

    test('corrupt persisted routes fall back to the configured view', () {
      expect(
        resolveStartupView(
          configured: 'create',
          restoreEnabled: true,
          lastRoute: 'settings', // never a valid restore target
        ),
        'create',
      );
    });

    test('restore disabled ignores the persisted route entirely', () {
      expect(
        resolveStartupView(
          configured: 'home',
          restoreEnabled: false,
          lastRoute: 'activity',
        ),
        'home',
      );
    });
  });
}
