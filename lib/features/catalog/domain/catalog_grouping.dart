import 'package:quickgui/features/catalog/domain/option.dart';

/// How the option list is sectioned. Only meaningful for editions that
/// carry curator `detail` metadata (OS Museum machines); flat for the
/// rest of the catalogue.
enum CatalogGroupBy { family, era, interface, emulator, none }

/// Filterable/grouping attributes extracted once per option from its
/// `detail` map. Every field is derived — never stored upstream.
class CatalogOptionAttributes {
  const CatalogOptionAttributes({
    required this.family,
    required this.era,
    required this.interfaceKind,
    required this.emulator,
    required this.hasScreenshot,
    required this.hasSource,
    required this.preRelease,
  });

  /// Broad OS-family bucket — first component of the museum's
  /// `os.family_name` (comma-joined multi-path collapsed to its head).
  final String family;

  /// Release decade key (`1980s`…`2020s`) or [catalogUnknownKey].
  final String era;

  /// `gui` / `cli` / `tui` / `other` — GUI wins ties because it is the
  /// headline capability of a mixed `cli, gui` machine.
  final String interfaceKind;

  /// `qemu` / `86box` / `bochs` / `pce` / `mame` / `other`.
  final String emulator;

  final bool hasScreenshot;
  final bool hasSource;
  final bool preRelease;
}

/// Sentinel group key for options whose attribute cannot be derived.
const catalogUnknownKey = '∅';

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

Map<String, Object?>? _map(Object? v) =>
    v is Map ? Map<String, Object?>.from(v) : null;

/// First component of a comma-joined family display name.
String catalogFamilyKey(Map<String, Object?>? os) {
  final fn = _str(os?['family_name']);
  if (fn == null) return catalogUnknownKey;
  final head = fn.split(',').first.trim();
  return head.isEmpty ? catalogUnknownKey : head;
}

/// Decade bucket from a release/build date string. Accepts any leading
/// 4-digit year (`1995-08-24`, `1994`, `2004?`); unparseable → unknown.
String catalogEraKey(String? date) {
  if (date == null) return catalogUnknownKey;
  final m = RegExp(r'(19|20)\d{2}').firstMatch(date);
  if (m == null) return catalogUnknownKey;
  final year = int.parse(m.group(0)!);
  return '${year ~/ 10 * 10}s';
}

/// Interface bucket from the museum `ui_types` vocabulary
/// (`cli`, `gui`, `gui/desktop`, `cli, gui`, `tui`, …).
String catalogInterfaceKey(String? uiTypes) {
  if (uiTypes == null) return catalogUnknownKey;
  if (uiTypes.contains('gui')) return 'gui';
  if (uiTypes.contains('cli')) return 'cli';
  if (uiTypes.contains('tui')) return 'tui';
  return catalogUnknownKey;
}

/// Emulator bucket from `boot_script` — collapses the qemu_* family and
/// the period-accurate emulators onto their product names.
String catalogEmulatorKey(String? bootScript) {
  if (bootScript == null || bootScript.isEmpty) return catalogUnknownKey;
  if (bootScript.startsWith('qemu')) return 'qemu';
  if (bootScript.startsWith('pce')) return 'pce';
  if (bootScript.startsWith('mame')) return 'mame';
  return bootScript;
}

/// Extracts the grouping/filter attributes of one option. Returns
/// attributes even for detail-less options (all unknown/false) so the
/// caller can uniformly test [catalogRichOption].
CatalogOptionAttributes catalogAttributes(Option option) {
  final d = option.detail;
  final os = _map(d?['os']);
  final uiTypes = _str(d?['ui_types']) ?? _str(os?['ui_types']);
  final shots = d?['screenshots'];
  final debShots = d?['deb_shots'];
  final hasShots =
      (debShots is num && debShots > 0) ||
      (shots is List && shots.isNotEmpty) ||
      (shots is String && shots.isNotEmpty);
  final level = _str(d?['release_level'])?.toLowerCase();
  return CatalogOptionAttributes(
    family: catalogFamilyKey(os),
    era: catalogEraKey(_str(d?['release_date']) ?? _str(d?['build_date'])),
    interfaceKind: catalogInterfaceKey(uiTypes),
    emulator: catalogEmulatorKey(_str(d?['boot_script'])),
    hasScreenshot: hasShots,
    hasSource: _str(d?['orig_source_url']) != null,
    preRelease: level != null && level != 'stable' && level != 'release',
  );
}

/// Whether the option carries enough curator metadata to be grouped or
/// advanced-filtered. Detail-less editions keep the flat picker.
bool catalogRichOption(Option option) {
  final d = option.detail;
  return d != null && (d['os'] is Map || _str(d['family_name']) != null);
}

