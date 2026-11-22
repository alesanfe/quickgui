import 'dart:convert';
import 'dart:io';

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

  String _abs(String confPath) {
    if (p.isAbsolute(confPath)) return confPath;
    final base = baseDir?.call();
    return (base == null || base.isEmpty) ? confPath : p.join(base, confPath);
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
    for (final line in _lossyLines(file)) {
      for (final pattern in patterns.entries) {
        if (found[pattern.key] != null) continue;
        final m = pattern.value.firstMatch(line);
        if (m != null) found[pattern.key] = decodeVmValue(m.group(1)!);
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
    final file = File(confPath);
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
  static Future<void> writeAtomic(String confPath, String content) async =>
      _mutate(confPath, () => unawaitedWrite(confPath, content));

  /// Existing backups for [confPath], newest first — `.bak`, then
  /// `.bak.1` … `.bak.N` after rotation.
  static List<File> listBackups(String confPath) {
    final file = _resolve(File(confPath));
    final backups = <File>[];
    for (var i = 0; i < _maxBackups; i++) {
      final f = File(i == 0 ? '${file.path}.bak' : '${file.path}.bak.$i');
      if (f.existsSync()) backups.add(f);
    }
    return backups;
  }

  /// Restores [backupPath] onto [confPath] atomically. The current
  /// content is backed up first (normal rotation), so the restore can
  /// itself be undone from the fresh `.bak`.
  static void restoreBackup(String confPath, String backupPath) =>
      _mutate(confPath, () {
        unawaitedWrite(confPath, File(backupPath).readAsStringSync());
      });

  /// Serializes read-modify-write mutations across processes (the app
  /// vs quickgui-cli): an exclusive flock on the sibling `<conf>.lock`
  /// wraps each whole mutation so concurrent writes can't lose keys.
  /// The lock is advisory/best-effort — a filesystem without flock
  /// support degrades to the previous unserialized behaviour rather
  /// than failing the write.
  static void _mutate(String confPath, void Function() fn) {
    final lockPath = '${_resolve(File(confPath)).path}.lock';
    final raf = File(lockPath).openSync(mode: FileMode.write);
    var locked = false;
    // Dart's lockSync is a non-blocking fcntl: contention throws
    // FileSystemException(EAGAIN) instead of waiting. Retry on a
    // bounded deadline — conf writes are sub-millisecond, so 5s is
    // far beyond real contention; a timeout or a filesystem without
    // locking degrades to the previous unserialized behaviour.
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!locked) {
      try {
        raf.lockSync();
        locked = true;
      } on FileSystemException {
        if (DateTime.now().isAfter(deadline)) break;
        sleep(const Duration(milliseconds: 10));
      }
    }
    try {
      fn();
    } finally {
      if (locked) raf.unlockSync();
      raf.closeSync();
    }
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
        for (var i = 0; i < lines.length; i++) {
          if (re.hasMatch(lines[i])) {
            old = decodeVmValue(re.firstMatch(lines[i])!.group(1)!);
            lines[i] = '$key="$safe"';
            replaced = true;
            break;
          }
        }
        if (!replaced) lines.add('$key="$safe"');
        unawaitedWrite(confPath, '${lines.join('\n')}\n');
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
      for (var i = 0; i < lines.length; i++) {
        final m = RegExp(r'^([a-zA-Z_][\w-]*)\s*=\s*"(.*)"')
            .firstMatch(lines[i]);
        final key = m?.group(1);
        if (key != null && remaining.containsKey(key)) {
          final next = remaining.remove(key)!;
          changes.add((
            key,
            m?.group(2) != null ? decodeVmValue(m!.group(2)!) : null,
            next,
          ));
          lines[i] = '$key="${_sanitize(next)}"';
        }
      }
      for (final e in remaining.entries) {
        changes.add((e.key, null, e.value));
        lines.add('${e.key}="${_sanitize(e.value)}"');
      }
      unawaitedWrite(confPath, '${lines.join('\n')}\n');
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
        old ??= decodeVmValue(m.group(1)!);
      } else {
        kept.add(line);
      }
    }
    if (old == null) return; // absent key — nothing to commit
    unawaitedWrite(confPath, '${kept.join('\n')}\n');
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
    final log = File('$confPath.audit.log');
    return log.existsSync() ? log.readAsLinesSync() : const [];
  }

  /// Synchronous wrapper used by [write] and `key="value"` editing paths.
  /// The atomic pipeline is cheap enough to run synchronously: confs are
  /// small and the rename happens on the local filesystem.
  static void unawaitedWrite(String confPath, String content) {
    final file = _resolve(File(confPath));
    final tmp = File('${file.path}.quickgui-tmp');
    try {
      tmp.writeAsStringSync(content, flush: true);
      if (tmp.readAsStringSync() != content) {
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
    } finally {
      if (tmp.existsSync()) {
        try {
          tmp.deleteSync();
        } on FileSystemException {
          // Orphan handled on the next write.
        }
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
      if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*\s*=').hasMatch(t)) {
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
