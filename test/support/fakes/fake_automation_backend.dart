import 'dart:async';
import 'dart:convert';

import 'package:quickgui/features/automation/application/ports/automation_backend.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';

/// Scripted `RunningProc`: feeds [lines] (already JSON-encoded or plain)
/// onto stdout then completes [exitCode] with [exit]. Emission is manual
/// via [emit] — the controller subscribes after startRun returns, so
/// emitting inside the backend call would race the listener attach.
class FakeRunningProc implements RunningProc {
  FakeRunningProc(this.lines, {this.exit = 0});

  final List<String> lines;
  final int exit;
  final _out = StreamController<List<int>>();
  final _err = StreamController<List<int>>();
  final _exit = Completer<int>();

  @override
  Stream<List<int>> get stdout => _out.stream;
  @override
  Stream<List<int>> get stderr => _err.stream;
  @override
  Future<int> get exitCode => _exit.future;

  @override
  bool kill() {
    if (!_exit.isCompleted) _exit.complete(137);
    return true;
  }

  /// Push all lines then close; exitCode resolves after a small delay so
  /// a terminal event always precedes process exit (real-engine order).
  void emit() {
    for (final l in lines) {
      _out.add(utf8.encode('$l\n'));
    }
    unawaited(_out.close());
    unawaited(_err.close());
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 50),
        () => _exit.complete(exit),
      ),
    );
  }
}

/// In-memory `AutomationBackend` for widget/capture harnesses: every
/// method resolves synchronously with configurable results and records
/// calls, so tests never spawn a real `quickprovision` process inside
/// FakeAsync (a pending process timer otherwise fails the test).
class FakeAutomationBackend implements AutomationBackend {
  bool available = true;
  AutomationPlanResult planResult = const AutomationPlanResult();
  List<AutomationRunSummary> runs = const [];
  AutomationOpStatus? statusResult;
  AutomationIntegrityResult? integrityResult;
  ProcResult cancelResult = const ProcResult(0, '', '');

  /// Proc handed out by the last start/resume/reconfigure call — the
  /// test emits it explicitly once listeners are attached.
  FakeRunningProc? lastProc;
  FakeRunningProc? nextProc;

  final List<String> calls = [];

  @override
  @override
  Future<AutomationValidationResult?> validate(String profilePath) async =>
      null;

  @override
  Future<bool> checkAvailability() async => available;

  @override
  Future<AutomationPlanResult> plan(
    String profilePath, {
    Map<String, String>? environment,
  }) async {
    calls.add('plan:$profilePath');
    return planResult;
  }

  @override
  Future<RunningProc> startRun(
    String profilePath,
    String workDir, {
    Map<String, String>? environment,
  }) async {
    calls.add('start:$profilePath:$workDir');
    return lastProc = nextProc ?? FakeRunningProc(const []);
  }

  @override
  Future<RunningProc> startAttachRun(
    String profilePath,
    String workDir,
    String attachTarget, {
    Map<String, String>? environment,
  }) async {
    calls.add('attach:$profilePath:$workDir:$attachTarget');
    return lastProc = nextProc ?? FakeRunningProc(const []);
  }

  @override
  Future<RunningProc> resumeRun(
    String vmDir, {
    Map<String, String>? environment,
  }) async {
    calls.add('resume:$vmDir');
    return lastProc = nextProc ?? FakeRunningProc(const []);
  }

  @override
  Future<RunningProc> reconfigureRun(
    String profilePath,
    String vmDir, {
    Map<String, String>? environment,
    String runId = '',
  }) async {
    calls.add('reconfigure:$profilePath:$vmDir:$runId');
    return lastProc = nextProc ?? FakeRunningProc(const []);
  }

  @override
  Future<ProcResult> cancel(String vmDir, String operationId) async {
    calls.add('cancel:$vmDir:$operationId');
    return cancelResult;
  }

  @override
  Future<AutomationOpStatus?> status(String vmDir, String operationId) async {
    calls.add('status:$vmDir:$operationId');
    return statusResult;
  }

  @override
  Future<List<AutomationRunSummary>> listRuns(String vmDir) async {
    calls.add('listRuns:$vmDir');
    return runs;
  }

  @override
  Future<AutomationIntegrityResult?> verifyArtifacts(
    String artifactsDir,
  ) async {
    calls.add('verifyArtifacts:$artifactsDir');
    return integrityResult;
  }
}
