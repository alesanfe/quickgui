import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/app_paths.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/secrets/file_secret_store.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('sec-'));
  tearDown(() => dir.deleteSync(recursive: true));

  SecretStore store({
    ProcessResult Function(String, List<String>)? results,
    Future<Process> Function(String, List<String>)? spawner,
  }) {
    Future<ProcessResult> r(
      String exe,
      List<String> args, {
      String? workingDirectory,
    }) async => results?.call(exe, args) ?? ProcessResult(0, 0, '', '');
    return spawner == null
        ? SecretStore(runner: r)
        : SecretStore(runner: r, spawner: spawner);
  }

  test('available is true when secret-tool is on PATH', () async {
    final s = store(
      results: (exe, args) => ProcessResult(0, exe == 'which' ? 0 : 1, '', ''),
    );
    expect(await s.available(), isTrue);
  });

  test('available is false when secret-tool is missing', () async {
    final s = store(results: (exe, args) => ProcessResult(0, 1, '', ''));
    expect(await s.available(), isFalse);
  });

  test('store pipes the secret through stdin — never argv', () async {
    final sink = File('${dir.path}/captured.txt');
    List<String> seenArgs = [];
    final s = store(
      spawner: (exe, args) {
        seenArgs = args;
        // tee captures what store() writes to the child's stdin.
        return Process.start('tee', [sink.path]);
      },
    );
    expect(await s.store('debian-dev', 'hunter2'), isTrue);
    expect(sink.readAsStringSync(), 'hunter2');
    expect(seenArgs.join(' '), isNot(contains('hunter2')));
    expect(seenArgs, containsAll(['store', 'profile', 'debian-dev']));
  });

  test('lookup returns the stored secret and nulls on miss', () async {
    var s = store(results: (exe, args) => ProcessResult(0, 0, 's3cret', ''));
    expect(await s.lookup('debian-dev'), 's3cret');
    s = store(results: (exe, args) => ProcessResult(0, 1, '', ''));
    expect(await s.lookup('debian-dev'), isNull);
  });

  test(
    'lookup preserves edge whitespace — secret-tool adds no newline',
    () async {
      // Verified against the real binary: `secret-tool lookup` prints
      // the stored bytes verbatim. Trimming would corrupt passwords
      // with leading/trailing whitespace — and the vault fallback
      // preserves them, so the same secret must not depend on which
      // backend answered.
      final s = store(
        results: (exe, args) => ProcessResult(0, 0, ' secret \n', ''),
      );
      expect(await s.lookup('debian-dev'), ' secret \n');
    },
  );

  test(
    'clear swallows failures — locked keyring must not break runs',
    () async {
      final s = store(results: (exe, args) => ProcessResult(0, 42, '', ''));
      await s.clear('debian-dev'); // must not throw
    },
  );

  group('GUEST-06 per-VM SSH entries', () {
    test('sshAttrs keys entries under quickgui-ssh by VM', () {
      expect(SecretStore.sshAttrs('debian-13'), [
        'service',
        'quickgui-ssh',
        'vm',
        'debian-13',
      ]);
    });

    test('askpass script execs a quoted lookup — no secret on disk', () {
      final script = SecretStore.sshAskpassScript("vm's");
      expect(script, startsWith('#!/bin/sh\n'));
      expect(script, contains(r"'vm'\''s'")); // single-quote escaped
      expect(script, isNot(contains("'vm's'"))); // no unquoted break
    });
  });

  group('GUEST-06 encrypted-file fallback (no keyring)', () {
    late String vault;
    setUp(() => vault = '${dir.path}/vault');

    // Runner that reports no keyring but delegates everything else to
    // real host processes (openssl, chmod, which lookups).
    Future<ProcessResult> noKeyring(
      String exe,
      List<String> args, {
      String? workingDirectory,
    }) {
      if (exe == 'which' && args.contains('secret-tool')) {
        return Future.value(ProcessResult(0, 1, '', ''));
      }
      if (exe == 'secret-tool') {
        return Future.value(ProcessResult(0, 1, '', ''));
      }
      return runHost(exe, args, workingDirectory: workingDirectory);
    }

    test('vault round-trip seals and recovers the secret', () async {
      final f = FileSecretStore(vaultDir: vault);
      expect(await f.available(), isTrue);
      expect(
        await f.storeEntry('label', ['service', 't', 'vm', 'a'], 'hunter2'),
        isTrue,
      );
      expect(await f.lookupEntry(['service', 't', 'vm', 'a']), 'hunter2');
      // No plaintext anywhere in the vault.
      for (final f2 in Directory(vault).listSync()) {
        expect(
          latin1.decode(File(f2.path).readAsBytesSync()),
          isNot(contains('hunter2')),
        );
      }
      await f.clearEntry(['service', 't', 'vm', 'a']);
      expect(await f.lookupEntry(['service', 't', 'vm', 'a']), isNull);
    });

    test('key file is 0600 and blobs are keyed by attrs', () async {
      final f = FileSecretStore(vaultDir: vault);
      await f.storeEntry('l', ['service', 't', 'vm', 'a'], 'x');
      await f.storeEntry('l', ['service', 't', 'vm', 'b'], 'y');
      final names = Directory(vault)
          .listSync()
          .map((e) => e.path.split('/').last)
          .toSet();
      // vault.key.enc (machine-id-wrapped) + one blob per attrs set —
      // hosts without a machine-id keep the raw `vault.key` name.
      final keyName = names.contains('vault.key.enc')
          ? 'vault.key.enc'
          : 'vault.key';
      expect(names.length, 3);
      expect(names, contains(keyName));
      // Migration removes the raw key — plaintext and wrapped key
      // material never coexist on disk.
      expect(
        names.contains('vault.key') && names.contains('vault.key.enc'),
        isFalse,
      );
      expect(FileStat.statSync('$vault/$keyName').modeString(), 'rw-------');
    });

    test('no staging residue survives a seal cycle', () async {
      // The openssl `-out` writes are staged into `<target>.quickgui-tmp`
      // siblings and renamed into place — a leftover means either the
      // rename never landed (torn vault risk) or cleanup regressed.
      final f = FileSecretStore(vaultDir: vault);
      await f.storeEntry('l', ['service', 't', 'vm', 'a'], 'x');
      await f.storeEntry('l', ['service', 't', 'vm', 'a'], 'y');
      final residue = Directory(vault)
          .listSync()
          .where((e) => e.path.contains('quickgui-tmp'))
          .toList();
      expect(residue, isEmpty);
      expect(await f.lookupEntry(['service', 't', 'vm', 'a']), 'y');
    });

    test(
      'concurrent first-time stores share one vault.key and round-trip',
      () async {
        // Two stores racing on a fresh vault must not each mint a
        // different vault.key — the loser's blobs would be sealed
        // under a key that no longer exists on disk.
        final f = FileSecretStore(vaultDir: vault);
        const n = 8;
        final results = await Future.wait([
          for (var i = 0; i < n; i++)
            f.storeEntry('label', ['service', 't', 'vm', 'vm$i'], 'pw$i'),
        ]);
        expect(results, everyElement(isTrue));
        for (var i = 0; i < n; i++) {
          expect(await f.lookupEntry(['service', 't', 'vm', 'vm$i']), 'pw$i');
        }
      },
    );

    test(
      'composite falls back to the vault when the keyring is down',
      () async {
        final s = SecretStore(runner: noKeyring, vaultDir: vault);
        expect(await s.available(), isTrue);
        expect(await s.backend(), SecretBackend.file);
        expect(
          await s.storeEntry('label', SecretStore.sshAttrs('vm1'), 'pw'),
          isTrue,
        );
        expect(await s.lookupEntry(SecretStore.sshAttrs('vm1')), 'pw');
        await s.clearEntry(SecretStore.sshAttrs('vm1'));
        expect(await s.lookupEntry(SecretStore.sshAttrs('vm1')), isNull);
      },
    );

    test('QUICKGUI_PROFILE redirects the vault under profiles/', () {
      // PLAT-06: the profile env var moves the default vault dir —
      // secrets land in profiles/<name>/secrets, not the shared root.
      expect(
        appDataDir(
          env: {
            'XDG_DATA_HOME': '/xdg',
            'HOME': '/home/u',
            'QUICKGUI_PROFILE': 'work',
          },
        ),
        '/xdg/quickgui/profiles/work',
      );
      expect(
        appDataDir(env: {'XDG_DATA_HOME': '/xdg', 'HOME': '/home/u'}),
        '/xdg/quickgui',
      );
      // Traversal/hostile names fall back to the default root.
      expect(
        appDataDir(
          env: {
            'XDG_DATA_HOME': '/xdg',
            'HOME': '/home/u',
            'QUICKGUI_PROFILE': '../escape',
          },
        ),
        '/xdg/quickgui',
      );
    });

    test(
      'no machine-id still wraps the key via host-identity cascade',
      () async {
        // dmi/mac/host tiers cover hosts without machine-id — raw
        // vault.key must not appear unless NO identity exists.
        final f = FileSecretStore(vaultDir: vault, machineId: () => null);
        expect(
          await f.storeEntry('l', ['service', 't', 'vm', 'a'], 'x'),
          isTrue,
        );
        if (Directory('/sys/class/net').existsSync() ||
            File('/sys/class/dmi/id/product_uuid').existsSync()) {
          expect(File('$vault/vault.key').existsSync(), isFalse);
        }
        expect(await f.lookupEntry(['service', 't', 'vm', 'a']), 'x');
      },
    );

    test('cfg tier keeps the wrap secret in a different XDG root', () async {
      final cfg = '${dir.path}/cfg';
      final f = FileSecretStore(
        vaultDir: vault,
        cfgDir: cfg,
        machineId: () => null,
      );
      expect(await f.storeEntry('l', ['service', 't', 'vm', 'a'], 'x'), isTrue);
      final wrap = File('$cfg/vault-wrap');
      expect(wrap.existsSync(), isTrue);
      expect(FileStat.statSync(wrap.path).modeString(), 'rw-------');
      expect(await f.lookupEntry(['service', 't', 'vm', 'a']), 'x');
    });

    test('askpass script decrypts via openssl on keyring-less hosts', () async {
      final s = SecretStore(runner: noKeyring, vaultDir: vault);
      final script = await s.sshAskpassScriptFor('vm1');
      expect(script, startsWith('#!/bin/sh\n'));
      expect(script, contains('openssl enc -d'));
      expect(script, contains(vault));
    });
  });

  // A child that closes its stdin before reading turns
  // proc.stdin.write into a synchronous SocketException (EPIPE) —
  // reproduced reliably with `exec 0<&-` plus a settle delay.
  Future<Process> deadStdinSpawner(String exe, List<String> args) async {
    final p = await Process.start('sh', const ['-c', 'exec 0<&-; sleep 1']);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return p;
  }

  test('store falls back to the vault when the child closes stdin', () async {
    final s = SecretStore(
      runner: (exe, args, {workingDirectory}) async =>
          ProcessResult(0, 0, '', ''),
      spawner: deadStdinSpawner,
      fallback: FileSecretStore(
        runner: (exe, args, {workingDirectory}) async =>
            ProcessResult(0, 0, '', ''),
        vaultDir: dir.path,
        home: dir.path,
      ),
    );
    expect(await s.store('debian-dev', 'hunter2'), isTrue);
  });

  test('file vault returns false when the child closes stdin', () async {
    final f = FileSecretStore(
      runner: (exe, args, {workingDirectory}) async =>
          ProcessResult(0, 0, '', ''),
      spawner: deadStdinSpawner,
      vaultDir: dir.path,
      home: dir.path,
    );
    expect(await f.storeEntry('l', const ['a=b'], 'hunter2'), isFalse);
  });
}
