import 'package:quickgui/features/catalog/domain/os_family.dart';
import 'package:quickgui/features/catalog/domain/tag_vocabulary.g.dart';

enum CatalogTagCategory {
  family,
  base,
  purpose,
  desktop,
  architecture,
  platform,
  installation,
  releaseModel,
  technology,
  licensing,
  audience,
  resources,
  language,
  projectStatus,
  downloadStatus,
  compatibility,
  editorial,
}

class CatalogTag {
  const CatalogTag(this.id, this.category);
  final String id;
  final CatalogTagCategory category;
}

/// Single-category lookup kept for compatibility — an id may belong to
/// several categories at once (`haiku` is both a family and its own base
/// lineage), so this map keeps only the last-declared category. Use
/// [catalogTagCategories] for membership checks.
@Deprecated('use catalogTagCategories — ids can belong to multiple categories')
final catalogTags = Map<String, CatalogTag>.unmodifiable({
  for (final category in CatalogTagCategory.values)
    for (final id
        in catalogCategoryVocabulary[category.name] ?? const <String>[])
      id: CatalogTag(id, category),
});

/// Every category an id belongs to, keyed by id. Membership checks must
/// use this map rather than the deprecated single-category `catalogTags`.
final Map<String, Set<CatalogTagCategory>> catalogTagCategories = () {
  final sets = <String, Set<CatalogTagCategory>>{};
  for (final category in CatalogTagCategory.values) {
    for (final id
        in catalogCategoryVocabulary[category.name] ?? const <String>[]) {
      (sets[id] ??= {}).add(category);
    }
  }
  return Map<String, Set<CatalogTagCategory>>.unmodifiable(
    sets.map(
      (id, cats) => MapEntry(id, Set<CatalogTagCategory>.unmodifiable(cats)),
    ),
  );
}();

final Set<String> _executionTags = {
  ...catalogTagCategories.entries
      .where(
        (entry) =>
            entry.value.contains(CatalogTagCategory.compatibility) &&
            entry.key != 'quickemu-untested',
      )
      .map((entry) => entry.key),
  'qemu',
  'kvm',
  'unattended-supported',
  'unattended-partial',
  'automation-broken',
};

/// Download-status tags that describe the *mechanism* (how quickget
/// obtains the image) rather than a *verification result*. Backend
/// catalogue declarations are sufficient evidence for these; the
/// verification tags (verified, broken-link, checksum-mismatch, …)
/// still require a dated, scoped observation.
const _mechanismDownloadTags = {
  'official-source',
  'mirror-source',
  'archive-source',
  'community-source',
  'authentication-required',
  'manual-download',
  'unsupported-download',
  'missing-checksum',
  'signature-missing',
  'available-unverified',
};

/// Tags whose presence proves the download was actually checked —
/// the only download-status facts that retire `download-untested`.
const _verifiedDownloadTags = {
  'available',
  'verified',
  'checksum-verified',
  'signature-verified',
  'broken-link',
  'checksum-mismatch',
  'signature-invalid',
  'temporarily-unavailable',
  'removed-upstream',
};

enum CatalogEvidenceKind { editorial, upstream, backend, test }

class CatalogEvidence {
  const CatalogEvidence({
    required this.source,
    required this.kind,
    this.observedAt,
    this.reviewAfter,
  });
  final String source;
  final CatalogEvidenceKind kind;
  final DateTime? observedAt;

  /// Editorial/upstream evidence expires: past this date the claim
  /// needs re-curation before it can keep asserting the tag (E8).
  /// Null means "does not expire" (backend declarations, test results).
  final DateTime? reviewAfter;

  /// True when [reviewAfter] is set and already past at [now].
  bool isStaleAt(DateTime now) =>
      reviewAfter != null && !reviewAfter!.isAfter(now);
}

class CatalogClaim {
  const CatalogClaim(
    this.tag,
    this.evidence, {
    this.release,
    this.edition,
    this.architecture,
  });
  final String tag;
  final CatalogEvidence evidence;
  final String? release;
  final String? edition;
  final String? architecture;

