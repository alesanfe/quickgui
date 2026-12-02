import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/process/host_platform.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/process/system_process_runner.dart';

void main() {
  test(
    'process start preserves arguments without repeating the executable',
    () async {
      final process = await SystemProcessRunner().start('sh', [
        '-c',
        r'printf "%s" "$1"',
        'fixture',
        'literal value ; not a command',
      ]);
      final stdout = process.stdout.transform(utf8.decoder).join();
      final stderr = process.stderr.transform(utf8.decoder).join();
      expect(await process.exitCode, 0, reason: await stderr);
      expect(await stdout, 'literal value ; not a command');
    },
    skip: Platform.isWindows ? '[platform] requires a POSIX sh' : null,
  );

  test('process runner propagates exit code stdout and stderr', () async {
    final result = await SystemProcessRunner().run('sh', [
      '-c',
      'printf output; printf error >&2; exit 7',
    ]);
    expect(result.exitCode, 7);
    expect(result.stdout, 'output');
    expect(result.stderr, 'error');
  }, skip: Platform.isWindows ? '[platform] requires a POSIX sh' : null);

  test('timeout path does not leak a pipe decoder error', () async {
    // Invalid UTF-8 hits the stdout decoder long before the timeout
    // kills the sleeper; the success path awaits the pipe futures
    // but the timeout path drops them — a dropped future must not
    // turn the decoder error into an unhandled async error.
    await expectLater(
      SystemProcessRunner().run('sh', [
        '-c',
        r"printf '\377\376'; sleep 30",
      ], timeout: const Duration(milliseconds: 300)),
      throwsA(isA<TimeoutException>()),
    );
    // Give the killed process's pipes a beat to close — a stray
    // unhandled error would fail this test when it reaches the zone.
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }, skip: Platform.isWindows ? '[platform] requires a POSIX sh' : null);

  test('non-UTF8 output degrades to replacement chars, not a throw', () async {
    // A backend emitting a stray non-UTF-8 byte (localized text,
    // binary noise on a crash) must still yield a ProcessResult —
    // every caller matches on exitCode/stdout and cannot catch a
    // FormatException escaping run().
    final result = await SystemProcessRunner().run('sh', [
      '-c',
      r"printf 'ok\377done'; exit 3",
    ]);
    expect(result.exitCode, 3);
    expect(result.stdout, contains('ok'));
    expect(result.stdout, contains('done'));
  }, skip: Platform.isWindows ? '[platform] requires a POSIX sh' : null);

  group('flatpak sandbox wrapping', () {
    test('unsandboxed argv runs the binary directly', () {
      expect(hostArgv('quickemu', ['--vm', 'x.conf'], sandboxed: false), [
        'quickemu',
        '--vm',
        'x.conf',
      ]);
    });

    test('sandboxed argv routes through flatpak-spawn --host', () {
      expect(hostArgv('quickget', ['--list'], sandboxed: true), [
        'flatpak-spawn',
        '--host',
        'quickget',
        '--list',
      ]);
    });

    test('sandboxed argv carries --directory for the host cwd', () {
      expect(
        hostArgv(
          'quickemu',
          ['--status'],
          workingDirectory: '/home/u/vm',
          sandboxed: true,
        ),
        [
          'flatpak-spawn',
          '--directory=/home/u/vm',
          '--host',
          'quickemu',
          '--status',
        ],
      );
    });

    test('negative: sandboxed spawn still forwards args verbatim', () {
      // A backend path with spaces/metachars must reach the host intact —
      // flatpak-spawn forwards argv, it does not re-parse a shell string.
      final argv = hostArgv('quickemu', [
        '--vm',
        'my vm; rm -rf /',
      ], sandboxed: true);
      expect(argv.last, 'my vm; rm -rf /');
      expect(argv, contains('--host'));
    });
  });

  group('launcher working directory', () {
    // Under Flatpak the real cwd reaches the host process via
    // `--directory`; the launcher (flatpak-spawn) runs INSIDE the
    // sandbox where a host-only workingDirectory (anything outside
    // $HOME — the manifest grants --filesystem=home only) does not
    // exist. Handing it to Process.start/run would throw
    // ProcessException before flatpak-spawn ever runs.
    test('sandboxed launcher keeps its own cwd', () {
      expect(
        launcherWorkingDirectory('/mnt/data/vms', sandboxed: true),
        isNull,
      );
      expect(launcherWorkingDirectory(null, sandboxed: true), isNull);
    });

    test('unsandboxed launcher receives the working directory', () {
      expect(
        launcherWorkingDirectory('/home/u/vms', sandboxed: false),
        '/home/u/vms',
      );
      expect(launcherWorkingDirectory(null, sandboxed: false), isNull);
    });
  });

  group('session type detection', () {
    test('honours XDG_SESSION_TYPE when present', () {
      expect(
        HostPlatform.detectSessionType({
          'XDG_SESSION_TYPE': 'wayland',
          'DISPLAY': ':0',
        }),
        'wayland',
      );
      expect(
        HostPlatform.detectSessionType({'XDG_SESSION_TYPE': 'tty'}),
        'tty',
      );
    });

    test('falls back to display markers', () {
      expect(
        HostPlatform.detectSessionType({'WAYLAND_DISPLAY': 'wayland-0'}),
        'wayland',
      );
      expect(HostPlatform.detectSessionType({'DISPLAY': ':1'}), 'x11');
      expect(HostPlatform.detectSessionType(const {}), '');
    });
  });

  group('writable directory probe', () {
    late Directory directory;
    setUp(
      () => directory = Directory.systemTemp.createTempSync('quickgui-probe-'),
    );
    tearDown(() => directory.deleteSync(recursive: true));

    test(
      'does not overwrite or delete an existing file with the old probe name',
      () {
        final existing = File(
          '${directory.path}${Platform.pathSeparator}.quickgui_write_test',
        )..writeAsStringSync('user content');
        expect(isWritableDirectory(directory.path), isTrue);
        expect(existing.existsSync(), isTrue);
        expect(existing.readAsStringSync(), 'user content');
        expect(directory.listSync().map((entry) => entry.path), [
          existing.path,
        ]);
      },
    );
    test('leaves no probe artifacts after repeated checks', () {
      expect(isWritableDirectory(directory.path), isTrue);
      expect(isWritableDirectory(directory.path), isTrue);
      expect(directory.listSync(), isEmpty);
    });
    test('returns false for a missing directory without creating it', () {
      final missing = '${directory.path}/missing';
      expect(isWritableDirectory(missing), isFalse);
      expect(Directory(missing).existsSync(), isFalse);
    });
    test('returns false when the path is a regular file', () {
      final file = File('${directory.path}/file')..writeAsStringSync('content');
      expect(isWritableDirectory(file.path), isFalse);
      expect(file.readAsStringSync(), 'content');
    });
  });

  group('flatpak env secrecy (spawnArgs/envFdData)', () {
    // Secrets for automation runs must never appear in the
    // flatpak-spawn argv — ps and /proc/<spawn>/environ would expose
    // them for the child's whole lifetime. They ride --env-fd stdin.
    test('sandboxed spawn carries env via --env-fd, never argv', () {
      const secret = 'ssh-pass-123';
      final args = spawnArgs(
        'quickprovision',
        ['run', '--profile', 'p.toml'],
        '/work',
        const {'QUICKGUI_SSH_PASS': secret},
        sandboxed: true,
      );
      expect(args, contains('--env-fd=0'));
      expect(args, contains('--host'));
      expect(args, contains('quickprovision'));
      for (final a in args) {
        expect(a.contains(secret), isFalse);
        expect(a.startsWith('--env='), isFalse);
      }
    });

    test('sandboxed spawn without env omits --env-fd', () {
      final args = spawnArgs(
        'quickemu',
        ['--vm', 'x.conf'],
        null,
        const {},
        sandboxed: true,
      );
      expect(args, isNot(contains('--env-fd=0')));
    });

    test('envFdData emits NUL-separated KEY=VALUE pairs', () {
      final data = utf8.decode(
        envFdData(const {'A': '1', 'B_KEY': 'v=with=equals'}),
      );
      expect(data, 'A=1\x00B_KEY=v=with=equals\x00');
    });

    test('a child closing stdin during the env feed is killed', () async {
      // `exec 0<&-` drops the child's stdin before our env write —
      // the same shape as a flatpak-spawn that exits early. Without
      // the kill the `sleep 30` outlives the failed spawn and the
      // process leaks orphaned.
      final process = await Process.start('sh', ['-c', 'exec 0<&-; sleep 30']);
      await expectLater(
        feedEnv(process, const {'K': 'V'}),
        throwsA(isA<SocketException>()),
      );
      // exitCode settling promptly means the kill landed — a live
      // `sleep 30` would keep the future pending for the timeout.
      expect(
        await process.exitCode.timeout(const Duration(seconds: 5)),
        isNot(0),
      );
    }, skip: Platform.isWindows ? '[platform] requires a POSIX sh' : null);
  });
}
