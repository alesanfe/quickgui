// ACC-01/QA-06: structural integrity of the .po catalogs.
//
// Two real corruption modes have bitten in-tree edits:
//  - a msgstr left orphaned under the wrong msgid after a scripted
//    insertion (the translation for 'Remove rule' landed under an
//    unrelated msgid and the tooltip showed the wrong text);
//  - a msgid appended without its msgstr boundary, concatenating two
//    entries so the second msgid silently disappeared from lookups.
// Both parse as valid-enough PO for gettext_i18n yet break lookup —
// so this test asserts structure, not syntax: paired msgid→msgstr,
// no orphans, no duplicates, en/es non-empty.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

class _Entry {
  _Entry(this.msgid) : msgstr = StringBuffer();
  final String msgid;
  final StringBuffer msgstr;
}

/// Parses msgid→msgstr pairs; throws [FormatException] on a msgstr
/// with no preceding msgid.
List<_Entry> _parse(String text, String name) {
  final entries = <_Entry>[];
  String? pending;
  _Entry? current;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) {
      pending = null;
      current = null;
      continue;
    }
    if (line.startsWith('msgid "')) {
      pending = line.substring(6);
      continue;
    }
    if (line.startsWith('msgstr ')) {
      if (pending == null) {
        throw FormatException('$name: msgstr without msgid: $line');
      }
      current = _Entry(pending);
      current.msgstr.write(line.substring(7));
      entries.add(current);
      pending = null;
      continue;
    }
    if (line.startsWith('"') && current != null) {
      current.msgstr.write(line); // multiline msgstr
    }
  }
  return entries;
}

List<File> _catalogs() =>
    Directory('assets/translations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.po'))
        .toList();

void main() {
  test('all catalogs parse into msgid→msgstr pairs, no orphans', () {
    final catalogs = _catalogs();
    expect(catalogs, isNotEmpty, reason: 'no .po catalogs found');
    for (final f in catalogs) {
      final name = f.uri.pathSegments.last;
      expect(
        () => _parse(f.readAsStringSync(), name),
        returnsNormally,
        reason: '$name has an orphan msgstr or unpaired msgid',
      );
    }
  });

  test('every msgid is unique within its catalog', () {
    for (final f in _catalogs()) {
      final name = f.uri.pathSegments.last;
      final seen = <String>{};
      for (final e in _parse(f.readAsStringSync(), name)) {
        expect(
          seen.add(e.msgid),
          isTrue,
          reason: 'duplicate msgid ${e.msgid} in $name',
        );
      }
    }
  });

  test('every context.t() literal exists in quickgui.pot', () {
    // Adjacent-string concatenation ('a' 'b') is legal in call sites —
    // extract each literal fragment and join before comparing.
    final callRe = RegExp(r"context\.t\(((?:\s*'(?:[^'\\]|\\.)*')+)");
    final fragRe = RegExp(r"'((?:[^'\\]|\\.)*)'");
    final used = <String>{};
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      for (final m in callRe.allMatches(src)) {
        used.add(fragRe.allMatches(m.group(1)!).map((f) => f.group(1)!).join());
      }
    }
    final pot = <String>{
      for (final m in RegExp(
        r'^msgid "(.*)"$',
        multiLine: true,
      ).allMatches(File('assets/translations/quickgui.pot').readAsStringSync()))
        m.group(1)!.replaceAll(r'\"', '"'),
    };
    final missing = used.difference(pot);
    expect(
      missing,
      isEmpty,
      reason:
          '${missing.length} msgid(s) used in code but missing from '
          'the .pot: ${missing.take(5).join(' | ')}',
    );
  });

  test('every msgstr uses the same placeholders as its msgid', () {
    // A msgstr carrying {N} indices the msgid does not (or missing
    // one it does) reaches gettext_i18n unchecked — the mismatch
    // surfaces as a FormatException or dropped argument at runtime.
    final re = RegExp(r'\{(\d+)\}');
    for (final f in _catalogs()) {
      final name = f.uri.pathSegments.last;
      for (final e in _parse(f.readAsStringSync(), name)) {
        final str = e.msgstr.toString();
        if (str.trim() == '""') continue; // untranslated falls back
        final want = re.allMatches(e.msgid).map((m) => m.group(1)).toSet();
        final got = re.allMatches(str).map((m) => m.group(1)).toSet();
        expect(
          got,
          want,
          reason:
              '$name: placeholder mismatch on "${e.msgid}" — '
              'msgstr uses $got, msgid declares $want',
        );
      }
    }
  });

  for (final locale in ['en', 'es']) {
    test('$locale.po has no empty msgstr', () {
      final f = File('assets/translations/$locale.po');
      for (final e in _parse(f.readAsStringSync(), '$locale.po')) {
        final body = e.msgstr.toString().replaceAll('"', '').trim();
        expect(body, isNotEmpty, reason: 'empty $locale msgstr for ${e.msgid}');
      }
    });
  }
}
