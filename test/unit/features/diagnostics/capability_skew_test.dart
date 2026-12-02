// REL-003: runtime skew between the bundled capability manifest and
// the live backend/host — the detector that feeds the Diagnostics
// "Backend compatibility" section.
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/capabilities/capability_manifest.dart';
import 'package:quickgui/features/diagnostics/domain/capability_skew.dart';

CapabilityManifest _manifest() => CapabilityManifest.parse('''
{
  "schema_version": 1,
  "backend": {"name": "quickemu", "minimum_version": "4.9.8",
              "contract_version": 1},
  "capabilities": [
    {"id": "vm.start", "domain": "machines", "title": "Start",
     "criticality": "high",
     "backend": {"executable": "quickemu", "operation": "start",
                 "flags": ["--start"]},
     "gui": {"requirement": "required", "status": "implemented",
             "entry_points": []},
     "architecture": {}, "testing": {"surfaces": []}},
    {"id": "os.download", "domain": "downloads", "title": "Download",
     "criticality": "medium",
     "backend": {"executable": "quickget", "operation": "get",
                 "flags": ["--download"]},
     "gui": {"requirement": "required", "status": "implemented",
             "entry_points": []},
     "architecture": {}, "testing": {"surfaces": []}},
    {"id": "diag.report", "domain": "diagnostics", "title": "Report",
     "criticality": "low",
     "backend": {"executable": "quickreport", "operation": "report",
                 "flags": []},
     "gui": {"requirement": "optional", "status": "implemented",
             "entry_points": []},
     "architecture": {}, "testing": {"surfaces": []}},
    {"id": "misc.ext", "domain": "misc", "title": "External",
     "criticality": "low",
     "backend": {"executable": "external", "operation": "x",
                 "flags": []},
     "gui": {"requirement": "optional", "status": "implemented",
             "entry_points": []},
     "architecture": {}, "testing": {"surfaces": []}},
    {"id": "os.checkArtifact", "domain": "downloads",
     "title": "Artifact check", "criticality": "low",
     "backend": {"executable": "quickget", "operation": "check",
                 "flags": ["--check-artifact"]},
     "gui": {"requirement": "not_applicable", "status": "notApplicable",
             "entry_points": [],
             "justification": "maintainer diagnostics"},
     "architecture": {}, "testing": {"surfaces": []}}
  ]
}
''');

Map<String, bool> _tools({bool quickreport = true}) => {
  'quickemu': true,
  'quickget': true,
  'quickreport': quickreport,
  'qemu-img': true,
};

