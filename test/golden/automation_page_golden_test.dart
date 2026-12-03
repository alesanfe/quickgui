@Tags(['golden'])
library;

import 'dart:async';
import 'dart:io';

import 'package:alchemist/alchemist.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/theme/app_theme.dart';
import 'package:quickgui/features/automation/presentation/automation_page.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_automation_backend.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/harness/test_app.dart';

/// Visual lock for the automation profile form — the newest feature
/// surface, previously without any pixel coverage. The workdir
/// provider stays gated on a never-completing future so the page's
/// own listener never fires a scan (real directory IO does not
/// complete in the test zone); the golden is the idle form.
final Directory _goldVmDir = Directory(
  Platform.environment['QUICKGUI_GOLDEN_DIR'] ?? '/tmp/qg_golden_automation',
);

Widget _app({required bool dark, required Future<String> workDir}) =>
    ProviderScope(
      overrides: [
        automationBackendProvider.overrideWithValue(FakeAutomationBackend()),
        automationAvailableProvider.overrideWith((ref) async => true),
        automationWorkDirProvider.overrideWith((ref) => workDir),
        preferencesRepositoryProvider.overrideWithValue(
          FakePreferencesRepository(),
        ),
        osCatalogueProvider.overrideWithValue(
          Future.value([
            OperatingSystem('Test OS', 'testos')..versions.add(Version('1.0')),
          ]),
        ),
        osIconsProvider.overrideWithValue(const {}),
      ],
      child: testApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        home: const AutomationPage(),
      ),
    );

void main() {
  const size = BoxConstraints.tightFor(width: 852, height: 819);

  setUpAll(() async {
    if (_goldVmDir.existsSync()) _goldVmDir.deleteSync(recursive: true);
    _goldVmDir.createSync(recursive: true);
    Directory.current = _goldVmDir;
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
      'automation page ($theme)',
      fileName: 'automation_page_$theme',
      builder: () => GoldenTestGroup(
        columns: 1,
        children: [
          GoldenTestScenario(
            name: 'profile_form',
            constraints: size,
            child: _app(dark: dark, workDir: Completer<String>().future),
          ),
        ],
      ),
    );
  }
}
