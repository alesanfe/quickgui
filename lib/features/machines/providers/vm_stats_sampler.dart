import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/window_visibility_provider.dart';

/// One metrics sample for the per-VM monitor (S-08).
class VmSample {
  const VmSample({
    required this.at,
    this.balloonBytes,
    this.cpuCount,
    this.diskReadBps,
    this.diskWriteBps,
    this.cpuPercent,
    this.netRxBps,
    this.netTxBps,
    this.blockIoErrors = const [],
  });
  final DateTime at;
  final num? balloonBytes;
  final int? cpuCount;
  final num? diskReadBps;
  final num? diskWriteBps;

  /// QEMU process CPU utilisation (0–100), sampled from
  /// `/proc/<pid>/stat` utime+stime jiffies deltas (MET-01). Null on
  /// non-Linux hosts or when the pid is unknown. May exceed 100 on
  /// multi-vCPU VMs? No — jiffies deltas are summed across all
  /// threads of the process, so >100% is possible and honest.
  final num? cpuPercent;

  /// Guest NIC throughput (bytes/s) — deltas over the QMP netdev
  /// provider counters (MET-05).
  final num? netRxBps;
  final num? netTxBps;

  /// Block devices currently reporting a QMP io-status error
  /// (`device:status`) — a remote disk (iSCSI/NBD/RBD…) hitting a
  /// transport failure surfaces here while it persists (STO-10).
  final List<String> blockIoErrors;

  Map<String, Object?> toJson() => {
    'at': at.toIso8601String(),
    'balloon': balloonBytes,
    'cpu%': cpuPercent,
    'rd': diskReadBps,
    'wr': diskWriteBps,
    'rx': netRxBps,
    'tx': netTxBps,
    if (blockIoErrors.isNotEmpty) 'ioerr': blockIoErrors,
  };

  static VmSample? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse('${raw['at']}');
    if (at == null) return null;
    num? n(String k) => raw[k] is num ? raw[k] as num : null;
    return VmSample(
      at: at,
      balloonBytes: n('balloon'),
      cpuPercent: n('cpu%'),
      diskReadBps: n('rd'),
      diskWriteBps: n('wr'),
      netRxBps: n('rx'),
      netTxBps: n('tx'),
      blockIoErrors: raw['ioerr'] is List
          ? (raw['ioerr'] as List).map((e) => '$e').toList()
          : const [],
    );
  }
}

/// Jiffies consumed by [pid] (utime+stime, fields 14–15 of /proc stat).
/// The comm field may contain spaces/parens — split after the last ')'.
int? _procJiffies(int pid) {
  try {
    final s = File('/proc/$pid/stat').readAsStringSync();
    final fields = s.substring(s.lastIndexOf(')') + 2).split(' ');
    // After ')' we are at field 3 (state); utime=14→index 11, stime=15→12.
    return int.parse(fields[11]) + int.parse(fields[12]);
  } catch (_) {
    return null;
  }
}

/// Clock ticks per second — 100 (USER_HZ) on every supported Linux.
const _ticksPerSec = 100;

