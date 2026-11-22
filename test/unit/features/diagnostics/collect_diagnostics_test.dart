import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/capabilities/capability_manifest.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/diagnostics/application/collect_diagnostics.dart';
import 'package:quickgui/features/diagnostics/domain/capability_skew.dart';
import 'package:quickgui/features/diagnostics/domain/diagnostics_report.dart';

import '../../../support/fakes/fake_host_probe.dart';
import '../../../support/fakes/fake_virtualization_backend.dart';

void main() {
  final caps = jsonDecode(
    File(
      'test/support/fixtures/backend-responses/quickqemu-v1/capabilities.json',
    ).readAsStringSync(),
  ) as Map<String, dynamic>;

  test('builds a report from backend capabilities and host facts', () async {
    final backend = FakeVirtualizationBackend()..capabilities = caps;
    final r = await CollectDiagnostics(backend, FakeHostProbe())();
    final report = (r as Ok<DiagnosticsReport>).value;
    expect(report.backendAvailable, isTrue);
    expect(report.backendVersion, '4.9.9');
    expect(report.contractVersion, 1);
    expect(report.contractCompatible, isTrue);
    expect(report.capabilities['snapshots'], isTrue);
    expect(report.capabilities['safeDeletePlan'], isFalse);
    expect(report.tools['quickemu'], isTrue);
    expect(report.tools['swtpm'], isFalse);
    expect(report.quickguiVersion, '2.0.0');
  });

  test('missing backend yields an unavailable report, not a failure', () async {
    final backend = FakeVirtualizationBackend()..available = false;
    final r = await CollectDiagnostics(backend, FakeHostProbe())();
    final report = (r as Ok<DiagnosticsReport>).value;
    expect(report.backendAvailable, isFalse);
    expect(report.capabilities, isEmpty);
    expect(report.contractVersion, isNull);
  });

  test('future contract versions are flagged incompatible', () {
    const r = DiagnosticsReport(
      quickguiVersion: 'x',
      backendAvailable: true,
      contractVersion: 2,
      kvmAvailable: true,
      workingDirectory: '/',
    );
    expect(r.contractCompatible, isFalse);
  });

  test('merges quickgui session facts under backend host info', () async {
    final backend = FakeVirtualizationBackend()..capabilities = caps;
    final probe = FakeHostProbe()
      ..session = 'wayland'
      ..sessionEnv = {
        'session_type': 'wayland',
        'wayland_display': true,
        'x11_display': false,
        'gdk_backend': 'auto',
        'flatpak': false,
      };
    final r = await CollectDiagnostics(backend, probe)();
    final report = (r as Ok<DiagnosticsReport>).value;
    expect(report.hostInfo['session_type'], 'wayland');
    expect(report.hostInfo['wayland_display'], isTrue);
    expect(
      report.toSanitizedText(homeDirectory: ''),
      contains('session_type: wayland'),
    );
  });

  test('REL-003: manifest skew flows into the report', () async {
    // The shipped manifest against the 4.9.9 fixture backend and the
    // fake host (quickreport absent → missingBackendTool; the fixture
    // reports two false flags → degradedBackendFeatures).
    final manifest = CapabilityManifest.parse(
      File('assets/capabilities/capability_manifest.json').readAsStringSync(),
    );
    final r = await CollectDiagnostics(
      FakeVirtualizationBackend()..capabilities = caps,
      // quickreport absent → missingBackendTool finding.
      FakeHostProbe()..tools.remove('quickreport'),
      manifest,
    )();
    final report = (r as Ok<DiagnosticsReport>).value;
    expect(report.capabilitySkew, isNotEmpty);
    expect(
      report.capabilitySkew.map((f) => f.kind),
      contains(CapabilitySkewKind.missingBackendTool),
    );
    expect(
      report.capabilitySkew.map((f) => f.kind),
      contains(CapabilitySkewKind.degradedBackendFeatures),
    );
    expect(
      report.toSanitizedText(homeDirectory: ''),
      contains('Capability skew:'),
    );
  });

  test('REL-003: no manifest means no skew section', () async {
    final r = await CollectDiagnostics(
      FakeVirtualizationBackend()..capabilities = caps,
      FakeHostProbe(),
    )();
    final report = (r as Ok<DiagnosticsReport>).value;
    expect(report.capabilitySkew, isEmpty);
  });

  test('sanitised text hides the home directory', () async {
    final r = await CollectDiagnostics(
      FakeVirtualizationBackend()..capabilities = caps,
      FakeHostProbe(),
    )();
    final text = (r as Ok<DiagnosticsReport>).value.toSanitizedText(
      homeDirectory: '/home/tester',
    );
    expect(text, contains('Working directory: ~/vms'));
    expect(text, isNot(contains('/home/tester')));
    expect(text, contains('swtpm: missing'));
  });
}
