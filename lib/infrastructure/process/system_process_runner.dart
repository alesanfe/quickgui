import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quickgui/infrastructure/process/host_platform.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';

import 'process_runner.dart';

/// Real runner: escapes the Flatpak sandbox via flatpak-spawn when needed.
class SystemProcessRunner implements ProcessRunner {
  /// Collect-and-wait run with a hard bound. A plain Process.run waits
  /// forever when the child wedges; here the child is killed instead so
  /// the failure surfaces instead of freezing the caller. flatpak-spawn
  /// caveat: under Flatpak the kill lands on the spawn client, not the
  /// host-side process — the same limitation the structured runner has.
  @override
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Duration? timeout,
    Map<String, String>? environment,
  }) async {
    final process = await start(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
    );
    // allowMalformed: a backend emitting a stray non-UTF-8 byte
    // (localized text, binary noise on a crash) must still yield a
    // ProcessResult — callers match on exitCode/stdout and cannot
    // catch a FormatException escaping run().
    final stdout = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final stderr = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    // Only the success path awaits these; on timeout they are
    // dropped, so a decoder error must not escape the zone as an
    // unhandled async error. ignore() keeps them awaitable — the
    // success path still sees the failure.
    stdout.ignore();
    stderr.ignore();
    final bound = timeout;
    final code = bound == null
        ? await process.exitCode
        : await process.exitCode.timeout(bound, onTimeout: () => -1);
    if (code != -1) {
      return ProcessResult(process.pid, code, await stdout, await stderr);
    }
    process.kill();
    try {
      await process.exitCode.timeout(const Duration(seconds: 3));
    } catch (_) {
      process.kill(ProcessSignal.sigkill);
      await process.exitCode.catchError((_) => -1);
    }
    throw TimeoutException(
      '$executable did not exit within ${bound!.inSeconds}s',
      bound,
    );
  }

  @override
  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    final env = environment ?? const <String, String>{};
    final sandboxed = HostPlatform.isFlatpak;
    final process = await Process.start(
      sandboxed ? 'flatpak-spawn' : executable,
      spawnArgs(
        executable,
        arguments,
        workingDirectory,
        env,
        sandboxed: sandboxed,
      ),
      workingDirectory: launcherWorkingDirectory(
        workingDirectory,
        sandboxed: sandboxed,
      ),
      // Non-Flatpak: plain Process.start env merge.
      environment: HostPlatform.isFlatpak ? null : environment,
    );
    if (HostPlatform.isFlatpak && env.isNotEmpty) {
      await feedEnv(process, env);
    }
    return process;
  }
}

/// argv for [Process.start] — flatpak-spawn wrapping when sandboxed.
/// Secrets must never ride argv: `--env=K=V` stays readable via `ps`
/// and `/proc/<spawn>/environ` for the child's whole lifetime, so
/// `--env-fd=0` feeds them through the stdin pipe instead (see
/// [envFdData]). Requires flatpak-spawn ≥1.12.7; the manifest targets
/// the 24.08 runtime so support is guaranteed.
List<String> spawnArgs(
  String executable,
  List<String> arguments,
  String? workingDirectory,
  Map<String, String> environment, {
  required bool sandboxed,
}) => [
  if (sandboxed) ...[
    // --directory applies the cwd on the HOST side of the spawn,
    // where the ambient process cwd cannot reach.
    if (workingDirectory != null) '--directory=$workingDirectory',
    if (environment.isNotEmpty) '--env-fd=0',
    '--host',
    executable,
  ],
  ...arguments,
];

/// The environ-format block `--env-fd` reads: NUL-separated
/// `KEY=VALUE` pairs, exactly like `/proc/<pid>/environ`.
/// Pushes the secret env block through the child's stdin (the fd
/// flatpak-spawn reads `--env-fd=0` from). A child that closes stdin
/// before reading — a broken flatpak-spawn exits early — raises EPIPE
/// here; the process was never returned to a caller that could reap
/// it, so it is killed rather than left running orphaned.
Future<void> feedEnv(Process process, Map<String, String> env) async {
  try {
    process.stdin.add(envFdData(env));
    await process.stdin.flush();
    await process.stdin.close();
  } catch (_) {
    process.kill();
    rethrow;
  }
}

List<int> envFdData(Map<String, String> environment) => [
  for (final e in environment.entries) ...[
    ...utf8.encode(e.key),
    0x3D, // '='
    ...utf8.encode(e.value),
    0x00,
  ],
];
