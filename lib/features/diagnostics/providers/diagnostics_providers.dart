import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/capabilities/capability_manifest.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/diagnostics/application/collect_diagnostics.dart';
import 'package:quickgui/features/diagnostics/application/ports/backend_preflight.dart';
import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';
import 'package:quickgui/features/diagnostics/domain/backend_preflight.dart';
import 'package:quickgui/features/diagnostics/domain/diagnostics_report.dart';
import 'package:quickgui/features/diagnostics/infrastructure/system_backend_preflight.dart';
import 'package:quickgui/features/diagnostics/infrastructure/system_host_probe.dart';
import 'package:quickgui/features/machines/domain/port_registry.dart';

/// Host probe; overridden with a fake in tests.
final Provider<HostProbe> hostProbeProvider = Provider<HostProbe>(
  (ref) => SystemHostProbe(ref.watch(preferencesRepositoryProvider)),
);

/// `hasTool(name)` memoized per tool — a `FutureBuilder` holding the
/// call inline would respawn the lookup process on every rebuild.
// ignore: specify_nonobvious_property_types
final hostToolProvider = FutureProvider.family<bool, String>((ref, tool) {
  return ref.watch(hostProbeProvider).hasTool(tool);
});

/// Backend preflight; `ref.invalidate(backendPreflightProvider)` refreshes.
/// Overridden with a fake in tests.
final Provider<BackendPreflightProbe> backendPreflightProbeProvider =
    Provider<BackendPreflightProbe>(
      (ref) => SystemBackendPreflight(ref.watch(hostProbeProvider)),
    );

final FutureProvider<BackendPreflight> backendPreflightProvider =
    FutureProvider<BackendPreflight>(
      (ref) => ref.watch(backendPreflightProbeProvider).run(),
    );

/// REL-003: the capability manifest bundled into this build — the
/// source-of-truth side of runtime skew detection. Tests override with
/// a parsed fixture; a missing/corrupt asset degrades to null (no
/// skew section) rather than failing diagnostics.
final FutureProvider<CapabilityManifest?> capabilityManifestProvider =
    FutureProvider<CapabilityManifest?>((ref) async {
      try {
        return CapabilityManifest.parse(
          await rootBundle.loadString(
            'assets/capabilities/capability_manifest.json',
          ),
        );
      } on Object {
        return null;
      }
    });

/// Diagnostics report; `ref.invalidate(diagnosticsProvider)` refreshes it.
/// QGUI-P1-044: the cross-instance port registry snapshot — which
/// host ports other quickemu/quickgui instances hold right now. The
/// panel reads live: every rebuild re-queries the tool.
final FutureProvider<PortRegistryState> portRegistryProvider =
    FutureProvider<PortRegistryState>(
      (ref) => ref.read(backendProvider).listPortReservations(),
    );

final FutureProvider<DiagnosticsReport> diagnosticsProvider =
    FutureProvider<DiagnosticsReport>((ref) async {
      // REL-003: the manifest is a nicety, not a prerequisite — a stuck
      // or unavailable asset load must not hold the whole report
      // hostage (widget tests run providers inside FakeAsync where
      // rootBundle futures never complete).
      final manifest = await ref
          .watch(capabilityManifestProvider.future)
          .timeout(const Duration(seconds: 3), onTimeout: () => null);
      final result = await CollectDiagnostics(
        ref.watch(backendProvider),
        ref.watch(hostProbeProvider),
        manifest,
      )();
      return switch (result) {
        Ok(:final value) => value,
        Err(:final failure) => throw Exception(
          failure.detail ?? failure.message,
        ),
      };
    });
