import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/start_gate_check.dart';
import 'package:quickgui/features/machines/application/start_vm.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/shared/dialogs/message_dialog.dart';

/// Actions offered once a download completes: start the new VM directly
/// or jump to the machine manager.
class ManageMachinesAfterDownloadButton extends ConsumerWidget {
  const ManageMachinesAfterDownloadButton({
    required this.downloadFinished,
    required this.vmName,
    super.key,
  });

  final bool downloadFinished;

  /// Name of the VM just created (quickget convention `<os>-<release>`).
  final String vmName;

  Future<void> _startVm(BuildContext context, WidgetRef ref) async {
    // QGUI-P0-021: this path sits outside the manager but the same
    // admission control applies — a fresh download started on an
    // already-saturated host freezes exactly the same.
    await ref.read(uiPreferencesProvider.notifier).ensureLoaded();
    if (!context.mounted) return;
    final limits = ref.read(uiPreferencesProvider);
    final decision =
        await StartGateCheck(
          ref.read(backendProvider),
          ref.read(hostProbeProvider),
        ).evaluate(
          vmName,
          maxRunning: limits.maxRunningVms,
          reserveMb: limits.hostRamReserveMb,
        );
    if (!context.mounted) return;
    if (!decision.allowed) {
      await showMessageDialog(
        context,
        title: context.t('Cannot start the machine'),
        message: switch (decision.reason) {
          StartBlockReason.cap => context.t(
            'The configured maximum of simultaneous machines is already running. Stop one first, or raise the limit in Settings.',
          ),
          StartBlockReason.memory => context.t(
            'Not enough memory available on the host for this machine and the configured reserve.',
          ),
          StartBlockReason.portConflict => context.t(
            'A host port this machine needs is already taken: {0}. Another machine or program is using it — free the port or choose a different one in the machine settings.',
            args: [
              (decision.conflicts ?? const [])
                  .map((c) => '${c.service} ${c.port}')
                  .join(', '),
            ],
          ),
          null => '',
        },
      );
      return;
    }
    final result = await StartVm(ref.read(backendProvider))(vmName);
    if (!context.mounted) return;
    if (result is Err) {
      await showMessageDialog(
        context,
        title: context.t('Error'),
        message: context.t('Could not start {0}.', args: [vmName]),
      );
      return;
    }
    Navigator.of(context).pop();
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (context) => const Manager()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (downloadFinished) ...[
            FilledButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: Text(context.t('Start {0}', args: [vmName])),
              onPressed: () => _startVm(context, ref),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: () {
                Navigator.of(context).pop();
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (context) => const Manager(),
                  ),
                );
              },
              child: Text(context.t('Manage existing machines')),
            ),
          ] else
            const SizedBox.shrink(),
        ],
      ),
    );
  }
}
