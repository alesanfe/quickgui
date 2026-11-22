import 'dart:async';
import 'dart:convert';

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
    final min = (raw['min'] as num?)?.toInt() ?? 0;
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
  @override
  Map<String, List<GuestSchedule>> build() {
    unawaited(_load());
    return const {};
  }

  Future<void> _load() async {
    final raw = await ref
        .read(preferencesRepositoryProvider)
        .getAs<String>(prefVmGuestSchedules);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      state = {
        for (final e in decoded.entries)
          '${e.key}': [
            for (final s in e.value as List? ?? const [])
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

  Future<void> setSchedules(String vm, List<GuestSchedule> next) {
    final map = Map<String, List<GuestSchedule>>.of(state);
    if (next.isEmpty) {
      map.remove(vm);
    } else {
      map[vm] = next;
    }
    state = map;
    return _save();
  }

  /// Fire due schedules for [running]. Failures are swallowed — a
  /// guest without the agent just skips the tick.
  Future<void> tick(Set<String> running) async {
    var dirty = false;
    for (final e in state.entries) {
      if (!running.contains(e.key)) continue;
      final next = <GuestSchedule>[];
      for (final s in e.value) {
        var cur = s;
        final due =
            s.enabled &&
            (s.lastRun == null ||
                DateTime.now().difference(s.lastRun!).inMinutes >=
                    s.intervalMin);
        if (due) {
          try {
            await ref
                .read(backendProvider)
                .guestExec('${e.key}.conf', s.command.split(' '));
          } catch (_) {}
          cur = GuestSchedule(
            command: s.command,
            intervalMin: s.intervalMin,
            enabled: s.enabled,
            lastRun: DateTime.now(),
          );
          dirty = true;
        }
        next.add(cur);
      }
      if (dirty) {
        state = {...state, e.key: next};
      }
    }
    if (dirty) await _save();
  }
}

final guestSchedulerProvider =
    NotifierProvider<GuestScheduler, Map<String, List<GuestSchedule>>>(
      GuestScheduler.new,
    );
