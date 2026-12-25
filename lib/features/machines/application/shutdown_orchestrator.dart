import 'dart:async';

import 'package:clock/clock.dart' as clock_pkg;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/machines/application/stop_vm.dart';
import 'package:quickgui/features/machines/domain/vm_shutdown.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/core/constants/preference_keys.dart';

/// QGUI-P0-022 — the shutdown orchestrator. A shutdown is a *process*,
/// not a command: the guest is asked to power off through the cleanest
/// channel the backend contract offers (guest agent first, ACPI
/// monitor fallback — the envelope `via` reports which), the request
/// is then observed until the machine actually leaves the inventory,
/// and only a guest that ignores the request past its grace period is
/// force-stopped. Force is the escalation of last resort because it
/// discards unsaved guest state — the stop dialog carries that warning
/// up front, so escalation never needs a second dialog.
///
/// What the user controls, per the backlog letter:
///
/// - **Method + timeout are visible**: the activity operation shows
///   how the request was delivered and counts the grace period down.
/// - **Cancel pending shutdown**: the escalation can be cancelled —
///   the ACPI/agent request itself can never be unsent, but cancelling
///   leaves the guest to finish on its own terms with no force ever
///   coming from the tracker again.
/// - **External exits are truth**: a VM leaving the inventory for any
///   reason — guest finished, qemu died, someone killed it in a
///   terminal — completes the tracker immediately. The observation
///   never confuses "request ACKed" with "machine off".
class ShutdownOrchestrator extends Notifier<Map<String, PendingShutdown>> {
  /// Test knobs — set before the first request, never mid-flight.
  /// [nowFn] trails the project clock so widget tests pin time with
  /// the usual `withClock` harness instead of reaching in here.
  Duration pollInterval = const Duration(seconds: 1);
  int inventoryEveryTicks = 3;
  DateTime Function() nowFn = clock_pkg.clock.now;

  final _timers = <String, Timer>{};
  final _confPaths = <String, String>{};
  final _ops = <String, AppOperation>{};
  final _inventoryInFlight = <String>{};

  /// Test observability: ticks per VM.
  final Map<String, int> tickCounts = {};

  @override
  Map<String, PendingShutdown> build() {
    ref.onDispose(() {
      for (final t in _timers.values) {
        t.cancel();
      }
      _timers.clear();
    });
    return const {};
  }

  /// Requests a graceful shutdown and tracks it to completion. Returns
  /// the operation mirroring the wait in the activity centre, or null
  /// when the backend rejects the request outright (the caller then
  /// surfaces the error like any failed stop).
  Future<(ShutdownMethod, AppOperation)?> requestShutdown({
    required String vmName,
    required String confPath,
  }) async {
    final backend = ref.read(backendProvider);
    ShutdownMethod method;
    try {
      final reply = await backend.runVmJson('guest.shutdown', [
        'guest',
        'shutdown',
        '--vm',
        confPath,
        '--no-wait',
      ]);
      final via = '${reply.data['via'] ?? ''}';
      method = via == 'qga' ? ShutdownMethod.guestAgent : ShutdownMethod.acpi;
    } on AppFailure {
      rethrow;
    }

    var grace = 15;
    try {
      grace =
          await ref
              .read(preferencesRepositoryProvider)
              .getAs<int>(prefStopForceTimeoutSec) ??
          15;
    } catch (_) {
      // Unreadable prefs take the default grace — the same fallback
      // the legacy snackbar path used.
    }

    _timers.remove(vmName)?.cancel();
    final requestedAt = nowFn();
    state = {
      ...state,
      vmName: PendingShutdown(
        vmName: vmName,
        method: method,
        requestedAt: requestedAt,
        forceDeadline: requestedAt.add(Duration(seconds: grace)),
      ),
    };
    _confPaths[vmName] = confPath;

    // No onCancel: the escalation affordances (cancel the automatic
    // force, force now) are shutdown-specific actions rendered by the
    // activity tile straight against the orchestrator. A generic
    // "cancel" here would be a lie anyway — the ACPI/agent request
    // can never be unsent once delivered.
    final stem = confPath.endsWith('.conf')
        ? confPath.substring(0, confPath.length - '.conf'.length)
        : confPath;
    // A re-request while a shutdown is already pending re-uses the
    // existing tracking operation: the guest action is the same one
    // (re-signalling ACPI/qga is harmless), the countdown restarts,
    // and the activity centre never grows a second entry whose
    // predecessor would orphan in 'running' forever — the overwrite
    // here is what used to leak it.
    final existing = _ops[vmName];
    late final AppOperation op;
    if (existing != null && !existing.state.isTerminal) {
      op = existing;
    } else {
      op = ref
          .read(activityProvider.notifier)
          .start(OperationKind.stop, vmName, opTarget: stem);
      _ops[vmName] = op;
      ref
          .read(activityProvider.notifier)
          .update(op, const OperationState.running());
    }
    _repaint();
    _timers[vmName] = Timer.periodic(pollInterval, (_) => tick(vmName));
    return (method, op);
  }

