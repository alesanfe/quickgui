import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/presentation/catalog_labels.dart';
import 'package:quickgui/features/catalog/presentation/operating_system_selection.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';

import '../support/harness/test_app.dart';

void main() {
  setUpAll(() async {
    await TestLocalizationsDelegate.preload();
    await (FontLoader('Roboto')
          ..addFont(
            rootBundle.load(
              'packages/alchemist/assets/fonts/Roboto/Roboto-Regular.ttf',
            ),
          )
          ..addFont(
            rootBundle.load(
              'packages/alchemist/assets/fonts/Roboto/Roboto-Bold.ttf',
            ),
          ))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  final boundary = GlobalKey();

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1200, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          osCatalogueProvider.overrideWithValue(
            Future.value([
              OperatingSystem('Kali Linux', 'kali'),
              OperatingSystem('Ubuntu', 'ubuntu'),
              OperatingSystem('FreeBSD', 'freebsd'),
              OperatingSystem('Haiku', 'haiku'),
            ]),
          ),
          osIconsProvider.overrideWithValue({}),
        ],
        child: testApp(
          home: RepaintBoundary(
            key: boundary,
            child: const OperatingSystemSelection(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'catalogue exposes grouped filters without losing keyboard search',
    (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField), 'linux debian pentesting');
      await tester.pumpAndSettle();
      expect(find.text('Kali Linux'), findsOneWidget);
      expect(find.text('Ubuntu'), findsNothing);
      await tester.enterText(find.byType(TextField), 'no-such-system');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear search'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      // The card title plus its tag chips may both render "Ubuntu".
      expect(find.text('Ubuntu'), findsWidgets);
    },
  );

  testWidgets('family filter applies and clear restores every result', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Catalogue filters'));
    await tester.pumpAndSettle();
    expect(find.text('Base system'), findsOneWidget);
    expect(find.text('Download status'), findsOneWidget);
    await tester.tap(find.text('Family'));
    await tester.pumpAndSettle();
    final label = find.widgetWithText(CheckboxListTile, 'Haiku');
    await tester.scrollUntilVisible(
      label,
      160,
      scrollable: find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(label);
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(find.text('Haiku'), findsWidgets);
    expect(find.text('Kali Linux'), findsNothing);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('Kali Linux'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'all taxonomy ids have labels and category dialogs stay usable on small screens',
    (tester) async {
      await open(tester, size: const Size(380, 700));
      final context = tester.element(find.byType(OperatingSystemSelection));
      for (final id in catalogTagCategories.keys) {
        final label = catalogTagLabel(context, id);
        expect(label, isNotEmpty);
        if (id.contains('-') && !{'cloud-init', 'x86-64'}.contains(id)) {
          expect(label, isNot(id), reason: id);
        }
      }
      await tester.tap(find.text('Catalogue filters'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('catalogue visual preview', (tester) async {
    await open(tester);
    await tester.tap(find.text('Catalogue filters'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final path = Platform.environment['CATALOG_CAPTURE'];
    if (path != null) {
      await tester.runAsync(() async {
        final image =
            await (boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(path).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}
