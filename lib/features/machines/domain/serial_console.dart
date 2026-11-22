/// DISP-10: pure helpers for the embedded serial console — socket
/// path resolution and the bounded scrollback the view renders.
/// No flutter/dart:io so it stays unit-testable.
library;

/// Candidate serial socket paths in preference order: the `.s/`
/// layout the launcher binds now, then the legacy `<vm>-serial.socket`
/// next to the VM dir (VMs started by older binaries).
List<String> serialSocketCandidates(String vmDir, String vmName) => [
  '$vmDir/.s/serial',
  '$vmDir/$vmName-serial.socket',
];

/// Scrollback persistence file inside the VM dir.
String serialLogPath(String vmDir) => '$vmDir/serial.log';

/// Bounded text buffer: keeps at most [maxBytes] by dropping whole
/// leading lines (serial output is line-oriented; mid-line cuts only
/// happen when one line exceeds the cap).
class SerialScrollback {
  SerialScrollback({this.maxBytes = 512 * 1024});

  final int maxBytes;
  final _buf = StringBuffer();
  int _bytes = 0;

  int get length => _bytes;

  void append(String chunk) {
    _buf.write(chunk);
    _bytes += chunk.length;
    _trim();
  }

  void _trim() {
    if (_bytes <= maxBytes) return;
    var s = _buf.toString();
    // Drop roughly the oldest quarter, then align to a line boundary.
    var cut = _bytes - (maxBytes * 3 ~/ 4);
    final nl = s.indexOf('\n', cut);
    if (nl >= 0 && nl < s.length - 1) {
      cut = nl + 1;
    }
    s = s.substring(cut.clamp(0, s.length));
    _buf
      ..clear()
      ..write(s);
    _bytes = s.length;
  }

  /// Lines containing [query] (case-insensitive); all lines when empty.
  List<String> filter(String query) {
    final lines = _buf.toString().split('\n');
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return lines;
    return [
      for (final l in lines)
        if (l.toLowerCase().contains(q)) l,
    ];
  }

  String get text => _buf.toString();
}
