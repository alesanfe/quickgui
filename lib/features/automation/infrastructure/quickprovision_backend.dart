import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quickgui/features/automation/application/ports/automation_backend.dart';
import 'package:quickgui/features/automation/domain/profile_validation.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/infrastructure/process/process_runner.dart';
import 'package:quickgui/infrastructure/process/process_termination.dart';
import 'package:quickgui/infrastructure/process/running_proc.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_contract.dart';

/// AutomationBackend backed by the `quickprovision` executable. All process
/// spawns go through [ProcessRunner] so the Flatpak sandbox escape is
/// honoured exactly like the quickemu/quickget paths.
class QuickprovisionBackend implements AutomationBackend {
  QuickprovisionBackend(
    ProcessRunner runner, {
    String Function()? workingDirectory,
    this.opTimeout = const Duration(seconds: 15),
  }) : _runner = WorkingDirectoryRunner(runner, workingDirectory);

  final ProcessRunner _runner;

  /// Bound for the quick journal reads (`status`, `list`, `plan`,
  /// `validate`, `cancel`, `--version`) — a wedged engine must fail
  /// the call, not park the caller forever. `verify-artifacts` is
  /// exempt: it hashes whole artifact files and legitimately runs
  /// for minutes on multi-GB images.
  final Duration opTimeout;

  /// QGUI-P0-032 no-orphans: the pipeline spawns qemu and ISO tooling
  /// children, so runs start as process-group leaders where the host
  /// allows it — the last-resort termination can then reach the whole
  /// tree, not just the engine. Cooperative journal cancellation stays
  /// the primary path; this only backs the forced escalation.
  Future<SystemRunningProc> _spawnGroupLed(
    List<String> args, {
    Map<String, String>? environment,
  }) async {
    final (exe, wrapped) = groupLeaderSpawn(quickprovisionBinary, args);
    return SystemRunningProc(
      await _runner.start(exe, wrapped, environment: environment),
      groupLeader: groupKillSupported,
    );
  }

