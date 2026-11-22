import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';

CatalogArtifactMetadata catalogArtifactFromRow(
  String release,
  String edition, {
  Map<String, dynamic> data = const {},
}) {
  const declared = CatalogEvidence(
    source: 'quickget structured edition name',
    kind: CatalogEvidenceKind.backend,
  );
  // Backend wildcard rows (`release:""`/`edition:""`) declare tags for
  // every concrete release/edition — claims must be unscoped (null) so
  // `appliesTo` accepts them; the artifact row itself keeps the ""
  // markers for `tagsFor` wildcard matching.
  final claimRelease = release.isEmpty ? null : release;
  final claimEdition = edition.isEmpty ? null : edition;
  // Edition→tag mapping: a backend "tags" declaration wins outright
  // (even an empty list means "declared: no tags"); only a missing key
  // falls back to the local edition-name heuristics.
  final editionTagsDeclared = data.containsKey('tags');
  final editionTags = editionTagsDeclared
      ? (data['tags'] is List
            ? (data['tags']! as List).whereType<String>().toSet()
            : const <String>{})
      : editionTagsFor(edition);
  int? positive(Object? value) => value is int && value > 0 ? value : null;
  String? text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : null;
  final rawRequirements = data['requirements'];
  final req = rawRequirements is Map
      ? rawRequirements
      : const <String, Object?>{};
  const declaredArtifact = CatalogEvidence(
    source: 'quickget artifact tag declaration',
    kind: CatalogEvidenceKind.backend,
  );
  final claims = <CatalogClaim>[
    for (final editionTag in editionTags)
      CatalogClaim(
        editionTag,
        editionTagsDeclared ? declaredArtifact : declared,
        release: claimRelease,
        edition: claimEdition,
      ),
    if (RegExp(
      r'(?:^|[-_\s])lts(?:$|[-_\s\d])',
      caseSensitive: false,
    ).hasMatch(release))
      CatalogClaim(
        'lts',
        declared,
        release: claimRelease,
        edition: claimEdition,
      ),
  ];
  final rawClaims = data['claims'];
  if (rawClaims is List) {
    for (final value in rawClaims.whereType<Map<String, Object?>>()) {
      final tag = text(value['tag']);
      final evidence = _evidence(value['evidence']);
      if (tag != null && evidence != null) {
        final claim = CatalogClaim(
          tag,
          evidence,
          release: claimRelease,
          edition: claimEdition,
          architecture: canonicalArchitectureId(text(data['architecture'])),
        );
        if (claim.isValid) claims.add(claim);
      }
    }
  }
  final tests = <CatalogTestResult>[];
  if (data['tests'] is List) {
    for (final value
        in (data['tests'] as List<Object?>).whereType<Map<String, Object?>>()) {
      final evidence = _evidence(value['evidence']);
      final testedAt = DateTime.tryParse('${value['testedAt']}');
      if (evidence == null || testedAt == null) continue;
      final test = CatalogTestResult(
        quickemuVersion: text(value['quickemuVersion']) ?? '',
        qemuVersion: text(value['qemuVersion']) ?? '',
        hostArchitecture: text(value['hostArchitecture']) ?? '',
        guestArchitecture: text(value['guestArchitecture']) ?? '',
        firmware: text(value['firmware']) ?? '',
        acceleration: text(value['acceleration']) ?? '',
        testedAt: testedAt,
        result: text(value['result']) ?? '',
        evidence: evidence,
        knownIssues: List.unmodifiable(
          (value['knownIssues'] is List
                  ? value['knownIssues']! as List<Object?>
                  : const <Object?>[])
              .whereType<String>(),
        ),
        verifiedTags: Set.unmodifiable(
          (value['verifiedTags'] is List
                  ? value['verifiedTags']! as List<Object?>
                  : const <Object?>[])
              .whereType<String>(),
        ),
      );
      if (test.hasContext) tests.add(test);
    }
  }
  final architecture = text(data['architecture']);
  final format = text(data['format']);
  final url = Uri.tryParse(text(data['downloadUrl']) ?? '');
  return CatalogArtifactMetadata(
    release: release,
    edition: edition,
    architecture: canonicalArchitectureId(architecture),
    format:
        catalogTagCategories[format]?.contains(
              CatalogTagCategory.installation,
            ) ==
            true
        ? format
        : null,
    language: text(data['language']),
    downloadBytes: positive(data['downloadBytes']),
    checksum: text(data['checksum']),
    downloadUrl:
        url != null &&
            ['https', 'http'].contains(url.scheme) &&
            url.userInfo.isEmpty
        ? url
        : null,
    publishedAt: DateTime.tryParse('${data['publishedAt']}'),
    endOfSupport: DateTime.tryParse('${data['endOfSupport']}'),
    requirements: SystemRequirements(
      minimumRamMiB: positive(req['minimumRamMiB']),
      recommendedRamMiB: positive(req['recommendedRamMiB']),
      minimumDiskGiB: positive(req['minimumDiskGiB']),
      recommendedDiskGiB: positive(req['recommendedDiskGiB']),
      minimumCpuCores: positive(req['minimumCpuCores']),
      requiresUefi: req['requiresUefi'] is bool
          ? req['requiresUefi'] as bool
          : null,
      requiresTpm: req['requiresTpm'] is bool
          ? req['requiresTpm'] as bool
          : null,
    ),
    claims: List.unmodifiable(claims),
    tests: List.unmodifiable(tests),
    editionTagsDeclared: editionTagsDeclared,
  );
}

