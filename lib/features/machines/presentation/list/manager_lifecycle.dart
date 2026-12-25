// Extension members on _ManagerState are part of the same library, but
// `setState` is @protected on State and the analyzer does not treat
// extension code as State instance members. The split is mechanical —
// calls behave exactly as before.
// ignore_for_file: invalid_use_of_protected_member
part of 'manager.dart';

extension on _ManagerState {
  /// QGUI-P0-021 admission control — null when the start may proceed,
  /// otherwise the user-facing block reason. Deliberately fail-open
  /// on every unknown (unprobeable memory, unparseable conf ram):
  /// the gate exists to refuse starts that are *obviously* wrong,
  /// never to invent a refusal of its own.
  Future<({String message, List<StartPortConflict> conflicts})?>
  _startGateBlockReason(String currentVm) async {
    // Limits come from uiPreferences — the same validated, clamped
    // values the settings page edits — never re-read raw here. The
    // hydration barrier matters: a user-configured cap of 8 read as
    // the default 4 (or the reverse) because the load had not landed
    // yet is exactly the "silent wrong limit" this gate exists to
    // avoid.
    await ref.read(uiPreferencesProvider.notifier).ensureLoaded();
    if (!mounted) return null;
    final limits = ref.read(uiPreferencesProvider);
    final maxRunning = limits.maxRunningVms;
    final reserveMb = limits.hostRamReserveMb;
    final availBytes = await ref
        .read(hostProbeProvider)
        .hostAvailableMemoryBytes();
    final availMb = availBytes == null ? null : availBytes ~/ (1024 * 1024);
    final vmRamMb = parseSizeMb(_vmDetails[currentVm]?['ram']);
    // QGUI-P1-044: port facts come from a dedicated conf read rather
    // than the scan cache — `port_forwards` is an array key the scan
    // has no use for, and one extra file pass per start attempt is
    // nothing next to the two localhost connects the probe costs.
    final portConflicts = await probeStartPortConflicts(
      ref.read(hostProbeProvider),
      ref.read(vmConfigStoreProvider).readKeys(
        _vmConfFiles[currentVm] ?? '$currentVm.conf',
        const ['ssh_port', 'spice_port', 'port_forwards'],
      ),
    );
    if (!mounted) return null;
    final decision = evaluateStartGate(
      vmRamMb: vmRamMb ?? 0,
      runningCount: _activeVms.length,
      // An unknown guest size or unprobeable host degrades the
      // preflight, not the cap — treat it as "memory check not
      // applicable".
      hostAvailableMb: vmRamMb == null ? null : availMb,
      maxRunning: maxRunning,
      reserveMb: reserveMb,
      portConflicts: portConflicts,
    );
    if (decision.allowed || !mounted) return null;
    final conflicts = decision.reason == StartBlockReason.portConflict
        ? (decision.conflicts ?? const <StartPortConflict>[])
        : const <StartPortConflict>[];
    final message = switch (decision.reason) {
      StartBlockReason.cap => context.t(
        'The host already runs {0} virtual machines (the configured maximum). Stop one first, or raise the limit in Settings.',
        args: ['${_activeVms.length}'],
      ),
      // availMb is non-null here by construction: the gate only
      // blocks on memory when the probe answered.
      StartBlockReason.memory => context.t(
        'Not enough memory available: {0} wants {1} and the host must keep {2} MiB in reserve. Available now: {3} MiB.',
        args: [
          currentVm,
          _vmDetails[currentVm]?['ram'] ?? '?',
          '$reserveMb',
          '${availMb ?? 0}',
        ],
      ),
      StartBlockReason.portConflict => context.t(
        'A host port this machine needs is already taken: {0}. Another machine or program is using it — free the port or choose a different one in the machine settings.',
        args: [
          (decision.conflicts ?? const [])
              .map((c) => '${c.service} ${c.port}')
              .join(', '),
        ],
      ),
      null => null,
    };
    if (message == null) return null;
    return (message: message, conflicts: conflicts);
  }

  /// Display override for the launch: the conf `display` key wins,
  /// the SPICE toggle is the fallback, `none` means no override at
  /// all (quickemu's own default applies).
  String? _resolvedDisplay(String currentVm) {
    final confDisplay = ref
        .read(vmConfigStoreProvider)
        .read(_vmConfFiles[currentVm] ?? '$currentVm.conf', 'display');
    if (confDisplay != null && confDisplay.isNotEmpty) {
      return confDisplay == 'none' ? null : confDisplay;
    }
    return _spicy ? 'spice' : null;
  }

