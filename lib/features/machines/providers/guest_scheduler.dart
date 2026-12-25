import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

/// One scheduled guest command (GUEST-04): an argv string executed
/// inside the running guest via the QEMU Guest Agent every
/// [intervalMin] minutes. Persisted in preferences; lastRun survives
/// restarts so intervals don't reset on launch.
class GuestSchedule {
  const GuestSchedule({
    required this.command,
    required this.intervalMin,
    this.enabled = true,
    this.lastRun,
  });
  final String command;
  final int intervalMin;
  final bool enabled;
  final DateTime? lastRun;

  Map<String, Object?> toJson() => {
    'cmd': command,
    'min': intervalMin,
    'on': enabled,
    'at': lastRun?.toIso8601String(),
  };

  static GuestSchedule? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final cmd = '${raw['cmd'] ?? ''}';
    final min = raw['min'] is num && (raw['min']! as num).isFinite
        ? (raw['min']! as num).toInt()
        : 0;
    if (cmd.isEmpty || min < 1) return null;
    return GuestSchedule(
      command: cmd,
      intervalMin: min,
      enabled: raw['on'] != false,
      lastRun: DateTime.tryParse('${raw['at']}'),
    );
  }
}

/// VM name → schedules. The manager ticks [tick] once a minute with
/// the running VM set; due commands fire through guestExec.
class GuestScheduler extends Notifier<Map<String, List<GuestSchedule>>> {
  /// The initial load kicked off by [build] — [tick] awaits it so the
  /// first refresh tick doesn't run against the still-empty state.
  Future<void>? _loaded;

  @override
  Map<String, List<GuestSchedule>> build() {
    _loaded = _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      // The prefs read sits inside the same guard — a store failure
      // must not leave `_loaded` in error, or every `tick`/`setSchedules`
      // await rethrows it (the manager calls tick unawaited).
      final raw = await ref
          .read(preferencesRepositoryProvider)
          .getAs<String>(prefVmGuestSchedules);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      state = {
        for (final e in decoded.entries)
          // Per-entry guard: `as List?` would throw on one corrupt
          // value and the outer catch would drop EVERY VM's schedules
          // — the next _save would then erase them from the pref.
          '${e.key}': [
            for (final s in e.value is List ? e.value as List : const [])
              ?GuestSchedule.fromJson(s),
          ],
      };
    } catch (_) {
      /* corrupt pref → empty */
    }
  }

  Future<void> _save() => ref
      .read(preferencesRepositoryProvider)
      .set(prefVmGuestSchedules, jsonEncode(_encodable()));

  Map<String, Object?> _encodable() => {
    for (final e in state.entries) e.key: [for (final s in e.value) s.toJson()],
  };

  Future<void> setSchedules(String vm, List<GuestSchedule> next) async {
    try {
      await _loaded; // don't overwrite schedules the load hasn't seen.
    } catch (_) {}
    final map = Map<String, List<GuestSchedule>>.of(state);
    if (next.isEmpty) {
      map.remove(vm);
    } else {
      map[vm] = next;
    }
    state = map;
    await _save();
  }

  /// Fire due schedules for the running VMs in [runningConfs] —
  /// name → full conf path (the scheduler never resolves names itself:
  /// a bare `<vm>.conf` resolves against the process cwd, not the
  /// VM's pool dir, and every command would fail silently). Failures
  /// are swallowed — a guest without the agent just skips the tick.
  Future<void> tick(Map<String, String> runningConfs) async {
    await _loaded; // first tick races the lazy _load otherwise.
    var dirty = false;
    for (final e in state.entries) {
      final conf = runningConfs[e.key];
      if (conf == null) continue;
      // lastRun stamps are collected per fired command and merged onto
      // the CURRENT list at write time — setSchedules may replace or
      // delete this VM's schedules while guestExec is in flight, and
      // writing the pre-await snapshot would silently revert it.
      // Keyed by index AND command: two schedules may share one
      // command line at different intervals (keying by the string
      // stamped the unfired twin), and a mid-flight edit may replace
      // the list (keying by index alone would stamp whatever now
      // sits at that position). Both must align for the stamp.
      final firedAt = <(int, String), DateTime>{};
      for (var i = 0; i < e.value.length; i++) {
        final s = e.value[i];
        final due =
            s.enabled &&
            (s.lastRun == null ||
                clock.now().difference(s.lastRun!).inMinutes >= s.intervalMin);
        if (!due) continue;
        try {
          await ref
              .read(backendProvider)
              .guestExec(
                conf,
                s.command.split(' '),
                // Scheduled commands are user-typed command LINES — they
                // legitimately need guest /bin/sh (pipes, redirects,
                // quoting). This is the one call site that opts in.
                shell: true,
              );
        } catch (_) {}
        firedAt[(i, s.command)] = clock.now();
        dirty = true;
      }
      if (firedAt.isNotEmpty) {
        final current = state[e.key];
        // Deleted mid-tick — stay deleted; do not resurrect an empty
        // entry for a VM whose schedules were just cleared.
        if (current == null) continue;
        state = {
          ...state,
          e.key: [
            for (var i = 0; i < current.length; i++)
              if (firedAt.containsKey((i, current[i].command)))
                GuestSchedule(
                  command: current[i].command,
                  intervalMin: current[i].intervalMin,
                  enabled: current[i].enabled,
                  lastRun: firedAt[(i, current[i].command)],
                )
              else
                current[i],
          ],
        };
      }
    }
    if (dirty) await _save();
  }
}

final guestSchedulerProvider =
    NotifierProvider<GuestScheduler, Map<String, List<GuestSchedule>>>(
      GuestScheduler.new,
    );
