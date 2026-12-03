@Tags(['golden'])
library;

import 'dart:io';

import 'package:alchemist/alchemist.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/theme/app_theme.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_preferences_repository.dart';
import '../support/harness/test_app.dart';

/// Visual lock for the activity centre — operation history in mixed
/// states (succeeded/failed/cancelled, retryable failure). Entries
/// use now-anchored timestamps so the relative-time labels render
/// identically on every run (same contract as the widget tests).
final Directory _goldVmDir = Directory(
  Platform.environment['QUICKGUI_GOLDEN_DIR'] ?? '/tmp/qg_golden_activity',
);

String _entry({
  required String kind,
  required String status,
  String target = 'vm',
  bool retryable = false,
  String code = 'X',
}) {
  final end = DateTime.now().toUtc();
  final start = end.subtract(const Duration(minutes: 5));
  final r = retryable ? ',"retryable":true,"failureCode":"$code"' : '';
  return '{"kind":"$kind","target":"$target","startedAt":'
      '"${start.toIso8601String()}","completedAt":'
      '"${end.toIso8601String()}","status":"$status",'
      '"message":"m"$r}';
}

Widget _app({required bool dark}) => ProviderScope(
  overrides: [
    preferencesRepositoryProvider.overrideWithValue(
      FakePreferencesRepository()
        ..store['activityHistory'] = [
          _entry(kind: 'start', status: 'succeeded', target: 'ubuntu-24.04'),
          _entry(
            kind: 'automation',
            status: 'failed',
            target: 'dev-machine',
            retryable: true,
            code: 'quickprovision.guest_exec',
          ),
          _entry(kind: 'delete', status: 'cancelled', target: 'old-vm'),
          _entry(kind: 'download', status: 'succeeded', target: 'debian-12'),
        ],
    ),
  ],
  child: testApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: const ActivityPage(),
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
      'activity page ($theme)',
      fileName: 'activity_page_$theme',
      builder: () => GoldenTestGroup(
        columns: 1,
        children: [
          GoldenTestScenario(
            name: 'history_mixed',
            constraints: size,
            child: _app(dark: dark),
          ),
        ],
      ),
    );
  }
}
