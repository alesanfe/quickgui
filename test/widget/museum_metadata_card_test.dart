import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:quickgui/features/create/presentation/museum_metadata_card.dart';

import '../support/harness/test_app.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  Map<String, dynamic> vomDetail({
    String bootScript = 'qemu_hd',
    String? source,
    int? size,
    int debShots = 0,
    int webShots = 0,
  }) => {
    'name': 'Xv6',
    'version': '11th Edition',
    'release_date': '2024-01-15',
    'boot_script': bootScript,
    'ui_types': 'cli',
    'orig_source_url': source,
    'size': ?size,
    'deb_shots': debShots,
    'screenshots': [for (var i = 0; i < webShots; i++) 'https://x/$i.png'],
    'os': {'name': 'Xv6', 'family_name': 'Unix-like'},
  };

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(testApp(home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }

  testWidgets('a non-finite catalog size cannot crash the build', (
    tester,
  ) async {
    // catalog.json is served over the network — a poisoned/foreign
    // feed can carry `1e400`, which jsonDecode turns into Infinity;
    // num.toInt() throws UnsupportedError on it.
    final detail = jsonDecode(
      '{"name":"Xv6","size":1e400,"deb_shots":1e400,'
      '"screenshots":[],"boot_script":"qemu_hd"}',
    ) as Map<String, dynamic>;
    await pump(tester, MuseumMetadataCard(slug: 'xv6', detail: detail));
    expect(tester.takeException(), isNull);
    expect(find.text('Xv6'), findsWidgets);
  });

  testWidgets('renders museum rows for a curator edition', (tester) async {
    await pump(
      tester,
      const MuseumMetadataCard(
        slug: 'xv6',
        detail: {
          'name': 'Xv6',
          'version': '11th Edition',
          'release_date': '2024-01-15',
          'size': 7340032,
          'boot_script': 'qemu_hd',
          'ui_types': 'cli',
          'deb_shots': 2,
          'screenshots': ['https://x/1.png'],
          'os': {'name': 'Xv6'},
        },
      ),
    );

    expect(find.text('Museum metadata'), findsOneWidget);
    expect(find.text('Version'), findsOneWidget);
    expect(find.text('11th Edition'), findsOneWidget);
    expect(find.text('Release date'), findsOneWidget);
    expect(find.text('2024-01-15'), findsOneWidget);
    expect(find.text('Size'), findsOneWidget);
    expect(find.text('7.0 MB'), findsOneWidget);
    expect(find.text('Emulator'), findsOneWidget);
    expect(find.text('QEMU (qemu_hd)'), findsOneWidget);
    expect(find.text('UI types'), findsOneWidget);
    expect(find.text('cli'), findsOneWidget);
    expect(find.text('Screenshots'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('OS'), findsOneWidget);
  });

  testWidgets('suppresses the Name row when it equals the slug', (
    tester,
  ) async {
    await pump(tester, MuseumMetadataCard(slug: 'Xv6', detail: vomDetail()));
    expect(find.text('Name'), findsNothing);

    await pump(tester, MuseumMetadataCard(slug: 'xv6', detail: vomDetail()));
    expect(find.text('Name'), findsOneWidget);
  });

  testWidgets('warns when the museum targets a period emulator', (
    tester,
  ) async {
    await pump(
      tester,
      MuseumMetadataCard(
        slug: 'beos',
        detail: vomDetail(bootScript: '86box'),
      ),
    );
    expect(find.text('86Box (86box)'), findsOneWidget);
    expect(find.textContaining('This machine targets 86Box'), findsOneWidget);
  });

  testWidgets('no emulator warning for QEMU launchers', (tester) async {
    await pump(tester, MuseumMetadataCard(slug: 'xv6', detail: vomDetail()));
    expect(find.textContaining('This machine targets'), findsNothing);
  });

  testWidgets('shows a tappable original-source link', (tester) async {
    await pump(
      tester,
      MuseumMetadataCard(
        slug: 'xv6',
        detail: vomDetail(source: 'https://example.com/xv6'),
      ),
    );
    expect(find.text('Original source'), findsOneWidget);
  });

  testWidgets('renders nothing for plain catalogue editions', (tester) async {
    await pump(tester, const MuseumMetadataCard(detail: null, slug: 'x'));
    expect(find.text('Museum metadata'), findsNothing);

    await pump(
      tester,
      const MuseumMetadataCard(detail: {'foo': 'bar'}, slug: 'x'),
    );
    expect(find.text('Museum metadata'), findsNothing);
  });
}
