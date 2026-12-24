import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/infrastructure/process/process_runner.dart';
import 'package:quickgui/infrastructure/process/process_termination.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_backend.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';

/// Fake ProcessRunner recording invocations and returning canned results.
class FakeProcessRunner extends ProcessRunner {
  final Map<String, ProcessResult> responses;
  final List<String> calls = [];
  final List<(String, List<String>)> invocations = [];
  final List<Map<String, String>?> environments = [];

  FakeProcessRunner(this.responses, {this.processExceptionOnStart = false});

  /// When true, `start` throws a real `ProcessException` (the failure
  /// mode `watchOperations` degrades on) instead of `UnimplementedError`.
  final bool processExceptionOnStart;

  String _key(String exe, List<String> args) => '$exe ${args.join(' ')}';

  @override
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Duration? timeout,
    Map<String, String>? environment,
  }) {
    calls.add(_key(executable, arguments));
    invocations.add((executable, List.of(arguments)));
    environments.add(environment);
    return Future.value(
      responses[_key(executable, arguments)] ??
          ProcessResult(0, 1, '', 'not stubbed'),
    );
  }

  @override
  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) {
    calls.add(_key(executable, arguments));
    invocations.add((executable, List.of(arguments)));
    if (processExceptionOnStart) {
      throw ProcessException(executable, arguments);
    }
    throw UnimplementedError();
  }
}

void expectInvocation(
  FakeProcessRunner runner,
  String executable,
  List<String> arguments,
) {
  expect(runner.invocations, hasLength(1));
  expect(runner.invocations.single.$1, executable);
  expect(runner.invocations.single.$2, arguments);
}

