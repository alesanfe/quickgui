import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'package:quickgui/features/machines/domain/vm_config_value.dart';

import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';

/// Error raised when a `.conf` write cannot be committed atomically.
class VmConfigWriteException implements Exception {
  const VmConfigWriteException(this.path, this.message);

  final String path;
  final String message;

  @override
  String toString() => 'VmConfigWriteException($path): $message';
}

/// File-backed [VmConfigStore]: `.conf` files are `key="value"` files.
///
/// Writes are atomic: content is staged in a sibling temp file, verified,
/// then renamed over the target after the previous file is backed up to
/// `<name>.conf.bak` (last three writes kept: `.bak`, `.bak.1`, `.bak.2`).
/// Symlinked confs are resolved so the link itself is never replaced.
class VmConfigFileStore implements VmConfigStore {
  const VmConfigFileStore({this.baseDir});

  /// Working-directory resolver for relative `confPath` arguments
  /// (`<name>.conf`). Absolute paths pass through untouched — callers
  /// keep working when no baseDir is injected (tests, CLI contexts).
  final String Function()? baseDir;

  /// A migrated VM exposes `<name>.toml` to backend callers, but this
  /// store only understands `key="value"` `.conf` syntax — every
  /// operation targets the `.conf` sibling, which migration never
  /// deletes (it is the edit surface writers re-migrate from).
  static String _asConf(String path) => path.endsWith('.toml')
      ? '${path.substring(0, path.length - '.toml'.length)}.conf'
      : path;

  String _abs(String confPath) {
    final c = _asConf(confPath);
    if (p.isAbsolute(c)) return c;
    final base = baseDir?.call();
    return (base == null || base.isEmpty) ? c : p.join(base, c);
  }

  static const _maxBackups = 3;

  @override
  String? read(String confPath, String key) => readKeys(confPath, [key])[key];

  /// `.conf` files are bash-sourced: they may legitimately contain
  /// non-UTF-8 bytes (latin-1 comments, binary blobs). Read paths decode
  /// lossily so a bad byte degrades to U+FFFD instead of crashing every
  /// screen that touches the conf. Write paths deliberately stay strict
  /// (`readAsLinesSync`): silently rewriting would mangle the raw bytes
  /// of lines the edit never touched, so an undecodable conf fails the
  /// save loudly rather than corrupting it.
  static String _decodeLossy(List<int> bytes) =>
      utf8.decode(bytes, allowMalformed: true);

  /// Line splitter matching `readAsLinesSync` semantics (CRLF tolerated,
  /// no phantom element after a trailing newline) over a lossy decode.
  static List<String> _lossyLines(File file) {
    final lines = _decodeLossy(file.readAsBytesSync())
        .split('\n')
        .map((l) => l.endsWith('\r') ? l.substring(0, l.length - 1) : l)
        .toList();
    if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
    return lines;
  }

  @override
  Map<String, String?> readKeys(String confPath, Iterable<String> keys) {
    final wanted = keys.toSet();
    final found = <String, String?>{for (final k in wanted) k: null};
    if (wanted.isEmpty) return found;
    final file = File(_abs(confPath));
    if (!file.existsSync()) return found;
    final patterns = {
      for (final k in wanted) k: RegExp('^${RegExp.escape(k)}="(.*)"'),
    };
    // Array keys (`port_forwards=("a" "b")`) cannot match the scalar
    // pattern — captured here as the raw `(…)` payload, undecoded.
    // This only turns a former null into a value: no consumer could
    // have depended on array keys before, and callers that ask for
    // one (QGUI-P1-044's port-conflict facts) parse the payload with
    // parseVmArray themselves.
    final arrayPatterns = {
      for (final k in wanted) k: RegExp('^${RegExp.escape(k)}=(\\(.*\\))'),
    };
    for (final line in _lossyLines(file)) {
      for (final pattern in patterns.entries) {
        // Conf semantics are last-wins (the file is `source`d by
        // bash): a duplicated key's LAST line is the effective value,
        // so later matches overwrite earlier ones.
        final m = pattern.value.firstMatch(line);
        if (m != null) found[pattern.key] = decodeVmValue(m.group(1)!);
      }
      for (final pattern in arrayPatterns.entries) {
        final m = pattern.value.firstMatch(line);
        if (m != null) found[pattern.key] = m.group(1);
      }
    }
    return found;
  }

