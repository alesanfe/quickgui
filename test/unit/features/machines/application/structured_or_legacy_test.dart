import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/telemetry/legacy_policy.dart';
import 'package:quickgui/core/telemetry/legacy_telemetry.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';

import '../../../../support/fakes/fake_virtualization_backend.dart';

void main() {
  tearDown(LegacyTelemetry.reset);

  group('LegacyPolicy.mayFallback', () {
    test('whitelisted legacy commands may fall back', () {
      for (final c in [
        'start',
        'stop',
        'pause',
        'resume',
        'reset',
        'kill',
        'powerdown',
        'monitor-cmd',
        'send-keys',
        'screenshot',
        'doctor',
        'clone',
        'delete-vm',
        'delete-disk',
        'delete-plan',
        'disk-resize',
        'snapshot-create',
        'snapshot-apply',
        'snapshot-delete',
        'snapshot-list',
        'command',
      ]) {
        expect(LegacyPolicy.mayFallback(c), isTrue, reason: c);
      }
    });

    test('contract-only commands never fall back', () {
      for (final c in [
        'capabilities',
        'list-vms',
        'status',
        'vm-status',
        'snapshot-export',
        'snapshot-desc',
        'snapshot-policy',
        'suspend',
        'reconnect-disks',
      ]) {
        expect(LegacyPolicy.mayFallback(c), isFalse, reason: c);
      }
    });
  });

  group('runVmActionOrLegacy policy gate', () {
    test(
      'whitelisted command falls back to runAction on missing envelope',
      () async {
        final fake = FakeVirtualizationBackend()
          ..lastActionResult = const ProcResult(0, 'legacy-ok', '');
        final r = await runVmActionOrLegacy(fake, 'start', ['--vm', 'v.conf']);
        expect(r.exitCode, 0);
        expect(r.stdout, 'legacy-ok');
        expect(fake.legacyCalls, isNotEmpty);
        expect(LegacyTelemetry.count, 1);
      },
    );

    test('non-whitelisted command propagates the typed failure', () async {
      final fake = FakeVirtualizationBackend();
      await expectLater(
        runVmActionOrLegacy(fake, 'snapshot-export', [
          '--vm',
          'v.conf',
          '--snapshot',
          'export',
          'tag',
          'dest',
        ]),
        throwsA(
          isA<AppFailure>().having((f) => f.code, 'code', 'EMPTY_RESPONSE'),
        ),
      );
      // The legacy path must not be attempted for contract-only verbs.
      expect(fake.legacyCalls, isEmpty);
      expect(LegacyTelemetry.count, 0);
    });
  });
}
