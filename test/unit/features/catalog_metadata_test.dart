import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/application/load_catalog.dart';
import 'package:quickgui/features/catalog/application/catalog_artifact_metadata.dart';
import 'package:quickgui/features/catalog/domain/catalog_curation.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/os_family.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';

import '../../support/fakes/fake_virtualization_backend.dart';

void main() {
  test(
    'vocabulary ids are kebab-case and multi-category membership is consistent',
    () {
      // ignore: deprecated_member_use_from_same_package
      expect(catalogTags.length, greaterThan(300));
      expect(
        catalogTagCategories.values.expand((cats) => cats).toSet(),
        CatalogTagCategory.values.toSet(),
      );
      // Canonical architecture ids use underscores (x86_64); every
      // other category stays strict kebab-case.
      final kebab = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');
      final arch = RegExp(r'^[a-z0-9]+(?:[-_][a-z0-9]+)*$');
      for (final entry in catalogTagCategories.entries) {
        final pattern =
            entry.value.every((c) => c == CatalogTagCategory.architecture)
            ? arch
            : kebab;
        expect(entry.key, matches(pattern));
        expect(entry.value, isNotEmpty);
      }
      // catalogTags keeps one category per id for compatibility; it must
      // always be one of the categories the id legitimately belongs to.
      // ignore: deprecated_member_use_from_same_package
      for (final entry in catalogTags.entries) {
        expect(catalogTagCategories[entry.key], contains(entry.value.category));
      }
    },
  );

  test(
    'curation separates family, purposes, bases and editorial selection',
    () {
      final kali = OperatingSystem('Kali', 'kali');
      expect(
        kali.tags,
        containsAll(['linux', 'debian', 'security', 'pentesting']),
      );
      expect(kali.tags, isNot(contains('popular')));
      final pop = OperatingSystem('Pop!_OS', 'popos');
      expect(pop.tags, containsAll(['ubuntu', 'debian']));
      expect(
        OperatingSystem('Ubuntu', 'ubuntu').metadata.ranking!.score,
        isNull,
      );
      expect(
        OperatingSystem('Ubuntu', 'ubuntu').metadata.ranking!.evidence.kind,
        CatalogEvidenceKind.editorial,
      );
      for (final code in [
        'kali',
        'ubuntu',
        'flatcar',
        'nixos',
        'windows',
        'haiku',
        'clonezilla',
      ]) {
        final metadata = curatedCatalogMetadata(code);
        expect(
          metadata.tagsFor(),
          containsAll([
            'download-untested',
            'quickemu-untested',
            'unknown-status',
          ]),
        );
        expect(metadata.claims.every((claim) => claim.isValid), isTrue);
        expect(metadata.tagsFor(), isNot(contains('unattended-supported')));
      }
    },
  );

  test('distinct non-Linux families no longer collapse into Other', () {
    const expected = {
      'haiku': OsFamily.haiku,
      'beos': OsFamily.beos,
      'reactos': OsFamily.reactos,
      '9front': OsFamily.plan9,
      'minix': OsFamily.minix,
      'gnu-hurd': OsFamily.hurd,
      'redoxos': OsFamily.redox,
      'openindiana': OsFamily.illumos,
      'templeos': OsFamily.freestanding,
    };
    for (final entry in expected.entries) {
      expect(osFamilyFor(entry.key), entry.value);
    }
    expect(osFamilyFor('not-in-catalogue'), OsFamily.other);
    expect(
      OperatingSystem('PDM', 'proxmox-datacenter-manager').tags,
      isNot(contains('hypervisor')),
    );
  });

  test('filters OR within a category and AND across categories', () {
    const filter = CatalogFilter(
      selected: {
        CatalogTagCategory.family: {'linux', 'bsd'},
        CatalogTagCategory.purpose: {'pentesting'},
        CatalogTagCategory.base: {'debian'},
      },
    );
    expect(OperatingSystem('Kali', 'kali').matchesFilters(filter), isTrue);
    expect(OperatingSystem('Ubuntu', 'ubuntu').matchesFilters(filter), isFalse);
    expect(const CatalogFilter().matches({}), isTrue);
  });

  test('legacy backend keeps unknown facts; optional architecture metadata is structural', () async {
    final backend = FakeVirtualizationBackend()
      ..catalog = [
        [
          'Kali',
          'kali',
          '2026',
          'gnome',
          'curl',
          jsonEncode({
            'schemaVersion': 1,
            'systemArchitectures': ['x86_64', 'aarch64', 'fictional'],
          }),
        ],
        ['Kali', 'kali', '2026', 'xfce', 'curl'],
      ];
    final os = (await loadOperatingSystems(backend)).single;
    expect(os.tags, containsAll(['x86_64', 'arm64', 'multiarch']));
    expect(os.tags, isNot(contains('gnome')));
    expect(
      os.metadata.tagsFor(release: '2026', edition: 'gnome'),
      contains('gnome'),
    );
    expect(
      os.metadata.tagsFor(release: '2026', edition: 'xfce'),
      isNot(contains('gnome')),
    );
    expect(
      os.metadata.tagsFor(release: '2026', edition: 'gnome'),
      isNot(contains('arm64')),
    );
    expect(os.metadata.artifacts.first.requirements.minimumRamMiB, isNull);
    final old = curatedCatalogMetadata('ubuntu');
    expect(identical(mergeCatalogMetadata(old, 'not json'), old), isTrue);
    expect(
      identical(mergeCatalogMetadata(old, '{"schemaVersion":9}'), old),
      isTrue,
    );
    expect(
      mergeCatalogMetadata(
        old,
        '{"schemaVersion":1,"systemArchitectures":[]}',
      ).tagsFor(),
      isNot(contains('x86_64')),
    );
  });

  test('wildcard artifact rows tag every concrete release/edition', () {
    // Backend contract: metadata.artifacts rows with "" release or
    // edition are wildcards — quickget resolves them per concrete
    // combo; the GUI consumer must union them into scoped queries.
    final wildcard = catalogArtifactFromRow(
      '',
      'Xfce',
      data: const {
        'tags': ['xfce'],
      },
    );
    final osLevel = catalogArtifactFromRow(
      '',
      '',
      data: const {
        'tags': ['desktop'],
      },
    );
    final exact = catalogArtifactFromRow(
      '42',
      'Xfce',
      data: const {
        'tags': ['workstation'],
      },
    );
    final meta = CatalogSystemMetadata(
      family: OsFamily.linux,
      artifacts: [wildcard, osLevel, exact],
    );
    // Edition wildcard applies to any release with edition Xfce.
    expect(
      meta.tagsFor(release: '42', edition: 'Xfce'),
      containsAll(['xfce', 'desktop', 'workstation']),
    );
    expect(
      meta.tagsFor(release: '41', edition: 'Xfce'),
      containsAll(['xfce', 'desktop']),
    );
    // Edition wildcard does not leak into other editions.
    expect(
      meta.tagsFor(release: '42', edition: 'KDE'),
      isNot(contains('xfce')),
    );
    expect(meta.tagsFor(release: '42', edition: 'KDE'), contains('desktop'));
    // Claims from wildcard rows drop only the wildcarded scope:
    // edition-level rows stay edition-scoped, OS-level rows are fully
    // unscoped.
    for (final claim in wildcard.claims) {
      expect(claim.release, isNull);
      expect(claim.edition, 'Xfce');
    }
    for (final claim in osLevel.claims) {
      expect(claim.release, isNull);
      expect(claim.edition, isNull);
    }
  });

  test('backend facts map to claims without claiming verification', () {
    final os = OperatingSystem('Kali', 'kali');
    os.metadata = mergeCatalogMetadata(
      os.metadata,
      jsonEncode({
        'schemaVersion': 1,
        'facts': {
          'status': 'active',
          'imageType': 'iso',
          'downloadMode': 'mirror',
          'license': 'redistributable',
          'bootMode': 'both',
          'supportLevel': 'stable',
          'homepage': 'https://kali.org/',
        },
      }),
    );
    expect(
      os.tags,
      containsAll([
        'active',
        'iso',
        'mirror-source',
        'redistributable',
        'bios-compatible',
        'uefi-compatible',
        'stable',
      ]),
    );
    // Mechanism/source facts do not count as download verification.
    expect(os.tags, isNot(contains('unknown-status')));
    expect(os.tags, contains('download-untested'));
    // Facts never mark anything as tested.
    expect(os.tags, isNot(contains('verified')));
    expect(os.tags, isNot(contains('quickemu-tested')));

    final restricted = OperatingSystem('Windows', 'windows');
    restricted.metadata = mergeCatalogMetadata(
      restricted.metadata,
      jsonEncode({
        'schemaVersion': 1,
        'facts': {
          'status': 'active',
          'imageType': 'iso',
          'downloadMode': 'direct',
          'license': 'restricted',
          'bootMode': 'uefi',
          'supportLevel': 'stable',
        },
      }),
    );
    expect(
      restricted.tags,
      containsAll([
        'official-source',
        'redistribution-restricted',
        'uefi-only',
      ]),
    );
    expect(restricted.tags, isNot(contains('bios-compatible')));
  });

  test('parser preserves metadata without changing legacy row shape', () {
    final raw = [
      {
        'Display Name': 'Kali',
        'OS': 'kali',
        'Release': '2026',
        'Option': 'gnome',
        'Downloader': 'curl',
        'Metadata': {
          'schemaVersion': 1,
          'systemArchitectures': ['x86_64'],
        },
      },
    ];
    expect(parseOsCatalogueJson(jsonEncode(raw))!.single.length, 6);
    raw.single.remove('Metadata');
    expect(parseOsCatalogueJson(jsonEncode(raw))!.single.length, 5);
  });

  test('parser carries the Detail object as a seventh row chunk', () {
    final raw = [
      {
        'Display Name': 'OS Museum',
        'OS': 'vom',
        'Release': 'latest',
        'Option': 'gnuppix',
        'Downloader': 'curl',
        'Metadata': {'schemaVersion': 1},
        'Detail': {
          'name': 'Gnuppix (Hurd/L4)',
          'version': '2005-03-01',
          'boot_script': 'qemu_cd',
          'size': 1619778,
        },
      },
    ];
    final row = parseOsCatalogueJson(jsonEncode(raw))!.single;
    expect(row.length, 7);
    final detail = jsonDecode(row[6]) as Map<String, Object?>;
    expect(detail['name'], 'Gnuppix (Hurd/L4)');
    expect(detail['boot_script'], 'qemu_cd');
  });

  test(
    'verification requires dated full context and cannot leak across artifacts',
    () {
      final data = {
        'architecture': 'arm64',
        'format': 'qcow2',
        'requirements': {
          'minimumRamMiB': 1024,
          'requiresUefi': true,
          'minimumDiskGiB': -5,
        },
        'claims': [
          {
            'tag': 'verified',
            'evidence': {
              'source': 'sha256 log',
              'kind': 'test',
              'observedAt': '2026-11-18T10:00:00Z',
            },
          },
          {
            'tag': 'kvm-tested',
            'evidence': {'source': 'editorial guess', 'kind': 'editorial'},
          },
        ],
        'tests': [
          {
            'quickemuVersion': '5.0',
            'qemuVersion': '10.0',
            'hostArchitecture': 'arm64',
            'guestArchitecture': 'arm64',
            'firmware': 'AAVMF',
            'acceleration': 'kvm',
            'testedAt': '2026-11-18T10:00:00Z',
            'result': 'pass',
            'verifiedTags': ['kvm-tested', 'unattended-supported'],
            'evidence': {'source': 'test run 42', 'kind': 'test'},
          },
        ],
      };
      final artifact = catalogArtifactFromRow('1', 'server', data: data);
      final fallback = curatedCatalogMetadata('ubuntu');
      final os = OperatingSystem('Ubuntu', 'ubuntu')
        ..metadata = CatalogSystemMetadata(
          family: fallback.family,
          claims: fallback.claims,
          artifacts: [
            artifact,
            catalogArtifactFromRow(
              '2',
              'desktop',
              data: {'architecture': 'x86-64'},
            ),
          ],
        );
      expect(artifact.requirements.minimumRamMiB, 1024);
      expect(artifact.requirements.minimumDiskGiB, isNull);
      expect(os.tags, isNot(contains('kvm-tested')));
      final scoped = os.metadata.tagsFor(
        release: '1',
        edition: 'server',
        architecture: 'arm64',
      );
      expect(
        scoped,
        containsAll(['kvm-tested', 'unattended-supported', 'verified']),
      );
      expect(scoped, isNot(contains('download-untested')));
      expect(
        os.matchesFilters(
          const CatalogFilter(
            selected: {
              CatalogTagCategory.architecture: {'x86_64'},
              CatalogTagCategory.compatibility: {'kvm-tested'},
            },
          ),
        ),
        isFalse,
      );
      expect(
        os.matchesFilters(
          const CatalogFilter(
            selected: {
              CatalogTagCategory.architecture: {'arm64'},
              CatalogTagCategory.compatibility: {'kvm-tested'},
            },
          ),
        ),
        isTrue,
      );
      final incomplete = Map<String, dynamic>.from(data)
        ..['tests'] = [
          {
            'testedAt': '2026-11-18T10:00:00Z',
            'verifiedTags': ['kvm-tested'],
            'evidence': {'source': 'incomplete', 'kind': 'test'},
          },
        ];
      expect(
        catalogArtifactFromRow('1', 'server', data: incomplete).tests,
        isEmpty,
      );
    },
  );

  test('test guestArchitecture aliases match the canonical artifact arch', () {
    // The artifact's `architecture` is canonicalized at ingest
    // ('amd64' → 'x86_64'); a test record written with the GO-style
    // spelling must still scope — otherwise verified tags silently
    // never surface for alias architectures.
    final artifact = catalogArtifactFromRow(
      '1',
      'server',
      data: {
        'architecture': 'x86_64',
        'tests': [
          {
            'quickemuVersion': '5.0',
            'qemuVersion': '10.0',
            'hostArchitecture': 'amd64',
            'guestArchitecture': 'amd64',
            'firmware': 'OVMF',
            'acceleration': 'kvm',
            'testedAt': '2026-11-18T10:00:00Z',
            'result': 'pass',
            'verifiedTags': ['kvm-tested'],
            'evidence': {'source': 'test run', 'kind': 'test'},
          },
        ],
      },
    );
    final meta = CatalogSystemMetadata(
      family: OsFamily.linux,
      artifacts: [artifact],
    );
    final tags = meta.tagsFor(
      release: '1',
      edition: 'server',
      architecture: 'x86_64',
    );
    expect(tags, contains('kvm-tested'));
  });
}
