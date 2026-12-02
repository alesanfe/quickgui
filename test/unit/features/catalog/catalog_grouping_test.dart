import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/domain/catalog_grouping.dart';
import 'package:quickgui/features/catalog/domain/option.dart';

Option _opt(String slug, [Map<String, Object?>? detail]) =>
    Option(slug, 'quickget', detail: detail);

Map<String, Object?> _detail({
  String? name,
  String? version,
  String? releaseDate,
  String? releaseLevel,
  String? uiTypes,
  String? bootScript,
  String? sourceUrl,
  Object? debShots,
  Object? screenshots,
  Map<String, Object?>? os,
}) => {
  'name': ?name,
  'version': ?version,
  'release_date': ?releaseDate,
  'release_level': ?releaseLevel,
  'ui_types': ?uiTypes,
  'boot_script': ?bootScript,
  'orig_source_url': ?sourceUrl,
  'deb_shots': ?debShots,
  'screenshots': ?screenshots,
  'os': ?os,
};

Map<String, Object?> _os({String? name, String? familyName, String? uiTypes}) =>
    {'name': ?name, 'family_name': ?familyName, 'ui_types': ?uiTypes};

void main() {
  group('catalogFamilyKey', () {
    test('takes first component of comma-joined family_name', () {
      expect(
        catalogFamilyKey(_os(familyName: 'BSD, Berkeley Software')),
        'BSD',
      );
    });
    test('returns unknown when absent or blank', () {
      expect(catalogFamilyKey(null), catalogUnknownKey);
      expect(catalogFamilyKey(_os()), catalogUnknownKey);
      expect(catalogFamilyKey(_os(familyName: '  ')), catalogUnknownKey);
    });
  });

  group('catalogEraKey', () {
    test('decade buckets from varied date shapes', () {
      expect(catalogEraKey('1995-08-24'), '1990s');
      expect(catalogEraKey('1981'), '1980s');
      expect(catalogEraKey('2004-09-24?'), '2000s');
      expect(catalogEraKey('2026-10-05'), '2020s');
    });
    test('unknown when unparseable', () {
      expect(catalogEraKey(null), catalogUnknownKey);
      expect(catalogEraKey('?'), catalogUnknownKey);
      expect(catalogEraKey(''), catalogUnknownKey);
    });
  });

  group('catalogInterfaceKey', () {
    test('gui wins over cli in mixed types', () {
      expect(catalogInterfaceKey('cli, gui/desktop'), 'gui');
      expect(catalogInterfaceKey('gui'), 'gui');
      expect(catalogInterfaceKey('cli, gui/mobile'), 'gui');
    });
    test('cli and tui', () {
      expect(catalogInterfaceKey('cli'), 'cli');
      expect(catalogInterfaceKey('cli, tui'), 'cli');
      expect(catalogInterfaceKey('tui'), 'tui');
    });
    test('falls back to os.ui_types then unknown', () {
      expect(catalogInterfaceKey(null), catalogUnknownKey);
    });
  });

  group('catalogEmulatorKey', () {
    test('collapses qemu_* onto qemu', () {
      expect(catalogEmulatorKey('qemu_hd'), 'qemu');
      expect(catalogEmulatorKey('qemu_fd'), 'qemu');
      expect(catalogEmulatorKey('qemu_generic'), 'qemu');
    });
    test('period emulators and other', () {
      expect(catalogEmulatorKey('86box'), '86box');
      expect(catalogEmulatorKey('bochs'), 'bochs');
      expect(catalogEmulatorKey('pce_5160_mda'), 'pce');
      expect(catalogEmulatorKey('mame_ct486'), 'mame');
      expect(catalogEmulatorKey(null), catalogUnknownKey);
    });
  });

  group('catalogAttributes', () {
    test('extracts all fields from a rich detail', () {
      final a = catalogAttributes(
        _opt(
          'windows-95',
          _detail(
            releaseDate: '1995-08-24',
            releaseLevel: 'stable',
            uiTypes: 'cli, gui/desktop',
            bootScript: 'qemu_hd',
            sourceUrl: 'https://example.com',
            debShots: 2,
            os: _os(
              name: 'Windows 9x',
              familyName: '86/PC/MS-DOS and compatible, Win9x',
            ),
          ),
        ),
      );
      expect(a.family, '86/PC/MS-DOS and compatible');
      expect(a.era, '1990s');
      expect(a.interfaceKind, 'gui');
      expect(a.emulator, 'qemu');
      expect(a.hasScreenshot, isTrue);
      expect(a.hasSource, isTrue);
      expect(a.preRelease, isFalse);
    });

    test('web screenshots list counts as screenshot', () {
      final a = catalogAttributes(
        _opt('x', _detail(screenshots: ['https://x/1.png'])),
      );
      expect(a.hasScreenshot, isTrue);
    });

    test('preRelease covers alpha/beta/rc but not stable', () {
      CatalogOptionAttributes lvl(String l) =>
          catalogAttributes(_opt('x', _detail(releaseLevel: l)));
      expect(lvl('beta').preRelease, isTrue);
      expect(lvl('alpha').preRelease, isTrue);
      expect(lvl('pre-alpha').preRelease, isTrue);
      expect(lvl('release-candidate').preRelease, isTrue);
      expect(lvl('stable').preRelease, isFalse);
      expect(lvl('').preRelease, isFalse);
    });

    test('detail-less option yields all-unknown attributes', () {
      final a = catalogAttributes(_opt('plain'));
      expect(a.family, catalogUnknownKey);
      expect(a.era, catalogUnknownKey);
      expect(a.interfaceKind, catalogUnknownKey);
      expect(a.emulator, catalogUnknownKey);
      expect(a.hasScreenshot, isFalse);
      expect(a.hasSource, isFalse);
      expect(a.preRelease, isFalse);
    });

    test('ui_types falls back to os.ui_types', () {
      final a = catalogAttributes(_opt('x', _detail(os: _os(uiTypes: 'cli'))));
      expect(a.interfaceKind, 'cli');
    });
  });

  group('catalogRichOption', () {
    test('true with os map or family_name', () {
      expect(catalogRichOption(_opt('x', _detail(os: _os(name: 'A')))), isTrue);
      expect(catalogRichOption(_opt('x', _detail(name: 'n'))), isFalse);
      expect(catalogRichOption(_opt('x')), isFalse);
    });
  });

  group('catalogGroupKey', () {
    final a = catalogAttributes(
      _opt(
        'x',
        _detail(
          releaseDate: '1995',
          uiTypes: 'cli',
          bootScript: 'qemu_hd',
          os: _os(familyName: 'BSD'),
        ),
      ),
    );
    test('maps each dimension', () {
      expect(catalogGroupKey(a, CatalogGroupBy.family), 'BSD');
      expect(catalogGroupKey(a, CatalogGroupBy.era), '1990s');
      expect(catalogGroupKey(a, CatalogGroupBy.interface), 'cli');
      expect(catalogGroupKey(a, CatalogGroupBy.emulator), 'qemu');
    });
  });

  group('CatalogAdvancedFilter', () {
    CatalogOptionAttributes attrs({
      String family = 'BSD',
      String era = '1990s',
      String iface = 'gui',
      String emu = 'qemu',
      bool shots = false,
      bool src = false,
      bool pre = false,
    }) => CatalogOptionAttributes(
      family: family,
      era: era,
      interfaceKind: iface,
      emulator: emu,
      hasScreenshot: shots,
      hasSource: src,
      preRelease: pre,
    );

    test('empty filter matches everything and reports empty', () {
      final f = CatalogAdvancedFilter();
      expect(f.isEmpty, isTrue);
      expect(f.activeCount, 0);
      expect(f.matches(attrs()), isTrue);
    });

    test('OR within a dimension, AND across dimensions', () {
      final f = CatalogAdvancedFilter(
        families: {'BSD', 'OS/2'},
        eras: {'1990s'},
      );
      expect(f.activeCount, 3);
      expect(f.matches(attrs()), isTrue);
      expect(f.matches(attrs(family: 'OS/2')), isTrue);
      expect(f.matches(attrs(family: 'Minix')), isFalse);
      expect(f.matches(attrs(era: '2000s')), isFalse);
    });

    test('toggles constrain independently', () {
      final f = CatalogAdvancedFilter(
        onlyWithScreenshots: true,
        onlyWithSource: true,
        onlyPreRelease: true,
      );
      expect(f.activeCount, 3);
      expect(f.matches(attrs(shots: true, src: true, pre: true)), isTrue);
      expect(f.matches(attrs(shots: true, src: true)), isFalse);
      expect(f.matches(attrs(src: true, pre: true)), isFalse);
    });

    test('copyWith preserves untouched fields', () {
      final f = CatalogAdvancedFilter(families: {'BSD'})
          .copyWith(eras: {'2000s'});
      expect(f.families, {'BSD'});
      expect(f.eras, {'2000s'});
      expect(f.isEmpty, isFalse);
    });
  });
}
