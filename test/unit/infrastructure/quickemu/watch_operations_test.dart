// `watchOperations` spawns `quickemu --op-watch` — a long-running
// process. These tests pin the lifecycle contract: cancelling the
// stream must kill the child, and stderr must be drained so a
// warning storm cannot stall the watch on a full pipe.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/process/process_runner.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_backend.dart';

/// `start` ignores the quickemu argv and spawns a stand-in child so
/// the test can observe its real pipes and death. `run` is unused.
class _LiveRunner extends ProcessRunner {
  _LiveRunner(this._command);

  final List<String> _command;
  Process? spawned;

  @override
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Duration? timeout,
    Map<String, String>? environment,
  }) => throw UnimplementedError();

  @override
  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) => Process.start(_command[0], _command.sublist(1)).then((p) {
    spawned = p;
    return p;
  });
}

void main() {
  group('watchOperations lifecycle', () {
    test('cancelling the subscription kills the watch process', () async {
      // quickemu is faked by `sleep`: the real contract under test is
      // that the child dies when the consumer goes away — an orphaned
      // --op-watch would linger on the host forever.
      final runner = _LiveRunner(['sh', '-c', 'sleep 300']);
      final backend = QuickemuBackend(runner);

      final sub = backend.watchOperations('vm1').listen((_) {});
      // Let the async* body reach the spawn.
      while (runner.spawned == null) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final proc = runner.spawned!;

      await sub.cancel();

      // With the fix the finally kills the child: exitCode completes
      // promptly. Without it the sleep runs the full 300s.
      final code = await proc.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () => -1,
      );
      expect(code, isNot(-1), reason: 'watch process was orphaned');
    });

    test('a stderr flood does not stall the op stream', () async {
      // The child dumps ~200KB to stderr — far over the 64KB pipe
      // buffer — then emits one JSONL event. If stderr is never
      // drained the child blocks mid-write and the event never
      // reaches stdout.
      const script =
          r'head -c 200000 /dev/zero | tr "\0" "x" >&2; '
          'echo \'{"op":"o1","state":"running"}\'; sleep 300';
      final runner = _LiveRunner(['sh', '-c', script]);
      final backend = QuickemuBackend(runner);

      final first = await backend
          .watchOperations('vm1')
          .first
          .timeout(const Duration(seconds: 10));

      expect(first.raw['op'], 'o1');
    });
  });
}
