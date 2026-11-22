import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/library_pool.dart';

void main() {
  test('parseLibraryDirPref decodes and rejects malformed prefs', () {
    expect(parseLibraryDirPref(null), isEmpty);
    expect(parseLibraryDirPref(''), isEmpty);
    expect(parseLibraryDirPref('["/a","/b"]'), ['/a', '/b']);
    expect(parseLibraryDirPref('not json'), isEmpty);
    expect(parseLibraryDirPref('{"a":1}'), isEmpty);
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
