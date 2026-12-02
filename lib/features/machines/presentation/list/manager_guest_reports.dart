// Guest-agent report fetchers for the guest dialog — ps/mem/fs/
// load/proc collectors. Same library (`part of` manager), extension
// on the dialog State.
part of 'manager.dart';

extension on _GuestAgentDialogState {
  Future<Map<String, dynamic>?> _psReport(
    String script,
    Map<String, dynamic>? Function(String) parse,
  ) async {
    final r = await _ps(script);
    if (r == null) return null;
    if (r.exitCode != 0) {
      return {'error': '${r.stdout}${r.stderr}'.trim()};
    }
    return parse(r.stdout) ?? {'output': r.stdout.trim()};
  }

  /// In-guest memory via `free -k` (Linux) / `Win32_OperatingSystem`
  /// (Windows) — the read-verbs surface the raw envelope when the
  /// guest lacks procps or the WMI class.
  Future<Map<String, dynamic>?> _memReport() async {
    if (_windows) {
      return await _psReport(
        'Get-CimInstance Win32_OperatingSystem | Select-Object '
        'TotalVisibleMemorySize,FreePhysicalMemory | '
        'ConvertTo-Csv -NoTypeInformation',
        parseWinMemCsv,
      );
    }
    final linuxOnly = context.t(
      'guest `free` is Linux-only — other guests report through their own tooling',
    );
    final r = await widget.backend.guestExec(widget.confPath, ['free', '-k']);
    if (r == null) return null;
    if (r.exitCode != 0) {
      return {'error': '${r.stdout}${r.stderr}'.trim(), 'note': linuxOnly};
    }
    final parsed = parseFreeK(r.stdout);
    if (parsed == null) return {'output': r.stdout.trim()};
    return {for (final e in parsed.entries) e.key: formatBytes(e.value)};
  }

  /// In-guest filesystem usage via `df -kT` (Linux) / fixed
  /// `Win32_LogicalDisk` rows (Windows).
  Future<Map<String, dynamic>?> _fsReport() async {
    if (_windows) {
      return await _psReport(
        'Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | '
        'Select-Object DeviceID,Size,FreeSpace | '
        'ConvertTo-Csv -NoTypeInformation',
        (out) {
          final rows = parseWinDiskCsv(out);
          if (rows == null) return null;
          return {
            for (final row in rows)
              row.device:
                  '${formatBytes(row.used)} / ${formatBytes(row.total)}'
                  ' — ${formatBytes(row.free)} free',
          };
        },
      );
    }
    final r = await widget.backend.guestExec(widget.confPath, ['df', '-kT']);
    if (r == null) return null;
    if (r.exitCode != 0) {
      return {'error': '${r.stdout}${r.stderr}'.trim()};
    }
    final rows = parseDfKT(r.stdout);
    if (rows == null) return {'output': r.stdout.trim()};
    return {
      for (final row in rows)
        '${row.mount} (${row.fstype})':
            '${formatBytes(row.used)} / ${formatBytes(row.total)}'
            ' — ${formatBytes(row.avail)} free',
    };
  }

  /// In-guest load average and process count via `/proc/loadavg`
  /// (Linux) / `Win32_Processor` load% + process count (Windows).
  Future<Map<String, dynamic>?> _loadReport() async {
    if (_windows) {
      return await _psReport(
        "Get-CimInstance Win32_Processor | Select-Object "
        "LoadPercentage, @{n='Processes';e={(Get-Process).Count}} | "
        'ConvertTo-Csv -NoTypeInformation',
        parseWinLoadCsv,
      );
    }
    final r = await widget.backend.guestExec(widget.confPath, [
      'cat',
      '/proc/loadavg',
    ]);
    if (r == null) return null;
    if (r.exitCode != 0) {
      return {'error': '${r.stdout}${r.stderr}'.trim()};
    }
    return parseLoadavg(r.stdout) ?? {'output': r.stdout.trim()};
  }

  /// Top guest processes by CPU via `ps aux` (Linux) / `Get-Process`
  /// top-15 (Windows).
  Future<Map<String, dynamic>?> _procReport() async {
    if (_windows) {
      return await _psReport(
        'Get-Process | Sort-Object CPU -Descending | Select-Object '
        '-First 15 Name,Id,CPU,WorkingSet64 | '
        'ConvertTo-Csv -NoTypeInformation',
        (out) {
          final procs = parseWinProcCsv(out);
          if (procs == null) return null;
          return {
            for (final p in procs)
              '${p.name} (pid ${p.pid})':
                  'cpu ${p.cpu}s · ${formatBytes(p.workingSet)}',
          };
        },
      );
    }
    final r = await widget.backend.guestExec(widget.confPath, [
      'ps',
      'aux',
      '--sort=-%cpu',
    ]);
    if (r == null) return null;
    if (r.exitCode != 0) {
      return {'error': '${r.stdout}${r.stderr}'.trim()};
    }
    final procs = parsePsAux(r.stdout);
    if (procs == null) return {'output': r.stdout.trim()};
    return {
      for (final p in procs)
        '${p.command} (pid ${p.pid})':
            'cpu ${p.cpu}% · mem ${p.mem}% · ${p.user}',
    };
  }
}
