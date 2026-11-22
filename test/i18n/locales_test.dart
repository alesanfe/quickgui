import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/localization/supported_locales.dart';

/// i18n locale-axis tests (QGU-020).
///
/// Structural msgid↔msgstr integrity lives in
/// test/unit/po_integrity_test.dart — this file owns what that one
/// cannot see: per-locale catalog coverage against the .pot, header
/// correctness, orphan catalogs and encoding validity.
///
/// Coverage reality (measured): en/es track the .pot at ~100%; the
/// community locales sit at ~71% and legitimately lag — the floors
/// below catch catastrophic entry loss, not normal translation lag.
void main() {
  final translations = Directory('assets/translations');

  List<File> poFiles() => translations
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.po'))
      .toList();

  /// Extracts msgid strings, joining adjacent "..." continuation
  /// lines the way gettext wraps long entries. Returns null for the
  /// header entry (msgid "") — callers filter it out.
  Set<String> msgids(String po) {
    final ids = <String>{};
    final lines = po.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final m = RegExp(r'^msgid "(.*)"\s*$').firstMatch(lines[i]);
      if (m == null) continue;
      var id = m.group(1)!;
      var j = i + 1;
      while (j < lines.length && lines[j].startsWith('"')) {
        id += lines[j].substring(1, lines[j].length - 1);
        j++;
      }
      i = j - 1;
      if (id.isNotEmpty) ids.add(id);
    }
    return ids;
  }

  Set<String> potMsgidSet() =>
      msgids(File('${translations.path}/quickgui.pot').readAsStringSync());

  /// Header msgstr block of a .po (the msgid "" entry).
  String headerBlock(String po) {
    final m = RegExp(r'msgid ""\s*\nmsgstr ""\s*\n((?:".*"\n)+)')
        .firstMatch(po);
    return m?.group(1) ?? '';
  }

  test('each supported locale has a .po file', () {
    for (final locale in supportedLocales) {
      final f = File('${translations.path}/$locale.po');
      expect(f.existsSync(), isTrue, reason: 'missing $locale.po');
    }
  });

  test('no .po catalog exists for an unsupported locale', () {
    // Catalogs kept on disk for locales commented out of
    // supportedLocales are known orphans — documented, not silent.
    // cy/gd/oc are commented out upstream; tr was never enabled.
    const knownOrphans = {'cy', 'gd', 'oc', 'tr'};
    final supported = supportedLocales.toSet();
    for (final f in poFiles()) {
      final stem = f.uri.pathSegments.last.replaceAll('.po', '');
      expect(
        supported.contains(stem) || knownOrphans.contains(stem),
        isTrue,
        reason: '$stem.po exists but $stem is not a supported locale',
      );
    }
  });

  test('every .po Language header matches its filename', () {
    for (final f in poFiles()) {
      final stem = f.uri.pathSegments.last.replaceAll('.po', '');
      final lang = RegExp(r'Language: ([^\n\\]+)')
          .firstMatch(headerBlock(f.readAsStringSync()));
      expect(lang, isNotNull, reason: '${f.path} has no Language header');
      final declared = lang!.group(1)!.trim();
      // Territory forms are legitimate: ja.po may declare ja_JP,
      // pt.po could declare pt_BR — compare the language part.
      final ok = declared.split('_').first == stem.split('_').first;
      expect(ok, isTrue, reason: '${f.path} declares Language: $declared');
    }
  });

  test('the .pot template exists, has a header entry and msgids', () {
    final pot = File('${translations.path}/quickgui.pot');
    expect(pot.existsSync(), isTrue);
    final content = pot.readAsStringSync();
    expect(content, contains('msgid ""'));
    expect(potMsgidSet().length, greaterThan(500));
  });

  test('every .po msgid exists in the .pot (bounded stale drift)', () {
    final pot = potMsgidSet();
    for (final f in poFiles()) {
      final name = f.uri.pathSegments.last;
      final extra = msgids(f.readAsStringSync()).difference(pot);
      expect(
        extra.length,
        lessThanOrEqualTo(5),
        reason:
            '$name carries ${extra.length} msgids absent from '
            'the .pot (stale entries): ${extra.take(3).join(' | ')}',
      );
    }
  });

  test('locale coverage floors hold against the .pot', () {
    final pot = potMsgidSet();
    for (final f in poFiles()) {
      final stem = f.uri.pathSegments.last.replaceAll('.po', '');
      final covered = msgids(f.readAsStringSync()).intersection(pot).length;
      // en is the source locale and es the maintained second —
      // both must track the .pot almost exactly. Community locales
      // are sparse by project norm (fill_translations.py: base-UI
      // coverage only, ~500 entries), so a ratio floor breaks as the
      // .pot grows — guard the absolute base-UI set instead.
      if (stem == 'en' || stem == 'es') {
        expect(
          covered / pot.length,
          greaterThanOrEqualTo(0.99),
          reason:
              '$stem.po covers ${(covered / pot.length * 100).toStringAsFixed(1)}% '
              'of the .pot (floor 99%)',
        );
      } else {
        expect(
          covered,
          greaterThanOrEqualTo(400),
          reason:
              '$stem.po covers $covered .pot msgids — below the '
              'sparse base-UI floor (400); likely truncated',
        );
      }
    }
  });

  test('locale tiers match measured catalog coverage (I18N-001)', () {
    // Stable locales must track the .pot; experimental ones are
    // honestly labelled in the picker. Guard the classification
    // itself: a locale promoted to stable without data fails here.
    final pot = potMsgidSet();
    for (final locale in supportedLocales) {
      final f = File('${translations.path}/$locale.po');
      final covered =
          msgids(f.readAsStringSync()).intersection(pot).length / pot.length;
      if (localeTier(locale) == LocaleTier.stable) {
        expect(
          covered,
          greaterThanOrEqualTo(0.99),
          reason:
              '$locale is tiered stable but covers '
              '${(covered * 100).toStringAsFixed(1)}% of the .pot',
        );
      } else {
        expect(
          covered,
          lessThan(0.5),
          reason:
              '$locale is tiered experimental yet covers '
              '${(covered * 100).toStringAsFixed(1)}% of the .pot — '
              'promote it to stableLocales if it truly is',
        );
      }
    }
    // en/es are the maintained pair — the stable set must not drift
    // silently in either direction.
    expect(stableLocales, {'en', 'es'});
  });

  test('plural-using catalogs declare Plural-Forms', () {
    for (final f in poFiles()) {
      final content = f.readAsStringSync();
      if (content.contains('msgid_plural')) {
        expect(
          headerBlock(content),
          contains('Plural-Forms:'),
          reason: '${f.path} uses msgid_plural without Plural-Forms',
        );
      }
    }
  });

  test('all .po files are strict UTF-8', () {
    for (final f in poFiles()) {
      expect(
        () => utf8.decode(f.readAsBytesSync(), allowMalformed: false),
        returnsNormally,
        reason: '${f.path} is not valid UTF-8',
      );
    }
  });
}
