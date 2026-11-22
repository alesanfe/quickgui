/// One cell of an OS's declared availability matrix, as emitted by
/// `quickget --variants OS` (data.variants[]). `available:false`
/// carries the actionable `reason` ("not available for arm64",
/// "edition X does not exist for OS RELEASE").
class ArtifactVariant {
  const ArtifactVariant({
    required this.os,
    required this.release,
    required this.arch,
    required this.available,
    this.edition = '',
    this.reason = '',
    this.tags = const [],
  });

  final String os;
  final String release;
  final String edition;
  final String arch;
  final bool available;
  final String reason;
  final List<String> tags;
}

/// Availability digest for one release: which arches have at least
/// one available cell, plus the gated cells' reasons.
class ReleaseAvailability {
  const ReleaseAvailability({required this.arches, required this.reasons});

  /// Arches with ≥1 available variant for the release.
  final Set<String> arches;

  /// Reasons of the unavailable cells (deduped, catalog order).
  final List<String> reasons;

  /// Every declared cell is gated — the release cannot be installed.
  bool get none => arches.isEmpty;
}
