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
    // Realistic probe: the registry reports what is actually occupied.
    backend.occupiedPorts = {22222, 5930};
    final result = await reassignVmPorts(store, backend, confPath, const [
      StartPortConflict(port: 22222, service: 'ssh'),
      StartPortConflict(port: 5930, service: 'spice'),
    ]);
    expect(result.applied, hasLength(2));
    expect(store.read(confPath, 'ssh_port'), isNot('22222'));
    expect(store.read(confPath, 'spice_port'), isNot('5930'));
  });

  test('two conflicting forwards never reassign onto the same port', () async {
    // Regression: the probe reports what is bound NOW — a port this
    // run just reassigned is invisible to it, so without exclusion
    // both forwards landed on the same free port and the written conf
    // was worse than the one being fixed.
    File(confPath).writeAsStringSync(
      'guest_os="linux"\nport_forwards=("8000:22" "8001:80")\n',
    );
    backend.occupiedPorts = {8000, 8001};
    final result = await reassignVmPorts(store, backend, confPath, const [
      StartPortConflict(port: 8000, service: 'forward'),
      StartPortConflict(port: 8001, service: 'forward'),
    ]);
    expect(result.applied, hasLength(2));
    final assigned = result.applied.map((r) => r.newPort).toList();
    expect(assigned.toSet(), hasLength(2), reason: 'ports must differ');
    final rewritten = store.read(confPath, 'port_forwards')!;
    final hostPorts = RegExp(r'(\d+):\d+')
        .allMatches(rewritten)
        .map((m) => m.group(1))
        .toList();
    expect(hostPorts.toSet(), hasLength(2));
  });

  test('a forward never steals the machine own healthy ssh port', () async {
    // The probe sees ssh 22220 as free because the VM is stopped —
    // reassigning a conflicted forward onto it would create the very
    // conflict the gate exists to prevent.
    File(confPath).writeAsStringSync(
      'guest_os="linux"\nssh_port="22220"\nport_forwards=("22219:80")\n',
    );
    backend.occupiedPorts = {22219};
    final result = await reassignVmPorts(store, backend, confPath, const [
      StartPortConflict(port: 22219, service: 'forward'),
    ]);
    expect(result.applied, hasLength(1));
    expect(result.applied.single.newPort, isNot(22220));
    expect(store.read(confPath, 'port_forwards'), isNot(contains('22220:')));
  });

  test('a conflicted ssh port is never re-picked for another key', () async {
    // Socket-occupied but unreserved: the registry probe can return
    // the very port that is conflicted — the taken set must exclude
    // it from sibling reassignments too.
    File(confPath).writeAsStringSync(
      'guest_os="linux"\nssh_port="22220"\nport_forwards=("22220:80" "22222:22")\n',
    );
    backend.occupiedPorts = {22220};
    final result = await reassignVmPorts(store, backend, confPath, const [
      StartPortConflict(port: 22220, service: 'forward'),
    ]);
    expect(result.applied.single.newPort, isNot(22220));
  });
}
