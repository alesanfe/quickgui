import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/domain/automation_event.dart';
import 'package:quickgui/features/automation/domain/automation_run.dart';

/// AUT-CON-004: versioned JSONL fixtures — the same streams the engine
/// emits, replayed through the GUI's parser/folder. Guards the contract
/// documented in quickemu/docs/automation-contract.md.
void main() {
  List<String> fixture(String name) =>
      File('test/fixtures/automation/$name')
          .readAsLinesSync()
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();

  AutomationRun replay(List<String> lines) {
    final run = AutomationRun();
    for (final l in lines) {
      final e = AutomationEvent.parse(l);
      if (e != null) run.apply(e);
    }
    return run;
  }

  group('contract fixtures', () {
    test('completed run folds to terminal success with sealed evidence', () {
      final run = replay(fixture('completed.jsonl'));
      // AUT-CON-001: protocol handshake recorded.
      expect(run.protocolVersion, 1);
      expect(run.producerVersion, '5.0.0');
      expect(run.status, AutomationRunStatus.completed);
      expect(run.isTerminal, isTrue);
      expect(run.progress, 1);
      expect(run.sshPort, 2222);
      // AUT-STA-004: plan.resolved carries the journal identity so
      // the status poll can start before run.completed.
      expect(run.opId, 'op-abc123');
      expect(run.vmDir, '/tmp/wd/myvm');
      expect(run.artifactsDir, contains('run-abc'));
      expect(run.artifactSealed, isTrue);
      expect(run.artifactDirectory, contains('run-abc'));
      expect(run.artifacts, hasLength(6));
      expect(
        run.artifacts.firstWhere((a) => a.path == 'SHA256SUMS').type,
        'checksums',
      );
      expect(run.results.single.name, 'ssh-ping');
      expect(run.results.single.pass, isTrue);
      expect(run.steps, hasLength(6));
      expect(
        run.steps.every((s) => s.status == AutomationStepStatus.done),
        isTrue,
      );
    });

    test('failed run carries structured diagnostics + partial artifacts', () {
      final run = replay(fixture('failed_diagnostics.jsonl'));
      expect(run.status, AutomationRunStatus.failed);
      expect(run.errorCode, 'INSTALL_TIMEOUT');
      expect(run.failureRecoverable, isTrue);
      expect(run.failureResumable, isTrue);
      expect(run.diagnosticsAvailable, isTrue);
      final d = run.diagnostics!;
      expect(d.reason, 'install-failed');
      expect(d.phase, 'await-install');
      expect(d.serialTail, contains('last serial lines'));
      expect(d.serialTruncated, isTrue);
      expect(d.seedTail, contains('kickstart'));
      expect(d.screenshots, ['screen-timeout.ppm']);
      // Partial manifest still folds after run.failed.
      expect(run.artifactSealed, isFalse);
      expect(run.artifacts, hasLength(4));
    });

    test('resumed stream preserves sequence numbers and completes', () {
      final events = fixture('resumed.jsonl')
          .map(AutomationEvent.parse)
          .whereType<AutomationEvent>()
          .toList();
      // AUT-CON-002: resume must NOT restart seq at 1.
      expect(events.first.seq, 12);
      expect(events.first.type, AutomationEvent.runResumed);
      final run = replay(fixture('resumed.jsonl'));
      expect(run.resumed, isTrue);
      expect(run.fromStep, 2);
      // Steps before fromStep are marked done.
      expect(run.steps[0].status, AutomationStepStatus.done);
      expect(run.steps[1].status, AutomationStepStatus.done);
      expect(run.status, AutomationRunStatus.completed);
      // AUT-STA-005: resume re-publishes identity via run.identity —
      // the journal id survives the restart.
      expect(run.opId, 'op-res9');
      expect(run.vmDir, '/tmp/wd/resvm');
    });

    test('unknown events and malformed lines never crash the fold', () {
      final run = replay(fixture('unknown_and_malformed.jsonl'));
      // Terminal state is set by run.failed; the trailing
      // step.completed/run.completed must not resurrect it.
      expect(run.status, AutomationRunStatus.failed);
      expect(run.errorCode, 'X');
      expect(run.diagnostics, isNotNull);
      expect(run.artifactSealed, isTrue);
    });

    test('provisioning events fold ops, expectations and provenance', () {
      final run = replay(fixture('provisioning.jsonl'));
      // AUT-TOML-001/AUT-RUN-007: hash + origin travel with the run.
      expect(run.profileHash, startsWith('9f86d081'));
      expect(run.origin, 'gui');
      // AUT-FILE-005/AUT-CMD-004: provision ops fold started→completed.
      expect(run.provisionOps, hasLength(2));
      final file = run.provisionOps.firstWhere((o) => o.kind == 'file');
      expect(file.key, '/etc/motd');
      expect(file.status, 'completed');
      expect(file.detail, contains('42 B'));
      final cmd = run.provisionOps.firstWhere((o) => o.kind == 'command');
      expect(cmd.key, 'enable-qa');
      expect(cmd.status, 'completed');
      expect(cmd.detail, contains('rc=0'));
      // AUT-VER-003: expected/matched surface on the failing check.
      final bad = run.results.firstWhere((r) => !r.pass);
      expect(bad.expected, 'git version');
      expect(bad.matched, isFalse);
      final ok = run.results.firstWhere((r) => r.pass);
      expect(ok.expected, 'provvm');
      expect(ok.matched, isTrue);
      // Legacy single-shot provision.command (no status field) still
      // folds — covered in legacy_v0 below.
    });

    test('warning events fold into the run warnings list', () {
      // AUT-ERR-003: engine warnings (VISUAL_FALLBACK, SOURCE_CHANGED,
      // profile drift) must reach the UI — they used to fold into
      // nothing. Bounded, code-prefixed, terminal-safe.
      final run = AutomationRun();
      void warn(String json) {
        final e = AutomationEvent.parse(json);
        if (e != null) run.apply(e);
      }

      warn(
        '{"event":"warning","data":{"code":"SOURCE_CHANGED",'
        '"message":"provision file /x changed"}}',
      );
      warn('{"event":"warning","data":{"message":"plain warning"}}');
      expect(run.warnings, hasLength(2));
      expect(run.warnings.first, 'SOURCE_CHANGED: provision file /x changed');
      expect(run.warnings.last, 'plain warning');
      // Warnings still fold after a terminal event (partial evidence
      // window) — and an oversize message is bounded.
      warn('{"event":"run.failed","data":{"code":"X","error":"boom"}}');
      final big = 'y' * 9000;
      warn('{"event":"warning","data":{"message":"$big"}}');
      expect(run.warnings, hasLength(3));
      expect(run.warnings.last.length, lessThan(2100));
    });

    test('cancelled run reports CANCELLED without resumable flag', () {
      final run = replay(fixture('cancelled.jsonl'));
      expect(run.status, AutomationRunStatus.cancelled);
      expect(run.errorCode, 'CANCELLED');
      expect(run.failureRecoverable, isTrue);
      expect(run.failureResumable, isFalse);
      expect(run.origin, 'batch');
    });

    test('legacy v0 stream (no protocol/new fields) still folds', () {
      final run = replay(fixture('legacy_v0.jsonl'));
      // Pre-protocol streams parse as version 0.
      expect(run.protocolVersion, 0);
      expect(run.status, AutomationRunStatus.completed);
      // New fields degrade to empty/false — never crash.
      expect(run.profileHash, isEmpty);
      expect(run.origin, isEmpty);
      // Legacy provision.command (name/rc/output only) folds to an op.
      expect(run.provisionOps, hasLength(1));
      expect(run.provisionOps.single.kind, 'command');
      expect(run.provisionOps.single.key, 'apt-update');
      expect(run.provisionOps.single.status, 'completed');
      // Legacy verify.result has no expected/matched.
      expect(run.results.single.expected, isEmpty);
      expect(run.results.single.matched, isTrue);
    });

    test('provision.user/sysctl/scrub and rebooting fold into ops', () {
      final run = AutomationRun();
      void ev(String json) {
        final e = AutomationEvent.parse(json);
        if (e != null) run.apply(e);
      }

      ev(
        '{"event":"provision.user","data":{"name":"agent","status":"started"}}',
      );
      ev(
        '{"event":"provision.user","data":{"name":"agent","rc":0,'
        '"status":"completed"}}',
      );
      ev(
        '{"event":"provision.sysctl","data":{"count":2,'
        '"status":"completed","rc":0}}',
      );
      ev(
        '{"event":"provision.scrub","data":{"item":"machine-id",'
        '"status":"done"}}',
      );
      ev(
        '{"event":"provision.scrub","data":{"item":"ssh-host-keys",'
        '"status":"partial"}}',
      );
      ev(
        '{"event":"provision.command","data":{"name":"kmod",'
        '"status":"rebooting"}}',
      );

      expect(run.provisionOps, hasLength(5));
      final user = run.provisionOps.firstWhere((o) => o.kind == 'user');
      expect(user.key, 'agent');
      expect(user.status, 'completed');
      final sysctl = run.provisionOps.firstWhere((o) => o.kind == 'sysctl');
      expect(sysctl.detail, contains('2 keys'));
      expect(
        run.provisionOps.firstWhere((o) => o.key == 'ssh-host-keys').status,
        'partial',
      );
      expect(
        run.provisionOps.firstWhere((o) => o.key == 'kmod').status,
        'rebooting',
      );
    });

    test('provision.desktop folds into a desktop op and describes', () {
      final run = AutomationRun();
      void ev(String json) {
        final e = AutomationEvent.parse(json);
        if (e != null) run.apply(e);
      }

      ev(
        '{"event":"provision.desktop","data":{"autologin":true,'
        '"user":"alice","dm":"sddm","rc":0,'
        '"enabled":"sddm display-manager"}}',
      );
      ev(
        '{"event":"provision.desktop","data":{"autologin":true,'
        '"user":"alice","dm":"sddm","rc":1}}',
      );

      // Same user key folds both records onto one op; the later rc
      // verdict wins.
      final ops = run.provisionOps.where((o) => o.kind == 'desktop');
      expect(ops, hasLength(1));
      expect(ops.single.key, 'alice');
      expect(ops.single.status, 'failed');

      final described = AutomationEvent.parse(
        '{"event":"provision.desktop","data":{"autologin":true,'
        '"user":"alice","dm":"sddm","rc":0,"enabled":"sddm"}}',
      )!.describe();
      expect(described, contains('alice'));
      expect(described, contains('sddm'));
      expect(described, isNot(contains('provision.desktop')));
    });

    test('verify.result carries the check type for host-side badges', () {
      final run = AutomationRun();
      void ev(String json) {
        final e = AutomationEvent.parse(json);
        if (e != null) run.apply(e);
      }

      ev(
        '{"event":"verify.result","data":{"name":"vm-running","pass":true,'
        '"type":"proc","severity":"required","status":"passed"}}',
      );
      ev(
        '{"event":"verify.result","data":{"name":"ssh-alive","pass":true,'
        '"type":"command","severity":"required","status":"passed"}}',
      );
      expect(run.results.first.type, 'proc');
      expect(run.results.last.type, 'command');
    });

    test('verify.result folds attempts/duration/position', () {
      final run = AutomationRun();
      final e = AutomationEvent.parse(
        '{"event":"verify.result","data":{"name":"network-dns",'
        '"pass":true,"status":"passed","type":"command","attempts":3,'
        '"durationMs":4120,"index":9,"total":15,"output":"ok"}}',
      );
      run.apply(e!);
      final r = run.results.single;
      expect(r.attempts, 3);
      expect(r.durationMs, 4120);
      expect(r.index, 9);
      expect(r.total, 15);
    });

    test('verify.summary folds the aggregate verdict', () {
      final run = AutomationRun();
      final e = AutomationEvent.parse(
        '{"event":"verify.summary","data":{"total":15,'
        '"counts":{"passed":12,"blocked":2,"needsManualReview":1},'
        '"failed":0,"warned":2}}',
      );
      run.apply(e!);
      final s = run.verifySummary;
      expect(s, isNotNull);
      expect(s!.total, 15);
      expect(s.passed, 12);
      expect(s.counts['blocked'], 2);
      expect(s.failed, 0);
      expect(s.warned, 2);
      // describe() renders the aggregate, not a raw event name.
      expect(e.describe(), contains('12/15'));
    });
  });
}
