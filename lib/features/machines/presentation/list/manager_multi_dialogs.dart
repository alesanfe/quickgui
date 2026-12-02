// Multi-select destructive dialogs — delete-plan review and trash
// browser. Same library (`part of` manager), extension on
// _ManagerState.
// Extension members on _ManagerState are part of the same library,
// but `setState` is @protected on State and the analyzer does not
// treat extension code as State instance members.
part of 'manager.dart';

// Delete-plan kind ordering — only the dialog reads it.
const _planOrder = ['conf', 'disk', 'fw', 'other'];

extension on _ManagerState {
  /// Confirmation dialog listing the plan grouped by kind, the freed
  /// space and the two destructive scopes (disk-only vs whole VM).
  void _showDeleteDialog(
    String currentVm,
    Map<String, List<String>> grouped,
    String? planId,
    int freedBytes,
  ) {
    showDialog<String?>(
      context: context,
      builder: (BuildContext context) {
        final error = Theme.of(context).colorScheme.error;
        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: error),
              const SizedBox(width: 8),
              Flexible(child: Text(context.t('Delete {0}', args: [currentVm]))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_activeVms.containsKey(currentVm))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FieldHelp(
                    description: context.t(
                      'This machine is currently running.',
                    ),
                    constraint: context.t(
                      'Stop it first — deleting a running VM can corrupt its disk image.',
                    ),
                  ),
                ),
              Text(
                context.t(
                  'You are about to delete {0}. This cannot be undone. Would you like to delete the disk image but keep the configuration, or delete the whole VM?',
                  args: [currentVm],
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final k in _planOrder)
                        if (grouped.containsKey(k)) ...[
                          if (grouped.length > 1)
                            Text(
                              _planKindLabel(k),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          for (final f in grouped[k]!)
                            Text(
                              grouped.length > 1 ? '  $f' : f,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                              ),
                            ),
                        ],
                    ],
                  ),
                ),
              ),
              if (freedBytes > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    context.t(
                      'This will free ≈ {0} of disk space.',
                      args: [formatBytes(freedBytes)],
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 8),
              // Escape hatch: deleting is final, exporting is not —
              // offer the safer path before the destructive choices.
              Text(
                context.t(
                  'Tip: use Export from the machine menu first if you may need a copy later.',
                ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            const DialogCancelButton(result: 'cancel'),
            // Deleting the disk destroys the user's data too — tonal
            // error fill, below the filled "whole VM" in the hierarchy.
            DestructiveButton.tonal(
              onPressed: () => Navigator.pop(context, 'disk'),
              label: context.t('Delete disk image'),
            ),
            DestructiveButton(
              onPressed: () => Navigator.pop(context, 'vm'),
              label: context.t('Delete whole VM'),
            ),
          ],
        );
      },
    ).then((result) async {
      result = result ?? 'cancel';
      if (result != 'cancel') {
        final List<String> command = [
          'quickemu',
          '--vm',
          _confOf(currentVm),
          '--delete-$result',
          // The planId proves the file set did not change since the
          // plan preview — the backend refuses stale plans.
          if (planId != null) ...['--plan-id', planId],
        ];
        final r = await _runVmOp(
          OperationKind.delete,
          currentVm,
          'delete-$result',
          command.sublist(1),
        );
        // Whole-VM delete orphans the per-VM pref keys (SSH fields,
        // lock hash) — a disk-only delete keeps them since the VM
        // itself still exists.
        if (result == 'vm' && r != null && r.exitCode == 0) {
          try {
            await scrubVmPrefs(_prefs, currentVm);
            scrubVmSideFiles(_confOf(currentVm), currentVm);
            // A muted VM that no longer exists must not keep its mute.
            await ref
                .read(notificationSettingsProvider.notifier)
                .setVmMuted(currentVm, false);
            // Keyring clear last — a slow/missing secret-tool must not
            // delay the cheap scrubs above.
            await ref
                .read(secretStoreProvider)
                .clearEntry(SecretStore.sshAttrs(currentVm));
          } catch (_) {
            // The VM is already gone — a scrub failure must not escape
            // the .then continuation into the zone.
          }
        }
        // Show the backend's own delete report so partial failures and
        // paths needing manual cleanup are visible (QGUI-DELETE-002).
        if (mounted && r != null) {
          _showProcessOutput([r], command: lastVmCommandLine);
        }
        if (mounted) _getVms();
      }
    });
  }

  /// Backend trash (`--trash-list`) — VMs deleted via the structured
  /// path land here and can be restored instead of lost.
  void _showTrash() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) =>
          _TrashDialog(backend: _backend, onRestored: _getVms),
    );
  }
}
