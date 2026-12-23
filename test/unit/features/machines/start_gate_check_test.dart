// QGUI-P0-021: StartGateCheck gathers the same facts the manager
// scan owns — running count and guest ram from the backend inventory,
// host memory from the probe — with the same fail-open degradation
// when a fact cannot be gathered.
import 'package:quickgui/features/machines/application/start_gate_check.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';
import 'package:test/test.dart';

import '../../support/fakes/fake_host_probe.dart';
import '../../support/fakes/fake_virtualization_backend.dart';

void main() {
  late FakeVirtualizationBackend backend;
  late FakeHostProbe probe;

  setUp(() {
    backend = FakeVirtualizationBackend();
    probe = FakeHostProbe();
  });

  Map<String, dynamic> inventory(List<(String, String, String?)> rows) => {
    for (final (name, state, ram) in rows)
      name: {'vm': name, 'state': state, if (ram != null) 'ram': ram},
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
}
