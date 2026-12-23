// QGUI-P0-020: milestone detection for verification boots — serial
// pattern matching, out-of-band evidence, monotonic advance and the
// verdict (de)serialization the evidence store round-trips.
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/boot_verification.dart';

void main() {
  group('BootMilestoneTracker serial detection', () {
    test('detects the kernel banner and keeps the evidence line', () {
      final t = BootMilestoneTracker();
      t.ingestSerial('[    0.000000] Linux version 6.8.0-31-generic\n', 1200);
      expect(t.furthest, BootMilestone.kernel);
      expect(t.hits.single.source, MilestoneSource.serial);
      expect(t.hits.single.evidence, contains('Linux version'));
      expect(t.hits.single.atMs, 1200);
    });

    test('a line chunk split across ingests still matches', () {
      final t = BootMilestoneTracker();
      t.ingestSerial('Linux ver', 100);
      expect(t.furthest, isNull);
      t.ingestSerial('sion 6.8.0\n', 140);
      expect(t.furthest, BootMilestone.kernel);
    });

    test('carriage-return rewritten prompts parse as lines', () {
      final t = BootMilestoneTracker();
      t.ingestSerial('boot noise\ralpine login:', 900);
      t.endOfCapture(901);
      expect(t.furthest, BootMilestone.login);
    });

    test('bootloader patterns precede kernel in the chain', () {
      final t = BootMilestoneTracker();
      t.ingestSerial('GNU GRUB  version 2.06\n', 300);
      t.ingestSerial('Linux version 6.8.0\n', 900);
      expect(t.furthest, BootMilestone.kernel);
      expect(t.hits.map((h) => h.milestone), [
        BootMilestone.bootloader,
        BootMilestone.kernel,
      ]);
    });

    test('installer milestone detected for first-boot media', () {
      final t = BootMilestoneTracker();
      t.ingestSerial('starting debian-installer framework\n', 2000);
      expect(t.furthest, BootMilestone.installer);
    });

    test('desktop evidence outranks login', () {
      final t = BootMilestoneTracker();
      t.ingestSerial('ubuntu login:\n', 5000);
      t.ingestSerial('[ ok ] Reached target Graphical Interface\n', 5200);
      expect(t.furthest, BootMilestone.desktop);
    });

    test('duplicate evidence never double-records a milestone', () {
      final t = BootMilestoneTracker();
      t.ingestSerial('Linux version 6.8.0\nLinux version 6.8.0 again\n', 100);
      expect(t.hits, hasLength(1));
    });
  });

  group('out-of-band evidence', () {
    test('qmp running proves firmware', () {
      final t = BootMilestoneTracker();
      t.qmpRunning(150);
      expect(t.furthest, BootMilestone.firmware);
      expect(t.hits.single.source, MilestoneSource.qmp);
    });

    test('guest agent proves login-level userspace', () {
      final t = BootMilestoneTracker();
      t.qmpRunning(150);
      t.guestAgentResponsive(8000);
      expect(t.furthest, BootMilestone.login);
      expect(t.hits.last.source, MilestoneSource.guestAgent);
    });

    test('hits stay ordered by rank when serial proof arrives after qmp', () {
      final t = BootMilestoneTracker();
      t.qmpRunning(150);
      t.ingestSerial('GNU GRUB version 2.06\n', 400);
      t.ingestSerial('Linux version 6.8.0\n', 900);
      expect(t.hits.map((h) => h.milestone), [
        BootMilestone.firmware,
        BootMilestone.bootloader,
        BootMilestone.kernel,
      ]);
    });
  });

  group('BootVerdict json round-trip', () {
    test('survives serialization with hits and failure detail', () {
      final t = BootMilestoneTracker()
        ..qmpRunning(150)
        ..ingestSerial('Linux version 6.8.0\n', 900);
      final verdict = BootVerdict(
        furthest: t.furthest,
        hits: t.hits,
        completed: true,
        cancelled: false,
        timedOut: false,
        firmwareRequested: 'efi',
      );
      final back = BootVerdict.fromJson(verdict.toJson());
      expect(back.furthest, BootMilestone.kernel);
      expect(back.hits, hasLength(2));
      expect(back.completed, isTrue);
      expect(back.firmwareRequested, 'efi');
      expect(back.failureKind, isNull);
    });

    test('failure kind distinguishes host from guest', () {
      const verdict = BootVerdict(
        furthest: null,
        hits: [],
        completed: true,
        cancelled: false,
        timedOut: true,
        firmwareRequested: 'bios',
        failureKind: BootFailureKind.host,
        failureDetail: 'QEMU exited during prelaunch',
      );
      final back = BootVerdict.fromJson(verdict.toJson());
      expect(back.failureKind, BootFailureKind.host);
      expect(back.failureDetail, contains('prelaunch'));
      expect(back.timedOut, isTrue);
    });
  });
}
