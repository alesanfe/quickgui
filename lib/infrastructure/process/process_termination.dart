import 'dart:async';
import 'dart:io';

import 'package:quickgui/infrastructure/process/host_platform.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';

/// QGUI-P0-032 cooperative cancel + escalate termination, shared so
/// every cancellable operation applies the same contract instead of a
/// bare `process.kill()`:
///
///  1. SIGTERM first — the cooperative phase, giving the child its
///     cleanup window (flush, unlink temp files it tracks, report).
///  2. SIGKILL after [grace] if the child ignored the cooperative
///     phase — a cancellation the user can wait on forever is not a
///     cancellation.
///
/// When [processGroup] is true the signals target the whole group
/// (`kill -SIG -pid`) — the no-orphans clause: a downloader whose
/// post-processing spawns qemu-img/xorriso children must not leave
/// them running after the parent is gone. Group delivery goes through
/// the `kill` binary because dart:io only signals single pids.
///
/// True when the termination sequence ran, false when the process had
/// already exited before the cooperative phase landed.
Future<bool> terminateProcessTree(
  Process process, {
  bool processGroup = false,
  Duration grace = const Duration(seconds: 3),
}) async {
  if (_exited(process)) return false;
  _signal(process, ProcessSignal.sigterm, processGroup: processGroup);
  try {
    await process.exitCode.timeout(grace);
    return true;
  } catch (_) {
    // Cooperative phase expired — escalate. The same group targeting
    // applies: a wedged parent with live children must not shield them.
    _signal(process, ProcessSignal.sigkill, processGroup: processGroup);
    await process.exitCode.catchError((_) => -1);
    return true;
  }
}

/// Whether the process already exited — dart:io exposes no liveness
/// query. Linux answers through /proc without spawning anything, and
/// procfs is always namespace-correct — unlike a kill binary, which
/// under Flatpak would probe the wrong side of the sandbox. Elsewhere
/// assume alive so termination still attempts its signals; signalling
/// a dead pid is a harmless no-op and the return value is advisory
/// either way.
bool _exited(Process process) {
  if (!Platform.isLinux) return false;
  return !Directory('/proc/${process.pid}').existsSync();
}

void _signal(
  Process process,
  ProcessSignal signal, {
  required bool processGroup,
}) {
  if (processGroup && (Platform.isLinux || Platform.isMacOS)) {
    // Negative pid targets the process group — only safe because the
    // spawn side made the child a group leader (setsid); without that
    // the group is the app's own and this would kill ourselves.
    //
    // The `--` is load-bearing, not decorative: POSIX requires it to
    // keep negative pids from being parsed as options, and the
    // util-linux kill binary — unlike the bash builtin, which accepts
    // the bare form and therefore hides the bug in interactive
    // testing — misparses `kill -TERM -<pid>` without it in a way
    // that signals the CALLER. The real-process termination tests
    // died of exactly that until the separator was added.
    unawaited(
      // runHost is the single spawn boundary — group delivery is
      // Linux-non-Flatpak only (see groupKillSupported), where runHost
      // is a plain direct spawn, so routing through it changes nothing
      // behaviorally and keeps this file out of the spawn exceptions.
      runHost('kill', [
        '-${signal == ProcessSignal.sigkill ? 'KILL' : 'TERM'}',
        '--',
        '-${process.pid}',
      ]).catchError((_) => ProcessResult(0, -1, '', '')),
    );
    return;
  }
  process.kill(signal);
}

/// True on the hosts where a group-leader spawn is possible and
/// meaningful — the termination side must agree with the spawn side
/// on whether group delivery is in play. Flatpak is excluded: the
/// child there is flatpak-spawn and the host-side tree is unreachable
/// either way (documented limitation in system_process_runner.dart).
/// macOS lacks the setsid(1) binary, so group control is Linux-only.
bool get groupKillSupported => Platform.isLinux && !HostPlatform.isFlatpak;

/// Wraps a spawn so the child leads its own process group, when
/// [groupKillSupported]. `setsid` on Linux execs the target in a new
/// session keeping the same pid — a freshly spawned child is never a
/// group leader, so setsid never forks — which makes the child's
/// group addressable as `-pid` for [terminateProcessTree]. Returns
/// the executable and arguments to spawn, which callers pass through
/// unchanged when wrapping does not apply.
(String, List<String>) groupLeaderSpawn(
  String executable,
  List<String> arguments,
) {
  if (groupKillSupported) {
    return ('setsid', [executable, ...arguments]);
  }
  return (executable, arguments);
}
