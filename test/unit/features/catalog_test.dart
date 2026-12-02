import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/catalog/application/load_catalog.dart';
import 'package:quickgui/features/catalog/domain/os_family.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/infrastructure/os_icon_assets.dart';

import '../../support/fakes/fake_virtualization_backend.dart';

void main() {
  test('catalogue use case reports unavailable backend', () async {
    final backend = FakeVirtualizationBackend()..available = false;
    final result = await LoadCatalog(backend)();
    expect(
      (result as Err<List<List<String>>>).failure.code,
      'backend.unavailable',
    );
  });

  test('catalogue use case preserves raw wire rows', () async {
    final rows = [
      ['Ubuntu', 'ubuntu', '24.04', 'desktop', 'curl'],
    ];
    final backend = FakeVirtualizationBackend()..catalog = rows;
    final result = await LoadCatalog(backend)();
    expect((result as Ok<List<List<String>>>).value, rows);
  });

  test(
    'domain catalogue groups OS releases and options in wire order',
    () async {
      final backend = FakeVirtualizationBackend()
        ..catalog = [
          ['Ubuntu', 'ubuntu', '24.04', 'desktop', 'curl'],
          ['Ubuntu', 'ubuntu', '24.04', 'server', 'zsync'],
          ['Ubuntu', 'ubuntu', '22.04', 'desktop', 'curl'],
          ['Debian', 'debian', '12', 'netinst', 'curl'],
        ];
      final result = await loadOperatingSystems(backend);
      expect(result.map((os) => os.code), ['ubuntu', 'debian']);
      expect(result.map((os) => os.name), ['Ubuntu', 'Debian']);
      expect(result.first.versions.map((v) => v.version), ['24.04', '22.04']);
      expect(result.first.versions.first.options.map((o) => o.option), [
        'desktop',
        'server',
      ]);
      expect(result.first.versions.first.options.map((o) => o.downloader), [
        'curl',
        'zsync',
      ]);
    },
  );

  test(
    'legacy catalogue supplies curl when downloader column is missing',
    () async {
      final backend = FakeVirtualizationBackend()
        ..catalog = [
          ['Ubuntu', 'ubuntu', '24.04', 'desktop'],
        ];
      final result = await loadOperatingSystems(backend);
      expect(result.single.versions.single.options.single.downloader, 'curl');
    },
  );

  test(
    'edition detail chunk lands on Option.detail; malformed chunk is null',
    () async {
      final backend = FakeVirtualizationBackend()
        ..catalog = [
          [
            'OS Museum',
            'vom',
            'latest',
            'gnuppix',
            'curl',
            '{"schemaVersion":1}',
            '{"name":"Gnuppix (Hurd/L4)","version":"2005-03-01"}',
          ],
          ['OS Museum', 'vom', 'latest', 'plain', 'curl'],
          [
            'OS Museum',
            'vom',
            'latest',
            'badjson',
            'curl',
            '{"schemaVersion":1}',
            '{not json',
          ],
        ];
      final result = await loadOperatingSystems(backend);
      final options = result.single.versions.single.options;
      expect(options[0].detail?['name'], 'Gnuppix (Hurd/L4)');
      expect(options[0].detail?['version'], '2005-03-01');
      expect(options[1].detail, isNull);
      expect(options[2].detail, isNull);
    },
  );

  test('empty catalogue produces no phantom operating systems', () async {
    expect(await loadOperatingSystems(FakeVirtualizationBackend()), isEmpty);
  });

  test('malformed short rows are skipped, not fatal', () async {
    // A truncated CSV line (or an unbalanced quote collapsing fields)
    // yields fewer than the 4 columns the row layout requires.
    // Indexing chunks[3..4] blindly would RangeError and take the
    // whole catalogue down with it.
    final backend = FakeVirtualizationBackend()
      ..catalog = [
        ['Ubuntu', 'ubuntu', '24.04', 'desktop', 'curl'],
        ['broken', 'row'],
        ['Debian', 'debian', '12', 'netinst', 'curl'],
      ];
    final result = await loadOperatingSystems(backend);
    expect(result.map((os) => os.code), ['ubuntu', 'debian']);
  });

  group('Version.declaresLts', () {
    test('true only when the release name literally says lts', () {
      expect(Version('24.03-LTS').declaresLts, isTrue);
      expect(Version('24.03-LTS-SP1').declaresLts, isTrue);
      expect(Version('noble-lts').declaresLts, isTrue);
      expect(Version('lts').declaresLts, isTrue);
      expect(Version('24.04').declaresLts, isFalse);
      expect(Version('latest').declaresLts, isFalse);
      expect(Version('bolts').declaresLts, isFalse);
      expect(Version('12.2lts').declaresLts, isFalse);
    });
  });

  group('resolveOsIconAsset', () {
    const icons = {
      'ubuntu': 'icons/quickemu/ubuntu.svg',
      'debian': 'icons/quickemu/debian.svg',
      'fedora': 'icons/quickemu/fedora.svg',
      'windows': 'icons/quickemu/windows.svg',
      'freebsd': 'icons/quickemu/freebsd.svg',
      'openbsd': 'icons/quickemu/openbsd.svg',
      'endeavoros': 'icons/quickemu/endeavoros.svg',
      'archlinux': 'icons/quickemu/archlinux.svg',
      'android': 'icons/quickemu/android.svg',
    };

    test('exact match wins over alias and strip rules', () {
      expect(resolveOsIconAsset(icons, 'ubuntu'), icons['ubuntu']);
      expect(resolveOsIconAsset(icons, 'openbsd'), icons['openbsd']);
    });

    test('spelling and base aliases resolve', () {
      expect(resolveOsIconAsset(icons, 'endeavouros'), icons['endeavoros']);
      expect(resolveOsIconAsset(icons, 'armbian'), icons['debian']);
      expect(resolveOsIconAsset(icons, 'linuxlite'), icons['ubuntu']);
    });

    test('-variant codes strip to the family icon', () {
      expect(resolveOsIconAsset(icons, 'ubuntu-server'), icons['ubuntu']);
      expect(resolveOsIconAsset(icons, 'ubuntu-cloud'), icons['ubuntu']);
      expect(resolveOsIconAsset(icons, 'fedora-cloud'), icons['fedora']);
      expect(resolveOsIconAsset(icons, 'windows-server'), icons['windows']);
      expect(resolveOsIconAsset(icons, 'debian-12'), icons['debian']);
      expect(resolveOsIconAsset(icons, 'android-x86'), icons['android']);
    });

    test('deep variants strip until a match', () {
      // centos-stream-cloud → centos-stream → alias → but icons map
      // here lacks centos-stream, so it strips to 'centos' → also
      // absent → null.
      expect(resolveOsIconAsset(icons, 'centos-stream-cloud'), isNull);
      final withCentos = {
        ...icons,
        'centos-stream': 'icons/quickemu/centos-stream.svg',
      };
      expect(
        resolveOsIconAsset(withCentos, 'centos-stream-cloud'),
        withCentos['centos-stream'],
      );
    });

    test('*buntu* flavours resolve to ubuntu', () {
      expect(resolveOsIconAsset(icons, 'edubuntu'), icons['ubuntu']);
      expect(resolveOsIconAsset(icons, 'ubuntudde'), icons['ubuntu']);
      expect(resolveOsIconAsset(icons, 'wubuntu'), icons['ubuntu']);
    });

    test('*bsd derives freebsd except netbsd', () {
      expect(resolveOsIconAsset(icons, 'ghostbsd'), icons['freebsd']);
      expect(resolveOsIconAsset(icons, 'hardenedbsd'), icons['freebsd']);
      expect(resolveOsIconAsset(icons, 'netbsd'), isNull);
    });

    test('unknown codes return null for the avatar fallback', () {
      expect(resolveOsIconAsset(icons, 'templeos'), isNull);
      expect(resolveOsIconAsset(icons, 'qubes'), isNull);
      expect(resolveOsIconAsset({}, 'ubuntu'), isNull);
    });
  });

  group('parseOsInfo', () {
    test('parses name-keyed description blocks', () {
      const dump = '''
4MLinux
 - Credentials:\t-
 - Website:\thttps://4mlinux.com/
 - Description:\tMinimalist Linux distribution.

9front
 - Credentials:\t-
 - Website:\thttp://9front.org/
 - Description:\tPlan 9 fork kept alive by the community.
''';
      final info = parseOsInfo(dump);
      expect(info['4MLinux'], 'Minimalist Linux distribution.');
      expect(info['9front'], 'Plan 9 fork kept alive by the community.');
      expect(info.length, 2);
    });

    test('skips entries without a description line', () {
      const dump = 'Noinfo\n - Credentials:\t-\n\n';
      expect(parseOsInfo(dump), isEmpty);
      expect(parseOsInfo(''), isEmpty);
    });
  });

  group('osFamilyFor', () {
    test('windows and macos families', () {
      expect(osFamilyFor('windows'), OsFamily.windows);
      expect(osFamilyFor('windows-server'), OsFamily.windows);
      expect(osFamilyFor('macos'), OsFamily.macos);
      expect(osFamilyFor('macos-golden'), OsFamily.macos);
    });

    test('bsd families by table and suffix, excluding truenas-scale', () {
      expect(osFamilyFor('freebsd'), OsFamily.freebsd);
      expect(osFamilyFor('netbsd'), OsFamily.netbsd);
      expect(osFamilyFor('openbsd'), OsFamily.openbsd);
      expect(osFamilyFor('dragonflybsd'), OsFamily.dragonflybsd);
      expect(osFamilyFor('ghostbsd'), OsFamily.freebsd);
      expect(osFamilyFor('pfsense'), OsFamily.freebsd);
      expect(osFamilyFor('truenas-core'), OsFamily.freebsd);
      expect(osFamilyFor('truenas-scale'), OsFamily.linux);
      expect(osFamilyFor('gnu-kfreebsd'), OsFamily.bsd);
    });

    test('android, dos, utility and other families', () {
      expect(osFamilyFor('blissos'), OsFamily.android);
      expect(osFamilyFor('freedos'), OsFamily.dos);
      expect(osFamilyFor('ventoy'), OsFamily.utility);
      expect(osFamilyFor('9front'), OsFamily.plan9);
      expect(osFamilyFor('haiku'), OsFamily.haiku);
      expect(osFamilyFor('reactos'), OsFamily.reactos);
      expect(osFamilyFor('openindiana'), OsFamily.illumos);
      expect(osFamilyFor('os2warp'), OsFamily.other);
    });

    test('linux is the default', () {
      expect(osFamilyFor('ubuntu'), OsFamily.linux);
      expect(osFamilyFor('debian-cloud'), OsFamily.linux);
      expect(osFamilyFor('templeos'), OsFamily.freestanding);
    });

    test('catalogued linux/android codes are not dumped into other', () {
      // Regression: these real catalogue codes were missing from the
      // family tables — pureos/ubuntu-touch/slitaz & friends fell
      // through to OsFamily.other (wrong family tag, icon and search),
      // and galliumos sat in the linux list despite being Android.
      for (final code in [
        'artixlinux',
        'opensuse-aeon',
        'pureos',
        'slitaz',
        'ubuntu-touch',
        'sailfish-x86',
        'webos-ose',
      ]) {
        expect(osFamilyFor(code), OsFamily.linux, reason: code);
      }
      for (final code in ['lineageos', 'phoenix-os', 'galliumos']) {
        expect(osFamilyFor(code), OsFamily.android, reason: code);
      }
    });
  });
}
