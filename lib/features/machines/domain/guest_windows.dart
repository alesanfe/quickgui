import 'package:collection/collection.dart';

/// GUEST-08: parsers for the Windows guest-metrics verbs — each verb
/// runs `powershell -NoProfile -Command 'query | ConvertTo-Csv
/// -NoTypeInformation'` through the guest agent, so the output is a
/// CSV table (optional `#TYPE` preamble, quoted fields). A shared
/// row reader keeps the per-report parsers trivial; null means the
/// output did not look like the expected CSV (old powershell,
/// non-Windows guest, command error) so callers show the raw text.

/// Generic `ConvertTo-Csv` reader: header row → list of
/// `{column: value}` maps. `#TYPE` lines and blanks are skipped;
/// fields are unquoted when wrapped in `"`.
List<Map<String, String>> _csvRows(String stdout) {
  final lines = [
    for (final l in stdout.split('\n'))
      if (l.trim().isNotEmpty && !l.trimLeft().startsWith('#TYPE')) l.trim(),
  ];
  if (lines.length < 2) return const [];
  // Char scanner, not a regex: `""` is the escaped quote, `,,` an
  // empty field — dropping either shifts every later column.
  List<String> cells(String line) {
    final out = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < line.length && line[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buf.write(c);
        }
      } else if (c == '"') {
        inQuotes = true;
      } else if (c == ',') {
        out.add(buf.toString().trim());
        buf.clear();
      } else {
        buf.write(c);
      }
    }
    out.add(buf.toString().trim());
    return out;
  }

  final header = cells(lines.first);
  return [
    for (final l in lines.skip(1))
      switch (cells(l)) {
        final c => {
          for (final (i, h) in header.indexed)
            if (i < c.length) h: c[i],
        },
      },
  ];
}

int? _int(String? s) => s == null ? null : int.tryParse(s.trim());
int? _double(String? s) {
  if (s == null) return null;
  // tryParse('1e400') yields Infinity — and Infinity.round() throws.
  final v = double.tryParse(s.trim());
  return v != null && v.isFinite ? v.round() : null;
}

/// `Win32_OperatingSystem TotalVisibleMemorySize,FreePhysicalMemory`
/// (KB) → byte counts keyed like the Linux report.
Map<String, int>? parseWinMemCsv(String stdout) {
  final row = _csvRows(stdout).firstOrNull;
  if (row == null) return null;
  final totalKb = _int(row['TotalVisibleMemorySize']);
  final freeKb = _int(row['FreePhysicalMemory']);
  if (totalKb == null || freeKb == null) return null;
  return {
    'total': totalKb * 1024,
    'used': (totalKb - freeKb) * 1024,
    'free': freeKb * 1024,
    'available': freeKb * 1024,
  };
}

/// One `Win32_LogicalDisk` row (bytes).
class WinDiskRow {
  const WinDiskRow(this.device, this.total, this.free);
  final String device;
  final int total;
  final int free;
  int get used => total - free;
}

/// `Win32_LogicalDisk` CSV → rows; fixed disks only (DriveType=3 is
/// filtered in the query itself).
List<WinDiskRow>? parseWinDiskCsv(String stdout) {
  final rows = _csvRows(stdout);
  if (rows.isEmpty) return null;
  final out = <WinDiskRow>[];
  for (final r in rows) {
    final device = r['DeviceID'] ?? '';
    final total = _int(r['Size']);
    final free = _int(r['FreeSpace']);
    if (device.isEmpty || total == null || free == null) return null;
    out.add(WinDiskRow(device, total, free));
  }
  return out;
}

/// One `Get-Process` row.
class WinProcRow {
  const WinProcRow(this.name, this.pid, this.cpu, this.workingSet);
  final String name;
  final int pid;
  final double cpu;
  final int workingSet;
}

/// Top processes CSV (`Name,Id,CPU,WorkingSet64`) → rows.
List<WinProcRow>? parseWinProcCsv(String stdout) {
  final rows = _csvRows(stdout);
  if (rows.isEmpty) return null;
  final out = <WinProcRow>[];
  for (final r in rows) {
    final name = r['Name'] ?? '';
    final pid = _int(r['Id']);
    final ws = _int(r['WorkingSet64']);
    if (name.isEmpty || pid == null || ws == null) return null;
    out.add(WinProcRow(name, pid, double.tryParse(r['CPU'] ?? '') ?? 0, ws));
  }
  return out;
}

/// `Win32_Processor LoadPercentage` (+ the projected Processes
/// column) → `{'Load %': n, 'Processes': n}`.
Map<String, int>? parseWinLoadCsv(String stdout) {
  final row = _csvRows(stdout).firstOrNull;
  if (row == null) return null;
  final load = _double(row['LoadPercentage']);
  if (load == null) return null;
  return {
    'Load %': load,
    if (_int(row['Processes']) != null) 'Processes': _int(row['Processes'])!,
  };
}
