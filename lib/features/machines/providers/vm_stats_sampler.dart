import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/infrastructure/process/process_fingerprint.dart';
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

/// Rotates [histFile] once it exceeds ~1 MB, keeping only the newest
/// tail — at most 2000 lines AND ~512 KB of payload, so the history
/// stays bounded even when individual samples are huge (a >1 MB file
/// with fewer than 2000 lines must not hit `skip(negative)`).
/// Best-effort — callers wrap in try/catch because history must never
/// break sampling.
void rotateSampleHistory(File histFile) {
  if (histFile.lengthSync() <= 1024 * 1024) return;
  final lines = histFile.readAsLinesSync();
  final kept = <String>[];
  var size = 0;
  for (var i = lines.length - 1; i >= 0; i--) {
    final cost = lines[i].length + 1;
    if (kept.isNotEmpty && (size + cost > 512 * 1024 || kept.length >= 2000)) {
      break;
    }
    kept.add(lines[i]);
    size += cost;
  }
  histFile.writeAsStringSync('${kept.reversed.join('\n')}\n');
}

/// Decodes the append-only JSONL metrics history, skipping corrupt
/// lines (a truncated write leaves a torn tail record — one bad line
/// must not forfeit the rest of the history).
List<VmSample> decodeSampleHistory(Iterable<String> lines) {
  final out = <VmSample>[];
  for (final l in lines) {
    try {
      final s = VmSample.fromJson(jsonDecode(l));
      if (s != null) out.add(s);
    } catch (_) {
      // Skip the corrupt line — keep the rest of the history.
    }
  }
  return out;
}

/// Clock ticks per second — 100 (USER_HZ) on every supported Linux.
const _ticksPerSec = 100;

/// The live QEMU process behind the cached `(pid, fp)` pair — or a
/// freshly resolved one when the fingerprint no longer validates.
/// `inspect` only ever returns the pid while the VM is up, but a
/// stop+start between two sample rounds replaces the process under
/// the same VM name, and a recycled pid can host an unrelated process:
/// the fingerprint (start time + exe) is the identity oracle. Returns
/// pid 0/null when the backend can't name one — CPU% simply reports
/// null that round.
Future<(int, ProcessFingerprint?)> _liveProcess(
  VirtualizationBackend backend,
  String vmName,
  int pid,
  ProcessFingerprint? fp,
) async {
  if (pid != 0) {
    // /proc is the only liveness oracle — off Linux it never answers,
    // so a nonzero cached pid stays trusted and inspect isn't re-spawned
    // every round for a signal that cannot exist there.
    if (!Platform.isLinux) return (pid, null);
    final now = ProcessFingerprint.read(pid);
    // An unfingerprinted-but-readable pid is still trusted (first
    // sight after a resolve); a fingerprinted one must match.
    if (now != null && (fp == null || fp.sameIdentityAs(now))) {
      return (pid, now);
    }
  }
  try {
    final np = (await backend.inspectVirtualMachine(vmName)).pid ?? 0;
    return (np, np > 0 ? ProcessFingerprint.read(np) : null);
  } catch (_) {
    return (0, null);
  }
}

