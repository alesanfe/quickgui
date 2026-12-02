import 'dart:convert';

import 'package:tuple/tuple.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/application/catalog_artifact_metadata.dart';

import 'package:quickgui/core/errors/failure.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';

/// Use case: load the OS catalogue (structured JSON, CSV fallback).
/// Returns raw rows [displayName, os, release, option, downloader].
class LoadCatalog {
  LoadCatalog(this._backend);
  final VirtualizationBackend _backend;

  Future<Result<List<List<String>>>> call() async {
    if (!await _backend.checkAvailability()) {
      return const Err(
        Failure('backend.unavailable', 'Virtualization backend not found'),
      );
    }
    return Ok(await _backend.listOperatingSystems());
  }
}

/// Loads the OS catalogue and parses it into domain objects.
Future<List<OperatingSystem>> loadOperatingSystems(
  VirtualizationBackend backend,
) async {
  final rows = await backend.listOperatingSystems();
  final output = <OperatingSystem>[];
  OperatingSystem? currentOperatingSystem;
  Version? currentVersion;

  for (final chunks in rows) {
    // A truncated CSV line (or an unbalanced quote collapsing fields)
    // can yield fewer than the 4 columns the row layout requires —
    // skip it rather than RangeError the whole catalogue load.
    if (chunks.length < 4) continue;
    Tuple5<String, String, String, String, String> supportedVersion;
    final chunksTyped = chunks.cast<String>();
    if (chunksTyped.length == 4) // Legacy version of quickget
    {
      supportedVersion = Tuple5.fromList([...chunksTyped, "curl"]);
    } else {
      final t5 = [
        chunks[0],
        chunks[1],
        chunks[2],
        chunks[3],
        chunks[4],
      ].toList();
      supportedVersion = Tuple5.fromList(t5);
    }

    if (currentOperatingSystem?.code != supportedVersion.item2) {
      currentOperatingSystem = OperatingSystem(
        supportedVersion.item1,
        supportedVersion.item2,
      );
      if (chunks.length > 5) {
        currentOperatingSystem.metadata = mergeCatalogMetadata(
          currentOperatingSystem.metadata,
          chunks[5],
        );
      }
      output.add(currentOperatingSystem);
      currentVersion = null;
    }
    if (currentVersion?.version != supportedVersion.item3) {
      currentVersion = Version(supportedVersion.item3);
      currentOperatingSystem!.versions.add(currentVersion);
    }
    currentVersion!.options.add(
      Option(
        supportedVersion.item4,
        supportedVersion.item5,
        detail: _optionDetail(chunks),
      ),
    );
    final metadata = currentOperatingSystem!.metadata;
    if (!metadata.artifacts.any(
      (a) =>
          a.release == supportedVersion.item3 &&
          a.edition == supportedVersion.item4,
    )) {
      currentOperatingSystem.metadata = CatalogSystemMetadata(
        family: metadata.family,
        claims: metadata.claims,
        ranking: metadata.ranking,
        artifacts: List.unmodifiable([
          ...metadata.artifacts,
          catalogArtifactFromRow(
            supportedVersion.item3,
            supportedVersion.item4,
          ),
        ]),
      );
    }
  }

  await _mergeOsInfo(backend, output);
  return output;
}

/// Decodes the optional 7th row chunk — the `Detail` object
/// `quickget --list-json` emits for editions with curator metadata
/// (OS Museum machines). Returns null for legacy/CSV rows and for
/// malformed payloads; detail is display-only so a bad chunk must
/// never break catalogue loading.
Map<String, Object?>? _optionDetail(List<String> chunks) {
  if (chunks.length < 7) return null;
  try {
    final decoded = jsonDecode(chunks[6]);
    if (decoded is Map) return Map<String, Object?>.from(decoded);
  } catch (_) {}
  return null;
}

/// Enriches catalogue entries with the one-line descriptions that
/// `quickget --show` prints for every OS (backed by info.json
/// upstream). The dump is keyed by display name, which is the same
/// field the OS rows carry — an exact match. Best-effort: an older
/// or failing backend simply leaves descriptions null.
Future<void> _mergeOsInfo(
  VirtualizationBackend backend,
  List<OperatingSystem> systems,
) async {
  ProcResult result;
  try {
    result = await backend.runQuickget(['--show']);
  } catch (_) {
    return;
  }
  if (result.exitCode != 0) return;
  final info = parseOsInfo('${result.stdout}');
  if (info.isEmpty) return;
  for (final os in systems) {
    os.description ??= info[os.name];
  }
}

