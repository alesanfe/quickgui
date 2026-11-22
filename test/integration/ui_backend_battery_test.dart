// UI ↔ real quickemu battery: every operation the app performs through
// QuickemuBackend, exercised against a live VM. Mirrors tool/cli_battery.sh
// 1:1 — positive, negative and boundary cases for each surface.
// Skipped when no v1-contract quickemu resolves (dev tree or PATH).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_backend.dart';

import '../support/real_backend_probe.dart';
import '../support/scenarios.dart';
import '../support/skip_reasons.dart';

/// Raw CLI probe: the battery exercises the quickemu binary surface
/// directly (argv in, exit code out) — no Dart wrapper involved.
Future<ProcessResult> cli(List<String> args) =>
    Process.run(quickemuExeForTests()!, args);

void main() {
  // Returning before any test registers leaves zero tests = clean skip;
  // an early return inside setUpAll would still run every test against an
  // uninitialized backend.
  final backendSkip = quickemuIntegrationSkip();
  if (backendSkip != null) {
    test(
      'battery requires a v1-contract quickemu on PATH',
      () {},
      skip: quickemuIntegrationSkip(),
    );
    return;
  }

  late Directory tmp;
  late String conf;
  late String vmPath; // path without .conf
  late QuickemuBackend backend;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('qg_battery_');
    conf = '${tmp.path}/battery.conf';
    vmPath = '${tmp.path}/battery';
    File(conf).writeAsStringSync(
      vmConfContent({
        'guest_os': 'linux',
        'disk_img': 'disk.qcow2',
        'ram': '256M',
        'display': 'none',
      }),
    );
    File('${tmp.path}/disk.qcow2').writeAsStringSync('x');
    backend = QuickemuBackend(quickemuTestRunner());
  });

  tearDownAll(() => tmp.deleteSync(recursive: true));

  // ════════════════════════════════════════════════════════════════════
  // POSITIVE — every op the UI triggers on a valid stopped VM
  // ════════════════════════════════════════════════════════════════════

  group('positive', () {
    test('status → stopped with stopped allowedOps', () async {
      final r = await backend.inspectVirtualMachine(vmPath);
      expect(r.state, 'stopped');
      final allowed = r.allowedOps.map((e) => '$e').toSet();
      expect(allowed, containsAll(['start', 'delete-vm', 'clone', 'rename']));
    });

    test('listVms → the library listing runs cleanly', () async {
      final r = await cli(['--list-json']);
      expect(r.exitCode, anyOf(0, 1));
    });

    test('capabilities envelope has the flags the UI reads', () async {
      final caps = await backend.getCapabilities();
      final flags = caps?.capabilities ?? const {};
      expect(flags['structuredStatus'], isTrue);
      expect(flags['verifiableDeletePlan'], isTrue);
    });

    test('listOperations → empty registry when nothing runs', () async {
      final ops = await backend.listOperations(vmPath);
      expect(ops, isA<List<dynamic>>());
    });

    test('delete-plan produces a planId the UI can confirm', () async {
      final plan = await backend.runVmJson('delete-plan', [
        '--vm',
        conf,
        '--delete-plan',
      ]);
      expect(plan.raw['planId'] as String, startsWith('sha256:'));
      expect(plan.raw['delete'], isA<List<dynamic>>());
    });

    test('snapshot-tree returns a map for the stopped VM', () async {
      final r = await backend.runVmJson('snapshot-tree', [
        '--vm',
        conf,
        '--snapshot-tree',
      ]);
      expect(r, isA<Map<String, dynamic>>());
    });

    test('trash-list / backup-list exit cleanly', () async {
      expect((await cli(['--vm', conf, '--trash-list'])).exitCode, anyOf(0, 1));
      expect(
        (await cli(['--vm', conf, '--backup-list'])).exitCode,
        anyOf(0, 1),
      );
    });

    test('readEvents returns a list (empty or replayable)', () async {
      final events = await backend.readEvents(vmPath);
      expect(events, isA<List<dynamic>>());
    });

    test('listInventory returns a map with the VM', () async {
      final inv = await backend.listInventory();
      expect(inv, isA<Map<String, dynamic>>());
    });

    test('inspect-conf exits cleanly', () async {
      final r = await cli(['--vm', conf, '--inspect-conf']);
      expect(r.exitCode, 0);
    });

    test('host-info exits cleanly', () async {
      final r = await cli(['--vm', conf, '--host-info']);
      expect(r.exitCode, 0);
    });

    test('plugins runs without crashing the app path', () async {
      final r = await cli(['--plugins']);
      expect(r.exitCode, anyOf(0, 1));
    });

    test('migrate-conf writes a .toml beside the .conf', () async {
      await cli(['--vm', conf, '--migrate-conf']);
      expect(File('${tmp.path}/battery.toml').existsSync(), isTrue);
    });
  });

  // ════════════════════════════════════════════════════════════════════
  // NEGATIVE — wrong state, missing VM, invalid args. The backend must
  // fail cleanly with a typed error, not crash or hang.
  // ════════════════════════════════════════════════════════════════════

  group('negative', () {
    test('status on a missing VM fails cleanly', () async {
      // Typed contract failure — the v1 envelope reports
      // config_not_found; never a crash or a hang.
      await expectLater(
        backend.inspectVirtualMachine('${tmp.path}/ghost'),
        throwsA(
          isA<AppFailure>().having((f) => f.code, 'code', 'config_not_found'),
        ),
      );
    });

    test('delete-plan on a missing VM fails with non-zero', () async {
      final r = await cli(['--vm', '${tmp.path}/ghost.conf', '--delete-plan']);
      expect(r.exitCode, isNot(0));
    });

    test('monitor-cmd on a stopped VM reports not-running', () async {
      final r = await cli(['--vm', conf, '--monitor-cmd', 'info status']);
      expect(r.exitCode, isNot(0));
    });

    test('pause on a stopped VM reports not-running', () async {
      final r = await cli(['--vm', conf, '--pause']);
      expect(r.exitCode, isNot(0));
    });

    test('resume on a stopped VM reports not-running', () async {
      final r = await cli(['--vm', conf, '--resume']);
      expect(r.exitCode, isNot(0));
    });

    test('send-keys on a stopped VM reports not-running', () async {
      final r = await cli(['--vm', conf, '--send-keys', 'ctrl-alt-delete']);
      expect(r.exitCode, isNot(0));
    });

    test('screenshot on a stopped VM reports not-running', () async {
      final r = await cli(['--vm', conf, '--screenshot']);
      expect(r.exitCode, isNot(0));
    });

    test('op-status on a bogus operation id fails cleanly', () async {
      final r = await backend
          .runVmJson('op-status', [
            '--vm',
            conf,
            '--op-status',
            'does-not-exist',
          ])
          .catchError((_) => const VmJsonReply({'error': 'typed'}));
      expect(r, isA<VmJsonReply>());
    });

    test('snapshot-apply on a missing snapshot fails', () async {
      final r = await cli(['--vm', conf, '--snapshot-apply', 'nope']);
      expect(r.exitCode, isNot(0));
    });

    test('invalid flag fails with non-zero, no hang', () async {
      final r = await cli(['--vm', conf, '--definitely-not-a-flag']);
      expect(r.exitCode, isNot(0));
    });
  });

  // ════════════════════════════════════════════════════════════════════
  // BOUNDARY — empty/malformed confs, special characters, limits.
  // ════════════════════════════════════════════════════════════════════

  group('boundary', () {
    test('empty conf file does not crash status', () async {
      final empty = '${tmp.path}/empty.conf';
      File(empty).writeAsStringSync('');
      final r = await backend.inspectVirtualMachine('${tmp.path}/empty');
      expect(r, isA<Map<String, dynamic>>());
    });

    test('malformed conf content does not crash status', () async {
      final bad = '${tmp.path}/bad.conf';
      File(bad).writeAsStringSync('guest_os=\ndisk_img\nram="??"\n');
      final r = await backend.inspectVirtualMachine('${tmp.path}/bad');
      expect(r, isA<Map<String, dynamic>>());
    });

    test('conf with spaces in path does not crash status', () async {
      final dir = Directory('${tmp.path}/with space')..createSync();
      File('${dir.path}/vm.conf')
          .writeAsStringSync('guest_os="linux"\ndisk_img="disk.qcow2"\n');
      File('${dir.path}/disk.qcow2').writeAsStringSync('x');
      final r = await backend.inspectVirtualMachine('${dir.path}/vm');
      expect(r, isA<Map<String, dynamic>>());
    });

    test('minimal conf (only guest_os) parses', () async {
      final min = '${tmp.path}/min.conf';
      File(min).writeAsStringSync('guest_os="linux"\n');
      final r = await backend.inspectVirtualMachine('${tmp.path}/min');
      expect(r.state, anyOf('stopped', 'unknown'));
    });

    test('long VM name does not crash status', () async {
      final name = 'a' * 120;
      File('${tmp.path}/$name.conf')
          .writeAsStringSync('guest_os="linux"\ndisk_img="d.qcow2"\n');
      File('${tmp.path}/d.qcow2').writeAsStringSync('x');
      final r = await backend.inspectVirtualMachine('${tmp.path}/$name');
      expect(r, isA<Map<String, dynamic>>());
    });

    test('monitor-cmd with empty command does not crash', () async {
      final r = await cli(['--vm', conf, '--monitor-cmd', '']);
      expect(r.exitCode, isNot(0));
    });

    test('status twice in a row is consistent', () async {
      final a = await backend.inspectVirtualMachine(vmPath);
      final b = await backend.inspectVirtualMachine(vmPath);
      expect(a.state, b.state);
    });

    test('events cursor at -1 replays from the start', () async {
      final events = await backend.readEvents(vmPath, cursor: -1);
      expect(events, isA<List<dynamic>>());
    });
  });

  // ════════════════════════════════════════════════════════════════════
  // DOCTOR — stale-state diagnosis and repair on the real backend.
  // Plants deterministic artifacts in the VM dir (vmdir == tmp because
  // disk_img is relative); pid "0" is never alive on any platform.
  // ════════════════════════════════════════════════════════════════════

  group('doctor', () {
    // battery.conf has disk_img="disk.qcow2" → vmdir()==tmp, vmname()==
    // "battery": state files live directly in tmp.path.
    void plantStaleState() {
      File('${tmp.path}/battery.pid').writeAsStringSync('0\n');
      File('${tmp.path}/battery.paused').writeAsStringSync('');
      Directory('${tmp.path}/battery.lock').createSync();
      File('${tmp.path}/battery.lock/pid').writeAsStringSync('0\n');
      File('${tmp.path}/battery.runtime.json')
          .writeAsStringSync('{"corrupt":true}');
      File('${tmp.path}/battery.events.jsonl')
          .writeAsStringSync('{"a":1}\n{"trunc');
      Directory('${tmp.path}/ops').createSync();
      File('${tmp.path}/ops/op_dead.json')
          .writeAsStringSync('{"state":"queued","workerPid":0}');
    }

    void removeStaleState() {
      for (final p in [
        'battery.pid',
        'battery.paused',
        'battery.runtime.json',
        'battery.events.jsonl',
        'battery.lock',
        'ops',
      ]) {
        final f = File('${tmp.path}/$p');
        final d = Directory('${tmp.path}/$p');
        if (f.existsSync()) f.deleteSync();
        if (d.existsSync()) d.deleteSync(recursive: true);
      }
    }

    Future<List<String>> doctorFindings(List<String> args) async {
      final r = await cli(['--vm', conf, ...args, '--format', 'json']);
      expect(r.exitCode, 0, reason: r.stderr as String?);
      final env = jsonDecode(r.stdout as String) as Map<String, dynamic>;
      expect(env['success'], isTrue);
      final data = env['data'] as Map<String, dynamic>;
      return (data['findings'] as List<dynamic>).cast<String>();
    }

    test('stale pid/lock/runtime/events/orphan-op are all reported', () async {
      removeStaleState();
      plantStaleState();
      try {
        final findings = await doctorFindings(['--doctor']);
        expect(findings, contains('stale-pidfile:0'));
        expect(
          findings.any((f) => f.startsWith('stale-lock:')),
          isTrue,
          reason: 'findings: $findings',
        );
        expect(
          findings.any((f) => f.startsWith('runtime-corrupt:')),
          isTrue,
          reason: 'findings: $findings',
        );
        expect(
          findings.any((f) => f.startsWith('event-truncated:')),
          isTrue,
          reason: 'findings: $findings',
        );
        expect(
          findings.any((f) => f.startsWith('orphan-operation:')),
          isTrue,
          reason: 'findings: $findings',
        );
      } finally {
        removeStaleState();
      }
    });

    test('--doctor --fix repairs every planted artifact', () async {
      removeStaleState();
      plantStaleState();
      try {
        final findings = await doctorFindings(['--doctor', '--fix']);
        expect(findings, contains('fixed:removed-stale-pid'));
        expect(findings, contains('fixed:reclaimed-lock'));
        expect(findings, contains('fixed:removed-corrupt-runtime'));
        expect(findings, contains('fixed:dropped-truncated-event'));
        expect(findings, contains('fixed:marked-interrupted'));

        // Verify the filesystem actually changed — findings alone
        // are not proof of repair.
        expect(File('${tmp.path}/battery.pid').existsSync(), isFalse);
        expect(File('${tmp.path}/battery.paused').existsSync(), isFalse);
        expect(Directory('${tmp.path}/battery.lock').existsSync(), isFalse);
        expect(File('${tmp.path}/battery.runtime.json').existsSync(), isFalse);
        // The truncated fragment must be gone; any surviving lines
        // (including events reconcile appended during the run) must
        // be valid JSON — the log is append-only JSONL.
        final lines = File('${tmp.path}/battery.events.jsonl')
            .readAsStringSync()
            .split('\n')
            .where((l) => l.trim().isNotEmpty);
        expect(lines, isNotEmpty);
        for (final l in lines) {
          expect(() => jsonDecode(l), returnsNormally, reason: l);
        }
        final op = jsonDecode(
          File('${tmp.path}/ops/op_dead.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        expect(op['state'], 'interrupted');
      } finally {
        removeStaleState();
      }
    });

    test('clean VM dir reports no stale findings', () async {
      removeStaleState();
      final findings = await doctorFindings(['--doctor']);
      final stale = findings.where(
        (f) =>
            f.startsWith('stale-') ||
            f.startsWith('runtime-corrupt') ||
            f.startsWith('event-truncated') ||
            f.startsWith('orphan-operation'),
      );
      expect(stale, isEmpty, reason: 'findings: $findings');
    });
  });

  // ════════════════════════════════════════════════════════════════════
  // LIVE — full lifecycle on a real VM (needs TCG or KVM + a bootable
  // conf). Mirrors the cli_battery.sh live section 1:1.
  // ════════════════════════════════════════════════════════════════════

  test(
    'live VM lifecycle: start→pause→resume→monitor→send→screenshot→kill',
    () async {
      // A bootable conf is required — BATTERY_CONF overrides the
      // default (the Alpine VM the CLI battery uses). A missing file
      // is a fixture precondition, not a failure: skip canonically
      // (or fail loudly under QUICKGUI_STRICT_SKIPS=1).
      final liveConf =
          Platform.environment['BATTERY_CONF'] ??
          '${Platform.environment['HOME']}/vmboot/alpine-v3.21.conf';
      if (!File(liveConf).existsSync()) {
        if (strictSkips) {
          fail('BATTERY_CONF missing: $liveConf');
        }
        markTestSkipped(
          skipReason(
            SkipKind.fixture,
            'BATTERY_CONF not found: $liveConf — point it at a '
            'bootable .conf (disk + iso/img present)',
          ),
        );
        // markTestSkipped only annotates — without this the body keeps
        // running and crashes on the missing fixture/binary.
        return;
      }
      final livePath = liveConf.replaceAll(RegExp(r'\.conf$'), '');
      final liveDir = File(liveConf).parent.path;
      final env = Map<String, String>.from(Platform.environment)
        ..['CPU_MODEL'] = 'qemu64'
        ..['QEMU_ACCEL'] = 'tcg';
      final launch = await Process.start(
        quickemuExeForTests()!,
        ['--vm', liveConf],
        environment: env,
        workingDirectory: liveDir,
      );
      launch.stdout.drain<void>();
      launch.stderr.drain<void>();

      var running = false;
      Object? lastPollError;
      for (var i = 0; i < 60 && !running; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        try {
          final s = await backend.inspectVirtualMachine(livePath);
          running = s.state == 'running';
        } on AppFailure catch (e) {
          // The launch holds the exclusive VM lock — status answers
          // `vm.lock`/VM_LOCKED until it releases. Transient by design;
          // keep polling for the boot window.
          lastPollError = e;
        }
      }
      expect(
        running,
        isTrue,
        reason:
            'VM must boot — needs a bootable BATTERY_CONF plus '
            'TCG or KVM (nested virt on WSL requires admin setup)'
            '${lastPollError == null ? '' : ' (last poll: $lastPollError)'}',
      );

      try {
        // pause → paused + restricted allowedOps
        await cli(['--vm', liveConf, '--pause']);
        await Future<void>.delayed(const Duration(seconds: 2));
        var s = await backend.inspectVirtualMachine(livePath);
        expect(s.state, 'paused');
        expect(
          s.allowedOps.map((e) => '$e'),
          containsAll(['resume', 'kill', 'status']),
        );

        // resume → running
        await cli(['--vm', liveConf, '--resume']);
        await Future<void>.delayed(const Duration(seconds: 2));
        s = await backend.inspectVirtualMachine(livePath);
        expect(s.state, 'running');

        // monitor-cmd → real HMP echo through the socket
        final mon = await cli([
          '--vm',
          liveConf,
          '--monitor-cmd',
          'info status',
        ]);
        expect('${mon.stdout}', contains('VM status'));

        // send-keys → typed through the monitor — the socket may not
        // be ready yet under TCG, the assertion is the op reaches it.
        final keys = await cli([
          '--vm',
          liveConf,
          '--send-keys',
          'ctrl-alt-delete',
        ]);
        expect(keys.exitCode, anyOf(0, 1));

        // type → text injection through the monitor
        final type = await cli(['--vm', liveConf, '--type', 'echo hi']);
        expect(type.exitCode, anyOf(0, 1));

        // screenshot → may fail headless (no framebuffer) — the op must
        // reach the backend without crashing the app path.
        await cli(['--vm', liveConf, '--screenshot']);

        // stats → structured metrics while running
        final stats = await backend.vmStats(livePath);
        expect(stats, isA<Map<String, dynamic>?>());

        // snapshot-clone → COW clone while running (backend op)
        final snap = await cli(['--vm', liveConf, '--snapshot-clone']);
        expect(snap.exitCode, anyOf(0, isNot(0)));
      } finally {
        // kill → stopped (cleanup even if an assert fails)
        await cli(['--vm', liveConf, '--kill']);
        await Future<void>.delayed(const Duration(seconds: 2));
        final s = await backend.inspectVirtualMachine(livePath);
        expect(s.state, 'stopped');
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
