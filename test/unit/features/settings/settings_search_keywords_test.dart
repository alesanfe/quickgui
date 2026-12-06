import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every settings tile must declare non-empty search keywords — the
/// settings search indexes those tuples, so a tile added without
/// keywords is silently invisible to search (QGUI-SET-002).
void main() {
  test('every settings tile declares search keywords', () {
    final src = File(
      'lib/features/settings/presentation/settings_sections.dart',
    ).readAsStringSync();
    final tiles = RegExp(r"\(\s*\n\s*'([^']*)',\s*\n\s*\w*ListTile")
        .allMatches(src)
        .toList();
    expect(tiles.length, greaterThan(15));
    for (final m in tiles) {
      expect(m.group(1)!.trim(), isNotEmpty);
    }
  });
}
