import 'package:quickgui/capabilities/capability_manifest.dart';
import 'package:quickgui/core/errors/failure.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/core/telemetry/legacy_telemetry.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';
import 'package:quickgui/features/diagnostics/domain/capability_skew.dart';
import 'package:quickgui/features/diagnostics/domain/diagnostics_report.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';

/// Use case: collect a local diagnostics report for the diagnostics page.
class CollectDiagnostics {
  CollectDiagnostics(this._backend, this._host, [this._manifest]);
  final VirtualizationBackend _backend;
  final HostProbe _host;

  /// Bundled capability manifest for REL-003 skew detection; null
  /// (unreadable asset) simply disables the skew section.
  final CapabilityManifest? _manifest;

  static const tools = [
    'quickemu',
    'quickget',
    'quickreport',
    'qemu-img',
    'swtpm',
    'spicy',
    'zsync',
    'socat',
  ];

  Future<Result<DiagnosticsReport>> call() async {
    try {
      final available = await _backend.checkAvailability();
      final caps = available ? await _backend.getCapabilities() : null;
      final hostInfo = available ? await _backend.hostInfo() : null;
      final rawFlags = caps?.capabilities;
      final dir = await _host.workingDirectory();
      final toolMap = {for (final t in tools) t: await _host.hasTool(t)};
      return Ok(
        DiagnosticsReport(
          quickguiVersion: _host.appVersion,
          backendAvailable: available,
          backendVersion: caps?.applicationVersion,
          contractVersion: caps?.schemaVersion?.toInt(),
          capabilities: rawFlags != null
              ? {for (final e in rawFlags.entries) e.key: e.value == true}
              : const {},
          tools: toolMap,
          capabilitySkew: detectCapabilitySkew(
            manifest: _manifest,
            backendAvailable: available,
            backendVersion: caps?.applicationVersion,
            backendCapabilities: rawFlags ?? const {},
            tools: toolMap,
          ),
          kvmAvailable: await _host.hasKvm(),
          workingDirectory: dir,
          freeSpaceBytes: await _host.freeSpaceBytes(dir),
          recentErrors: [
            for (final r in LogStore.records)
              if (r.level == 'WARNING' ||
                  r.level == 'SEVERE' ||
                  r.level == 'SHOUT')
                r.toJson(),
          ],
          legacyFallbacks: LegacyTelemetry.toJson(),
          hostInfo: {
            // Quickgui-side session facts first so a backend key with
            // the same name wins — its probe is authoritative for
            // what the hypervisor host actually reports.
            ..._host.sessionEnvironment(),
            ...?hostInfo?.raw,
          },
        ),
      );
    } on Exception catch (e) {
      return Err(
        Failure(
          'diagnostics.failed',
          'Could not collect diagnostics',
          detail: '$e',
        ),
      );
    }
  }
}
