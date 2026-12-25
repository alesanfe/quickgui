import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/application/reassign_vm_ports.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

import '../../../support/fakes/fake_virtualization_backend.dart';

void main() {
  late Directory dir;
  late VmConfigFileStore store;
  late FakeVirtualizationBackend backend;
  late String confPath;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qg-reassign-');
    // Absolute conf paths pass through — no baseDir needed.
    store = const VmConfigFileStore();
    backend = FakeVirtualizationBackend();
    confPath = '${dir.path}/vm.conf';
    File(confPath).writeAsStringSync(
      'guest_os="linux"\nssh_port="22222"\nspice_port="5930"\n',
    );
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('ssh conflicts reassign inside the launcher ssh range', () async {
    backend.nextFreePort = 22245;
    final result = await reassignVmPorts(store, backend, confPath, const [
      StartPortConflict(port: 22222, service: 'ssh'),
    ]);
    expect(result.applied, hasLength(1));
    expect(result.applied.single.newPort, 22245);
    expect(backend.findFreePortCalls, [(22220, 22319)]);
    expect(store.read(confPath, 'ssh_port'), '22245');
  });

  test('spice conflicts reassign inside the launcher spice range', () async {
    backend.nextFreePort = 5934;
    final result = await reassignVmPorts(store, backend, confPath, const [
      StartPortConflict(port: 5930, service: 'spice'),
    ]);
    expect(backend.findFreePortCalls, [(5930, 5939)]);
    expect(store.read(confPath, 'spice_port'), '5934');
    expect(result.unresolved, isEmpty);
  });

  test('an exhausted range reports unresolved and writes nothing', () async {
    backend.nextFreePort = null;
    final result = await reassignVmPorts(store, backend, confPath, const [
      StartPortConflict(port: 22222, service: 'ssh'),
    ]);
    expect(result.applied, isEmpty);
    expect(result.unresolved, ['ssh 22222']);
    expect(store.read(confPath, 'ssh_port'), '22222');
  });

  test('forward conflicts rewrite only the host side of the rule', () async {
    File(confPath).writeAsStringSync(
      'guest_os="linux"\nport_forwards=("8080:80" "4443:443")\n',
    );
    backend.nextFreePort = 8081;
    final result = await reassignVmPorts(store, backend, confPath, const [
      StartPortConflict(port: 8080, service: 'forward'),
    ]);
    expect(result.applied.single.newPort, 8081);
    final rewritten = store.read(confPath, 'port_forwards');
    expect(rewritten, contains('8081:80'));
    // The untroubled rule survives untouched.
    expect(rewritten, contains('4443:443'));
  });

  test('multiple conflicts across keys all resolve in one pass', () async {
    // The backend returns the same probe result per call here — the
    // queue shape of the interaction is what this test pins.
    backend.nextFreePort = 22299;
    final result = await reassignVmPorts(store, backend, confPath, const [
      StartPortConflict(port: 22222, service: 'ssh'),
      StartPortConflict(port: 5930, service: 'spice'),
    ]);
    expect(result.applied, hasLength(2));
    expect(store.read(confPath, 'ssh_port'), isNot('22222'));
    expect(store.read(confPath, 'spice_port'), isNot('5930'));
  });
}