/// Parses `quickget --show` output: blank-line-separated blocks of
///
///     Display Name
///      - Credentials:\tvalue
///      - Website:\turl
///      - Description:\ttext
///
/// Keyed by display name → description.
CatalogSystemMetadata mergeCatalogMetadata(
  CatalogSystemMetadata fallback,
  String raw,
) {
  try {
    final data = jsonDecode(raw);
    if (data is! Map || data['schemaVersion'] != 1) return fallback;
    final architectures = data['systemArchitectures'] is List
        ? data['systemArchitectures'] as List<Object?>
        : const <Object?>[];
    final artifacts = <CatalogArtifactMetadata>[
      ...fallback.artifacts,
      if (data['artifacts'] is List)
        for (final raw
            in (data['artifacts'] as List<Object?>)
                .whereType<Map<String, Object?>>())
          if (raw['release'] is String && raw['edition'] is String)
            catalogArtifactFromRow(
              raw['release']! as String,
              raw['edition']! as String,
              data: Map<String, dynamic>.from(raw),
            ),
    ];
    final tags = <String>{
      for (final value in architectures.whereType<String>())
        ?canonicalArchitectureId(value),
    };
    const evidence = CatalogEvidence(
      source: 'quickget structured system architecture declarations; not per-release verification',
      kind: CatalogEvidenceKind.backend,
    );
    const factEvidence = CatalogEvidence(
      source: 'quickget catalog declarations; descriptive, not per-release test evidence',
      kind: CatalogEvidenceKind.backend,
    );
    final facts = data['facts'] is Map
        ? Map<String, dynamic>.from(data['facts'] as Map)
        : const <String, dynamic>{};
    final claims = <CatalogClaim>[
      ...fallback.claims,
      for (final id in tags) CatalogClaim(id, evidence),
      if (tags.length > 1) const CatalogClaim('multiarch', evidence),
      ..._factClaims(facts, factEvidence),
    ];
    return CatalogSystemMetadata(
      family: fallback.family,
      claims: List.unmodifiable(claims),
      artifacts: List.unmodifiable(artifacts),
      ranking: fallback.ranking,
    );
  } on FormatException {
    return fallback;
  }
}

/// Maps the backend's declared catalogue facts onto taxonomy tags.
/// Each entry's `facts` carries upstream declarations about the system
/// (status, image type, download mechanism, license, boot mode, support
/// level) — they describe how quickget obtains and classifies the
/// image, never that a download or boot was verified.
Iterable<CatalogClaim> _factClaims(
  Map<String, dynamic> facts,
  CatalogEvidence evidence,
) {
  const statusTags = {
    'active': 'active',
    'experimental': 'experimental',
    'archived': 'archived',
    'discontinued': 'discontinued',
    'inactive': 'inactive',
    'maintenance': 'maintenance-mode',
    'beta': 'experimental',
  };
  const supportTags = {
    'stable': 'stable',
    'community': 'community-maintained',
    'experimental': 'experimental',
    'vendor': 'vendor-maintained',
    'lts': 'lts',
    'rolling': 'rolling-release',
  };
  const imageTags = {
    'iso': 'iso',
    'qcow2': 'qcow2',
    'raw': 'raw-image',
    'zip': 'compressed',
    'ova': 'ova',
    'vhd': 'vhd',
    'vhdx': 'vhdx',
    'vmdk': 'vmdk',
    'img': 'img',
    'tarball': 'tarball',
  };
  const downloadTags = {
    'mirror': 'mirror-source',
    'direct': 'official-source',
    'archived': 'archive-source',
    'manual': 'manual-download',
    'authentication': 'authentication-required',
    'auth': 'authentication-required',
  };
  const licenseTags = {
    'redistributable': 'redistributable',
    'open-source': 'open-source',
    'proprietary': 'proprietary',
    'restricted': 'redistribution-restricted',
    'evaluation': 'evaluation',
    'commercial': 'commercial',
    'freeware': 'freeware',
    'mixed': 'mixed-license',
  };
  String? first(Map<String, String> table, Object? key) =>
      key is String ? table[key] : null;
  final tags = <String>{
    ?first(statusTags, facts['status']),
    ?first(supportTags, facts['supportLevel']),
    ?first(imageTags, facts['imageType']),
    ?first(downloadTags, facts['downloadMode']),
    ?first(licenseTags, facts['license']),
  };
  switch (facts['bootMode']) {
    case 'uefi':
      tags.add('uefi-only');
    case 'bios':
      tags.add('bios-only');
    case 'both':
      tags.add('bios-compatible');
      tags.add('uefi-compatible');
  }
  return [for (final id in tags) CatalogClaim(id, evidence)];
}

Map<String, String> parseOsInfo(String output) {
  final descriptions = <String, String>{};
  String? name;
  void flush(String? description) {
    if (name != null && description != null && description.isNotEmpty) {
      descriptions[name!] = description;
    }
    name = null;
  }

  String? pending;
  for (final line in output.split('\n')) {
    if (line.startsWith(' - ')) {
      final sep = line.indexOf(':');
      if (sep != -1 && line.substring(3, sep).trim() == 'Description') {
        pending = line.substring(sep + 1).trim();
      }
    } else if (line.trim().isEmpty) {
      flush(pending);
      pending = null;
    } else {
      name = line.trim();
    }
  }
  flush(pending);
  return descriptions;
}