void main() {
  group('detectCapabilitySkew', () {
    test('healthy backend produces no findings', () {
      final findings = detectCapabilitySkew(
        manifest: _manifest(),
        backendAvailable: true,
        backendVersion: '5.1.0',
        backendCapabilities: const {'structuredStatus': true},
        tools: _tools(),
      );
      expect(findings, isEmpty);
    });

    test('backend below minimum_version is a warning', () {
      final findings = detectCapabilitySkew(
        manifest: _manifest(),
        backendAvailable: true,
        backendVersion: '4.9.7',
        backendCapabilities: const {'structuredStatus': true},
        tools: _tools(),
      );
      expect(findings, hasLength(1));
      final f = findings.single;
      expect(f.kind, CapabilitySkewKind.backendBelowMinimum);
      expect(f.subject, '4.9.7');
      expect(f.detail, '4.9.8');
      expect(f.isWarning, isTrue);
    });

    test('version equal to minimum is not skew', () {
      final findings = detectCapabilitySkew(
        manifest: _manifest(),
        backendAvailable: true,
        backendVersion: '4.9.8',
        backendCapabilities: const {'a': true},
        tools: _tools(),
      );
      expect(findings, isEmpty);
    });

    test('unparseable backend version never fabricates skew', () {
      final findings = detectCapabilitySkew(
        manifest: _manifest(),
        backendAvailable: true,
        backendVersion: 'dev-build',
        backendCapabilities: const {'a': true},
        tools: _tools(),
      );
      expect(findings, isEmpty);
    });

    test('missing tool is grouped per executable with cap count', () {
      final findings = detectCapabilitySkew(
        manifest: _manifest(),
        backendAvailable: true,
        backendVersion: '5.1.0',
        backendCapabilities: const {'a': true},
        tools: _tools(quickreport: false),
      );
      final f = findings.single;
      expect(f.kind, CapabilitySkewKind.missingBackendTool);
      expect(f.subject, 'quickreport');
      expect(f.count, 1);
      expect(f.isWarning, isTrue);
    });

    test('external/internal executables are never probed', () {
      // 'external' has no binary — even with every tool false only the
      // real executables may appear.
      final findings = detectCapabilitySkew(
        manifest: _manifest(),
        backendAvailable: true,
        backendVersion: '5.1.0',
        backendCapabilities: const {'a': true},
        tools: const {
          'quickemu': false,
          'quickget': false,
          'quickreport': false,
        },
      );
      expect(
        findings.where((f) => f.kind == CapabilitySkewKind.missingBackendTool),
        hasLength(3),
      );
      expect(findings.any((f) => f.subject == 'external'), isFalse);
    });

    test('notApplicable capabilities do not demand their tool', () {
      // os.checkArtifact is notApplicable — quickget missing must still
      // fire for the *implemented* os.download, but the count excludes
      // the notApplicable row.
      final findings = detectCapabilitySkew(
        manifest: _manifest(),
        backendAvailable: true,
        backendVersion: '5.1.0',
        backendCapabilities: const {'a': true},
        tools: const {'quickemu': true, 'quickget': false, 'quickreport': true},
      );
      final f = findings.singleWhere(
        (f) => f.kind == CapabilitySkewKind.missingBackendTool,
      );
      expect(f.subject, 'quickget');
      expect(f.count, 1); // os.download only — checkArtifact excluded
    });

    test('empty capability matrix means legacy backend', () {
      final findings = detectCapabilitySkew(
        manifest: _manifest(),
        backendAvailable: true,
        backendVersion: '4.9.9',
        backendCapabilities: const {},
        tools: _tools(),
      );
      expect(
        findings.map((f) => f.kind),
        contains(CapabilitySkewKind.legacyBackend),
      );
    });

    test('false backend flags surface as degraded info finding', () {
      final findings = detectCapabilitySkew(
        manifest: _manifest(),
        backendAvailable: true,
        backendVersion: '5.1.0',
        backendCapabilities: const {'a': true, 'b': false, 'c': false},
        tools: _tools(),
      );
      final f = findings.singleWhere(
        (f) => f.kind == CapabilitySkewKind.degradedBackendFeatures,
      );
      expect(f.count, 2);
      expect(f.isWarning, isFalse);
    });

    test('null manifest disables skew entirely', () {
      expect(
        detectCapabilitySkew(
          manifest: null,
          backendAvailable: true,
          backendVersion: '1.0.0',
          backendCapabilities: const {},
          tools: const {},
        ),
        isEmpty,
      );
    });

    test('unavailable backend produces no skew noise', () {
      expect(
        detectCapabilitySkew(
          manifest: _manifest(),
          backendAvailable: false,
          backendVersion: null,
          backendCapabilities: const {},
          tools: const {},
        ),
        isEmpty,
      );
    });
  });

  group('compareVersions', () {
    test('orders dotted numerics', () {
      expect(compareVersions('5.1.0', '4.9.8'), greaterThan(0));
      expect(compareVersions('4.9.8', '5.0'), lessThan(0));
      expect(compareVersions('5.1.0', '5.1.0'), 0);
      // Missing trailing components are zeros: 5.1 == 5.1.0 — flagging
      // it below minimum would fabricate a skew warning.
      expect(compareVersions('5.1', '5.1.0'), 0);
      expect(compareVersions('5.1.0', '5.1'), 0);
      expect(compareVersions('5.1.1', '5.1'), greaterThan(0));
      expect(compareVersions('10.0', '9.9'), greaterThan(0));
    });
  });
}
