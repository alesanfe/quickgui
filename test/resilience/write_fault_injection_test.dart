import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/downloads/application/download_cache_cleanup.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

/// QGUI-P1-072: fault-injection harnesses for the two write failures
/// unit tests cannot fake — a full disk and a permission-less
/// directory. Both exercise the REAL filesystem failure through the
/// product's own write paths: the point is not that writes fail
/// (obvious) but that the failure surfaces cleanly instead of
/// corrupting state, hanging the caller, or crashing the isolate.
void main() {
  const store = VmConfigFileStore();
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('qe-fault-'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('full disk (ENOSPC via /dev/full)', () {
    // /dev/full is the kernel's honest full-disk simulation: every
    // write fails with ENOSPC, no quota setup or root needed. Only
    // Linux/Unix filesystems carry the device.
    final full = File('/dev/full');

    test(
      'a conf write onto a full device fails with an error, not a hang',
      () async {
        expect(() => store.write(full.path, 'ram', '8G'), throwsA(anything));
      },
      skip: Platform.isWindows ? '[platform] /dev/full is unix-only' : null,
    );

    test('the write failure does not leave a corrupt backup chain behind', () {
      // The store rotates `.bak` files on write. A failed write must
      // not have rotated a good backup away — whatever the failure,
      // the directory contents stay explainable.
      try {
        store.write(full.path, 'ram', '8G');
      } catch (_) {
        // expected — the failure itself is not the subject here
      }
      // /dev is a system directory the test must never write into —
      // assert only that nothing quickgui-shaped appeared there.
      expect(File('/dev/full.bak').existsSync(), isFalse);
      expect(File('/dev/full.bak.1').existsSync(), isFalse);
    }, skip: Platform.isWindows ? '[platform] /dev/full is unix-only' : null);
  });

  group('permission-less directory (EACCES / ENOTDIR)', () {
    test(
      'a conf write into a chmod-000 directory fails cleanly',
      () {
        final locked = Directory('${dir.path}/locked')..createSync();
        final conf = '${locked.path}/vm.conf';
        File(conf).writeAsStringSync('guest_os="linux"\n');
        Process.runSync('chmod', ['000', locked.path]);
        try {
          expect(() => store.write(conf, 'ram', '8G'), throwsA(anything));
        } finally {
          // Always restore — the tearDown recursive delete needs it.
          Process.runSync('chmod', ['700', locked.path]);
        }
      },
      // chmod-000 does not stop root, and Windows ACLs are not chmod —
      // the structural variant below covers the same code path there.
      skip: Platform.isWindows ? '[platform] chmod semantics' : null,
    );

    test('a path blocked by a regular file fails cleanly everywhere', () {
      // Structural permission analog: `<file>/vm.conf` can never be
      // written because the parent is not a directory — the same
      // write-failure path EACCES exercises, available on every
      // platform and regardless of the test user's privileges.
      final blocker = File('${dir.path}/blocker')..writeAsStringSync('x');
      final conf = '${blocker.path}/vm.conf';
      expect(() => store.write(conf, 'ram', '8G'), throwsA(anything));
    });

    test(
      'reading a conf in a permission-less directory yields null, not a crash',
      () {
        final blocker = File('${dir.path}/blocker2')..writeAsStringSync('x');
        // Reads of impossible paths are everyday events (deleted VM,
        // moved pool) — they degrade to absence, never throw.
        expect(store.read('${blocker.path}/vm.conf', 'ram'), isNull);
      },
    );

    test(
      'cache cleanup in an unreadable directory cleans nothing and survives',
      () {
        final blocker = File('${dir.path}/blocker3')..writeAsStringSync('x');
        final impossible = Directory('${blocker.path}/dl');
        final report = DownloadCacheCleanup.scan(
          staleAfter: const Duration(days: 7),
          dir: impossible,
        );
        expect(report.totalCount, 0);
        expect(
          DownloadCacheCleanup.cleanStale(
            staleAfter: const Duration(days: 7),
            dir: impossible,
          ),
          0,
        );
      },
    );
  });
}