/// Counter deltas are monotonic per QEMU process — a negative delta
/// means the VM restarted and the totals reset; report unknown rather
/// than a negative rate.
double? _bps(num cur, num prev, double dt) {
  final d = cur - prev;
  return d < 0 ? null : d / dt;
}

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
          samples.addAll(
            decodeSampleHistory(
              lines.skip(lines.length > 120 ? lines.length - 120 : 0),
            ),
          );
        }
      } catch (_) {
        /* corrupt history — start fresh */
      }
      VmStats? prev;
      var prevAt = DateTime.now();
      // Cancellable delay — a pending Future.delayed timer would
      // outlive the provider on dispose (tests assert none survive).
      Timer? pendingTimer;
      ref.onDispose(() => pendingTimer?.cancel());
      Future<void> wait(Duration d) {
        final done = Completer<void>();
        pendingTimer = Timer(d, done.complete);
        return done.future;
      }

      // One sampling period: the configured cadence, then park while
      // the window is hidden (nobody can see the chart).
      Future<void> waitTurn() async {
        final secs =
            await ref
                .read(preferencesRepositoryProvider)
                .getAs<int>(prefRefreshIntervalSeconds) ??
            5;
        final delay = Duration(seconds: secs.clamp(2, 60));
        await wait(delay);
        while (ref.mounted && ref.read(windowHiddenProvider)) {
          await wait(delay);
        }
      }

      // Resolve the QEMU pid once — CPU% needs /proc/<pid>/stat.
      var pid = 0;
      ProcessFingerprint? fp;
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
        VmStats? stats;
        var probeFailed = false;
        try {
          stats = await ref
              .read(backendProvider)
              .vmStats(path.withoutExtension(conf));
        } catch (_) {
          // Transient backend failure (QMP hiccup, spawn error) —
          // not "VM stopped": skip the round and retry next tick
          // instead of killing the stream.
          probeFailed = true;
        }
        if (!ref.mounted) return;
        if (stats == null) {
          if (!probeFailed) {
            if (samples.isNotEmpty) yield List.unmodifiable(samples);
            return; // VM stopped — stream ends, callers show last-known
          }
          await waitTurn();
          continue;
        }
        final now = DateTime.now();
        final dt = now.difference(prevAt).inMilliseconds / 1000.0;
        final t = stats.blockTotals;
        final n = stats.netdevTotals;
        final p = prev?.blockTotals;
        final pn = prev?.netdevTotals;
        // A QEMU restart between rounds swaps the process under the
        // same VM name — re-resolve when the fingerprint goes stale.
        if (!ref.mounted) return;
        final backend = ref.read(backendProvider);
        // `conf` carries the full path — the name-keyed calls append
        // `.conf` themselves, so hand them the pool-resolved stem.
        final (resolved, rfp) = await _liveProcess(
          backend,
          path.withoutExtension(conf),
          pid,
          fp,
        );
        // The jiffies baseline belongs to the previous process
        // incarnation: a recycled pid keeps the number but not the
        // fingerprint identity (start time + exe), so pid equality
        // alone is not proof the process is the same.
        if (resolved != pid ||
            (rfp != null && !(fp?.sameIdentityAs(rfp) ?? false))) {
          // The jiffies baseline belongs to the dead process — a delta
          // against the new one's counters would be garbage.
          prevJiffies = 0;
        }
        pid = resolved;
        fp = rfp;
        final jiffies = fp?.cpuJiffies;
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
                : _bps(t.rdBytes, p.rdBytes, dt),
            diskWriteBps: p == null || dt <= 0
                ? null
                : _bps(t.wrBytes, p.wrBytes, dt),
            cpuPercent: cpuPct,
            netRxBps: pn == null || dt <= 0
                ? null
                : _bps(n.rxBytes, pn.rxBytes, dt),
            netTxBps: pn == null || dt <= 0
                ? null
                : _bps(n.txBytes, pn.txBytes, dt),
            blockIoErrors: stats.blockIoErrors,
          ),
        );
        if (stats.blockIoErrors.isEmpty) {
          nextReconnect = null;
          reconnectDelay = const Duration(seconds: 30);
        } else if (nextReconnect == null || !now.isBefore(nextReconnect)) {
          if (!ref.mounted) return;
          var exitCode = -1;
          try {
            exitCode =
                (await ref
                        .read(backendProvider)
                        .reconnectDisks(path.withoutExtension(conf)))
                    .exitCode;
          } catch (_) {
            // Transport/spawn failure — same handling as a failed
            // reopen: back off, never kill the sampler.
          }
          if (exitCode == 0) {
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
          rotateSampleHistory(histFile);
        } catch (_) {
          /* history is best-effort */
        }
        if (samples.length > 120) samples.removeAt(0);
        prev = stats;
        prevAt = now;
        yield List.unmodifiable(samples);
        // QA-05: window hidden — nobody can see the chart, so skip the
        // QMP round-trip entirely and keep the same cadence. Metrics
        // history simply has a gap for the hidden stretch; a remote
        // disk failure that persists is still flagged on restore.
        await waitTurn();
      }
    });

/// One aggregate tick of the fleet monitor: the summed [VmSample]
/// across every running VM that reported, plus how many did — a VM
/// whose stats call failed is excluded rather than zeroed so the
/// "N machines" caption stays honest.
class FleetTick {
  const FleetTick({required this.sample, required this.vms});
  final VmSample sample;
  final int vms;
}