  /// Cancels the automatic force escalation — never the observation.
  /// The guest may still finish on its own; the tracker just promises
  /// no force will come from it again.
  void cancelEscalation(String vmName) {
    final p = state[vmName];
    if (p == null || p.escalationCancelled) return;
    state = {...state, vmName: p.copyWith(escalationCancelled: true)};
    _repaint();
  }

  /// Force-stops the VM now, ahead of the deadline — the user's
  /// explicit override of the grace period.
  Future<void> forceNow(String vmName) => _force(vmName);

  /// The scan observed the VM outside the running set — external
  /// exits count exactly like guest-initiated ones. Public so the
  /// manager scan can shortcut the poll when it already knows.
  void notifyVmExited(String vmName) {
    final p = state[vmName];
    if (p == null) return;
    _complete(vmName, ShutdownPhase.completed);
  }

  /// One countdown/observation tick for [vmName] — public as a test
  /// hook (the queue's processNow pattern): production driving is the
  /// per-VM periodic timer.
  Future<void> tick(String vmName) async {
    final p = state[vmName];
    if (p == null) return;
    tickCounts[vmName] = (tickCounts[vmName] ?? 0) + 1;

    if ((tickCounts[vmName] ?? 0) % inventoryEveryTicks == 0 &&
        !_inventoryInFlight.contains(vmName)) {
      _inventoryInFlight.add(vmName);
      try {
        final inventory = await ref.read(backendProvider).listInventory();
        var still = false;
        for (final e in inventory.entries) {
          if ((e.key == vmName || e.value.vm == vmName) &&
              e.value.state == 'running') {
            still = true;
            break;
          }
        }
        if (!still) {
          _inventoryInFlight.remove(vmName);
          notifyVmExited(vmName);
          return;
        }
      } catch (_) {
        // A flaky inventory must never kill the tracker — the deadline
        // logic below is independent of probe success.
      } finally {
        _inventoryInFlight.remove(vmName);
      }
    }

    final current = state[vmName];
    if (current == null) return; // exited while the probe was in flight
    final now = nowFn();
    if (now.isBefore(current.forceDeadline) || current.escalationCancelled) {
      _repaint();
      return;
    }
    await _force(vmName);
  }

  /// Emits a fresh map identity so watching widgets repaint the
  /// countdown — presentation owns the strings (the application layer
  /// cannot reach context.t), the orchestrator owns the clock.
  void _repaint() {
    state = {...state};
  }

  Future<void> _force(String vmName) async {
    final p = state[vmName];
    if (p == null) return;
    final confPath = _confPaths[vmName];
    _timers.remove(vmName)?.cancel();
    state = {...state, vmName: p.copyWith(forcing: true)};
    try {
      final stem = confPath != null && confPath.endsWith('.conf')
          ? confPath.substring(0, confPath.length - '.conf'.length)
          : confPath ?? vmName;
      final result = await StopVm(ref.read(backendProvider))(stem);
      switch (result) {
        case Ok():
          _complete(vmName, ShutdownPhase.completed);
        case Err(:final failure):
          AppLog.vmLifecycle.warning(
            'force escalation for $vmName failed: ${failure.message}',
          );
          _complete(vmName, ShutdownPhase.failed, failure: failure.message);
      }
    } on AppFailure catch (e) {
      AppLog.vmLifecycle.warning('force escalation for $vmName failed: $e');
      _complete(vmName, ShutdownPhase.failed, failure: e.userMessage);
    }
  }

  void _complete(String vmName, ShutdownPhase phase, {String? failure}) {
    final op = _ops.remove(vmName);
    _timers.remove(vmName)?.cancel();
    _confPaths.remove(vmName);
    state = {...state}..remove(vmName);
    if (op != null && !op.state.isTerminal) {
      final notifier = ref.read(activityProvider.notifier);
      if (phase == ShutdownPhase.completed) {
        notifier.update(op, const OperationState.succeeded(null));
      } else {
        notifier.update(
          op,
          OperationState.failed(
            code: 'vm.stop_failed',
            message: failure ?? 'force escalation failed',
          ),
        );
      }
    }
  }
}

final shutdownOrchestratorProvider =
    NotifierProvider<ShutdownOrchestrator, Map<String, PendingShutdown>>(
      ShutdownOrchestrator.new,
    );
