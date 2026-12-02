import 'dart:convert';

import 'package:quickgui/features/machines/domain/backend_envelopes.dart';

/// One record of the `quickprovision run` JSONL event stream.
///
/// The engine emits a superset of these fields; unknown keys are kept
/// in [data] so the UI can grow with the stream. Records that are not
/// JSON objects (or carry no `event` type) parse to null — callers
/// treat them as free-form log lines.
class AutomationEvent {
  const AutomationEvent({
    required this.seq,
    required this.ts,
    required this.type,
    required this.run,
    required this.vm,
    required this.data,
  });

  final int seq;
  final String ts;
  final String type;
  final String run;
  final String vm;
  final Map<String, dynamic> data;

  // Lifecycle events the UI keys off — kept as constants so a typo in
  // a switch arm is a compile error, not a silent dead branch.
  static const runStarted = 'run.started';
  static const runResumed = 'run.resumed';
  static const runIdentity = 'run.identity';
  static const protocol = 'protocol';
  static const planResolved = 'plan.resolved';
  static const stepStarted = 'step.started';
  static const stepProgress = 'step.progress';
  static const stepCompleted = 'step.completed';
  static const stepFailed = 'step.failed';
  static const provisionCommand = 'provision.command';
  static const provisionFile = 'provision.file';
  static const provisionUser = 'provision.user';
  static const provisionSysctl = 'provision.sysctl';
  static const provisionScrub = 'provision.scrub';
  static const provisionSkip = 'provision.skip';
  static const provisionDesktop = 'provision.desktop';
  static const verifyResult = 'verify.result';
  static const verifyRepair = 'verify.repair';
  static const verifySummary = 'verify.summary';
  static const verifyDrift = 'verify.drift';
  static const runDiagnostics = 'run.diagnostics';
  static const artifacts = 'artifacts';
  static const warning = 'warning';
  static const runCompleted = 'run.completed';
  static const runFailed = 'run.failed';
  static const runVmDeleted = 'run.vm_deleted';

  static AutomationEvent? parse(String line) {
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final type = decoded['event'];
    if (type is! String || type.isEmpty) return null;
    final data = decoded['data'];
    return AutomationEvent(
      seq: finiteJsonInt(decoded['seq']),
      ts: '${decoded['ts'] ?? ''}',
      type: type,
      run: '${decoded['run'] ?? ''}',
      vm: '${decoded['vm'] ?? ''}',
      data: data is Map ? Map<String, dynamic>.from(data) : const {},
    );
  }

  /// Short single-line rendering for the on-page log tail.
  String describe() {
    final d = data;
    return switch (type) {
      runStarted =>
        'run ${d['profile'] ?? ''} — ${d['os']} ${d['release']}'
            '${d['reuse'] == true ? ' (reusing VM)' : ''}'
            '${d['mode'] == 'reconfigure' ? ' (reconfigure → ${d['targetRun']})' : ''}'
            '${d['provider'] == 'attach' ? ' (attach → existing VM)' : ''}',
      runResumed => 'resumed from step ${d['fromStep']}',
      protocol =>
        'protocol ${d['name'] ?? 'quickprovision-jsonl'} v${d['version'] ?? '?'}',
      warning => '⚠ ${d['message'] ?? d['code'] ?? ''}',
      planResolved => 'conf: ${d['conf'] ?? ''}',
      stepStarted => '▶ ${d['step']}',
      stepProgress => '  ${d['message'] ?? ''}',
      stepCompleted => '✓ ${d['step']}',
      stepFailed => '✗ ${d['step']}: ${d['error'] ?? ''}',
      provisionCommand =>
        // AUT-CMD-004: lifecycle records carry status; the legacy
        // single-shot record only has rc.
        'cmd ${d['name']}: ${d['status'] ?? 'rc=${d['rc']}'}'
            '${d['as'] is String && '${d['as']}'.isNotEmpty ? ' as ${d['as']}' : ''}',
      provisionFile =>
        'file ${d['destination']}: ${d['status'] ?? ''}'
            '${d['bytes'] is num ? ' (${d['bytes']} B)' : ''}',
      provisionUser => 'user ${d['name']}: ${d['status'] ?? ''}',
      provisionSysctl =>
        'sysctl (${d['count'] ?? '?'} keys): ${d['status'] ?? ''}',
      provisionScrub => 'scrub ${d['item']}: ${d['status'] ?? ''}',
      provisionSkip => () {
        final item = d['item'];
        final detail = d['detail'];
        final what = item is String && item.isNotEmpty
            ? '${d['section']}.$item'
            : '${d['section']}';
        return 'skip $what'
            '${detail is String && detail.isNotEmpty ? ' ($detail)' : ''}'
            ': ${d['reason'] ?? ''}';
      }(),
      provisionDesktop =>
        'desktop autologin ${d['user'] ?? ''} via ${d['dm'] ?? '?'}'
            ': rc=${d['rc'] ?? '?'}'
            '${d['enabled'] is String && '${d['enabled']}'.isNotEmpty ? ' (services: ${d['enabled']})' : ''}',
      verifyResult =>
        'check ${d['name']}: ${d['pass'] == true ? 'pass' : 'FAIL'}'
            '${d['repaired'] == true ? ' (repaired)' : ''}',
      verifyRepair => () {
        final action = d['action'];
        final target = action == 'package-install'
            ? '${d['package'] ?? ''}'
            : '';
        final status = d['status'];
        return 'repair ${d['name']}: '
                '${action is String ? '$action ' : ''}'
                '$target $status'
            .trim();
      }(),
      verifySummary => () {
        final c = d['counts'];
        final passed = c is Map ? c['passed'] ?? 0 : 0;
        final failed = d['failed'];
        final warned = d['warned'];
        return 'verify: $passed/${d['total'] ?? '?'} passed'
            '${failed is num && failed > 0 ? ' — $failed failed' : ''}'
            '${warned is num && warned > 0 ? ', $warned warned' : ''}';
      }(),
      verifyDrift => () {
        final c = d['counts'];
        int n(String k) => c is Map ? finiteJsonInt(c[k]) : 0;
        final parts = <String>[
          if (n('regressed') > 0) '${n('regressed')} regressed',
          if (n('fixed') > 0) '${n('fixed')} fixed',
          if (n('changed') > 0) '${n('changed')} changed',
          if (n('added') > 0) '${n('added')} added',
          if (n('removed') > 0) '${n('removed')} removed',
        ];
        final prev = d['previousRun'];
        return 'verify drift${prev is String && prev.isNotEmpty ? ' vs $prev' : ''}'
            '${parts.isEmpty ? '' : ': ${parts.join(', ')}'}';
      }(),
      runDiagnostics => 'diagnostics collected (${d['phase'] ?? ''})',
      artifacts =>
        'artifacts: ${(d['files'] is List) ? (d['files'] as List).length : 0} files${d['sealed'] == true ? ' (sealed)' : ''}',
      runCompleted => 'completed — ${d['vm']}',
      runFailed => 'failed [${d['code']}] ${d['error']}',
      runVmDeleted => 'vm ${d['vm'] ?? ''} deleted',
      _ => type,
    };
  }
}
