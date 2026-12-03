@Tags(['golden'])
library;

import 'dart:io';

import 'package:alchemist/alchemist.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/theme/app_theme.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/features/settings/presentation/settings_page.dart';
import 'package:quickgui/features/settings/providers/settings_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_backend_preflight.dart';
import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// Visual lock for the settings page — including the theme tri-state
/// SegmentedButton (QG-UX-001), the densest control surface in the
/// app. Light/dark plus a 150% text-scale scenario so reflows of the
/// sectioned layout are caught by pixels, not by eye.
final Directory _goldVmDir = Directory(
  Platform.environment['QUICKGUI_GOLDEN_DIR'] ?? '/tmp/qg_golden_settings',
);

void _resetVmDir() {
  if (_goldVmDir.existsSync()) _goldVmDir.deleteSync(recursive: true);
  _goldVmDir.createSync(recursive: true);
  Directory.current = _goldVmDir;
}

Widget _app({required bool dark, TextScaler? textScaler}) => ProviderScope(
  overrides: [
    backendProvider.overrideWithValue(
      FakeVirtualizationBackend()
        ..available = true
        ..vms = const ['ubuntu-24.04'],
    ),
    hostProbeProvider.overrideWithValue(FakeHostProbe()),
    backendPreflightProbeProvider.overrideWithValue(
      FakeBackendPreflightProbe(),
    ),
    preferencesRepositoryProvider.overrideWithValue(
      FakePreferencesRepository(),
    ),
    initialSettingsProvider.overrideWithValue(
      SettingsState(
        themeMode: dark ? AppThemePreference.dark : AppThemePreference.light,
        locale: 'es',
      ),
    ),
  ],
  child: testApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: textScaler == null
        ? const SettingsPage()
        : MediaQuery(
            data: MediaQueryData(textScaler: textScaler),
            child: const SettingsPage(),
          ),
  ),
);

void main() {
  const size = BoxConstraints.tightFor(width: 852, height: 819);

  setUpAll(() async {
    _resetVmDir();
    await TestLocalizationsDelegate.preload();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => null,
        );
  });

  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    goldenTest(
      'settings page ($theme)',
      fileName: 'settings_page_$theme',
      builder: () => GoldenTestGroup(
        columns: 1,
        children: [
          GoldenTestScenario(
            name: 'sections',
            constraints: size,
            child: _app(dark: dark),
          ),
        ],
      ),
    );
  }

  goldenTest(
    'settings page (light) at 150% text scale',
    fileName: 'settings_page_textscale',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: [
        GoldenTestScenario(
          name: 'textscale150',
          constraints: size,
          child: _app(dark: false, textScaler: const TextScaler.linear(1.5)),
        ),
      ],
    ),
  );
}
