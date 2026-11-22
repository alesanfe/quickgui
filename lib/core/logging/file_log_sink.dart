import 'dart:convert';
import 'dart:io';

import 'package:quickgui/core/logging/app_logging.dart';

/// Persistent local log sink (OBS-1801): appends every structured
/// [AppLogRecord] as one JSON line so diagnostics survive restarts —
/// the in-memory [LogStore] alone is lost on exit.
///
/// Local-only by design (privacy policy: no telemetry leaves the
/// machine). Writes are best-effort: any IO failure disables file
/// logging silently — logging must never crash or block the app.
///
/// Rotation keeps a single `quickgui.log.1` generation once the active
/// file exceeds [maxBytes].
class FileLogSink {
  FileLogSink(this._file, {this.maxBytes = 5 * 1024 * 1024});

  final File _file;
  final int maxBytes;

  IOSink? _out;
  bool _disabled = false;

  void add(AppLogRecord record) {
    if (_disabled) return;
    try {
      _out ??= _openForAppend();
      if (_out == null) return;
      _rotateIfNeeded();
      _out!.writeln(jsonEncode(record.toJson()));
    } catch (_) {
      // A full disk / read-only home / deleted dir must not take the
      // app down — drop file logging and keep the in-memory store.
      _disable();
    }
  }

  /// Test/teardown hook — flushes and closes the sink.
  Future<void> close() async {
    await _out?.flush();
    await _out?.close();
    _out = null;
  }

  IOSink? _openForAppend() {
    try {
      _file.parent.createSync(recursive: true);
      return _file.openWrite(mode: FileMode.append);
    } catch (_) {
      _disable();
      return null;
    }
  }

  void _rotateIfNeeded() {
    try {
      if (_file.existsSync() && _file.lengthSync() > maxBytes) {
        _out?.flush();
        unawaitedClose();
        final rotated = File('${_file.path}.1');
        if (rotated.existsSync()) rotated.deleteSync();
        _file.renameSync(rotated.path);
        _out = _file.openWrite(mode: FileMode.append);
      }
    } catch (_) {
      _disable();
    }
  }

  void unawaitedClose() {
    final s = _out;
    _out = null;
    s?.close();
  }

  void _disable() {
    _disabled = true;
    try {
      _out?.close();
    } catch (_) {}
    _out = null;
  }
}
