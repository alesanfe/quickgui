import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/machines/presentation/details/vm_console_page.dart';

/// `vncEndpointFor` resolves the live RFB endpoint for the console's
/// VNC path. quickemu publishes `vnc,<port>,<host>` inside
/// `<confdir>/<vm>/<vm>.ports` (vmDir anchors runtime state in the VM
/// directory) — the conf's `vnc_listen` is only the fallback guess.
void main() {
  late Directory dir;
  late String confPath;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qg-vnc-');
    Directory(p.join(dir.path, 'vm1')).createSync();
    confPath = p.join(dir.path, 'vm1.conf');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('the published .ports inside the VM dir wins over the conf', () {
    File(p.join(dir.path, 'vm1', 'vm1.ports'))
        .writeAsStringSync('vnc,15900,10.0.0.5\n');
    File(confPath)
        .writeAsStringSync('display="vnc"\nvnc_listen="127.0.0.1:2"\n');
    // .ports is the endpoint QEMU actually bound — the conf guess
    // (5900+display = 5902 on 127.0.0.1) must not override it.
    expect(vncEndpointFor(confPath, 'vm1'), ('10.0.0.5', 15900));
  });

  test('display="spice+vnc" resolves the published VNC endpoint', () {
    // quickemu-launch emits -vnc for spice+vnc too (display.go) and
    // records the endpoint — the conf fallback must accept it or the
    // console never uses the live stream for that display mode.
    File(p.join(dir.path, 'vm1', 'vm1.ports'))
        .writeAsStringSync('vnc,5900,127.0.0.1\n');
    File(confPath).writeAsStringSync('display="spice+vnc"\n');
    expect(vncEndpointFor(confPath, 'vm1'), ('127.0.0.1', 5900));
  });

  test('an unreadable .ports degrades to the conf fallback', () {
    final ports = File(p.join(dir.path, 'vm1', 'vm1.ports'))
      ..writeAsStringSync('vnc,5900,127.0.0.1\n');
    Process.runSync('chmod', ['000', ports.path]);
    File(confPath)
        .writeAsStringSync('display="vnc"\nvnc_listen="127.0.0.1:3"\n');
    expect(vncEndpointFor(confPath, 'vm1'), ('127.0.0.1', 5903));
  });
}
