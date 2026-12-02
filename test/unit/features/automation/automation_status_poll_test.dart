import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/application/ports/automation_backend.dart';
import 'package:quickgui/features/automation/domain/automation_run.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../../support/fakes/fake_automation_backend.dart';
import '../../../support/fakes/fake_preferences_repository.dart';

/// The 3 s status timer fires `unawaited(_pollStatus)` — a wedged
/// `quickprovision status` must not pile up processes: overlapping
/// polls collapse into the one already in flight.
void main() {
  late Directory workDir;
  late ProviderContainer container;
  late FakeAutomationBackend backend;

  AutomationController ctl() =>
      container.read(automationControllerProvider.notifier);

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('aut-poll-');
    backend = FakeAutomationBackend();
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

  test('overlapping status polls collapse into one in-flight call', () async {
    final hang = Completer<AutomationOpStatus?>();
    backend.statusHang = hang.future;
    final run = AutomationRun()
      ..opId = 'op-1'
      ..vmDir = '/tmp/vm'
      ..status = AutomationRunStatus.running;

    unawaited(ctl().refreshStatus(run));
    unawaited(ctl().refreshStatus(run));
    // Let both invocations reach the backend call.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(backend.calls.where((c) => c.startsWith('status:')), hasLength(1));

    hang.complete(null);
    await pumpEventQueue();
  });
}
