// .pot freshness gate (QA backlog QGU-021).
//
// locales_test.dart owns catalog↔catalog integrity (orphans, coverage,
// headers). This file owns the other direction: every literal msgid
// passed to `.t('...')` in lib/ must exist in quickgui.pot — the check
// that catches a developer adding a string without running
// `dart run tool/update_localizations.dart`.
//
// Extraction is shared with the generator via tool/i18n_catalog.dart,
// so the gate and the tool can never disagree about what a msgid is.
// Dynamic msgids (`context.t(key)`) are invisible to static extraction
// — documented limitation, keep dynamic keys in the catalogs by hand.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/i18n_catalog.dart';

void main() {
  test('every literal .t() msgid in lib/ is in quickgui.pot', () {
    final used = extractSourceMsgids(Directory('lib'));
    expect(
      used,
      isNotEmpty,
      reason:
          'extraction found no msgids — '
          'the .t() call regex may have rotted',
    );
    final pot = poMsgids(
      File('assets/translations/quickgui.pot').readAsStringSync(),
    );
    final missing = used.difference(pot).toList()..sort();
    expect(
      missing,
      isEmpty,
      reason:
          'msgids used in lib/ but absent from quickgui.pot — run '
          '`dart run tool/update_localizations.dart` to regenerate, then '
          'translate: ${missing.take(10).join(' | ')}'
          '${missing.length > 10 ? ' …and ${missing.length - 10} more' : ''}',
    );
  });

  test('stale .pot entries are counted, not silently dropped', () {
    // Entries whose source string was removed stay in the catalogs so
    // existing translations are never lost (QGU-021: regenerations
    // must not lose translations). The count is reported for visibility;
    // a shrinking catalog is a deliberate cleanup decision, not a test
    // failure.
    final used = extractSourceMsgids(Directory('lib'));
    final pot = poMsgids(
      File('assets/translations/quickgui.pot').readAsStringSync(),
    );
    final stale = pot.difference(used);
    // ignore: avoid_print
    print(
      'quickgui.pot: ${pot.length} msgids, ${stale.length} without a '
      'literal .t() reference (kept for translation preservation)',
    );
    expect(stale.length, lessThan(pot.length));
  });
}
