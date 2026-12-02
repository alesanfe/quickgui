part of 'manager.dart';

extension on _ManagerState {
  /// Routes a mutating VM action through the activity coordinator
  /// (QGUI-X-003): the op becomes visible in the Activity centre with
  /// the shared OperationState machine, and a second op on the same VM
  /// is refused instead of interleaving quickemu invocations (the UI
  /// half of R-001 — the file lock stays the backend's job). Returns
  /// null when the machine is already busy.
  Future<ProcResult?> _runVmOp(
    OperationKind kind,
    String vm,
    String command,
    List<String> args,
  ) {
    lastVmCommandLine = 'quickemu ${args.join(' ')}';
    return _runVmOpRaw(kind, vm, () => runVmAction(_backend, command, args));
  }

  /// [runVmAction] outside the busy-guard path (menu actions
  /// that bypass `_runVmOp`) — still records the CLI line for the
  /// output dialog's copyable command chip.
  Future<ProcResult> _runCmd(String command, List<String> args) {
    lastVmCommandLine = 'quickemu ${args.join(' ')}';
    return runVmAction(_backend, command, args);
  }

  /// Coordinator guard for use cases that do not return [ProcResult]
  /// (StartVm/StopVm/exportVm/linkedClone/...). Same busy semantics
  /// as [_runVmOp].
  Future<T?> _runVmOpRaw<T>(
    OperationKind kind,
    String vm,
    Future<T> Function() action,
  ) async {
    final activity = ref.read(activityProvider.notifier);
    if (activity.isBusyOn(vm)) {
      if (mounted) _operationBusySnack(vm);
      return null;
    }
    try {
      return await activity.run(kind, vm, (op) => action());
    } catch (_) {
      // activity.run already recorded the failure in the journal —
      // callers treat null like a refused op instead of letting the
      // rethrow escape to the zone.
      return null;
    }
  }

  void _operationBusySnack(String vm) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.t('Another operation is already running for {0}', args: [vm]),
        ),
      ),
    );
  }

  /// Fresh state for one VM — registry inspect when the contract
  /// supports it, pid-file probe otherwise; when both are available
  /// and disagree, the live pid wins (registry and pid file derive
  /// from the same process, and a live process is the ground truth
  /// for "is it running") (QGUI-X-004).
  Future<String> _freshVmState(String vm) async {
    final pidFile = File(path.join(_vmDir(vm), '$vm.pid'));
    String? rawPid;
    try {
      rawPid = pidFile.existsSync() ? pidFile.readAsStringSync().trim() : null;
    } catch (_) {
      rawPid = null; // corrupt pid file — fall through to inspect/state.
    }
    final pid = rawPid == null ? null : int.tryParse(rawPid);
    var pidAlive = false;
    if (pid != null) {
      try {
        pidAlive = await _probe.isPidAlive(pid);
      } catch (_) {
        pidAlive = false;
      }
    }
    final caps = _backendCaps?.capabilities;
    if (caps?['structuredStatus'] == true) {
      try {
        final inspected = await InspectVm(_backend)(_vmConfStem(vm));
        if (inspected case Ok(:final value)) {
          final s = '${value.state}';
          return pidAlive ? 'running' : s;
        }
      } catch (_) {
        // Inspect failure falls through to the pid-file heuristic.
      }
    }
    if (pid == null) return 'stopped';
    return pidAlive ? 'running' : 'stale';
  }

  /// Re-checks the VM's .conf on disk and — for state-dependent
  /// actions — its live state, before executing. The row data was
  /// captured at the last refresh; an external start/stop/delete or a
  /// removed .conf must not let a stale action run. On divergence the
  /// library refreshes and the user is told why nothing ran
  /// (QGUI-X-004).
  Future<bool> _revalidateVm(
    String currentVm, {
    required bool stateSensitive,
  }) async {
    final conf = (_vmConfFiles[currentVm] ?? '$currentVm.conf').replaceAll(
      RegExp(r'\.toml$'),
      '.conf',
    );
    if (!File(conf).existsSync() || !_currentVms.contains(currentVm)) {
      _getVms();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.t(
                '{0} no longer exists — the machine list was refreshed.',
                args: [currentVm],
              ),
            ),
          ),
        );
      }
      return false;
    }
    if (!stateSensitive) return true;
    final fresh = await _freshVmState(currentVm);
    if (!mounted) return false;
    final cached = _vmStates[currentVm] ?? 'stopped';
    if (fresh != cached) {
      _getVms();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t(
              '{0} is now "{1}" — the action no longer applies. The list was refreshed.',
              args: [currentVm, fresh],
            ),
          ),
        ),
      );
      return false;
    }
    return true;
  }

  /// Single structured editor for every conf surface (QGUI-ALLSET-006):
  /// the sectioned VmSettingsPage is pushed as a full route, with
  /// [section] filtering it to the domain group the menu named.
  void _openVmSettings(String currentVm, [String? section]) {
    final page = VmSettingsPage(vmName: currentVm, section: section);
    if (GoRouter.maybeOf(context) != null) {
      final query = section == null
          ? ''
          : '?section=${Uri.encodeComponent(section)}';
      context.push(
        '/machines/${Uri.encodeComponent(currentVm)}/settings$query',
      );
    } else {
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (context) => page));
    }
  }

  void _editVmSettings(String currentVm) => _openVmSettings(currentVm);
}
