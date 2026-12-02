import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/infrastructure/quickprovision_backend.dart';
import 'package:quickgui/infrastructure/process/process_runner.dart';

/// Quick journal reads (`status`, `list`, `plan`, `validate`, …) must
/// be bounded: a wedged `quickprovision` otherwise hangs the caller
/// forever — the 3 s status poll would park one zombie process per
/// tick and discovery would stick `_discoveryInFlight` permanently.
/// `verify-artifacts` is exempt: it hashes whole artifact files and
/// legitimately runs for minutes on multi-GB images.
void main() {
  group('QuickprovisionBackend op timeouts', () {
    test(
      'status() on a wedged engine returns null instead of hanging',
      () async {
        final runner = _FakeRunner()..hang = true;
        final backend = QuickprovisionBackend(
          runner,
          opTimeout: const Duration(milliseconds: 50),
        );
        final result = await backend
            .status('/tmp/vm', 'op-1')
            .timeout(const Duration(seconds: 5));
        expect(result, isNull);
      },
    );

    test('quick ops bound every run(); verify-artifacts stays free', () async {
      final runner = _FakeRunner();
      final backend = QuickprovisionBackend(runner);
      await backend.checkAvailability();
      await backend.validate('/tmp/p.toml');
      await backend.plan('/tmp/p.toml');
      await backend.status('/tmp/vm', 'op-1');
      await backend.listRuns('/tmp/vm');
      await backend.cancel('/tmp/vm', 'op-1');
      await backend.verifyArtifacts('/tmp/art');

      final bySub = {for (final c in runner.calls) c.args.first: c.timeout};
      for (final sub in [
        '--version',
        'validate',
        'plan',
        'status',
        'list',
        'cancel',
      ]) {
        expect(bySub[sub], isNotNull, reason: '$sub ran unbounded');
      }
      expect(
        bySub['verify-artifacts'],
        isNull,
        reason: 'hashing large artifacts must not hit the quick-op bound',
      );
    });
  });
}

class _Call {
  const _Call(this.args, this.timeout);
  final List<String> args;
  final Duration? timeout;
}

/// Records every invocation (args + timeout) and answers `{}` — a
/// payload every parser tolerates. [hang] mimics
/// SystemProcessRunner's contract: honour `timeout` by throwing
/// TimeoutException, or park forever when no bound was passed.
class _FakeRunner implements ProcessRunner {
  final calls = <_Call>[];
  bool hang = false;

  @override
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Duration? timeout,
    Map<String, String>? environment,
  }) async {
    calls.add(_Call(arguments, timeout));
    if (hang) {
      final bound = timeout;
      if (bound == null) {
        return await Completer<ProcessResult>().future;
      }
      await Future<void>.delayed(bound);
      throw TimeoutException('wedged quickprovision', bound);
    }
    return ProcessResult(0, 0, '{}', '');
  }

  @override
  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) => throw UnimplementedError('run-only fake');
}
