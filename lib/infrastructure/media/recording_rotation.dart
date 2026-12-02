import 'dart:io';

/// DISP-07: recording rotation — keep at most [keep] files of
/// extension [ext] in [recDir]; oldest (by mtime) are pruned.
/// Best-effort housekeeping: locked/readonly leftovers are skipped,
/// never a hard failure. Returns the number of files removed.
int rotateRecordings(Directory recDir, String ext, {required int keep}) {
  // mtime is read defensively per file: a recording deleted by another
  // process between listSync and the sort must degrade to "oldest",
  // not escape as a FileSystemException — rotation is housekeeping.
  final files =
      recDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.$ext'))
          .map((f) {
            try {
              return (f, f.lastModifiedSync().millisecondsSinceEpoch);
            } on FileSystemException {
              return (f, 0);
            }
          })
          .toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
  var pruned = 0;
  for (final (f, _) in files.skip(keep)) {
    try {
      f.deleteSync();
      pruned++;
    } on FileSystemException {
      // Left behind — rotation is housekeeping, not a correctness gate.
    }
  }
  return pruned;
}
