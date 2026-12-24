import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

void main() {
  const store = VmConfigFileStore();
  late Directory directory;
  late String path;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('quickgui-config-');
    path = '${directory.path}/machine with spaces.conf';
  });
  tearDown(() => directory.deleteSync(recursive: true));

  test('missing configuration has no value or raw content', () async {
    expect(store.read(path, 'ram'), isNull);
    expect(await store.loadRaw(path), isEmpty);
  });

  for (final value in [
    '4G',
    '',
    'a b',
    'máquina',
    r'$(touch injected)',
    r'C:\VMs\disk',
  ]) {
    test('write and read round trip preserves literal value $value', () {
      store.write(path, 'ram', value);
      expect(store.read(path, 'ram'), value);
      expect(File('${directory.path}/injected').existsSync(), isFalse);
    });
  }

  test('updating one key preserves unrelated settings and comments', () {
    File(
      path,
    ).writeAsStringSync('# existing configuration\nram="2G"\ncpu_cores="2"\n');
    store.write(path, 'ram', '8G');
    expect(
      File(path).readAsStringSync(),
      '# existing configuration\nram="8G"\ncpu_cores="2"\n',
    );
    expect(store.read(path, 'cpu_cores'), '2');
  });

  test('new keys append once and repeated writes are idempotent', () {
    store.write(path, 'ram', '4G');
    store.write(path, 'cpu_cores', '2');
    final original = File(path).readAsStringSync();
    store.write(path, 'cpu_cores', '2');
    expect(File(path).readAsStringSync(), original);
  });

  // Conf semantics are last-wins (the file is `source`d by bash, and
  // ConfDocument.toMap documents the same rule): write() must rewrite
  // the LAST occurrence — the effective line — or the new value is
  // silently shadowed by the surviving duplicate. Earlier duplicates
  // stay as shadowed lines, matching ConfDocument.applyEdits.
  test('write replaces the last of duplicated keys', () {
    File(path).writeAsStringSync('ram="1G"\nram="2G"\n');
    store.write(path, 'ram', '8G');
    expect(File(path).readAsStringSync(), 'ram="1G"\nram="8G"\n');
    expect(store.read(path, 'ram'), '8G');
  });

  test('read ignores comments, unquoted values and unrelated keys', () {
    File(path).writeAsStringSync('#ram="1G"\nram=2G\ncpu_cores="2"\n');
    expect(store.read(path, 'ram'), isNull);
    expect(store.read(path, 'cpu_cores'), '2');
  });

  group('readKeys', () {
    test('returns every requested key in one pass', () {
      File(path).writeAsStringSync('ram="4G"\ncpu_cores="2"\nboot="efi"\n');
      expect(store.readKeys(path, ['ram', 'cpu_cores', 'boot', 'iso']), {
        'ram': '4G',
        'cpu_cores': '2',
        'boot': 'efi',
        'iso': null,
      });
    });

    test('honours the last occurrence like read()', () {
      File(path).writeAsStringSync('ram="1G"\nram="2G"\n');
      expect(store.readKeys(path, ['ram']), {'ram': '2G'});
    });

    test('missing file maps every key to null', () {
      expect(store.readKeys(path, ['ram', 'cpu_cores']), {
        'ram': null,
        'cpu_cores': null,
      });
    });

    test('empty key set costs no file access', () {
      expect(store.readKeys(path, const []), isEmpty);
    });

    test('array keys surface as the raw parenthesised payload', () {
      // QGUI-P1-044 — the start gate needs `port_forwards`, which the
      // settings editor writes in array form. readKeys could never
      // return these before, so capturing them raw is purely additive;
      // callers parse the payload with parseVmArray.
      File(path)
          .writeAsStringSync('port_forwards=("8080:80" "9090:90")\nram="4G"\n');
      expect(store.readKeys(path, ['port_forwards', 'ram']), {
        'port_forwards': '("8080:80" "9090:90")',
        'ram': '4G',
      });
    });

    test('an empty array still surfaces as a payload', () {
      File(path).writeAsStringSync('port_forwards=()\n');
      expect(store.readKeys(path, ['port_forwards']), {'port_forwards': '()'});
    });

    test('scalar keys are unaffected by the array capture', () {
      File(path).writeAsStringSync('ssh_port="2222"\n');
      expect(store.readKeys(path, ['ssh_port']), {'ssh_port': '2222'});
    });
  });

  test('read returns the last-wins value of a duplicated key', () {
    File(path).writeAsStringSync('ram="1G"\nram="2G"\n');
    expect(store.read(path, 'ram'), '2G');
  });

  group('writeAll', () {
    test('rewrites the last occurrence of duplicated keys', () {
      File(path).writeAsStringSync('ram="1G"\nother="x"\nram="2G"\n');
      store.writeAll(path, {'ram': '8G'});
      expect(File(path).readAsStringSync(), 'ram="1G"\nother="x"\nram="8G"\n');
      expect(store.read(path, 'ram'), '8G');
    });

    test('appends keys absent from the file', () {
      File(path).writeAsStringSync('other="x"\n');
      store.writeAll(path, {'ram': '4G', 'cpu_cores': '2'});
      expect(store.read(path, 'ram'), '4G');
      expect(store.read(path, 'cpu_cores'), '2');
      expect(store.read(path, 'other'), 'x');
    });
  });

  test('raw save and load preserve Unicode and line endings', () async {
    const content = '# configuración\r\nram="4G"\r\n';
    await store.saveRaw(path, content);
    expect(await store.loadRaw(path), content);
  });

  test('raw save replaces old content', () async {
    await store.saveRaw(path, 'cpu="1"');
    await store.saveRaw(path, 'cpu="2"');
    expect(await store.loadRaw(path), 'cpu="2"');
  });

  test(
    'save surfaces a missing parent rather than silently succeeding',
    () async {
      await expectLater(
        store.saveRaw('${directory.path}/absent/vm.conf', 'ram="4G"'),
        throwsA(isA<FileSystemException>()),
      );
    },
  );
  group('backups', () {
    test('listBackups returns rotated backups newest first', () async {
      await store.saveRaw(path, 'cpu="1"');
      await store.saveRaw(path, 'cpu="2"');
      await store.saveRaw(path, 'cpu="3"');
      final backups = VmConfigFileStore.listBackups(path);
      expect(backups, isNotEmpty);
      expect(backups.first.readAsStringSync(), 'cpu="2"');
    });

    test(
      'restoreBackup restores content and keeps current as backup',
      () async {
        await store.saveRaw(path, 'cpu="1"');
        await store.saveRaw(path, 'cpu="2"');
        final backup = VmConfigFileStore.listBackups(path).first;
        VmConfigFileStore.restoreBackup(path, backup.path);
        expect(await store.loadRaw(path), 'cpu="1"');
        // The restore itself backed up 'v2' first — undoable.
        final after = VmConfigFileStore.listBackups(path);
        expect(after.first.readAsStringSync(), 'cpu="2"');
      },
    );

    // Confs are bash-sourced and may legitimately hold non-UTF-8 bytes
    // (latin-1 comments) — the store reads them lossily everywhere, so
    // a byte-exact backup must restore without a UTF-8 round-trip.
    test('restoreBackup preserves non-UTF-8 bytes', () async {
      final bytes = <int>[
        for (final c in 'key="v" # caf'.codeUnits) c,
        0xE9, // latin-1 é — invalid UTF-8 on its own
      ];
      File('$path.bak').writeAsBytesSync(bytes);
      File(path).writeAsStringSync('other="x"\n');
      VmConfigFileStore.restoreBackup(path, '$path.bak');
      expect(File(path).readAsBytesSync(), bytes);
    });
  });

  // baseDir resolves RELATIVE confPaths — every mutator must apply it
  // to the write itself, not only to the read/lock. A raw relative
  // path reaching unawaitedWrite lands in the process cwd instead of
  // the VM working directory: the read side sees the real conf while
  // the write silently diverges (and litters *.conf/*.bak there).
  group('baseDir resolution', () {
    late Directory base;
    late VmConfigFileStore based;

    setUp(() {
      base = Directory.systemTemp.createTempSync('quickgui-basedir-');
      based = VmConfigFileStore(baseDir: () => base.path);
    });
    tearDown(() => base.deleteSync(recursive: true));

    // The stray file would land in the test process cwd — delete it
    // whether the assertion fails or not so a red run stays clean.
    void expectNoCwdFile(String name) {
      addTearDown(() {
        for (final suffix in ['', '.bak', '.bak.1', '.bak.2', '.lock']) {
          final f = File('$name$suffix');
          if (f.existsSync()) f.deleteSync();
        }
      });
      expect(File(name).existsSync(), isFalse, reason: 'cwd polluted');
    }

    test('write with a relative confPath lands under baseDir', () {
      const name = 'quickgui-basedir-write.conf';
      based.write(name, 'ram', '8G');
      expect(
        File('${base.path}/$name').readAsStringSync(),
        contains('ram="8G"'),
      );
      expectNoCwdFile(name);
    });

    test('writeAll with a relative confPath lands under baseDir', () {
      const name = 'quickgui-basedir-writeall.conf';
      File('${base.path}/$name').writeAsStringSync('other="x"\n');
      based.writeAll(name, {'ram': '4G'});
      expect(store.read('${base.path}/$name', 'ram'), '4G');
      expectNoCwdFile(name);
    });

    test('delete with a relative confPath lands under baseDir', () {
      const name = 'quickgui-basedir-delete.conf';
      File('${base.path}/$name').writeAsStringSync('ram="4G"\nother="x"\n');
      based.delete(name, 'ram');
      expect(based.read('${base.path}/$name', 'ram'), isNull);
      expect(based.read('${base.path}/$name', 'other'), 'x');
      expectNoCwdFile(name);
    });
  });

  // A migrated VM exposes `<name>.toml` to backend callers while the
  // `.conf` sibling stays the edit surface — migration never deletes
  // it. The store only understands `key="value"` syntax, so a `.toml`
  // path fed to it reads null (spaced `key = "v"` never matches),
  // appends a duplicate key on write (invalid TOML — the backend can
  // no longer parse the VM config) and no-ops on delete. Every store
  // op must target the `.conf` sibling instead.
  group('toml sibling normalization', () {
    late Directory dir;
    late String conf;
    late String toml;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('quickgui-toml-');
      conf = '${dir.path}/vm.conf';
      toml = '${dir.path}/vm.toml';
      File(conf).writeAsStringSync('guest_os="linux"\nnotes="old"\n');
      File(toml).writeAsStringSync(
        'guest_os = "linux"\nnotes = "old"\nformatVersion = 1\n',
      );
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('read on a .toml path returns the .conf value', () {
      expect(store.read(toml, 'notes'), 'old');
      expect(store.read(toml, 'guest_os'), 'linux');
    });

    test('write on a .toml path updates .conf, .toml untouched', () {
      store.write(toml, 'notes', 'new');
      expect(File(conf).readAsStringSync(), contains('notes="new"'));
      expect(
        File(toml).readAsStringSync(),
        'guest_os = "linux"\nnotes = "old"\nformatVersion = 1\n',
      );
    });

    test('delete on a .toml path removes the key from .conf', () {
      store.delete(toml, 'notes');
      expect(store.read(conf, 'notes'), isNull);
      expect(store.read(conf, 'guest_os'), 'linux');
    });

    test('loadRaw/saveRaw on a .toml path round-trips the .conf', () async {
      expect(await store.loadRaw(toml), contains('notes="old"'));
      await store.saveRaw(toml, 'guest_os="linux"\nnotes="new"\n');
      expect(File(conf).readAsStringSync(), 'guest_os="linux"\nnotes="new"\n');
    });

    test('fingerprint on a .toml path tracks the .conf', () {
      final before = VmConfigFileStore.fingerprint(toml);
      store.write(conf, 'notes', 'changed');
      expect(VmConfigFileStore.fingerprint(toml), isNot(before));
    });
  });
}
