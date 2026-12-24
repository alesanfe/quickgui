import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/machines/presentation/details/vm_settings_page.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/harness/test_app.dart';

class _Store implements VmConfigStore {
  final loads = <Completer<String>>[];
  final saves = <String>[];
  bool failSave = false;

  @override
  Future<String> loadRaw(String confPath) {
    final pending = Completer<String>();
    loads.add(pending);
    return pending.future;
  }

  @override
  String? read(String confPath, String key) => null;

  @override
  Map<String, String?> readKeys(String confPath, Iterable<String> keys) => {
    for (final k in keys) k: null,
  };

  @override
  void write(String confPath, String key, String value) =>
      throw UnimplementedError();

  @override
  void writeAll(String confPath, Map<String, String> entries) =>
      throw UnimplementedError();

  @override
  void delete(String confPath, String key) => throw UnimplementedError();

  @override
  Future<void> saveRaw(String confPath, String content) async {
    if (failSave) throw StateError('read only');
    saves.add(content);
  }
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  Future<void> open(
    WidgetTester tester,
    _Store store, {
    List<LibraryMachine> library = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vmConfigStoreProvider.overrideWithValue(store),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
          // The page probes the host for installed display viewers;
          // without a fake it would spawn real `which` processes with
          // timeout timers that outlive the test.
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          // NET-04: the internal-segment member list reads the library.
          vmLibraryProvider.overrideWith((ref) async => library),
        ],
        child: testApp(home: const VmSettingsPage(vmName: 'example')),
      ),
    );
    await tester.pump();
  }

  testWidgets('loads configuration through the injected store', (tester) async {
    final store = _Store();
    await open(tester, store);
    expect(store.loads, hasLength(1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    store.loads.single.complete('ram="8G"\ncpu_cores="4"\n');
    await tester.pumpAndSettle();
    // Sections build lazily inside the ListView — jump to Resources
    // so the RAM field exists, then check the structured size field
    // (value 8 split from unit G).
    await tester.tap(find.text('Resources'));
    await tester.pumpAndSettle();
    expect(find.text('8'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Conf semantics are last-wins (bash `source`, ConfDocument.toMap):
  // a duplicated key's LAST line is the effective value. The form
  // must display that value — showing the first occurrence would
  // display a config quickemu will never boot, and saving would
  // silently rewrite the effective value.
  testWidgets('a duplicated conf key shows its last-wins value', (
    tester,
  ) async {
    final store = _Store();
    await open(tester, store);
    store.loads.single.complete('ram="4G"\nram="8G"\ncpu_cores="2"\n');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resources'));
    await tester.pumpAndSettle();
    // ram displays 8 (last wins); cpu_cores shows 2 — '4' must not
    // appear anywhere since the stale first occurrence is hidden.
    expect(find.text('8'), findsOneWidget);
    expect(find.text('4'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // VISTA-031 D-3: the preset chips write both fields at once —
  // Performance sets Memory=8G and CPU cores=8.
  testWidgets('resource preset fills memory and cpu cores', (tester) async {
    final store = _Store();
    await open(tester, store);
    store.loads.single.complete('ram="4G"\ncpu_cores="2"\n');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resources'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Performance'));
    await tester.pumpAndSettle();
    // The size field splits value from unit — '8' appears twice
    // (Memory field + CPU cores field).
    expect(find.text('8'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('completion after disposal does not update the page', (
    tester,
  ) async {
    final store = _Store();
    await open(tester, store);
    expect(store.loads, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    store.loads.single.complete('ram="8G"\n');
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('external edits are not overwritten when saving', (tester) async {
    final store = _Store();
    await open(tester, store);
    store.loads.single.complete('ram="4G"\n');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resources'));
    await tester.pumpAndSettle();
    // The first field is the Memory SizeField (the search box is a
    // TextField, so address the RAM field by its label).
    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(TextFormField, 'Memory'),
        matching: find.byType(EditableText),
      ),
      '8G',
    );
    // Rebuild so the dirty state flips the Save button to enabled.
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    store.loads.last.complete('ram="16G"\n');
    await tester.pumpAndSettle();
    expect(store.saves, isEmpty);
    expect(find.text('Configuration changed outside Quickgui'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('save failure retains edits and offers another save', (
    tester,
  ) async {
    final store = _Store()..failSave = true;
    await open(tester, store);
    store.loads.single.complete('ram="4G"\n');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resources'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(TextFormField, 'Memory'),
        matching: find.byType(EditableText),
      ),
      '8G',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    store.loads.last.complete('ram="4G"\n');
    await tester.pumpAndSettle();
    // QGUI-P0-027: the media-less fixture trips the semantic validation
    // warning before saveRaw — accept it to reach the failing write.
    await tester.tap(find.text('Save anyway'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Could not save configuration:'),
      findsOneWidget,
    );
    expect(find.text('8'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed load offers retry', (tester) async {
    final store = _Store();
    await open(tester, store);
    expect(store.loads, hasLength(1));
    store.loads.single.completeError(StateError('unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('Unable to load configuration'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(store.loads, hasLength(2));
    store.loads.last.complete('ram="4G"\n');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resources'));
    await tester.pumpAndSettle();
    expect(find.text('4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty conf dropdowns show an explicit default label', (
    tester,
  ) async {
    // VMFORM-01: unset ('') must never render as a blank dropdown —
    // it carries a labeled "X (default)" item with the real backend
    // default (e.g. Off for secureboot/tpm).
    final store = _Store();
    await open(tester, store);
    store.loads.single.complete('secureboot=""\ntpm="on"\n');
    await tester.pumpAndSettle();
    // The lazy ListView only builds sections inside the viewport —
    // drag it until the Boot & firmware fields exist.
    for (var i = 0; i < 10; i++) {
      if (find.text('Secure Boot').evaluate().isNotEmpty) break;
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    expect(find.text('Off (default)'), findsWidgets);
    expect(find.text('on'), findsWidgets);
    // No dropdown may present an unlabeled empty choice.
    for (final dd in tester.widgetList<DropdownButton<String>>(
      find.byType(DropdownButton<String>),
    )) {
      for (final item in dd.items ?? const <DropdownMenuItem<String>>[]) {
        if (item.value == '') {
          expect(item.child, isA<Text>());
          expect((item.child as Text).data, isNotEmpty);
        }
      }
    }
    expect(tester.takeException(), isNull);
  });

  // SEC-03: spice_tls is a managed dropdown in the Network section —
  // a conf value must round-trip into the field, not land in Advanced.
  testWidgets('spice_tls loads into the network section dropdown', (
    tester,
  ) async {
    final store = _Store();
    await open(tester, store);
    store.loads.single.complete('spice_tls="on"\n');
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      if (find.text('SPICE TLS encryption').evaluate().isNotEmpty) break;
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    expect(find.text('SPICE TLS encryption'), findsOneWidget);
    expect(find.text('on'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ipv6 loads into the network section dropdown', (tester) async {
    final store = _Store();
    await open(tester, store);
    store.loads.single.complete('ipv6="on"\n');
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      if (find.text('IPv6 (user networking)').evaluate().isNotEmpty) {
        break;
      }
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    expect(find.text('IPv6 (user networking)'), findsOneWidget);
    expect(find.text('on'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  // NET-04: the internal segment field lists the other library VMs
  // that join the same segment — primary network key and
  // extra_nics rows both count.
  testWidgets('internal segment lists member VMs', (tester) async {
    final store = _Store();
    await open(
      tester,
      store,
      library: const [
        LibraryMachine(
          name: 'peer',
          confPath: '/x/peer.conf',
          state: 'stopped',
          values: {'network': 'internal:lab'},
        ),
        LibraryMachine(
          name: 'via-nic',
          confPath: '/x/via.conf',
          state: 'stopped',
          values: {'network': 'user', 'extra_nics': '("user" "internal:lab")'},
        ),
        LibraryMachine(
          name: 'other-seg',
          confPath: '/x/other.conf',
          state: 'stopped',
          values: {'network': 'internal:prod'},
        ),
      ],
    );
    store.loads.single.complete('network="internal:lab"\n');
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      if (find.textContaining('On "lab"').evaluate().isNotEmpty) break;
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('peer'), findsOneWidget);
    expect(find.textContaining('via-nic'), findsOneWidget);
    expect(find.textContaining('other-seg'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // NET-02/03: network="qenet:<name>" is a first-class managed mode —
  // the picker shows it (not "Bridged"), the name field edits the
  // suffix, and peer VMs on the same net are listed as members.
  testWidgets('qenet network is a managed mode', (tester) async {
    final store = _Store();
    await open(
      tester,
      store,
      library: const [
        LibraryMachine(
          name: 'peer',
          confPath: '/x/peer.conf',
          state: 'stopped',
          values: {'network': 'qenet:lan1'},
        ),
        LibraryMachine(
          name: 'elsewhere',
          confPath: '/x/else.conf',
          state: 'stopped',
          values: {'network': 'qenet:other'},
        ),
      ],
    );
    store.loads.single.complete('network="qenet:lan1"\n');
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      if (find.text('Managed network name').evaluate().isNotEmpty) break;
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    expect(find.text('Managed network name'), findsOneWidget);
    expect(find.text('lan1'), findsWidgets);
    // Peer on the same managed net is listed; a different net is not.
    expect(find.textContaining('peer'), findsOneWidget);
    expect(find.textContaining('elsewhere'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('vlan field validates 1-4094 and saves to conf', (tester) async {
    final store = _Store();
    await open(tester, store);
    store.loads.single.complete('network="qenet:lan1"\n');
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      if (find.text('VLAN ID (managed network)').evaluate().isNotEmpty) break;
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    expect(find.text('VLAN ID (managed network)'), findsOneWidget);
    final field = find.descendant(
      of: find.widgetWithText(TextFormField, 'VLAN ID (managed network)'),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, '5000');
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter an 802.1Q VLAN ID between 1 and 4094'),
      findsWidgets,
    );
    expect(store.saves, isEmpty);
    // The error SnackBar lingers ~4s over the bottom Save button —
    // let it run out before the second attempt.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.enterText(field, '42');
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    // _save() round-trips through loadRaw — feed the pending load.
    store.loads.last.complete('network="qenet:lan1"\n');
    await tester.pumpAndSettle();
    // QGUI-P0-027: the media-less fixture trips the semantic validation
    // warning before the write — accept it.
    await tester.tap(find.text('Save anyway'));
    await tester.pumpAndSettle();
    expect(store.saves.last, contains('vlan="42"'));
    expect(tester.takeException(), isNull);
  });

  // The ExtraNicsEditor rejects an empty bridge: mode, but _validateKey
  // — the save-path backstop — only checked startsWith('bridge:'), so
  // a conf carrying extra_nics=("bridge:") saved silently while the
  // editor would flag the same value on reopen.
  testWidgets('empty bridge mode in extra_nics is rejected on save', (
    tester,
  ) async {
    final store = _Store();
    await open(tester, store);
    store.loads.single.complete(
      'network="qenet:lan1"\nextra_nics=("bridge:")\n',
    );
    await tester.pumpAndSettle();
    // The lazy ListView only builds the Network section once it is in
    // view — VLAN sits in the same section as extra_nics, so reaching
    // it builds both controllers.
    for (var i = 0; i < 10; i++) {
      if (find.text('VLAN ID (managed network)').evaluate().isNotEmpty) {
        break;
      }
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    final field = find.descendant(
      of: find.widgetWithText(TextFormField, 'VLAN ID (managed network)'),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, '42');
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    // Validation fails before the round-trip loadRaw — only feed the
    // second load if the save actually got that far.
    if (store.loads.length > 1) {
      store.loads.last.complete(
        'network="qenet:lan1"\nextra_nics=("bridge:")\n',
      );
    }
    await tester.pumpAndSettle();
    expect(store.saves, isEmpty);
    expect(find.textContaining('invalid value'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reload from disk resyncs stale field values', (tester) async {
    final store = _Store();
    await open(tester, store);
    store.loads.single.complete('network="qenet:lan1"\nvlan="10"\n');
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      if (find.text('VLAN ID (managed network)').evaluate().isNotEmpty) {
        break;
      }
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    final field = find.descendant(
      of: find.widgetWithText(TextFormField, 'VLAN ID (managed network)'),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, '42');
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    // An external edit lands between the dirty check and the save —
    // the conflict dialog offers "Reload from disk".
    store.loads.last.complete('network="qenet:lan1"\nvlan="99"\n');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reload from disk'));
    await tester.pump();
    store.loads.last.complete('network="qenet:lan1"\nvlan="99"\n');
    await tester.pumpAndSettle();
    // The reload scrolls the lazy ListView back to the top — jump to
    // the field again before reading it.
    for (var i = 0; i < 10; i++) {
      if (find.text('VLAN ID (managed network)').evaluate().isNotEmpty) {
        break;
      }
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    // The field must show the disk value — _load() refreshed _rawLines
    // but the controller kept the stale edit, so a later save would
    // have rewritten the value the user chose to discard.
    expect(tester.widget<EditableText>(field).controller.text, '99');
    expect(tester.takeException(), isNull);
  });
}
