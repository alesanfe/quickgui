import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/domain/profile_validation.dart';

/// E2-T05 — contractual parity fixture. `profile_compat_cases.json` is a
/// byte-identical copy of the canonical
/// `quickemu/tools/quickprovision/testdata/compat_cases.json`; when the
/// sibling checkout exists the drift guard below fails on any divergence.
/// Each case asserts the exact ordered {code, field} sequence the Dart
/// mirror emits — the Go suite asserts the same against
/// `ValidateCheckCompatibility`.
void main() {
  final fixtureFile = File('test/fixtures/profile_compat_cases.json');
  final fx = jsonDecode(fixtureFile.readAsStringSync()) as Map<String, dynamic>;
  final cases = (fx['cases'] as List).cast<Map<String, dynamic>>();

  AutomationCheck checkFrom(Map<String, dynamic> c) => AutomationCheck(
    name: (c['name'] as String?) ?? 'fixture',
    type: (c['type'] as String?) ?? '',
    run: (c['run'] as String?) ?? '',
    expect: (c['expect'] as String?) ?? '',
    service: (c['service'] as String?) ?? '',
    state: (c['state'] as String?) ?? '',
    path: (c['path'] as String?) ?? '',
    contains: (c['contains'] as String?) ?? '',
    mode: (c['mode'] as String?) ?? '',
    host: (c['host'] as String?) ?? '',
    port: (c['port'] as num?)?.toInt() ?? 0,
    url: (c['url'] as String?) ?? '',
    package: (c['package'] as String?) ?? '',
    process: (c['process'] as String?) ?? '',
    bin: (c['bin'] as String?) ?? '',
    derive: (c['derive'] as String?) ?? '',
    metric: (c['metric'] as String?) ?? '',
    op: (c['op'] as String?) ?? '',
    metricValue: (c['value'] as num?)?.toDouble() ?? 0,
    platforms: (c['platforms'] as List?)?.cast<String>() ?? const [],
    severity: (c['severity'] as String?) ?? '',
    timeoutSec: (c['timeoutSec'] as num?)?.toInt() ?? 0,
    retries: (c['retries'] as num?)?.toInt() ?? 0,
  );

  group('compat_cases.json parity', () {
    for (final c in cases) {
      test(c['name'] as String, () {
        final index = (c['index'] as num).toInt();
        final issues = checkCompatibilityIssues(
          checkFrom(c['check'] as Map<String, dynamic>),
          index,
        );
        final want = (c['want'] as List).cast<Map<String, dynamic>>();
        expect(
          issues.map((i) => {'code': i.code, 'field': i.field}).toList(),
          want.map((w) => {'code': w['code'], 'field': w['field']}).toList(),
        );
      });
    }

    test('fixture exercises every shared code', () {
      final seen = <String>{
        for (final c in cases)
          for (final w in (c['want'] as List).cast<Map<String, dynamic>>())
            w['code'] as String,
      };
      expect(
        seen,
        containsAll([
          codeExpectSilentCheck,
          codeUnknownPlatform,
          codeUnknownCheckType,
          codeInvalidField,
        ]),
      );
    });

    test('sibling Go fixture is byte-identical when present', () {
      final sibling = File(
        '../quickemu/tools/quickprovision/testdata/compat_cases.json',
      );
      if (!sibling.existsSync()) return; // standalone quickgui checkout
      expect(
        sibling.readAsBytesSync(),
        fixtureFile.readAsBytesSync(),
        reason:
            'compat_cases.json drifted — update both '
            'quickemu/tools/quickprovision/testdata/ and '
            'quickgui/test/fixtures/ together',
      );
    });
  });

  // Mirror drift the fixture does not cover: dns answer probes DO
  // print the resolved line (validation.go keeps it out of
  // silentCheckTypes), and tls/banner joined the engine's closed
  // type enum — the mirror must not reject what the engine accepts.
  group('mirror parity — engine-accepted forms', () {
    test('dns is not silent — expect stays legal', () {
      final issues = checkCompatibilityIssues(
        const AutomationCheck(
          name: 'dns-pins',
          type: 'dns',
          expect: '192.0.2.1',
        ),
        0,
      );
      expect(issues, isEmpty);
    });

    test('tls and banner are known check types', () {
      for (final type in ['tls', 'banner']) {
        expect(
          checkCompatibilityIssues(AutomationCheck(name: 'x', type: type), 0),
          isEmpty,
          reason: '$type is in the engine enum',
        );
      }
    });
  });
}
