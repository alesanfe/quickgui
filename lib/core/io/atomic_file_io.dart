import 'dart:io';
import 'dart:math';

/// Atomic small-file writes — the single implementation of the
/// stage-verify-rename pipeline every user-data write should use.
///
/// A bare `writeAsString`/`writeAsBytesSync` to the final path tears
/// the file on a crash or power loss mid-write: half old, half new,
/// neither valid. For user data (VM confs, vault keys, settings
/// backups, review evidence) the correct degraded outcome is never a
/// torn file — it is a lost write.
///
/// The pipeline: write a sibling temp (`<target>.quickgui-tmp.<pid>.
/// <random>` — unique per writer, so concurrent writers never verify
/// each other's bytes), flush, then rename over the target. POSIX
/// rename is atomic within a filesystem; the worst degraded outcome
/// is last-writer-wins, never corruption. Leftover temps from a crash
/// between write and rename are small, rare and clearly named.
///
/// Sync IO by design, same as the conf store: these files are
/// KB-scale, and real async file IO never drains inside the
/// fake-async test zone — every async small-file path in production
/// code is a widget-test dead zone (see
/// test/architecture/no_async_small_file_io_test.dart).
void writeStringAtomicSync(String path, String content) {
  final file = File(path);
  final tmp = File(_stagingPath(path));
  try {
    tmp.writeAsStringSync(content, flush: true);
    tmp.renameSync(file.path);
  } finally {
    if (tmp.existsSync()) {
      try {
        tmp.deleteSync();
      } catch (_) {}
    }
  }
}

/// Byte-faithful variant for opaque payloads that must not pass
/// through a UTF-8 round-trip.
void writeBytesAtomicSync(String path, List<int> bytes) {
  final file = File(path);
  final tmp = File(_stagingPath(path));
  try {
    tmp.writeAsBytesSync(bytes, flush: true);
    tmp.renameSync(file.path);
  } finally {
    if (tmp.existsSync()) {
      try {
        tmp.deleteSync();
      } catch (_) {}
    }
  }
}

String _stagingPath(String path) =>
    '$path.quickgui-tmp.$pid.${Random().nextInt(0x7fffffff)}';