void main() {
  final commandCases =
      <(String, List<String>, Future<ProcResult> Function(QuickemuBackend))>[
        (
          'quickemu',
          ['--vm', 'a b.conf', '--monitor-cmd', 'info status'],
          (b) => b.monitorCommand('a b', 'info status'),
        ),
        (
          'quickget',
          ['ubuntu', '24.04', 'desktop'],
          (b) => b.runQuickget(['ubuntu', '24.04', 'desktop']),
        ),
        (
          'quickget',
          ['chunkcheck', 'image ; echo bad.iso'],
          (b) => b.verifyImage('image ; echo bad.iso'),
        ),
        ('killall', ['a b'], (b) => b.killVmProcess('a b')),
        (
          Platform.isMacOS ? 'open' : 'xdg-open',
          ['a b'],
          (b) => b.openVmFolder('a b'),
        ),
        (
          'spicy',
          ['-h', '127.0.0.1', '-p', '5930'],
          (b) => b.launchSpiceViewer('5930'),
        ),
        (
          'ssh-keygen',
          ['-R', '[localhost]:2222'],
          (b) => b.forgetSshHostKey('2222'),
        ),
        ('quickreport', [], (b) => b.diagnosticsReport()),
      ];
  for (final (executable, arguments, invoke) in commandCases) {
    test('$executable preserves argument boundaries for $arguments', () async {
      final result = ProcessResult(123, 17, 'output', 'error');
      final runner = FakeProcessRunner({
        '$executable ${arguments.join(' ')}': result,
      });
      final r = await invoke(QuickemuBackend(runner));
      expect(r.exitCode, result.exitCode);
      expect(r.stdout, result.stdout);
      expect(r.stderr, result.stderr);
      expectInvocation(runner, executable, arguments);
    });
  }

  group('exportVm contract path', () {
    test('structured envelope preserves argument boundaries', () async {
      final runner = FakeProcessRunner({
        'quickemu --vm a b.conf --export a b.tar.gz --format json':
            ProcessResult(
              0,
              0,
              '{"schemaVersion":1,"command":"vm.export","success":true,"data":{"export":"a b.tar.gz"},"warnings":[],"errors":[],"meta":{}}',
              '',
            ),
      });
      final r = await QuickemuBackend(runner).exportVm('a b');
      expect(r.exitCode, 0);
      expectInvocation(runner, 'quickemu', [
        '--vm',
        'a b.conf',
        '--export',
        'a b.tar.gz',
        '--format',
        'json',
      ]);
    });

    test('envelope failure surfaces as a typed ProcResult failure', () async {
      final runner = FakeProcessRunner({
        'quickemu --vm a b.conf --export a b.tar.gz --format json':
            ProcessResult(
              1,
              0,
              '{"schemaVersion":1,"command":"vm.export","success":false,'
                  '"data":null,"warnings":[], '
                  '"errors":[{"code":"export_failed","message":"disk busy", '
                  '"severity":"error","retryable":false}],'
                  '"meta":{}}',
              '',
            ),
      });
      final r = await QuickemuBackend(runner).exportVm('a b');
      expect(r.exitCode, 1);
      expect(r.stderr, isNotEmpty);
      expect(runner.invocations.single.$2, [
        '--vm',
        'a b.conf',
        '--export',
        'a b.tar.gz',
        '--format',
        'json',
      ]);
    });
  });

  for (final option in ['', 'desktop']) {
    test(
      'download startup forwards option only when present ($option)',
      () async {
        final runner = FakeProcessRunner({});
        await expectLater(
          Future<RunningProc>.sync(
            () =>
                QuickemuBackend(runner)
                    .startDownloadImage('ubuntu', '24.04', option),
          ),
          throwsUnimplementedError,
        );
        // QGUI-P0-032: the download spawns as a process-group leader
        // where the host allows it — the expectation mirrors the same
        // wrap decision production makes instead of hardcoding setsid.
        final (exe, args) = groupLeaderSpawn('quickget', [
          'ubuntu',
          '24.04',
          if (option.isNotEmpty) option,
        ]);
        expectInvocation(runner, exe, args);
      },
    );
  }

  test('download startup appends quickget flags after the edition', () async {
    final runner = FakeProcessRunner({});
    await expectLater(
      Future<RunningProc>.sync(
        () => QuickemuBackend(runner).startDownloadImage(
          'ubuntu',
          '24.04',
          'desktop',
          flags: ['--unattended', '--cloud-init'],
        ),
      ),
      throwsUnimplementedError,
    );
    final (exe, args) = groupLeaderSpawn('quickget', [
      'ubuntu',
      '24.04',
      'desktop',
      '--unattended',
      '--cloud-init',
    ]);
    expectInvocation(runner, exe, args);
  });

  for (final (terminal, prefix) in <(String, List<String>)>[
    ('gnome-terminal', ['--']),
    ('mate-terminal', ['--']),
    ('kitty', []),
    ('foot', []),
    ('wezterm', ['start']),
    ('alacritty', ['-e']),
    ('xterm', ['-e']),
    ('konsole', ['-e']),
    ('terminator', ['-x']),
    ('xfce4-terminal', ['-x']),
  ]) {
    for (final user in ['', 'alice']) {
      test('SSH uses $terminal convention with user "$user"', () async {
        final runner = FakeProcessRunner({});
        await QuickemuBackend(
          runner,
        ).connectSsh(terminalEmulator: terminal, user: user, sshPort: '2222');
        expectInvocation(runner, 'sh', [
          '-c',
          [
            terminal,
            ...prefix,
            'ssh',
            '-p',
            '2222',
            if (user.isEmpty) 'localhost' else 'alice@localhost',
          ].join(' '),
        ]);
      });
    }
  }

  // macOS Terminal: the ssh line goes through an AppleScript string
  // inside a double-quoted sh -c argument. A picked identity path
  // with a space must survive both quoting layers — the old code
  // nested single quotes and let sh word-split the path.
  test('connectSsh osascript preserves a spaced identity path', () async {
    final runner = FakeProcessRunner({});
    await QuickemuBackend(runner).connectSsh(
      terminalEmulator: 'osascript',
      user: 'alice',
      sshPort: '2222',
      identityFile: '/keys/my key',
    );
    expectInvocation(runner, 'sh', [
      '-c',
      r'''osascript -e "tell app \"Terminal\" to do script \"ssh -p 2222 -i '/keys/my key' alice@localhost\""''',
    ]);
  });

  test('connectSsh osascript double-escapes a quote in the path', () async {
    // `"` inside the path must reach AppleScript as `\"`: escaped
    // once for the AppleScript string, once for the surrounding
    // double-quoted sh argument → three visible backslashes.
    final runner = FakeProcessRunner({});
    await QuickemuBackend(runner).connectSsh(
      terminalEmulator: 'osascript',
      user: 'alice',
      sshPort: '2222',
      identityFile: '/keys/evil"k',
    );
    expectInvocation(runner, 'sh', [
      '-c',
      r'''osascript -e "tell app \"Terminal\" to do script \"ssh -p 2222 -i '/keys/evil\\\"k' alice@localhost\""''',
    ]);
  });

  // sshPort lands inside a `sh -c` command string — a non-numeric port
  // from a hostile .ports file would inject shell commands. The sink
  // must reject it before the terminal invocation is even built.
  for (final badPort in [
    '2222;touch /tmp/x',
    '22 -oProxyCommand=x',
    '',
    'port',
  ]) {
    test('connectSsh rejects port "$badPort" before the shell', () async {
      final runner = FakeProcessRunner({});
      final r = await QuickemuBackend(
        runner,
      ).connectSsh(terminalEmulator: 'xterm', user: 'alice', sshPort: badPort);
      expect(r.exitCode, isNot(0));
      expect(runner.calls, isEmpty, reason: 'port must never reach sh -c');
    });
  }

  // terminalEmulator is inserted raw into the `sh -c` string — every
  // other interpolated value is validated or quoted, this one was
  // not. A caller passing anything but a plain name/path injects.
  for (final badTerm in ['xterm; rm -rf ~', 'xterm -e evil', r'a$b', '']) {
    test(
      'connectSsh rejects terminal emulator "$badTerm" before the shell',
      () async {
        final runner = FakeProcessRunner({});
        final r = await QuickemuBackend(
          runner,
        ).connectSsh(terminalEmulator: badTerm, user: 'alice', sshPort: '22');
        expect(r.exitCode, isNot(0));
        expect(
          runner.calls,
          isEmpty,
          reason: 'emulator must never reach sh -c',
        );
      },
    );
  }

  // A non-empty user that is not a plain login name must be rejected,
  // not silently dropped — connecting as a *different* account than the
  // one typed is worse than failing. Empty stays valid ("no explicit
  // login").
  for (final badUser in ['evil;id', 'a|b', r'$(whoami)', '1root', 'a b']) {
    test('connectSsh rejects user "$badUser" before the shell', () async {
      final runner = FakeProcessRunner({});
      final r = await QuickemuBackend(runner)
          .connectSsh(terminalEmulator: 'xterm', user: badUser, sshPort: '22');
      expect(r.exitCode, isNot(0));
      expect(r.stderr, contains('invalid ssh user'));
      expect(runner.calls, isEmpty, reason: 'user must never reach sh -c');
    });
  }

  test('probeSsh rejects a hostile user before spawning', () async {
    final runner = FakeProcessRunner({});
    final r = await QuickemuBackend(runner)
        .probeSsh(user: 'evil;id', sshPort: '22');
    expect(r.exitCode, isNot(0));
    expect(runner.calls, isEmpty);
  });

  test('forgetSshHostKey rejects a non-numeric port', () async {
    final runner = FakeProcessRunner({});
    final r = await QuickemuBackend(runner).forgetSshHostKey('22 -F /etc/x');
    expect(r.exitCode, isNot(0));
    expect(runner.calls, isEmpty);
  });

  // The .pid file is untrusted content: "-1" makes `kill -9 -1` signal
  // every process of the user, and a name like "-i" turns the killall
  // fallback into an option. Both must be validated before reaching argv.
  group('killVmProcess arg safety', () {
    late Directory dir;
    late Directory original;
    setUp(() {
      original = Directory.current;
      dir = Directory.systemTemp.createTempSync('qg-kill-');
      Directory.current = dir;
    });
    tearDown(() {
      Directory.current = original;
      dir.deleteSync(recursive: true);
    });

    for (final badPid in ['-1', '0', 'abc', '12x']) {
      test('pidfile "$badPid" never reaches kill argv', () async {
        Directory('vm').createSync();
        File('vm/vm.pid').writeAsStringSync(badPid);
        final runner = FakeProcessRunner({});
        await QuickemuBackend(runner).killVmProcess('vm');
        for (final inv in runner.invocations) {
          expect(
            inv.$2,
            isNot(contains(badPid)),
            reason: 'malformed pid must not be a kill operand',
          );
        }
        // Malformed pidfile falls back to name-based kill, preserving
        // the recovery path for a torn pid write.
        expect(
          runner.invocations.map((i) => '${i.$1} ${i.$2.join(' ')}').toList(),
          ['killall vm'],
        );
      });
    }

    test('absent pidfile keeps the killall fallback', () async {
      Directory('vm').createSync();
      final runner = FakeProcessRunner({});
      await QuickemuBackend(runner).killVmProcess('vm');
      expect(
        runner.invocations.map((i) => '${i.$1} ${i.$2.join(' ')}').toList(),
        ['killall vm'],
      );
    });

    test('an unreadable .pid still reaches the killall fallback', () async {
      // existsSync passes for a chmod-000 file but readAsStringSync
      // throws PathAccessException — the malformed-pidfile contract
      // says fall through to the name-based kill, not propagate a
      // synchronous throw that skips the recovery path.
      Directory('vm').createSync();
      final pidFile = File('vm/vm.pid')..writeAsStringSync('1234');
      Process.runSync('chmod', ['000', pidFile.path]);
      addTearDown(() => Process.runSync('chmod', ['644', pidFile.path]));
      final runner = FakeProcessRunner({});
      await QuickemuBackend(runner).killVmProcess('vm');
      expect(
        runner.invocations.map((i) => '${i.$1} ${i.$2.join(' ')}').toList(),
        ['killall vm'],
      );
    });

    test('killall fallback rejects an option-looking vm name', () async {
      final runner = FakeProcessRunner({});
      await QuickemuBackend(runner).killVmProcess('-i');
      expect(runner.invocations, isEmpty);
    });
  });

  test('structured catalogue avoids the legacy subprocess', () async {
    final runner = FakeProcessRunner({
      'quickget --list-json': ProcessResult(0, 0, '[]', ''),
    });
    expect(await QuickemuBackend(runner).listOperatingSystems(), isEmpty);
    expect(runner.calls, ['quickget --list-json']);
  });

  group('contract decoder resilience', () {
    for (final payload in ['', '{', 'null', '{}', '[1]']) {
      test('catalogue rejects malformed payload $payload', () {
        expect(parseOsCatalogueJson(payload), isNull);
      });
    }
    test('catalogue JSON decodes wire fields in display order', () {
      expect(
        parseOsCatalogueJson(
          '[{"Display Name":"Ubuntu","OS":"ubuntu","Release":"24.04","Option":"desktop","Downloader":"quickget"}]',
        ),
        [
          ['Ubuntu', 'ubuntu', '24.04', 'desktop', 'quickget'],
        ],
      );
      expect(parseOsCatalogueJson('[]'), isEmpty);
    });
    test('legacy CSV drops header and empty rows', () {
      expect(parseOsCatalogueCsv('name,os\nUbuntu,ubuntu\n\n'), [
        ['Ubuntu', 'ubuntu'],
      ]);
      expect(parseOsCatalogueCsv('name,os\n'), isEmpty);
    });
  });

  for (final available in [true, false]) {
    test('availability requires both executables ($available)', () async {
      final runner = FakeProcessRunner({
        'quickget --version': ProcessResult(0, 0, '1', ''),
        'quickemu --version': ProcessResult(0, available ? 0 : 1, ' 4.9\n', ''),
      });
      final backend = QuickemuBackend(runner);
      expect(await backend.checkAvailability(), available);
      expect(await backend.version(), available ? '4.9' : '');
      expect(runner.calls.take(2), [
        'quickget --version',
        'quickemu --version',
      ]);
    });
  }

  test('catalogue corrupt JSON with exit 0 is a contract failure', () async {
    // A backend that answers --list-json successfully but emits garbage
    // is violating the contract — silently re-reading it as CSV would
    // mask the corruption (ADR-0001).
    final runner = FakeProcessRunner({
      'quickget --list-json': ProcessResult(0, 0, '{', ''),
      'quickget --list-csv': ProcessResult(
        0,
        0,
        'name,os\nUbuntu,ubuntu\n',
        '',
      ),
    });
    expect(
      () => QuickemuBackend(runner).listOperatingSystems(),
      throwsA(
        isA<AppFailure>().having(
          (f) => f.code,
          'code',
          'MALFORMED_CATALOGUE_JSON',
        ),
      ),
    );
    // The CSV fallback must NOT be attempted — the corrupt backend
    // cannot be trusted to emit trustworthy CSV either.
    expect(runner.calls, ['quickget --list-json']);
  });

  test('catalogue falls back to CSV when backend predates list-json', () async {
    final runner = FakeProcessRunner({
      'quickget --list-json': ProcessResult(0, 1, '', 'unknown flag'),
      'quickget --list-csv': ProcessResult(
        0,
        0,
        'name,os\nUbuntu,ubuntu\n',
        '',
      ),
    });
    expect(await QuickemuBackend(runner).listOperatingSystems(), [
      ['Ubuntu', 'ubuntu'],
    ]);
    expect(runner.calls, ['quickget --list-json', 'quickget --list-csv']);
  });

  test('parses capabilities descriptor', () async {
    final runner = FakeProcessRunner({
      'quickemu --capabilities': ProcessResult(
        0,
        0,
        '{"schemaVersion":1,"command":"capabilities","success":true,'
            '"data":{"schemaVersion":1,"applicationVersion":"4.9.9",'
            '"capabilities":{"structuredStatus":true}},'
            '"warnings":[],"errors":[],'
            '"meta":{"quickemuVersion":"4.9.9",'
            '"timestamp":"2026-01-01T00:00:00Z"}}',
        '',
      ),
    });
    final caps = await QuickemuBackend(runner).getCapabilities();
    expect(caps?.schemaVersion, 1);
    expect(caps?.capabilities['structuredStatus'], isTrue);
  });

  test('getCapabilities returns null on older quickemu', () async {
    final backend = QuickemuBackend(FakeProcessRunner({}));
    expect(await backend.getCapabilities(), isNull);
  });

  test('inspectVirtualMachine parses JSON status', () async {
    final runner = FakeProcessRunner({
      'quickemu --vm vm1.conf --status --format json': ProcessResult(
        0,
        0,
        '{"schemaVersion":1,"command":"status","success":true,'
            '"data":{"name":"vm1","state":"running","pid":42},'
            '"warnings":[],"errors":[],'
            '"meta":{"quickemuVersion":"4.9.9",'
            '"timestamp":"2026-01-01T00:00:00Z"}}',
        '',
      ),
    });
    final s = await QuickemuBackend(runner).inspectVirtualMachine('vm1');
    expect(s.state, 'running');
    expect(s.pid, 42);
  });

  test(
    'inspectVirtualMachine surfaces a non-envelope reply as failure',
    () async {
      final runner = FakeProcessRunner({
        'quickemu --vm vm1.conf --status --format json': ProcessResult(
          0,
          0,
          'stopped',
          '',
        ),
      });
      await expectLater(
        QuickemuBackend(runner).inspectVirtualMachine('vm1'),
        throwsA(isA<AppFailure>()),
      );
    },
  );

  test('listVirtualMachines prefers JSON list', () async {
    final runner = FakeProcessRunner({
      'quickemu --list-vms --format json': ProcessResult(
        0,
        0,
        '{"schemaVersion":1,"command":"list-vms","success":true,'
            '"data":{"vms":[{"name":"a","guest_os":"linux",'
            '"state":"stopped","pid":null}]},'
            '"warnings":[],"errors":[],'
            '"meta":{"quickemuVersion":"4.9.9",'
            '"timestamp":"2026-01-01T00:00:00Z"}}',
        '',
      ),
    });
    expect(await QuickemuBackend(runner).listVirtualMachines(), ['a']);
  });

  test('conf-scan fallback strips only the trailing .conf suffix', () async {
    // The directory scan is the resilience path when --list-vms cannot
    // answer. replaceAll('.conf') would also eat '.conf' occurrences
    // inside the name — 'a.confx.conf' must surface as 'a.confx'.
    final dir = await Directory.systemTemp.createTemp('qg_vms');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/a.confx.conf').writeAsStringSync('x');
    File('${dir.path}/plain.conf').writeAsStringSync('x');
    File('${dir.path}/notes.txt').writeAsStringSync('x');
    final runner = FakeProcessRunner({
      'quickemu --list-vms --format json': ProcessResult(
        1,
        1,
        '',
        'legacy backend',
      ),
    });
    final names = await QuickemuBackend(
      runner,
      workingDirectory: () => dir.path,
    ).listVirtualMachines();
    expect(names, containsAll(<String>['a.confx', 'plain']));
    expect(names, isNot(contains('ax')));
  });

  group('structured method argv coverage', () {
    // Every VirtualizationBackend method that translates to a structured
    // v1 command must emit the documented argv (boundary contract).
    String envelope(String command, [String data = '{}']) =>
        '{"schemaVersion":1,"command":"$command","success":true,'
        '"data":$data,"warnings":[],"errors":[],'
        '"meta":{"quickemuVersion":"5.0.0","timestamp":"t"}}';

    final cases =
        <
          (
            String,
            List<String>,
            String,
            Future<dynamic> Function(QuickemuBackend),
          )
        >[
          (
            'trash-restore',
            ['--trash-restore', 'vm1'],
            'vm.trash-restore',
            (b) => b.restoreFromTrash('vm1'),
          ),
          (
            'trash-list',
            ['--trash-list'],
            'vm.trash-list',
            (b) => b.listTrash(),
          ),
          (
            'trash-empty',
            ['--trash-empty'],
            'vm.trash-empty',
            (b) => b.emptyTrash(),
          ),
          (
            'events',
            ['--vm', 'vm1.conf', '--events', '3'],
            'vm.events',
            (b) => b.readEvents('vm1', cursor: 3),
          ),
          (
            'backup-list',
            ['--vm', 'vm1.conf', '--backup-list'],
            'vm.backup-list',
            (b) => b.listBackups('vm1'),
          ),
          (
            'backup',
            ['--vm', 'vm1.conf', '--backup'],
            'vm.backup',
            (b) => b.createBackup('vm1'),
          ),
          (
            'backup-restore',
            ['--vm', 'vm1.conf', '--backup-restore', 'b.tar.gz'],
            'vm.backup-restore',
            (b) => b.restoreBackup('vm1', 'b.tar.gz'),
          ),
          (
            'backup-prune',
            ['--vm', 'vm1.conf', '--backup-prune', '3'],
            'vm.backup-prune',
            (b) => b.pruneBackups('vm1', keep: 3),
          ),
          (
            'backup-verify',
            ['--vm', 'vm1.conf', '--backup-verify', 'b.tar.gz'],
            'vm.backup-verify',
            (b) => b.verifyBackup('vm1', 'b.tar.gz'),
          ),
          (
            'hotplug',
            ['--vm', 'vm1.conf', '--hotplug-usb', '1:2'],
            'vm.hotplug',
            (b) => b.hotplugUsb('vm1.conf', '1:2'),
          ),
          (
            'hotplug',
            ['--vm', 'vm1.conf', '--hotplug-disk', 'd.qcow2'],
            'vm.hotplug',
            (b) => b.hotplugDisk('vm1.conf', 'd.qcow2'),
          ),
          (
            'hotplug',
            ['--vm', 'vm1.conf', '--hotplug-usb', '1:2', '--persist'],
            'vm.hotplug',
            (b) => b.hotplugUsb('vm1.conf', '1:2', persist: true),
          ),
          (
            'hotunplug',
            ['--vm', 'vm1.conf', '--hotunplug', 'usb1'],
            'vm.hotunplug',
            (b) => b.hotunplug('vm1.conf', 'usb1'),
          ),
          (
            'snapshot-verify',
            ['--vm', 'vm1.conf', '--snapshot-verify'],
            'vm.snapshot-verify',
            (b) => b.verifySnapshots('vm1.conf'),
          ),
          (
            'disk-compact',
            ['--vm', 'vm1.conf', '--disk-compact'],
            'vm.disk-compact',
            (b) => b.diskCompact('vm1.conf'),
          ),
          ('vfio-scan', ['--vfio-scan'], 'host.vfio-scan', (b) => b.vfioScan()),
          (
            'move',
            ['--vm', 'vm1.conf', '--move', '/dst'],
            'vm.move',
            (b) => b.moveVm('vm1.conf', '/dst'),
          ),
          (
            'rename',
            ['--vm', 'vm1.conf', '--rename', 'new'],
            'vm.rename',
            (b) => b.renameVm('vm1.conf', 'new'),
          ),
          (
            'migrate-conf',
            ['--vm', 'vm1.conf', '--migrate-conf'],
            'vm.migrate-conf',
            (b) => b.migrateConfToToml('vm1.conf'),
          ),
          ('host-info', ['--host-info'], 'host-info', (b) => b.hostInfo()),
          (
            'op-list',
            ['--vm', 'vm1.conf', '--op-list'],
            'vm.op-list',
            (b) => b.listOperations('vm1'),
          ),
          (
            'op-cancel',
            ['--vm', 'vm1.conf', '--op-cancel', 'op-9'],
            'vm.op-cancel',
            (b) => b.cancelOperation('vm1', 'op-9'),
          ),
          (
            'op-status',
            ['--vm', 'vm1.conf', '--op-status', 'op-1'],
            'vm.op-status',
            (b) => b.operationStatus('vm1', 'op-1'),
          ),
          (
            'stats',
            ['--vm', 'vm1.conf', '--stats'],
            'vm.stats',
            (b) => b.vmStats('vm1'),
          ),
          (
            'inventory',
            ['--inventory'],
            'vm.inventory',
            (b) => b.listInventory(),
          ),
          (
            'linked-clone',
            ['--vm', 'vm1.conf', '--linked-clone', 'dst'],
            'vm.linked-clone',
            (b) => b.linkedClone('vm1', 'dst'),
          ),
          (
            'profile',
            ['--vm', 'vm1.conf', '--profile', 'dev'],
            'vm.profile',
            (b) => b.startWithProfile('vm1', 'dev'),
          ),
          ('plugins', ['--plugins'], 'host.plugins', (b) => b.listPlugins()),
          (
            'guest-ip',
            ['guest', 'ip', '--vm', 'vm1.conf'],
            'vm.ip',
            (b) => b.guestIpInfo('vm1.conf'),
          ),
          (
            'guest-ping',
            ['guest', 'ping', '--vm', 'vm1.conf'],
            'guest.ping',
            (b) => b.guestPing('vm1.conf'),
          ),
          (
            'guest-info',
            ['guest', 'info', '--vm', 'vm1.conf'],
            'guest.info',
            (b) => b.guestInfo('vm1.conf'),
          ),
          (
            'guest-push',
            [
              'guest',
              'push',
              '--vm',
              'vm1.conf',
              '--force',
              '/local/f',
              '/guest/f',
            ],
            'guest.push',
            (b) => b.guestTransfer(
              'vm1.conf',
              push: true,
              localPath: '/local/f',
              guestPath: '/guest/f',
              force: true,
            ),
          ),
          (
            'guest-pull',
            ['guest', 'pull', '--vm', 'vm1.conf', '/local/f', '/guest/f'],
            'guest.pull',
            (b) => b.guestTransfer(
              'vm1.conf',
              push: false,
              localPath: '/local/f',
              guestPath: '/guest/f',
            ),
          ),
          (
            'guest-shutdown',
            ['guest', 'shutdown', '--vm', 'vm1.conf'],
            'guest.shutdown',
            (b) => b.guestPower('vm1.conf', 'shutdown'),
          ),
          (
            'guest-reboot',
            ['guest', 'reboot', '--vm', 'vm1.conf'],
            'guest.reboot',
            (b) => b.guestPower('vm1.conf', 'reboot'),
          ),
          (
            'guest-freeze',
            ['guest', 'fsfreeze', '--vm', 'vm1.conf', 'freeze'],
            'guest.fsfreeze',
            (b) => b.guestFsFreeze('vm1.conf', 'freeze'),
          ),
          (
            'guest-thaw',
            ['guest', 'fsfreeze', '--vm', 'vm1.conf', 'thaw'],
            'guest.fsfreeze',
            (b) => b.guestFsFreeze('vm1.conf', 'thaw'),
          ),
          (
            'ssh-config',
            ['ssh-config', '--vm', 'vm1.conf'],
            'vm.ssh_config',
            (b) => b.sshConfig('vm1.conf'),
          ),
        ];

    for (final (command, args, envelopeCmd, invoke) in cases) {
      test('$command emits $args', () async {
        final argv = [...args, '--format', 'json'];
        final runner = FakeProcessRunner({
          'quickemu ${argv.join(' ')}': ProcessResult(
            0,
            0,
            envelope(envelopeCmd),
            '',
          ),
        });
        await invoke(QuickemuBackend(runner));
        expectInvocation(runner, 'quickemu', argv);
      });
    }

    group('startWithProfile', () {
      test('launch goes through the structured contract', () async {
        final runner = FakeProcessRunner({
          'quickemu --vm vm1.conf --profile dev --format json': ProcessResult(
            0,
            0,
            '{"schemaVersion":1,"command":"vm.started","success":true,'
                '"data":{"vm":"vm1","pid":42},"warnings":[],'
                '"errors":[],"meta":{}}',
            '',
          ),
        });
        await QuickemuBackend(runner).startWithProfile('vm1', 'dev');
        expectInvocation(runner, 'quickemu', [
          '--vm',
          'vm1.conf',
          '--profile',
          'dev',
          '--format',
          'json',
        ]);
      });

      test('envelope failure propagates as AppFailure', () async {
        final runner = FakeProcessRunner({
          'quickemu --vm vm1.conf --profile dev --format json': ProcessResult(
            1,
            0,
            '{"schemaVersion":1,"command":"vm.started","success":false,'
                '"data":null,"warnings":[], '
                '"errors":[{"code":"launch_failed","message":"bad profile", '
                '"severity":"error","retryable":false}],"meta":{}}',
            '',
          ),
        });
        await expectLater(
          QuickemuBackend(runner).startWithProfile('vm1', 'dev'),
          throwsA(isA<AppFailure>()),
        );
      });
    });

    test(
      'watchOperations spawns --op-watch and degrades on spawn failure',
      () async {
        final runner = FakeProcessRunner({}, processExceptionOnStart: true);
        final events = await QuickemuBackend(runner)
            .watchOperations('vm1')
            .toList();
        expect(events, isEmpty);
        expectInvocation(runner, 'quickemu', [
          '--vm',
          'vm1.conf',
          '--op-watch',
          '--format',
          'json',
        ]);
      },
    );

    group('guestIpInfo (vm.ip)', () {
      const key = 'quickemu guest ip --vm vm1.conf --format json';

      test('returns the parsed data map on success', () async {
        final runner = FakeProcessRunner({
          key: ProcessResult(
            0,
            0,
            envelope(
              'vm.ip',
              '{"vm":"vm1","ipv4":["10.0.2.15"],"ipv6":["fe80::1"],'
                  '"iface":"enp0s3"}',
            ),
            '',
          ),
        });
        final data = await QuickemuBackend(runner).guestIpInfo('vm1.conf');
        expect(data?.ipv4, ['10.0.2.15']);
        expect(data?.ipv6, ['fe80::1']);
        expect(data?.iface, 'enp0s3');
      });

      test(
        'non-envelope reply is a contract failure, not "unsupported"',
        () async {
          // The v1 envelope is the only supported protocol: empty stdout
          // means the backend cannot speak it at all — a typed
          // backendContract failure, never a silent null.
          final runner = FakeProcessRunner({key: ProcessResult(0, 1, '', '')});
          await expectLater(
            QuickemuBackend(runner).guestIpInfo('vm1.conf'),
            throwsA(
              isA<AppFailure>().having((f) => f.code, 'code', 'EMPTY_RESPONSE'),
            ),
          );
        },
      );

      test('typed QGA failures propagate — agent missing is not '
          '"unsupported"', () async {
        final runner = FakeProcessRunner({
          key: ProcessResult(
            0,
            1,
            '{"schemaVersion":1,"command":"vm.ip","success":false,'
                '"data":null,"warnings":[],"errors":[{"code":"agent_not_ready",'
                '"message":"guest agent is not answering","retryable":true}], '
                '"meta":{"quickemuVersion":"5.0.0","timestamp":"t"}}',
            '',
          ),
        });
        await expectLater(
          QuickemuBackend(runner).guestIpInfo('vm1.conf'),
          throwsA(
            isA<AppFailure>().having((f) => f.code, 'code', 'agent_not_ready'),
          ),
        );
      });
    });

    group('connectSsh host targeting (QG-051)', () {
      test('guest host builds user@host argv via sh -c', () async {
        final runner = FakeProcessRunner({
          'sh -c xterm -e ssh -p 22 alice@192.168.1.20': ProcessResult(
            0,
            0,
            '',
            '',
          ),
        });
        await QuickemuBackend(runner).connectSsh(
          terminalEmulator: 'xterm',
          user: 'alice',
          sshPort: '22',
          host: '192.168.1.20',
        );
        expectInvocation(runner, 'sh', [
          '-c',
          'xterm -e ssh -p 22 alice@192.168.1.20',
        ]);
      });

      test('no host keeps the forwarded-port localhost path', () async {
        final runner = FakeProcessRunner({
          'sh -c xterm -e ssh -p 2222 bob@localhost': ProcessResult(
            0,
            0,
            '',
            '',
          ),
        });
        await QuickemuBackend(
          runner,
        ).connectSsh(terminalEmulator: 'xterm', user: 'bob', sshPort: '2222');
        expectInvocation(runner, 'sh', [
          '-c',
          'xterm -e ssh -p 2222 bob@localhost',
        ]);
      });

      test('hostile host strings are rejected before the shell', () async {
        final backend = QuickemuBackend(FakeProcessRunner({}));
        for (final host in ['x; rm -rf /', r'a$(id)', '`whoami`', 'a|b']) {
          final r = await backend.connectSsh(
            terminalEmulator: 'xterm',
            user: 'alice',
            sshPort: '22',
            host: host,
          );
          expect(r.exitCode, 1, reason: 'host=$host must be rejected');
        }
      });

      test('IPv6 literals with zone ids are valid hosts', () async {
        final runner = FakeProcessRunner({
          'sh -c xterm -e ssh -p 22 fe80::1%eth0': ProcessResult(0, 0, '', ''),
        });
        await QuickemuBackend(runner).connectSsh(
          terminalEmulator: 'xterm',
          user: '',
          sshPort: '22',
          host: 'fe80::1%eth0',
        );
        expectInvocation(runner, 'sh', [
          '-c',
          'xterm -e ssh -p 22 fe80::1%eth0',
        ]);
      });
    });

    group('SSH credential profile (GUEST-06)', () {
      test('identity file is single-quoted inside sh -c', () async {
        final runner = FakeProcessRunner({
          "sh -c xterm -e ssh -p 22 -i '/home/a/.ssh/my key' alice@localhost":
              ProcessResult(0, 0, '', ''),
        });
        await QuickemuBackend(runner).connectSsh(
          terminalEmulator: 'xterm',
          user: 'alice',
          sshPort: '22',
          identityFile: '/home/a/.ssh/my key',
        );
        expectInvocation(runner, 'sh', [
          '-c',
          "xterm -e ssh -p 22 -i '/home/a/.ssh/my key' alice@localhost",
        ]);
      });

      test("identity file quotes can't break the sh -c string", () async {
        final runner = FakeProcessRunner({});
        await QuickemuBackend(runner).connectSsh(
          terminalEmulator: 'xterm',
          user: 'alice',
          sshPort: '22',
          identityFile: "k'; touch /tmp/pwned; '",
        );
        expectInvocation(runner, 'sh', [
          '-c',
          // '\'' close-quote/escape/reopen — the metachars stay literal
          // inside the single-quoted span.
          r"xterm -e ssh -p 22 -i 'k'\''; touch /tmp/pwned; '\''' alice@localhost",
        ]);
      });

      test('askpass script exports SSH_ASKPASS_REQUIRE=force', () async {
        final runner = FakeProcessRunner({});
        await QuickemuBackend(runner).connectSsh(
          terminalEmulator: 'xterm',
          user: 'alice',
          sshPort: '22',
          askpassScript: '/vm/.ssh-askpass-vm.sh',
        );
        expectInvocation(runner, 'sh', [
          '-c',
          "SSH_ASKPASS='/vm/.ssh-askpass-vm.sh' SSH_ASKPASS_REQUIRE=force xterm -e ssh -p 22 alice@localhost",
        ]);
      });

      test('probeSsh is argv-based and silent without a password', () async {
        final runner = FakeProcessRunner({});
        await QuickemuBackend(runner).probeSsh(user: 'alice', sshPort: '2222');
        expectInvocation(runner, 'ssh', [
          '-o',
          'ConnectTimeout=5',
          '-o',
          'StrictHostKeyChecking=accept-new',
          '-o',
          'NumberOfPasswordPrompts=1',
          '-o',
          'BatchMode=yes',
          '-p',
          '2222',
          'alice@localhost',
          'true',
        ]);
        // No `sh -c` intermediary — the probe is a direct argv spawn.
        expect(runner.calls.single, startsWith('ssh '));
      });

      test(
        'probeSsh with a stored password drops BatchMode + sets env',
        () async {
          final runner = FakeProcessRunner({});
          await QuickemuBackend(runner).probeSsh(
            user: 'bob',
            sshPort: '22',
            askpassScript: '/vm/.ssh-askpass-vm.sh',
          );
          expectInvocation(runner, 'ssh', [
            '-o',
            'ConnectTimeout=5',
            '-o',
            'StrictHostKeyChecking=accept-new',
            '-o',
            'NumberOfPasswordPrompts=1',
            '-p',
            '22',
            'bob@localhost',
            'true',
          ]);
          expect(runner.environments.single, {
            'SSH_ASKPASS': '/vm/.ssh-askpass-vm.sh',
            'SSH_ASKPASS_REQUIRE': 'force',
          });
        },
      );

      test('probeSsh rejects hostile port/host before spawning', () async {
        final backend = QuickemuBackend(FakeProcessRunner({}));
        for (final port in ['22; id', 'x', '']) {
          expect(
            (await backend.probeSsh(user: 'a', sshPort: port)).exitCode,
            isNot(0),
          );
        }
        for (final host in ['a; id', 'a b']) {
          expect(
            (await backend.probeSsh(
              user: 'a',
              sshPort: '22',
              host: host,
            )).exitCode,
            isNot(0),
          );
        }
      });
    });

    group('reconcilePortForwards (NET-06)', () {
      const usernet = '''
Hub 0 |
  user.0    | net    | 10.0.2.0/24
    Protocol[State]    FD  Source Address  Port   Dest. Address  Port RecvQ SendQ
    TCP[HOST_FORWARD]  *   0.0.0.0         2222   10.0.2.15       22       0      0
    TCP[HOST_FORWARD]  *   0.0.0.0         8080   10.0.2.15       80       0      0
    UDP[HOST_FORWARD]  *   0.0.0.0         8080   10.0.2.15       80       0      0
    TCP[HOST_FORWARD]  *   0.0.0.0         9090   10.0.2.15       90       0      0
    UDP[HOST_FORWARD]  *   0.0.0.0         9090   10.0.2.15       90       0      0
''';

      test('adds missing, keeps active, removes stale pairs, spares SSH', () async {
        final runner = FakeProcessRunner({
          'quickemu --vm m.conf --monitor-cmd info usernet': ProcessResult(
            0,
            0,
            usernet,
            '',
          ),
          'quickemu --vm m.conf --monitor-cmd hostfwd_add nic tcp::3000-:30':
              ProcessResult(0, 0, '', ''),
          'quickemu --vm m.conf --monitor-cmd hostfwd_add nic udp::3000-:30':
              ProcessResult(0, 0, '', ''),
          'quickemu --vm m.conf --monitor-cmd hostfwd_remove nic tcp::9090-:90':
              ProcessResult(0, 0, '', ''),
          'quickemu --vm m.conf --monitor-cmd hostfwd_remove nic udp::9090-:90':
              ProcessResult(0, 0, '', ''),
        });
        // Conf wants 8080 (already live) + 3000:30 (new); 9090:90 is
        // a stale user pair → removed; the tcp-only 2222→22 SSH
        // forward is left untouched.
        final r = await QuickemuBackend(runner)
            .reconcilePortForwards('m', ['8080:80', '3000:30']);
        expect(r.exitCode, 0);
        final cmds = runner.calls.join('\n');
        expect(cmds, contains('hostfwd_add nic tcp::3000-:30'));
        expect(cmds, contains('hostfwd_add nic udp::3000-:30'));
        expect(cmds, isNot(contains('hostfwd_add nic tcp::8080-:80')));
        expect(cmds, contains('hostfwd_remove nic tcp::9090-:90'));
        expect(cmds, contains('hostfwd_remove nic udp::9090-:90'));
        // The SSH forward (tcp-only 2222) must never be removed.
        expect(cmds, isNot(contains('hostfwd_remove nic tcp::2222')));
        expect(r.stdout, contains('already active tcp 8080→80'));
        expect(r.stdout, contains('applied tcp 3000→30'));
        expect(r.stdout, contains('removed tcp 9090→90'));
      });

      test('failed hostfwd_add is reported, not faked', () async {
        final runner = FakeProcessRunner({
          'quickemu --vm m.conf --monitor-cmd info usernet': ProcessResult(
            0,
            0,
            '',
            '',
          ),
          'quickemu --vm m.conf --monitor-cmd hostfwd_add nic tcp::8080-:80':
              ProcessResult(0, 1, '', 'port in use'),
          'quickemu --vm m.conf --monitor-cmd hostfwd_add nic udp::8080-:80':
              ProcessResult(0, 1, '', 'port in use'),
        });
        final r = await QuickemuBackend(runner)
            .reconcilePortForwards('m', ['8080:80']);
        expect(r.stdout, contains('FAILED tcp 8080→80'));
        expect(r.stdout, contains('port in use'));
      });

      test('empty conf rules report instead of touching the monitor', () async {
        final runner = FakeProcessRunner({
          'quickemu --vm m.conf --monitor-cmd info usernet': ProcessResult(
            0,
            0,
            '',
            '',
          ),
        });
        final r = await QuickemuBackend(runner).reconcilePortForwards('m', []);
        expect(r.stdout, contains('no port_forward rules'));
        expect(runner.calls.where((c) => c.contains('hostfwd')), isEmpty);
      });
    });

    group('guestExec', () {
      // --format must precede the `--` argv separator: everything
      // after it is guest argv verbatim, so a trailing --format json
      // would run INSIDE the guest and leave outFmt=text — the real
      // backend then answers raw guest output, not an envelope.
      const key =
          'quickemu guest exec --vm vm1.conf --shell --format json -- ls -la';

      test(
        'shell:true emits guest exec argv with -- separator and --shell',
        () async {
          final runner = FakeProcessRunner({
            key: ProcessResult(
              0,
              0,
              envelope(
                'guest.exec',
                '{"exitCode":0,"stdout":"total 8","stderr":""}',
              ),
              '',
            ),
          });
          final data = await QuickemuBackend(runner)
              .guestExec('vm1.conf', ['ls', '-la'], shell: true);
          expect(data?.exitCode, 0);
          expect(data?.stdout, 'total 8');
          expectInvocation(runner, 'quickemu', [
            'guest',
            'exec',
            '--vm',
            'vm1.conf',
            '--shell',
            '--format',
            'json',
            '--',
            'ls',
            '-la',
          ]);
        },
      );

      test(
        'default is direct exec — argv never re-expands in a guest shell',
        () async {
          final runner = FakeProcessRunner({
            'quickemu guest exec --vm vm1.conf --format json -- ls -la':
                ProcessResult(
                  0,
                  0,
                  envelope(
                    'guest.exec',
                    '{"exitCode":0,"stdout":"total 8","stderr":""}',
                  ),
                  '',
                ),
          });
          final data = await QuickemuBackend(runner)
              .guestExec('vm1.conf', ['ls', '-la']);
          expect(data?.exitCode, 0);
          expectInvocation(runner, 'quickemu', [
            'guest',
            'exec',
            '--vm',
            'vm1.conf',
            '--format',
            'json',
            '--',
            'ls',
            '-la',
          ]);
        },
      );

      test('shell:false drops --shell for direct binary exec (GUEST-08)', () async {
        final runner = FakeProcessRunner({
          'quickemu guest exec --vm w.conf --format json -- powershell -NoProfile -Command whoami':
              ProcessResult(
                0,
                0,
                envelope('guest.exec', '{"exitCode":0,"stdout":"u"}'),
                '',
              ),
        });
        await QuickemuBackend(runner).guestExec('w.conf', [
          'powershell',
          '-NoProfile',
          '-Command',
          'whoami',
        ]);
        expectInvocation(runner, 'quickemu', [
          'guest',
          'exec',
          '--vm',
          'w.conf',
          '--format',
          'json',
          '--',
          'powershell',
          '-NoProfile',
          '-Command',
          'whoami',
        ]);
      });

      test('exec_failed is a result payload, not a thrown failure', () async {
        // A guest command exiting non-zero arrives as success:false
        // with the captured output still in data — the caller renders
        // it instead of surfacing a transport error.
        final runner = FakeProcessRunner({
          key: ProcessResult(
            0,
            0,
            '{"schemaVersion":1,"command":"guest.exec","success":false,"data":{"exitCode":2,"stdout":"","stderr":"ls: bad dir"},"warnings":[],"errors":[{"code":"exec_failed","message":"command exited 2","retryable":false}],"meta":{"quickemuVersion":"5.0.0","timestamp":"t"}}',
            '',
          ),
        });
        final data = await QuickemuBackend(runner)
            .guestExec('vm1.conf', ['ls', '-la'], shell: true);
        expect(data?.exitCode, 2);
        expect(data?.stderr, 'ls: bad dir');
      });

      test('non-exec failure codes still throw', () async {
        final runner = FakeProcessRunner({
          key: ProcessResult(
            0,
            1,
            '{"schemaVersion":1,"command":"guest.exec","success":false,"data":null,"warnings":[],"errors":[{"code":"agent_not_ready","message":"guest agent is not answering","retryable":true}],"meta":{"quickemuVersion":"5.0.0","timestamp":"t"}}',
            '',
          ),
        });
        await expectLater(
          QuickemuBackend(runner)
              .guestExec('vm1.conf', ['ls', '-la'], shell: true),
          throwsA(
            isA<AppFailure>().having((f) => f.code, 'code', 'agent_not_ready'),
          ),
        );
      });
    });

    group('offlineDisk (GUEST-03)', () {
      test('list passes disk and dir as argv to virt-ls', () async {
        final runner = FakeProcessRunner({
          'virt-ls -l -a /vms/disk.qcow2 -- /etc': ProcessResult(
            0,
            0,
            'drwxr-xr-x 2 root root 4096 Jan 1 1970 foo\n',
            '',
          ),
        });
        final r = await QuickemuBackend(runner)
            .offlineDiskList('/vms/disk.qcow2', '/etc');
        expect(r.exitCode, 0);
        expectInvocation(runner, 'virt-ls', [
          '-l',
          '-a',
          '/vms/disk.qcow2',
          '--',
          '/etc',
        ]);
      });

      test('pull passes guest path and dest dir to virt-copy-out', () async {
        final runner = FakeProcessRunner({
          'virt-copy-out -a /vms/disk.qcow2 -- /etc/hosts /tmp/out':
              ProcessResult(0, 0, '', ''),
        });
        final r = await QuickemuBackend(runner)
            .offlineDiskPull('/vms/disk.qcow2', '/etc/hosts', '/tmp/out');
        expect(r.exitCode, 0);
        expectInvocation(runner, 'virt-copy-out', [
          '-a',
          '/vms/disk.qcow2',
          '--',
          '/etc/hosts',
          '/tmp/out',
        ]);
      });

      test('pull separates positionals with -- so dash-leading paths '
          'are not parsed as options', () async {
        final runner = FakeProcessRunner({
          'virt-copy-out -a /vms/disk.qcow2 -- -rf /tmp/-dest': ProcessResult(
            0,
            0,
            '',
            '',
          ),
        });
        final r = await QuickemuBackend(runner)
            .offlineDiskPull('/vms/disk.qcow2', '-rf', '/tmp/-dest');
        expect(r.exitCode, 0);
        expectInvocation(runner, 'virt-copy-out', [
          '-a',
          '/vms/disk.qcow2',
          '--',
          '-rf',
          '/tmp/-dest',
        ]);
      });

      test('device pins the partition via -m dev= on list and pull', () async {
        final runner = FakeProcessRunner({
          'virt-ls -l -a /vms/disk.qcow2 -m dev=/dev/sda2 -- /home':
              ProcessResult(0, 0, '', ''),
          'virt-copy-out -a /vms/disk.qcow2 -m dev=/dev/sda2 -- /h /o':
              ProcessResult(0, 0, '', ''),
        });
        final b = QuickemuBackend(runner);
        await b.offlineDiskList(
          '/vms/disk.qcow2',
          '/home',
          device: '/dev/sda2',
        );
        await b.offlineDiskPull(
          '/vms/disk.qcow2',
          '/h',
          '/o',
          device: '/dev/sda2',
        );
        expect(runner.invocations.map((i) => '${i.$1} ${i.$2.join(' ')}'), [
          'virt-ls -l -a /vms/disk.qcow2 -m dev=/dev/sda2 -- /home',
          'virt-copy-out -a /vms/disk.qcow2 -m dev=/dev/sda2 -- /h /o',
        ]);
      });

      test('hostile device strings are rejected before argv', () {
        final runner = FakeProcessRunner({});
        final b = QuickemuBackend(runner);
        expect(
          () => b.offlineDiskList(
            '/vms/d.qcow2',
            '/',
            device: '/dev/x --inspect-all',
          ),
          throwsArgumentError,
        );
        expect(runner.calls, isEmpty);
      });

      test('partitions runs virt-filesystems --filesystems', () async {
        final runner = FakeProcessRunner({
          'virt-filesystems -a /vms/d.qcow2 --filesystems': ProcessResult(
            0,
            0,
            '/dev/sda1\n/dev/sda2\n',
            '',
          ),
        });
        final r = await QuickemuBackend(runner)
            .offlineDiskPartitions('/vms/d.qcow2');
        expect(r.stdout, contains('/dev/sda2'));
        expectInvocation(runner, 'virt-filesystems', [
          '-a',
          '/vms/d.qcow2',
          '--filesystems',
        ]);
      });

      test('tools probe needs both virt-ls and virt-copy-out', () async {
        var runner = FakeProcessRunner({
          'which virt-ls': ProcessResult(0, 0, '/usr/bin/virt-ls\n', ''),
          'which virt-copy-out': ProcessResult(
            0,
            0,
            '/usr/bin/virt-copy-out\n',
            '',
          ),
        });
        expect(
          await QuickemuBackend(runner).offlineDiskToolsAvailable(),
          isTrue,
        );
        runner = FakeProcessRunner({
          'which virt-ls': ProcessResult(0, 0, '/usr/bin/virt-ls\n', ''),
          'which virt-copy-out': ProcessResult(0, 1, '', ''),
        });
        expect(
          await QuickemuBackend(runner).offlineDiskToolsAvailable(),
          isFalse,
        );
      });
    });

    group('launchVmToolInTerminal', () {
      test('serial-console wraps the quickemu verb in the terminal', () async {
        final runner = FakeProcessRunner({
          'sh -c xterm -e quickemu --serial-console --vm vm1.conf':
              ProcessResult(0, 0, '', ''),
        });
        final r = await QuickemuBackend(runner)
            .launchVmToolInTerminal('xterm', 'serial-console', 'vm1.conf');
        expect(r.exitCode, 0);
        expectInvocation(runner, 'sh', [
          '-c',
          'xterm -e quickemu --serial-console --vm vm1.conf',
        ]);
      });

      test('sftp uses the bare subcommand form', () async {
        final runner = FakeProcessRunner({
          'sh -c gnome-terminal -- quickemu sftp --vm vm1.conf': ProcessResult(
            0,
            0,
            '',
            '',
          ),
        });
        final r = await QuickemuBackend(runner)
            .launchVmToolInTerminal('gnome-terminal', 'sftp', 'vm1.conf');
        expect(r.exitCode, 0);
        expectInvocation(runner, 'sh', [
          '-c',
          'gnome-terminal -- quickemu sftp --vm vm1.conf',
        ]);
      });

      test('monitor-console via wezterm start convention', () async {
        final runner = FakeProcessRunner({
          'sh -c wezterm start quickemu --monitor-console --vm vm1.conf':
              ProcessResult(0, 0, '', ''),
        });
        final r = await QuickemuBackend(runner)
            .launchVmToolInTerminal('wezterm', 'monitor-console', 'vm1.conf');
        expect(r.exitCode, 0);
        expectInvocation(runner, 'sh', [
          '-c',
          'wezterm start quickemu --monitor-console --vm vm1.conf',
        ]);
      });

      test('osascript wraps the tool in a Terminal do-script', () async {
        // The osascript arm used to `break` like kitty — producing
        // `osascript quickemu sftp --vm vm1.conf`, which treats the
        // quickemu binary as an AppleScript file and never opens the
        // tool. macOS Terminal needs the -e 'tell app …' form, same
        // as connectSsh.
        final runner = FakeProcessRunner({
          r'''sh -c osascript -e "tell app \"Terminal\" to do script \"quickemu sftp --vm vm1.conf\""''':
              ProcessResult(0, 0, '', ''),
        });
        final r = await QuickemuBackend(runner)
            .launchVmToolInTerminal('osascript', 'sftp', 'vm1.conf');
        expect(r.exitCode, 0);
        expectInvocation(runner, 'sh', [
          '-c',
          r'''osascript -e "tell app \"Terminal\" to do script \"quickemu sftp --vm vm1.conf\""''',
        ]);
      });

      test('conf paths with spaces stay one shell word', () async {
        // The conf-path regex admits spaces because VM dirs may have
        // them — but the path lands in a `sh -c` string, where an
        // unquoted space word-splits into a broken --vm argument.
        final runner = FakeProcessRunner({
          "sh -c xterm -e quickemu --serial-console --vm '/my vms/vm1/vm1.conf'":
              ProcessResult(0, 0, '', ''),
        });
        final r = await QuickemuBackend(runner).launchVmToolInTerminal(
          'xterm',
          'serial-console',
          '/my vms/vm1/vm1.conf',
        );
        expect(r.exitCode, 0);
        expectInvocation(runner, 'sh', [
          '-c',
          "xterm -e quickemu --serial-console --vm '/my vms/vm1/vm1.conf'",
        ]);
      });

      test(
        'unknown tools and hostile conf paths never reach the shell',
        () async {
          final runner = FakeProcessRunner({});
          final backend = QuickemuBackend(runner);
          expect(
            (await backend.launchVmToolInTerminal(
              'xterm',
              'rm',
              'vm1.conf',
            )).exitCode,
            1,
          );
          expect(
            (await backend.launchVmToolInTerminal(
              'xterm',
              'sftp',
              'x.conf; rm -rf /',
            )).exitCode,
            1,
          );
          expect(runner.invocations, isEmpty);
        },
      );
    });

    group('sshConfig', () {
      test('structured envelope returns the payload as stdout', () async {
        final runner = FakeProcessRunner({
          'quickemu ssh-config --vm vm1.conf --format json': ProcessResult(
            0,
            0,
            '{"schemaVersion":1,"command":"ssh-config","success":true, '
                r'"data":{"config":"Host vm1\n  HostName 127.0.0.1"}, '
                '"warnings":[],"errors":[],"meta":{}}',
            '',
          ),
        });
        final r = await QuickemuBackend(runner).sshConfig('vm1.conf');
        expect(r.exitCode, 0);
        expect(runner.invocations.single.$2, [
          'ssh-config',
          '--vm',
          'vm1.conf',
          '--format',
          'json',
        ]);
      });

      test('envelope failure surfaces as ProcResult(1)', () async {
        final runner = FakeProcessRunner({
          'quickemu ssh-config --vm vm1.conf --format json': ProcessResult(
            1,
            0,
            '{"schemaVersion":1,"command":"ssh-config","success":false,'
                '"data":null,"warnings":[], '
                '"errors":[{"code":"ssh_config_failed","message":"no vm", '
                '"severity":"error","retryable":false}],"meta":{}}',
            '',
          ),
        });
        final r = await QuickemuBackend(runner).sshConfig('vm1.conf');
        expect(r.exitCode, 1);
        expect(r.stderr, isNotEmpty);
      });
    });
  });

  group('launchSpiceViewer port validation', () {
    test('whitespace-padded port is normalised before argv/URL', () async {
      // .ports files are external content — 'spice, 5930' reaches the
      // backend untrimmed. int.tryParse tolerates surrounding
      // whitespace, so without normalisation the raw value lands in
      // 'spice://127.0.0.1: 5930 ' / '-p  5930 '.
      final runner = FakeProcessRunner({});
      await QuickemuBackend(runner).launchSpiceViewer(' 5930 ');
      expect(runner.invocations.single.$2, ['-h', '127.0.0.1', '-p', '5930']);
    });

    test('non-canonical ports are rejected before spawning', () async {
      // int.tryParse accepts '+'/'-' signs and surrounding space —
      // '+5930' would build 'spice://127.0.0.1:+5930', a malformed URI.
      final runner = FakeProcessRunner({});
      for (final bad in ['+5930', '-1', '59a30', '0', '65536', '']) {
        final r = await QuickemuBackend(runner).launchSpiceViewer(bad);
        expect(r.exitCode, 2, reason: 'port "$bad" must be rejected');
      }
      expect(runner.invocations, isEmpty);
    });
  });
}
