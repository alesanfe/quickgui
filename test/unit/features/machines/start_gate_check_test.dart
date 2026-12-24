// QGUI-P0-021: StartGateCheck gathers the same facts the manager
// scan owns — running count and guest ram from the backend inventory,
// host memory from the probe — with the same fail-open degradation
// when a fact cannot be gathered.
import 'package:quickgui/features/machines/application/start_gate_check.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';
import 'package:test/test.dart';

import '../../../support/fakes/fake_host_probe.dart';
import '../../../support/fakes/fake_virtualization_backend.dart';

void main() {
  late FakeVirtualizationBackend backend;
  late FakeHostProbe probe;

  setUp(() {
    backend = FakeVirtualizationBackend();
    probe = FakeHostProbe();
  });

  Map<String, dynamic> inventory(List<(String, String, String?)> rows) => {
    for (final (name, state, ram) in rows)
      name: {'vm': name, 'state': state, 'ram': ?ram},
  };

  test('allows when nothing runs and memory is plentiful', () async {
    backend.inventoryResult = VmInventory(
      inventory([('linux-test', 'stopped', '4G')]),
    );
    final decision = await StartGateCheck(
      backend,
      probe,
    ).evaluate('linux-test', maxRunning: 4, reserveMb: 2048);
    expect(decision.allowed, isTrue);
  });

  test(
    'blocks at the cap counting running entries from the inventory',
    () async {
      backend.inventoryResult = VmInventory(
        inventory([
          ('a', 'running', null),
          ('b', 'running', null),
          ('linux-test', 'stopped', '4G'),
        ]),
      );
      final decision = await StartGateCheck(
        backend,
        probe,
      ).evaluate('linux-test', maxRunning: 2, reserveMb: 2048);
      expect(decision.allowed, isFalse);
      expect(decision.reason, StartBlockReason.cap);
    },
  );

  test('blocks when the guest cannot fit with the reserve', () async {
    probe.availableMemoryBytes = 3 * 1024 * 1024 * 1024;
    backend.inventoryResult = VmInventory(
      inventory([('linux-test', 'stopped', '4G')]),
    );
    final decision = await StartGateCheck(
      backend,
      probe,
    ).evaluate('linux-test', maxRunning: 4, reserveMb: 2048);
    expect(decision.allowed, isFalse);
    expect(decision.reason, StartBlockReason.memory);
  });

  test('the inventory ram covers callers that do not know the conf', () async {
    probe.availableMemoryBytes = 3 * 1024 * 1024 * 1024;
    backend.inventoryResult = VmInventory(
      inventory([('linux-test', 'stopped', '1G')]),
    );
    // 1G + 2G reserve fits in 3G available — the ram came from the
    // inventory entry, not from a caller-side conf read.
    final decision = await StartGateCheck(
      backend,
      probe,
    ).evaluate('linux-test', maxRunning: 4, reserveMb: 2048);
    expect(decision.allowed, isTrue);
  });

  test(
    'an inventory failure degrades the cap, never invents a refusal',
    () async {
      backend.inventoryError = Exception('registry gone');
      backend.inventoryResult = null;
      final decision = await StartGateCheck(
        backend,
        probe,
      ).evaluate('linux-test', maxRunning: 1, reserveMb: 2048, confRam: '1G');
      expect(decision.allowed, isTrue);
    },
  );

  test('caller conf ram wins over the inventory entry', () async {
    probe.availableMemoryBytes = 3 * 1024 * 1024 * 1024;
    backend.inventoryResult = VmInventory(
      inventory([('linux-test', 'stopped', '1G')]),
    );
    // Caller says 4G — inventory says 1G. The caller's fresher conf
    // read must win, and 4G + 2G reserve does not fit in 3G.
    final decision = await StartGateCheck(
      backend,
      probe,
    ).evaluate('linux-test', maxRunning: 4, reserveMb: 2048, confRam: '4G');
    expect(decision.allowed, isFalse);
    expect(decision.reason, StartBlockReason.memory);
  });

  group('port conflicts (QGUI-P1-044)', () {
    test('an occupied configured ssh port blocks the start', () async {
      probe.occupiedTcpPorts = {2222};
      backend.inventoryResult = VmInventory(
        inventory([('linux-test', 'stopped', '1G')]),
      );
      final decision = await StartGateCheck(backend, probe).evaluate(
        'linux-test',
        maxRunning: 4,
        reserveMb: 2048,
        confValues: {'ssh_port': '2222'},
      );
      expect(decision.allowed, isFalse);
      expect(decision.reason, StartBlockReason.portConflict);
      expect(decision.conflicts!.single.port, 2222);
      expect(decision.conflicts!.single.service, 'ssh');
    });

    test('a free configured port does not block', () async {
      backend.inventoryResult = VmInventory(
        inventory([('linux-test', 'stopped', '1G')]),
      );
      final decision = await StartGateCheck(backend, probe).evaluate(
        'linux-test',
        maxRunning: 4,
        reserveMb: 2048,
        confValues: {'ssh_port': '2222', 'spice_port': '5930'},
      );
      expect(decision.allowed, isTrue);
    });

    test('without conf values the port check does not run', () async {
      // Satellite paths without the conf at hand degrade: even with
      // every port occupied, no facts means no refusal.
      probe.occupiedTcpPorts = {2222, 5930};
      backend.inventoryResult = VmInventory(
        inventory([('linux-test', 'stopped', '1G')]),
      );
      final decision = await StartGateCheck(
        backend,
        probe,
      ).evaluate('linux-test', maxRunning: 4, reserveMb: 2048);
      expect(decision.allowed, isTrue);
    });

    test('absent keys are auto-assigned — never a conflict', () async {
      probe.occupiedTcpPorts = {22220, 5930};
      final conflicts = await probeStartPortConflicts(probe, {
        'ssh_port': null,
        'spice_port': null,
      });
      expect(conflicts, isEmpty);
    });

    test('unparseable and zero ports yield no facts', () async {
      probe.occupiedTcpPorts = {0};
      final conflicts = await probeStartPortConflicts(probe, {
        'ssh_port': 'not-a-port',
        'spice_port': '0',
      });
      expect(conflicts, isEmpty);
    });

    test('both services can conflict in one decision', () async {
      probe.occupiedTcpPorts = {2222, 5930};
      final conflicts = await probeStartPortConflicts(probe, {
        'ssh_port': '2222',
        'spice_port': '5930',
      });
      expect(conflicts, hasLength(2));
      expect(conflicts.map((c) => c.service), ['ssh', 'spice']);
    });

    test('whitespace-padded values still parse', () async {
      probe.occupiedTcpPorts = {2222};
      final conflicts = await probeStartPortConflicts(probe, {
        'ssh_port': ' 2222 ',
      });
      expect(conflicts, hasLength(1));
    });

    test('a forward rule host port conflicts as a forward', () async {
      probe.occupiedTcpPorts = {8080};
      final conflicts = await probeStartPortConflicts(probe, {
        'port_forwards': '("8080:80" "9090:90")',
      });
      expect(conflicts, hasLength(1));
      expect(conflicts.single.port, 8080);
      expect(conflicts.single.service, 'forward');
    });

    test('legacy scalar forwards parse too', () async {
      probe.occupiedTcpPorts = {9090};
      final conflicts = await probeStartPortConflicts(probe, {
        'port_forwards': '8080:80 9090:90',
      });
      expect(conflicts, hasLength(1));
      expect(conflicts.single.port, 9090);
    });

    test('free forward ports yield no facts', () async {
      probe.occupiedTcpPorts = {1};
      final conflicts = await probeStartPortConflicts(probe, {
        'port_forwards': '("8080:80" "9090:90")',
      });
      expect(conflicts, isEmpty);
    });

    test('malformed forward fragments are skipped, not fatal', () async {
      probe.occupiedTcpPorts = {8080};
      final conflicts = await probeStartPortConflicts(probe, {
        'port_forwards': '("garbage" "8080:80" ":90")',
      });
      // 'garbage' has no colon pair, ':90' has no numeric host —
      // the one valid rule still reports.
      expect(conflicts, hasLength(1));
      expect(conflicts.single.port, 8080);
    });
  });
}
