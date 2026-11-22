/// One artifact's structured preflight verdict — mirrors the
/// `data.results[]` rows `quickget --check-json` emits inside the v1
/// envelope. Status vocabulary is closed: pass|fail|skip|error.
class ArtifactProbe {
  const ArtifactProbe({
    required this.os,
    required this.release,
    required this.arch,
    required this.status,
    this.edition = '',
    this.url = '',
    this.reason = '',
  });

  final String os;
  final String release;
  final String edition;
  final String arch;

  /// pass|fail|skip|error — never localized, it is the contract.
  final String status;
  final String url;

  /// Machine-facing detail (e.g. "not available for arm64",
  /// "edition required", "http 404") — display as-is.
  final String reason;

  /// Only `pass` means the artifact URL answered the probe.
  bool get downloadable => status == 'pass';

  /// fail|error block the download; skip (arch/OS gate) does not —
  /// it matches the legacy `--check` exit-code semantics.
  bool get blocked => status == 'fail' || status == 'error';
}

/// First blocking reason across probes, or null when none block.
String? firstBlockingReason(Iterable<ArtifactProbe> probes) {
  for (final p in probes) {
    if (p.blocked) return p.reason.isEmpty ? p.status : p.reason;
  }
  return null;
}
