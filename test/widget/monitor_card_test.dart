// STO-10: the Disk I/O error chip is also the reconnect control —
// tapping it delegates to backend.reconnectDisks with the VM name
// derived from the conf path.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/presentation/details/vm_monitor_card.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// reconnectDisks that throws instead of returning a ProcResult —
/// covers the backend-call failure path.
class _ThrowingReconnectBackend extends FakeVirtualizationBackend {
  @override
  Future<ProcResult> reconnectDisks(String target) =>
      throw StateError('monitor gone');
}

void main() {
  testWidgets('Disk I/O error chip calls reconnectDisks on tap', (
    tester,
  ) async {
    final backend = FakeVirtualizationBackend();
    final sample = VmSample(
      at: DateTime.now(),
      blockIoErrors: const ['drive0'],
    );
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          vmConfigStoreProvider.overrideWithValue(const VmConfigFileStore()),
          vmStatsSamplerProvider('vm/vm.conf')
              .overrideWith((_) => Stream.value([sample])),
        ],
        child: testApp(
          home: const Scaffold(
            body: SingleChildScrollView(
              child: VmMonitorCard(confPath: 'vm/vm.conf'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Disk I/O error'), findsOneWidget);
    await tester.tap(find.text('Disk I/O error'));
    await tester.pumpAndSettle();
    expect(backend.reconnectCalls, ['vm/vm']);
    expect(find.text('Failed disks reopened'), findsOneWidget);
  });

  // A throwing reconnectDisks must not wedge the card: the busy flag
  // reset lives after the await, so without a guard the chip stays
  // disabled forever and the error escapes to the zone unhandled.
  testWidgets('a throwing reconnectDisks surfaces an error and re-enables '
      'the chip', (tester) async {
    final backend = _ThrowingReconnectBackend();
    final sample = VmSample(
      at: DateTime.now(),
      blockIoErrors: const ['drive0'],
    );
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          vmConfigStoreProvider.overrideWithValue(const VmConfigFileStore()),
          vmStatsSamplerProvider('vm/vm.conf')
              .overrideWith((_) => Stream.value([sample])),
        ],
        child: testApp(
          home: const Scaffold(
            body: SingleChildScrollView(
              child: VmMonitorCard(confPath: 'vm/vm.conf'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disk I/O error'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      tester.widget<ActionChip>(find.byType(ActionChip)).onPressed,
      isNotNull,
    );
  });
}
