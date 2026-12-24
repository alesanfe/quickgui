import 'dart:io';

import 'package:quickgui/infrastructure/process/process_termination.dart';

import '../../features/machines/application/ports/proc.dart';

/// Adapts a dart:io [Process] to the domain [RunningProc] port type —
/// the single place where the raw type crosses the boundary.
class SystemRunningProc implements RunningProc {
  const SystemRunningProc(this._process, {this.groupLeader = false});

  final Process _process;

  /// Whether the spawn made this process a process-group leader
  /// (setsid). Only then may termination address the group as `-pid`
  /// — signalling a group that does not exist is a no-op, and worse,
  /// signalling without the flag when the group is the app's own
  /// would be fatal, so the knowledge must flow from the spawn site.
  final bool groupLeader;

  @override
  Stream<List<int>> get stdout => _process.stdout;
  @override
  Stream<List<int>> get stderr => _process.stderr;
  @override
  Future<int> get exitCode => _process.exitCode;
  @override
  bool kill() => _process.kill();

  @override
  Future<void> terminate({Duration grace = const Duration(seconds: 3)}) =>
      terminateProcessTree(_process, processGroup: groupLeader, grace: grace);
}
