import 'package:quickgui/capabilities/capability.dart';
import 'package:quickgui/capabilities/capability_manifest.dart';

/// REL-003: runtime skew between the capability manifest bundled in
/// this build and what the live backend/host actually provides.
///
/// The manifest is the source of truth for what the GUI *claims*; the
/// backend envelope and host probe are the truth for what *exists*.
/// Findings are structured (not pre-translated) so the presentation
/// layer owns wording and the sanitized report stays locale-free.
enum CapabilitySkewKind {
  /// Backend `applicationVersion` is older than the manifest's
  /// `minimum_version` — declared capabilities may silently fail.
  backendBelowMinimum,

  /// An executable that implemented capabilities depend on
  /// (quickemu/quickget/quickreport) is absent from the host.
  missingBackendTool,

  /// Backend answered but exposes no v1 capability matrix — a
  /// pre-contract (shell-era) backend; the GUI runs degraded.
  legacyBackend,

  /// The backend reports capability flags set to false — degraded
  /// features the GUI already tolerates, surfaced as information.
  degradedBackendFeatures,
}

/// One skew observation. [subject] is a stable identifier (executable
/// name, backend version, or 'backend'), never translated text.
final class CapabilitySkewFinding {
  const CapabilitySkewFinding({
    required this.kind,
    required this.subject,
    this.count = 1,
    this.detail,
  });

  final CapabilitySkewKind kind;
  final String subject;

  /// Affected capability count for
  /// [CapabilitySkewKind.missingBackendTool], or the number of false
  /// flags for [CapabilitySkewKind.degradedBackendFeatures].
  final int count;

  /// Raw secondary value (e.g. the required minimum version) — never
  /// translated; presentation formats it.
  final String? detail;

  /// Warning-severity kinds belong in "Needs attention"; info kinds
  /// only render inside the compatibility section.
  bool get isWarning => switch (kind) {
    CapabilitySkewKind.backendBelowMinimum ||
    CapabilitySkewKind.missingBackendTool ||
    CapabilitySkewKind.legacyBackend => true,
    CapabilitySkewKind.degradedBackendFeatures => false,
  };
}

/// Compares dotted numeric versions ("5.1.0" vs "4.9.8"). Returns
/// negative/zero/positive; unparseable input compares as equal so a
/// weird version string never fabricates a skew finding.
int compareVersions(String a, String b) {
  List<int> parts(String v) => [
    for (final p in v.split('.')) int.tryParse(p) ?? 0,
  ];
  final pa = parts(a);
  final pb = parts(b);
  // Missing trailing components are zeros — 5.1 == 5.1.0, so a shorter
  // version must not read as "below" a longer equal one.
  final n = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < n; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// Executables the manifest can delegate to that are real host tools.
/// 'external' (user-supplied commands) and 'internal' (GUI-only) have
/// no binary to probe.
const _probeableExecutables = {'quickemu', 'quickget', 'quickreport'};

/// Computes skew findings. Returns an empty list when [manifest] is
/// null (asset unreadable — never fail diagnostics over cosmetics) or
/// the backend is unavailable (absence is already reported).
List<CapabilitySkewFinding> detectCapabilitySkew({
  required CapabilityManifest? manifest,
  required bool backendAvailable,
  required String? backendVersion,
  required Map<String, dynamic> backendCapabilities,
  required Map<String, bool> tools,
}) {
  final m = manifest;
  if (m == null || !backendAvailable) return const [];

  final findings = <CapabilitySkewFinding>[];

  final minVersion = m.minimumVersion;
  if (backendVersion != null &&
      minVersion.isNotEmpty &&
      _isNumericVersion(backendVersion) &&
      _isNumericVersion(minVersion) &&
      compareVersions(backendVersion, minVersion) < 0) {
    findings.add(
      CapabilitySkewFinding(
        kind: CapabilitySkewKind.backendBelowMinimum,
        subject: backendVersion,
        detail: minVersion,
      ),
    );
  }

  // Executables required by implemented/partial capabilities but
  // missing on the host — grouped per executable, counted in
  // capabilities so one missing tool doesn't flood the report.
  final neededByExe = <String, int>{};
  for (final c in m.capabilities) {
    final exe = c.backend.executable;
    if (!_probeableExecutables.contains(exe)) continue;
    if (c.gui.status != GuiCapabilityStatus.implemented &&
        c.gui.status != GuiCapabilityStatus.partiallyImplemented) {
      continue;
    }
    neededByExe[exe] = (neededByExe[exe] ?? 0) + 1;
  }
  for (final e in neededByExe.entries) {
    if (tools[e.key] == false) {
      findings.add(
        CapabilitySkewFinding(
          kind: CapabilitySkewKind.missingBackendTool,
          subject: e.key,
          count: e.value,
        ),
      );
    }
  }

  // An available backend that reports no capability matrix at all is
  // the shell-era quickemu (or a transient probe failure — degraded
  // either way): every structured call falls back to legacy parsing.
  if (backendCapabilities.isEmpty) {
    findings.add(
      const CapabilitySkewFinding(
        kind: CapabilitySkewKind.legacyBackend,
        subject: 'backend',
      ),
    );
  }

  final degraded = backendCapabilities.values.where((v) => v != true).length;
  if (degraded > 0) {
    findings.add(
      CapabilitySkewFinding(
        kind: CapabilitySkewKind.degradedBackendFeatures,
        subject: 'backend',
        count: degraded,
      ),
    );
  }

  return findings;
}

/// True when [v] is a plain dotted-numeric version ("5.1.0", "4.9") —
/// guards the below-minimum check against tags like "dev" or
/// "5.1.0-rc1" where ordering is undefined.
bool _isNumericVersion(String v) => RegExp(r'^\d+(\.\d+)*$').hasMatch(v.trim());
