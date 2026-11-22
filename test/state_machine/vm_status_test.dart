import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/virtual_machine.dart';
import 'package:quickgui/features/machines/domain/vm_status.dart';

/// State-machine tests: the wire contract states and the lenient
/// transitions between them.
void main() {
  group('VmStatus wire mapping', () {
    for (final e in {
      'running': VmStatus.running,
      'stopped': VmStatus.stopped,
      'paused': VmStatus.paused,
      'stale': VmStatus.stale,
    }.entries) {
      test('${e.key} maps to ${e.value}', () {
        expect(VmStatus.fromWire(e.key), e.value);
        expect(e.value.toWire(), e.key);
      });
    }

    for (final bad in [
      'Running',
      'RUNNING',
      '',
      null,
      42,
      'deleted',
      'crashed',
    ]) {
      test('unrecognised $bad degrades to unknown, never throws', () {
        expect(VmStatus.fromWire(bad), VmStatus.unknown);
      });
    }
  });

  group('lifecycle invariants', () {
    test('stale is terminal-only: a live process can never be stale', () {
      // Contract: stale means pid file exists but process is gone.
      // It must remain distinguishable from running/stopped.
      expect(VmStatus.stale.toWire(), isNot(VmStatus.running.toWire()));
      expect(VmStatus.stale, isNot(VmStatus.stopped));
    });

    test('isRunning is true only for the running state', () {
      // paused has a live QEMU process but is not "running" for UI
      // purposes; stale/unknown must never enable run-actions twice.
      expect(
        const VirtualMachine(name: 'a', status: VmStatus.running).isRunning,
        isTrue,
      );
      for (final s in [
        VmStatus.stopped,
        VmStatus.paused,
        VmStatus.stale,
        VmStatus.unknown,
      ]) {
        expect(
          VirtualMachine(name: 'a', status: s).isRunning,
          isFalse,
          reason: '$s must not count as running',
        );
      }
    });
  });

  group('VirtualMachine JSON boundary (QGU-029)', () {
    test('vm-list/vm-status payloads map state through fromWire', () {
      for (final e in {
        'running': VmStatus.running,
        'stopped': VmStatus.stopped,
        'paused': VmStatus.paused,
        'stale': VmStatus.stale,
      }.entries) {
        final vm = VirtualMachine.fromJson({
          'name': 'vm',
          'guest_os': 'linux',
          'state': e.key,
          'pid': 1234,
        });
        expect(vm.status, e.value, reason: 'state=${e.key}');
        expect(vm.guestOs, 'linux');
        expect(vm.pid, 1234);
      }
    });

    test('hostile/missing state degrades to unknown, never throws', () {
      for (final bad in [
        null,
        42,
        const <Object?>[],
        'RUNNING',
        'running ',
        'garbage',
      ]) {
        final vm = VirtualMachine.fromJson({'name': 'vm', 'state': bad});
        expect(vm.status, VmStatus.unknown, reason: 'state=$bad');
      }
      // Absent state key → @Default(unknown).
      expect(VirtualMachine.fromJson({'name': 'vm'}).status, VmStatus.unknown);
    });

    test('toJson emits canonical wire names, round-trips cleanly', () {
      for (final s in VmStatus.values) {
        final vm = VirtualMachine(name: 'vm', status: s);
        final json = vm.toJson();
        expect(json['state'], s.toWire());
        expect(VirtualMachine.fromJson(json).status, s);
      }
    });

    test('non-map / wrong-typed fields do not fabricate a VM', () {
      expect(
        () => VirtualMachine.fromJson(const {'name': 42, 'pid': 'x'}),
        throwsA(anything),
        reason: 'type violations surface as parse errors, not silent casts',
      );
    });
  });
}
