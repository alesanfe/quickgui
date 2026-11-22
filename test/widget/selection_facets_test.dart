import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/os_family.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/presentation/option_selection.dart';
import 'package:quickgui/features/catalog/presentation/version_selection.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';

import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

Version _version(String name, [List<String> options = const []]) {
  final v = Version(name);
  for (final o in options) {
    v.options.add(Option(o, 'quickget'));
  }
  return v;
}

OperatingSystem _os(List<Version> versions) {
  final os = OperatingSystem('Test OS', 'testos');
  os.versions.addAll(versions);
  return os;
}

/// Metadata whose artifacts carry declared edition tags, the same
/// shape `catalogArtifactFromRow` produces from `--list-json`.
CatalogSystemMetadata _metadata(Map<String, List<String>> editionTags) {
  const evidence = CatalogEvidence(
    source: 'test declaration',
    kind: CatalogEvidenceKind.backend,
  );
  return CatalogSystemMetadata(
    family: OsFamily.linux,
    artifacts: [
      for (final e in editionTags.entries)
        CatalogArtifactMetadata(
          release: '22.04',
          edition: e.key,
          claims: [
            for (final tag in e.value)
              CatalogClaim(tag, evidence, release: '22.04', edition: e.key),
          ],
        ),
    ],
  );
}

