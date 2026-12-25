import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/app/shell/app_shell.dart';

import '../../support/fakes/fake_host_probe.dart';

void main() {
  late Directory root;
  late Directory primary;
  late Directory extra;
  late FakeHostProbe probe;

  setUp(() {
    root = Directory.systemTemp.createTempSync('qg-runningvms-');
    primary = Directory(p.join(root.path, 'primary'))..createSync();
    extra = Directory(p.join(root.path, 'extra'))..createSync();
    probe = FakeHostProbe()..alivePids = {111, 222};
  });

  tearDown(() => root.deleteSync(recursive: true));

  void vmEntry(Directory pool, String name, int pid) {
    final dir = Directory(p.join(pool.path, name))..createSync();
    File(p.join(dir.path, '$name.pid')).writeAsStringSync('$pid');
    File(p.join(pool.path, '$name.conf')).writeAsStringSync('name="$name"\n');
  }

  test(
    'running VMs are found across every pool, not just the primary',
    () async {
      vmEntry(primary, 'vm-main', 111);
      vmEntry(extra, 'vm-extra', 222);

      final confs = await runningVmConfs([primary.path, extra.path], probe);
      expect(
        confs,
        containsAll([
          p.join(primary.path, 'vm-main.conf'),
          p.join(extra.path, 'vm-extra.conf'),
        ]),
      );
    },
  );

  test('a recycled pid running a foreign process is not the VM', () async {
    // Regression: pid reuse on a busy desktop — the crashed VM's pid
    // now belongs to a browser — must not count the machine as
    // running, or the close-protection flow defends a phantom.
    vmEntry(primary, 'vm-main', 111);
    probe.foreignPids = {111};

    expect(await runningVmConfs([primary.path], probe), isEmpty);
  });

  test('dead pids and conf-less dirs are skipped', () async {
    vmEntry(primary, 'vm-main', 999); // not in alivePids
    final orphan = Directory(p.join(primary.path, 'vm-orphan'))..createSync();
    File(p.join(orphan.path, 'vm-orphan.pid')).writeAsStringSync('111');

    expect(await runningVmConfs([primary.path], probe), isEmpty);
  });

  test('a pool deleted after resolution is skipped, not fatal', () async {
    // onWindowClose scans pools resolved earlier — a library dir the
    // user removed mid-session must not throw out of the close
    // handler (that would leave the window unable to quit).
    final gone = p.join(root.path, 'gone');
    expect(await runningVmConfs([gone], probe), isEmpty);
  });
}
