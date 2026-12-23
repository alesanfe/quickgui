import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/start_queue.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../../support/fakes/fake_host_probe.dart';
import '../../../support/fakes/fake_preferences_repository.dart';
import '../../../support/fakes/fake_virtualization_backend.dart';

void main() {
  late FakeVirtualizationBackend backend;
  late FakeHostProbe probe;
  late ProviderContainer container;

  setUp(() {
    backend = FakeVirtualizationBackend();
    probe = FakeHostProbe();
    container = ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        hostProbeProvider.overrideWithValue(probe),
        preferencesRepositoryProvider.overrideWithValue(
          FakePreferencesRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  /// Real event-loop delays — the queue processor is several async
  /// hops deep (inventory probe → gate → launch) in a plain test zone.
  Future<void> drain([int times = 4]) async {
    for (var i = 0; i < times; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
  }

  Future<void> untilHistory(bool Function(OperationHistoryEntry) test) async {
    for (var i = 0; i < 80; i++) {
      if (container.read(activityProvider).history.any(test)) return;
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    fail('history never gained the expected entry');
  }

  /// Saturates the cap: default maxRunningVms is 4.
  void saturateCap() {
    backend.inventoryResult = VmInventory({
      for (final n in ['a', 'b', 'c', 'd'])
        n: {'vm': n, 'state': 'running', 'ram': '1G'},
      'queued-vm': {'vm': 'queued-vm', 'state': 'stopped', 'ram': '1G'},
    });
  }

  AppOperation enqueue() {
    return container
        .read(startQueueProvider.notifier)
        .enqueue(vmName: 'queued-vm', confStem: 'queued-vm');
  }

  test('enqueue registers a positioned queued operation', () async {
    saturateCap();
    final op = enqueue();
    await drain(2);
    expect(container.read(startQueueProvider), hasLength(1));
    expect(op.state, isA<OperationQueued<Object?>>());
    expect(op.output, contains('Position 1'));
    // Cap saturated: no launch reached the backend.
    expect(backend.jsonCalls.where((c) => c.first == 'start'), isEmpty);
  });

  test('admitted start launches when capacity frees', () async {
    saturateCap();
    final op = enqueue();
    await drain(2);
    expect(backend.jsonCalls.where((c) => c.first == 'start'), isEmpty);
    // Free capacity: one of the running machines stops.
    backend.inventoryResult = VmInventory({
      for (final n in ['a', 'b', 'c'])
        n: {'vm': n, 'state': 'running', 'ram': '1G'},
      'queued-vm': {'vm': 'queued-vm', 'state': 'stopped', 'ram': '1G'},
    });
    backend.jsonResponses['start'] = const {'success': true};
    await container.read(startQueueProvider.notifier).processNow();
    await drain(6);
    expect(container.read(startQueueProvider), isEmpty);
    expect(backend.jsonCalls.where((c) => c.first == 'start'), isNotEmpty);
    await untilHistory((e) => e.kind == OperationKind.start);
    expect(
      container
          .read(activityProvider)
          .history
          .firstWhere((e) => e.kind == OperationKind.start)
          .status,
      OperationStatus.succeeded,
    );
    expect(op.state, isA<OperationSucceeded<Object?>>());
  });

  test('dequeue cancels the operation and frees the slot', () async {
    saturateCap();
    final op = enqueue();
    await drain(2);
    container.read(startQueueProvider.notifier).dequeue(op.id);
    expect(container.read(startQueueProvider), isEmpty);
    expect(op.state, isA<OperationCancelled<Object?>>());
  });

  test('cancelling the operation dequeues the entry', () async {
    saturateCap();
    final op = enqueue();
    await drain(2);
    await op.onCancel?.call();
    await drain(1);
    expect(container.read(startQueueProvider), isEmpty);
  });

  test('move reprioritises and updates positions', () async {
    backend.inventoryResult = VmInventory({
      for (final n in ['a', 'b', 'c', 'd'])
        n: {'vm': n, 'state': 'running', 'ram': '1G'},
      'first': {'vm': 'first', 'state': 'stopped', 'ram': '1G'},
      'second': {'vm': 'second', 'state': 'stopped', 'ram': '1G'},
    });
    final first = container
        .read(startQueueProvider.notifier)
        .enqueue(vmName: 'first', confStem: 'first');
    final second = container
        .read(startQueueProvider.notifier)
        .enqueue(vmName: 'second', confStem: 'second');
    await drain(2);
    expect(first.output, contains('Position 1'));
    expect(second.output, contains('Position 2'));

    container.read(startQueueProvider.notifier).move(second.id, -1);
    expect(container.read(startQueueProvider).map((e) => e.vmName), [
      'second',
      'first',
    ]);
    expect(second.output, contains('Position 1'));
    expect(first.output, contains('Position 2'));
  });

  test('a machine already running completes without launching', () async {
    backend.inventoryResult = VmInventory({
      'queued-vm': {'vm': 'queued-vm', 'state': 'running', 'ram': '1G'},
    });
    final op = enqueue();
    await drain(6);
    expect(container.read(startQueueProvider), isEmpty);
    expect(op.state, isA<OperationSucceeded<Object?>>());
    expect(backend.jsonCalls.where((c) => c.first == 'start'), isEmpty);
  });

  test('a machine that vanishes fails with vm.gone', () async {
    // Empty inventory: the machine is not registered anywhere.
    backend.inventoryResult = VmInventory(const {});
    final op = enqueue();
    await drain(6);
    expect(container.read(startQueueProvider), isEmpty);
    expect(op.state, isA<OperationFailed<Object?>>());
    expect((op.state as OperationFailed).code, 'vm.gone');
  });

  test('memory-blocked head stays queued across ticks', () async {
    backend.inventoryResult = VmInventory({
      'queued-vm': {'vm': 'queued-vm', 'state': 'stopped', 'ram': '8G'},
    });
    // Host has 4G available — an 8G guest can never fit under the
    // default 2G reserve.
    probe.availableMemoryBytes = 4 * 1024 * 1024 * 1024;
    final op = enqueue();
    await container.read(startQueueProvider.notifier).processNow();
    await drain(2);
    await container.read(startQueueProvider.notifier).processNow();
    await drain(2);
    expect(container.read(startQueueProvider), hasLength(1));
    expect(op.state, isA<OperationQueued<Object?>>());
    expect(backend.jsonCalls.where((c) => c.first == 'start'), isEmpty);
  });

  test('failed launch surfaces as a failed operation', () async {
    backend.inventoryResult = VmInventory({
      'queued-vm': {'vm': 'queued-vm', 'state': 'stopped', 'ram': '1G'},
    });
    probe.availableMemoryBytes = 64 * 1024 * 1024 * 1024;
    // The backend refuses the launch itself (spawn failure).
    backend.jsonErrors['start'] = const AppFailure(
      AppFailureKind.processGone,
      'SPAWN_FAILED',
      'qemu missing',
    );
    final op = enqueue();
    await drain(8);
    expect(container.read(startQueueProvider), isEmpty);
    expect(op.state, isA<OperationFailed<Object?>>());
  });
}
