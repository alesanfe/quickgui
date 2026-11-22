import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/domain/automation_event.dart';
import 'package:quickgui/features/automation/domain/automation_run.dart';

void main() {
  group('AutomationEvent.parse', () {
    test('parses a full record', () {
      final e = AutomationEvent.parse(
        '{"seq":3,"ts":"2026-01-01T00:00:00Z","event":"step.started",'
        '"run":"r1","vm":"vm1","data":{"step":"launch","index":4,"total":9}}',
      )!;
      expect(e.seq, 3);
      expect(e.type, 'step.started');
      expect(e.run, 'r1');
      expect(e.vm, 'vm1');
      expect(e.data['step'], 'launch');
    });

    test('returns null for non-JSON and type-less records', () {
      expect(AutomationEvent.parse('not json'), isNull);
      expect(AutomationEvent.parse('{"a":1}'), isNull);
      expect(AutomationEvent.parse('[1,2]'), isNull);
      expect(AutomationEvent.parse('{"event":""}'), isNull);
    });

    test('tolerates null/missing data', () {
      final e = AutomationEvent.parse(
        '{"seq":1,"event":"run.completed","data":null}',
      )!;
      expect(e.data, isEmpty);
    });
  });

  group('AutomationRun', () {
    AutomationRun feed(List<String> lines) {
      final run = AutomationRun();
      for (final l in lines) {
        final e = AutomationEvent.parse(l);
        if (e != null) run.apply(e);
      }
      return run;
    }

    test('folds a full successful pipeline', () {
      final run = feed([
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"p","os":"alpine-cloud","release":"v3.22","provider":"nocloud-image","steps":["resolve","acquire-image","prepare","launch","wait-ssh","provision","verify","shutdown","seal"]}}',
        '{"seq":2,"event":"step.started","run":"r1","data":{"step":"resolve","index":1,"total":9}}',
        '{"seq":3,"event":"step.completed","run":"r1","data":{"step":"resolve","index":1,"total":9,"progress":0.111}}',
        '{"seq":4,"event":"step.started","run":"r1","vm":"alpine-cloud-v3.22","data":{"step":"verify","index":7,"total":9}}',
        '{"seq":5,"event":"verify.result","run":"r1","data":{"name":"ssh-alive","pass":true,"rc":0,"output":""}}',
        '{"seq":6,"event":"verify.result","run":"r1","data":{"name":"hostname","pass":false,"rc":0,"output":"x"}}',
        '{"seq":7,"event":"step.completed","run":"r1","data":{"step":"verify","index":7,"total":9,"progress":0.777}}',
        '{"seq":8,"event":"run.completed","run":"r1","data":{"vm":"alpine-cloud-v3.22","dir":"/w/alpine-cloud-v3.22","artifacts":"/w/art"}}',
      ]);
      expect(run.runId, 'r1');
      expect(run.vmName, 'alpine-cloud-v3.22');
      expect(run.steps.length, 9);
      expect(run.steps[0].status, AutomationStepStatus.done);
      expect(run.steps[6].status, AutomationStepStatus.done);
      expect(run.results.length, 2);
      expect(run.passedChecks, 1);
      expect(run.status, AutomationRunStatus.completed);
      expect(run.progress, 1);
      expect(run.vmDir, '/w/alpine-cloud-v3.22');
      expect(run.isTerminal, isTrue);
    });

    test('marks failed step and run with code', () {
      final run = feed([
        '{"seq":1,"event":"run.started","run":"r2","data":{"steps":["resolve","launch"]}}',
        '{"seq":2,"event":"step.failed","run":"r2","data":{"step":"launch","error":"boom"}}',
        '{"seq":3,"event":"run.failed","run":"r2","data":{"error":"launch: boom","code":"STEP_FAILED"}}',
      ]);
      expect(run.steps[1].status, AutomationStepStatus.failed);
      expect(run.steps[1].error, 'boom');
      expect(run.status, AutomationRunStatus.failed);
      expect(run.errorCode, 'STEP_FAILED');
    });

    test('cancelled code maps to cancelled status', () {
      final run = feed([
        '{"seq":1,"event":"run.failed","run":"r3","data":{"error":"run cancelled","code":"CANCELLED"}}',
      ]);
      expect(run.status, AutomationRunStatus.cancelled);
    });

    test('resume pre-marks completed steps', () {
      final run = feed([
        '{"seq":10,"event":"run.resumed","run":"r4","data":{"profile":"p","fromStep":4,"steps":["a","b","c","d","e"]}}',
      ]);
      expect(run.resumed, isTrue);
      expect(
        run.steps.take(4).every((s) => s.status == AutomationStepStatus.done),
        isTrue,
      );
      expect(run.steps[4].status, AutomationStepStatus.pending);
    });

    test('protocol handshake stores contract version (AUT-CON-001)', () {
      final run = feed([
        '{"seq":0,"event":"protocol","run":"r5","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"5.0.0"}}',
        '{"seq":1,"event":"run.started","run":"r5","data":{"steps":["resolve"]}}',
      ]);
      expect(run.protocolVersion, 1);
      expect(run.producerVersion, '5.0.0');
      expect(run.steps, hasLength(1));
    });

    test('legacy stream without protocol stays at version 0', () {
      final run = feed([
        '{"seq":1,"event":"run.started","run":"r6","data":{"steps":["resolve"]}}',
      ]);
      expect(run.protocolVersion, 0);
      expect(run.status, AutomationRunStatus.running);
    });

    test('run.diagnostics folds structured tails and survives failure', () {
      final run = feed([
        '{"seq":1,"event":"run.diagnostics","run":"r7","data":{"reason":"install-failed","phase":"await-install","serial":{"path":"serial.log","tail":"kernel panic","truncated":true},"seed":{"path":"http.log","tail":"GET /preseed","truncated":false},"screenshots":[{"path":"screen-1.ppm","capturedAt":"t"}],"errors":["http.log: missing"]}}',
        '{"seq":2,"event":"run.failed","run":"r7","data":{"error":"timed out","code":"STEP_FAILED","phase":"await-install","recoverable":true,"resumable":true,"diagnosticsAvailable":true}}',
      ]);
      final d = run.diagnostics!;
      expect(d.reason, 'install-failed');
      expect(d.phase, 'await-install');
      expect(d.serialTail, 'kernel panic');
      expect(d.serialTruncated, isTrue);
      expect(d.seedTail, 'GET /preseed');
      expect(d.seedTruncated, isFalse);
      expect(d.screenshots, ['screen-1.ppm']);
      expect(d.errors, ['http.log: missing']);
      expect(run.diagnosticsAvailable, isTrue);
      expect(run.failurePhase, 'await-install');
      expect(run.failureResumable, isTrue);
      expect(run.failureRecoverable, isTrue);
      expect(run.status, AutomationRunStatus.failed);
    });

    test('artifacts manifest folds typed inventory and sealed flag', () {
      final run = feed([
        '{"seq":1,"event":"artifacts","run":"r8","data":{"directory":"/w/vm/.quickprovision/run-1","sealed":true,"files":[{"path":"events.jsonl","type":"event-log","size":100,"sha256":"abc"},{"path":"screen-1.ppm","type":"screenshot","size":50},{"path":"mystery.bin","type":"unknown","size":9},"not-a-map",{"size":1}]}}',
        '{"seq":2,"event":"run.completed","run":"r8","data":{"vm":"vm1"}}',
      ]);
      expect(run.artifactDirectory, '/w/vm/.quickprovision/run-1');
      expect(run.artifactSealed, isTrue);
      expect(run.artifacts, hasLength(3));
      expect(run.artifacts[0].type, 'event-log');
      expect(run.artifacts[0].sha256, 'abc');
      expect(run.artifacts[1].type, 'screenshot');
      expect(run.artifacts[2].type, 'unknown');
    });

    test('partial artifacts manifest on failure keeps sealed=false', () {
      final run = feed([
        '{"seq":1,"event":"artifacts","run":"r9","data":{"directory":"/w/vm/.quickprovision/run-2","sealed":false,"files":[{"path":"serial.log","type":"serial-log","size":10}]}}',
        '{"seq":2,"event":"run.failed","run":"r9","data":{"error":"x","code":"STEP_FAILED","diagnosticsAvailable":false}}',
      ]);
      expect(run.artifactSealed, isFalse);
      expect(run.artifacts, hasLength(1));
      expect(run.diagnosticsAvailable, isFalse);
    });

    test('unknown events between known ones do not break folding', () {
      final run = feed([
        '{"seq":0,"event":"protocol","run":"r10","data":{"version":99}}',
        '{"seq":1,"event":"run.started","run":"r10","data":{"steps":["a"]}}',
        '{"seq":2,"event":"some.future.event","run":"r10","data":{"x":1}}',
        '{"seq":3,"event":"run.completed","run":"r10","data":{"vm":"v"}}',
      ]);
      expect(run.protocolVersion, 99);
      expect(run.status, AutomationRunStatus.completed);
    });
    test('isSafeArtifactName rejects traversal and absolute paths', () {
      // AUT-TST-006/AUT-SEC-003: JSONL-supplied artifact paths must
      // never escape the artifact directory when opened.
      for (final ok in [
        'serial.log',
        'screen-20261115-213000.ppm',
        'sub/dir/file.txt',
      ]) {
        expect(isSafeArtifactName(ok), isTrue, reason: ok);
      }
      for (final bad in [
        '',
        '../escape',
        'a/../../b',
        '/etc/passwd',
        r'C:\windows',
        r'dir\file',
      ]) {
        expect(isSafeArtifactName(bad), isFalse, reason: bad);
      }
    });
    test('fold survives event floods and oversized payloads (AUT-TST-006)', () {
      final lines = <String>[
        '{"seq":0,"event":"run.started","run":"r","data":{"steps":["a","b"]}}',
      ];
      // 5k mid-step heartbeats — the model must stay O(n) bounded.
      for (var i = 0; i < 5000; i++) {
        lines.add(
          '{"seq":${i + 1},"event":"step.progress","run":"r",'
          '"data":{"step":"a","message":"tick $i"}}',
        );
      }
      // A multi-MB message and error must be truncated, not stored.
      lines.add(
        '{"seq":5001,"event":"step.progress","run":"r",'
        '"data":{"step":"a","message":"${'x' * (4 * 1024 * 1024)}"}}',
      );
      lines.add(
        '{"seq":5002,"event":"run.failed","run":"r",'
        '"data":{"code":"X","error":"${'y' * (8 * 1024 * 1024)}"}}',
      );
      final run = feed(lines);
      expect(run.status, AutomationRunStatus.failed);
      expect(run.steps.first.message.length, lessThanOrEqualTo(4097));
      expect(run.error.length, lessThanOrEqualTo(8193));
    });

    group('readiness (AUT-VER-005)', () {
      List<String> vr(
        String name, {
        String status = 'passed',
        String sev = 'required',
        bool pass = true,
      }) => [
        '{"seq":1,"event":"run.started","run":"r","data":{"steps":["verify"]}}',
        '{"seq":2,"event":"verify.result","run":"r","data":{"name":"$name","pass":$pass,"status":"$status","severity":"$sev"}}',
      ];

      test('no results is pending; all-pass is ready', () {
        expect(AutomationRun().readiness, RunReadiness.pending);
        final run = feed(vr('ssh-alive'));
        expect(run.readiness, RunReadiness.ready);
      });

      test('warning-severity failure rolls up readyWithWarnings', () {
        final run = feed([
          ...vr('ssh-alive'),
          '{"seq":3,"event":"verify.result","run":"r","data":{"name":"flutter-flutter-doctor","pass":false,"status":"failed","severity":"warning"}}',
        ]);
        expect(run.readiness, RunReadiness.readyWithWarnings);
        expect(run.purposeReadiness['flutter'], RunReadiness.readyWithWarnings);
        expect(run.purposeReadiness[''], RunReadiness.ready);
      });

      test(
        'required failure is failed — unless the purpose asserts isolation',
        () {
          var run = feed([
            '{"seq":3,"event":"verify.result","run":"r","data":{"name":"web-server-nginx-config","pass":false,"status":"failed","severity":"required"}}',
          ]);
          expect(run.readiness, RunReadiness.failed);
          expect(run.purposeReadiness['web-server'], RunReadiness.failed);

          run = feed([
            '{"seq":3,"event":"verify.result","run":"r","data":{"name":"malware-lab-shared-folders-disabled","pass":false,"status":"failed","severity":"required"}}',
          ]);
          expect(run.readiness, RunReadiness.unsafeForPurpose);
          expect(
            run.purposeReadiness['malware-lab'],
            RunReadiness.unsafeForPurpose,
          );
        },
      );

      test('blocked/notApplicable never fail the rollup', () {
        final run = feed([
          '{"seq":3,"event":"verify.result","run":"r","data":{"name":"docker-docker-run-smoke","pass":false,"status":"blocked","severity":"required","blockedBy":"docker-daemon"}}',
          '{"seq":4,"event":"verify.result","run":"r","data":{"name":"ssh-alive","pass":true,"status":"passed","severity":"required"}}',
        ]);
        expect(run.readiness, RunReadiness.ready);
      });
    });
  });
}
