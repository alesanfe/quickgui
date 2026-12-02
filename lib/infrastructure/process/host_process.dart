import 'dart:io';

import 'package:quickgui/infrastructure/process/host_platform.dart';

/// Runs [exe] with [args], escaping the Flatpak sandbox when needed so
/// commands execute on the host system. [workingDirectory] applies to
/// the spawned process — on Flatpak via `--directory`, which sets the
/// cwd on the host side of the spawn.
Future<ProcessResult> runHost(
  String exe,
  List<String> args, {
  String? workingDirectory,
}) {
  final sandboxed = HostPlatform.isFlatpak;
  final argv = hostArgv(
    exe,
    args,
    workingDirectory: workingDirectory,
    sandboxed: sandboxed,
  );
  return Process.run(
    argv.first,
    argv.sublist(1),
    workingDirectory: launcherWorkingDirectory(
      workingDirectory,
      sandboxed: sandboxed,
    ),
  );
}

/// Builds the argv for [exe]+[args]. When [sandboxed] the command is
/// routed through `flatpak-spawn --host` (with `--directory` carrying
/// the host-side cwd); otherwise it runs the binary directly. Pure —
/// the sandbox decision is injected so tests cover both branches.
List<String> hostArgv(
  String exe,
  List<String> args, {
  required bool sandboxed,
  String? workingDirectory,
}) {
  if (!sandboxed) return [exe, ...args];
  return [
    'flatpak-spawn',
    if (workingDirectory != null) '--directory=$workingDirectory',
    '--host',
    exe,
    ...args,
  ];
}

/// cwd for the *launcher* process itself. Under Flatpak the target's
/// cwd rides `--directory` to the host side of the spawn; the
/// launcher (flatpak-spawn) must keep its own cwd — [workingDirectory]
/// may be a host-only path invisible inside the sandbox
/// (`--filesystem=home` only), which would make the spawn throw
/// before flatpak-spawn even runs.
String? launcherWorkingDirectory(
  String? workingDirectory, {
  required bool sandboxed,
}) => sandboxed ? null : workingDirectory;

/// True if [binary] is found on PATH.
Future<bool> commandAvailable(String binary) async {
  try {
    final result = await runHost('which', [binary]);
    return result.exitCode == 0;
  } catch (_) {
    // A spawn failure is "not available" — callers probe with this
    // (several unawaited), so a ProcessException must not escape.
    return false;
  }
}