void main() {
  setUpAll(() async {
    await TestLocalizationsDelegate.preload();
  });

  Future<void> pumpVersions(WidgetTester tester, OperatingSystem os) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(FakeVirtualizationBackend()),
        ],
        child: testApp(home: VersionSelection(operatingSystem: os)),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('VersionSelection facets', () {
    testWidgets('count bar, natural sort and stable default badge', (
      tester,
    ) async {
      // Backend order deliberately non-sorted; first entry is the
      // backend default regardless of display order.
      await pumpVersions(
        tester,
        _os([_version('9.7'), _version('10.0-LTS'), _version('12.1')]),
      );

      expect(find.text('3 of 3'), findsOneWidget);
      // Natural sort: 9.7 < 10.0-LTS < 12.1 (lexicographic would put
      // 10.x before 9.x).
      final titles = tester
          .widgetList<ListTile>(find.byType(ListTile))
          .map((t) => t.title is Row ? (t.title! as Row).children.first : null)
          .whereType<Text>()
          .map((t) => t.data)
          .toList();
      expect(titles, ['9.7', '10.0-LTS', '12.1']);

      // Descending sort flips order but the Default badge stays on the
      // backend-first release (9.7), not on the new first row.
      await tester.tap(find.byTooltip('Sort descending'));
      await tester.pumpAndSettle();
      expect(find.text('Default'), findsOneWidget);
      expect(find.text('10.0-LTS'), findsOneWidget);
    });

    testWidgets('LTS and editions facets combine with OR semantics', (
      tester,
    ) async {
      await pumpVersions(
        tester,
        _os([
          _version('11.0', ['GNOME']),
          _version('12.0-LTS'),
          _version('13.0'),
        ]),
      );

      await tester.tap(find.widgetWithText(FilterChip, 'LTS'));
      await tester.pumpAndSettle();
      expect(find.text('12.0-LTS'), findsOneWidget);
      expect(find.text('11.0'), findsNothing);
      expect(find.text('1 of 3'), findsOneWidget);

      // OR within the single facet dimension: LTS ∪ with-editions.
      await tester.tap(find.widgetWithText(FilterChip, 'With editions'));
      await tester.pumpAndSettle();
      expect(find.text('11.0'), findsOneWidget);
      expect(find.text('12.0-LTS'), findsOneWidget);
      expect(find.text('13.0'), findsNothing);
      expect(find.text('2 of 3'), findsOneWidget);
    });

    testWidgets('filtered-empty state offers clear; unfiltered stays honest', (
      tester,
    ) async {
      await pumpVersions(tester, _os([_version('11.0'), _version('12.0')]));
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(
        find.text('No results match the current filters.'),
        findsOneWidget,
      );
      expect(find.text('0 of 2'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('2 of 2'), findsOneWidget);
      expect(find.text('11.0'), findsOneWidget);
    });

    testWidgets('empty catalogue shows unfiltered empty state', (tester) async {
      await pumpVersions(tester, _os(const []));
      expect(find.text('Nothing to select here yet.'), findsOneWidget);
      expect(find.text('Clear filters'), findsNothing);
    });
  });

  group('OptionSelection facets', () {
    OptionSelection picker({CatalogSystemMetadata? metadata}) =>
        OptionSelection(
          _version('22.04', ['GNOME', 'Server', 'Minimal']),
          metadata: metadata,
        );

    Future<void> pumpOptions(
      WidgetTester tester,
      OptionSelection widget,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(testApp(home: widget));
      await tester.pumpAndSettle();
    }

    testWidgets('tag facets filter AND across categories, OR within', (
      tester,
    ) async {
      await pumpOptions(
        tester,
        picker(
          metadata: _metadata({
            'GNOME': ['gnome', 'live'],
            'Server': ['server'],
            'Minimal': ['minimal', 'network-installer'],
          }),
        ),
      );

      // Facet rows expose the differentiated categories.
      expect(find.text('Desktop'), findsOneWidget);
      expect(find.text('Purpose'), findsOneWidget);
      expect(find.text('Install'), findsOneWidget);
      expect(find.text('3 of 3'), findsOneWidget);

      // Desktop facet: only GNOME carries a desktop tag. Option rows
      // are ListTiles — facet chips share the same display labels, so
      // presence assertions must scope to the option list.
      Finder option(String name) => find.widgetWithText(ListTile, name);
      await tester.tap(find.widgetWithText(FilterChip, 'Gnome'));
      await tester.pumpAndSettle();
      expect(option('GNOME'), findsOneWidget);
      expect(option('Server'), findsNothing);
      expect(find.text('1 of 3'), findsOneWidget);

      // Adding an installation facet must AND: GNOME has 'live' so it
      // survives; a desktop-less installer would not.
      await tester.tap(find.widgetWithText(FilterChip, 'Live'));
      await tester.pumpAndSettle();
      expect(option('GNOME'), findsOneWidget);
      expect(find.text('1 of 3'), findsOneWidget);

      // OR within purpose: adding 'server' ANDs with the active
      // desktop/install selections — Server lacks 'gnome' and 'live',
      // so the honest result is empty, not a Server row.
      await tester.tap(find.widgetWithText(FilterChip, 'Server'));
      await tester.pumpAndSettle();
      expect(option('GNOME'), findsNothing);
      expect(option('Server'), findsNothing);
      expect(option('Minimal'), findsNothing);
      expect(find.text('0 of 3'), findsOneWidget);

      // Deselect desktop/install, then OR within purpose really does
      // union: Server ∪ Minimal both match.
      await tester.tap(find.widgetWithText(FilterChip, 'Gnome'));
      await tester.tap(find.widgetWithText(FilterChip, 'Live'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Minimal'));
      await tester.pumpAndSettle();
      expect(option('GNOME'), findsNothing);
      expect(option('Server'), findsOneWidget);
      expect(option('Minimal'), findsOneWidget);
      expect(find.text('2 of 3'), findsOneWidget);
    });

    testWidgets('sort toggles order and count tracks filters', (tester) async {
      // Seven options so the search field renders (hidden at <=6).
      await pumpOptions(
        tester,
        OptionSelection(
          _version('22.04', const [
            'GNOME',
            'Server',
            'Minimal',
            'XFCE',
            'KDE',
            'Cinnamon',
            'LXQt',
          ]),
          metadata: _metadata(const {}),
        ),
      );
      List<String> titles() => tester
          .widgetList<ListTile>(find.byType(ListTile))
          .map((t) => (t.title! as Text).data!)
          .toList();
      expect(titles(), [
        'Cinnamon',
        'GNOME',
        'KDE',
        'LXQt',
        'Minimal',
        'Server',
        'XFCE',
      ]);
      await tester.tap(find.byTooltip('Sort descending'));
      await tester.pumpAndSettle();
      expect(titles(), [
        'XFCE',
        'Server',
        'Minimal',
        'LXQt',
        'KDE',
        'GNOME',
        'Cinnamon',
      ]);
      await tester.enterText(find.byType(TextField), 'min');
      await tester.pumpAndSettle();
      expect(find.text('1 of 7'), findsOneWidget);
      expect(find.text('Minimal'), findsOneWidget);
    });

    testWidgets('no metadata hides facets and keeps legacy behaviour', (
      tester,
    ) async {
      await pumpOptions(tester, picker());
      expect(find.text('Desktop'), findsNothing);
      expect(find.text('Purpose'), findsNothing);
      expect(find.text('Install'), findsNothing);
      expect(find.text('GNOME'), findsOneWidget);
      expect(find.text('3 of 3'), findsOneWidget);
    });

    testWidgets('options empty shows unfiltered empty state', (tester) async {
      await pumpOptions(
        tester,
        OptionSelection(_version('22.04'), metadata: _metadata(const {})),
      );
      expect(find.text('Nothing to select here yet.'), findsOneWidget);
      expect(find.text('Clear filters'), findsNothing);
    });
  });
}
