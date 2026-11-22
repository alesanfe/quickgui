// STO-10: the Disk I/O error chip is also the reconnect control —
// tapping it delegates to backend.reconnectDisks with the VM name
// derived from the conf path.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/presentation/details/vm_monitor_card.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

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
    expect(backend.reconnectCalls, ['vm']);
    expect(find.text('Failed disks reopened'), findsOneWidget);
  });
}
