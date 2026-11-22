// QGU-039 — the test doubles themselves must be verifiable: each fake
// has to respond exactly as configured, record what it was asked, and
// fail loudly on unconfigured interactions instead of inventing
// success. If a fake drifts permissive, these tests go red.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/errors/app_failure.dart';

import 'fake_host_probe.dart';
import 'fake_preferences_repository.dart';
import 'fake_process.dart';
import 'fake_process_runner.dart';
import 'fake_virtualization_backend.dart';

void main() {
  group('FakeProcessRunner', () {
    test('returns the configured result and records the call', () async {
      final r = FakeProcessRunner();
      r.results['quickemu'] = ProcessResult(0, 0, 'out', 'err');
      final res = await r.run(
        'quickemu',
        ['--list'],
        workingDirectory: '/wd',
        environment: const {'A': 'b'},
      );
      expect(res.stdout, 'out');
      expect(r.calls, [
        ['quickemu', '--list'],
      ]);
      expect(r.workingDirs, ['/wd']);
      expect(r.environments.single, {'A': 'b'});
    });

    test('unconfigured executable fails explicitly, never succeeds', () {
      final r = FakeProcessRunner();
      expect(
        () => r.run('mystery-tool', []),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('mystery-tool'),
          ),
        ),
      );
    });
  });

  group('FakeProcess', () {
    test('emit reaches listeners, finish completes exit code', () async {
      final p = FakeProcess();
      final chunks = <String>[];
      final sub = p.stdout.transform(utf8.decoder).listen(chunks.add);
      p.emitOut('hello');
      p.emitErr('warn');
      p.finish(0);
      await sub.cancel();
      expect(chunks, ['hello']);
      expect(await p.exitCode, 0);
    });

    test('kill marks killed and completes -9', () async {
      final p = FakeProcess();
      expect(p.kill(), isTrue);
      expect(p.killed, isTrue);
      expect(await p.exitCode, -9);
    });

    test('finish is idempotent — second call does not throw', () async {
      final p = FakeProcess();
      p.finish(0);
      p.finish(1); // must not complete the completer twice
      expect(await p.exitCode, 0);
    });
  });

  group('FakeVirtualizationBackend', () {
    test('runVmJson throws when no envelope is configured', () {
      final b = FakeVirtualizationBackend();
      expect(
        () => b.runVmJson('vm-status', ['x.conf']),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.kind,
            'kind',
            AppFailureKind.backendContract,
          ),
        ),
      );
    });

    test('jsonErrors wins over jsonResponses; "*" fails everything', () async {
      final b = FakeVirtualizationBackend();
      b.jsonErrors['vm-list'] = const AppFailure(
        AppFailureKind.backendContract,
        'X',
        'nope',
      );
      b.jsonResponses['vm-list'] = <String, dynamic>{'vms': <dynamic>[]};
      b.jsonResponses['vm-status'] = <String, dynamic>{'state': 'stopped'};
      b.jsonErrors['*'] = const AppFailure(
        AppFailureKind.virtualizationUnavailable,
        'Y',
        'down',
      );

      // '*' applies to every command — vm-list sees the chaos error.
      await expectLater(b.runVmJson('vm-list', []), throwsA(isA<AppFailure>()));
      await expectLater(
        b.runVmJson('vm-status', ['x']),
        throwsA(isA<AppFailure>()),
      );
    });

    test('configured envelope returns VmJsonReply and records calls', () async {
      final b = FakeVirtualizationBackend();
      b.jsonResponses['vm-status'] = {'state': 'running'};
      final reply = await b.runVmJson('vm-status', ['x.conf']);
      expect(reply.data['state'], 'running');
      expect(b.jsonCalls, [
        ['vm-status', 'x.conf'],
      ]);
      expect(b.actionCalls, [
        ['x.conf'],
      ]);
    });

    test('inspectVirtualMachine defaults unknown VMs to stopped', () async {
      final b = FakeVirtualizationBackend();
      final insp = await b.inspectVirtualMachine('ghost');
      expect(insp.state, 'stopped');
      b.states = {
        'real': {'name': 'real', 'state': 'running'},
      };
      expect((await b.inspectVirtualMachine('real')).state, 'running');
    });
  });

  group('FakeHostProbe', () {
    test('reflects configured fields verbatim', () async {
      final h = FakeHostProbe()
        ..tools = {'quickemu'}
        ..kvm = false
        ..memoryBytes = 2048
        ..cpuCores = 2;
      expect(await h.hasTool('quickemu'), isTrue);
      expect(await h.hasTool('qemu-img'), isFalse);
      expect(await h.hasKvm(), isFalse);
      expect((await h.hostResources()).ramBytes, 2048);
      expect((await h.hostResources()).cpuCount, 2);
      expect(h.homeDirectory, '/home/tester');
    });
  });

  group('FakePreferencesRepository', () {
    test('get/set round-trip; getAs enforces the declared type', () async {
      final p = FakePreferencesRepository();
      await p.set('k', 'v');
      expect(await p.get('k'), 'v');
      expect(await p.getAs<String>('k'), 'v');
      expect(await p.get('missing'), isNull);
      await p.set('n', 42);
      expect(() => p.getAs<String>('n'), throwsA(isA<TypeError>()));
    });
  });
}
