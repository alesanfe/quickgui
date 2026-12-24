// Every test in this file spawns the CLI as a fresh `dart <script>`
// process — VM startup plus kernel compilation of the entrypoint costs
// seconds per spawn even unloaded, and the multi-spawn cases chain
// several. Under full-suite parallel load the default 30s test timeout
// is genuinely insufficient (the test logic itself is sound — isolated
// runs finish in a fraction of the budget).
@Timeout.factor(3)
library;

// Integration test for bin/quickgui_cli.dart (PLAT-07 first slice).
// Runs the real script through the Dart VM against temp pool dirs —
// self-skips when no `dart` binary is reachable.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

String? _dartBin() {
  final env = Platform.environment;
  for (final candidate in [
    env['DART'],
    if (env['FLUTTER_ROOT'] != null)
      p.join(env['FLUTTER_ROOT']!, 'bin', 'dart'),
    'dart',
  ]) {
    if (candidate == null) continue;
    if (candidate.contains(Platform.pathSeparator)) {
      if (File(candidate).existsSync()) return candidate;
    } else {
      return candidate; // bare name — let PATH resolution decide
    }
  }
  return null;
}

void main() {
  final dart = _dartBin();
  final script = p.join(Directory.current.path, 'bin', 'quickgui_cli.dart');
  late Directory tmp;

  Future<ProcessResult> cli(List<String> args) =>
      Process.run(dart!, [script, ...args], workingDirectory: tmp.path);

  setUpAll(() async {
    if (dart == null) return;
    // Smoke-check the binary resolves before running the suite.
    final probe = await Process.run(dart, ['--version']);
    if (probe.exitCode != 0) {
      fail('dart binary at $dart failed --version');
    }
  });

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('qgcli_test');
    final vmDir = Directory(p.join(tmp.path, 'pool', 'vm-one'))
      ..createSync(recursive: true);
    File(p.join(vmDir.path, 'vm-one.conf')).writeAsStringSync(
      'guest_os="linux"\nnetwork="user"\n# keep me\nram="4G"\n',
    );
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('list finds VMs in --dir pools', () async {
    final r = await cli(['--dir', p.join(tmp.path, 'pool'), 'list']);
    expect(r.exitCode, 0);
    expect(r.stdout as String, contains('vm-one'));
    expect(r.stdout as String, contains('os=linux'));
  });

  test('list emits the v1 json envelope', () async {
    final r = await cli([
      '--dir',
      p.join(tmp.path, 'pool'),
      '--format',
      'json',
      'list',
    ]);
    expect(r.exitCode, 0);
    final env = jsonDecode(r.stdout as String) as Map<String, dynamic>;
    expect(env['schemaVersion'], 1);
    expect(env['command'], 'list');
    expect(env['success'], isTrue);
    final vms = (env['data'] as Map)['vms'] as List;
    expect(vms.single['name'], 'vm-one');
    expect(vms.single['network'], 'user');
  });

  test('config get reads a key, set writes it atomically', () async {
    final get = await cli([
      '--dir',
      p.join(tmp.path, 'pool'),
      'config',
      'get',
      'vm-one',
      'ram',
    ]);
    expect(get.exitCode, 0);
    expect((get.stdout as String).trim(), '4G');

    final set = await cli([
      '--dir',
      p.join(tmp.path, 'pool'),
      'config',
      'set',
      'vm-one',
      'spice_tls',
      'on',
    ]);
    expect(set.exitCode, 0);
    final conf = File(p.join(tmp.path, 'pool', 'vm-one', 'vm-one.conf'))
        .readAsStringSync();
    expect(conf, contains('spice_tls="on"'));
    expect(conf, contains('# keep me')); // comments preserved
  });

  test('groups maps tag collections to VMs from prefs', () async {
    // Collections come from the tag convention `<collection>:<label>`
    // persisted under flutter.vmTags in shared_preferences.json.
    final prefs = File(p.join(tmp.path, 'prefs.json'))
      ..writeAsStringSync(
        jsonEncode({
          'flutter.workingDirectory': p.join(tmp.path, 'pool'),
          'flutter.vmTags': jsonEncode({
            'vm-one': ['prod:db', 'keep'],
          }),
        }),
      );
    final r = await Process.run(
      dart!,
      [script, 'groups'],
      workingDirectory: tmp.path,
      environment: {'QUICKGUI_PREFS': prefs.path},
    );
    expect(r.exitCode, 0);
    expect(r.stdout as String, contains('prod: vm-one'));
  });

  test('groups survives a malformed vmTags pref', () async {
    // Hand-edited prefs can hold broken JSON — degrade to ungrouped
    // rather than crashing with a FormatException stack trace.
    final prefs = File(p.join(tmp.path, 'prefs-bad.json'))
      ..writeAsStringSync(
        jsonEncode({
          'flutter.workingDirectory': p.join(tmp.path, 'pool'),
          'flutter.vmTags': '{"vm-one":',
        }),
      );
    final r = await Process.run(
      dart!,
      [script, 'groups'],
      workingDirectory: tmp.path,
      environment: {'QUICKGUI_PREFS': prefs.path},
    );
    expect(r.exitCode, 0);
    expect(r.stdout as String, contains('vm-one'));
    expect(r.stderr as String, isNot(contains('FormatException')));
  });

  test('QUICKGUI_PROFILE resolves prefs inside profiles/<name>', () async {
    // Parity with the app's appDataDir(): the CLI reads the same
    // profile file the app writes under XDG/quickgui/profiles/.
    final dataHome = Directory(p.join(tmp.path, 'xdg'))..createSync();
    final profDir = Directory(
      p.join(dataHome.path, 'quickgui', 'profiles', 'work'),
    )..createSync(recursive: true);
    File(
      p.join(profDir.path, 'shared_preferences.json'),
    ).writeAsStringSync(jsonEncode({'flutter.workingDirectory': '/vms-work'}));
    final r = await Process.run(
      dart!,
      [script, 'prefs', 'workingDirectory'],
      environment: {'XDG_DATA_HOME': dataHome.path, 'QUICKGUI_PROFILE': 'work'},
    );
    expect(r.exitCode, 0);
    expect(r.stdout as String, contains('/vms-work'));
  });

  test('profiles lists on-disk profile dirs and marks the active', () async {
    final dataHome = Directory(p.join(tmp.path, 'xdg2'))..createSync();
    Directory(p.join(dataHome.path, 'quickgui', 'profiles', 'work'))
        .createSync(recursive: true);
    Directory(p.join(dataHome.path, 'quickgui', 'profiles', 'personal'))
        .createSync(recursive: true);
    final r = await Process.run(
      dart!,
      [script, 'profiles'],
      environment: {'XDG_DATA_HOME': dataHome.path, 'QUICKGUI_PROFILE': 'work'},
    );
    expect(r.exitCode, 0);
    expect(r.stdout as String, contains('personal'));
    expect(r.stdout as String, contains('* work'));
  });

  test('profiles copy migrates prefs+vault, needs --force over data', () async {
    final dataHome = Directory(p.join(tmp.path, 'xdg3'))..createSync();
    final work = Directory(
      p.join(dataHome.path, 'quickgui', 'profiles', 'work', 'secrets'),
    )..createSync(recursive: true);
    File(
      p.join(work.parent.path, 'shared_preferences.json'),
    ).writeAsStringSync(jsonEncode({'flutter.workingDirectory': '/vms-work'}));
    File(p.join(work.path, 'vault.key')).writeAsStringSync('KEY');
    final env = {'XDG_DATA_HOME': dataHome.path};

    // Copy into a fresh profile: prefs and the sealed vault land.
    final copy = await Process.run(dart!, [
      script,
      'profiles',
      'copy',
      'work',
      'backup',
    ], environment: env);
    expect(copy.exitCode, 0);
    expect(copy.stdout as String, contains('2 files'));
    final dst = Directory(
      p.join(dataHome.path, 'quickgui', 'profiles', 'backup'),
    );
    expect(
      File(p.join(dst.path, 'secrets', 'vault.key')).readAsStringSync(),
      'KEY',
    );
    // Re-copying over a non-empty profile refuses without --force.
    final again = await Process.run(dart, [
      script,
      'profiles',
      'copy',
      'work',
      'backup',
    ], environment: env);
    expect(again.exitCode, isNot(0));
    expect(again.stderr as String, contains('--force'));
    // --force merges: dst-only entries survive.
    File(p.join(dst.path, 'mine.txt')).writeAsStringSync('keep');
    final forced = await Process.run(dart, [
      script,
      'profiles',
      'copy',
      'work',
      'backup',
      '--force',
    ], environment: env);
    expect(forced.exitCode, 0);
    expect(File(p.join(dst.path, 'mine.txt')).existsSync(), isTrue);
    // Traversal names are rejected.
    final evil = await Process.run(dart, [
      script,
      'profiles',
      'copy',
      '../evil',
      'x',
    ], environment: env);
    expect(evil.exitCode, isNot(0));
  });

  test('prefs dumps all keys unprefixed or one key', () async {
    final prefs = File(p.join(tmp.path, 'prefs3.json'))
      ..writeAsStringSync(
        jsonEncode({
          'flutter.workingDirectory': '/vms',
          'flutter.uiFontScale': 1.25,
        }),
      );
    final all = await Process.run(
      dart!,
      [script, 'prefs'],
      workingDirectory: tmp.path,
      environment: {'QUICKGUI_PREFS': prefs.path},
    );
    expect(all.exitCode, 0);
    expect(all.stdout as String, contains('workingDirectory=/vms'));
    final one = await Process.run(
      dart,
      [script, '--format', 'json', 'prefs', 'uiFontScale'],
      workingDirectory: tmp.path,
      environment: {'QUICKGUI_PREFS': prefs.path},
    );
    final env = jsonDecode(one.stdout as String) as Map<String, dynamic>;
    expect((env['data'] as Map)['value'], 1.25);
  });

  test('prefs set/unset write typed values through the atomic path', () async {
    final prefs = File(p.join(tmp.path, 'prefs4.json'));
    Future<ProcessResult> run(List<String> args) => Process.run(
      dart!,
      [script, ...args],
      workingDirectory: tmp.path,
      environment: {'QUICKGUI_PREFS': prefs.path},
    );
    // JSON-coerced types: list stays a list, int stays an int, plain
    // words stay strings.
    expect(
      (await run(['prefs', 'set', 'extraLibraryDirs', '["/a","/b"]'])).exitCode,
      0,
    );
    expect((await run(['prefs', 'set', 'count', '42'])).exitCode, 0);
    expect((await run(['prefs', 'set', 'channel', 'beta'])).exitCode, 0);
    final map = jsonDecode(prefs.readAsStringSync()) as Map<String, dynamic>;
    expect(map['flutter.extraLibraryDirs'], ['/a', '/b']);
    expect(map['flutter.count'], 42);
    expect(map['flutter.channel'], 'beta');
    // No leftover temp file next to the prefs.
    expect(File('${prefs.path}.quickgui-cli-tmp').existsSync(), isFalse);
    // unset removes; unset of a missing key is an operational error.
    expect((await run(['prefs', 'unset', 'count'])).exitCode, 0);
    expect(
      jsonDecode(prefs.readAsStringSync()) as Map,
      isNot(contains('flutter.count')),
    );
    expect((await run(['prefs', 'unset', 'count'])).exitCode, 1);
  });

  test('list falls back to prefs workingDirectory when no --dir', () async {
    final prefs = File(p.join(tmp.path, 'prefs2.json'))
      ..writeAsStringSync(
        jsonEncode({'flutter.workingDirectory': p.join(tmp.path, 'pool')}),
      );
    final r = await Process.run(
      dart!,
      [script, '--format', 'json', 'list'],
      workingDirectory: tmp.path,
      environment: {'QUICKGUI_PREFS': prefs.path},
    );
    expect(r.exitCode, 0);
    final env = jsonDecode(r.stdout as String) as Map<String, dynamic>;
    expect((env['data'] as Map)['count'], 1);
  });

  test('config unset removes the key line, keeping the file', () async {
    final set = await cli([
      '--dir',
      p.join(tmp.path, 'pool'),
      'config',
      'set',
      'vm-one',
      'ipv6',
      'on',
    ]);
    expect(set.exitCode, 0);
    final unset = await cli([
      '--dir',
      p.join(tmp.path, 'pool'),
      'config',
      'unset',
      'vm-one',
      'ipv6',
    ]);
    expect(unset.exitCode, 0);
    final conf = File(p.join(tmp.path, 'pool', 'vm-one', 'vm-one.conf'))
        .readAsStringSync();
    expect(conf, isNot(contains('ipv6')));
    expect(conf, contains('guest_os="linux"')); // siblings preserved
    expect(conf, contains('# keep me'));
  });

  test('concurrent config set calls serialize — no lost keys', () async {
    // Parallel CLI processes doing read-modify-write on the same conf:
    // without the store flock, some updates land on stale snapshots.
    final dir = ['--dir', p.join(tmp.path, 'pool')];
    final results = await Future.wait([
      for (var i = 0; i < 4; i++)
        cli([...dir, 'config', 'set', 'vm-one', 'key_$i', 'v$i']),
    ]);
    for (final r in results) {
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
    final conf = File(p.join(tmp.path, 'pool', 'vm-one', 'vm-one.conf'))
        .readAsStringSync();
    for (var i = 0; i < 4; i++) {
      expect(conf, contains('key_$i="v$i"'));
    }
  });

  test(
    'vm delegates to quickemu with resolved conf + verbatim flags',
    () async {
      final fake = File(p.join(tmp.path, 'fake-quickemu'))
        ..writeAsStringSync('#!/bin/sh\necho "ARGS:\$@"\nexit 7\n');
      Process.runSync('chmod', ['+x', fake.path]);
      final r = await Process.run(
        dart!,
        [
          script,
          '--dir',
          p.join(tmp.path, 'pool'),
          'vm',
          'vm-one',
          '--status',
          '--format',
          'json',
        ],
        workingDirectory: tmp.path,
        environment: {'QUICKEMU': fake.path},
      );
      expect(r.exitCode, 7); // child exit code passes through
      final out = r.stdout as String;
      expect(
        out,
        contains('--vm ${p.join(tmp.path, 'pool', 'vm-one', 'vm-one.conf')}'),
      );
      // --format is NOT eaten by our parser — it reaches quickemu.
      expect(out, contains('--status --format json'));
    },
  );

  test(
    'vm without flags is a usage error; missing quickemu fails clean',
    () async {
      final noFlags = await cli([
        '--dir',
        p.join(tmp.path, 'pool'),
        'vm',
        'vm-one',
      ]);
      expect(noFlags.exitCode, 64);
      final noBin = await Process.run(
        dart!,
        [script, '--dir', p.join(tmp.path, 'pool'), 'vm', 'vm-one', '--status'],
        workingDirectory: tmp.path,
        environment: {'QUICKEMU': p.join(tmp.path, 'no-such-binary')},
      );
      expect(noBin.exitCode, 1);
      expect(noBin.stderr as String, contains('quickemu not found'));
    },
  );

  test('unknown VM exits 1 with a structured error', () async {
    final r = await cli([
      '--dir',
      p.join(tmp.path, 'pool'),
      '--format',
      'json',
      'show',
      'ghost',
    ]);
    expect(r.exitCode, 1);
    final env = jsonDecode(r.stdout as String) as Map<String, dynamic>;
    expect(env['success'], isFalse);
    expect((env['errors'] as List).single['code'], 'NOT_FOUND');
  });

  test('usage errors exit 64 on stderr', () async {
    final r = await cli(['frobnicate']);
    expect(r.exitCode, 64);
    expect(r.stderr as String, contains('unknown command'));
  });
}