  bool get isValid {
    if (!catalogTagCategories.containsKey(tag) ||
        evidence.source.trim().isEmpty) {
      return false;
    }
    if (_executionTags.contains(tag)) {
      return evidence.kind == CatalogEvidenceKind.test &&
          evidence.observedAt != null &&
          release != null &&
          edition != null &&
          architecture != null;
    }
    if (catalogTagCategories[tag]?.contains(
              CatalogTagCategory.downloadStatus,
            ) ==
            true &&
        tag != 'download-untested' &&
        !_mechanismDownloadTags.contains(tag)) {
      return evidence.kind != CatalogEvidenceKind.editorial &&
          evidence.observedAt != null &&
          release != null &&
          edition != null;
    }
    if (_mechanismDownloadTags.contains(tag)) {
      return evidence.kind != CatalogEvidenceKind.editorial;
    }
    return true;
  }

  bool appliesTo({String? release, String? edition, String? architecture}) =>
      isValid &&
      (this.release == null || this.release == release) &&
      (this.edition == null || this.edition == edition) &&
      (this.architecture == null || this.architecture == architecture);
}

class SystemRequirements {
  const SystemRequirements({
    this.minimumRamMiB,
    this.recommendedRamMiB,
    this.minimumDiskGiB,
    this.recommendedDiskGiB,
    this.minimumCpuCores,
    this.requiresUefi,
    this.requiresTpm,
  });
  final int? minimumRamMiB;
  final int? recommendedRamMiB;
  final int? minimumDiskGiB;
  final int? recommendedDiskGiB;
  final int? minimumCpuCores;
  final bool? requiresUefi;
  final bool? requiresTpm;
}

class CatalogTestResult {
  const CatalogTestResult({
    required this.quickemuVersion,
    required this.qemuVersion,
    required this.hostArchitecture,
    required this.guestArchitecture,
    required this.firmware,
    required this.acceleration,
    required this.testedAt,
    required this.result,
    required this.evidence,
    this.knownIssues = const [],
    this.verifiedTags = const {},
  });
  final String quickemuVersion;
  final String qemuVersion;
  final String hostArchitecture;
  final String guestArchitecture;
  final String firmware;
  final String acceleration;
  final DateTime testedAt;
  final String result;
  final CatalogEvidence evidence;
  final List<String> knownIssues;
  final Set<String> verifiedTags;

  Iterable<String> get supportedTags => !hasContext
      ? const <String>[]
      : verifiedTags.where((id) {
          const failures = {
            'boot-failure',
            'install-failure',
            'automation-broken',
            'known-issues',
          };
          return _executionTags.contains(id) &&
              (result == 'pass'
                  ? !failures.contains(id)
                  : result == 'fail' && failures.contains(id));
        });

  bool get hasContext =>
      [
        quickemuVersion,
        qemuVersion,
        hostArchitecture,
        guestArchitecture,
        firmware,
        acceleration,
        result,
        evidence.source,
      ].every((value) => value.trim().isNotEmpty) &&
      evidence.kind == CatalogEvidenceKind.test;
}

class CatalogArtifactMetadata {
  const CatalogArtifactMetadata({
    required this.release,
    required this.edition,
    this.architecture,
    this.format,
    this.language,
    this.downloadBytes,
    this.checksum,
    this.downloadUrl,
    this.publishedAt,
    this.endOfSupport,
    this.requirements = const SystemRequirements(),
    this.claims = const [],
    this.tests = const [],
    this.editionTagsDeclared = false,
  });
  final String release;
  final String edition;

  /// True when the backend declared this artifact's edition tags via
  /// `metadata.artifacts[].tags`; false when the local
  /// `editionTagsFor` heuristics produced them (fallback telemetry).
  final bool editionTagsDeclared;
  final String? architecture;
  final String? format;
  final String? language;
  final int? downloadBytes;
  final String? checksum;
  final Uri? downloadUrl;
  final DateTime? publishedAt;
  final DateTime? endOfSupport;
  final SystemRequirements requirements;
  final List<CatalogClaim> claims;
  final List<CatalogTestResult> tests;
}

class CatalogRanking {
  const CatalogRanking({
    required this.reason,
    required this.evidence,
    this.score,
    this.calculatedAt,
  });
  final String reason;
  final CatalogEvidence evidence;
  final double? score;
  final DateTime? calculatedAt;
}

class CatalogSystemMetadata {
  const CatalogSystemMetadata({
    required this.family,
    this.claims = const [],
    this.artifacts = const [],
    this.ranking,
  });
  final OsFamily family;
  final List<CatalogClaim> claims;
  final List<CatalogArtifactMetadata> artifacts;
  final CatalogRanking? ranking;

