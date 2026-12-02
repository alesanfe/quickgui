import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/create/presentation/create_page.dart';
import 'package:quickgui/features/machines/presentation/details/vm_console_page.dart';
import 'package:quickgui/infrastructure/vnc/ppm.dart';
import 'package:quickgui/features/machines/presentation/details/vm_details_pane.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/widgets/shortcuts_dialog.dart';

import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

import 'package:quickgui/features/machines/application/ports/proc.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  group('dropKindFor', () {
    test('routes each supported extension', () {
      expect(dropKindFor('/x/win.iso'), 'image');
      expect(dropKindFor('/x/disk.qcow2'), 'image');
      expect(dropKindFor('/x/disk.vmdk'), 'image');
      expect(dropKindFor('/x/vm.conf'), 'conf');
      expect(dropKindFor('/x/vm.tar.gz'), 'archive');
      expect(dropKindFor('/x/vm.tgz'), 'archive');
      expect(dropKindFor('/x/readme.txt'), 'unsupported');
      expect(dropKindFor('/x/noext'), 'unsupported');
    });
  });

  group('decodePpm', () {
    test('decodes a P6 framebuffer', () async {
      // 2x2 red image
      final header = 'P6\n2 2\n255\n'.codeUnits;
      final px = List<int>.filled(12, 200);
      final image = await decodePpm(Uint8List.fromList([...header, ...px]));
      expect(image, isNotNull);
      expect(image!.width, 2);
      expect(image.height, 2);
      image.dispose();
    });

    test('rejects garbage', () async {
      expect(await decodePpm(Uint8List.fromList('nope'.codeUnits)), isNull);
      expect(await decodePpm(Uint8List(0)), isNull);
    });

    test('reads pixels after a standard maxval header', () async {
      // QEMU screendump emits 'P6\n<w> <h>\n255\n' — the maxval token
      // must be consumed or every RGB triplet shifts (regression:
      // live thumbnails, the console screendump fallback and the
      // details-pane screenshot all showed corrupted colors).
      final ppm = Uint8List.fromList([
        ...'P6\n2 1\n255\n'.codeUnits,
        255,
        0,
        0,
        0,
        255,
        0,
      ]);
      final image = await decodePpm(ppm);
      expect(image, isNotNull);
      final px = await image!.toByteData();
      image.dispose();
      expect(px, isNotNull);
      // px0 = red, px1 = green, RGBA order.
      expect(px!.getUint8(0), 255);
      expect(px.getUint8(1), 0);
      expect(px.getUint8(2), 0);
      expect(px.getUint8(4), 0);
      expect(px.getUint8(5), 255);
      expect(px.getUint8(6), 0);
    });
  });

  group('VmDetailsPane screenshot', () {
    testWidgets('a stale screenshot load cannot overwrite the new vmDir', (
      tester,
    ) async {
      final tmp = Directory.systemTemp.createTempSync('vg-pane');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final dirA = Directory(p.join(tmp.path, 'vm-a'))..createSync();
      final dirB = Directory(p.join(tmp.path, 'vm-b'))..createSync();
      // 2048x1536 P6 — decodePpm's engine roundtrip keeps vm-a's load
      // in flight across the vmDir swap below.
      const w = 2048;
      const h = 1536;
      final ppm = BytesBuilder()..add('P6\n$w $h\n255\n'.codeUnits);
      ppm.add(Uint8List(w * h * 3));
      File(p.join(dirA.path, 'vm-a-20240101-120000.ppm'))
          .writeAsBytesSync(ppm.takeBytes());

      Widget pane(String dir) => ProviderScope(
        child: testApp(
          home: Scaffold(
            body: VmDetailsPane(
              name: 'x',
              state: 'stopped',
              conf: const {},
              vmDir: dir,
            ),
          ),
        ),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(pane(dirA.path));
        // vm-b has no screenshots — its load resolves to null fast,
        // then vm-a's in-flight decode must NOT overwrite it.
        await tester.pumpWidget(pane(dirB.path));
        await Future<void>.delayed(const Duration(seconds: 1));
      });
      await tester.pumpAndSettle();
      expect(find.byType(RawImage), findsNothing);
    });

    testWidgets('a corrupt screenshot degrades to the placeholder', (
      tester,
    ) async {
      final tmp = Directory.systemTemp.createTempSync('vg-pane-corrupt');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final dir = Directory(p.join(tmp.path, 'vm1'))..createSync();
      // Truncated PNG — the codec rejects it. decodeImageFromList
      // swallows codec errors, so the load must not rely on it.
      File(p.join(dir.path, 'vm1-20240101-120000.png'))
          .writeAsBytesSync(const [0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);

      await tester.pumpWidget(
        ProviderScope(
          child: testApp(
            home: Scaffold(
              body: VmDetailsPane(
                name: 'vm1',
                state: 'stopped',
                conf: const {},
                vmDir: dir.path,
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(RawImage), findsNothing);
    });
  });

  group('VmConsolePage', () {
    testWidgets('stopped VM shows offline state and disables input', (
      tester,
    ) async {
      final backend = FakeVirtualizationBackend()
        ..lastActionResult = const ProcResult(1, '', 'VM_MUST_BE_RUNNING');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [backendProvider.overrideWithValue(backend)],
          child: testApp(
            home: const VmConsolePage(vm: 'x', confPath: '/tmp/x.conf'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('not running'), findsWidgets);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.enabled, isFalse);
    });
  });

  group('ShortcutsDialog', () {
    testWidgets('lists the documented bindings', (tester) async {
      await tester.pumpWidget(testApp(home: const ShortcutsDialog()));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ctrl+1'), findsOneWidget);
      expect(find.textContaining('Ctrl+F'), findsOneWidget);
      // 'Esc' binds twice — app-level cancel and console fullscreen exit.
      expect(find.textContaining('Esc'), findsNWidgets(2));
      expect(find.textContaining('F1'), findsWidgets);
    });
  });

  group('live regions', () {
    testWidgets('details pane state chip is a live region', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            vmLastUsedProvider('vm1').overrideWith((ref) async => null),
          ],
          child: testApp(
            home: const Scaffold(
              body: VmDetailsPane(name: 'vm1', state: 'running', conf: {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final semantics = tester.widgetList<Semantics>(
        find.byWidgetPredicate(
          (w) => w is Semantics && (w.properties.liveRegion ?? false),
        ),
      );
      expect(semantics, isNotEmpty);
    });
  });

  // Keyboard/focus traversal — the AT contract requires every action
  // reachable without a pointer.
  group('keyboard traversal', () {
    testWidgets('Tab moves focus through console input and buttons', (
      tester,
    ) async {
      final backend = FakeVirtualizationBackend()
        ..lastActionResult = const ProcResult(1, '', 'VM_MUST_BE_RUNNING');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [backendProvider.overrideWithValue(backend)],
          child: testApp(
            home: const VmConsolePage(vm: 'x', confPath: '/tmp/x.conf'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      var moved = 0;
      String? last;
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final node = FocusManager.instance.primaryFocus;
        final desc = node?.toStringShort() ?? '';
        if (desc != last) moved++;
        last = desc;
      }
      // Focus must actually travel — a broken traversal keeps the same node.
      expect(moved, greaterThan(2));
      expect(FocusManager.instance.primaryFocus, isNotNull);
    });

    testWidgets('Escape dismisses the shortcuts dialog', (tester) async {
      await tester.pumpWidget(
        testApp(
          home: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const ShortcutsDialog(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(ShortcutsDialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ShortcutsDialog), findsNothing);
    });
  });

  // AT-SPI semantic contract — what Orca/voiceover must observe. Pins the
  // semantics properties that accessibility tools consume.
  group('AT-SPI contract', () {
    testWidgets('state chip exposes live region semantics', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            vmLastUsedProvider('vm1').overrideWith((ref) async => null),
          ],
          child: testApp(
            home: const Scaffold(
              body: VmDetailsPane(name: 'vm1', state: 'running', conf: {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && (w.properties.liveRegion ?? false),
        ),
        findsWidgets,
      );
    });

    testWidgets('icon buttons carry button flag and a11y label', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final backend = FakeVirtualizationBackend()
        ..lastActionResult = const ProcResult(1, '', 'VM_MUST_BE_RUNNING');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [backendProvider.overrideWithValue(backend)],
          child: testApp(
            home: const VmConsolePage(vm: 'x', confPath: '/tmp/x.conf'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final iconButtons = find.byType(IconButton);
      expect(iconButtons, findsWidgets);
      var labelled = 0;
      final total = tester.widgetList(iconButtons).length;
      for (var i = 0; i < total; i++) {
        final node = tester.getSemantics(iconButtons.at(i));
        final data = node.getSemanticsData();
        if (data.flagsCollection.isButton &&
            (data.label.isNotEmpty || data.tooltip.isNotEmpty)) {
          labelled++;
        }
      }
      // Every icon button Orca can reach must announce a purpose.
      expect(total, greaterThan(0));
      expect(labelled, total);
      semantics.dispose();
    });

    testWidgets('console text input is a focusable text field', (tester) async {
      final backend = FakeVirtualizationBackend()
        ..lastActionResult = const ProcResult(1, '', 'VM_MUST_BE_RUNNING');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [backendProvider.overrideWithValue(backend)],
          child: testApp(
            home: const VmConsolePage(vm: 'x', confPath: '/tmp/x.conf'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byWidgetPredicate((w) => w is EditableText), findsOneWidget);
    });
  });
}