/// Live fleet-wide metrics for the dashboard host-activity card:
/// polls `vmStats` for every running VM on the UI refresh cadence
/// (floored at 10 s — the fan-out is one backend spawn per VM per
/// tick, heavier than the single-VM sampler) and yields summed
/// samples. In-memory only: the per-VM sampler owns JSONL
/// persistence, and a second writer would interleave duplicate
/// lines whenever both run at once. autoDispose ⇒ sampling stops
/// when the dashboard unmounts.
// ignore: specify_nonobvious_property_types
final fleetStatsProvider = StreamProvider.autoDispose<List<FleetTick>>((
  ref,
) async* {
  final backend = ref.read(backendProvider);
  final pids = <String, int>{};
  final fps = <String, ProcessFingerprint?>{};
  final jiffies = <String, int>{};
  final prev = <String, VmStats>{};
  final ticks = <FleetTick>[];
  DateTime? prevAt;
  // Cancellable delay: a plain Future.delayed would leave a pending
  // timer behind on dispose (widget tests assert none survive).
  Timer? pendingTimer;
  ref.onDispose(() => pendingTimer?.cancel());
  Future<void> wait(Duration d) {
    final done = Completer<void>();
    pendingTimer = Timer(d, done.complete);
    return done.future;
  }

  for (;;) {
    if (!ref.mounted) return;
    List<LibraryMachine> machines;
    try {
      machines = await ref.read(vmLibraryProvider.future);
    } catch (_) {
      machines = const [];
    }
    final running = machines.where((m) => m.state == 'running').toList();
    final now = DateTime.now();
    final dt = prevAt == null
        ? 0.0
        : now.difference(prevAt).inMilliseconds / 1000.0;
    prevAt = now;
    var cpu = 0.0;
    var mem = 0;
    var rd = 0.0;
    var wr = 0.0;
    var rx = 0.0;
    var tx = 0.0;
    var reported = 0;
    // First tick has no per-VM baseline — rates/cpu stay null rather
    // than reporting a fake 0 across the fleet.
    var cpuSeen = false;
    var diskSeen = false;
    var netSeen = false;
    final ioerrs = <String>[];
    // Each vmStats is a backend spawn — chunk the fan-out like the
    // library scan does so a big fleet can't fork-bomb the host.
    for (var i = 0; i < running.length; i += 4) {
      final end = i + 4 > running.length ? running.length : i + 4;
      await Future.wait(
        running.sublist(i, end).map((m) async {
          VmStats? stats;
          try {
            stats = await backend.vmStats(path.withoutExtension(m.confPath));
          } catch (_) {
            stats = null;
          }
          if (stats == null) {
            prev.remove(m.confPath);
            return;
          }
          reported++;
          // Bookkeeping keys are confPath, not name: pool dirs are
          // independent, so two pools can hold a same-named .conf —
          // name-keyed baselines would difference one VM's counters
          // against the other's.
          final p = prev[m.confPath];
          final t = stats.blockTotals;
          final n = stats.netdevTotals;
          final pt = p?.blockTotals;
          final pn = p?.netdevTotals;
          if (pt != null && dt > 0) {
            // QEMU counters are monotonic per process — a negative
            // delta means the VM restarted and the totals reset;
            // that tick has no measurable rate, so skip it rather
            // than report <0 B/s.
            final dr = t.rdBytes - pt.rdBytes;
            final dw = t.wrBytes - pt.wrBytes;
            if (dr >= 0 && dw >= 0) {
              rd += dr / dt;
              wr += dw / dt;
              diskSeen = true;
            }
          }
          if (pn != null && dt > 0) {
            final drx = n.rxBytes - pn.rxBytes;
            final dtx = n.txBytes - pn.txBytes;
            if (drx >= 0 && dtx >= 0) {
              rx += drx / dt;
              tx += dtx / dt;
              netSeen = true;
            }
          }
          mem += stats.balloonBytes?.toInt() ?? 0;
          // A QEMU restart between ticks swaps the process under the
          // same VM name — re-resolve when the fingerprint goes stale.
          final (pid, fp) = await _liveProcess(
            backend,
            path.withoutExtension(m.confPath),
            pids[m.confPath] ?? 0,
            fps[m.confPath],
          );
          // Same rule as the per-VM sampler: a recycled pid keeps the
          // number but not the fingerprint identity — pid equality
          // alone must not keep the dead process's jiffies baseline.
          if (pid != pids[m.confPath] ||
              (fp != null && !(fps[m.confPath]?.sameIdentityAs(fp) ?? false))) {
            // The jiffies baseline belongs to the dead process — a
            // delta against the new one's counters would be garbage.
            jiffies.remove(m.confPath);
          }
          pids[m.confPath] = pid;
          fps[m.confPath] = fp;
          final j = fp?.cpuJiffies;
          final pj = jiffies[m.confPath];
          if (j != null && pj != null && pj > 0 && dt > 0) {
            cpu += ((j - pj) / (dt * _ticksPerSec)) * 100;
            cpuSeen = true;
          }
          if (j != null) jiffies[m.confPath] = j;
          ioerrs.addAll(stats.blockIoErrors.map((e) => '${m.name}:$e'));
          prev[m.confPath] = stats;
        }),
      );
    }
    // Drop bookkeeping for machines that stopped since the last tick —
    // a restarted VM re-resolves its pid on the next pass.
    final live = running.map((m) => m.confPath).toSet();
    pids.removeWhere((k, _) => !live.contains(k));
    fps.removeWhere((k, _) => !live.contains(k));
    jiffies.removeWhere((k, _) => !live.contains(k));
    prev.removeWhere((k, _) => !live.contains(k));
    if (reported > 0) {
      ticks.add(
        FleetTick(
          sample: VmSample(
            at: now,
            balloonBytes: mem,
            cpuPercent: cpuSeen ? cpu : null,
            diskReadBps: diskSeen ? rd : null,
            diskWriteBps: diskSeen ? wr : null,
            netRxBps: netSeen ? rx : null,
            netTxBps: netSeen ? tx : null,
            blockIoErrors: ioerrs,
          ),
          vms: reported,
        ),
      );
      if (ticks.length > 120) ticks.removeAt(0);
      yield List<FleetTick>.unmodifiable(ticks);
    }
    if (!ref.mounted) return;
    final secs =
        await ref
            .read(preferencesRepositoryProvider)
            .getAs<int>(prefRefreshIntervalSeconds) ??
        5;
    final delay = Duration(seconds: secs.clamp(10, 60));
    await wait(delay);
    while (ref.mounted && ref.read(windowHiddenProvider)) {
      await wait(delay);
    }
  }
});
