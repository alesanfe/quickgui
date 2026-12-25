import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import 'package:quickgui/features/machines/providers/backend_providers.dart';

import '../../../support/fakes/fake_host_probe.dart';
import '../../../support/fakes/fake_preferences_repository.dart';
import '../../../support/fakes/fake_virtualization_backend.dart';

import 'package:quickgui/features/machines/application/ports/proc.dart';

ProviderContainer _container(
  FakePreferencesRepository prefs, {
  FakeVirtualizationBackend? backend,
}) => ProviderContainer(
  overrides: [
    preferencesRepositoryProvider.overrideWithValue(prefs),
    if (backend != null) backendProvider.overrideWithValue(backend),
  ],
);

void main() {
  test('AppFailure maps to typed failed state and history entry', () async {
    final prefs = FakePreferencesRepository();
    final c = _container(prefs);
    addTearDown(c.dispose);
    final ctrl = c.read(activityProvider.notifier);

    await expectLater(
      ctrl.run(
        OperationKind.start,
        'vm1',
        (op) async => throw const AppFailure(
          AppFailureKind.timeout,
          'BACKEND_TIMEOUT',
          'Timed out',
          retryable: true,
        ),
      ),
      throwsA(isA<AppFailure>()),
    );

    final entry = c.read(activityProvider).history.single;
    expect(entry.status, OperationStatus.failed);
    expect(entry.failureCode, 'BACKEND_TIMEOUT');
    expect(entry.retryable, isTrue);
    expect(entry.message, 'Timed out');
  });

  test('non-zero exit records backend.exit_N code', () async {
    final prefs = FakePreferencesRepository();
    final c = _container(prefs);
    addTearDown(c.dispose);
    final ctrl = c.read(activityProvider.notifier);

    final r = await ctrl.run(
      OperationKind.stop,
      'vm1',
      (op) async => const ProcResult(3, '', 'boom'),
    );
    expect(r.exitCode, 3);
    final entry = c.read(activityProvider).history.single;
    expect(entry.status, OperationStatus.failed);
    expect(entry.failureCode, 'backend.exit_3');
    expect(entry.retryable, isFalse);
  });

  test('terminal ops reject further transitions', () async {
    final prefs = FakePreferencesRepository();
    final c = _container(prefs);
    addTearDown(c.dispose);
    final ctrl = c.read(activityProvider.notifier);

    final op = ctrl.start(OperationKind.export, 'vm1');
    ctrl.update(op, const OperationState.succeeded(null));
    ctrl.update(op, const OperationState.failed(code: 'x', message: 'late'));
    expect(
      c.read(activityProvider).history.single.status,
      OperationStatus.succeeded,
    );
  });

  test('interrupted ops restore as interrupted history', () async {
    final prefs = FakePreferencesRepository()
      ..store['activeOperations'] = [
        '{"kind":"download","target":"iso","startedAt":"2026-01-01T00:00:00.000Z","completedAt":"2026-01-01T00:01:00.000Z","status":"interrupted","message":""}',
      ];
    final c = _container(prefs);
    addTearDown(c.dispose);
    // Reading the provider once triggers build() (and the async
    // _restore()); the awaited preference calls then need real
    // event-loop turns to complete.
    c.read(activityProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final history = c.read(activityProvider).history;
    expect(history, isNotEmpty);
    expect(history.first.status, OperationStatus.interrupted);
  });

  test('history round-trips failureCode and retryable', () {
    final entry = OperationHistoryEntry(
      kind: OperationKind.delete,
      target: 'vm9',
      startedAt: DateTime.fromMillisecondsSinceEpoch(1000),
      completedAt: DateTime.fromMillisecondsSinceEpoch(2000),
      status: OperationStatus.failed,
      message: 'gone',
      failureCode: 'VM_NOT_FOUND',
    );
    final decoded = OperationHistoryEntry.fromJson(entry.toJson());
    expect(decoded?.failureCode, 'VM_NOT_FOUND');
    expect(decoded?.retryable, isFalse);
  });

  group('extended states', () {
    test('queued and paused are busy but not terminal', () {
      const queued = OperationState<void>.queued();
      const paused = OperationState<void>.paused(progress: 0.5);
      expect(queued.isBusy, isTrue);
      expect(queued.isTerminal, isFalse);
      expect(paused.isBusy, isTrue);
      expect(paused.isTerminal, isFalse);
    });

    test('interrupted is terminal but not failed', () {
      const interrupted = OperationState<void>.interrupted();
      expect(interrupted.isBusy, isFalse);
      expect(interrupted.isTerminal, isTrue);
    });

    test('markInterrupted records interrupted history, not failed', () {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      final op = ctrl.start(OperationKind.export, 'vm1');
      ctrl.markInterrupted(op);

      final entry = c.read(activityProvider).history.single;
      expect(entry.status, OperationStatus.interrupted);
      expect(c.read(activityProvider).active, isEmpty);
    });

    test('interrupted op rejects further transitions', () {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      final op = ctrl.start(OperationKind.resize, 'vm1');
      ctrl.markInterrupted(op);
      ctrl.update(op, const OperationState.succeeded(null));
      expect(
        c.read(activityProvider).history.single.status,
        OperationStatus.interrupted,
      );
    });
  });

  group('retry', () {
    test('retrySpec round-trips through history json', () {
      const spec = RetrySpec(
        command: 'pause',
        arguments: ['--vm', 'vm1.conf', '--pause'],
        idempotent: true,
      );
      final entry = OperationHistoryEntry(
        id: 'op1',
        kind: OperationKind.command,
        target: 'vm1',
        startedAt: DateTime.fromMillisecondsSinceEpoch(0),
        completedAt: DateTime.fromMillisecondsSinceEpoch(1),
        status: OperationStatus.failed,
        failureCode: 'BACKEND_TIMEOUT',
        retryable: true,
        retrySpec: spec,
      );
      final decoded = OperationHistoryEntry.fromJson(entry.toJson())!;
      expect(decoded.retrySpec?.command, 'pause');
      expect(decoded.retrySpec?.arguments, contains('--pause'));
      expect(decoded.retrySpec?.idempotent, isTrue);
      expect(decoded.canRetry, isTrue);
    });

    test('entries without a spec cannot be retried', () {
      final entry = OperationHistoryEntry(
        kind: OperationKind.delete,
        target: 'vm1',
        startedAt: DateTime.fromMillisecondsSinceEpoch(0),
        completedAt: DateTime.fromMillisecondsSinceEpoch(1),
        status: OperationStatus.failed,
        failureCode: 'VM_NOT_FOUND',
        retryable: true,
      );
      expect(entry.canRetry, isFalse);
    });

    test('plan-regenerating specs are refused by retry()', () async {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);
      final entry = OperationHistoryEntry(
        kind: OperationKind.delete,
        target: 'vm1',
        startedAt: DateTime.fromMillisecondsSinceEpoch(0),
        completedAt: DateTime.fromMillisecondsSinceEpoch(1),
        status: OperationStatus.failed,
        retryable: true,
        retrySpec: const RetrySpec(
          command: 'delete-vm',
          arguments: ['--vm', 'vm1.conf', '--delete-vm'],
          regeneratesPlan: true,
        ),
      );
      await expectLater(ctrl.retry(entry), throwsStateError);
    });
  });

  group('active-op persistence lineage', () {
    test(
      'persisted active ops carry id, retryOf and backendOperationId',
      () async {
        // Regression: the persistence used to rebuild the entry from
        // scratch, dropping the backend operation id — reconcile()
        // then had no registry path and every in-flight op stranded
        // as interrupted across the restart, even ones the backend
        // watched complete.
        final prefs = FakePreferencesRepository();
        final c = _container(prefs);
        addTearDown(c.dispose);
        final ctrl = c.read(activityProvider.notifier);
        final op = ctrl.start(
          OperationKind.start,
          'vm1',
          retryOf: 'original-op',
        );
        op.backendOperationId = 'backend-op-7';
        // Any state transition persists the active set.
        ctrl.update(op, const OperationState.running());
        await Future<void>.delayed(const Duration(milliseconds: 60));

        final raw = prefs.store[prefActiveOperations]! as List<String>;
        expect(raw, hasLength(1));
        final decoded = jsonDecode(raw.single) as Map<String, dynamic>;
        expect(decoded['id'], op.id);
        expect(decoded['retryOf'], 'original-op');
        expect(decoded['backendOperationId'], 'backend-op-7');
      },
    );

    test('restored orphans keep their lineage fields', () async {
      final now = DateTime.now().toUtc().toIso8601String();
      final entryJson =
          '{"id":"orphan-1","kind":"start","target":"vm1",'
          '"startedAt":"$now","completedAt":"$now",'
          '"status":"interrupted","message":"",'
          '"retryOf":"chain-root","backendOperationId":"backend-op-9"}';
      final prefs = FakePreferencesRepository()
        ..store[prefActiveOperations] = [entryJson];
      final backend = FakeVirtualizationBackend();
      final c = _container(prefs, backend: backend);
      addTearDown(c.dispose);
      c.read(activityProvider);
      await Future<void>.delayed(const Duration(milliseconds: 80));

      final orphan = c
          .read(activityProvider)
          .history
          .where((e) => e.status == OperationStatus.interrupted)
          .firstOrNull;
      expect(orphan, isNotNull);
      expect(orphan!.id, 'orphan-1');
      expect(orphan.retryOf, 'chain-root');
      expect(orphan.backendOperationId, 'backend-op-9');
    });
  });

  group('reconcile', () {
    test(
      'interrupted start resolves to succeeded when VM is running',
      () async {
        final prefs = FakePreferencesRepository();
        final backend = FakeVirtualizationBackend()
          ..states = {
            'vm1': {'name': 'vm1', 'state': 'running', 'pid': 42},
          };
        final c = _container(prefs, backend: backend);
        addTearDown(c.dispose);
        final ctrl = c.read(activityProvider.notifier);
        final op = ctrl.start(OperationKind.start, 'vm1');
        ctrl.markInterrupted(op);

        await ctrl.reconcile();

        expect(
          c.read(activityProvider).history.single.status,
          OperationStatus.succeeded,
        );
      },
    );

    test('interrupted op without evidence stays interrupted', () async {
      final prefs = FakePreferencesRepository();
      final backend = FakeVirtualizationBackend()
        ..states = {
          'vm1': {'name': 'vm1', 'state': 'stopped', 'pid': null},
        };
      final c = _container(prefs, backend: backend);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);
      final op = ctrl.start(OperationKind.start, 'vm1');
      ctrl.markInterrupted(op);

      await ctrl.reconcile();

      expect(
        c.read(activityProvider).history.single.status,
        OperationStatus.interrupted,
      );
    });

    test('reconcile resolves a pooled VM name to its pool conf stem', () async {
      // STO-04: history entries store the bare VM name, but
      // name-keyed backend calls only resolve against the primary
      // working dir — a pooled VM's ops must target its pool conf.
      final dir = Directory.systemTemp.createTempSync('qg-actpool-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final extra = Directory(p.join(dir.path, 'extra-pool'))..createSync();
      File(p.join(extra.path, 'pooled-vm.conf'))
          .writeAsStringSync('name="pooled-vm"\n');
      final host = FakeHostProbe()..dir = dir.path;
      final now = DateTime.now().toUtc().toIso8601String();
      final entryJson =
          '{"kind":"start","target":"pooled-vm",'
          '"startedAt":"$now","completedAt":"$now",'
          '"status":"interrupted","message":"",'
          '"backendOperationId":"op-1"}';
      final prefs = FakePreferencesRepository()
        ..store[prefExtraLibraryDirs] = jsonEncode([extra.path])
        ..store[prefActivityHistory] = [entryJson];
      final backend = FakeVirtualizationBackend();
      final c = ProviderContainer(
        overrides: [
          preferencesRepositoryProvider.overrideWithValue(prefs),
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
        ],
      );
      addTearDown(c.dispose);
      c.read(activityProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await c.read(libraryPoolsProvider.future);
      backend.opStatusTargets.clear();

      await c.read(activityProvider.notifier).reconcile();

      expect(backend.opStatusTargets, isNotEmpty);
      expect(backend.opStatusTargets.last, p.join(extra.path, 'pooled-vm'));
    });
  });

  group('failure lifecycle (QG-013)', () {
    OperationHistoryEntry entry({
      OperationStatus status = OperationStatus.failed,
      bool retryable = false,
      String? id,
      String? retryOf,
    }) => OperationHistoryEntry(
      id: id,
      kind: OperationKind.start,
      target: 'vm1',
      startedAt: DateTime.fromMillisecondsSinceEpoch(0),
      completedAt: DateTime.fromMillisecondsSinceEpoch(1),
      status: status,
      retryable: retryable,
      retryOf: retryOf,
    );

    test('failed-retryable starts as requiresAction', () async {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      await expectLater(
        ctrl.run(
          OperationKind.start,
          'vm1',
          (op) async => throw const AppFailure(
            AppFailureKind.timeout,
            'BACKEND_TIMEOUT',
            'Timed out',
            retryable: true,
          ),
        ),
        throwsA(isA<AppFailure>()),
      );

      final e = c.read(activityProvider).history.single;
      expect(e.lifecycle, OperationLifecycle.requiresAction);
      expect(e.requiresAction, isTrue);
    });

    test('non-retryable failure starts as permanentlyFailed', () async {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      await ctrl.run(
        OperationKind.start,
        'vm1',
        (op) async => const ProcResult(3, '', 'boom'),
      );

      final e = c.read(activityProvider).history.single;
      expect(e.status, OperationStatus.failed);
      expect(e.lifecycle, OperationLifecycle.permanentlyFailed);
      expect(e.requiresAction, isFalse);
    });

    test('interrupted starts as requiresAction', () {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);
      final op = ctrl.start(OperationKind.export, 'vm1');
      ctrl.markInterrupted(op);
      expect(
        c.read(activityProvider).history.single.lifecycle,
        OperationLifecycle.requiresAction,
      );
    });

    test('acknowledge and ignore transition lifecycle', () async {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);
      final op = ctrl.start(OperationKind.export, 'vm1');
      ctrl.markInterrupted(op);
      final e = c.read(activityProvider).history.single;

      ctrl.acknowledge(e);
      expect(
        c.read(activityProvider).history.single.lifecycle,
        OperationLifecycle.acknowledged,
      );
      ctrl.ignore(c.read(activityProvider).history.single);
      expect(
        c.read(activityProvider).history.single.lifecycle,
        OperationLifecycle.ignored,
      );
    });

    test('lifecycle round-trips through json', () {
      final e = entry(
        id: 'a',
        retryable: true,
      ).copyWith(lifecycle: OperationLifecycle.acknowledged);
      final decoded = OperationHistoryEntry.fromJson(e.toJson())!;
      expect(decoded.lifecycle, OperationLifecycle.acknowledged);
      // Entries persisted before the field existed derive a sensible
      // default from status+retryable.
      final legacy = OperationHistoryEntry.fromJson({
        'kind': 'start',
        'target': 'vm1',
        'startedAt': '2026-01-01T00:00:00.000Z',
        'completedAt': '2026-01-01T00:01:00.000Z',
        'status': 'failed',
        'message': '',
        'retryable': true,
      })!;
      expect(legacy.lifecycle, OperationLifecycle.requiresAction);
    });

    test('identical failures merge into one entry with a counter', () {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      for (var i = 0; i < 3; i++) {
        final op = ctrl.start(OperationKind.start, 'vm1');
        ctrl.update(
          op,
          const OperationState.failed(
            code: 'BACKEND_TIMEOUT',
            message: 'Timed out',
            retryable: true,
          ),
        );
      }
      final history = c.read(activityProvider).history;
      expect(history, hasLength(1));
      expect(history.single.occurrences, 3);
    });

    test('distinct failures are not merged', () {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      for (final code in ['A', 'B']) {
        final op = ctrl.start(OperationKind.start, 'vm1');
        ctrl.update(op, OperationState.failed(code: code, message: 'x'));
      }
      expect(c.read(activityProvider).history, hasLength(2));
    });
  });

  group('retry guards and lineage (QG-015)', () {
    const spec = RetrySpec(
      command: 'start',
      arguments: ['--vm', 'vm1.conf'],
      idempotent: true,
    );

    test('concurrent retry of same target is refused', () async {
      final prefs = FakePreferencesRepository();
      final backend = FakeVirtualizationBackend()
        ..jsonResponses['start'] = {'state': 'ok'};
      final c = _container(prefs, backend: backend);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      final entry = OperationHistoryEntry(
        id: 'orig',
        kind: OperationKind.start,
        target: 'vm1',
        startedAt: DateTime.fromMillisecondsSinceEpoch(0),
        completedAt: DateTime.fromMillisecondsSinceEpoch(1),
        status: OperationStatus.failed,
        retryable: true,
        retrySpec: spec,
      );
      // An unrelated op already in flight on the same target+kind
      // must block a second dispatch.
      ctrl.start(OperationKind.start, 'vm1');
      expect(ctrl.retryInFlight(entry), isTrue);
      await expectLater(ctrl.retry(entry), throwsStateError);
    });

    test('successful retry marks original recovered', () async {
      final prefs = FakePreferencesRepository();
      final backend = FakeVirtualizationBackend()
        ..jsonResponses['start'] = {'state': 'ok'};
      final c = _container(prefs, backend: backend);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      // Seed a retryable failure through the normal path — a typed
      // AppFailure with an idempotent spec.
      await expectLater(
        ctrl.run(
          OperationKind.start,
          'vm2',
          (op) async => throw const AppFailure(
            AppFailureKind.timeout,
            'BACKEND_TIMEOUT',
            'Timed out',
            retryable: true,
          ),
          retrySpec: spec,
        ),
        throwsA(isA<AppFailure>()),
      );
      final failed = c.read(activityProvider).history.single;
      expect(failed.canRetry, isTrue);
      expect(failed.lifecycle, OperationLifecycle.requiresAction);

      await ctrl.retry(failed);

      final orig = c
          .read(activityProvider)
          .history
          .firstWhere((e) => e.id == failed.id);
      expect(orig.lifecycle, OperationLifecycle.recovered);
      final attempt = c
          .read(activityProvider)
          .history
          .firstWhere((e) => e.retryOf == failed.id);
      expect(attempt.status, OperationStatus.succeeded);
      expect(ctrl.attemptNumber(attempt), 2);
      expect(ctrl.attemptNumber(orig), 1);
      // The retry attempt is never merged into the original failure.
      expect(
        c.read(activityProvider).history.where((e) => e.target == 'vm2'),
        hasLength(2),
      );
    });

    test('failed retry returns original to requiresAction', () async {
      final prefs = FakePreferencesRepository();
      final backend = FakeVirtualizationBackend()
        ..jsonErrors['start'] = const AppFailure(
          AppFailureKind.internal,
          'START_FAILED',
          'still broken',
        );
      final c = _container(prefs, backend: backend);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      await expectLater(
        ctrl.run(
          OperationKind.start,
          'vm1',
          (op) async => throw const AppFailure(
            AppFailureKind.timeout,
            'BACKEND_TIMEOUT',
            'Timed out',
            retryable: true,
          ),
          retrySpec: spec,
        ),
        throwsA(isA<AppFailure>()),
      );
      final failed = c.read(activityProvider).history.single;

      // The typed failure has no ProcResult — retry() rethrows the
      // AppFailure after restoring the original lifecycle, and the
      // failed attempt lands in history linked via retryOf.
      await expectLater(ctrl.retry(failed), throwsA(isA<AppFailure>()));
      final orig = c
          .read(activityProvider)
          .history
          .firstWhere((e) => e.id == failed.id);
      expect(orig.lifecycle, OperationLifecycle.requiresAction);
      final attempt = c
          .read(activityProvider)
          .history
          .firstWhere((e) => e.retryOf == failed.id);
      expect(attempt.status, OperationStatus.failed);
    });
  });

  group('activity filters (QG-014)', () {
    final now = DateTime.now();
    OperationHistoryEntry entry({
      OperationKind kind = OperationKind.start,
      String target = 'vm1',
      OperationStatus status = OperationStatus.failed,
      bool retryable = false,
      OperationLifecycle? lifecycle,
      Duration age = Duration.zero,
      String message = '',
      String? code,
    }) => OperationHistoryEntry(
      kind: kind,
      target: target,
      startedAt: now.subtract(age),
      completedAt: now.subtract(age),
      status: status,
      message: message,
      failureCode: code,
      retryable: retryable,
      lifecycle:
          lifecycle ??
          OperationLifecycle.forStatus(status, retryable: retryable),
    );

    test('matches by kind, target, status and free text', () {
      final e = entry(
        kind: OperationKind.snapshot,
        target: 'web-vm',
        message: 'disk full',
        code: 'LOW_SPACE',
      );
      expect(
        const ActivityFilter(kind: OperationKind.snapshot).matches(e, now),
        isTrue,
      );
      expect(
        const ActivityFilter(kind: OperationKind.clone).matches(e, now),
        isFalse,
      );
      expect(const ActivityFilter(target: 'web-vm').matches(e, now), isTrue);
      expect(const ActivityFilter(target: 'db-vm').matches(e, now), isFalse);
      expect(const ActivityFilter(query: 'disk full').matches(e, now), isTrue);
      expect(const ActivityFilter(query: 'low_space').matches(e, now), isTrue);
      expect(const ActivityFilter(query: 'network').matches(e, now), isFalse);
    });

    test('cancelled bucket groups cancelled and interrupted', () {
      expect(
        const ActivityFilter(status: OperationStatus.cancelled)
            .matches(entry(status: OperationStatus.interrupted), now),
        isTrue,
      );
      expect(
        const ActivityFilter(status: OperationStatus.failed)
            .matches(entry(status: OperationStatus.succeeded), now),
        isFalse,
      );
    });

    test('retryableOnly and requiresActionOnly', () {
      final retryable = entry(retryable: true);
      final plain = entry(status: OperationStatus.succeeded);
      expect(
        const ActivityFilter(retryableOnly: true).matches(retryable, now),
        isTrue,
      );
      expect(
        const ActivityFilter(retryableOnly: true).matches(plain, now),
        isFalse,
      );
      expect(
        const ActivityFilter(requiresActionOnly: true).matches(retryable, now),
        isTrue,
      );
      expect(
        const ActivityFilter(requiresActionOnly: true).matches(plain, now),
        isFalse,
      );
      // Acknowledged failures leave the requires-action bucket.
      final acked = entry(
        retryable: true,
        lifecycle: OperationLifecycle.acknowledged,
      );
      expect(
        const ActivityFilter(requiresActionOnly: true).matches(acked, now),
        isFalse,
      );
    });

    test('maxAge filters out older entries', () {
      final recent = entry(age: const Duration(minutes: 30));
      final old = entry(age: const Duration(days: 2));
      const filter = ActivityFilter(maxAge: Duration(hours: 1));
      expect(filter.matches(recent, now), isTrue);
      expect(filter.matches(old, now), isFalse);
    });

    test('isActive and json round-trip', () {
      const empty = ActivityFilter();
      expect(empty.isActive, isFalse);
      const filter = ActivityFilter(
        kind: OperationKind.snapshot,
        target: 'vm1',
        retryableOnly: true,
        requiresActionOnly: true,
        maxAge: Duration(hours: 24),
        query: 'oops',
      );
      expect(filter.isActive, isTrue);
      final decoded = ActivityFilter.fromJson(filter.toJson());
      expect(decoded.kind, OperationKind.snapshot);
      expect(decoded.target, 'vm1');
      expect(decoded.retryableOnly, isTrue);
      expect(decoded.requiresActionOnly, isTrue);
      expect(decoded.maxAge, const Duration(hours: 24));
      expect(decoded.query, 'oops');
    });
  });

  group('diagnostics (QG-015)', () {
    test('toDiagnosticLine carries stable metadata, no secrets', () {
      final entry = OperationHistoryEntry(
        id: 'op7',
        kind: OperationKind.start,
        target: 'vm1',
        startedAt: DateTime.fromMillisecondsSinceEpoch(1000),
        completedAt: DateTime.fromMillisecondsSinceEpoch(2000),
        status: OperationStatus.failed,
        failureCode: 'BACKEND_TIMEOUT',
        retryable: true,
        retryOf: 'op3',
        backendOperationId: 'op-123',
        retrySpec: const RetrySpec(
          command: 'start',
          arguments: ['--vm', 'vm1.conf'],
          idempotent: true,
        ),
      );
      final line = entry.toDiagnosticLine();
      expect(line, contains('kind=start'));
      expect(line, contains('target=vm1'));
      expect(line, contains('code=BACKEND_TIMEOUT'));
      expect(line, contains('retryOf=op3'));
      expect(line, contains('backendOp=op-123'));
      // RetrySpec argv is intentionally absent — logical command only.
      expect(line, isNot(contains('vm1.conf')));
      expect(line, isNot(contains('password')));
    });
  });

  group('retention policy (ACT-001)', () {
    OperationHistoryEntry histEntry({
      required Duration age,
      OperationStatus status = OperationStatus.succeeded,
      bool retryable = false,
    }) {
      final t = DateTime.now().subtract(age);
      return OperationHistoryEntry(
        kind: OperationKind.start,
        target: 'vm1',
        startedAt: t,
        completedAt: t,
        status: status,
        retryable: retryable,
      );
    }

    test('age window prunes old entries, preserves order', () {
      final now = DateTime.now();
      final entries = [
        histEntry(age: const Duration(days: 1)),
        histEntry(age: const Duration(days: 45)),
        histEntry(age: const Duration(days: 10)),
      ];
      final kept = applyActivityRetention(
        entries,
        maxEntries: 100,
        retentionDays: 30,
        now: now,
      );
      expect(kept, hasLength(2));
      expect(kept.first.completedAt, entries.first.completedAt);
      expect(kept.last.completedAt, entries.last.completedAt);
    });

    test('entries dated in the future survive pruning (clock skew)', () {
      // P1-072 clock changes: a machine clock that ran ahead when the
      // entry was written — or that jumped backwards since — produces
      // future timestamps. Negative age must never be "older than the
      // window"; erasing fresh evidence because the clock lies would
      // be the worst possible outcome.
      final now = DateTime.now();
      final future = histEntry(age: const Duration(days: -30));
      final ancient = histEntry(age: const Duration(days: 365));
      final kept = applyActivityRetention(
        [future, ancient],
        maxEntries: 100,
        retentionDays: 30,
        now: now,
      );
      expect(kept, hasLength(1));
      expect(kept.single.completedAt, future.completedAt);
    });

    test('ten thousand entries enforce the cap without quadratic cost', () {
      // P1-072 fast-event burst: the retention pass must stay linear
      // in the number of entries — a store that degrades quadratically
      // would freeze the app exactly when activity is heaviest.
      final now = DateTime.now();
      final entries = [
        for (var i = 0; i < 10000; i++) histEntry(age: Duration(minutes: i)),
      ];
      final sw = Stopwatch()..start();
      final kept = applyActivityRetention(
        entries,
        maxEntries: 500,
        retentionDays: 0,
        now: now,
      );
      sw.stop();
      expect(kept, hasLength(500));
      // Generous bound — the point is catching a quadratic blowup,
      // which would take seconds, not milliseconds.
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('entry cap applies after age pruning', () {
      final now = DateTime.now();
      final entries = [
        for (var i = 0; i < 10; i++) histEntry(age: Duration(days: i)),
      ];
      final kept = applyActivityRetention(
        entries,
        maxEntries: 3,
        retentionDays: 0,
        now: now,
      );
      expect(kept, hasLength(3));
      expect(kept.first, same(entries.first));
    });

    test('retentionDays 0 keeps everything; requiresAction not exempt', () {
      final now = DateTime.now();
      final ancient = histEntry(
        age: const Duration(days: 3650),
        status: OperationStatus.failed,
        retryable: true,
      );
      final kept = applyActivityRetention(
        [ancient],
        maxEntries: 100,
        retentionDays: 0,
        now: now,
      );
      expect(kept, hasLength(1));
      // With a window set, even unresolved failures expire — the
      // Settings copy states this explicitly.
      expect(
        applyActivityRetention(
          [ancient],
          maxEntries: 100,
          retentionDays: 30,
          now: now,
        ),
        isEmpty,
      );
    });

    test('configureRetention prunes state and persisted history', () async {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);
      c.read(activityProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      for (var i = 0; i < 5; i++) {
        ctrl.record(OperationKind.start, 'vm$i', success: true);
      }
      expect(c.read(activityProvider).history, hasLength(5));

      ctrl.configureRetention(days: 0, maxEntries: 2);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(c.read(activityProvider).history, hasLength(2));
      final persisted = prefs.store['activityHistory']! as List<dynamic>;
      expect(persisted, hasLength(2));
    });

    test('restore applies the persisted retention policy', () async {
      final old = DateTime.now().subtract(const Duration(days: 60));
      final stale = OperationHistoryEntry(
        kind: OperationKind.start,
        target: 'old-vm',
        startedAt: old,
        completedAt: old,
        status: OperationStatus.succeeded,
      ).toJson();
      final fresh = OperationHistoryEntry(
        kind: OperationKind.start,
        target: 'new-vm',
        startedAt: DateTime.now(),
        completedAt: DateTime.now(),
        status: OperationStatus.succeeded,
      ).toJson();
      final prefs = FakePreferencesRepository()
        ..store['activityHistory'] = [jsonEncode(stale), jsonEncode(fresh)]
        ..store['activityRetentionDays'] = 30;
      final c = _container(prefs);
      addTearDown(c.dispose);
      c.read(activityProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final history = c.read(activityProvider).history;
      expect(history, hasLength(1));
      expect(history.single.target, 'new-vm');
    });
  });

  group('op-watch stream lifecycle (ACT-002)', () {
    test('every target gets its own subscription', () async {
      final prefs = FakePreferencesRepository();
      final backend = FakeVirtualizationBackend();
      final c1 = StreamController<OperationEntry>.broadcast();
      final c2 = StreamController<OperationEntry>.broadcast();
      backend.watchControllers['vm1'] = c1;
      backend.watchControllers['vm2'] = c2;
      final c = _container(prefs, backend: backend);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      ctrl.start(OperationKind.start, 'vm1');
      ctrl.start(OperationKind.start, 'vm2');
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Both streams end while ops are in flight — the old single
      // subscription could only ever watch the first target.
      await c1.close();
      await c2.close();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(
        c.read(activityProvider).degradedStreams,
        containsAll(['vm1', 'vm2']),
      );
    });

    test('opTarget steers the watch to the conf stem, not the label', () async {
      // Labeled ops ('vm1 → clone-1') must still watch the owning
      // VM's op journal — the display target is not a conf stem.
      final prefs = FakePreferencesRepository();
      final backend = FakeVirtualizationBackend();
      final c = _container(prefs, backend: backend);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      ctrl.start(OperationKind.clone, 'vm1 → clone-1', opTarget: '/pool/vm1');
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(backend.watchTargets, contains('/pool/vm1'));
      expect(backend.watchTargets, isNot(contains('vm1 → clone-1')));
    });

    test(
      'dead stream marks degraded; ops still complete via futures',
      () async {
        final prefs = FakePreferencesRepository();
        final backend = FakeVirtualizationBackend()
          ..jsonResponses['start'] = {'state': 'ok'};
        final watch = StreamController<OperationEntry>.broadcast();
        backend.watchControllers['vm1'] = watch;
        final c = _container(prefs, backend: backend);
        addTearDown(c.dispose);
        final ctrl = c.read(activityProvider.notifier);
        ctrl.watchRetryDelay = const Duration(days: 1); // no auto-resub

        await expectLater(
          ctrl.run(
            OperationKind.start,
            'vm1',
            (op) async => const ProcResult(0, '', ''),
          ),
          completes,
        );
        // The op already completed via its future — a stream that dies
        // afterwards has nothing to degrade.
        expect(c.read(activityProvider).degradedStreams, isEmpty);
        await watch.close();
      },
    );

    test('stream error mid-op degrades, data event heals', () async {
      final prefs = FakePreferencesRepository();
      final backend = FakeVirtualizationBackend();
      final watch = StreamController<OperationEntry>.broadcast();
      backend.watchControllers['vm1'] = watch;
      final c = _container(prefs, backend: backend);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);
      ctrl.watchRetryDelay = const Duration(milliseconds: 5);

      final op = ctrl.start(OperationKind.start, 'vm1');
      op.backendOperationId = 'be-1';
      await Future<void>.delayed(const Duration(milliseconds: 10));

      watch.addError(StateError('stream died'));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(c.read(activityProvider).degradedStreams, contains('vm1'));

      // Bounded auto-resubscribe re-listens on the same broadcast
      // stream; the next event proves life and clears the mark.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      watch.add(
        const OperationEntry({
          'operationId': 'be-1',
          'state': 'running',
          'progress': 42,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(activityProvider).degradedStreams, isNot(contains('vm1')));
      expect(op.state, isA<OperationRunning<Object?>>());
      await watch.close();
    });

    test('a progress event notifies listeners — live % must repaint', () async {
      // The watch listener used to assign `op.state` directly: the
      // value changed on the object but `state` was never reassigned,
      // so Riverpod never notified and progress bars froze until an
      // unrelated rebuild. Routing through update() notifies AND keeps
      // the isTerminal guard.
      final prefs = FakePreferencesRepository();
      final backend = FakeVirtualizationBackend();
      final watch = StreamController<OperationEntry>.broadcast();
      backend.watchControllers['vm1'] = watch;
      final c = _container(prefs, backend: backend);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      final op = ctrl.start(OperationKind.start, 'vm1');
      op.backendOperationId = 'be-1';
      await Future<void>.delayed(const Duration(milliseconds: 10));

      var emissions = 0;
      final sub = c.listen(activityProvider, (_, _) => emissions++);
      addTearDown(sub.close);
      emissions = 0; // ignore the start() emissions themselves

      watch.add(
        const OperationEntry({
          'operationId': 'be-1',
          'state': 'running',
          'progress': 42,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(emissions, greaterThan(0));
      expect(
        (op.state as OperationRunning<Object?>).progress,
        closeTo(0.42, 0.001),
      );
      await watch.close();
    });

    test('last op finishing tears the watch down', () async {
      final prefs = FakePreferencesRepository();
      final backend = FakeVirtualizationBackend();
      var listens = 0;
      var cancels = 0;
      late StreamController<OperationEntry> watch;
      watch = StreamController<OperationEntry>.broadcast(
        onListen: () => listens++,
        onCancel: () => cancels++,
      );
      backend.watchControllers['vm1'] = watch;
      final c = _container(prefs, backend: backend);
      addTearDown(c.dispose);
      final ctrl = c.read(activityProvider.notifier);

      final op = ctrl.start(OperationKind.start, 'vm1');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(listens, greaterThanOrEqualTo(1));

      ctrl.update(op, const OperationState.succeeded(null));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(cancels, greaterThanOrEqualTo(1));
      expect(c.read(activityProvider).degradedStreams, isEmpty);
      await watch.close();
    });
  });

  group('restore race', () {
    // _restore() is unawaited from build(): a record()/start() landing
    // in the load gap used to be clobbered — the restore's direct
    // prefs.set wrote its stale snapshot over the gap write, so the
    // op survived in memory but vanished from disk on restart.
    test('a record during restore keeps both entries on disk', () async {
      final prefs = FakePreferencesRepository();
      // Recent enough to survive the default 30-day retention window.
      final recent = DateTime.now().subtract(const Duration(days: 1));
      prefs.store[prefActivityHistory] = [
        jsonEncode(
          OperationHistoryEntry(
            kind: OperationKind.start,
            target: 'vm-old',
            startedAt: recent,
            completedAt: recent,
            status: OperationStatus.succeeded,
          ).toJson(),
        ),
      ];
      final c = _container(prefs);
      addTearDown(c.dispose);
      // Reading state mounts the provider — build() kicks _restore.
      c.read(activityProvider);
      final ctrl = c.read(activityProvider.notifier);
      ctrl.record(OperationKind.stop, 'vm-gap', success: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final stored = prefs.store[prefActivityHistory] as List? ?? const [];
      final targets = [
        for (final r in stored) (jsonDecode('$r') as Map)['target'],
      ];
      expect(targets, containsAll(['vm-old', 'vm-gap']));
    });

    test('an op started during restore is not wiped from active ops', () async {
      final prefs = FakePreferencesRepository();
      final c = _container(prefs);
      addTearDown(c.dispose);
      c.read(activityProvider);
      final ctrl = c.read(activityProvider.notifier);
      final op = ctrl.start(OperationKind.start, 'vm-live');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      // The op is still in flight — its orphan record must survive
      // the restore's `prefActiveOperations = []` write.
      final stored = prefs.store[prefActiveOperations] as List? ?? const [];
      expect(stored, isNotEmpty);
      ctrl.update(op, const OperationState.succeeded(null));
    });
  });

  group('cancel', () {
    test(
      'a second cancel while cancelling does not re-invoke onCancel',
      () async {
        final prefs = FakePreferencesRepository();
        final c = _container(prefs);
        addTearDown(c.dispose);
        final ctrl = c.read(activityProvider.notifier);
        var cancels = 0;
        // Same shape as _TrackedBackend: onCancel completes a shared
        // Completer — a second complete() throws StateError.
        final gate = Completer<void>();
        final op = ctrl.start(
          OperationKind.start,
          'vm1',
          onCancel: () async {
            cancels++;
            gate.complete();
          },
        );
        await ctrl.cancel(op);
        // Op sits in `cancelling` until the backend reports terminal —
        // a repeated cancel (double-click, retry path) must be a no-op.
        await ctrl.cancel(op);
        expect(cancels, 1);
        expect(gate.isCompleted, isTrue);
      },
    );
  });
}
