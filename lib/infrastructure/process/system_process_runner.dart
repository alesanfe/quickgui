import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quickgui/infrastructure/process/host_platform.dart';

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
    final stdout = process.stdout.transform(utf8.decoder).join();
    final stderr = process.stderr.transform(utf8.decoder).join();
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
  }) => Process.start(
    HostPlatform.isFlatpak ? 'flatpak-spawn' : executable,
    [
      if (HostPlatform.isFlatpak) ...[
        // --directory applies the cwd on the HOST side of the spawn,
        // where the ambient process cwd cannot reach.
        if (workingDirectory != null) '--directory=$workingDirectory',
        // Secrets ride as --env so flatpak-spawn forwards them to the
        // host process instead of landing in the sandbox env only.
        for (final e in (environment ?? const {}).entries)
          '--env=${e.key}=${e.value}',
        '--host',
        executable,
      ],
      ...arguments,
    ],
    workingDirectory: workingDirectory,
    // Non-Flatpak: plain Process.start env merge.
    environment: HostPlatform.isFlatpak ? null : environment,
  );
}