  /// Neutralises characters that would break out of the `key="value"`
  /// line: `"` is escaped (the conf is `source`d by bash in quickemu)
  /// and newlines are stripped so a value can never inject extra keys.
  static String _sanitize(String value) => encodeVmValue(value);

  /// Stable fingerprint of the on-disk content (length + FNV-1a). Callers
  /// record it before editing and compare it at save time to detect an
  /// external modification instead of silently overwriting it.
  static String fingerprint(String confPath) {
    final file = File(_asConf(confPath));
    if (!file.existsSync()) return 'missing';
    return fingerprintOf(_decodeLossy(file.readAsBytesSync()));
  }

  /// Fingerprint for an in-memory conf payload.
  static String fingerprintOf(String content) {
    // 32-bit FNV-1a: deterministic, cheap, and avoids 64-bit literals that
    // lose precision when the linter compiles for JS targets.
    var hash = 0x811c9dc5;
    for (final unit in content.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return '${content.length}:${hash.toRadixString(16)}';
  }

  /// Rotates `.bak` files so `.bak` is always the newest copy.
  static void _rotateBackups(String confPath) {
    for (var i = _maxBackups - 1; i >= 0; i--) {
      final current = File(i == 0 ? '$confPath.bak' : '$confPath.bak.$i');
      if (!current.existsSync()) continue;
      final next = File('$confPath.bak.${i + 1}');
      if (i + 1 > _maxBackups - 1) {
        current.deleteSync();
      } else {
        current.renameSync(next.path);
      }
    }
  }

  /// Resolves a symlinked conf to its target so the atomic rename swaps
  /// the real file and the link keeps pointing at it — also for
  /// dangling links whose target does not exist yet.
  static File _resolve(File file) {
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type != FileSystemEntityType.link) return file;
    if (file.existsSync()) return File(file.resolveSymbolicLinksSync());
    // Dangling link: resolveSymbolicLinksSync throws, so read the raw
    // target — relative targets are relative to the link's directory.
    final target = Link(file.path).targetSync();
    return File(
      p.isAbsolute(target) ? target : p.join(p.dirname(file.path), target),
    );
  }

  /// Atomically replaces [confPath] with [content] (async facade over the
  /// synchronous pipeline — confs are small so sync IO is appropriate and
  /// keeps the save path usable inside `testWidgets` fake-async zones).
  static Future<void> writeAtomic(String confPath, String content) async {
    final c = _asConf(confPath);
    return _mutate(c, () => unawaitedWrite(c, content));
  }

  /// Existing backups for [confPath], newest first — `.bak`, then
  /// `.bak.1` … `.bak.N` after rotation.
  static List<File> listBackups(String confPath) {
    final file = _resolve(File(_asConf(confPath)));
    final backups = <File>[];
    for (var i = 0; i < _maxBackups; i++) {
      final f = File(i == 0 ? '${file.path}.bak' : '${file.path}.bak.$i');
      if (f.existsSync()) backups.add(f);
    }
    return backups;
  }

  /// Restores [backupPath] onto [confPath] atomically. The current
  /// content is backed up first (normal rotation), so the restore can
  /// itself be undone from the fresh `.bak`. Byte-faithful: backups
  /// are opaque copies and confs may legitimately hold non-UTF-8
  /// bytes, so the payload must not round-trip through a String.
  static void restoreBackup(String confPath, String backupPath) {
    final c = _asConf(confPath);
    _mutate(c, () {
      unawaitedWriteBytes(c, File(backupPath).readAsBytesSync());
    });
  }

