import 'dart:io';

import 'package:quickgui/infrastructure/process/process_runner.dart';

/// Records invocations and returns canned results.
///
/// Strict by design (QGU-039): a command with no entry in [results]
/// throws [StateError] instead of silently succeeding — a test that
/// forgets to configure the backend must fail loudly, not pass on a
/// phantom exit 0. Configure every executable the code under test may
/// invoke (`runner.results['quickemu'] = ProcessResult(...)`).
///
/// [start] cannot return a fake `dart:io` Process, so it spawns a
/// real trivial `echo` that exits immediately — only use this fake
/// for `run`-style callers; tests needing controllable streams should
/// drive the backend's `RunningProc` port with the FakeProcess double
/// in this directory instead.
class FakeProcessRunner implements ProcessRunner {
  final results = <String, ProcessResult>{};
  final calls = <List<String>>[];
  final workingDirs = <String?>[];
  final environments = <Map<String, String>?>[];

  ProcessResult _resultFor(String executable) {
    final r = results[executable];
    if (r == null) {
      throw StateError(
        'FakeProcessRunner: no ProcessResult configured for '
        '"$executable" — add runner.results[\'$executable\'] = '
        'ProcessResult(...) or the test is exercising an '
        'unconfigured code path',
      );
    }
    return r;
  }

  @override
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Duration? timeout,
    Map<String, String>? environment,
  }) async {
    calls.add([executable, ...arguments]);
    workingDirs.add(workingDirectory);
    environments.add(environment);
    return _resultFor(executable);
  }

  @override
  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) {
    calls.add([executable, ...arguments]);
    workingDirs.add(workingDirectory);
    environments.add(environment);
    // Real but trivial process — dart:io Process cannot be faked.
    // It exits immediately; only suitable for callers that ignore
    // the stream contents.
    return Process.start('echo', []);
  }
}
