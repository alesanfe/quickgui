import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/presentation/operation_tile.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/create/presentation/import_image.dart';
import 'package:quickgui/features/create/domain/ovf_descriptor.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/presentation/details/vm_connection_view.dart';
import 'package:quickgui/features/machines/presentation/details/vm_page.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory dir;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakeHostProbe host;
  late FakePreferencesRepository prefs;

  setUp(() {
    original = Directory.current;
    dir = Directory.systemTemp.createTempSync('qg-cov-');
    Directory.current = dir;
    backend = FakeVirtualizationBackend()
      ..vms = ['vm1']
      ..states = {
        'vm1': {'name': 'vm1', 'state': 'stopped', 'pid': null},
      };
    host = FakeHostProbe()..dir = dir.path;
    prefs = FakePreferencesRepository()..store[prefWorkingDirectory] = dir.path;
    File(
      '${dir.path}/vm1.conf',
    ).writeAsStringSync('guest_os="linux"\ndisk_img="disk.qcow2"\nram="2G"\n');
  });

  tearDown(() {
    Directory.current = original;
    dir.deleteSync(recursive: true);
  });

  Widget app(Widget home) => ProviderScope(
    overrides: [
      backendProvider.overrideWithValue(backend),
      trackedBackendProvider.overrideWithValue(backend),
      hostProbeProvider.overrideWithValue(host),
      preferencesRepositoryProvider.overrideWithValue(prefs),
      osIconsProvider.overrideWithValue({}),
      osCatalogueProvider.overrideWithValue(Future.value([])),
    ],
    child: testApp(home: home),
  );

  group('importImageFile', () {
    Future<void> launch(
      WidgetTester tester,
      String image, {
      Size size = const Size(1000, 800),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => importImageFile(context, ref, image),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
    }

    testWidgets('passthrough image imports via create-config', (tester) async {
      await launch(tester, '${dir.path}/my.iso');
      await tester.tap(find.text('Import').last);
      await tester.pumpAndSettle();
      expect(backend.quickgetCalls.single.first, '--create-config');
      expect(backend.quickgetCalls.single[1], 'my');
    });

    testWidgets('convertible image converts to qcow2 first', (tester) async {
      await launch(tester, '${dir.path}/disk.vdi');
      await tester.tap(find.text('Import').last);
      await tester.pumpAndSettle();
      expect(backend.convertCalls.single.first, endsWith('disk.vdi'));
      expect(backend.convertCalls.single.last, endsWith('disk.qcow2'));
      expect(backend.quickgetCalls.single, isNotEmpty);
    });

    testWidgets('failed conversion reports and skips import', (tester) async {
      backend.lastActionResult = const ProcResult(1, '', 'qemu-img failed');
      await launch(tester, '${dir.path}/bad.vmdk');
      await tester.tap(find.text('Import').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('qemu-img failed'), findsWidgets);
      expect(backend.quickgetCalls, isEmpty);
    });

    testWidgets('failed conversion removes the partial qcow2', (tester) async {
      // Regression: qemu-img leaves its corrupt partial output at the
      // pool root — a file that looks like a VM disk outside any
      // machine. The import must clean it up.
      backend.lastActionResult = const ProcResult(1, '', 'qemu-img failed');
      final partial = File('${dir.path}/bad.qcow2')
        ..writeAsStringSync('partial corrupt output');
      await launch(tester, '${dir.path}/bad.vmdk');
      await tester.tap(find.text('Import').last);
      await tester.pumpAndSettle();
      expect(backend.quickgetCalls, isEmpty);
      expect(partial.existsSync(), isFalse);
    });

    testWidgets('failed import reports the error', (tester) async {
      backend.lastActionResult = const ProcResult(2, '', 'no such iso');
      await launch(tester, '${dir.path}/gone.iso');
      await tester.tap(find.text('Import').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('no such iso'), findsWidgets);
    });

    group('ova import', () {
      const ovf =
          '<Envelope><VirtualSystem ovf:id="appliance-vm"><Section><Item><rasd:ResourceType>3</rasd:ResourceType><rasd:VirtualQuantity>4</rasd:VirtualQuantity></Item><Item><rasd:ResourceType>4</rasd:ResourceType><rasd:AllocationUnits>byte * 2^20</rasd:AllocationUnits><rasd:VirtualQuantity>2048</rasd:VirtualQuantity></Item></Section><References><File ovf:href="a-disk1.vmdk" ovf:id="f1"/></References><DiskSection><Disk ovf:fileRef="f1" ovf:capacity="100"/></DiskSection><Item><rasd:Connection>Bridged</rasd:Connection></Item></VirtualSystem></Envelope>';

      /// Drives confirmOvaImport with a parsed descriptor — no real
      /// `tar` needed (readOvaDescriptor has its own coverage).
      Future<void> launchOva(WidgetTester tester, String ova) async {
        backend.jsonResponses['ova-import'] = {};
        tester.view.physicalSize = const Size(1000, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final descriptor = OvfDescriptor.parse(ovf);
        await tester.pumpWidget(
          app(
            Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () =>
                      confirmOvaImport(context, ref, ova, descriptor),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('go'));
        await tester.pumpAndSettle();
      }

      testWidgets('preview shows the OVF fields then runs the backend', (
        tester,
      ) async {
        final ova = '${dir.path}/appliance.ova';
        await launchOva(tester, ova);
        // Preview dialog names the appliance and its hardware.
        expect(find.text('Import appliance'), findsOneWidget);
        expect(find.text('appliance-vm'), findsOneWidget);
        expect(find.textContaining('CPUs: 4'), findsOneWidget);
        expect(find.textContaining('Memory: 2048 MiB'), findsOneWidget);
        expect(find.textContaining('Network: bridged'), findsOneWidget);
        await tester.tap(find.text('Import').last);
        await tester.pumpAndSettle();
        expect(backend.actionCalls.single, [
          '--ova-import',
          ova,
          '--into',
          dir.path,
        ]);
      });

      testWidgets('extra pool shows the pool picker and uses it', (
        tester,
      ) async {
        final extra = Directory('${dir.path}/pool-b')..createSync();
        prefs.store[prefExtraLibraryDirs] = '["${extra.path}"]';
        await launchOva(tester, '${dir.path}/appliance.ova');
        await tester.tap(find.text('Import').last);
        await tester.pumpAndSettle();
        expect(find.text('Import into pool'), findsOneWidget);
        await tester.tap(find.textContaining(extra.path));
        await tester.pumpAndSettle();
        expect(backend.actionCalls.single.last, extra.path);
      });

      testWidgets('cancel at preview skips the backend', (tester) async {
        await launchOva(tester, '${dir.path}/appliance.ova');
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(backend.actionCalls, isEmpty);
      });

      test('readOvaDescriptor parses a real .ova member', () async {
        File('${dir.path}/m.ovf').writeAsStringSync(ovf);
        File('${dir.path}/d.vmdk').writeAsBytesSync(List.filled(64, 0));
        final ova = '${dir.path}/appliance.ova';
        final r = Process.runSync('tar', [
          '-C',
          dir.path,
          '-cf',
          ova,
          'm.ovf',
          'd.vmdk',
        ]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
        final d = await readOvaDescriptor(ova);
        expect(d, isNotNull);
        expect(d!.name, 'appliance-vm');
        expect(d.cpuCount, 4);
        expect(d.diskRefs, contains('a-disk1.vmdk'));
      });

      test('readOvaDescriptor returns null on a corrupt archive', () async {
        File('${dir.path}/bad.ova').writeAsBytesSync(List.filled(128, 7));
        expect(await readOvaDescriptor('${dir.path}/bad.ova'), isNull);
      });
    });
  });

  group('Manager dialogs', () {
    Future<void> openManager(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(const Manager()));
      await tester.pumpAndSettle();
    }

    Future<void> chooseAction(WidgetTester tester, String label) async {
      await tester.tap(find.byTooltip('More actions').first);
      await tester.pumpAndSettle();
      // Match the button *containing* the label: a plain find.text also
      // hits same-named controls under the open menu's barrier.
      var item = find.widgetWithText(MenuItemButton, label);
      // Rarely-used actions live in cascading SubmenuButtons — their
      // children only enter the tree once the submenu is open, so open
      // each submenu in turn until the item appears.
      for (final sub in find.byType(SubmenuButton).evaluate().toList()) {
        if (item.evaluate().isNotEmpty) break;
        await tester.tap(find.byWidget(sub.widget));
        await tester.pumpAndSettle();
        item = find.widgetWithText(MenuItemButton, label);
      }
      await tester.ensureVisible(item.first);
      await tester.pumpAndSettle();
      await tester.tap(item.first.hitTestable());
      await tester.pumpAndSettle();
    }

    testWidgets('trash dialog lists items and restores', (tester) async {
      backend.trashItems = [
        {'name': 'oldvm', 'deletedAt': '2026-01-01'},
      ];
      await openManager(tester);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trash'));
      await tester.pumpAndSettle();
      expect(find.text('oldvm'), findsWidgets);
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(backend.trashItems, isEmpty);
    });

    testWidgets('trash dialog shows empty state', (tester) async {
      await openManager(tester);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trash'));
      await tester.pumpAndSettle();
      expect(find.textContaining('trash is empty'), findsWidgets);
    });

    testWidgets('backups dialog lists and creates', (tester) async {
      backend.backupItems = [
        {'file': 'vm1-1.tar.gz', 'size': '1.2G'},
      ];
      await openManager(tester);
      await chooseAction(tester, 'Backups');
      expect(find.text('vm1-1.tar.gz'), findsWidgets);
      await tester.tap(find.text('Create backup'));
      await tester.pumpAndSettle();
      expect(backend.backupItems.length, greaterThan(1));
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('start with profile picks a preset and launches', (
      tester,
    ) async {
      await openManager(tester);
      await chooseAction(tester, 'Start with profile');
      await tester.tap(find.text('Development'));
      await tester.pumpAndSettle();
      // Name-keyed backend calls take the pool-resolved conf stem —
      // quickemu appends `.conf` and resolves it as a path.
      expect(backend.profileStarts, [('${dir.path}/vm1', 'dev')]);
    });

    testWidgets('hotplug dialog attaches a usb device', (tester) async {
      await openManager(tester);
      await chooseAction(tester, 'Hotplug devices');
      await tester.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .first,
        '046d:c077',
      );
      await tester.pump();
      await tester.tap(find.text('Attach USB'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('move/rename dialog sends a rename', (tester) async {
      await openManager(tester);
      await chooseAction(tester, 'Move / Rename');
      await tester.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .last,
        'vm1-renamed',
      );
      await tester.pump();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('VmPage', () {
    Future<void> openVmPage(
      WidgetTester tester, {
      String state = 'stopped',
    }) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      backend.states = {
        'vm1': {
          'name': 'vm1',
          'state': state,
          'pid': state == 'stopped' ? null : 4242,
        },
      };
      await tester.pumpWidget(app(const VmPage(vmName: 'vm1')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    testWidgets('renders actions and overview from the conf', (tester) async {
      await openVmPage(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('guest_os'), findsWidgets);
      expect(find.text('linux'), findsWidgets);
      expect(find.text('Start'), findsWidgets);
    });

    testWidgets('Start on a stopped VM runs the backend action', (
      tester,
    ) async {
      await openVmPage(tester);
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(backend.actionCalls.single, ['--vm', '${dir.path}/vm1.conf']);
    });

    testWidgets('Pause on a running VM sends --pause', (tester) async {
      await openVmPage(tester, state: 'running');
      await tester.tap(find.text('Pause'));
      await tester.pumpAndSettle();
      expect(backend.actionCalls.single, [
        '--vm',
        '${dir.path}/vm1.conf',
        '--pause',
      ]);
    });

    testWidgets('Resume on a paused VM sends --resume', (tester) async {
      await openVmPage(tester, state: 'paused');
      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();
      expect(backend.actionCalls.single, [
        '--vm',
        '${dir.path}/vm1.conf',
        '--resume',
      ]);
    });

    testWidgets('Check disk sends --disk-check', (tester) async {
      backend.jsonResponses['disk-check'] = {};
      await openVmPage(tester);
      await tester.tap(find.text('Disks'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Check disk'));
      await tester.tap(find.text('Check disk'));
      await tester.pumpAndSettle();
      expect(backend.actionCalls, [
        ['--vm', '${dir.path}/vm1.conf', '--disk-check'],
      ]);
    });

    testWidgets('Repair disk confirms then sends --disk-repair', (
      tester,
    ) async {
      backend.jsonResponses['disk-repair'] = {};
      await openVmPage(tester);
      await tester.tap(find.text('Disks'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Repair disk'));
      await tester.tap(find.text('Repair disk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(backend.actionCalls, [
        ['--vm', '${dir.path}/vm1.conf', '--disk-repair'],
      ]);
    });

    testWidgets('advanced menu trash runs after confirmation', (tester) async {
      await openVmPage(tester);
      await tester.tap(find.byTooltip('Advanced'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Move to trash'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Move to trash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(backend.actionCalls.single, [
        '--vm',
        '${dir.path}/vm1.conf',
        '--trash',
      ]);
    });

    testWidgets('advanced menu kill cancelled runs nothing', (tester) async {
      await openVmPage(tester, state: 'running');
      await tester.tap(find.byTooltip('Advanced'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kill'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(backend.actionCalls, isEmpty);
    });

    testWidgets('operations and logs tabs render', (tester) async {
      await openVmPage(tester);
      await tester.tap(find.text('Operations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Logs'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    // 'fullscreen-persist' writes the conf synchronously — a failing
    // store (read-only fs) must surface a snackbar, not escape the
    // zone as an unhandled async error.
    testWidgets('fullscreen persist surfaces a conf write failure', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      backend.states = {
        'vm1': {'name': 'vm1', 'state': 'running', 'pid': 4242},
      };
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backendProvider.overrideWithValue(backend),
            trackedBackendProvider.overrideWithValue(backend),
            hostProbeProvider.overrideWithValue(host),
            preferencesRepositoryProvider.overrideWithValue(prefs),
            osIconsProvider.overrideWithValue({}),
            osCatalogueProvider.overrideWithValue(Future.value([])),
            vmConfigStoreProvider.overrideWithValue(_ReadOnlyConfigStore()),
          ],
          child: testApp(home: const VmPage(vmName: 'vm1')),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.tap(find.byTooltip('Advanced'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Start fullscreen: off'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Start fullscreen: off'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsOneWidget);
    });
  });

  group('VmConnectionView', () {
    Future<void> openConn(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          const Scaffold(
            body: VmConnectionView(vm: 'vm1', confPath: 'vm1.conf'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('connect without ports file explains the missing port', (
      tester,
    ) async {
      await openConn(tester);
      await tester.tap(find.text('Connect / reconnect'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('not published a connection port'),
        findsOneWidget,
      );
    });

    testWidgets('connect without an installed viewer explains the fix', (
      tester,
    ) async {
      Directory('${dir.path}/vm1').createSync();
      File('${dir.path}/vm1/vm1.ports').writeAsStringSync('spice,59999\n');
      await openConn(tester);
      await tester.tap(find.text('Connect / reconnect'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('SPICE viewer is unavailable'),
        findsOneWidget,
      );
    });

    testWidgets('connect with closed spice port reports it', (tester) async {
      host.tools.add('spicy');
      Directory('${dir.path}/vm1').createSync();
      File('${dir.path}/vm1/vm1.ports').writeAsStringSync('spice,59999\n');
      await openConn(tester);
      await tester.tap(find.text('Connect / reconnect'));
      await tester.pumpAndSettle();
      expect(find.textContaining('SPICE port is closed'), findsOneWidget);
    });

    testWidgets('ssh connect opens the user dialog', (tester) async {
      Directory('${dir.path}/vm1').createSync();
      File('${dir.path}/vm1/vm1.ports').writeAsStringSync('ssh,2222\n');
      host
        ..terminal = 'xterm'
        ..sshPorts = {2222};
      await openConn(tester);
      await tester.tap(find.text('Connect with SSH'));
      // _checking drives a LinearProgressIndicator — pump, don't settle.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.byType(TextField), findsWidgets);
      expect(find.textContaining('2222'), findsWidgets);
    });
  });

  group('HistoryEntryTile', () {
    testWidgets('tap opens the report dialog', (tester) async {
      await tester.pumpWidget(
        app(
          Scaffold(
            body: HistoryEntryTile(
              entry: OperationHistoryEntry(
                id: 'x',
                kind: OperationKind.export,
                target: 'vm1',
                startedAt: DateTime(2026),
                completedAt: DateTime(2026, 1, 1, 1),
                status: OperationStatus.failed,
                message: 'checksum mismatch',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ListTile));
      await tester.pumpAndSettle();
      expect(find.textContaining('checksum mismatch'), findsWidgets);
      await tester.tap(find.text('Copy report'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });
  });
}

/// Conf store whose writes always fail — exercises the synchronous
/// `store.write` error path in the VM page advanced menu.
class _ReadOnlyConfigStore implements VmConfigStore {
  @override
  String? read(String confPath, String key) => null;

  @override
  Map<String, String?> readKeys(String confPath, Iterable<String> keys) => {
    for (final k in keys) k: null,
  };

  @override
  void write(String confPath, String key, String value) =>
      throw FileSystemException('read-only file system', confPath);

  @override
  void writeAll(String confPath, Map<String, String> entries) =>
      throw FileSystemException('read-only file system', confPath);

  @override
  void delete(String confPath, String key) {}

  @override
  Future<String> loadRaw(String confPath) async => '';

  @override
  Future<void> saveRaw(String confPath, String content) async {}
}