/// Rolling history of [VmStats] samples — last 120 points, polled at
/// the UI refresh interval while watched. Disk counters are
/// cumulative, so rates come from consecutive-sample deltas; the
/// first sample after a gap reports null rather than a spike.
// ignore: specify_nonobvious_property_types
final vmStatsSamplerProvider = StreamProvider.autoDispose
    .family<List<VmSample>, String>((ref, conf) async* {
      // MET-03: append-only JSONL history next to the thumbnails —
      // survives restarts, capped at _historyCap lines.
      // NOTE: the old regex `r'\.conf\$'` escaped '$' into a literal —
      // it never matched and 'vm' kept the suffix. The history file is
      // named <vm>.conf.metrics.jsonl under that quirk; keep that name
      // but derive a clean bare name for backend calls (reconnectDisks
      // appends .conf itself).
      final vm = conf.split('/').last.replaceAll(RegExp(r'\.conf$'), '');
      final histFile = File(
        '${File(conf).parent.path}/.thumbnails/$vm.conf.metrics.jsonl',
      );
      final samples = <VmSample>[];
      try {
        if (histFile.existsSync()) {
          final lines = histFile.readAsLinesSync();
          for (final l in lines.skip(
            lines.length > 120 ? lines.length - 120 : 0,
          )) {
            try {
              final s = VmSample.fromJson(jsonDecode(l));
              if (s != null) samples.add(s);
            } catch (_) {
              // Skip the corrupt line — keep the rest of the history.
            }
          }
        }
      } catch (_) {
        /* corrupt history — start fresh */
      }
      VmStats? prev;
      var prevAt = DateTime.now();
      // Resolve the QEMU pid once — CPU% needs /proc/<pid>/stat.
      var pid = 0;
      var prevJiffies = 0;
      // STO-10: automatic reconnect — while any disk reports a failed
      // io-status, retry blockdev-reopen on the first detection, then
      // back off 30s→5min. Reopen only retries the existing node's
      // transport — non-destructive — and the backend journals each
      // attempt as vm.disk-reconnect. Success/health resets the delay.
      var reconnectDelay = const Duration(seconds: 30);
      const reconnectCap = Duration(minutes: 5);
      DateTime? nextReconnect;
      for (;;) {
        // autoDispose: a sample round that outlives the listener must
        // not read a disposed ref (stats call and reconnect alike).
        if (!ref.mounted) return;
        final stats = await ref.read(backendProvider).vmStats(conf);
        final now = DateTime.now();
        if (stats == null) {
          if (samples.isNotEmpty) yield List.unmodifiable(samples);
          return; // VM stopped — stream ends, callers show last-known
        }
        final dt = now.difference(prevAt).inMilliseconds / 1000.0;
        final t = stats.blockTotals;
        final n = stats.netdevTotals;
        final p = prev?.blockTotals;
        final pn = prev?.netdevTotals;
        if (pid == 0) {
          if (!ref.mounted) return;
          pid =
              (await ref.read(backendProvider).inspectVirtualMachine(vm)).pid ??
              0;
        }
        final jiffies = pid > 0 ? _procJiffies(pid) : null;
        final cpuPct = jiffies != null && prevJiffies > 0 && dt > 0
            ? ((jiffies - prevJiffies) / (dt * _ticksPerSec)) * 100
            : null;
        if (jiffies != null) prevJiffies = jiffies;
        samples.add(
          VmSample(
            at: now,
            balloonBytes: stats.balloonBytes,
            cpuCount: stats.cpuCount,
            diskReadBps: p == null || dt <= 0
                ? null
                : (t.rdBytes - p.rdBytes) / dt,
            diskWriteBps: p == null || dt <= 0
                ? null
                : (t.wrBytes - p.wrBytes) / dt,
            cpuPercent: cpuPct,
            netRxBps: pn == null || dt <= 0
                ? null
                : (n.rxBytes - pn.rxBytes) / dt,
            netTxBps: pn == null || dt <= 0
                ? null
                : (n.txBytes - pn.txBytes) / dt,
            blockIoErrors: stats.blockIoErrors,
          ),
        );
        if (stats.blockIoErrors.isEmpty) {
          nextReconnect = null;
          reconnectDelay = const Duration(seconds: 30);
        } else if (nextReconnect == null || !now.isBefore(nextReconnect)) {
          if (!ref.mounted) return;
          final r = await ref.read(backendProvider).reconnectDisks(vm);
          if (r.exitCode == 0) {
            // Grace: io-status flips only when the guest retries I/O —
            // a successful reopen still reporting failed would
            // otherwise trigger a reopen every sample interval.
            nextReconnect = now.add(const Duration(seconds: 10));
            reconnectDelay = const Duration(seconds: 30);
          } else {
            nextReconnect = now.add(reconnectDelay);
            reconnectDelay = reconnectDelay * 2 > reconnectCap
                ? reconnectCap
                : reconnectDelay * 2;
          }
        }
        try {
          histFile.parent.createSync(recursive: true);
          final last = samples.last;
          histFile.writeAsStringSync(
            '${jsonEncode(last.toJson())}\n',
            mode: FileMode.append,
          );
          // Cheap rotation: rewrite only the tail when over the cap.
          final lc = histFile.lengthSync();
          if (lc > 1024 * 1024) {
            final lines = histFile.readAsLinesSync();
            histFile.writeAsStringSync(
              '${lines.skip(lines.length - 2000).join('\n')}\n',
            );
          }
        } catch (_) {
          /* history is best-effort */
        }
        if (samples.length > 120) samples.removeAt(0);
        prev = stats;
        prevAt = now;
        yield List.unmodifiable(samples);
        final secs =
            await ref
                .read(preferencesRepositoryProvider)
                .getAs<int>(prefRefreshIntervalSeconds) ??
            5;
        final delay = Duration(seconds: secs.clamp(2, 60));
        await Future<void>.delayed(delay);
        // QA-05: window hidden — nobody can see the chart, so skip the
        // QMP round-trip entirely and keep the same cadence. Metrics
        // history simply has a gap for the hidden stretch; a remote
        // disk failure that persists is still flagged on restore.
        while (ref.mounted && ref.read(windowHiddenProvider)) {
          await Future<void>.delayed(delay);
        }
      }
    });
