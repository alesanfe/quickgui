import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';
import 'package:quickgui/features/machines/domain/vm_status.dart';

import '../support/scenarios.dart';

/// Resilience tests: corrupt, partial or unexpected inputs degrade to
/// clean outcomes instead of crashes or silent corruption.
void main() {
  const store = VmConfigFileStore();
  late Directory dir;
  late String conf;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qe-resil-');
    conf = '${dir.path}/vm.conf';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a syntactically corrupt conf still loads without throwing', () async {
    File(conf)
        .writeAsStringSync('guest_os="linux"\n\x00\x01binary\nram="4G"\n\n');
    final raw = await store.loadRaw(conf);
    expect(raw, isNotEmpty);
    expect(store.read(conf, 'ram'), '4G');
  });

  test('truncated values do not break reads', () {
    File(conf).writeAsStringSync('ram="4G');
    expect(() => store.read(conf, 'ram'), returnsNormally);
  });

  test(
    'a conf inside a symlinked directory stays in place',
    () {
      final link = Link('${dir.path}/link.conf');
      link.createSync(conf);
      store.write(link.path, 'ram', '8G');
      expect(File(conf).existsSync(), isTrue);
    },
    // Symlink creation needs Developer Mode/admin on Windows.
    skip: Platform.isWindows
        ? '[platform] symlink creation needs a privilege'
        : null,
  );

  test('VmStatus tolerates garbage backend output', () {
    expect(VmStatus.fromWire('\x00\xffgarbage'), VmStatus.unknown);
    expect(VmStatus.fromWire('{"json":true}'), VmStatus.unknown);
  });

  group('degraded inputs to A+ (QGU-024)', () {
    test('fromWire rejects wrong JSON types and near-miss strings', () {
      for (final bad in [
        123,
        4.5,
        true,
        const <Object?>[],
        const <String, Object?>{},
        null,
        '',
        'RUNNING', // case-sensitive wire contract
        ' running ', // no trimming — exact match only
        'running\x00',
      ]) {
        expect(VmStatus.fromWire(bad), VmStatus.unknown, reason: '$bad');
      }
    });

    test('conf with invalid UTF-8 reads lossily instead of throwing', () async {
      // latin-1 / binary garbage is legal inside a bash-sourced conf —
      // reads must degrade to U+FFFD, never crash the VM screens.
      File(conf).writeAsBytesSync([
        ...minimalVmConf().codeUnits,
        0xff,
        0xfe,
        0x80,
        0x0a,
      ]);
      final raw = await store.loadRaw(conf);
      expect(raw, contains('ram="4G"'));
      expect(raw, contains('�'));
      expect(store.read(conf, 'ram'), '4G');
      expect(store.read(conf, 'guest_os'), 'linux');
      // Repeated degraded reads stay consistent — no sticky bad state.
      expect(store.read(conf, 'ram'), '4G');
      expect(VmConfigFileStore.fingerprint(conf), isNot('missing'));
    });

    test('write refuses to mangle an undecodable conf (strict write path)', () {
      File(conf).writeAsStringSync('ram="4G"\n');
      final before = File(conf).readAsBytesSync();
      File(conf).writeAsBytesSync([...before, 0xff, 0xfe]);
      expect(() => store.write(conf, 'cpu_cores', '2'), throwsA(anything));
      // The original bytes must survive untouched — no silent rewrite.
      expect(File(conf).readAsBytesSync(), hasLength(before.length + 2));
      expect(File(conf).readAsBytesSync(), contains(0xff));
    });

    test('unreadable conf surfaces an error, not a silent empty VM', () {
      if (Platform.isWindows) return; // chmod semantics differ
      File(conf).writeAsStringSync('ram="4G"\n');
      final res = Process.runSync('chmod', ['000', conf]);
      if (res.exitCode != 0) return;
      addTearDown(() => Process.runSync('chmod', ['644', conf]));
      // Permission denied is an honest failure — distinct from
      // "missing file → nulls". Pin that it throws, never returns
      // fabricated defaults.
      expect(() => store.read(conf, 'ram'), throwsA(anything));
    });

    test('empty and whitespace-only confs read as absent keys', () async {
      File(conf).writeAsStringSync('');
      expect(store.read(conf, 'ram'), isNull);
      expect(await store.loadRaw(conf), isEmpty);
      File(conf).writeAsStringSync('\n\n   \n');
      expect(store.read(conf, 'ram'), isNull);
    });

    test('deeply nested / huge single-line conf does not hang reads', () {
      // A pathological line must not turn parsing quadratic or crash.
      File(conf).writeAsStringSync('pad="${'x' * 200000}"\nram="4G"\n');
      expect(store.read(conf, 'ram'), '4G');
    });
  });
}
