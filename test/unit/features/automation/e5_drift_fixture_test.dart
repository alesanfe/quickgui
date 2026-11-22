import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/domain/dev_purposes.dart';
import 'package:quickgui/features/automation/domain/guest_platforms.dart';

/// E5-T02/T03 — contractual drift fixtures. Both JSON files are
/// byte-identical copies of the canonical quickemu testdata; the
/// sibling-checkout guard fails on divergence. Each case asserts the
/// Dart mirror produces the engine's answer.
void main() {
  Map<String, dynamic> fixture(String path) =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

  void expectSiblingIdentical(String local, String sibling) {
    final f = File(sibling);
    if (!f.existsSync()) return; // standalone quickgui checkout
    expect(
      f.readAsBytesSync(),
      File(local).readAsBytesSync(),
      reason:
          'fixture drifted — update quickemu/tools/quickprovision/'
          ' testdata/ and quickgui/test/fixtures/ together',
    );
  }

  group('guest_platform_cases.json', () {
    final fx = fixture('test/fixtures/guest_platform_cases.json');
    final cases = (fx['cases'] as List).cast<Map<String, dynamic>>();

    for (final c in cases) {
      test('guestPlatformFor(${c['os']}) → ${c['want']}', () {
        expect(guestPlatformFor('${c['os']}'), c['want']);
      });
    }

    test('every engine osFamilies key is covered', () {
      // The Dart map is the mirror — assert its keys equal the
      // fixture's osFamilies-derived cases (non-fallback rows).
      final fixtureOs = cases.map((c) => '${c['os']}').toSet();
      for (final code in osFamilyPlatforms.keys) {
        expect(
          fixtureOs,
          contains(code),
          reason: 'osFamilies key $code missing from fixture',
        );
      }
    });

    test('sibling Go fixture is byte-identical when present', () {
      expectSiblingIdentical(
        'test/fixtures/guest_platform_cases.json',
        '../quickemu/tools/quickprovision/testdata/'
            'guest_platform_cases.json',
      );
    });
  });

  group('dev_purposes.json', () {
    final fx = fixture('test/fixtures/dev_purposes.json');
    final rows = (fx['purposes'] as List).cast<Map<String, dynamic>>();
    final byId = {for (final p in devPurposes) p.id: p};

    test('catalogue ids match exactly', () {
      final fixtureIds = rows.map((r) => '${r['id']}').toSet();
      expect(devPurposeIds, fixtureIds);
    });

    for (final r in rows) {
      test('purpose ${r['id']} floors/env match engine', () {
        final p = byId['${r['id']}'];
        expect(p, isNotNull, reason: 'missing DevPurpose ${r['id']}');
        expect(p!.minCpus, r['minCpus']);
        expect(p.minGiB, r['minGiB']);
        final wantEnv = (r['needsEnv'] as List).map((e) => '$e').toList()
          ..sort();
        final gotEnv = [...p.needsEnv]..sort();
        expect(gotEnv, wantEnv);
      });
    }

    test('sibling Go fixture is byte-identical when present', () {
      expectSiblingIdentical(
        'test/fixtures/dev_purposes.json',
        '../quickemu/tools/quickprovision/testdata/purpose_catalogue.json',
      );
    });
  });
}