  /// Serializes read-modify-write mutations across processes (the app
  /// vs quickgui-cli): an exclusive flock on the sibling `<conf>.lock`
  /// wraps each whole mutation so concurrent writes can't lose keys.
  /// The lock is advisory/best-effort — a filesystem without flock
  /// support degrades to the previous unserialized behaviour rather
  /// than failing the write.
  static void _mutate(String confPath, void Function() fn) {
    final resolved = _resolve(File(confPath));
    final lockPath = '${resolved.path}.lock';
    final raf = File(lockPath).openSync(mode: FileMode.write);
    var locked = false;
    // The lock is taken BLOCKING: the kernel queues the waiter until
    // the holder releases or dies — fcntl locks never outlive the
    // holder, so waiting cannot deadlock on a stale lock. A retry
    // budget was the wrong shape for this: contention never lasts
    // (critical sections are milliseconds), yet under full-suite load
    // the non-blocking loop still degraded and concurrent writers
    // collided on the staging file. With a blocking acquisition there
    // is no budget to exhaust and no convoy of lockstep contenders.
    //
    // Errors still split into the same two families:
    //
    // - Contention-family (ENOLCK when the kernel lock table is full,
    //   or any unknown errno — safest direction): transient, worth a
    //   generous retry budget. EAGAIN/EACCES cannot occur here at
    //   all — a blocking request never reports contention.
    // - Anything else (EINVAL/ENOTSUP/ENOSYS/…): the filesystem
    //   cannot take the lock; retrying changes nothing, so degrade
    //   to the best-effort unserialized write immediately. Even
    //   degraded, the per-process staging file keeps the write
    //   atomic — never corrupted, never spuriously failed.
    //
    // Backoff is jittered, and the Stopwatch is monotonic — a
    // wall-clock jump (NTP sync, suspend/resume) mid-retry must not
    // stretch the budget.
    final sw = Stopwatch()..start();
    final jitter = Random();
    var attempt = 0;
    while (!locked) {
      try {
        raf.lockSync(FileLock.blockingExclusive);
        locked = true;
      } on FileSystemException catch (e) {
        if (!_isLockContention(e)) break;
        if (sw.elapsed > const Duration(seconds: 30)) break;
        final backoff = 10 + attempt * 5;
        sleep(
          Duration(milliseconds: jitter.nextInt(backoff.clamp(10, 120)) + 5),
        );
        attempt++;
      }
    }
    try {
      // Stale staging files are only ever orphans: the lock holder
      // is the only writer inside the critical section, so nothing
      // matching the staging prefix can be in flight right now.
      // (A crashed writer never cleans up — without the sweep the
      // per-process names would accumulate.)
      if (locked) _sweepStagingOrphans(resolved);
      fn();
    } finally {
      if (locked) raf.unlockSync();
      raf.closeSync();
    }
  }

  /// Best-effort deletion of orphaned staging files beside [file] —
  /// every `<conf>.quickgui-tmp*` that no live writer can own. Only
  /// ever called with the mutation lock held.
  static void _sweepStagingOrphans(File file) {
    final prefix = '${p.basename(file.path)}.quickgui-tmp';
    try {
      for (final entry in file.parent.listSync()) {
        if (entry is! File) continue;
        if (!p.basename(entry.path).startsWith(prefix)) continue;
        try {
          entry.deleteSync();
        } on FileSystemException {
          // Orphan cleanup is best-effort — a write must never fail
          // because a stale temp could not be removed.
        }
      }
    } on FileSystemException {
      // Unreadable sibling directory: same best-effort contract.
    }
  }

  /// True when a failed [RandomAccessFile.lockSync] means "someone
  /// else holds it" rather than "this filesystem cannot lock". POSIX
  /// reports contention as EACCES or EAGAIN (ENOLCK when the kernel
  /// lock table is full — transient, also worth retrying); the
  /// numbers differ between Linux and macOS, so both sets count as
  /// contention. An unknown error code is treated as contention too:
  /// the worst outcome of a wrong guess in that direction is a
  /// delayed write, while a wrong guess in the other direction is a
  /// silently unserialized one.
  static bool _isLockContention(FileSystemException e) {
    final code = e.osError?.errorCode;
    if (code == null) return true;
    const linuxContention = {11, 13, 37}; // EAGAIN, EACCES, ENOLCK
    const macosContention = {35, 13, 77}; // EAGAIN, EACCES, ENOLCK
    if (linuxContention.contains(code) || macosContention.contains(code)) {
      return true;
    }
    // ENOTSUP/EOPNOTSUPP/ENOSYS/EINVAL: the filesystem will never
    // take this lock — no point retrying. On Darwin ENOTSUP (45) and
    // EOPNOTSUPP (102) are distinct errno values, unlike Linux.
    const linuxUnsupported = {95, 38, 22};
    const macosUnsupported = {45, 102, 78, 22};
    if (linuxUnsupported.contains(code) || macosUnsupported.contains(code)) {
      return false;
    }
    return true;
  }

