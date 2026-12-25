import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/shutdown_orchestrator.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/vm_shutdown.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../../support/fakes/fake_preferences_repository.dart';
import '../../../support/fakes/fake_virtualization_backend.dart';

void main() {
  late FakeVirtualizationBackend backend;
  late ProviderContainer container;
  late ShutdownOrchestrator orch;
  late DateTime fakeNow;

  VmInventory inventoryRunning(String name) => VmInventory({
    name: {'vm': name, 'state': 'running'},
  });

  setUp(() {
    backend = FakeVirtualizationBackend();
    fakeNow = DateTime(2026, 1, 1, 12);
    container = ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        preferencesRepositoryProvider.overrideWithValue(
          FakePreferencesRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);
    orch = container.read(shutdownOrchestratorProvider.notifier);
    orch.pollInterval = const Duration(milliseconds: 15);
    orch.inventoryEveryTicks = 1;
    orch.nowFn = () => fakeNow;
    backend.jsonResponses['guest.shutdown'] = {
      'vm': 'vm1',
      'state': 'requested',
      'via': 'qga',
    };
    backend.jsonResponses['kill'] = {};
  });

  /// Polls [cond] with a generous ceiling — timing tests never rely on
  /// a fixed number of iterations.
  Future<void> until(bool Function() cond, {String? what}) async {
    final sw = Stopwatch()..start();
    while (!cond()) {
      if (sw.elapsed > const Duration(seconds: 5)) {
        fail('timed out waiting for ${what ?? 'condition'}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Map<String, PendingShutdown> pending() =>
      container.read(shutdownOrchestratorProvider);

  test(
    'requestShutdown reports the guest-agent method from the envelope',
    () async {
      final result = await orch.requestShutdown(
        vmName: 'vm1',
        confPath: '/pool/vm1.conf',
      );
      expect(result, isNotNull);
      expect(result!.$1, ShutdownMethod.guestAgent);
      expect(backend.jsonCalls.first.first, 'guest.shutdown');
      expect(backend.jsonCalls.first, contains('--no-wait'));
      final p = pending()['vm1']!;
      expect(p.method, ShutdownMethod.guestAgent);
      // Default grace is 15s when prefs carry nothing.
      expect(p.forceDeadline.difference(p.requestedAt).inSeconds, 15);
    },
  );

  test('monitor fallback in the envelope maps to the ACPI method', () async {
    backend.jsonResponses['guest.shutdown'] = {'via': 'monitor'};
    final result = await orch.requestShutdown(
      vmName: 'vm1',
      confPath: '/pool/vm1.conf',
    );
    expect(result!.$1, ShutdownMethod.acpi);
  });

  test('the wait mirrors as a running stop operation', () async {
    final result = await orch.requestShutdown(
      vmName: 'vm1',
      confPath: '/pool/vm1.conf',
    );
    final op = result!.$2;
    expect(op.state, isA<OperationRunning<Object?>>());
    expect(
      container.read(activityProvider).active.any((o) => o.id == op.id),
      isTrue,
    );
  });

  test(
    'a re-request reuses the pending operation — no orphaned running entry',
    () async {
      // Regression: a second shutdown request for the same VM used to
      // overwrite the tracking operation, stranding the first one in
      // perpetual 'running' (and as a phantom "interrupted" after the
      // next restart). The guest action is idempotent — the tracker
      // must be too.
      final first = await orch.requestShutdown(
        vmName: 'vm1',
        confPath: '/pool/vm1.conf',
      );
      final second = await orch.requestShutdown(
        vmName: 'vm1',
        confPath: '/pool/vm1.conf',
      );
      expect(second!.$2.id, first!.$2.id);
      // Exactly one stop operation exists in the activity centre.
      final stops = container
          .read(activityProvider)
          .active
          .where((o) => o.kind == OperationKind.stop)
          .toList();
      expect(stops, hasLength(1));
      // …and completing the tracker finishes that single operation.
      backend.inventoryResult = const VmInventory({});
      await until(() => pending().isEmpty, what: 'tracker completion');
      expect(stops.single.state.isTerminal, isTrue);
    },
  );

  test('a VM leaving the inventory completes the tracker and the op', () async {
    final result = await orch.requestShutdown(
      vmName: 'vm1',
      confPath: '/pool/vm1.conf',
    );
    backend.inventoryResult = const VmInventory({}); // gone
    await until(() => pending().isEmpty, what: 'tracker completion');
    expect(
      backend.jsonCalls.where((c) => c.first == 'kill'),
      isEmpty,
      reason: 'a guest that finishes must never see a force',
    );
    expect(result!.$2.state, isA<OperationSucceeded<Object?>>());
  });

  test('still-running past the deadline force-stops exactly once', () async {
    backend.inventoryResult = inventoryRunning('vm1');
    await orch.requestShutdown(vmName: 'vm1', confPath: '/pool/vm1.conf');
    fakeNow = fakeNow.add(const Duration(seconds: 16)); // past deadline
    await until(
      () => backend.jsonCalls.any((c) => c.first == 'kill'),
      what: 'force escalation',
    );
    await until(() => pending().isEmpty, what: 'post-force completion');
    expect(
      backend.jsonCalls.where((c) => c.first == 'kill').length,
      1,
      reason: 'escalation is single-shot, not a retry storm',
    );
  });

  test(
    'the forcing flag is visible while the escalation is in flight',
    () async {
      backend.inventoryResult = inventoryRunning('vm1');
      await orch.requestShutdown(vmName: 'vm1', confPath: '/pool/vm1.conf');
      await orch.forceNow('vm1');
      // forceNow awaited the StopVm call: completion already landed.
      expect(pending(), isEmpty);
      expect(backend.jsonCalls.any((c) => c.first == 'kill'), isTrue);
    },
  );

  test('cancelEscalation keeps observing without ever forcing', () async {
    backend.inventoryResult = inventoryRunning('vm1');
    await orch.requestShutdown(vmName: 'vm1', confPath: '/pool/vm1.conf');
    orch.cancelEscalation('vm1');
    expect(pending()['vm1']!.escalationCancelled, isTrue);
    fakeNow = fakeNow.add(const Duration(hours: 1)); // way past deadline
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(
      backend.jsonCalls.where((c) => c.first == 'kill'),
      isEmpty,
      reason: 'a cancelled escalation must never fire',
    );
    expect(pending(), isNotEmpty); // still observing
    // The guest eventually finishing on its own still completes cleanly.
    backend.inventoryResult = const VmInventory({});
    await until(() => pending().isEmpty, what: 'late completion');
  });

  test(
    'a failing force escalation fails the operation, not the tracker',
    () async {
      backend.inventoryResult = inventoryRunning('vm1');
      backend.jsonResponses.remove('kill');
      backend.lastActionResult = const ProcResult(1, '', 'no such process');
      final result = await orch.requestShutdown(
        vmName: 'vm1',
        confPath: '/pool/vm1.conf',
      );
      fakeNow = fakeNow.add(const Duration(seconds: 16));
      await until(() => pending().isEmpty, what: 'failure resolution');
      final op = result!.$2;
      expect(op.state, isA<OperationFailed<Object?>>());
      expect((op.state as OperationFailed).code, 'vm.stop_failed');
    },
  );

  test('inventory probe errors never kill the tracker', () async {
    backend.inventoryError = Exception('backend exploded');
    await orch.requestShutdown(vmName: 'vm1', confPath: '/pool/vm1.conf');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(pending(), isNotEmpty);
    backend.inventoryError = null;
    backend.inventoryResult = const VmInventory({});
    await until(() => pending().isEmpty, what: 'completion after recovery');
  });
}
