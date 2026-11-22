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

/// E13 automated half of the WCAG desktop audit: Flutter's built-in
/// guideline checkers (contrast, labelled tap targets, tap-target
/// size) run against the screens that gained interactive chrome in
/// E9 — facet chips, sort toggle, search and empty states. The
/// interactive AT-SPI/Orca pass stays scripted in
/// docs/accessibility/orca-verification.md.
void main() {
  setUpAll(() async {
    await TestLocalizationsDelegate.preload();
  });

  Version version(String name, [List<String> options = const []]) {
    final v = Version(name);
    for (final o in options) {
      v.options.add(Option(o, 'quickget'));
    }
    return v;
  }

  OperatingSystem osWith(List<Version> versions) {
    final os = OperatingSystem('Test OS', 'testos');
    os.versions.addAll(versions);
    return os;
  }

  CatalogSystemMetadata metadata(Map<String, List<String>> tags) {
    const evidence = CatalogEvidence(
      source: 'test declaration',
      kind: CatalogEvidenceKind.backend,
    );
    return CatalogSystemMetadata(
      family: OsFamily.linux,
      artifacts: [
        for (final e in tags.entries)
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

  Future<void> pumpVersions(
    WidgetTester tester,
    OperatingSystem os, {
    CatalogSystemMetadata? meta,
  }) async {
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

  group('WCAG automated guidelines — selection chrome', () {
    testWidgets('VersionSelection meets contrast + labelled targets', (
      tester,
    ) async {
      await pumpVersions(
        tester,
        osWith([
          version('12.0', ['GNOME', 'Live']),
          version('11.0', ['KDE']),
          version('10.0-LTS'),
        ]),
      );

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });

    testWidgets('VersionSelection tap targets meet WCAG 2.5.8 (24px)', (
      tester,
    ) async {
      await pumpVersions(
        tester,
        osWith([
          version('12.0', ['GNOME']),
          version('11.0', ['KDE']),
        ]),
      );

      // WCAG 2.2 SC 2.5.8 AA floor is 24×24 CSS px — the bar this
      // desktop app commits to (docs/accessibility/README.md). The
      // stricter 44pt/48dp Apple/Material touch guidelines are
      // mobile-HIG targets, out of scope for a pointer-driven desktop
      // UI; compact chips measure 40dp and pass the WCAG floor.
      for (final element in tester.elementList(
        find.byWidgetPredicate(
          (w) =>
              w is FilterChip ||
              w is IconButton ||
              w is ListTile ||
              w is TextButton,
        ),
      )) {
        final size = tester.getSize(find.byWidget(element.widget));
        expect(
          size.width >= 24 && size.height >= 24,
          isTrue,
          reason: '${element.widget.runtimeType} tap target $size < 24px',
        );
      }
    });

    testWidgets('OptionSelection facet chips meet label + contrast', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        testApp(
          home: OptionSelection(
            version('22.04', ['GNOME', 'KDE Plasma', 'Minimal']),
            metadata: metadata({
              'GNOME': ['gnome', 'desktop'],
              'KDE Plasma': ['kde-plasma', 'desktop'],
              'Minimal': ['minimal', 'server'],
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      // Facet chips must expose selected state to AT — FilterChip
      // does this natively; pin it so a custom chip can't regress.
      final chip = tester.widget<FilterChip>(find.byType(FilterChip).first);
      expect(chip.selected, isFalse);
    });
  });
}
