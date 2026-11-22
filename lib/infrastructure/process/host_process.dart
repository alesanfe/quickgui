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
  final argv = hostArgv(
    exe,
    args,
    workingDirectory: workingDirectory,
    sandboxed: HostPlatform.isFlatpak,
  );
  return Process.run(
    argv.first,
    argv.sublist(1),
    workingDirectory: workingDirectory,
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

/// Prefix a shell command so it runs on the host when sandboxed.
String hostWrap(String command) =>
    hostWrapFor(command, sandboxed: HostPlatform.isFlatpak);

/// Pure variant of [hostWrap] — injects the sandbox decision for tests.
String hostWrapFor(String command, {required bool sandboxed}) =>
    sandboxed ? 'flatpak-spawn --host $command' : command;

/// True if [binary] is found on PATH.
Future<bool> commandAvailable(String binary) async {
  final result = await runHost('which', [binary]);
  return result.exitCode == 0;
}