  Set<String> tagsFor({
    String? release,
    String? edition,
    String? architecture,
  }) {
    final scoped = release != null && edition != null;
    final tags = <String>{
      family.tagId,
      for (final claim in claims)
        if (!_executionTags.contains(claim.tag) &&
            !(scoped &&
                catalogTagCategories[claim.tag]?.contains(
                      CatalogTagCategory.architecture,
                    ) ==
                    true) &&
            claim.appliesTo(
              release: release,
              edition: edition,
              architecture: architecture,
            ))
          claim.tag,
      if (scoped)
        for (final artifact in artifacts)
          // Backend wildcard rows ("" release/edition, absent
          // architecture) apply to every concrete value — same
          // semantics as quickget's artifactTags matcher.
          if ((artifact.release.isEmpty || artifact.release == release) &&
              (artifact.edition.isEmpty || artifact.edition == edition) &&
              (artifact.architecture == null ||
                  artifact.architecture == architecture)) ...{
            if (artifact.architecture != null) artifact.architecture!,
            if (artifact.format != null) artifact.format!,
            for (final test in artifact.tests)
              // guestArchitecture keeps its raw spelling for display;
              // the scope check canonicalizes so GO-style aliases
              // ('amd64', 'x86-64', 'aarch64') still match. An
              // unmappable spelling must NOT match a wildcard
              // (null) artifact architecture — null == null would
              // leak the test's tags onto every arch.
              if (test.hasContext &&
                  _testMatchesArtifactArch(test, artifact.architecture))
                ...test.supportedTags,
            for (final claim in artifact.claims)
              if (!_executionTags.contains(claim.tag) &&
                  claim.appliesTo(
                    release: release,
                    edition: edition,
                    architecture: architecture,
                  ))
                claim.tag,
          },
    };
    for (final entry in {
      'unknown-status': CatalogTagCategory.projectStatus,
      'download-untested': CatalogTagCategory.downloadStatus,
      'quickemu-untested': CatalogTagCategory.compatibility,
    }.entries) {
      final satisfied = entry.key == 'download-untested'
          ? tags.any((id) => _verifiedDownloadTags.contains(id))
          : tags.any(
              (id) =>
                  id != entry.key &&
                  catalogTagCategories[id]?.contains(entry.value) == true,
            );
      if (satisfied) tags.remove(entry.key);
    }
    if (tags.any(
      (id) => {
        'unattended-supported',
        'unattended-partial',
        'automation-broken',
        'manual-install',
        'no-install-required',
      }.contains(id),
    )) {
      tags.remove('automation-untested');
    }
    return Set.unmodifiable(tags);
  }
}

/// True when [test]'s guest architecture scopes to [artifactArch]
/// under canonical ids — alias spellings ('amd64', 'x86-64',
/// 'aarch64') resolve; unmappable spellings never match, not even a
/// wildcard (null) artifact architecture.
bool _testMatchesArtifactArch(CatalogTestResult test, String? artifactArch) {
  final arch = canonicalArchitectureId(test.guestArchitecture);
  return arch != null && arch == artifactArch;
}

class CatalogFilter {
  const CatalogFilter({this.selected = const {}});
  final Map<CatalogTagCategory, Set<String>> selected;

  bool matches(Set<String> tags) => selected.entries.every(
    (entry) =>
        entry.value.isEmpty ||
        entry.value.any(
          (id) =>
              catalogTagCategories[id]?.contains(entry.key) == true &&
              tags.contains(id),
        ),
  );
}

/// Canonicalises backend/GO-style architecture names onto taxonomy ids.
/// Returns null when [raw] does not map to a known architecture tag.
String? canonicalArchitectureId(String? raw) {
  if (raw == null) return null;
  const aliases = {
    'x86-64': 'x86_64',
    'x86_64': 'x86_64',
    'amd64': 'x86_64',
    'x64': 'x86_64',
    'i386': 'x86',
    'i486': 'x86',
    'i586': 'x86',
    'i686': 'x86',
    'x86': 'x86',
    'aarch64': 'arm64',
    'arm64': 'arm64',
    'armv7': 'arm32',
    'armv7l': 'arm32',
    'armv6': 'arm32',
    'armv6l': 'arm32',
    'armhf': 'arm32',
    'armel': 'arm32',
    'riscv64': 'riscv64',
    'riscv32': 'riscv32',
  };
  final id = aliases[raw] ?? raw;
  return catalogTagCategories[id]?.contains(CatalogTagCategory.architecture) ==
          true
      ? id
      : null;
}
