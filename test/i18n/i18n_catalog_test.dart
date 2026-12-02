import 'package:flutter_test/flutter_test.dart';

import '../../tool/i18n_catalog.dart';

void main() {
  group('unescapeDart', () {
    test('escaped backslash is not re-interpreted as an escape', () {
      // Dart source 'C:\\new' evaluates to `C:\new` — a literal
      // backslash followed by 'n'. The sequential replaceAll version
      // collapsed `\\`→`\` first and then read the result as `\n`,
      // producing a newline and corrupting the extracted msgid.
      expect(unescapeDart(r'C:\\new'), r'C:\new');
      expect(unescapeDart(r'a\\tb'), r'a\tb');
      expect(unescapeDart(r'x\\'), r'x\');
      expect(unescapeDart(r'\\\\n'), r'\\n');
    });

    test('single-char escapes still unescape', () {
      expect(unescapeDart(r'line\nbreak'), 'line\nbreak');
      expect(unescapeDart(r'tab\there'), 'tab\there');
      expect(unescapeDart(r'ret\rhere'), 'ret\rhere');
      expect(unescapeDart(r"it\'s"), "it's");
      expect(unescapeDart(r'say \"hi\"'), 'say "hi"');
      expect(unescapeDart(r'cost \$5'), r'cost $5');
    });

    test('hex and unicode escapes unescape', () {
      // Dart supports \xhh, \uhhhh and \u{h…} — the old chain left
      // them literal, so 'A' written as \x41 never matched its
      // .pot entry.
      expect(unescapeDart(r'\x41'), 'A');
      expect(unescapeDart(r'\x41\x42'), 'AB');
      expect(unescapeDart(r'\u0041'), 'A');
      expect(unescapeDart(r'\u{1F600}'), '\u{1F600}');
    });

    test('unknown escapes stay literal', () {
      expect(unescapeDart(r'a\qb'), r'a\qb');
    });
  });

  group('unescapePo', () {
    test('escaped backslash is not re-interpreted as an escape', () {
      // .po 'C:\\\\new' encodes the msgid `C:\\new` — a literal
      // backslash + 'n'. The sequential version matched `\n` inside
      // the `\\` pair first and produced a newline.
      expect(unescapePo(r'C:\\new'), r'C:\new');
      expect(unescapePo(r'a\\tb'), r'a\tb');
      expect(unescapePo(r'x\\'), r'x\');
      expect(unescapePo(r'\\\\n'), r'\\n');
    });

    test('po escapes still unescape', () {
      expect(unescapePo(r'line\nbreak'), 'line\nbreak');
      expect(unescapePo(r'tab\there'), 'tab\there');
      expect(unescapePo(r'ret\rhere'), 'ret\rhere');
      expect(unescapePo(r'say \"hi\"'), 'say "hi"');
    });

    test('escapePo/unescapePo round-trips', () {
      for (final s in [
        r'C:\new folder',
        'line\nbreak',
        'tab\there',
        'say "hi"',
        r'trailing\',
        r'\n literal',
      ]) {
        expect(unescapePo(escapePo(s)), s, reason: s);
      }
    });
  });
}
