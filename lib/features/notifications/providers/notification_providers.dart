import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/features/notifications/domain/vm_event_notification.dart';
import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';
import 'package:quickgui/infrastructure/quickemu/vm_event_log.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';

/// VM-event notification preferences (QG-081), persisted as a single
/// JSON document under [prefVmNotifications].
class NotificationSettingsController extends Notifier<NotificationSettings> {
  /// The initial load kicked off by [build] — mutations await it or
  /// they compute from the default state and the in-flight load then
  /// overwrites the change (the pref was already written, so memory
  /// and disk diverge).
  Future<void>? _loaded;

  @override
  NotificationSettings build() {
    _loaded = _load();
    return const NotificationSettings();
  }

  Future<void> _ensureLoaded() async {
    try {
      await _loaded;
    } catch (_) {}
  }

  Future<void> _load() async {
    final raw = await ref
        .read(preferencesRepositoryProvider)
        .getAs<String>(prefVmNotifications);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        state = NotificationSettings.fromJson(decoded);
      }
    } catch (_) {
      // Corrupt preference: defaults apply.
    }
  }

  Future<void> _save(NotificationSettings next) async {
    state = next;
    await ref
        .read(preferencesRepositoryProvider)
        .set(prefVmNotifications, jsonEncode(next.toJson()));
  }

  Future<void> _mutate(
    NotificationSettings Function(NotificationSettings) f,
  ) async {
    await _ensureLoaded();
    await _save(f(state));
  }

  Future<void> setEnabled(bool enabled) =>
      _mutate((s) => s.copyWith(enabled: enabled));

  Future<void> setKind(NotificationEventKind kind, bool enabled) => _mutate(
    (s) => s.copyWith(kindToggles: {...s.kindToggles, kind: enabled}),
  );

  Future<void> setVmMuted(String vm, bool muted) => _mutate(
    (s) => s.copyWith(
      mutedVms: muted ? {...s.mutedVms, vm} : s.mutedVms.difference({vm}),
    ),
  );

  /// Silence every notification for [duration] ("do not disturb").
  Future<void> muteFor(Duration duration) => _mutate(
    (s) => s.copyWith(
      mutedUntilMs:
          clock.now().millisecondsSinceEpoch + duration.inMilliseconds,
    ),
  );

  Future<void> unmute() => _mutate((s) => s.copyWith(mutedUntilMs: 0));
}

final notificationSettingsProvider =
    NotifierProvider<NotificationSettingsController, NotificationSettings>(
      NotificationSettingsController.new,
    );

/// The policy instance shared by the app shell — keeps suppression
/// state across rebuilds.
final vmNotificationPolicyProvider = Provider<VmEventNotificationPolicy>(
  (ref) => VmEventNotificationPolicy(),
);

/// Per-journal resume cursors (QG-023): the highest seq this consumer
/// already surfaced, persisted so an app restart replays only events
/// that arrived while we were away — and a library-triggered rebuild
/// never re-notifies history.
Future<Map<String, int>> _loadEventCursors(PreferencesRepository prefs) async {
  try {
    final raw = await prefs.getAs<String>(prefVmEventCursors);
    if (raw == null || raw.isEmpty) return const {};
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    return {
      for (final e in decoded.entries)
        if (e.value is int) '${e.key}': e.value as int,
    };
  } catch (_) {
    return const {};
  }
}

/// Merged stream of every known VM's backend event journal (QG-080) —
/// the single fan-in point where the shell listens for events worth a
/// desktop notification. VMs appearing later join the merge on the
/// next library refresh.
final vmEventsProvider = StreamProvider<VmEvent>((ref) async* {
  final machines = await ref.watch(vmLibraryProvider.future);
  if (machines.isEmpty) return;
  final probe = ref.watch(hostProbeProvider);
  final directory = await probe.workingDirectory();
  final root = directory.isEmpty
      ? ref.watch(workingDirectoryProvider)
      : directory;
  final prefs = ref.read(preferencesRepositoryProvider);
  final cursors = Map<String, int>.of(await _loadEventCursors(prefs));

  Future<void> flushCursors() async {
    try {
      await prefs.set(prefVmEventCursors, jsonEncode(cursors));
    } catch (_) {}
  }

  void noteSeq(String path, int seq) {
    if (seq > (cursors[path] ?? -1)) {
      cursors[path] = seq;
      unawaited(flushCursors());
    }
  }

  final controller = StreamController<VmEvent>();
  final subs = <StreamSubscription<VmEvent>>[];
  for (final m in machines) {
    // STO-04: the journal lives under the machine's own pool — the
    // primary working dir only covers unpooled entries.
    final poolRoot = m.pool.isNotEmpty ? m.pool : root;
    final path = p.join(poolRoot, m.name, '${m.name}.events.jsonl');
    final log = VmEventLog(path);
    // First sight of a journal: start at its current end — history
    // predating this consumer is not news.
    final since = cursors.containsKey(path)
        ? cursors[path]!
        : await log.lastSeq();
    subs.add(
      log.watch(sinceSeq: since).listen((event) {
        if (event.seq > 0) noteSeq(path, event.seq);
        controller.add(event);
      }, onError: (_) {}),
    );
  }
  ref.onDispose(() {
    for (final sub in subs) {
      unawaited(sub.cancel());
    }
    unawaited(controller.close());
    unawaited(flushCursors());
  });
  await for (final event in controller.stream) {
    yield event;
  }
});
