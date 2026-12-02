import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/library_pool.dart';

void main() {
  test('parseLibraryDirPref decodes and rejects malformed prefs', () {
    expect(parseLibraryDirPref(null), isEmpty);
    expect(parseLibraryDirPref(''), isEmpty);
    expect(parseLibraryDirPref('["/a","/b"]'), ['/a', '/b']);
    expect(parseLibraryDirPref('not json'), isEmpty);
    expect(parseLibraryDirPref('{"a":1}'), isEmpty);
    // A JSON list with non-string members must degrade to empty —
    // .cast<String>() is lazy, so the throw would escape on first
    // iteration inside the pool scan, not inside this try.
    expect(parseLibraryDirPref('["/a", 5]').toList(), isEmpty);
    expect(parseLibraryDirPref('[1, 2]').toList(), isEmpty);
  });

  test('libraryPoolPaths keeps primary first and dedupes extras', () {
    final dirs = libraryPoolPaths('/a', [
      '/b',
      '/a',
      '/nonexistent-dir',
      '/b/../b',
    ]);
    expect(dirs, ['/a', '/b', '/nonexistent-dir']);
  });

  test('pool name derives from the directory basename', () {
    expect(const LibraryPool(path: '/srv/vms').name, 'vms');
  });
}
