import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/process/process_termination.dart';

/// QGUI-P0-032 termination-contract tests — these spawn REAL processes
/// because the behavior under test is exactly the kernel-level signal
/// semantics: cooperative delivery, forced escalation and process-group
/// reach. They run in the Linux CI container; on a non-POSIX host the
/// signal vocabulary does not exist and the file self-skips.
///
/// Timing notes: grace windows here are deliberately short (300 ms) so
/// the suite stays fast, and every wait polls instead of sleeping a
/// fixed duration — under load the kernel can take a moment to reap.
void main() {
  final posix = Platform.isLinux || Platform.isMacOS;
  if (!posix) return;

  /// Spawn-and-drain: every fixture process gets its pipes
  /// consumed immediately. The flutter test harness closes its
  /// channels when the file completes; a pipe still carrying data
  /// at that moment races the shutdown, and fixture grandchildren
  /// inherit the write end — draining is part of the fixture
  /// contract, not optional.
  Future<Process> spawnDrained(String exe, List<String> args) async {
    final proc = await Process.start(exe, args);
    unawaited(proc.stdout.drain<void>());
    unawaited(proc.stderr.drain<void>());
    return proc;
  }

  Future<Process> spawnSleep(String seconds) =>
      spawnDrained('sleep', [seconds]);

  /// True when a pid no longer exists — signal 0 probes without
  /// delivering anything.
  bool pidGone(int pid) {
    final r = Process.runSync('kill', ['-0', '$pid']);
    return r.exitCode != 0;
  }

  Future<void> waitGone(int pid, {int rounds = 40}) async {
    for (var i = 0; i < rounds; i++) {
      if (pidGone(pid)) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  group('terminateProcessTree', () {
    test('a cooperative process dies on SIGTERM without escalation', () async {
      final proc = await spawnSleep('60');
      final sw = Stopwatch()..start();
      final terminated = await terminateProcessTree(
        proc,
        grace: const Duration(seconds: 2),
      );
      expect(terminated, isTrue);
      expect(
        sw.elapsedMilliseconds,
        lessThan(2000),
        reason: 'a cooperative child must not wait out the grace window',
      );
      await waitGone(proc.pid);
      expect(pidGone(proc.pid), isTrue);
    });

    test(
      'a SIGTERM-ignoring process is force-killed after the grace window',
      () async {
        // sh trapping TERM and then sleeping forever: the cooperative
        // signal lands but does nothing — only KILL can end it.
        final proc = await spawnDrained('sh', [
          '-c',
          'trap "" TERM; while true; do sleep 1; done >/dev/null 2>&1',
        ]);
        final sw = Stopwatch()..start();
        await terminateProcessTree(
          proc,
          grace: const Duration(milliseconds: 400),
        );
        expect(
          sw.elapsedMilliseconds,
          greaterThanOrEqualTo(400),
          reason: 'the escalation must wait the full grace window first',
        );
        await waitGone(proc.pid);
        expect(
          pidGone(proc.pid),
          isTrue,
          reason: 'SIGKILL must land once cooperation fails',
        );
      },
    );

    test('group termination kills the whole tree — no orphans', () async {
      // Mimic a downloader whose post-processing spawns children: a
      // group-leading shell with a sleep child. Group delivery must
      // reach both.
      final proc = await spawnDrained('setsid', [
        'sh',
        '-c',
        'sleep 300 >/dev/null 2>&1 & sleep 300 >/dev/null 2>&1',
      ]);
      // Give the shell a moment to fork its child, then find the
      // child sleep by its parent pid.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final children = Process.runSync('sh', [
        '-c',
        "ps -o pid= --ppid ${proc.pid}",
      ]).stdout.toString().trim();
      expect(
        children,
        isNotEmpty,
        reason: 'the fixture must actually have a child process',
      );
      final childPid = int.parse(children.split(RegExp(r'\s+')).first);

      await terminateProcessTree(
        proc,
        processGroup: true,
        grace: const Duration(seconds: 1),
      );
      await waitGone(proc.pid);
      await waitGone(childPid);
      expect(pidGone(proc.pid), isTrue, reason: 'the leader must die');
      expect(
        pidGone(childPid),
        isTrue,
        reason: 'the child must die with its leader — no orphans',
      );
    });

    test(
      'single-pid termination leaves the child behind (control case)',
      () async {
        // Same fixture WITHOUT group delivery — proves the group path
        // above is what actually reaches the child. The orphaned sleep
        // is reaped manually afterwards.
        final proc = await spawnDrained('setsid', [
          'sh',
          '-c',
          'sleep 300 >/dev/null 2>&1 & sleep 300 >/dev/null 2>&1',
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final children = Process.runSync('sh', [
          '-c',
          "ps -o pid= --ppid ${proc.pid}",
        ]).stdout.toString().trim();
        final childPid = int.parse(children.split(RegExp(r'\s+')).first);

        // processGroup false — plain kill on the leader only.
        await terminateProcessTree(proc, grace: const Duration(seconds: 1));
        await waitGone(proc.pid);
        expect(pidGone(proc.pid), isTrue);
        expect(
          pidGone(childPid),
          isFalse,
          reason:
              'without group delivery the child outlives the leader '
              '— the control case proving why the group path exists',
        );
        // Manual cleanup of the intentionally orphaned fixture child.
        Process.runSync('kill', ['-KILL', '$childPid']);
      },
    );

    test('terminating an already-dead process reports false', () async {
      final proc = await spawnSleep('60');
      proc.kill(ProcessSignal.sigkill);
      await proc.exitCode;
      // Let the kernel finish reaping before probing.
      await waitGone(proc.pid);
      final terminated = await terminateProcessTree(
        proc,
        grace: const Duration(milliseconds: 200),
      );
      expect(
        terminated,
        isFalse,
        reason:
            'nothing to terminate — the false report distinguishes '
            'a real kill from a no-op on an already-exited process',
      );
    });
  });

  group('groupLeaderSpawn', () {
    test('wraps in setsid where group kill is supported', () {
      final (exe, args) = groupLeaderSpawn('quickget', ['ubuntu', '24.04']);
      if (groupKillSupported) {
        expect(exe, 'setsid');
        expect(args, ['quickget', 'ubuntu', '24.04']);
      } else {
        expect(exe, 'quickget');
        expect(args, ['ubuntu', '24.04']);
      }
    });
  });
}
