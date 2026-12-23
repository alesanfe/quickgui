// Covers the start-admission contract (QGUI-P0-021): the running cap,
// the RAM preflight with host reserve, and the degradation rules when
// memory cannot be probed or limits are disabled.
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';

void main() {
  StartGateDecision eval({
    int vmRamMb = 4096,
    int runningCount = 0,
    int? hostAvailableMb = 16384,
    int maxRunning = 4,
    int reserveMb = 2048,
  }) => evaluateStartGate(
    vmRamMb: vmRamMb,
    runningCount: runningCount,
    hostAvailableMb: hostAvailableMb,
    maxRunning: maxRunning,
    reserveMb: reserveMb,
  );

  group('running cap', () {
    test('at the cap the start is blocked with the cap reason', () {
      final d = eval(runningCount: 4);
      expect(d.allowed, isFalse);
      expect(d.reason, StartBlockReason.cap);
    });

    test('below the cap the start passes the cap check', () {
      expect(eval(runningCount: 3).allowed, isTrue);
    });

    test('a disabled cap never blocks', () {
      expect(eval(runningCount: 99, maxRunning: 0).allowed, isTrue);
      expect(eval(runningCount: 99, maxRunning: -1).allowed, isTrue);
    });
  });

  group('RAM preflight', () {
    test('vm plus reserve within availability is allowed', () {
      // 4096 + 2048 = 6144 <= 16384
      expect(eval().allowed, isTrue);
    });

    test('vm plus reserve beyond availability is blocked with memory', () {
      final d = eval(hostAvailableMb: 5000);
      expect(d.allowed, isFalse);
      expect(d.reason, StartBlockReason.memory);
    });

    test('the boundary exactly fits', () {
      expect(eval(hostAvailableMb: 6144).allowed, isTrue);
      expect(eval(hostAvailableMb: 6143).reason, StartBlockReason.memory);
    });

    test('a small vm on a tight host fits without surplus', () {
      expect(eval(vmRamMb: 512, hostAvailableMb: 2560).allowed, isTrue);
    });
  });

  group('degradation', () {
    test('unknown memory degrades to the cap check only', () {
      // Would fail the preflight if memory were known — but a probe
      // failure must not block starts outright.
      expect(eval(hostAvailableMb: null).allowed, isTrue);
    });

    test('the cap still applies when memory is unknown', () {
      expect(
        eval(hostAvailableMb: null, runningCount: 4).reason,
        StartBlockReason.cap,
      );
    });

    test('the cap is evaluated before memory', () {
      // Both violated — the cap wins so the user fixes the cheaper
      // problem first (stop a VM) rather than reading a memory error
      // that would persist even after freeing a slot.
      final d = eval(runningCount: 4, hostAvailableMb: 1024);
      expect(d.reason, StartBlockReason.cap);
    });
  });
}
