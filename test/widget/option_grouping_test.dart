import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/presentation/option_selection.dart';

import '../support/harness/test_app.dart';

Map<String, Object?> _detail({
  required String familyName,
  required String releaseDate,
  required String uiTypes,
  required String bootScript,
  String? osName,
  String? sourceUrl,
  bool shots = false,
  String? releaseLevel,
}) => {
  'name': osName ?? familyName,
  'release_date': releaseDate,
  'ui_types': uiTypes,
  'boot_script': bootScript,
  'release_level': ?releaseLevel,
  'orig_source_url': ?sourceUrl,
  'deb_shots': ?(shots ? 1 : null),
  'os': {
    'name': osName ?? familyName,
    'family_name': familyName,
    'is_os': true,
  },
};

Option _machine(
  String slug, {
  required String familyName,
  required String releaseDate,
  required String uiTypes,
  required String bootScript,
  String? osName,
  String? sourceUrl,
  bool shots = false,
  String? releaseLevel,
}) => Option(
  slug,
  'quickget',
  detail: _detail(
    familyName: familyName,
    releaseDate: releaseDate,
    uiTypes: uiTypes,
    bootScript: bootScript,
    osName: osName,
    sourceUrl: sourceUrl,
    shots: shots,
    releaseLevel: releaseLevel,
  ),
);

Version _vomLikeVersion() {
  final v = Version('latest');
  v.options.addAll([
    _machine(
      'freebsd-4.7',
      familyName: 'BSD',
      osName: 'FreeBSD',
      releaseDate: '2003-01-01',
      uiTypes: 'cli, gui',
      bootScript: 'qemu_hd',
      sourceUrl: 'https://archive.org/x',
      shots: true,
    ),
    _machine(
      'netbsd-1.6',
      familyName: 'BSD',
      osName: 'NetBSD',
      releaseDate: '2002-09-01',
      uiTypes: 'cli',
      bootScript: 'qemu_hd',
    ),
    _machine(
      'windows-95',
      familyName: '86/PC/MS-DOS and compatible',
      osName: 'Windows 9x',
      releaseDate: '1995-08-24',
      uiTypes: 'cli, gui/desktop',
      bootScript: '86box',
      releaseLevel: 'stable',
    ),
    _machine(
      'ms-dos-6.22',
      familyName: '86/PC/MS-DOS and compatible',
      osName: 'MS-DOS',
      releaseDate: '1994-01-01',
      uiTypes: 'cli',
      bootScript: 'qemu_fd',
    ),
    _machine(
      'plan9-9front',
      familyName: 'Plan 9-like',
      osName: 'Plan 9',
      releaseDate: '2016-01-01',
      uiTypes: 'cli, gui',
      bootScript: 'qemu_hd',
    ),
    _machine(
      'xv6',
      familyName: 'Other OSes',
      osName: 'xv6',
      releaseDate: '2006-01-01',
      uiTypes: 'cli',
      bootScript: 'qemu_hd',
      releaseLevel: 'beta',
    ),
  ]);
  return v;
}

Future<void> _pump(WidgetTester tester, Version v) async {
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(testApp(home: OptionSelection(v)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await TestLocalizationsDelegate.preload();
  });

  testWidgets('rich options render grouped by family by default', (
    tester,
  ) async {
    await _pump(tester, _vomLikeVersion());

    // Group-by control and filter button are present.
    expect(find.text('Group'), findsOneWidget);
    expect(find.byIcon(Icons.filter_list), findsOneWidget);

    // Family section headers with counts.
    expect(find.text('BSD'), findsOneWidget);
    expect(find.text('86/PC/MS-DOS and compatible'), findsOneWidget);
    expect(find.text('Plan 9-like'), findsOneWidget);
    expect(find.text('Other OSes'), findsOneWidget);

    // All six machines still listed.
    for (final slug in [
      'freebsd-4.7',
      'netbsd-1.6',
      'windows-95',
      'ms-dos-6.22',
      'plan9-9front',
      'xv6',
    ]) {
      expect(find.text(slug), findsOneWidget);
    }
  });

  testWidgets('group-by era regroups into decade sections', (tester) async {
    await _pump(tester, _vomLikeVersion());

    await tester.tap(find.text('Era'));
    await tester.pumpAndSettle();

    expect(find.text('1990s'), findsOneWidget);
    expect(find.text('2000s'), findsOneWidget);
    expect(find.text('2010s'), findsOneWidget);
    // Family headers gone.
    expect(find.text('BSD'), findsNothing);
  });

  testWidgets('group header toggles collapse', (tester) async {
    await _pump(tester, _vomLikeVersion());

    // BSD group has 2 machines; collapse it.
    await tester.tap(find.text('BSD'));
    await tester.pumpAndSettle();
    expect(find.text('freebsd-4.7'), findsNothing);
    expect(find.text('netbsd-1.6'), findsNothing);
    // Other groups unaffected.
    expect(find.text('windows-95'), findsOneWidget);
  });

  testWidgets('advanced filter narrows by family and screenshot', (
    tester,
  ) async {
    await _pump(tester, _vomLikeVersion());

    await tester.tap(find.byIcon(Icons.filter_list));
    await tester.pumpAndSettle();

    // The sheet lists family chips — pick BSD.
    await tester.tap(find.widgetWithText(FilterChip, 'BSD'));
    await tester.pumpAndSettle();
    // And require screenshots (only freebsd-4.7 has them).
    await tester.tap(find.text('Only with screenshots'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    // Only freebsd-4.7 survives: BSD family + has screenshots.
    expect(find.text('freebsd-4.7'), findsOneWidget);
    expect(find.text('netbsd-1.6'), findsNothing);
    expect(find.text('windows-95'), findsNothing);
    // Filter badge shows 2 active constraints (1 family + 1 toggle).
    expect(find.text('2'), findsWidgets);
  });

  testWidgets('period-emulator machines carry a warning badge', (tester) async {
    await _pump(tester, _vomLikeVersion());

    // Only windows-95 boots under 86box — exactly one badge.
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  testWidgets('detail-less options keep the flat ungrouped list', (
    tester,
  ) async {
    final v = Version('latest');
    v.options.addAll([Option('alpha', 'quickget'), Option('beta', 'quickget')]);
    await _pump(tester, v);

    // No group toolbar, no headers — just the two flat cards.
    expect(find.text('Group'), findsNothing);
    expect(find.byIcon(Icons.filter_list), findsNothing);
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('beta'), findsOneWidget);
  });
}
