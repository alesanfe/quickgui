part of 'manager.dart';

/// SEC-04: app-level VM lock — a PIN gate on menu actions. Not
/// encryption (the VM directory stays readable); it stops casual
/// administration of a machine through Quickgui.
extension on _ManagerState {
  Future<String?> _askPin({
    required String title,
    bool confirm = false,
    String? Function(String pin)? verify,
  }) => showPinDialog(
    context: context,
    title: title,
    confirm: confirm,
    verify: verify,
  );

  /// Gate for locked VMs — asks the PIN and verifies against the
  /// stored hash. Returns true when the action may proceed.
  Future<bool> _ensureUnlocked(String vm) async {
    final prefs = ref.read(preferencesRepositoryProvider);
    final stored = await prefs.get(VmLock.keyFor(vm));
    if (!VmLock.isLocked(stored) || !mounted) return true;
    final pin = await _askPin(
      title: context.t('Unlock {0}', args: [vm]),
      verify: (pin) =>
          VmLock.verify(pin, stored) ? null : context.t('Wrong PIN'),
    );
    return pin != null;
  }

  Future<void> _lockVm(String vm) async {
    final pin = await _askPin(
      title: context.t('Lock {0}', args: [vm]),
      confirm: true,
    );
    if (pin == null) return;
    await ref
        .read(preferencesRepositoryProvider)
        .set(VmLock.keyFor(vm), VmLock.hash(pin));
    _lockedVms.add(vm);
    _getVms();
  }

  Future<void> _unlockVm(String vm) async {
    if (!await _ensureUnlocked(vm)) return;
    await ref.read(preferencesRepositoryProvider).set(VmLock.keyFor(vm), '');
    _lockedVms.remove(vm);
    _getVms();
  }
}
