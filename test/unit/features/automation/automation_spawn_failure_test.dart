import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/domain/automation_run.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../../support/fakes/fake_automation_backend.dart';
import '../../../support/fakes/fake_preferences_repository.dart';

/// A spawn that throws (missing quickprovision binary, EACCES, …)
/// happens after the activity op is registered and — for start/attach
/// — after an optimistic run is shown. The failure must close the op
/// out instead of leaving a phantom queued entry and a "running" run
/// that will never emit events.
void main() {
  late Directory workDir;
  late ProviderContainer container;
  late FakeAutomationBackend backend;

  AutomationController ctl() =>
      container.read(automationControllerProvider.notifier);

  AutomationUiState ui() => container.read(automationControllerProvider);

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('aut-spawn-');
    backend = FakeAutomationBackend()..spawnError = Exception('no engine');
    container = ProviderContainer(
      overrides: [
        automationBackendProvider.overrideWithValue(backend),
        preferencesRepositoryProvider.overrideWithValue(
          FakePreferencesRepository(),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await workDir.delete(recursive: true);
    });
  });

  test('a failed start spawn fails the op and the run', () async {
    const profile = AutomationProfile(os: 'alpine', release: '3.21');
    await expectLater(
      ctl().start(profile, workDir.path),
      throwsA(isA<Exception>()),
    );
    // No phantom active op — the running-count badge must not stick.
    expect(container.read(activityProvider).active, isEmpty);
    // The failure is recorded in history, not lost.
    final history = container.read(activityProvider).history;
    expect(history, hasLength(1));
    expect(history.single.status, OperationStatus.failed);
    // The optimistic run must not look "running" forever.
    expect(ui().run?.status, AutomationRunStatus.failed);
  });
}
