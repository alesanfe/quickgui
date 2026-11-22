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
    var s = store(results: (exe, args) => ProcessResult(0, 0, 's3cret\n', ''));
    expect(await s.lookup('debian-dev'), 's3cret');
    s = store(results: (exe, args) => ProcessResult(0, 1, '', ''));
    expect(await s.lookup('debian-dev'), isNull);
  });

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
      // vault.key + one blob per distinct attrs set.
      expect(names.length, 3);
      expect(names, contains('vault.key'));
      expect(FileStat.statSync('$vault/vault.key').modeString(), 'rw-------');
    });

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

    test('askpass script decrypts via openssl on keyring-less hosts', () async {
      final s = SecretStore(runner: noKeyring, vaultDir: vault);
      final script = await s.sshAskpassScriptFor('vm1');
      expect(script, startsWith('#!/bin/sh\n'));
      expect(script, contains('openssl enc -d'));
      expect(script, contains(vault));
    });
  });
}
