import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/application/delete_vm.dart';
import 'package:quickgui/features/machines/application/inspect_vm.dart';
import 'package:quickgui/features/machines/application/start_vm.dart';
import 'package:quickgui/features/machines/application/stop_vm.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/result/result.dart';

import '../../../../support/fakes/fake_preferences_repository.dart';
import '../../../../support/fakes/fake_virtualization_backend.dart';

void main() {
  test('inspect returns the requested machine state', () async {
    final fake = FakeVirtualizationBackend()
      ..states = {
        'vm': {'state': 'paused', 'pid': 123},
      };
    final result = await InspectVm(fake)('vm');
    final value = (result as Ok<VmInspection>).value;
    expect(value.state, 'paused');
    expect(value.pid, 123);
  });
  test('inspect reports missing backend', () async {
    final fake = FakeVirtualizationBackend()..available = false;
    final result = await InspectVm(fake)('vm');
    expect((result as Err).failure.code, 'backend.unavailable');
  });
  test('stop sends kill to the requested VM', () async {
    final fake = FakeVirtualizationBackend()..jsonResponses['kill'] = {};
    expect(await StopVm(fake)('vm'), isA<Ok<void>>());
    expect(fake.jsonCalls, [
      ['kill', '--vm', 'vm.conf', '--kill'],
    ]);
  });
  test('stop does not execute when backend is absent', () async {
    final fake = FakeVirtualizationBackend()..available = false;
    final result = await StopVm(fake)('vm');
    expect((result as Err<void>).failure.code, 'backend.unavailable');
    expect(fake.jsonCalls, isEmpty);
  });

  for (final diskOnly in [false, true]) {
    test('delete selects only requested scope (diskOnly=$diskOnly)', () async {
      final fake = FakeVirtualizationBackend()
        ..jsonResponses[diskOnly ? 'delete-disk' : 'delete-vm'] = {};
      final result = await DeleteVm(fake)('vm with spaces', diskOnly: diskOnly);
      expect(result, isA<Ok<void>>());
      expect(fake.jsonCalls, [
        [
          if (diskOnly) 'delete-disk' else 'delete-vm',
          '--vm',
          'vm with spaces.conf',
          if (diskOnly) '--delete-disk' else '--delete-vm',
        ],
      ]);
    });
  }

  test('delete refuses to execute when backend is missing', () async {
    final fake = FakeVirtualizationBackend()..available = false;
    final result = await DeleteVm(fake)('vm');
    expect((result as Err<void>).failure.code, 'backend.unavailable');
    expect(fake.jsonCalls, isEmpty);
  });

  test('delete surfaces process failure without retrying', () async {
    final fake = FakeVirtualizationBackend()
      ..jsonErrors['delete-vm'] = const AppFailure(
        AppFailureKind.internal,
        'DELETE_FAILED',
        'permission denied',
      );
    final result = await DeleteVm(fake)('vm');
    expect((result as Err<void>).failure.code, 'vm.delete_failed');
    expect(fake.jsonCalls, hasLength(1));
  });

  test('requesting a delete plan never issues a delete command', () async {
    final fake = FakeVirtualizationBackend()
      ..jsonResponses['delete-plan'] = {
        'delete': ['vm.conf', 'vm/disk.qcow2'],
        'planId': 'plan-1',
      };
    final result = await DeleteVm(fake).plan('vm');
    expect(result, isA<Ok<DeletePlan>>());
    final plan = (result as Ok<DeletePlan>).value;
    expect(plan.files, ['vm.conf', 'vm/disk.qcow2']);
    expect(plan.planId, 'plan-1');
    expect(fake.jsonCalls, [
      ['delete-plan', '--vm', 'vm.conf', '--delete-plan'],
    ]);
  });

  test('delete plan surfaces a failed process', () async {
    final fake = FakeVirtualizationBackend()
      ..jsonErrors['delete-plan'] = const AppFailure(
        AppFailureKind.internal,
        'PLAN_FAILED',
        'invalid config',
      );
    final result = await DeleteVm(fake).plan('vm');
    expect((result as Err<DeletePlan>).failure.code, 'vm.delete_plan_failed');
  });

  for (final display in <String?>[null, '', 'spice', 'none']) {
    test(
      'start preserves VM argument and display override ($display)',
      () async {
        final fake = FakeVirtualizationBackend()..jsonResponses['start'] = {};
        final result = await StartVm(fake)('vm ; echo test', display: display);
        expect(result, isA<Ok<void>>());
        expect(fake.jsonCalls, [
          [
            'start',
            '--vm',
            'vm ; echo test.conf',
            if (display != null && display.isNotEmpty) ...[
              '--display',
              display,
            ],
          ],
        ]);
      },
    );
  }

  test('start refuses to execute when backend is missing', () async {
    final fake = FakeVirtualizationBackend()..available = false;
    final result = await StartVm(fake)('vm');
    expect((result as Err<void>).failure.code, 'backend.unavailable');
    expect(fake.jsonCalls, isEmpty);
  });

  test('start surfaces nonzero exit as a typed failure', () async {
    final fake = FakeVirtualizationBackend()
      ..jsonErrors['start'] = const AppFailure(
        AppFailureKind.internal,
        'START_FAILED',
        'bad firmware',
      );
    final result = await StartVm(fake)('vm');
    expect((result as Err<void>).failure.code, 'vm.start_failed');
  });

  test('start sends the right args and succeeds', () async {
    final fake = FakeVirtualizationBackend()..jsonResponses['start'] = {};
    final r = await StartVm(fake)('vm1');
    expect(r, isA<Ok<void>>());
    expect(fake.jsonCalls, [
      ['start', '--vm', 'vm1.conf'],
    ]);
  });

  test('stop surfaces typed failure on nonzero exit', () async {
    final fake = FakeVirtualizationBackend()
      ..jsonErrors['kill'] = const AppFailure(
        AppFailureKind.internal,
        'KILL_FAILED',
        'boom',
      );
    final r = await StopVm(fake)('vm1');
    expect((r as Err<void>).failure.code, 'vm.stop_failed');
  });

  test('delete plan returns typed failure when backend missing', () async {
    final fake = FakeVirtualizationBackend()..available = false;
    final r = await DeleteVm(fake).plan('vm1');
    expect((r as Err<DeletePlan>).failure.code, 'backend.unavailable');
  });

  test('delete plan tolerates a non-string planId', () async {
    // A malformed envelope field must degrade to "no planId", not a
    // raw CastError escaping the AppFailure boundary.
    final fake = FakeVirtualizationBackend()
      ..jsonResponses['delete-plan'] = {
        'delete': ['vm.conf'],
        'planId': 42,
      };
    final r = await DeleteVm(fake).plan('vm');
    expect(r, isA<Ok<DeletePlan>>());
    expect((r as Ok<DeletePlan>).value.planId, isNull);
  });

  test(
    'migrateVmPrefs drops the old key when the new one is occupied',
    () async {
      // "Existing wins" must still consume the source — otherwise the
      // old VM name keeps a stale sshUser/lock a future VM could
      // inherit (the JSON-map branch already behaves this way).
      final prefs = FakePreferencesRepository()
        ..store['sshUser_a'] = 'old-user'
        ..store['sshUser_b'] = 'new-user';
      await migrateVmPrefs(prefs, 'a', 'b');
      expect(prefs.store['sshUser_b'], 'new-user');
      expect(prefs.store.containsKey('sshUser_a'), isFalse);
    },
  );

  test('migrateVmPrefs moves unoccupied keys and removes the source', () async {
    final prefs = FakePreferencesRepository()..store['sshUser_a'] = 'u';
    await migrateVmPrefs(prefs, 'a', 'b');
    expect(prefs.store['sshUser_b'], 'u');
    expect(prefs.store.containsKey('sshUser_a'), isFalse);
  });
}