/// Friendly product name for an emulator group key — used by both the
/// option grouping headers and the download dialog's museum recap.
String catalogEmulatorName(String key) => switch (key) {
  'qemu' => 'QEMU',
  '86box' => '86Box',
  'bochs' => 'Bochs',
  'pce' => 'PCE/PCem',
  'mame' => 'MAME',
  _ => key,
};

/// Whether an emulator group key names a period-accurate emulator that
/// quickemu cannot launch natively (86Box/Bochs/PCE/MAME). The 'qemu'
/// family and unknown keys are not flagged.
bool catalogPeriodEmulatorKey(String key) =>
    key != 'qemu' && key != catalogUnknownKey;

/// Whether the museum boot script targets a period-accurate emulator
/// (86Box/Bochs/PCE/MAME) that quickemu cannot honour natively — the
/// launcher always spawns QEMU, so these guests run with reduced
/// timing fidelity. Unknown/empty scripts are not flagged.
bool catalogNeedsPeriodEmulator(String? bootScript) =>
    catalogPeriodEmulatorKey(catalogEmulatorKey(bootScript));

/// Section key for the requested grouping dimension — the value stored
/// in the filter sets and compared for equality; display labels are
/// resolved separately in the presentation layer.
String catalogGroupKey(CatalogOptionAttributes a, CatalogGroupBy g) =>
    switch (g) {
      CatalogGroupBy.family => a.family,
      CatalogGroupBy.era => a.era,
      CatalogGroupBy.interface => a.interfaceKind,
      CatalogGroupBy.emulator => a.emulator,
      CatalogGroupBy.none => catalogUnknownKey,
    };

/// Advanced metadata filter. Within a dimension selections OR together
/// (empty = unconstrained); across dimensions they AND. The three
/// toggles each add an independent constraint.
class CatalogAdvancedFilter {
  CatalogAdvancedFilter({
    Set<String>? families,
    Set<String>? eras,
    Set<String>? interfaces,
    Set<String>? emulators,
    this.onlyWithScreenshots = false,
    this.onlyWithSource = false,
    this.onlyPreRelease = false,
  }) : families = families ?? {},
       eras = eras ?? {},
       interfaces = interfaces ?? {},
       emulators = emulators ?? {};

  final Set<String> families;
  final Set<String> eras;
  final Set<String> interfaces;
  final Set<String> emulators;

  /// Mutable toggles — the advanced-filter sheet edits a draft in
  /// place, so these cannot be final.
  bool onlyWithScreenshots;
  bool onlyWithSource;
  bool onlyPreRelease;

  bool get isEmpty =>
      families.isEmpty &&
      eras.isEmpty &&
      interfaces.isEmpty &&
      emulators.isEmpty &&
      !onlyWithScreenshots &&
      !onlyWithSource &&
      !onlyPreRelease;

  /// Number of active constraints — drives the filter-badge count.
  int get activeCount =>
      families.length +
      eras.length +
      interfaces.length +
      emulators.length +
      (onlyWithScreenshots ? 1 : 0) +
      (onlyWithSource ? 1 : 0) +
      (onlyPreRelease ? 1 : 0);

  CatalogAdvancedFilter copyWith({
    Set<String>? families,
    Set<String>? eras,
    Set<String>? interfaces,
    Set<String>? emulators,
    bool? onlyWithScreenshots,
    bool? onlyWithSource,
    bool? onlyPreRelease,
  }) => CatalogAdvancedFilter(
    families: families ?? this.families,
    eras: eras ?? this.eras,
    interfaces: interfaces ?? this.interfaces,
    emulators: emulators ?? this.emulators,
    onlyWithScreenshots: onlyWithScreenshots ?? this.onlyWithScreenshots,
    onlyWithSource: onlyWithSource ?? this.onlyWithSource,
    onlyPreRelease: onlyPreRelease ?? this.onlyPreRelease,
  );

  bool matches(CatalogOptionAttributes a) {
    if (families.isNotEmpty && !families.contains(a.family)) return false;
    if (eras.isNotEmpty && !eras.contains(a.era)) return false;
    if (interfaces.isNotEmpty && !interfaces.contains(a.interfaceKind)) {
      return false;
    }
    if (emulators.isNotEmpty && !emulators.contains(a.emulator)) {
      return false;
    }
    if (onlyWithScreenshots && !a.hasScreenshot) return false;
    if (onlyWithSource && !a.hasSource) return false;
    if (onlyPreRelease && !a.preRelease) return false;
    return true;
  }
}