  @override
  void write(String confPath, String key, String value) =>
      _mutate(_abs(confPath), () {
        final file = File(_abs(confPath));
        final lines = file.existsSync() ? file.readAsLinesSync() : <String>[];
        final re = RegExp('^${RegExp.escape(key)}="(.*)"');
        final safe = _sanitize(value);
        String? old;
        var replaced = false;
        // Last-wins: rewrite the LAST occurrence — the line bash
        // `source` actually honours. Earlier duplicates stay as
        // shadowed lines (same policy as ConfDocument.applyEdits).
        for (var i = lines.length - 1; i >= 0; i--) {
          if (re.hasMatch(lines[i])) {
            old = decodeVmValue(re.firstMatch(lines[i])!.group(1)!);
            lines[i] = '$key="$safe"';
            replaced = true;
            break;
          }
        }
        if (!replaced) lines.add('$key="$safe"');
        unawaitedWrite(_abs(confPath), '${lines.join('\n')}\n');
        _audit(file.path, [(key, old, value)]);
      });

  @override
  void writeAll(String confPath, Map<String, String> entries) {
    if (entries.isEmpty) return;
    _mutate(_abs(confPath), () {
      final file = File(_abs(confPath));
      final lines = file.existsSync() ? file.readAsLinesSync() : <String>[];
      final remaining = Map<String, String>.of(entries);
      final changes = <(String, String?, String)>[];
      // Last-wins: only the LAST occurrence of a duplicated key is
      // effective — rewrite that line; earlier duplicates stay as
      // shadowed lines (ConfDocument.applyEdits policy).
      final lineRe = RegExp(r'^([a-zA-Z_][\w-]*)\s*=\s*"(.*)"');
      final lastOf = <String, int>{};
      for (var i = 0; i < lines.length; i++) {
        final key = lineRe.firstMatch(lines[i])?.group(1);
        if (key != null && remaining.containsKey(key)) lastOf[key] = i;
      }
      for (final e in lastOf.entries) {
        final i = e.value;
        final m = lineRe.firstMatch(lines[i])!;
        final next = remaining.remove(e.key)!;
        changes.add((e.key, decodeVmValue(m.group(2)!), next));
        lines[i] = '${e.key}="${_sanitize(next)}"';
      }
      for (final e in remaining.entries) {
        changes.add((e.key, null, e.value));
        lines.add('${e.key}="${_sanitize(e.value)}"');
      }
      unawaitedWrite(_abs(confPath), '${lines.join('\n')}\n');
      _audit(file.path, changes);
    });
  }

  @override
  void delete(String confPath, String key) => _mutate(_abs(confPath), () {
    final file = File(_abs(confPath));
    if (!file.existsSync()) return;
    final re = RegExp('^${RegExp.escape(key)}="(.*)"');
    String? old;
    final kept = <String>[];
    for (final line in file.readAsLinesSync()) {
      final m = re.firstMatch(line);
      if (m != null) {
        // Every occurrence is dropped; the audit records the last —
        // the effective value bash `source` would have used.
        old = decodeVmValue(m.group(1)!);
      } else {
        kept.add(line);
      }
    }
    if (old == null) return; // absent key — nothing to commit
    unawaitedWrite(_abs(confPath), '${kept.join('\n')}\n');
    _audit(file.path, [(key, old, '(deleted)')]);
  });

  /// SEC-05: append-only audit trail of conf changes —
  /// `<conf>.audit.log` with `iso-ts<TAB>key<TAB>old -> new` lines.
  /// Capped at 2000 lines (oldest dropped) and best-effort: an
  /// unwritable log must never block a conf write.
  static void _audit(String confPath, List<(String, String?, String)> changes) {
    if (changes.isEmpty) return;
    try {
      final log = File('$confPath.audit.log');
      final ts = DateTime.now().toUtc().toIso8601String();
      final buf = StringBuffer();
      for (final (key, oldV, newV) in changes) {
        buf.writeln(
          '$ts\t$key\t${oldV == null ? '(unset)' : '"$oldV"'} -> "$newV"',
        );
      }
      if (log.existsSync()) {
        var lines = _lossyLines(log);
        if (lines.length > 1950) lines = lines.sublist(lines.length - 1500);
        lines.addAll(buf.toString().trimRight().split('\n'));
        log.writeAsStringSync('${lines.join('\n')}\n', flush: true);
      } else {
        log.writeAsStringSync(buf.toString(), flush: true);
      }
    } catch (_) {
      /* audit must never break a conf write */
    }
  }

