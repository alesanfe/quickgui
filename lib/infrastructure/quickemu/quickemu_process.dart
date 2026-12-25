import 'dart:io';

import 'package:quickgui/infrastructure/process/process_runner.dart';
import 'package:quickgui/infrastructure/process/process_termination.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_contract.dart';

/// Process boundary for the quickemu toolchain binaries.
class QuickemuProcess {
  const QuickemuProcess(this._runner);

  final ProcessRunner _runner;

  /// Backstop applied by the real runner when no explicit bound is
  /// given: nothing may pend forever — a wedged tool must not freeze
  /// the UI or leak a process the caller already gave up on.
  static const defaultTimeout = Duration(minutes: 15);

  Future<ProcessResult> quickemu(List<String> arguments, {Duration? timeout}) =>
      _runner.run(
        quickemuBinary,
        arguments,
        timeout: timeout ?? defaultTimeout,
      );

  Future<ProcessResult> quickget(
    List<String> arguments, {
    String? workingDirectory,
    Duration? timeout,
  }) => _runner.run(
    quickgetBinary,
    arguments,
    workingDirectory: workingDirectory,
    timeout: timeout ?? defaultTimeout,
  );

  Future<ProcessResult> quickreport() =>
      _runner.run(quickreportBinary, [], timeout: defaultTimeout);

  /// Port-registry query — short bound: the tool is a filesystem
  /// read with a mkdir spin-lock, never a long runner.
  Future<ProcessResult> quickemuPorts(List<String> arguments) => _runner.run(
    quickemuPortsBinary,
    arguments,
    timeout: const Duration(seconds: 10),
  );

  Future<ProcessResult> chunkcheck(String isoPath) => _runner.run(
    quickgetBinary,
    [...chunkcheckSubcommand, isoPath],
    timeout: defaultTimeout,
  );

  /// QGUI-P0-032 no-orphans: the download child spawns as a process
  /// group leader where the host allows it, so cancellation can signal
  /// the whole tree — quickget's post-processing children (qemu-img,
  /// xorriso) must die with it, not finish their work orphaned.
  Future<Process> startQuickget(
    List<String> arguments, {
    String? workingDirectory,
  }) {
    final (executable, args) = groupLeaderSpawn(quickgetBinary, arguments);
    return _runner.start(executable, args, workingDirectory: workingDirectory);
  }

  /// Starts a live quickemu process — needed for cancellable and
  /// progress-reporting structured operations.
  Future<Process> startQuickemu(List<String> arguments) =>
      _runner.start(quickemuBinary, arguments);
}