  @override
  Future<bool> checkAvailability() async {
    try {
      final r = await _runner.run(quickprovisionBinary, [
        '--version',
      ], timeout: opTimeout);
      return r.exitCode == 0;
    } on ProcessException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  @override
  Future<AutomationPlanResult> plan(
    String profilePath, {
    Map<String, String>? environment,
  }) async {
    try {
      final r = await _runner.run(
        quickprovisionBinary,
        ['plan', '--profile', profilePath],
        environment: environment,
        timeout: opTimeout,
      );
      final decoded = jsonDecode('${r.stdout}');
      if (decoded is! Map) {
        return AutomationPlanResult(
          error: r.exitCode == 0 ? 'empty plan output' : 'plan failed',
        );
      }
      // v1 envelope: {data: {...}} on success, {errors: [...]} on
      // failure — a null `data` must NOT fall through to the bare-map
      // fallback or the error envelope itself becomes a "plan".
      final data = decoded['data'];
      if (data is Map) {
        return AutomationPlanResult(
          plan: ProvisionPlan(Map<String, dynamic>.from(data)),
        );
      }
      final err = _envelopeError(decoded);
      if (err != null ||
          decoded['success'] == false ||
          decoded.containsKey('data')) {
        return AutomationPlanResult(error: err ?? 'plan failed');
      }
      // Pre-envelope binary: the whole map IS the payload.
      return AutomationPlanResult(
        plan: ProvisionPlan(Map<String, dynamic>.from(decoded)),
      );
    } on ProcessException {
      return const AutomationPlanResult(error: 'quickprovision not found');
    } on FormatException {
      return const AutomationPlanResult(error: 'unparseable plan output');
    } on TimeoutException {
      return const AutomationPlanResult(error: 'plan timed out');
    }
  }

  @override
  Future<AutomationValidationResult?> validate(String profilePath) async {
    try {
      final r = await _runner.run(quickprovisionBinary, [
        'validate',
        '--profile',
        profilePath,
      ], timeout: opTimeout);
      final decoded = jsonDecode('${r.stdout}');
      // v1 envelope only — a pre-envelope/older binary prints usage
      // text (unknown command) which fails to decode → null, and the
      // caller falls back to plan's own BAD_PROFILE surface.
      final data = decoded is Map ? decoded['data'] : null;
      if (data is! Map) return null;
      final raw = data['issues'];
      final issues = <ProfileIssue>[];
      if (raw is List) {
        for (final it in raw) {
          if (it is! Map) continue;
          issues.add(
            ProfileIssue(
              code: '${it['code'] ?? ''}',
              field: '${it['field'] ?? ''}',
              message: '${it['message'] ?? ''}',
              parameters: it['parameters'] is Map
                  ? Map<String, Object?>.from(it['parameters'] as Map)
                  : const {},
            ),
          );
        }
      }
      return AutomationValidationResult(
        valid: data['valid'] == true,
        issues: issues,
      );
    } on ProcessException {
      return null;
    } on FormatException {
      return null;
    } on TimeoutException {
      return null;
    }
  }

  /// Extracts a human-readable message from a v1 error envelope —
  /// {"errors":[{code,message}]} or {"error":{...}} shapes.
  static String? _envelopeError(Map<dynamic, dynamic> decoded) {
    final errs = decoded['errors'];
    if (errs is List && errs.isNotEmpty) {
      final e0 = errs.first;
      if (e0 is Map) {
        final code = '${e0['code'] ?? ''}';
        final msg = '${e0['message'] ?? e0['error'] ?? ''}';
        return code.isEmpty ? msg : '$code: $msg';
      }
    }
    final err = decoded['error'];
    if (err is Map) {
      final code = '${err['code'] ?? ''}';
      final msg = '${err['message'] ?? err['error'] ?? ''}';
      return code.isEmpty ? msg : '$code: $msg';
    }
    if (err is String) return err;
    return null;
  }

  @override
  Future<RunningProc> startRun(
    String profilePath,
    String workDir, {
    Map<String, String>? environment,
  }) => _spawnGroupLed([
    'run',
    '--profile',
    profilePath,
    '--dir',
    workDir,
  ], environment: environment);

  @override
  Future<RunningProc> startAttachRun(
    String profilePath,
    String workDir,
    String attachTarget, {
    Map<String, String>? environment,
  }) => _spawnGroupLed([
    'run',
    '--profile',
    profilePath,
    '--dir',
    workDir,
    '--attach',
    attachTarget,
  ], environment: environment);

  @override
  Future<RunningProc> resumeRun(
    String vmDir, {
    Map<String, String>? environment,
  }) => _spawnGroupLed(['resume', '--vmdir', vmDir], environment: environment);

  @override
  Future<RunningProc> reconfigureRun(
    String profilePath,
    String vmDir, {
    Map<String, String>? environment,
    String runId = '',
  }) => _spawnGroupLed([
    'reconfigure',
    '--profile',
    profilePath,
    '--vmdir',
    vmDir,
    if (runId.isNotEmpty) ...['--run', runId],
  ], environment: environment);

  @override
  Future<ProcResult> cancel(String vmDir, String operationId) async {
    try {
      final r = await _runner.run(quickprovisionBinary, [
        'cancel',
        '--vmdir',
        vmDir,
        '--id',
        operationId,
      ], timeout: opTimeout);
      return ProcResult(r.exitCode, r.stdout, r.stderr);
    } on TimeoutException {
      return const ProcResult(124, '', 'cancel timed out');
    }
  }

  @override
  Future<AutomationOpStatus?> status(String vmDir, String operationId) async {
    try {
      final r = await _runner.run(quickprovisionBinary, [
        'status',
        '--vmdir',
        vmDir,
        '--id',
        operationId,
      ], timeout: opTimeout);
      if (r.exitCode != 0) return null;
      final decoded = jsonDecode('${r.stdout}');
      // The journal prints one JSON object; tolerate a v1 envelope too.
      final data = decoded is Map && decoded['data'] is Map
          ? decoded['data']
          : decoded;
      return AutomationOpStatus.fromJson(data);
    } on ProcessException {
      return null;
    } on FormatException {
      return null;
    } on TimeoutException {
      return null;
    }
  }

  @override
  Future<List<AutomationRunSummary>> listRuns(String vmDir) async {
    try {
      final r = await _runner.run(quickprovisionBinary, [
        'list',
        '--vmdir',
        vmDir,
      ], timeout: opTimeout);
      if (r.exitCode != 0) return const [];
      final decoded = jsonDecode('${r.stdout}');
      if (decoded is! List) return const [];
      return [for (final item in decoded) ?AutomationRunSummary.fromJson(item)];
    } on ProcessException {
      return const [];
    } on FormatException {
      return const [];
    } on TimeoutException {
      return const [];
    }
  }

  @override
  Future<AutomationIntegrityResult?> verifyArtifacts(
    String artifactsDir,
  ) async {
    try {
      final r = await _runner.run(quickprovisionBinary, [
        'verify-artifacts',
        '--dir',
        artifactsDir,
      ]);
      // rc=1 also carries a valid verdict (bad>0) — parse stdout either
      // way; only transport/parse failures yield null.
      if (r.stdout.toString().trim().isEmpty) return null;
      final decoded = jsonDecode('${r.stdout}');
      return AutomationIntegrityResult.fromJson(decoded);
    } on ProcessException {
      return null;
    } on FormatException {
      return null;
    }
  }
}
