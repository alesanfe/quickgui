import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/downloads/application/download_cache_cleanup.dart';

void main() {
  late Directory cache;

  setUp(() {
    cache = Directory.systemTemp.createTempSync('qg-dlcache-');
  });

  tearDown(() => cache.deleteSync(recursive: true));

  File writePart(String name, int bytes, {required Duration age}) {
    final f = File(p.join(cache.path, name))
      ..writeAsBytesSync(List.filled(bytes, 0));
    final stamp = DateTime.now().subtract(age);
    f.setLastModifiedSync(stamp);
    return f;
  }

  test('scan splits partials by staleness and ignores non-part files', () {
    writePart('aaa.part', 1000, age: const Duration(days: 10));
    writePart('bbb.part', 500, age: const Duration(hours: 2));
    File(p.join(cache.path, 'ccc.meta')).writeAsStringSync('{}');
    File(p.join(cache.path, 'ddd')).writeAsStringSync('x');

    final report = DownloadCacheCleanup.scan(
      staleAfter: const Duration(days: 7),
      dir: cache,
    );
    expect(report.totalCount, 2);
    expect(report.totalBytes, 1500);
    expect(report.staleCount, 1);
    expect(report.staleBytes, 1000);
  });

  test('cleanStale deletes only stale partials and reports freed bytes', () {
    final stale = writePart('old.part', 2000, age: const Duration(days: 30));
    final fresh = writePart('new.part', 3000, age: const Duration(minutes: 5));

    final freed = DownloadCacheCleanup.cleanStale(
      staleAfter: const Duration(days: 7),
      dir: cache,
    );
    expect(freed, 2000);
    expect(stale.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
  });

  test('an actively-written partial is never collected', () {
    // The invariant the whole design rests on: active downloads write
    // continuously, so a young mtime means hands off — even when the
    // file is huge and tempting.
    final active = writePart('huge.part', 1 << 20, age: Duration.zero);
    final freed = DownloadCacheCleanup.cleanStale(
      staleAfter: const Duration(days: 7),
      dir: cache,
    );
    expect(freed, 0);
    expect(active.existsSync(), isTrue);
  });

  test('a missing cache directory scans empty and cleans nothing', () {
    final gone = Directory(p.join(cache.path, 'nope'));
    final report = DownloadCacheCleanup.scan(
      staleAfter: const Duration(days: 7),
      dir: gone,
    );
    expect(report.totalCount, 0);
    expect(
      DownloadCacheCleanup.cleanStale(
        staleAfter: const Duration(days: 7),
        dir: gone,
      ),
      0,
    );
  });

  test('cacheDir honours the QE_DL_CACHE override like the backend', () {
    final dir = DownloadCacheCleanup.cacheDir(
      env: {'QE_DL_CACHE': '/custom/cache'},
    );
    expect(dir.path, '/custom/cache');
    final xdg = DownloadCacheCleanup.cacheDir(
      env: {'XDG_CACHE_HOME': '/xdg', 'HOME': '/home/u'},
    );
    expect(xdg.path, p.join('/xdg', 'quickemu', 'dl'));
  });
}
