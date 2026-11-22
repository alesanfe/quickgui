// QGU-027 — command-boundary audit: hostile values typed into the UI
// or read from a .conf must reach Quickemu as ONE argv element, never
// concatenated into a host shell string. ProcessRunner.run is argv —
// these tests pin that contract at every user-controlled sink.
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_backend.dart';

import 'quickemu_backend_test.dart' show FakeProcessRunner;

void main() {
  // Payloads that would be dangerous if any layer joined argv into a
  // shell string: command substitution, quoting, newlines, leading
  // dashes (flag confusion) and path traversal.
  const hostile = <String>[
    r'vm$(touch /tmp/pwned)',
    'vm`id`',
    'a b "quoted" \'single\'',
    'line1\nline2',
    '--format',
    '../../etc/passwd',
    'x;rm -rf /',
    'ünïcode-',
  ];

  group('hostile values stay single argv elements', () {
    for (final payload in hostile) {
      test('monitorCommand command="$payload"', () async {
        final runner = FakeProcessRunner({});
        try {
          await QuickemuBackend(runner).monitorCommand('vm', payload);
        } catch (_) {}
        expect(runner.invocations, isNotEmpty);
        final args = runner.invocations.first.$2;
        // The payload must appear verbatim as exactly one element —
        // never split, never shell-joined.
        expect(args, contains(payload));
        expect(
          runner.calls.any((c) => c.contains('sh -c')),
          isFalse,
          reason: 'host side must not wrap monitor commands in sh -c',
        );
      });

      test('exportVm name="$payload"', () async {
        final runner = FakeProcessRunner({});
        try {
          await QuickemuBackend(runner).exportVm(payload);
        } catch (_) {}
        expect(runner.invocations, isNotEmpty);
        final flat = runner.invocations.first.$2.join(' ');
        // vmName is embedded in '<name>.conf' / '<name>.tar.gz'
        // operands — still single argv elements, no splitting.
        expect(flat, contains('$payload.conf'));
        expect(runner.calls.any((c) => c.contains('sh -c')), isFalse);
      });

      test('linkedClone destination="$payload"', () async {
        final runner = FakeProcessRunner({});
        try {
          await QuickemuBackend(runner).linkedClone('vm', payload);
        } catch (_) {}
        expect(runner.invocations, isNotEmpty);
        final args = runner.invocations.first.$2;
        expect(args.any((a) => a.contains(payload)), isTrue);
        expect(runner.calls.any((c) => c.contains('sh -c')), isFalse);
      });
    }
  });

  test('guestExec keeps argv structured on the host side', () async {
    final runner = FakeProcessRunner({});
    final argv = ['echo', r'$(id)', 'a b', '--not-a-flag-for-host'];
    try {
      await QuickemuBackend(runner).guestExec('vm.conf', argv);
    } catch (_) {}
    expect(runner.invocations, isNotEmpty);
    final args = runner.invocations.first.$2;
    // Every argv element survives as its own host-side argument —
    // the guest's /bin/sh -c join happens inside the VM, documented
    // and unreachable from the host process table.
    for (final el in argv) {
      expect(args, contains(el));
    }
    expect(
      runner.calls.any((c) => c.contains('sh -c')),
      isFalse,
      reason: 'host must never sh -c a guest command',
    );
  });
}
