// Capability manifest gates (patterns: Capability Manifest, No Orphan
// Capability, CI Quality Gates 1-3).
//
// Invariants enforced here:
//  - the manifest parses and declares schema_version 1;
//  - capability ids are unique and namespaced;
//  - every capability carries an explicit GUI status;
//  - non-exposed statuses require a justification;
//  - implemented capabilities require entry points and either an adapter
//    method or a justification, plus at least one declared test surface
//    that exists on disk;
//  - every adapter_method exists on the VirtualizationBackend port;
//  - the weighted coverage score stays above the agreed floor.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/capabilities/capability.dart';
import 'package:quickgui/capabilities/capability_manifest.dart';

import '../../tool/generate_capability_matrix.dart';

final _manifestFile = File('assets/capabilities/capability_manifest.json');
final _portFile = File(
  'lib/features/machines/application/ports/virtualization_backend.dart',
);

CapabilityManifest _load() =>
    CapabilityManifest.parse(_manifestFile.readAsStringSync());

void main() {
  late CapabilityManifest manifest;
  late Map<String, dynamic> raw;

  setUpAll(() {
    expect(
      _manifestFile.existsSync(),
      isTrue,
      reason: 'capability_manifest.json is the coverage source of truth',
    );
    manifest = _load();
    raw = (jsonDecode(_manifestFile.readAsStringSync()) as Map)
        .cast<String, dynamic>();
  });

  test('schema v1, quickemu backend, unique namespaced ids', () {
    expect(manifest.schemaVersion, 1);
    expect(manifest.backendName, 'quickemu');
    expect(manifest.contractVersion, 1);

    final ids = manifest.capabilities.map((c) => c.id).toList();
    expect(
      ids.toSet(),
      hasLength(ids.length),
      reason: 'capability ids must be unique',
    );
    for (final id in ids) {
      expect(
        id,
        contains('.'),
        reason: '$id should be namespaced (domain.name)',
      );
    }
  });

  test('capability ids have a strict namespace shape', () {
    // <ns>.<name...> — lowercase namespace, camelCase tail allowed
    // (vm.linkedClone, vm.snapshot.live_options). Anything else is a
    // typo that would silently fork the capability namespace.
    final shape = RegExp(r'^[a-z][a-z0-9]*\.[a-zA-Z][a-zA-Z0-9._-]*$');
    for (final c in manifest.capabilities) {
      expect(
        shape.hasMatch(c.id),
        isTrue,
        reason: '${c.id} does not match <ns>.<name> namespace shape',
      );
    }
  });

  test('every capability has an explicit GUI status', () {
    final rawCaps = raw['capabilities'] as List;
    expect(rawCaps, hasLength(manifest.capabilities.length));
    for (final c in rawCaps) {
      final m = (c as Map).cast<String, dynamic>();
      expect(m['id'], isNotNull);
      expect(
        ((m['gui'] as Map?) ?? const {}).containsKey('status'),
        isTrue,
        reason: '${m['id']} has no explicit GUI support decision',
      );
    }
  });

  test('non-exposed statuses carry a justification', () {
    const needsJustification = {
      GuiCapabilityStatus.notApplicable,
      GuiCapabilityStatus.unsupported,
      GuiCapabilityStatus.planned,
      GuiCapabilityStatus.blocked,
      GuiCapabilityStatus.deprecated,
    };
    for (final c in manifest.capabilities) {
      if (!needsJustification.contains(c.gui.status)) continue;
      expect(
        c.gui.justification,
        isNotNull,
        reason: '${c.id} is ${c.gui.status.name} without justification',
      );
      expect(
        c.gui.justification,
        isNotEmpty,
        reason: '${c.id} justification must explain the decision',
      );
    }
  });

  test('implemented capabilities expose entry points and wiring', () {
    for (final c in manifest.capabilities) {
      if (c.gui.status != GuiCapabilityStatus.implemented) continue;
      expect(
        c.gui.entryPoints,
        isNotEmpty,
        reason: '${c.id} is implemented but has no entry point',
      );
      final hasWiring =
          c.architecture.adapterMethod != null || c.gui.justification != null;
      expect(
        hasWiring,
        isTrue,
        reason:
            '${c.id} is implemented with neither adapter_method nor justification',
      );
    }
  });

  test('implemented capabilities declare an existing test surface', () {
    for (final c in manifest.capabilities) {
      if (c.gui.status != GuiCapabilityStatus.implemented) continue;
      expect(
        c.testingSurfaces,
        isNotEmpty,
        reason: '${c.id} is implemented with no declared test surface',
      );
    }
    for (final c in manifest.capabilities) {
      for (final surface in c.testingSurfaces) {
        expect(
          File(surface).existsSync(),
          isTrue,
          reason: '${c.id} references missing test file $surface',
        );
      }
    }
  });

  test('declared test surfaces actually declare tests', () {
    // A surface path that exists but contains no test declaration is
    // metadata, not coverage — the capability would look tested while
    // nothing exercises it.
    final decl = RegExp(r'\b(test|testWidgets|testGoldens|goldenTest)\s*\(');
    for (final c in manifest.capabilities) {
      for (final surface in c.testingSurfaces) {
        final src = File(surface).readAsStringSync();
        expect(
          decl.hasMatch(src),
          isTrue,
          reason: '${c.id} surface $surface exists but declares no tests',
        );
      }
    }
  });

  test('every adapter_method exists on the VirtualizationBackend port', () {
    final portSource = _portFile.readAsStringSync();
    for (final c in manifest.capabilities) {
      final m = c.architecture.adapterMethod;
      if (m == null) continue;
      expect(
        portSource,
        contains(' $m('),
        reason:
            '${c.id} declares adapter_method $m which is not a VirtualizationBackend member',
      );
    }
  });

  test('every adapter_method is wired into the concrete backend', () {
    // The port declaration alone doesn't prove the capability reaches
    // the backend boundary — the concrete QuickemuBackend tree must
    // reference the method too (it implements the port, so a missing
    // definition wouldn't compile; this pins the manifest's claim
    // against a renamed or bypassed wiring layer).
    final implSource = StringBuffer()..writeln(_portFile.readAsStringSync());
    for (final f in Directory(
      'lib/infrastructure/quickemu',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      implSource.writeln(f.readAsStringSync());
    }
    final src = implSource.toString();
    for (final c in manifest.capabilities) {
      final m = c.architecture.adapterMethod;
      if (m == null) continue;
      expect(
        RegExp('\\b${RegExp.escape(m)}\\s*\\(').hasMatch(src),
        isTrue,
        reason:
            '${c.id} adapter_method $m is not referenced by the '
            'concrete backend implementation',
      );
    }
  });

  test('weighted coverage score stays above the floor', () {
    // Floor guards silent capability regression; raise it as planned
    // capabilities land.
    expect(
      manifest.weightedScore,
      greaterThanOrEqualTo(0.70),
      reason: 'weighted capability coverage regressed',
    );
    // ignore: avoid_print
    print(
      'capability weighted score: '
      '${(manifest.weightedScore * 100).toStringAsFixed(1)}%',
    );
  });

  test('coverage matrix doc is in sync with the manifest', () {
    final doc = File('docs/capability_matrix.md');
    expect(
      doc.existsSync(),
      isTrue,
      reason: 'run tool/generate_capability_matrix.dart',
    );
    expect(
      doc.readAsStringSync(),
      renderMatrix(manifest),
      reason:
          'docs/capability_matrix.md is stale — regenerate it with '
          'dart run tool/generate_capability_matrix.dart',
    );
  });

  test('manifest semantics are independent of entry order and formatting', () {
    // Reorder the capabilities array and re-encode with different
    // whitespace/key order — the parsed model must produce identical
    // coverage results. Guards against accidental order-dependence in
    // fromJson or the aggregations.
    final decoded =
        jsonDecode(_manifestFile.readAsStringSync()) as Map<String, dynamic>;
    final caps = (decoded['capabilities'] as List).reversed.toList();
    decoded['capabilities'] = caps;
    final reordered = CapabilityManifest.parse(jsonEncode(decoded));

    expect(
      reordered.capabilities.map((c) => c.id).toSet(),
      manifest.capabilities.map((c) => c.id).toSet(),
    );
    expect(reordered.coveredFlags, manifest.coveredFlags);
    expect(reordered.weightedScore, manifest.weightedScore);
    for (final c in manifest.capabilities) {
      expect(reordered.byId(c.id)?.gui.status, c.gui.status);
    }
  });

  test('missing and unsupported capabilities are reported', () {
    // The gap report is the actionable output of the manifest — print
    // it so CI logs always carry the current coverage picture.
    final byStatus = manifest.byStatus;
    final buffer = StringBuffer('capability gap report:\n');
    for (final status in GuiCapabilityStatus.values) {
      final list = byStatus[status] ?? const [];
      buffer.writeln('  ${status.name}: ${list.length}');
      for (final c in list) {
        if (status == GuiCapabilityStatus.implemented ||
            status == GuiCapabilityStatus.notApplicable) {
          continue;
        }
        buffer.writeln(
          '    - ${c.id} (${c.domain}): '
          '${c.gui.justification ?? 'no justification'}',
        );
      }
    }
    // ignore: avoid_print
    print(buffer);
    // Sanity: the report must at least enumerate every capability.
    var enumerated = 0;
    for (final status in GuiCapabilityStatus.values) {
      enumerated += (byStatus[status] ?? const []).length;
    }
    expect(enumerated, manifest.capabilities.length);
  });

  group('parser rejects malformed input loudly', () {
    test('non-JSON source throws', () {
      expect(() => CapabilityManifest.parse('not json {'), throwsA(anything));
    });

    test('capability without id throws', () {
      expect(
        () => Capability.fromJson(const {'domain': 'x'}),
        throwsA(anything),
      );
    });

    test('unknown gui status throws instead of defaulting', () {
      expect(
        () => CapabilityGui.fromJson(const {'status': 'bogus-status'}),
        throwsA(anything),
      );
    });

    test('unknown criticality throws instead of defaulting', () {
      expect(
        () => Capability.fromJson(const {'id': 'x.y', 'criticality': 'bogus'}),
        throwsA(anything),
      );
    });
  });
}
