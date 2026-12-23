// QGUI-P0-020: the verification-boot dialog — configuration phase,
// the transition into live observation and the start gate applied at
// launch time.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/boot_verification_runner.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/presentation/details/boot_verification_dialog.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

class _FakeChannel implements SerialChannel {
  final controller = StreamController<List<int>>();

  @override
  Stream<List<int>> get bytes => controller.stream;

  @override
  Future<void> close() => controller.close();
}

void main() {
  late Directory tmp;
  late String confPath;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late _FakeChannel channel;

  setUpAll(TestLocalizationsDelegate.preload);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vboot_dialog_test');
    Directory('${tmp.path}/linux-test').createSync(recursive: true);
    confPath = '${tmp.path}/linux-test.conf';
    File(confPath).writeAsStringSync('guest_os="linux"\nram="1G"\n');
    backend = FakeVirtualizationBackend();
    backend.jsonResponses['start'] = const {'success': true};
    preferences = FakePreferencesRepository();
    channel = _FakeChannel();
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          vmConfigStoreProvider.overrideWithValue(const VmConfigFileStore()),
        ],
        child: testApp(
          home: Scaffold(
            body: BootVerificationDialog(
              vmName: 'linux-test',
              vmDir: '${tmp.path}/linux-test',
              confPath: confPath,
              connectSerial: (_) async => channel,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('configuration phase renders firmware, duration and stop-after', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Firmware'), findsOneWidget);
    expect(find.text('Maximum duration'), findsOneWidget);
    expect(find.text('Shut down the machine when finished'), findsOneWidget);
    expect(find.text('Start verification'), findsOneWidget);
    // The conf has no boot key — EFI is the effective default and the
    // dropdown preselects it.
    expect(find.text('UEFI'), findsOneWidget);
  });

  testWidgets('starting transitions to the milestone checklist', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Start verification'));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('Firmware').evaluate().length > 1 ||
          find.text('Bootloader').evaluate().isNotEmpty) {
        break;
      }
    }
    // The observation phase lists every milestone pending detection.
    expect(find.text('Bootloader'), findsOneWidget);
    expect(find.text('Kernel'), findsOneWidget);
    expect(find.text('Desktop'), findsOneWidget);
    expect(find.text('Cancel verification'), findsOneWidget);
    // And the backend got the launch with the serial socket forced.
    final startCall = backend.jsonCalls.firstWhere(
      (c) => c.first == 'start',
      orElse: () => const [],
    );
    expect(startCall.join(' '), contains('--serial socket'));
    // Drain the session: the poll loop outlives the test body unless
    // cancelled — pending timers at tree disposal fail the invariant.
    await tester.tap(find.text('Cancel verification'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      if (find.textContaining('cancelled').evaluate().isNotEmpty) break;
    }
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a saturated gate blocks the verification start', (tester) async {
    // Four running 4G machines already saturate the default cap — the
    // verification boot is a start and must refuse the same way.
    backend.inventoryResult = VmInventory({
      for (final n in ['a', 'b', 'c', 'd'])
        n: {'vm': n, 'state': 'running', 'ram': '4G'},
    });
    await open(tester);
    await tester.tap(find.text('Start verification'));
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find
          .textContaining('maximum of simultaneous machines')
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }
    expect(
      find.textContaining('maximum of simultaneous machines'),
      findsOneWidget,
    );
    // No launch ever reached the backend.
    expect(backend.jsonCalls.where((c) => c.first == 'start'), isEmpty);
  });
}
