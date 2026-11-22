import 'dart:io';

/// DISP-07: recording rotation — keep at most [keep] files of
/// extension [ext] in [recDir]; oldest (by mtime) are pruned.
/// Best-effort housekeeping: locked/readonly leftovers are skipped,
/// never a hard failure. Returns the number of files removed.
int rotateRecordings(Directory recDir, String ext, {required int keep}) {
  final files =
      recDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.$ext'))
          .toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
  var pruned = 0;
  for (final f in files.skip(keep)) {
    try {
      f.deleteSync();
      pruned++;
    } on FileSystemException {
      // Left behind — rotation is housekeeping, not a correctness gate.
    }
  }
  return pruned;
}