/// Maps a backend-declared edition name onto taxonomy tags. Edition
/// names are upstream declarations ("GNOME", "Netinstall", "Cloud"), so
/// exact and normalized matches are safe; fuzzy substring matching is
/// deliberately avoided to keep claims honest.
Set<String> editionTagsFor(String edition) {
  final name = edition.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-');
  const desktops = {
    'gnome': 'gnome',
    'kde': 'kde-plasma',
    'plasma': 'kde-plasma',
    'plasma5': 'kde-plasma',
    'plasma6': 'kde-plasma',
    'xfce': 'xfce',
    'lxqt': 'lxqt',
    'lxde': 'lxde',
    'cinnamon': 'cinnamon',
    'mate': 'mate',
    'budgie': 'budgie',
    'deepin': 'deepin-desktop',
    'deepin-desktop': 'deepin-desktop',
    'unity': 'unity',
    'cosmic': 'cosmic',
    'pantheon': 'pantheon',
    'enlightenment': 'enlightenment',
    'trinity': 'trinity',
    'sway': 'sway',
    'hyprland': 'hyprland',
    'i3': 'i3',
    'i3wm': 'i3',
    'openbox': 'openbox',
    'fluxbox': 'fluxbox',
    'qtile': 'qtile',
    'phosh': 'phosh',
    'phosh-mobile': 'phosh',
    'lomiri': 'lomiri',
    'miracle-wm': 'miracle-wm',
    'miraclewm': 'miracle-wm',
    'ukui': 'ukui',
    'moksha': 'moksha',
    'plasma-mobile': 'plasma-mobile',
    'kde-mobile': 'plasma-mobile',
    'mobile': 'plasma-mobile',
    'cosmic-atomic': 'cosmic',
    'kinoite': 'kde-plasma',
    'silverblue': 'kde-plasma',
  };
  const installs = {
    'netinst': 'network-installer',
    'netinstall': 'network-installer',
    'network': 'network-installer',
    'mini': 'network-installer',
    'live': 'live',
    'live-dvd': 'live',
    'dvd': 'offline-installer',
    'dvd1': 'offline-installer',
    'cd': 'offline-installer',
    'full': 'offline-installer',
    'everything': 'offline-installer',
    'installer': 'installer',
    'graphical': 'graphical-installer',
    'text': 'text-installer',
    'server': 'server',
    'desktop': 'desktop',
    'minimal': 'minimal',
    'lite': 'lightweight',
    'light': 'lightweight',
    'core': 'minimal',
    'base': 'minimal',
    'netboot': 'netboot',
    'pxe': 'pxe',
    'rescue': 'rescue',
    'recovery': 'recovery',
    'lts': 'lts',
    'cloud': 'cloud-image',
    'cloudimg': 'cloud-image',
    'cloud-image': 'cloud-image',
    'virt': 'virtual-machine',
    'virtual': 'virtual-machine',
    'preinstalled': 'preinstalled-image',
    'appliance': 'appliance-image',
    'container': 'container-image',
    'containerd': 'container-image',
    'docker': 'container-image',
  };
  const tech = {
    'runit': 'runit',
    'openrc': 'openrc',
    'systemd': 'systemd',
    'bios': 'bios-compatible',
    'uefi': 'uefi-compatible',
    'secureboot': 'secure-boot',
  };
  String? one(Map<String, String> table, String key) => table[key];
  final tags = <String>{
    ?one(desktops, name),
    ?one(installs, name),
    ?one(tech, name),
  };
  if (name.contains('runit')) {
    tags.addAll({'runit', 'non-systemd'});
  }
  if (name.contains('netinst') || name.contains('net-install')) {
    tags.add('network-installer');
  }
  if (name == 'cloud' || name.contains('cloud-')) {
    tags.addAll({'cloud', 'cloud-image'});
  }
  if (name.contains('server')) tags.add('server');
  return Set.unmodifiable(tags);
}

CatalogEvidence? _evidence(Object? raw) {
  if (raw is! Map ||
      raw['source'] is! String ||
      (raw['source'] as String).trim().isEmpty) {
    return null;
  }
  final kind = CatalogEvidenceKind.values
      .where((kind) => kind.name == raw['kind'])
      .firstOrNull;
  if (kind == null) return null;
  return CatalogEvidence(
    source: raw['source'] as String,
    kind: kind,
    observedAt: DateTime.tryParse('${raw['observedAt']}'),
  );
}