  /// QGUI-P1-044: rewrites the conflicting ports through the global
  /// registry and retries the start. The retry re-runs the whole
  /// gate — reassignment is a best-effort assist, not a bypass.
  Future<void> _reassignPortsAndStart(
    String currentVm,
    List<StartPortConflict> conflicts,
  ) async {
    final confPath = _vmConfFiles[currentVm] ?? '$currentVm.conf';
    final result = await reassignVmPorts(
      ref.read(vmConfigStoreProvider),
      ref.read(backendProvider),
      confPath,
      conflicts,
    );
    if (!mounted) return;
    if (result.applied.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t(
              'No free port could be assigned — the ranges are exhausted. Choose ports manually in the machine settings.',
            ),
          ),
        ),
      );
      return;
    }
    final changes = result.applied
        .map((r) => '${r.key} ${r.oldPort} → ${r.newPort}')
        .join(', ');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.unresolved.isEmpty
              ? context.t('Ports reassigned: {0}', args: [changes])
              : context.t(
                  'Ports reassigned: {0}. Still unresolved: {1}',
                  args: [changes, result.unresolved.join(', ')],
                ),
        ),
      ),
    );
    await _startVm(currentVm);
  }

  Future<void> _startVm(String currentVm) async {
    if (!await _revalidateVm(currentVm, stateSensitive: true) || !mounted) {
      return;
    }
    final gateBlock = await _startGateBlockReason(currentVm);
    if (!mounted) return;
    if (gateBlock != null) {
      // QGUI-P0-021: a refused start is not the end — the user may
      // wait in the start queue, where the request launches itself
      // once admission control has room. The wait is a visible,
      // positioned, cancellable operation — never an error.
      final wait = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(dialogContext.t('Cannot start the machine')),
          content: Text(gateBlock.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(dialogContext.t('Cancel')),
            ),
            if (gateBlock.conflicts.isNotEmpty)
              FilledButton.tonal(
                onPressed: () {
                  Navigator.of(dialogContext).pop(false);
                  _reassignPortsAndStart(currentVm, gateBlock.conflicts);
                },
                child: Text(dialogContext.t('Assign free ports')),
              ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(dialogContext.t('Wait in queue')),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (wait == true) {
        ref
            .read(startQueueProvider.notifier)
            .enqueue(
              vmName: currentVm,
              confStem: _vmConfStem(currentVm),
              display: _resolvedDisplay(currentVm),
            );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.t(
                '{0} will start automatically when there is room. Follow it in the activity centre.',
                args: [currentVm],
              ),
            ),
          ),
        );
      }
      return;
    }
    final Map<String, VmInfo> activeVms = _activeVms;
    final display = _resolvedDisplay(currentVm);
    final startResult = await _runVmOpRaw(
      OperationKind.start,
      currentVm,
      () => StartVm(_backend)(_vmConfStem(currentVm), display: display),
    );
    if (!mounted || startResult == null) return;
    if (startResult is Err) {
      _showProcessOutput([ProcResult(1, '', startResult.failure.message)]);
      // A failed start must not mark the VM running — the row would
      // show a phantom green state and offer console/stop for a
      // process that never launched (VISTA-040 chaos pass).
      return;
    }
    final VmInfo info = _parseVmInfo(currentVm);
    activeVms[currentVm] = info;
    setState(() {
      _activeVms = activeVms;
      _vmStates[currentVm] = 'running';
    });
    unawaited(_recordLastBoot(currentVm));
  }

  /// QGUI-P0-012: stamps the machine's last-boot instant for the
  /// `lastused` sort key. Merges into the existing map — a failed
  /// write loses nothing but ordering precision.
  Future<void> _recordLastBoot(String vm) async {
    try {
      final prefs = ref.read(preferencesRepositoryProvider);
      final map = decodeTsMap(await prefs.getAs<String>(prefVmLastBoot));
      map[vm] = clock.now();
      await prefs.set(prefVmLastBoot, encodeTsMap(map));
    } catch (_) {
      /* ordering metadata, never worth surfacing */
    }
  }

  /// Card quick-action (QG-031): pause a running VM or resume a
  /// paused one — the batch path already proves the command pair.
  Future<void> _pauseResumeVm(String currentVm) async {
    if (!await _revalidateVm(currentVm, stateSensitive: true) || !mounted) {
      return;
    }
    final paused = _vmStates[currentVm] == 'paused';
    final r = await _runVmOp(
      OperationKind.command,
      currentVm,
      paused ? 'resume' : 'pause',
      [
        '--vm',
        _vmConfFiles[currentVm] ?? '$currentVm.conf',
        if (paused) '--resume' else '--pause',
      ],
    );
    if (!mounted || r == null) return;
    _showProcessOutput([r], command: lastVmCommandLine);
    if (r.exitCode == 0) {
      setState(() => _vmStates[currentVm] = paused ? 'running' : 'paused');
    }
  }

  Future<void> _stopVm(String currentVm) async {
    if (!await _revalidateVm(currentVm, stateSensitive: true) || !mounted) {
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(context.t('Shut down {0}?', args: [currentVm])),
          content: Text(
            context.t(
              'Shut down {0} gracefully, or force it to stop? A graceful shutdown lets the guest save its state and usually takes a few seconds. Forcing discards unsaved changes in the guest.',
              args: [currentVm],
            ),
          ),
          actions: <Widget>[
            const DialogCancelButton(result: 'cancel'),
            DestructiveButton.text(
              onPressed: () => Navigator.pop(context, 'kill'),
              label: context.t('Force stop'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'shutdown'),
              child: Text(context.t('Shut down')),
            ),
          ],
        );
      },
    );
    if (choice == 'shutdown') {
      // QGUI-P0-022: the graceful path is an orchestrated process, not
      // a fire-and-forget monitor command. The backend picks the
      // cleanest channel (guest agent first, ACPI fallback — the
      // envelope reports which), the orchestrator watches the machine
      // actually leave the inventory, and only a guest that ignores
      // the request past the grace period is force-stopped — with the
      // countdown, the method and the cancellation affordance visible
      // in the activity centre instead of an ephemeral snackbar.
      try {
        final result = await ref
            .read(shutdownOrchestratorProvider.notifier)
            .requestShutdown(
              vmName: currentVm,
              confPath: _vmConfFiles[currentVm] ?? '$currentVm.conf',
            );
        if (!mounted) return;
        if (result == null) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.$1 == ShutdownMethod.guestAgent
                  ? context.t(
                      'Shutdown requested via the guest agent — progress in the activity centre.',
                    )
                  : context.t(
                      'Shutdown requested via ACPI — progress in the activity centre.',
                    ),
            ),
          ),
        );
      } on AppFailure catch (e) {
        if (!mounted) return;
        _showProcessOutput([ProcResult(1, '', e.userMessage)]);
      }
    } else if (choice == 'kill') {
      await _forceStopVm(currentVm);
    }
  }

  /// Immediate termination path for the confirmation dialog's explicit
  /// "Force stop" choice (QGUI-STOP-002). The graceful path's escalation
  /// lives in the shutdown orchestrator (QGUI-P0-022) — this path is
  /// only ever the user's direct, up-front decision.
  Future<void> _forceStopVm(String currentVm) async {
    {
      // If Quickemu is newer than 4.9.6, use the new --kill option
      // which is macOS compatible. An unreachable backend yields ''
      // and the parse throws — fall back to the process-kill path,
      // which works on every version.
      Version? quickemuVersion;
      try {
        quickemuVersion = Version.parse(await _backend.version());
      } catch (_) {}
      if (quickemuVersion != null && quickemuVersion >= Version(4, 9, 6)) {
        final r = await _runVmOpRaw(
          OperationKind.stop,
          currentVm,
          () => StopVm(_backend)(_vmConfStem(currentVm)),
        );
        if (!mounted) return;
        if (r is Err) {
          _showProcessOutput([ProcResult(1, '', r.failure.message)]);
          // A failed force stop must not fake 'stopped' — the guest
          // is still running (chaos pass, VISTA-040).
          return;
        }
      } else {
        // Same honesty for the kill path — it was previously
        // fire-and-forget, so a failed kill silently marked the VM
        // stopped too.
        final r = await _runVmOpRaw(
          OperationKind.stop,
          currentVm,
          () => _backend.killVmProcess(currentVm, confPath: _confOf(currentVm)),
        );
        if (!mounted) return;
        if (r != null && r.exitCode != 0) {
          _showProcessOutput([r], command: 'quickemu --kill $currentVm');
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _activeVms.remove(currentVm);
        _vmStates[currentVm] = 'stopped';
      });
    }
  }

  /// LIFE-03: hands the running set (vm → conf) to the idle watcher;
  /// the configured threshold comes from preferences (0 = off).
  Future<void> _tickIdleWatcher() async {
    try {
      final mins = await _prefs.getAs<int>(prefIdlePauseMinutes) ?? 0;
      if (!mounted || mins < 1) return;
      await ref.read(vmIdleWatcherProvider.notifier).tick({
        for (final vm in _activeVms.keys) vm: _confOf(vm),
      }, mins);
    } catch (_) {
      // Idle-pause is best-effort — a prefs/watcher failure must not
      // escape the zone via the unawaited periodic call.
    }
  }

  /// Single structured editor for every conf surface (QGUI-ALLSET-006):
  /// the sectioned VmSettingsPage is pushed as a full route, with
  /// [section] filtering it to the domain group the menu named.
}
