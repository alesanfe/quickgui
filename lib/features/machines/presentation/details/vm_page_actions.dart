// VM detail actions bar — lifecycle buttons, port chips and op
// shortcuts. Same library (`part of` vm_page), extension on
// _VmPageState.
// Extension members on _VmPageState are part of the same library,
// but `setState` is @protected on State and the analyzer does not
// treat extension code as State instance members.
part of 'vm_page.dart';

extension on _VmPageState {
  /// QGUI-P0-021: the routed details page is outside the manager's
  /// scan, so the gate facts come from the backend inventory through
  /// the shared check — same degradation contract everywhere.
  Future<void> _gatedStart() async {
    await ref.read(uiPreferencesProvider.notifier).ensureLoaded();
    if (!mounted) return;
    final limits = ref.read(uiPreferencesProvider);
    final confKeys = ref.read(vmConfigStoreProvider).readKeys(_confPath, [
      'ram',
      'ssh_port',
      'spice_port',
      'port_forwards',
    ]);
    final decision =
        await StartGateCheck(
          ref.read(trackedBackendProvider),
          ref.read(hostProbeProvider),
        ).evaluate(
          widget.vmName,
          maxRunning: limits.maxRunningVms,
          reserveMb: limits.hostRamReserveMb,
          confRam: confKeys['ram'],
          confValues: confKeys,
        );
    if (!mounted) return;
    if (decision.allowed) {
      await _run([]);
      return;
    }
    // QGUI-P0-021: same contract as the library — the refusal can
    // become a visible, positioned, cancellable wait in the start
    // queue instead of a dead end.
    final wait = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.t('Cannot start the machine')),
        content: Text(switch (decision.reason) {
          StartBlockReason.cap => dialogContext.t(
            'The configured maximum of simultaneous machines is already running. Stop one first, or raise the limit in Settings.',
          ),
          StartBlockReason.memory => dialogContext.t(
            'Not enough memory available on the host for this machine and the configured reserve.',
          ),
          StartBlockReason.portConflict => dialogContext.t(
            'A host port this machine needs is already taken: {0}. Another machine or program is using it — free the port or choose a different one in the machine settings.',
            args: [
              (decision.conflicts ?? const [])
                  .map((c) => '${c.service} ${c.port}')
                  .join(', '),
            ],
          ),
          null => '',
        }),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.t('Cancel')),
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
            vmName: widget.vmName,
            confStem: p.withoutExtension(_confPath),
          );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t(
              '{0} will start automatically when there is room. Follow it in the activity centre.',
              args: [widget.vmName],
            ),
          ),
        ),
      );
    }
  }

  Widget _actions() {
    final state = _status.state ?? 'unknown';
    final active = state == 'running' || state == 'paused';
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Chip(
            avatar: Icon(
              active ? Icons.play_circle : Icons.stop_circle_outlined,
              size: 18,
            ),
            label: Text(state),
          ),
          // vmStats appends `.conf` itself — hand it the pool-resolved
          // conf stem, not the bare route name (STO-04).
          _MetricsChips(p.withoutExtension(_confPath)),
          FilledButton.icon(
            onPressed: _busy || active || !_allowed('start')
                ? null
                : _gatedStart,
            icon: const Icon(Icons.play_arrow),
            label: Text(context.t('Start')),
          ),
          OutlinedButton.icon(
            onPressed: _busy || !active || !_allowed('stop')
                ? null
                : () async {
                    await showStopVmDialog(
                      context,
                      backend: ref.read(trackedBackendProvider),
                      vm: widget.vmName,
                      confPath: _confPath,
                      orchestrator: ref.read(
                        shutdownOrchestratorProvider.notifier,
                      ),
                    );
                    await _refresh();
                  },
            icon: const Icon(Icons.stop),
            label: Text(context.t('Shut down')),
          ),
          OutlinedButton(
            onPressed: _busy || !active || !_allowed('pause')
                ? null
                : () =>
                      _run([if (state == 'paused') '--resume' else '--pause']),
            child: Text(
              state == 'paused' ? context.t('Resume') : context.t('Pause'),
            ),
          ),
          OutlinedButton(
            onPressed: _busy || !active || !_allowed('reset')
                ? null
                : () => _run(['--monitor-cmd', 'system_reset'], confirm: true),
            child: Text(context.t('Reset')),
          ),
          LabeledIconButton(
            icon: Icons.screenshot_monitor,
            label: context.t('Screenshot'),
            onPressed: _busy || !active || !_allowed('screenshot')
                ? null
                : () => _run(['--screenshot']),
          ),
          LabeledIconButton(
            icon: Icons.keyboard,
            label: context.t('Send Ctrl+Alt+Del'),
            onPressed: _busy || !active || !_allowed('send-keys')
                ? null
                : () => _run(['--send-keys', 'ctrl-alt-delete']),
          ),
          LabeledIconButton(
            icon: Icons.refresh,
            label: context.t('Refresh'),
            onPressed: _refresh,
          ),
          PopupMenuButton<String>(
            tooltip: context.t('Advanced'),
            icon: const Icon(Icons.more_vert),
            enabled: !_busy,
            onSelected: _advanced,
            itemBuilder: (context) => [
              // UX-001: 22 flat items were unscannable — group by
              // intent. Headers are disabled entries, so every action
              // stays a PopupMenuItem with the same value/label.
              _menuHeader(context.t('Power')),
              _menuItem('restart', context.t('Restart'), active),
              _menuItem('kill', context.t('Kill'), active),
              _menuItem(
                'verify-boot',
                context.t('Verification boot…'),
                !active,
              ),
              _menuHeader(context.t('Input')),
              _menuItem('send-keys', context.t('Send keys…'), active),
              _menuItem('type', context.t('Type text…'), active),
              _menuHeader(context.t('State & storage')),
              _menuItem('status-quo', context.t('Save state to conf'), active),
              _menuItem('create-disk', context.t('Create extra disk'), !active),
              _menuItem(
                'disk-resize-commit',
                context.t('Commit disk resize'),
                !active,
              ),
              _menuItem('backup', context.t('Create backup'), !active),
              if (active) ...[
                _menuHeader(context.t('Media')),
                _menuItem('eject-cd', context.t('Eject CD/ISO'), true),
                _menuItem('replace-cd', context.t('Replace CD/ISO…'), true),
              ],
              _menuHeader(context.t('Display')),
              _menuItem('viewer', context.t('Open display viewer'), active),
              _menuItem('vnc', context.t('VNC viewer'), active),
              _menuItem('spice-console', context.t('SPICE console'), active),
              _menuItem('fullscreen', context.t('Fullscreen viewer'), active),
              _menuItem(
                'fullscreen-persist',
                context.t(
                  ref
                              .read(vmConfigStoreProvider)
                              .read(_confPath, 'fullscreen')
                              ?.toLowerCase() ==
                          'true'
                      ? 'Start fullscreen: on'
                      : 'Start fullscreen: off',
                ),
                true,
              ),
              _menuHeader(context.t('Configuration')),
              _menuItem('publicdir', context.t('Toggle public dir'), true),
              _menuItem('ignore-msrs', context.t('Ignore MSRs (once)'), true),
              _menuItem(
                'ignore-msrs-always',
                context.t('Ignore MSRs (always)'),
                true,
              ),
              _menuItem('autostart', context.t('Enable autostart'), !active),
              _menuHeader(context.t('Maintenance')),
              _menuItem('snapshot-info', context.t('Snapshot info…'), true),
              _menuItem(
                'doctor-fix',
                context.t('Repair config (doctor --fix)'),
                !active,
              ),
              _menuItem('trash', context.t('Move to trash'), !active),
            ],
          ),
          if (_busy)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(),
            ),
        ],
      ),
    );
  }
}
