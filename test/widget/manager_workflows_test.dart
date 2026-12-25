import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/shutdown_orchestrator.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/presentation/shared/pool_manager_dialog.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_tags_providers.dart';
import 'package:quickgui/features/machines/domain/vm_lock.dart';
import 'package:quickgui/features/notifications/providers/notification_providers.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/secret_store_provider.dart';
import 'package:quickgui/shared/widgets/disabled_reason.dart';

import '../support/fakes/fake_file_picker.dart';
import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

class ManagerScreen {
  ManagerScreen(this.tester);
  final WidgetTester tester;

  Future<void> chooseAction(String label) async {
    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    // The overflow menu is a MenuAnchor whose entries are MenuItemButtons.
    // Match the button *containing* the label: a plain find.text also hits
    // same-named controls in the details pane and row quick actions, which
    // sit under the open menu and swallow the tap on its barrier.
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

  Future<void> confirm(String label) async {
    // Tap by text: works for TextButton, FilledButton and dialog items.
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory directory;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeHostProbe host;

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-manager-');
    Directory.current = directory;
    File('${directory.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync('guest_os="linux"\nram="4G"\ndisk_size="32G"\n');
    File('${directory.path}/invalid.conf').writeAsStringSync('not a VM');
    backend = FakeVirtualizationBackend()
      ..vms = ['linux-test']
      ..capabilities = {
        'capabilities': {'structuredStatus': true},
      }
      ..states = {
        'linux-test': {'state': 'stopped'},
      };
    preferences = FakePreferencesRepository()
      ..store[prefWorkingDirectory] = directory.path;
    host = FakeHostProbe()..dir = directory.path;
  });
  tearDown(() {
    Directory.current = original;
    directory.deleteSync(recursive: true);
  });

  Future<ManagerScreen> open(
    WidgetTester tester, {
    Size size = const Size(1600, 1600),
    SecretStore? secrets,
    String listedVm = 'linux-test',
    List<Override> extraOverrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          osIconsProvider.overrideWithValue({}),
          if (secrets != null) secretStoreProvider.overrideWithValue(secrets),
          ...extraOverrides,
        ],
        child: testApp(home: const Manager()),
      ),
    );
    await tester.pumpAndSettle();
    // The name appears both in the row and in the details pane header.
    expect(find.text(listedVm), findsWidgets);
    expect(find.text('invalid'), findsNothing);
    return ManagerScreen(tester);
  }

  // Snapshot actions are split by scope (QGUI-SNAP-001): creating a
  // snapshot is a global action driven by the tag field, while apply/
  // delete act on the selected row of the existing-snapshots list.
  testWidgets('snapshot Create sends the typed tag', (tester) async {
    final screen = await open(tester);
    await screen.chooseAction('Snapshots');
    await tester.enterText(
      find.widgetWithText(TextField, 'Snapshot tag'),
      'checkpoint',
    );
    await tester.pump();
    await screen.confirm('Create snapshot');
    expect(backend.actionCalls, [
      [
        '--vm',
        '${directory.path}${Platform.pathSeparator}linux-test.conf',
        '--snapshot',
        'create',
        'checkpoint',
      ],
    ]);
  });

  testWidgets('snapshot Info runs from the More actions menu', (tester) async {
    final screen = await open(tester);
    await screen.chooseAction('Snapshots');
    await tester.tap(find.byTooltip('More snapshot actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snapshot backend info'));
    await tester.pumpAndSettle();
    expect(backend.actionCalls, [
      [
        '--vm',
        '${directory.path}${Platform.pathSeparator}linux-test.conf',
        '--snapshot',
        'info',
      ],
    ]);
  });

  for (final (label, flag) in [('Apply', 'apply'), ('Delete', 'delete')]) {
    Future<void> tapRowAction(WidgetTester tester) async {
      // Apply is a text button on the row; Delete is an icon button —
      // the row keeps destructive affordances icon-only + tooltip.
      if (flag == 'delete') {
        await tester.tap(find.byTooltip('Delete snapshot'));
      } else {
        await tester.tap(find.text(label));
      }
      await tester.pumpAndSettle();
    }

    testWidgets('snapshot $label on a row confirms then sends $flag', (
      tester,
    ) async {
      backend.snapshots = [
        {'id': '1', 'name': 'before-upgrade', 'date': 1700000000},
      ];
      final screen = await open(tester);
      await screen.chooseAction('Snapshots');
      await tapRowAction(tester);
      // Destructive actions require a second confirmation.
      await screen.confirm(label);
      expect(backend.actionCalls, [
        [
          '--vm',
          '${directory.path}${Platform.pathSeparator}linux-test.conf',
          '--snapshot',
          flag,
          'before-upgrade',
        ],
      ]);
    });

    testWidgets('snapshot $label cancelled at confirmation runs nothing', (
      tester,
    ) async {
      backend.snapshots = [
        {'id': '1', 'name': 'before-upgrade', 'date': 1700000000},
      ];
      final screen = await open(tester);
      await screen.chooseAction('Snapshots');
      await tapRowAction(tester);
      await screen.confirm('Cancel');
      expect(backend.actionCalls, isEmpty);
    });
  }

  testWidgets('snapshot dialog lists existing snapshots with per-row actions', (
    tester,
  ) async {
    backend.snapshots = [
      {
        'id': '1',
        'name': 'before-upgrade',
        'date': 1700000000,
        'vm-state-size': 0,
      },
    ];
    final screen = await open(tester);
    await screen.chooseAction('Snapshots');
    expect(find.text('Existing snapshots'), findsOneWidget);
    expect(find.text('before-upgrade'), findsOneWidget);
    expect(find.text('Apply'), findsOneWidget);
    expect(find.byTooltip('Delete snapshot'), findsOneWidget);
  });

  // _editDesc/_policy run backend ops inside try/finally without a
  // catch — a non-AppFailure (parse error, StateError) propagates out
  // of activityProvider.run and escapes to the zone unhandled.
  testWidgets('snapshot description edit surfaces backend exceptions', (
    tester,
  ) async {
    backend.snapshots = [
      {'id': '1', 'name': 'before-upgrade', 'date': 1700000000},
    ];
    final screen = await open(tester);
    await screen.chooseAction('Snapshots');
    backend.jsonThrow = StateError('backend blew up');
    await tester.tap(find.byTooltip('Edit description'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'new notes');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Save'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // QGUI-P0-035: the failure surfaces through the presenter — a
    // localized, actionable message, never the raw exception text.
    expect(
      find.text('The application is in an unexpected state.'),
      findsWidgets,
    );
    expect(find.textContaining('backend blew up'), findsNothing);
  });

  testWidgets('snapshot header shows the total memory-state size', (
    tester,
  ) async {
    backend.snapshots = [
      {
        'id': '1',
        'name': 'with-ram',
        'date': 1700000000,
        'vm-state-size': 2 * 1024 * 1024 * 1024,
      },
      {
        'id': '2',
        'name': 'another',
        'date': 1700000001,
        'vm-state-size': 512 * 1024 * 1024,
      },
    ];
    final screen = await open(tester);
    await screen.chooseAction('Snapshots');
    expect(find.text('Existing snapshots · 2.5 GB'), findsOneWidget);
  });

  testWidgets('snapshot dialog can be dismissed with Close', (tester) async {
    final screen = await open(tester);
    await screen.chooseAction('Snapshots');
    await tester.enterText(
      find.widgetWithText(TextField, 'Snapshot tag'),
      'checkpoint',
    );
    await screen.confirm('Close');
    expect(backend.actionCalls, isEmpty);
  });

  testWidgets('snapshot Create stays disabled until a tag is entered', (
    tester,
  ) async {
    final screen = await open(tester);
    await screen.chooseAction('Snapshots');
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Create snapshot'),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Snapshot tag'),
      'checkpoint',
    );
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Create snapshot'),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('snapshot tag with spaces is forwarded as one argument', (
    tester,
  ) async {
    final screen = await open(tester);
    await screen.chooseAction('Snapshots');
    await tester.enterText(
      find.widgetWithText(TextField, 'Snapshot tag'),
      'my snapshot',
    );
    await tester.pump();
    await screen.confirm('Create snapshot');
    expect(backend.actionCalls, [
      [
        '--vm',
        '${directory.path}${Platform.pathSeparator}linux-test.conf',
        '--snapshot',
        'create',
        'my snapshot',
      ],
    ]);
  });

  for (final (label, title, confirm, flag, value) in [
    ('Clone', 'Clone linux-test', 'Clone', '--clone', 'linux-copy'),
    (
      'Resize disk',
      'Resize disk of linux-test',
      'Resize',
      '--disk-resize',
      '128G',
    ),
  ]) {
    testWidgets('$label validates input and forwards the confirmed value', (
      tester,
    ) async {
      // RESIZE-03: keep the fake host roomy enough that a valid grow is
      // not blocked by the free-space guard.
      host.free = 500 * 1024 * 1024 * 1024;
      final screen = await open(tester);
      await screen.chooseAction(label);
      expect(find.text(title), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '../invalid');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, confirm).last,
            )
            .onPressed,
        isNull,
      );
      expect(backend.actionCalls, isEmpty);
      await tester.enterText(find.byType(TextField).last, value);
      await tester.pump();
      await screen.confirm(confirm);
      expect(backend.actionCalls, [
        [
          '--vm',
          '${directory.path}${Platform.pathSeparator}linux-test.conf',
          flag,
          value,
        ],
      ]);
    });
    testWidgets('$label cancellation leaves the backend untouched', (
      tester,
    ) async {
      host.free = 500 * 1024 * 1024 * 1024;
      final screen = await open(tester);
      await screen.chooseAction(label);
      await screen.confirm('Cancel');
      expect(backend.actionCalls, isEmpty);
    });
  }

  // CLONE-01: a name that already exists disables Clone live, with the
  // reason explained through DisabledReason.
  testWidgets('Clone disables while the typed name is taken', (tester) async {
    final screen = await open(tester);
    await screen.chooseAction('Clone');
    await tester.enterText(find.byType(TextField).last, 'linux-test');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Clone').last)
          .onPressed,
      isNull,
    );
    expect(find.byIcon(Icons.error), findsOneWidget);
    expect(backend.actionCalls, isEmpty);
  });

  // STO-04 regression: a backend-known running VM whose conf lives
  // outside every declared pool resolves targetPool to the working
  // directory — the destination dropdown must keep it as an extra
  // item or the initialValue is not among items and asserts.
  testWidgets('Clone keeps a non-pool target dir selectable', (tester) async {
    final poolA = Directory.systemTemp.createTempSync('qg-pool-a-');
    final poolB = Directory.systemTemp.createTempSync('qg-pool-b-');
    addTearDown(() {
      poolA.deleteSync(recursive: true);
      poolB.deleteSync(recursive: true);
    });
    // Primary pool is NOT the cwd — the conf sits outside every
    // scanned root → confPath == null → targetPool = working dir.
    host.dir = poolA.path;
    preferences.store[prefExtraLibraryDirs] = '["${poolB.path}"]';
    backend.states['linux-test'] = {'state': 'running'};
    final screen = await open(tester);
    tester.takeException(); // conf-less rows overflow — unrelated layout noise
    await screen.chooseAction('Clone');
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(DropdownMenuItem<String>, directory.path),
      findsOneWidget,
    );
  });

  // Same conf-less running VM as the Clone test: the actions menu
  // dereferences _vmConfFiles[currentVm]! eagerly when the tomlConfig
  // capability is on — a VM the backend knows but no pool contains
  // must not crash the menu build.
  testWidgets('conf-less VM opens its actions menu with tomlConfig on', (
    tester,
  ) async {
    backend.capabilities = {
      'capabilities': {'structuredStatus': true, 'tomlConfig': true},
    };
    final poolA = Directory.systemTemp.createTempSync('qg-pool-a-');
    addTearDown(() {
      poolA.deleteSync(recursive: true);
    });
    host.dir = poolA.path;
    preferences.store[prefExtraLibraryDirs] = '[]';
    backend.states['linux-test'] = {'state': 'running'};
    final screen = await open(tester);
    tester.takeException(); // conf-less rows overflow — unrelated layout noise
    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The menu actually opened (Clone is a guaranteed item).
    expect(find.widgetWithText(MenuItemButton, 'Clone'), findsWidgets);
    expect(find.byTooltip('More actions'), findsWidgets);
    expect(screen, isNotNull);
  });

  // STO-04 follow-up: a declared pool that exists but cannot be listed
  // (permissions, stale mount) must not poison the whole refresh —
  // existsSync passes but listSync throws, killing the scan mid-loop
  // and leaving the list empty.
  testWidgets('an unreadable extra pool does not hide the primary library', (
    tester,
  ) async {
    final badPool = Directory.systemTemp.createTempSync('qg-pool-ro-');
    addTearDown(() {
      Process.runSync('chmod', ['755', badPool.path]);
      if (badPool.existsSync()) badPool.deleteSync(recursive: true);
    });
    Process.runSync('chmod', ['000', badPool.path]);
    preferences.store[prefExtraLibraryDirs] = '["${badPool.path}"]';
    await open(tester); // asserts linux-test is listed
    expect(tester.takeException(), isNull);
    // The refresh banner must not carry the pool failure either.
    expect(find.textContaining('PathNotFound'), findsNothing);
    expect(find.textContaining('Permission denied'), findsNothing);
  });

  // STO-04: removing a pool whose directory cannot be listed must not
  // throw — an unreadable pool may still hold machines, so the explicit
  // confirmation still applies.
  testWidgets('removing an unreadable pool asks instead of throwing', (
    tester,
  ) async {
    final badPool = Directory.systemTemp.createTempSync('qg-pool-rm-');
    addTearDown(() {
      Process.runSync('chmod', ['755', badPool.path]);
      if (badPool.existsSync()) badPool.deleteSync(recursive: true);
    });
    Process.runSync('chmod', ['000', badPool.path]);
    preferences.store[prefExtraLibraryDirs] = '["${badPool.path}"]';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          osIconsProvider.overrideWithValue({}),
        ],
        child: testApp(home: const PoolManagerDialog()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove pool from the library'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Remove pool?'), findsOneWidget);
    expect(find.textContaining('cannot be read'), findsOneWidget);
  });

  // RESIZE-03: growth beyond the host's free space cannot complete —
  // the action is blocked rather than merely warned about.
  testWidgets('Resize blocks growth beyond host free space', (tester) async {
    host.free = 40 * 1024 * 1024 * 1024;
    final screen = await open(tester);
    await screen.chooseAction('Resize disk');
    await tester.enterText(find.byType(TextField).last, '200G');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Resize').last,
          )
          .onPressed,
      isNull,
    );
    expect(backend.actionCalls, isEmpty);
  });

  testWidgets('Resize survives an astronomically large typed size', (
    tester,
  ) async {
    // \d+ is unbounded — a pasted 400-digit value parses to
    // double.infinity and Infinity.round() throws; the field must
    // report "enter a size" instead of crashing in build.
    final screen = await open(tester);
    await screen.chooseAction('Resize disk');
    await tester.enterText(find.byType(TextField).last, '${'9' * 400}G');
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Resize').last,
          )
          .onPressed,
      isNull,
    );
    expect(backend.actionCalls, isEmpty);
  });

  testWidgets('filter is case insensitive and does not run commands', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'LINUX');
    // The search field is debounced (250 ms) — let the timer fire.
    await tester.pump(const Duration(milliseconds: 300));
    // The name appears both in the row and in the details pane header.
    expect(find.text('linux-test'), findsWidgets);
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.pump(const Duration(milliseconds: 300));
    // The row is filtered out; the details pane keeps the selection,
    // like VirtualBox does when the list is filtered.
    expect(find.widgetWithText(ListTile, 'linux-test'), findsNothing);
    expect(backend.actionCalls, isEmpty);
  });

  testWidgets('missing acceleration displays an explicit warning', (
    tester,
  ) async {
    host.kvm = false;
    await open(tester);
    expect(find.textContaining('Hardware virtualisation'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, flag, state) in [
    ('Resume', '--resume', 'paused'),
    ('Check VM', '--doctor', 'stopped'),
  ]) {
    testWidgets('$label sends one command for the selected VM', (tester) async {
      backend.states = {
        'linux-test': {'state': state},
      };
      final screen = await open(tester);
      await screen.chooseAction(label);
      expect(backend.actionCalls, [
        [
          '--vm',
          '${directory.path}${Platform.pathSeparator}linux-test.conf',
          flag,
        ],
      ]);
      expect(tester.takeException(), isNull);
    });
  }

  group('suspend-to-disk (QGUI-P1-023)', () {
    testWidgets('low disk space warns and cancel runs nothing', (tester) async {
      backend.states = {
        'linux-test': {'state': 'running'},
      };
      host.free = 1024 * 1024 * 1024; // 1 GiB free < 4 GiB ram worst case
      final screen = await open(tester);
      await screen.chooseAction('Suspend to disk');
      expect(find.text('Low disk space for suspend'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(backend.actionCalls, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('low disk space can be overridden — suspend proceeds', (
      tester,
    ) async {
      backend.states = {
        'linux-test': {'state': 'running'},
      };
      host.free = 1024 * 1024 * 1024;
      final screen = await open(tester);
      await screen.chooseAction('Suspend to disk');
      expect(find.text('Low disk space for suspend'), findsOneWidget);
      await tester.tap(find.text('Suspend anyway'));
      // The op runs through the activity journal — bounded pumps drain
      // the fake backend without hanging on the progress poll timer.
      for (var i = 0; i < 8 && backend.actionCalls.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      expect(backend.actionCalls, [
        [
          '--vm',
          '${directory.path}${Platform.pathSeparator}linux-test.conf',
          '--suspend',
        ],
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('enough space skips the warning entirely', (tester) async {
      backend.states = {
        'linux-test': {'state': 'running'},
      };
      // host.free defaults to 50 GiB — plenty over the 4 GiB fixture.
      final screen = await open(tester);
      await screen.chooseAction('Suspend to disk');
      expect(find.text('Low disk space for suspend'), findsNothing);
      for (var i = 0; i < 8 && backend.actionCalls.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      expect(backend.actionCalls, isNotEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a suspend image on disk offers discard, which deletes it', (
      tester,
    ) async {
      backend.states = {
        'linux-test': {'state': 'suspended'},
      };
      final vmDir = Directory(
        '${directory.path}${Platform.pathSeparator}linux-test',
      )..createSync(recursive: true);
      final image = File(
        '${vmDir.path}${Platform.pathSeparator}linux-test.state.gz',
      )..writeAsBytesSync(List.filled(2048, 1));
      final meta = File('${image.path}.meta')
        ..writeAsStringSync('{"guest_os":"linux"}');
      final screen = await open(tester);
      await screen.chooseAction('Discard suspended state…');
      expect(find.text('Discard suspended state?'), findsOneWidget);
      // Complete image — the dialog must say resume WAS possible.
      expect(find.textContaining('looks complete'), findsOneWidget);
      // 'Discard' also matches inside the dialog message text — the
      // harness taps .last for exactly this reason.
      await screen.confirm('Discard');
      // The deletion is real file IO — pumpAndSettle alone never gives
      // it event-loop time, and the two deletes land sequentially, so
      // drain until BOTH are gone (an image-only condition would exit
      // with the meta deletion still in flight).
      for (var i = 0; i < 8 && (image.existsSync() || meta.existsSync()); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(image.existsSync(), isFalse);
      expect(meta.existsSync(), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a corrupt suspend image is explained as never resumable', (
      tester,
    ) async {
      backend.states = {
        'linux-test': {'state': 'suspended'},
      };
      final vmDir = Directory(
        '${directory.path}${Platform.pathSeparator}linux-test',
      )..createSync(recursive: true);
      File('${vmDir.path}${Platform.pathSeparator}linux-test.state.gz')
          .writeAsBytesSync(List.filled(2048, 1));
      // No .meta sidecar — the migrate never completed.
      final screen = await open(tester);
      await screen.chooseAction('Discard suspended state…');
      expect(find.textContaining('can never resume'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        File('${vmDir.path}${Platform.pathSeparator}linux-test.state.gz')
            .existsSync(),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
  });

  for (final (label, flag) in [
    ('Cancel', null),
    ('Delete disk image', '--delete-disk'),
    ('Delete whole VM', '--delete-vm'),
  ]) {
    testWidgets('delete confirmation $label respects its scope', (
      tester,
    ) async {
      backend
        ..jsonResponses['delete-plan'] = {
          'files': ['linux-test.conf'],
          'planId': 'plan-1',
        }
        ..jsonResponses['delete-vm'] = {}
        ..jsonResponses['delete-disk'] = {};
      final screen = await open(tester);
      await screen.chooseAction('Delete');
      expect(backend.actionCalls, [
        [
          '--vm',
          '${directory.path}${Platform.pathSeparator}linux-test.conf',
          '--delete-plan',
        ],
      ]);
      expect(File('linux-test.conf').existsSync(), isTrue);
      await screen.confirm(label);
      expect(backend.actionCalls, [
        [
          '--vm',
          '${directory.path}${Platform.pathSeparator}linux-test.conf',
          '--delete-plan',
        ],
        if (flag != null)
          [
            '--vm',
            '${directory.path}${Platform.pathSeparator}linux-test.conf',
            flag,
            '--plan-id',
            'plan-1',
          ],
      ]);
      expect(File('linux-test.conf').existsSync(), isTrue);
    });
  }

  // STO-04: `--vm name.conf` resolves against the primary working
  // directory only — a pooled VM's delete must carry its pool conf
  // path or quickemu looks for (and could delete) a homonymous conf
  // in the primary pool instead.
  testWidgets('delete targets the pooled conf path, not the bare name', (
    tester,
  ) async {
    final extra = Directory.systemTemp.createTempSync('qg-pool-del-');
    addTearDown(() {
      extra.deleteSync(recursive: true);
    });
    File('${extra.path}/pooled-vm.conf')
        .writeAsStringSync('guest_os="linux"\n');
    Directory('${extra.path}/pooled-vm').createSync();
    // Only the pooled VM exists — the primary fixture conf goes away.
    File('${directory.path}/linux-test.conf').deleteSync();
    backend
      ..vms = ['pooled-vm']
      ..states = {
        'pooled-vm': {'state': 'stopped'},
      }
      ..jsonResponses['delete-plan'] = {
        'files': ['pooled-vm.conf'],
        'planId': 'plan-9',
      }
      ..jsonResponses['delete-vm'] = {};
    preferences.store[prefExtraLibraryDirs] = '["${extra.path}"]';
    final screen = await open(tester, listedVm: 'pooled-vm');
    await screen.chooseAction('Delete');
    final conf = '${extra.path}/pooled-vm.conf';
    expect(backend.actionCalls, [
      ['--vm', conf, '--delete-plan'],
    ]);
    await screen.confirm('Delete whole VM');
    expect(backend.actionCalls, [
      ['--vm', conf, '--delete-plan'],
      ['--vm', conf, '--delete-vm', '--plan-id', 'plan-9'],
    ]);
  });

  testWidgets('deleting a VM scrubs its per-vm preference keys', (
    tester,
  ) async {
    backend
      ..jsonResponses['delete-plan'] = {
        'files': ['linux-test.conf'],
        'planId': 'plan-1',
      }
      ..jsonResponses['delete-vm'] = {};
    preferences.store.addAll({
      'sshUser_linux-test': 'alice',
      'sshTarget_linux-test': 'vm:2222',
      'sshIdentity_linux-test': '~/.ssh/id_ed25519',
      // Unlocking leaves the empty remnant key behind — still an orphan
      // worth scrubbing on delete.
      'vmlock.linux-test': '',
      prefVmTags: jsonEncode({
        'linux-test': ['prod', 'collection:work'],
        'other-vm': ['dev'],
      }),
      prefVmGuestSchedules: jsonEncode({
        'linux-test': [
          {'command': 'df -h'},
        ],
        'other-vm': [
          {'command': 'uptime'},
        ],
      }),
      prefVmNotifications: jsonEncode({
        'enabled': true,
        'kinds': <String, bool>{},
        'mutedVms': ['linux-test', 'other-vm'],
        'mutedUntilMs': 0,
      }),
    });
    final screen = await open(tester, secrets: _RecordingSecretStore());
    // Force the lazy settings notifier to load the seeded pref before
    // the delete — setVmMuted must not race its initial _load.
    ProviderScope.containerOf(tester.element(find.byType(Manager)))
        .read(notificationSettingsProvider);
    await tester.pumpAndSettle();
    await screen.chooseAction('Delete');
    await screen.confirm('Delete whole VM');
    expect(backend.actionCalls, [
      [
        '--vm',
        '${directory.path}${Platform.pathSeparator}linux-test.conf',
        '--delete-plan',
      ],
      [
        '--vm',
        '${directory.path}${Platform.pathSeparator}linux-test.conf',
        '--delete-vm',
        '--plan-id',
        'plan-1',
      ],
    ]);
    expect(
      preferences.store.keys.where((k) => k.contains('linux-test')),
      isEmpty,
    );
    final tags = jsonDecode(preferences.store[prefVmTags]! as String) as Map;
    expect(tags.containsKey('linux-test'), isFalse);
    expect(tags['other-vm'], ['dev']);
    final schedules =
        jsonDecode(preferences.store[prefVmGuestSchedules]! as String) as Map;
    expect(schedules.containsKey('linux-test'), isFalse);
    expect(schedules['other-vm'], isNotEmpty);
    final muted =
        jsonDecode(
              preferences.store[prefVmNotifications]! as String,
            )['mutedVms']
            as List;
    expect(muted, isNot(contains('linux-test')));
    expect(muted, contains('other-vm'));
  });

  testWidgets('deleting a VM scrubs its side files and keyring entry', (
    tester,
  ) async {
    backend
      ..jsonResponses['delete-plan'] = {
        'files': ['linux-test.conf'],
        'planId': 'plan-1',
      }
      ..jsonResponses['delete-vm'] = {};
    final secrets = _RecordingSecretStore();
    final thumbs = Directory('${directory.path}/.thumbnails')..createSync();
    File('${thumbs.path}/linux-test.ppm').writeAsStringSync('p');
    File('${thumbs.path}/linux-test.custom.png').writeAsStringSync('c');
    File('${thumbs.path}/linux-test.metrics.jsonl').writeAsStringSync('m');
    File('${thumbs.path}/other-vm.ppm').writeAsStringSync('o');
    File('${directory.path}/.ssh-askpass-linux-test.sh')
        .writeAsStringSync('#!/bin/sh\n');
    File('${directory.path}/.ssh-askpass-other-vm.sh')
        .writeAsStringSync('#!/bin/sh\n');
    final screen = await open(tester, secrets: secrets);
    await screen.chooseAction('Delete');
    await screen.confirm('Delete whole VM');
    expect(File('${thumbs.path}/linux-test.ppm').existsSync(), isFalse);
    expect(File('${thumbs.path}/linux-test.custom.png').existsSync(), isFalse);
    expect(
      File('${thumbs.path}/linux-test.metrics.jsonl').existsSync(),
      isFalse,
    );
    expect(
      File('${directory.path}/.ssh-askpass-linux-test.sh').existsSync(),
      isFalse,
    );
    // The stored SSH password must not linger in the keyring either.
    expect(secrets.cleared, [SecretStore.sshAttrs('linux-test')]);
    // Another VM's artifacts must survive.
    expect(File('${thumbs.path}/other-vm.ppm').existsSync(), isTrue);
    expect(
      File('${directory.path}/.ssh-askpass-other-vm.sh').existsSync(),
      isTrue,
    );
  });

  testWidgets('renaming a VM migrates its per-VM state', (tester) async {
    preferences.store.addAll({
      'sshUser_linux-test': 'alice',
      'sshIdentity_linux-test': '~/.ssh/id_ed25519',
      'vmlock.linux-test': '',
      prefVmTags: jsonEncode({
        'linux-test': ['prod'],
        'other-vm': ['dev'],
      }),
      prefVmGuestSchedules: jsonEncode({
        'linux-test': [
          {'command': 'df -h'},
        ],
      }),
      prefVmNotifications: jsonEncode({
        'enabled': true,
        'kinds': <String, bool>{},
        'mutedVms': ['linux-test'],
        'mutedUntilMs': 0,
      }),
    });
    final thumbs = Directory('${directory.path}/.thumbnails')..createSync();
    File('${thumbs.path}/linux-test.ppm').writeAsStringSync('p');
    File('${directory.path}/.ssh-askpass-linux-test.sh')
        .writeAsStringSync('#!/bin/sh\n');
    final secrets = _RecordingSecretStore();
    await secrets.storeEntry('x', SecretStore.sshAttrs('linux-test'), 's3cret');
    final screen = await open(tester, secrets: secrets);
    ProviderScope.containerOf(tester.element(find.byType(Manager)))
        .read(notificationSettingsProvider);
    await tester.pumpAndSettle();
    await screen.chooseAction('Move / Rename');
    await tester.enterText(find.byType(TextField).last, 'linux-renamed');
    await tester.pump();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(backend.moveCalls, ['rename:linux-renamed']);
    // The renamed VM keeps its state under the new name.
    expect(preferences.store['sshUser_linux-renamed'], 'alice');
    expect(preferences.store['sshIdentity_linux-renamed'], isNotNull);
    expect(preferences.store['vmlock.linux-renamed'], isNotNull);
    final tags = jsonDecode(preferences.store[prefVmTags]! as String) as Map;
    expect(tags['linux-renamed'], ['prod']);
    expect(tags.containsKey('linux-test'), isFalse);
    final schedules =
        jsonDecode(preferences.store[prefVmGuestSchedules]! as String) as Map;
    expect(schedules.containsKey('linux-renamed'), isTrue);
    expect(schedules.containsKey('linux-test'), isFalse);
    final muted =
        jsonDecode(
              preferences.store[prefVmNotifications]! as String,
            )['mutedVms']
            as List;
    expect(muted, contains('linux-renamed'));
    expect(muted, isNot(contains('linux-test')));
    // Side files and the keyring entry follow too.
    expect(File('${thumbs.path}/linux-renamed.ppm').existsSync(), isTrue);
    expect(File('${thumbs.path}/linux-test.ppm').existsSync(), isFalse);
    expect(
      File('${directory.path}/.ssh-askpass-linux-renamed.sh').existsSync(),
      isTrue,
    );
    expect(
      await secrets.lookupEntry(SecretStore.sshAttrs('linux-renamed')),
      's3cret',
    );
    expect(secrets.cleared, [SecretStore.sshAttrs('linux-test')]);
  });

  testWidgets('unlocking a VM removes the lock key entirely', (tester) async {
    preferences.store[VmLock.keyFor('linux-test')] = VmLock.hash('1234');
    final screen = await open(tester);
    await screen.chooseAction('Unlock (PIN)');
    await tester.enterText(find.byType(TextFormField), '1234');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // An empty-string remnant is an orphan; unlock must remove the key.
    expect(preferences.store.containsKey('vmlock.linux-test'), isFalse);
  });

  testWidgets('delete-disk keeps the per-vm preference keys', (tester) async {
    backend
      ..jsonResponses['delete-plan'] = {
        'files': ['linux-test.conf'],
        'planId': 'plan-1',
      }
      ..jsonResponses['delete-disk'] = {};
    preferences.store['sshUser_linux-test'] = 'alice';
    final screen = await open(tester);
    await screen.chooseAction('Delete');
    await screen.confirm('Delete disk image');
    expect(preferences.store['sshUser_linux-test'], 'alice');
  });

  testWidgets('a due schedule runs guestExec against the pool conf path', (
    tester,
  ) async {
    // The scheduler built the conf as '<vm>.conf' — a relative path
    // resolved against the process cwd, never the pool dir — so every
    // scheduled command failed silently inside tick's catch {} while
    // lastRun still updated. It must pass the same _confOf path the
    // rest of the manager uses.
    backend.states['linux-test'] = {'state': 'running'};
    backend.guestExecResult = {'exitCode': 0, 'exited': true};
    preferences.store[prefVmGuestSchedules] = jsonEncode({
      'linux-test': [
        {'cmd': 'df -h', 'min': 1, 'on': true},
      ],
    });
    await open(tester);
    await tester.pumpAndSettle();
    // Advance fake time so the async tick→_load→exec chain resolves.
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(backend.guestExecCalls, isNotEmpty);
    expect(
      backend.guestExecCalls.single.$1,
      '${directory.path}/linux-test.conf',
    );
    // The backend re-joins argv under --shell, so the split(' ')
    // round-trips to `df -h` inside the guest's /bin/sh -c.
    expect(backend.guestExecCalls.single.$2, ['df', '-h']);
  });

  testWidgets(
    'start passes display from configuration instead of host toggle',
    (tester) async {
      backend.jsonResponses['start'] = {};
      File('linux-test.conf')
          .writeAsStringSync('guest_os="linux"\ndisplay="sdl"\n');
      await open(tester);
      await tester.tap(find.byIcon(Icons.play_arrow_outlined));
      await tester.pumpAndSettle();
      expect(backend.actionCalls, [
        [
          '--vm',
          '${directory.path}${Platform.pathSeparator}linux-test.conf',
          '--display',
          'sdl',
        ],
      ]);
      // Row start icon + details pane Start button.
      expect(find.byIcon(Icons.play_circle_filled), findsWidgets);
    },
  );

  testWidgets('running VM reset asks confirmation then sends system_reset', (
    tester,
  ) async {
    backend.states = {
      'linux-test': {'state': 'running'},
    };
    final screen = await open(tester);
    await screen.chooseAction('Reset');
    expect(find.text('Reset linux-test?'), findsOneWidget);
    await screen.confirm('Reset');
    expect(backend.actionCalls, [
      [
        '--vm',
        '${directory.path}${Platform.pathSeparator}linux-test.conf',
        '--monitor-cmd',
        'system_reset',
      ],
    ]);
  });

  testWidgets('running VM reset cancelled sends nothing', (tester) async {
    backend.states = {
      'linux-test': {'state': 'running'},
    };
    final screen = await open(tester);
    await screen.chooseAction('Reset');
    await screen.confirm('Cancel');
    expect(backend.actionCalls, isEmpty);
  });

  testWidgets('paused VM shows a Paused badge', (tester) async {
    backend.states = {
      'linux-test': {'state': 'paused'},
    };
    await open(tester);
    // Row subtitle badge + details pane state chip.
    expect(find.text('Paused'), findsWidgets);
  });

  testWidgets('stopped VM does not offer reset', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    expect(find.text('Reset'), findsNothing);
  });

  testWidgets('running VM stop can be cancelled without sending a command', (
    tester,
  ) async {
    backend.states = {
      'linux-test': {'state': 'running'},
    };
    final screen = await open(tester);
    await tester.tap(find.byIcon(Icons.stop_circle));
    await tester.pumpAndSettle();
    await screen.confirm('Cancel');
    expect(backend.actionCalls, isEmpty);
    expect(find.byIcon(Icons.stop_circle), findsOneWidget);
  });

  // VMSTOP-02 + QGUI-P0-022: a guest that ignores the graceful request
  // is force-stopped once the grace deadline elapses — while it is
  // still marked active. The orchestrator owns the countdown; the test
  // drives its ticks manually with a pinned clock so the deadline
  // arithmetic is exact (the periodic timer is parked a year out).
  testWidgets('graceful stop auto-forces a guest that stays running', (
    tester,
  ) async {
    var fakeNow = DateTime.utc(2031);
    final orch = ShutdownOrchestrator()
      ..pollInterval = const Duration(days: 365)
      ..nowFn = () => fakeNow;
    backend
      ..backendVersion = '4.9.9'
      ..jsonResponses['guest.shutdown'] = {'via': 'acpi'}
      ..jsonResponses['kill'] = {}
      ..inventoryResult = const VmInventory({
        'linux-test': {'vm': 'linux-test', 'state': 'running'},
      })
      ..states = {
        'linux-test': {'state': 'running'},
      };
    await open(
      tester,
      extraOverrides: [shutdownOrchestratorProvider.overrideWith(() => orch)],
    );
    // The first-run welcome snackbar outlives pumpAndSettle — let it
    // expire so the shutdown snackbar is not queued behind it.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.stop_circle));
    await tester.pumpAndSettle();
    // Tap the button inside the dialog specifically — the details pane
    // also exposes a 'Shut down' FilledButton which would reopen it.
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Shut down'),
      ),
    );
    // Bounded pumps, not pumpAndSettle: the orchestrated shutdown keeps
    // the stop op in `running` by design, and the busy row's indeterminate
    // progress animates forever — pumpAndSettle could never converge.
    // Four frames cover the dialog pop + the async request resolution.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    // The request went out over the structured guest channel with
    // --no-wait — the orchestrator observes instead of blocking.
    expect(
      backend.jsonCalls.any(
        (args) => args.first == 'guest.shutdown' && args.contains('--no-wait'),
      ),
      isTrue,
    );
    expect(orch.state['linux-test'], isNotNull);
    // Before the deadline a tick only repaints — no force.
    backend.jsonCalls.clear();
    await orch.tick('linux-test');
    expect(backend.jsonCalls.any((args) => args.first == 'kill'), isFalse);
    // Past the deadline with the guest still in the inventory → the
    // escalation fires the kill.
    fakeNow = fakeNow.add(const Duration(seconds: 16));
    await orch.tick('linux-test');
    await tester.pump();
    expect(backend.jsonCalls.any((args) => args.first == 'kill'), isTrue);
    // The tracker completed — no shutdown stays pending.
    expect(orch.state['linux-test'], isNull);
  });

  // QGUI-P0-022: cancelling the escalation keeps the observation but
  // promises no force ever comes from the tracker — the backlog's
  // "cancel pending shutdown" letter.
  testWidgets('cancelled escalation never force-stops the guest', (
    tester,
  ) async {
    var fakeNow = DateTime.utc(2031);
    final orch = ShutdownOrchestrator()
      ..pollInterval = const Duration(days: 365)
      ..nowFn = () => fakeNow;
    backend
      ..backendVersion = '4.9.9'
      ..jsonResponses['guest.shutdown'] = {'via': 'qga'}
      ..jsonResponses['kill'] = {}
      ..inventoryResult = const VmInventory({
        'linux-test': {'vm': 'linux-test', 'state': 'running'},
      })
      ..states = {
        'linux-test': {'state': 'running'},
      };
    await open(
      tester,
      extraOverrides: [shutdownOrchestratorProvider.overrideWith(() => orch)],
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.stop_circle));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Shut down'),
      ),
    );
    // Same bounded-pump reasoning as the escalation test above.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.pump();
    expect(orch.state['linux-test'], isNotNull);
    orch.cancelEscalation('linux-test');
    fakeNow = fakeNow.add(const Duration(minutes: 10));
    backend.jsonCalls.clear();
    await orch.tick('linux-test');
    await tester.pump();
    expect(backend.jsonCalls.any((args) => args.first == 'kill'), isFalse);
    // The tracker is still observing — cancellation never unsends the
    // request and never completes the wait early.
    expect(orch.state['linux-test'], isNotNull);
    expect(orch.state['linux-test']!.escalationCancelled, isTrue);
    // A guest that then leaves the inventory completes the tracker —
    // external exits are truth.
    backend.inventoryResult = const VmInventory({});
    await orch.tick('linux-test');
    await orch.tick('linux-test');
    await orch.tick('linux-test');
    await tester.pump();
    expect(orch.state['linux-test'], isNull);
  });

  // _forceStopVm parses `quickemu --version` — an unreachable backend
  // yields '' and Version.parse throws FormatException, so the kill
  // path never ran and the error escaped unhandled.
  testWidgets('force stop falls back when the version is unparseable', (
    tester,
  ) async {
    backend
      ..backendVersion = ''
      ..jsonResponses['kill'] = {}
      ..states = {
        'linux-test': {'state': 'running'},
      };
    await open(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.stop_circle));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Force stop'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.play_circle_filled), findsNothing);
  });

  testWidgets('action with output opens the quickemu output dialog', (
    tester,
  ) async {
    backend.jsonResponses['doctor'] = {'reply': 'doctor says hi'};
    final screen = await open(tester);
    await screen.chooseAction('Check VM');
    await tester.pump();
    expect(find.text('doctor says hi'), findsOneWidget);
    await tester.tap(find.text('Dismiss').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('running VM exposes SPICE connect with its port', (tester) async {
    host
      ..terminal = 'xterm'
      ..tools.add('spicy');
    backend.states = {
      'linux-test': {'state': 'running'},
    };
    Directory('linux-test').createSync();
    // No ssh entry: an ssh port would trigger a real Socket.connect probe.
    File('linux-test/linux-test.ports').writeAsStringSync('spice,5930\n');
    await open(tester);
    expect(find.textContaining('SPICE :5930'), findsOneWidget);
    await tester.tap(find.byTooltip('Connect display with SPICE'));
    await tester.pump();
    // The disabled SSH affordance appears on the row and in the
    // details pane — both carry the same reason tooltip.
    expect(find.byTooltip('SSH server not detected on guest'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  // .ports is external file content — a comma-less or empty-value line
  // must not crash the parser (parts[1] RangeError) nor register a
  // bogus port; valid entries keep working.
  testWidgets('malformed ports file lines are skipped without crashing', (
    tester,
  ) async {
    backend.states = {
      'linux-test': {'state': 'running'},
    };
    Directory('linux-test').createSync();
    File('linux-test/linux-test.ports')
        .writeAsStringSync('ssh\nspice,5930\nssh,\n');
    await open(tester);
    expect(find.textContaining('SPICE :5930'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stale ssh detection cannot crash after ports change', (
    tester,
  ) async {
    // _sshVms is only mutated by the SSH probe — which runs solely when
    // the parsed .ports still advertises ssh. If the ports file loses
    // its ssh line the probe never runs again and the entry goes
    // stale; the cached VmInfo keeps the last port so the button still
    // opens the dialog — it must never throw.
    host
      ..terminal = 'xterm'
      ..sshPorts = {2222};
    backend.states = {
      'linux-test': {'state': 'running'},
    };
    Directory('linux-test').createSync();
    File('linux-test/linux-test.ports').writeAsStringSync('ssh,2222\n');
    await open(tester);
    // Let the probe mark the VM ssh-capable.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    // Ports lose the ssh line; keep spice so the connect tile renders.
    File('linux-test/linux-test.ports').writeAsStringSync('spice,5900\n');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Connect with SSH'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('app lifecycle pause and resume keeps the list stable', (
    tester,
  ) async {
    await open(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 100));
    // The name appears both in the row and in the details pane header.
    expect(find.text('linux-test'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pid-file fallback marks the VM running without capabilities', (
    tester,
  ) async {
    backend.capabilities = null;
    Directory('linux-test').createSync();
    File('linux-test/linux-test.pid').writeAsStringSync('$pid');
    host.alivePids = {pid};
    await open(tester);
    expect(find.byIcon(Icons.stop_circle), findsOneWidget);
    // The name appears both in the row and in the details pane header.
    expect(find.text('linux-test'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Open VM folder delegates to the backend', (tester) async {
    final screen = await open(tester);
    await screen.chooseAction('Open VM folder');
    await tester.pump();
    expect(backend.folderCalls, [
      '${directory.path}${Platform.pathSeparator}linux-test',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Export runs the backend export for the VM', (tester) async {
    final screen = await open(tester);
    await screen.chooseAction('Export');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(backend.exportCalls, [
      '${directory.path}${Platform.pathSeparator}linux-test',
    ]);
    expect(tester.takeException(), isNull);
  });

  // MACH-03: a VM with an operation in flight announces it in the row
  // and locks only its own lifecycle actions.
  testWidgets('busy VM row shows the operation and disables start', (
    tester,
  ) async {
    await open(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Manager)),
    );
    container
        .read(activityProvider.notifier)
        .start(OperationKind.clone, 'linux-test');
    // The busy spinner animates forever — pumpAndSettle would time out.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Row announces the in-flight op under the VM name — elapsed time
    // rides along since VISTA-038 ('· 0 s' for a just-started op).
    expect(find.textContaining('Clone in progress'), findsOneWidget);
    // Start is disabled and carries its DisabledReason explanation.
    final startButton = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.play_arrow_outlined),
        matching: find.byType(IconButton),
      ),
    );
    expect(startButton.onPressed, isNull);
    expect(find.byType(DisabledReason), findsWidgets);
  });

  // MACH-02: a running VM shows a status glyph, not a disabled button.
  testWidgets('running VM shows a status indicator instead of play', (
    tester,
  ) async {
    backend.states = {
      'linux-test': {'state': 'running'},
    };
    await open(tester);
    expect(find.byIcon(Icons.play_circle_filled), findsWidgets);
    expect(find.byIcon(Icons.stop_circle), findsWidgets);
  });

  // NET-10: WoL dispatches the magic-packet command for the VM.
  testWidgets('Wake on LAN runs the wol command', (tester) async {
    backend.jsonResponses['wol'] = {};
    final screen = await open(tester);
    await screen.chooseAction('Wake on LAN');
    await tester.pump();
    expect(backend.actionCalls, [
      ['--vm', '${directory.path}${Platform.pathSeparator}linux-test.conf'],
    ]);
    expect(tester.takeException(), isNull);
  });

  // Backend-declared catalog_tags render as badges and join the
  // tag-filter namespace alongside user tags.
  testWidgets('catalog_tags badges filter the VM list', (tester) async {
    File('${directory.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync(
          'guest_os="linux"\nram="4G"\ndisk_size="32G"\n'
          'catalog_tags="desktop,gnome"\n',
        );
    File('${directory.path}${Platform.pathSeparator}other.conf')
        .writeAsStringSync('guest_os="linux"\nram="2G"\n');
    backend.vms = ['linux-test', 'other'];
    await open(tester);
    // Badge chips on the classified VM (and the matching filter chip).
    expect(find.text('gnome'), findsWidgets);
    await tester.tap(find.widgetWithText(FilterChip, 'gnome'));
    await tester.pumpAndSettle();
    expect(find.text('linux-test'), findsWidgets);
    expect(find.text('other'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // UX-003: user tags and catalog_tags are different namespaces —
  // the row badges and the filter chips must not render them
  // identically (user tags are editable, catalog tags read-only).
  testWidgets('user tags and catalog_tags render as distinct namespaces', (
    tester,
  ) async {
    File('${directory.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync(
          'guest_os="linux"\nram="4G"\ndisk_size="32G"\n'
          'catalog_tags="gnome"\n',
        );
    backend.vms = ['linux-test'];
    await open(tester);
    // Seed a user tag through the provider the same way the edit-tags
    // dialog does.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Manager)),
    );
    await container.read(vmTagsProvider.notifier).setTags('linux-test', [
      'work',
    ]);
    await tester.pumpAndSettle();

    // Row badges: the user tag chip carries the deterministic colour
    // dot; the catalog chip does not.
    final userChip = tester.widget<Chip>(
      find.ancestor(of: find.text('work'), matching: find.byType(Chip)),
    );
    expect(userChip.avatar, isA<Container>());
    expect(
      (userChip.avatar! as Container).decoration,
      isA<BoxDecoration>().having((d) => d.shape, 'shape', BoxShape.circle),
    );
    final catalogChip = tester.widget<Chip>(
      find.ancestor(of: find.text('gnome'), matching: find.byType(Chip)).first,
    );
    expect(catalogChip.avatar, isNull);

    // Filter chips: 'work' is a user tag (editable tooltip), 'gnome'
    // is catalog-only (read-only tooltip + sell icon avatar).
    final workFilter = tester.widget<FilterChip>(
      find.widgetWithText(FilterChip, 'work'),
    );
    expect(workFilter.tooltip, 'Your tag — editable via Edit tags');
    expect(workFilter.avatar, isA<Container>());
    expect(
      (workFilter.avatar! as Container).decoration,
      isA<BoxDecoration>().having((d) => d.shape, 'shape', BoxShape.circle),
    );
    final gnomeFilter = tester.widget<FilterChip>(
      find.widgetWithText(FilterChip, 'gnome'),
    );
    expect(gnomeFilter.tooltip, 'Declared by the OS catalogue (read-only)');
    final gnomeAvatar = gnomeFilter.avatar! as Icon;
    expect(gnomeAvatar.icon, Icons.sell_outlined);
    expect(tester.takeException(), isNull);
  });

  // OVA export targets <vm>.ova next to the conf via --ova-export.
  testWidgets('Export as OVA runs ova-export to the sibling path', (
    tester,
  ) async {
    backend.jsonResponses['ova-export'] = {};
    final screen = await open(tester);
    await screen.chooseAction('Export as OVA');
    await tester.pump();
    expect(backend.actionCalls, [
      [
        '--vm',
        '${directory.path}${Platform.pathSeparator}linux-test.conf',
        '--ova-export',
        '${directory.path}${Platform.pathSeparator}linux-test.ova',
      ],
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failing thumbnail copy cannot leak to the zone', (
    tester,
  ) async {
    // The picker hands back a path that vanished before the copy —
    // copySync throws FileSystemException. The menu discards the
    // action future, so an unguarded dispatch escapes to the zone.
    final prior = FilePickerPlatform.instance;
    FilePickerPlatform.instance = FakeFilePicker()
      ..files = [FakePlatformFile('${directory.path}/gone-src.png')];
    addTearDown(() => FilePickerPlatform.instance = prior);
    final screen = await open(tester);
    await screen.chooseAction('Custom thumbnail…');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('an oversized thumbnail pick is rejected, not copied', (
    tester,
  ) async {
    // A binary renamed to .png passes the extension filter — the
    // copy and every per-row readAsBytes would be unbounded without
    // a size cap. Sparse truncate avoids writing 33 MB in the test.
    final big = File('${directory.path}/big.png');
    final raf = big.openSync(mode: FileMode.write);
    raf.truncateSync(33 * 1024 * 1024);
    raf.closeSync();
    final prior = FilePickerPlatform.instance;
    FilePickerPlatform.instance = FakeFilePicker()
      ..files = [FakePlatformFile(big.path)];
    addTearDown(() => FilePickerPlatform.instance = prior);
    final screen = await open(tester);
    await screen.chooseAction('Custom thumbnail…');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final thumbs = Directory('${directory.path}/.thumbnails');
    final customs = thumbs.existsSync()
        ? thumbs
              .listSync()
              .where((e) => e.path.contains('linux-test.custom.'))
              .toList()
        : const <FileSystemEntity>[];
    expect(customs, isEmpty);
  });

  testWidgets('unmounting mid-delete-collection cannot call setState', (
    tester,
  ) async {
    // 'linux-test' tagged under collection 'lab' so the group header
    // renders with its actions menu.
    preferences.store[prefVmTags] = jsonEncode({
      'linux-test': ['lab:linux-test'],
    });
    await open(tester);
    expect(find.text('lab'), findsWidgets);
    await tester.tap(find.byTooltip('Group actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete collection').last);
    await tester.pumpAndSettle();
    // Park the prefs write mid-flight so the async delete spans the
    // unmount below — the state object must not touch setState.
    preferences.setGate = Completer<void>();
    await tester.tap(find.text('Delete').last);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    preferences.setGate!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  // initState fires _detectSpice/_getTerminalEmulator/_setNewVmName
  // unawaited — a throwing probe used to escape to the zone as an
  // unhandled async error while the page kept polling.
  testWidgets('a throwing host probe on startup does not escape the zone', (
    tester,
  ) async {
    host = _ThrowingProbe()..dir = directory.path;
    await open(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  // _GuestAgentDialog._power had no catch — an AppFailure from
  // guestPower escaped the discarded onPressed future as an unhandled
  // async error and the dialog showed nothing.
  testWidgets('guest power failure shows the error in the dialog', (
    tester,
  ) async {
    backend = _ThrowingGuestPowerBackend()
      ..vms = ['linux-test']
      ..capabilities = {
        'capabilities': {'structuredStatus': true},
      }
      ..states = {
        'linux-test': {'state': 'running'},
      };
    final screen = await open(tester);
    await screen.chooseAction('Guest agent…');
    await tester.tap(find.text('Shutdown'));
    await tester.pumpAndSettle();
    await screen.confirm('Confirm');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('agent gone'), findsOneWidget);
  });

  testWidgets('long-press on a VM row starts the drag, not the tag editor', (
    tester,
  ) async {
    // The ungroup zone only mounts while a drag is in flight AND a
    // collection exists — seed 'lab' holding linux-test.
    preferences.store[prefVmCollections] = jsonEncode(['lab']);
    preferences.store[prefVmTags] = jsonEncode({
      'linux-test': ['lab:linux-test'],
    });
    await open(tester);
    // 'linux-test' renders both in the row and the details pane —
    // scope to the keyed row wrapper so the gesture lands on the
    // draggable, not a details-pane tile.
    final row = find.descendant(
      of: find.byKey(const ValueKey('vm-linux-test')),
      matching: find.byType(ListTile),
    );
    final gesture = await tester.startGesture(tester.getCenter(row));
    await tester.pump(const Duration(milliseconds: 600));
    final zone = find.text('Drop here to ungroup');
    expect(zone, findsOneWidget);
    expect(find.text('Edit tags'), findsNothing);
    // Complete the drop: membership tag is stripped, the 'lab'
    // header disappears and the row rejoins the flat list.
    await tester.ensureVisible(zone);
    await gesture.moveTo(tester.getCenter(zone));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pumpAndSettle();
    // 'lab' stays declared (empty collections still render a header)
    // — the membership tag is what must be stripped.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Manager)),
    );
    expect(
      container.read(vmTagsProvider.notifier).tagsFor('linux-test'),
      isNot(contains('lab:linux-test')),
    );
    expect(tester.takeException(), isNull);
  });

  // _GuestFilesDialog._write returned on every failure path without
  // clearing _busy — a denied mkdir left the spinner up and every
  // control disabled until the dialog was closed.
  testWidgets('guest files: a failed write unsticks the busy state', (
    tester,
  ) async {
    backend.states['linux-test'] = {'state': 'running'};
    // ls and mkdir share the fake's static result — exitCode != 0
    // exercises _write's failure branch.
    backend.guestExecResult = {'exitCode': 1, 'stderr': 'denied'};
    final screen = await open(tester);
    await screen.chooseAction('Guest files…');
    await tester.tap(find.byTooltip('Read-only — enable write mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enable'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New folder'));
    await tester.pumpAndSettle();
    final nameDialog = find.byType(AlertDialog).last;
    await tester.enterText(
      find.descendant(of: nameDialog, matching: find.byType(TextField)),
      'testdir',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: nameDialog, matching: find.text('Create')),
    );
    // The failed write leaves the busy spinner animating — pump fixed
    // frames instead of pumpAndSettle, which would never settle.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // _busy must be cleared: no spinner inside the dialog and the
    // write-mode row's buttons are enabled again.
    final dialog = find.byType(AlertDialog).last;
    expect(
      find.descendant(
        of: dialog,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(
      tester
          .widget<TextButton>(
            find.descendant(
              of: dialog,
              matching: find.widgetWithText(TextButton, 'New folder'),
            ),
          )
          .onPressed,
      isNotNull,
    );
  });

  // `ls -1AF` appends classify indicators to every non-directory
  // entry ('tool*' executable, 'link@' symlink, 'pipe|' fifo). The
  // browser only understands the '/' dir marker, so the indicator
  // stayed in the path — pull/rename/delete on those entries all
  // targeted a phantom 'name*' that does not exist in the guest.
  // `-p` marks directories and nothing else (POSIX + busybox).
  testWidgets('guest files: listing requests dir-only markers (-p)', (
    tester,
  ) async {
    backend.states['linux-test'] = {'state': 'running'};
    // What `ls -1Ap` actually emits: bare names, '/' on dirs only.
    backend.guestExecResult = {
      'exitCode': 0,
      'stdout': 'tool\nplain.txt\nadir/\n',
      'stderr': '',
    };
    final screen = await open(tester);
    await screen.chooseAction('Guest files…');
    await tester.pumpAndSettle();

    final listCall = backend.guestExecCalls.firstWhere(
      (c) => c.$2.contains('ls'),
    );
    expect(listCall.$2, contains('-1Ap'));
    expect(listCall.$2, isNot(contains('-1AF')));

    // End-to-end on the new output shape: deleting 'tool' must aim
    // rm -rf at '/tool', never a suffixed phantom path.
    await tester.tap(find.byTooltip('Read-only — enable write mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enable'));
    await tester.pumpAndSettle();
    expect(find.text('New folder'), findsOneWidget);
    final tile = find.ancestor(
      of: find.text('tool'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(
        of: tile,
        matching: find.byWidgetPredicate((w) => w is PopupMenuButton),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    await screen.confirm('Delete');
    // _write refreshes the listing afterwards — find the rm call
    // itself rather than the last one.
    expect(
      backend.guestExecCalls.map((c) => c.$2),
      anyElement(equals(['rm', '-rf', '/tool'])),
    );
  });

  // NET-06 regression: the conf's port_forwards is an ARRAY key
  // (`port_forwards=("h:g" "h:g")`); the live-apply menu once split
  // the raw payload on whitespace, passing `("2222:22`-shaped garbage
  // tokens to the monitor — the backend regex dropped every token, so
  // nothing applied AND the empty wanted-set removed every active
  // forward pair as stale. The rules reaching the backend must be
  // clean host:guest tokens.
  testWidgets('Apply port forwards sends clean array-parsed rules', (
    tester,
  ) async {
    File('${directory.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync(
          'guest_os="linux"\nport_forwards=("2222:22" "8080:80")\n',
        );
    backend.states['linux-test'] = {'state': 'running'};
    final screen = await open(tester);
    await screen.chooseAction('Apply port forwards');
    expect(backend.lastReconcileRules, isNotNull);
    expect(backend.lastReconcileRules, ['2222:22', '8080:80']);
    for (final rule in backend.lastReconcileRules!) {
      expect(RegExp(r'^\d+:\d+$').hasMatch(rule), isTrue);
    }
  });
}

/// hasTool that throws — exercises the startup probe path where a
/// missing/broken `which` would otherwise escape the zone.
class _ThrowingProbe extends FakeHostProbe {
  @override
  Future<bool> hasTool(String name) => throw StateError('probe gone');
}

/// guestPower that throws an AppFailure — exercises the dialog's
/// failure path instead of the happy ProcResult.
class _ThrowingGuestPowerBackend extends FakeVirtualizationBackend {
  @override
  Future<ProcResult> guestPower(String confPath, String action) =>
      throw const AppFailure(
        AppFailureKind.connection,
        'agent_gone',
        'agent gone',
      );
}

/// Records `clearEntry` calls and stores entries in memory instead of
/// touching the real keyring — lets delete/rename scrub assertions run
/// without a live secret backend.
class _RecordingSecretStore extends SecretStore {
  final cleared = <List<String>>[];
  final stored = <String, String>{};

  String _keyOf(List<String> attrs) => attrs.join('|');

  @override
  Future<String?> lookupEntry(List<String> attrs) async =>
      stored[_keyOf(attrs)];

  @override
  Future<bool> storeEntry(
    String label,
    List<String> attrs,
    String secret,
  ) async {
    stored[_keyOf(attrs)] = secret;
    return true;
  }

  @override
  Future<void> clearEntry(List<String> attrs) async {
    cleared.add(attrs);
    stored.remove(_keyOf(attrs));
  }
}
