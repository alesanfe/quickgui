// Collapsed tag-group persistence and group actions.
// Extension members on _ManagerState share the library;
// `setState` is @protected on State, hence the same
// ignore_for_file the sibling parts carry.
// ignore_for_file: invalid_use_of_protected_member
part of 'manager.dart';

extension on _ManagerState {
  /// Persists group collapse state (S-10.2.9) — JSON list under a pref key.
  void _saveCollapsedGroups() {
    unawaited(
      ref
          .read(preferencesRepositoryProvider)
          .set(prefCollapsedGroups, jsonEncode(_collapsedGroups.toList()))
          // Best-effort persist — a prefs write failure must not
          // escape the zone via the unawaited call.
          .catchError((_) {}),
    );
  }

  Future<void> _loadCollapsedGroups() async {
    final String? raw;
    try {
      raw = await ref
          .read(preferencesRepositoryProvider)
          .getAs<String>(prefCollapsedGroups);
    } catch (_) {
      return; // prefs read failed — start with defaults
    }
    if (raw == null || !mounted) return;
    try {
      final list = (jsonDecode(raw) as List).map((e) => '$e');
      setState(() => _collapsedGroups.addAll(list));
    } catch (_) {
      /* corrupt pref → start fresh */
    }
  }

  /// Batch start/stop over a group's VMs (S-10.3): only touches VMs
  /// in a compatible state and lets each op journal independently.
  Future<void> _runGroupAction(List<String> vms, String action) async {
    for (final vm in vms) {
      if (!mounted) return;
      final active = _activeVms.containsKey(vm);
      if (action == 'start' && !active) {
        await _startVm(vm);
        // ref reads below need a live widget — the start may have
        // outlived the page.
        if (!mounted) return;
        // LIFE-02: ordered group startup — a VM's conf key
        // group_delay="N" waits N seconds before the next start so
        // services (db → app → proxy) come up in sequence.
        if (vms.last != vm) {
          final delay =
              int.tryParse(
                ref
                        .read(vmConfigStoreProvider)
                        .read(_confOf(vm), 'group_delay') ??
                    '',
              ) ??
              0;
          if (delay > 0) await Future<void>.delayed(Duration(seconds: delay));
        }
      } else if (action == 'stop' && active) {
        await _stopVm(vm);
      } else if (action == 'pause' && _vmStates[vm] == 'running') {
        await _pauseResumeVm(vm);
      } else if (action == 'resume' && _vmStates[vm] == 'paused') {
        await _pauseResumeVm(vm);
      }
    }
  }
}