  /// Audit entries for [confPath], oldest first — empty when none.
  static List<String> auditLines(String confPath) {
    final log = File('${_asConf(confPath)}.audit.log');
    return log.existsSync() ? log.readAsLinesSync() : const [];
  }

  /// Per-process staging file for one atomic write. The name carries
  /// the pid plus a random suffix: even when the mutation lock cannot
  /// serialize (filesystem without flock), concurrent writers stage
  /// into *different* files — verification can never read another
  /// writer's bytes, and the atomic rename always lands the writer's
  /// own verified content. The worst degraded outcome is a lost key
  /// (last-writer-wins), never a corrupted conf or a spurious
  /// verification failure.
  static File _stagingFile(File file) =>
      File('${file.path}.quickgui-tmp.$pid.${Random().nextInt(0x7fffffff)}');

  /// Synchronous wrapper used by [write] and `key="value"` editing paths.
  /// The atomic pipeline is cheap enough to run synchronously: confs are
  /// small and the rename happens on the local filesystem.
  static void unawaitedWrite(String confPath, String content) {
    final file = _resolve(File(confPath));
    final tmp = _stagingFile(file);
    try {
      tmp.writeAsStringSync(content, flush: true);
      // String round-trip verification: a lone surrogate encodes to
      // U+FFFD and must fail loudly here rather than persist mojibake.
      _commitStaged(file, tmp, () => tmp.readAsStringSync() == content);
    } finally {
      _cleanupTmp(tmp);
    }
  }

  /// Byte-faithful variant of [unawaitedWrite] — used by backup
  /// restore, where the payload is an opaque byte copy that must not
  /// pass through a UTF-8 decode/encode round-trip.
  static void unawaitedWriteBytes(String confPath, List<int> bytes) {
    final file = _resolve(File(confPath));
    final tmp = _stagingFile(file);
    try {
      tmp.writeAsBytesSync(bytes, flush: true);
      _commitStaged(file, tmp, () {
        final staged = tmp.readAsBytesSync();
        if (staged.length != bytes.length) return false;
        for (var i = 0; i < staged.length; i++) {
          if (staged[i] != bytes[i]) return false;
        }
        return true;
      });
    } finally {
      _cleanupTmp(tmp);
    }
  }

  /// Backup rotation + atomic rename once the staged temp verifies.
  static void _commitStaged(File file, File tmp, bool Function() verified) {
    if (!verified()) {
      throw VmConfigWriteException(
        file.path,
        'staged content failed verification',
      );
    }
    if (file.existsSync()) {
      _rotateBackups(file.path);
      file.copySync('${file.path}.bak');
    }
    // The rename is atomic: a verified temp can only land complete.
    tmp.renameSync(file.path);
  }

  static void _cleanupTmp(File tmp) {
    if (tmp.existsSync()) {
      try {
        tmp.deleteSync();
      } on FileSystemException {
        // Orphan handled on the next write.
      }
    }
  }

  @override
  Future<String> loadRaw(String confPath) async {
    final file = File(_abs(confPath));
    return file.existsSync() ? _decodeLossy(await file.readAsBytes()) : '';
  }

  /// `.conf` files are bash-sourced assignments: a non-empty, non-comment
  /// line that is not `name=value` would be a command invocation, never a
  /// config entry — refusing it protects the file from corruption and
  /// from persisting accidental shell fragments.
  @override
  Future<void> saveRaw(String confPath, String content) async {
    final bad = <int>[];
    final lines = content.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final t = lines[i].trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      // Bash assignments allow no whitespace around `=`: `ram = "8G"`
      // is a command invocation (`ram: command not found`), not a key.
      if (!RegExp('^[A-Za-z_][A-Za-z0-9_]*=').hasMatch(t)) {
        bad.add(i + 1);
      }
    }
    if (bad.isNotEmpty) {
      throw VmConfigWriteException(
        _abs(confPath),
        'lines ${bad.join(', ')} are not key=value assignments',
      );
    }
    _mutate(_abs(confPath), () {
      unawaitedWrite(_abs(confPath), content);
    });
  }
}
