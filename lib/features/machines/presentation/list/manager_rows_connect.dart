// Connection tile + SSH button for VM rows.
// Same library (`part of` manager), extension on _ManagerState.
// Extension members on _ManagerState are part of the same
// library, but `setState` is @protected on State and the analyzer
// does not treat extension code as State instance members.
part of 'manager.dart';

extension on _ManagerState {
  /// Connection tile: SPICE/SSH port chips + connect buttons (the SSH
  /// button carries its username dialog inline).
  Widget _connectTile(
    String currentVm,
    VmInfo vmInfo,
    String connectInfo,
    bool sshy,
    Color buttonColor,
  ) {
    return ListTile(
      // Connection endpoints as chips — tapping copies the port so
      // it can be pasted into a viewer/terminal.
      title: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (vmInfo.spicePort != null) CopyChip('SPICE', vmInfo.spicePort!),
          if (vmInfo.sshPort != null) CopyChip('SSH', vmInfo.sshPort!),
          for (final extra in vmInfo.other)
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text(extra, style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          reasonedIconButton(
            context: context,
            icon: Icons.monitor,
            color: (_spicy && vmInfo.spicePort != null) ? buttonColor : null,
            semanticLabel: context.t('Connect display with SPICE'),
            tooltip: context.t('Connect display with SPICE'),
            disabledReason: !_spicy
                ? context.t('SPICE client not found')
                : context.t('No SPICE display on this VM'),
            onPressed: !_spicy || vmInfo.spicePort == null
                ? null
                : () {
                    unawaitedLogged(
                      _backend.launchSpiceViewer(vmInfo.spicePort!),
                      AppLog.vmLifecycle,
                      'spice viewer :${vmInfo.spicePort!}',
                    );
                  },
          ),
          _sshButton(currentVm, vmInfo, sshy, buttonColor),
        ],
      ),
    );
  }

  /// SSH connect button — SVG icon so it carries its own DisabledReason
  /// wrapper (reasonedIconButton only covers IconData icons).
  Widget _sshButton(
    String currentVm,
    VmInfo vmInfo,
    bool sshy,
    Color buttonColor,
  ) {
    final button = IconButton(
      icon: SvgPicture.asset(
        'assets/images/console.svg',
        semanticsLabel: context.t('Connect with SSH'),
        colorFilter: ColorFilter.mode(
          sshy ? buttonColor : Colors.grey,
          BlendMode.srcIn,
        ),
      ),
      tooltip: !sshy
          ? context.t('SSH server not detected on guest')
          : _terminalEmulator == null
          ? context.t('No terminal emulator found')
          : context.t('Connect with SSH'),
      onPressed: !sshy || _terminalEmulator == null
          ? null
          : () async {
              // Shared SSH flow (QG-051 + GUEST-06): target picker,
              // per-VM credential profile, test/connect. Replaces the
              // old username-only inline dialog.
              final confPath = _confAbsOf(currentVm);
              await showSshConnectDialog(
                context,
                backend: _backend,
                prefs: _prefs,
                vm: currentVm,
                confPath: confPath,
                sshPort: vmInfo.sshPort!,
                terminalEmulator: _terminalEmulator!,
                secrets: ref.read(secretStoreProvider),
                guestAddresses:
                    ref.read(guestIpProvider(confPath)).asData?.value.ipv4 ??
                    const [],
              );
            },
    );
    if (!sshy || _terminalEmulator == null) {
      return DisabledReason(
        reason: !sshy
            ? context.t('SSH server not detected on guest')
            : context.t('No terminal emulator found'),
        child: button,
      );
    }
    return button;
  }
}
