// QG-006 — ProcessFingerprint: identity survives in /proc across a
// process's life, dies with it, and cannot be faked by a recycled pid.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/process/process_fingerprint.dart';

void main() {
  // The fingerprint is a /proc concept — there is no signal to test
  // elsewhere, and read() returns null there by contract.
  final linux = Platform.isLinux;

  Future<Process> spawn() => Process.start('sleep', ['30']);

  group('ProcessFingerprint.read', () {
    test(
      'captures pid, startTime, exe and cpuJiffies of a live process',
      () async {
        if (!linux) return;
        final p = await spawn();
        addTearDown(p.kill);
        final fp = ProcessFingerprint.read(p.pid);
        expect(fp, isNotNull);
        expect(fp!.pid, p.pid);
        expect(fp.startTime, greaterThan(0));
        expect(fp.exe, 'sleep');
        expect(fp.cpuJiffies, greaterThanOrEqualTo(0));
      },
    );

    test('returns null for invalid and dead pids', () async {
      if (!linux) return;
      expect(ProcessFingerprint.read(0), isNull);
      expect(ProcessFingerprint.read(-5), isNull);
      final p = await spawn();
      p.kill();
      await p.exitCode;
      // Poll until /proc releases the entry (zombie teardown is async).
      for (var i = 0; i < 50 && ProcessFingerprint.read(p.pid) != null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(ProcessFingerprint.read(p.pid), isNull);
    });
  });

  group('identity', () {
    test('two reads of one process are identical, stillValid holds', () async {
      if (!linux) return;
      final p = await spawn();
      addTearDown(p.kill);
      final a = ProcessFingerprint.read(p.pid)!;
      final b = ProcessFingerprint.read(p.pid)!;
      expect(a.sameIdentityAs(b), isTrue);
      expect(a.stillValid, isTrue);
    });

    test('a re-incarnation of the same command is not identical', () async {
      if (!linux) return;
      final p1 = await spawn();
      final f1 = ProcessFingerprint.read(p1.pid)!;
      p1.kill();
      await p1.exitCode;
      final p2 = await spawn();
      addTearDown(p2.kill);
      final f2 = ProcessFingerprint.read(p2.pid)!;
      // Different pid alone already breaks identity; startTime differs
      // too unless the kernel recycled the pid inside one tick.
      expect(f1.sameIdentityAs(f2), isFalse);
    });

    test('synthetic fingerprints discriminate every field', () {
      const base = ProcessFingerprint(
        pid: 100,
        startTime: 50,
        exe: 'qemu-system-x86_64',
        cpuJiffies: 7,
      );
      expect(
        base.sameIdentityAs(
          const ProcessFingerprint(
            pid: 100,
            startTime: 50,
            exe: 'qemu-system-x86_64',
            cpuJiffies: 9999, // jiffies move — identity does not
          ),
        ),
        isTrue,
      );
      expect(
        base.sameIdentityAs(
          const ProcessFingerprint(
            pid: 100,
            startTime: 51, // recycled pid: new birth time
            exe: 'qemu-system-x86_64',
            cpuJiffies: 7,
          ),
        ),
        isFalse,
      );
      expect(
        base.sameIdentityAs(
          const ProcessFingerprint(
            pid: 100,
            startTime: 50,
            exe: 'firefox', // recycled pid: foreign process
            cpuJiffies: 7,
          ),
        ),
        isFalse,
      );
    });
  });
}
