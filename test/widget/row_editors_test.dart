import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/forms/dir_list_editor.dart';
import 'package:quickgui/shared/forms/port_forward_editor.dart';
import 'package:quickgui/shared/forms/shared_dirs_editor.dart';
import 'package:quickgui/shared/forms/size_field.dart';
import 'package:quickgui/shared/forms/usb_device_editor.dart';

import '../support/harness/test_app.dart';

/// The four shared row editors were unified over RowListEditor — this
/// file pins their serialisation round-trips, validation messages and
/// add/remove wiring so the generic cannot silently regress one format.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(testApp(home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }

  group('PortForwardEditor', () {
    testWidgets('parses existing pairs and syncs edits back', (tester) async {
      final controller = TextEditingController(text: '2222:22, 8080:80');
      await pump(
        tester,
        PortForwardEditor(controller: controller, label: 'Ports'),
      );
      expect(find.byType(TextFormField), findsNWidgets(4));
      await tester.enterText(find.byType(TextFormField).at(0), '9999');
      await tester.pump();
      expect(controller.text, '9999:22, 8080:80');
    });

    testWidgets('add and remove rows update the serialised text', (
      tester,
    ) async {
      final controller = TextEditingController();
      await pump(
        tester,
        PortForwardEditor(controller: controller, label: 'Ports'),
      );
      await tester.tap(find.text('Add port forward'));
      await tester.pump();
      expect(find.byType(TextFormField), findsNWidgets(2));
      await tester.enterText(find.byType(TextFormField).at(0), '2222');
      await tester.enterText(find.byType(TextFormField).at(1), '22');
      await tester.pump();
      expect(controller.text, '2222:22');
      await tester.tap(find.byTooltip('Remove rule'));
      await tester.pump();
      expect(controller.text, '');
      expect(find.byType(TextFormField), findsNothing);
    });

    testWidgets('invalid and duplicate ports surface an error', (tester) async {
      final controller = TextEditingController(text: '2222:22, 8080:80');
      await pump(
        tester,
        PortForwardEditor(controller: controller, label: 'Ports'),
      );
      expect(find.byIcon(Icons.error_outline), findsNothing);
      await tester.enterText(find.byType(TextFormField).at(0), 'abc');
      await tester.pump();
      expect(find.textContaining('1 to 65535'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(0), '8080');
      await tester.pump();
      expect(find.textContaining('Duplicate host port'), findsOneWidget);
    });
  });

  group('UsbDeviceEditor', () {
    testWidgets('parses pairs and validates hex IDs', (tester) async {
      final controller = TextEditingController(text: '046d:c52b');
      await pump(tester, UsbDeviceEditor(controller: controller, label: 'USB'));
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(find.byIcon(Icons.error_outline), findsNothing);
      await tester.enterText(find.byType(TextFormField).at(0), 'xyz');
      await tester.pump();
      expect(find.textContaining('4-digit hexadecimal'), findsOneWidget);
    });

    testWidgets('detect action appends the picked device', (tester) async {
      final controller = TextEditingController();
      await pump(
        tester,
        UsbDeviceEditor(
          controller: controller,
          label: 'USB',
          detectDevices: () async => [
            (vendorId: '046d', productId: 'c52b', label: 'Logitech mouse'),
          ],
        ),
      );
      await tester.tap(find.text('Detect on this host'));
      await tester.pumpAndSettle();
      expect(find.text('Logitech mouse'), findsOneWidget);
      await tester.tap(find.text('Logitech mouse'));
      await tester.pumpAndSettle();
      expect(controller.text, '046d:c52b');
    });
  });

  group('SharedDirsEditor', () {
    testWidgets('zips two controllers and syncs both on edit', (tester) async {
      final dirs = TextEditingController(text: '/tmp/a');
      final tags = TextEditingController(text: 'media');
      await pump(
        tester,
        SharedDirsEditor(dirsController: dirs, tagsController: tags),
      );
      expect(find.byType(TextFormField), findsNWidgets(2));

      await tester.tap(find.text('Add shared directory'));
      await tester.pump();
      await tester.enterText(find.byType(TextFormField).at(2), '/tmp/b');
      await tester.enterText(find.byType(TextFormField).at(3), 'docs');
      await tester.pump();
      expect(dirs.text, '/tmp/a /tmp/b');
      expect(tags.text, 'media docs');
    });

    testWidgets('a dir without tag surfaces an error', (tester) async {
      final dirs = TextEditingController(text: '/tmp');
      final tags = TextEditingController();
      await pump(
        tester,
        SharedDirsEditor(dirsController: dirs, tagsController: tags),
      );
      expect(
        find.text('Every shared directory needs a mount tag'),
        findsOneWidget,
      );
    });

    testWidgets('a row directory with a space is rejected — the conf '
        'format cannot represent it', (tester) async {
      // share_dirs is space-separated upstream: a picked path like
      // "/mnt/my share" entered in a row serialises ambiguously and
      // the backend splits it into two bogus entries. DirListEditor
      // already rejects spaces; the paired editor must too.
      final spaced = Directory.systemTemp.createTempSync('qg share');
      addTearDown(() => spaced.deleteSync(recursive: true));
      await pump(
        tester,
        SharedDirsEditor(
          dirsController: TextEditingController(),
          tagsController: TextEditingController(),
        ),
      );
      await tester.tap(find.text('Add shared directory'));
      await tester.pump();
      await tester.enterText(find.byType(TextFormField).at(0), spaced.path);
      await tester.enterText(find.byType(TextFormField).at(1), 'media');
      await tester.pump();
      expect(
        find.text('Directory paths cannot contain spaces'),
        findsOneWidget,
      );
    });
  });

  group('SizeField', () {
    testWidgets('a conf unit outside the preset list is kept, not swapped', (
      tester,
    ) async {
      // ram="1T" / disk_size="512K" are valid conf values ([KMGTP]) but
      // the field only offers G/M — forcing units.first displayed
      // "1 G"/"512 G" and the next save rewrote the size by orders of
      // magnitude. Unknown units must stay selectable like
      // ViewerSelector's unknown viewers.
      final controller = TextEditingController(text: '1T');
      await pump(tester, SizeField(controller: controller, label: 'Size'));
      // The unit dropdown shows T — the amount field keeps 1.
      expect(find.text('T'), findsOneWidget);
      expect(controller.text, '1T');
      final amount = tester.widget<TextFormField>(find.byType(TextFormField));
      expect(amount.controller!.text, '1');
    });

    testWidgets('picking a preset unit rewrites the bound value', (
      tester,
    ) async {
      final controller = TextEditingController(text: '512K');
      await pump(tester, SizeField(controller: controller, label: 'Size'));
      await tester.tap(find.text('K'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('G').last);
      await tester.pumpAndSettle();
      expect(controller.text, '512G');
    });
  });

  group('DirListEditor', () {
    testWidgets('syncs the space-separated list', (tester) async {
      final controller = TextEditingController(text: '/tmp');
      await pump(tester, DirListEditor(controller: controller));
      await tester.tap(find.text('Add directory'));
      await tester.pump();
      await tester.enterText(find.byType(TextFormField).at(1), '/var');
      await tester.pump();
      expect(controller.text, '/tmp /var');
    });

    testWidgets('rejects paths with spaces', (tester) async {
      final controller = TextEditingController();
      await pump(tester, DirListEditor(controller: controller));
      await tester.tap(find.text('Add directory'));
      await tester.pump();
      await tester.enterText(find.byType(TextFormField), '/has space/dir');
      await tester.pump();
      expect(
        find.text('Directory paths cannot contain spaces'),
        findsOneWidget,
      );
    });
  });
}
