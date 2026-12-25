import 'dart:async';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';

/// QGUI-P1-074: local diagnostic metrics — periodic snapshots of the
/// operational surface, emitted as structured [AppLog] records so the
/// diagnostics export carries them. Local-only by construction: the
/// sampler writes to the in-memory/file log and nothing here performs
/// I/O off the machine, ever.
///
/// Opt-in through `QUICKGUI_PERF=1` like the frame reporter — the
/// sampler walks the element tree and reads process memory, work that
/// is cheap but not free, and diagnostics-grade numbers are only
/// useful when someone is actually diagnosing.
class MetricsSampler {
  MetricsSampler._(this._ref);

  final WidgetRef _ref;
  Timer? _timer;

  // Window counters — reset after every report.
  int _opsStarted = 0;
  int _opsFinished = 0;
  int _framesAtWindowStart = 0;
  final Map<String, int> _failuresByCategory = {};
  int _lastHistoryLength = 0;
  int _lastActiveCount = 0;

  static MetricsSampler? _instance;

  /// Total frames since install — fed by the same timings callback the
  /// frame reporter uses, so the window delta is the view-rebuild
  /// activity measure the letter asks for: a frame only rasterizes
  /// when something rebuilt.
  static int frameCount = 0;

  /// Test seam: overrides the `QUICKGUI_PERF` env gate — a process
  /// env var cannot be flipped mid-test, and an untestable sampler
  /// violates the project's own coverage standard.
  static bool? enabledOverride;

  /// Test seam: window length — the production 10 s cadence is
  /// glacial under fake async.
  static Duration window = const Duration(seconds: 10);

  /// Installs the sampler unless already running. Called from the
  /// shell — the one widget guaranteed to live for the whole session.
  static void install(WidgetRef ref) {
    final enabled =
        enabledOverride ?? Platform.environment['QUICKGUI_PERF'] == '1';
    if (!enabled) return;
    if (_instance != null) return;
    _instance = MetricsSampler._(ref).._start();
  }

  void _start() {
    _seedBaseline();
    SchedulerBinding.instance.addTimingsCallback((timings) {
      frameCount += timings.length;
    });
    _timer = Timer.periodic(window, (_) => _report());
  }

  void _seedBaseline() {
    final activity = _ref.read(activityProvider);
    _lastHistoryLength = activity.history.length;
    _lastActiveCount = activity.active.length;
    _framesAtWindowStart = frameCount;
  }

  void _report() {
    try {
      final activity = _ref.read(activityProvider);

      // Operations started/finished in the window, derived from
      // history growth and active-count movement rather than hooks —
      // the sampler observes, it never instruments the observed.
      final historyNow = activity.history.length;
      final activeNow = activity.active.length;
      final finishedNow = historyNow - _lastHistoryLength;
      final startedNow = finishedNow + (activeNow - _lastActiveCount);
      _opsFinished += finishedNow < 0 ? 0 : finishedNow;
      _opsStarted += startedNow < 0 ? 0 : startedNow;
      _lastHistoryLength = historyNow;
      _lastActiveCount = activeNow;

      // Errors by category: failure codes share a dotted prefix
      // taxonomy (`download.http`, `vm.start_blocked`, `backend.*`) —
      // the first segment is the category.
      // completedAt is non-null on history entries — failures older
      // than the window are out of scope.
      for (final entry in activity.history.take(32)) {
        final code = entry.failureCode;
        if (code == null) continue;
        if (DateTime.now().difference(entry.completedAt) >= window) {
          continue;
        }
        final category = code.split('.').first;
        _failuresByCategory[category] =
            (_failuresByCategory[category] ?? 0) + 1;
      }

      final framesDelta = frameCount - _framesAtWindowStart;
      _framesAtWindowStart = frameCount;

      final errors = _failuresByCategory.entries
          .map((e) => '${e.key}=${e.value}')
          .join(' ');

      AppLog.event(
        AppLog.perf,
        Level.INFO,
        'metrics.window '
        'rss_mb=${_rssMb()} '
        'active_ops=$activeNow '
        'ops_started=$_opsStarted '
        'ops_finished=$_opsFinished '
        'events_per_s=${(_opsStarted / window.inSeconds).toStringAsFixed(1)} '
        'frames=$framesDelta '
        'elements=${_elementCount()} '
        'backend_watches=${_ref.read(activityProvider.notifier).activeWatchCount} '
        'managed_processes=${_managedProcesses()}'
        '${errors.isEmpty ? '' : ' errors{$errors}'}',
      );

      _opsStarted = 0;
      _opsFinished = 0;
      _failuresByCategory.clear();
    } catch (_) {
      // A sampler that throws would corrupt the diagnostics it exists
      // to feed — metrics are best-effort by definition.
    }
  }

  /// Resident memory of this process in MiB — `ProcessInfo.currentRss`
  /// is bytes on every desktop platform.
  static int _rssMb() {
    try {
      return ProcessInfo.currentRss >> 20;
    } catch (_) {
      return -1;
    }
  }

  /// Element-tree size. The walk is O(n) over a few thousand nodes —
  /// single-digit milliseconds, acceptable in an opt-in 10-second
  /// cadence and skipped entirely otherwise.
  static int _elementCount() {
    try {
      var count = 0;
      void visit(Element element) {
        count++;
        element.visitChildren(visit);
      }

      final root = WidgetsBinding.instance.rootElement;
      if (root != null) visit(root);
      return count;
    } catch (_) {
      return -1;
    }
  }

  /// Running machines in the library scan — the count of QEMU
  /// processes under management, whether or not quickgui launched
  /// them. The scan is evidence-derived, so machines started or killed
  /// outside the app count correctly.
  int _managedProcesses() {
    try {
      final async = _ref.read(vmLibraryProvider);
      final library = async.asData?.value;
      if (library == null) return -1;
      return library.where((m) => m.state == 'running').length;
    } catch (_) {
      return -1;
    }
  }

  /// Test hook: stop sampling and reset the singleton.
  static void dispose() {
    _instance?._timer?.cancel();
    _instance = null;
  }
}
