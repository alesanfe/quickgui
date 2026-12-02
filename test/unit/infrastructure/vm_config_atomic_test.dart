import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

import '../../support/scenarios.dart';

void main() {
  late Directory dir;
  late String conf;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qg-atomic-');
    conf = '${dir.path}/vm.conf';
    File(conf).writeAsStringSync(minimalVmConf());
  });

  tearDown(() => dir.deleteSync(recursive: true));

  const store = VmConfigFileStore();

  test('write replaces a key and leaves no temp file behind', () {
    store.write(conf, 'ram', '8G');
    expect(File(conf).readAsStringSync(), contains('ram="8G"'));
    expect(
      dir.listSync().where((f) => f.path.endsWith('.quickgui-tmp')),
      isEmpty,
    );
  });

  test('write appends an unknown key without touching others', () {
    store.write(conf, 'tpm', 'on');
    final content = File(conf).readAsStringSync();
    expect(content, contains('guest_os="linux"'));
    expect(content, contains('tpm="on"'));
  });

  test(
    'saveRaw is atomic and keeps a backup of the previous content',
    () async {
      await store.saveRaw(conf, minimalVmConf(ram: '16G'));
      expect(File('$conf.bak').readAsStringSync(), contains('ram="4G"'));
      expect(File(conf).readAsStringSync(), contains('ram="16G"'));
      expect(
        dir.listSync().where((f) => f.path.endsWith('.quickgui-tmp')),
        isEmpty,
      );
    },
  );

  test('backups rotate keeping the three most recent', () async {
    for (var i = 0; i < 4; i++) {
      await store.saveRaw(conf, minimalVmConf(ram: '${i + 1}G'));
    }
    // Each .bak holds the content BEFORE its write: after the 4th save
    // (ram=4G), .bak has ram=3G, .bak.1 has 2G, .bak.2 has 1G.
    expect(File('$conf.bak').readAsStringSync(), contains('ram="3G"'));
    expect(File('$conf.bak.1').readAsStringSync(), contains('ram="2G"'));
    expect(File('$conf.bak.2').readAsStringSync(), contains('ram="1G"'));
    expect(File('$conf.bak.3').existsSync(), isFalse);
  });

  test('values are sanitized so they cannot inject conf lines', () {
    store.write(conf, 'display', 'x"\nevil="injected');
    final lines = File(conf).readAsLinesSync();
    expect(lines.where((l) => l.startsWith('evil=')), isEmpty);
  });

  test('fingerprint changes when the file changes', () async {
    final before = VmConfigFileStore.fingerprint(conf);
    await store.saveRaw(conf, minimalVmConf(ram: '9G'));
    expect(VmConfigFileStore.fingerprint(conf), isNot(before));
  });

  test('fingerprint reports missing for absent files', () {
    expect(VmConfigFileStore.fingerprint('${dir.path}/nope.conf'), 'missing');
  });

  test(
    'write through a symlink keeps the link and swaps the target',
    () {
      final target = '${dir.path}/real.conf';
      final link = '${dir.path}/link.conf';
      File(target).writeAsStringSync(vmConfContent({'guest_os': 'linux'}));
      Link(link).createSync(target);
      store.write(link, 'ram', '4G');
      expect(
        FileSystemEntity.typeSync(link, followLinks: false),
        FileSystemEntityType.link,
      );
      expect(File(target).readAsStringSync(), contains('ram="4G"'));
    },
    // Creating symlinks on Windows requires Developer Mode/admin.
    skip: Platform.isWindows
        ? '[platform] symlink creation needs a privilege'
        : null,
  );

  group('io failure recovery (QGU-003/025)', () {
    test('write into a read-only directory fails and preserves state', () {
      if (Platform.isWindows) return;
      final ro = Directory('${dir.path}/ro')..createSync();
      final target = '${ro.path}/vm.conf';
      File(target).writeAsStringSync(vmConfContent({'ram': '4G'}));
      final res = Process.runSync('chmod', ['555', ro.path]);
      if (res.exitCode != 0) return;
      addTearDown(() => Process.runSync('chmod', ['755', ro.path]));

      expect(() => store.write(target, 'ram', '8G'), throwsA(anything));
      // Last good content survives; no staged temp or backup orphans.
      Process.runSync('chmod', ['755', ro.path]);
      expect(File(target).readAsStringSync(), vmConfContent({'ram': '4G'}));
      expect(
        ro.listSync().where((f) => f.path.contains('quickgui-tmp')),
        isEmpty,
      );
    });

    test('conf path that is a directory fails cleanly', () {
      final asDir = Directory('${dir.path}/confdir')..createSync();
      expect(() => store.write(asDir.path, 'ram', '4G'), throwsA(anything));
      expect(asDir.listSync(), isEmpty);
    });

    test('a stale tmp from a killed write is reclaimed, not trusted', () {
      // Simulate a process killed mid-write: orphan .quickgui-tmp.
      File('$conf.quickgui-tmp').writeAsStringSync('GARBAGE-PARTIAL');
      store.write(conf, 'ram', '8G');
      expect(File(conf).readAsStringSync(), contains('ram="8G"'));
      expect(File('$conf.quickgui-tmp').existsSync(), isFalse);
    });

    test('empty conf accepts a first key write', () {
      File(conf).writeAsStringSync('');
      store.write(conf, 'ram', '4G');
      expect(File(conf).readAsStringSync(), vmConfContent({'ram': '4G'}));
    });

    test('truncated conf (no trailing newline) is preserved verbatim', () {
      File(conf).writeAsStringSync('ram="4G"'); // no \n at EOF
      store.write(conf, 'cpu_cores', '2');
      final content = File(conf).readAsStringSync();
      expect(content, contains('ram="4G"'));
      expect(content, contains('cpu_cores="2"'));
      expect(content.endsWith('\n'), isTrue);
    });

    test('failed saveRaw keeps the last good content byte-identical', () async {
      final good = vmConfContent({'ram': '4G', 'guest_os': 'linux'});
      await store.saveRaw(conf, good);
      await expectLater(
        store.saveRaw(conf, 'ram="8G"\nthis is not key=value\n'),
        throwsA(isA<VmConfigWriteException>()),
      );
      expect(await store.loadRaw(conf), good);
      // The rejected write must not have rotated a new backup: .bak
      // still holds the pre-first-save content from setUp.
      expect(File('$conf.bak').readAsStringSync(), minimalVmConf());
    });

    test(
      'saveRaw rejects whitespace before = (not a bash assignment)',
      () async {
        // `ram = "8G"` is a simple command to bash (`ram: command not
        // found`), not an assignment — the conf is `source`d, so it
        // must be refused like any other non-key=value line.
        await expectLater(
          store.saveRaw(conf, 'ram = "8G"\n'),
          throwsA(isA<VmConfigWriteException>()),
        );
        await expectLater(
          store.saveRaw(conf, 'ram\t= "8G"\n'),
          throwsA(isA<VmConfigWriteException>()),
        );
        // Whitespace AFTER = stays valid: bash assigns the padded value.
        await store.saveRaw(conf, 'ram= "8G"\n');
        expect(File(conf).readAsStringSync(), contains('ram= "8G"'));
      },
    );

    test('restoreBackup with a missing backup throws and changes nothing', () {
      final content = vmConfContent({'ram': '4G'});
      File(conf).writeAsStringSync(content);
      expect(
        () => VmConfigFileStore.restoreBackup(conf, '${dir.path}/nope.bak'),
        throwsA(anything),
      );
      expect(File(conf).readAsStringSync(), content);
    });
  });
}
