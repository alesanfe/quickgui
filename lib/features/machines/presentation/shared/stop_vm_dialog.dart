import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:path/path.dart' as p;
import 'package:version/version.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/application/shutdown_orchestrator.dart';
import 'package:quickgui/features/machines/domain/vm_shutdown.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/machines/application/stop_vm.dart';
import 'package:quickgui/features/machines/presentation/shared/process_output_dialog.dart';
import 'package:quickgui/shared/components/atoms/destructive_button.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';

/// How the stop dialog ended: cancelled, graceful ACPI shutdown, or a
/// forced kill.
enum VmStopChoice { cancelled, shutdown, killed }

/// Asks whether to shut the guest down gracefully (ACPI powerdown via
/// the QEMU monitor) or force-stop it (discarding unsaved state), then
/// issues the corresponding backend command.
///
/// Returns the action taken so the caller can update its state caches.
Future<VmStopChoice> showStopVmDialog(
  BuildContext context, {
  required VirtualizationBackend backend,
  required String vm,
  required String confPath,
  required ShutdownOrchestrator orchestrator,
}) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (BuildContext context) {
      return AlertDialog(
        title: Text(context.t('Stop {0}', args: [vm])),
        content: Text(
          context.t(
            'Shut down {0} gracefully, or force it to stop? A graceful shutdown lets the guest save its state and usually takes a few seconds. Forcing discards unsaved changes in the guest.',
            args: [vm],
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
    // QGUI-P0-022: graceful shutdown is an orchestrated process —
    // backend-chosen method (guest agent first, ACPI fallback),
    // observed until the machine actually leaves the inventory, with
    // a visible grace countdown and a cancellable force escalation in
    // the activity centre. The snackbar is only a pointer; the
    // activity operation carries the live state.
    try {
      final result = await orchestrator.requestShutdown(
        vmName: vm,
        confPath: confPath,
      );
      if (context.mounted && result != null) {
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
      }
    } on AppFailure catch (e) {
      if (context.mounted) {
        showProcessOutputDialog(context, [ProcResult(1, '', e.userMessage)]);
      }
    }
    return VmStopChoice.shutdown;
  }
  if (choice == 'kill') {
    // If Quickemu is newer than 4.9.6, use the new --kill option
    // which is macOS compatible.
    try {
      final quickemuVersion = Version.parse(await backend.version());
      if (quickemuVersion >= Version(4, 9, 6)) {
        // The name-keyed calls append `.conf` — hand them the
        // pool-resolved conf stem so pooled VMs resolve outside the
        // primary dir (STO-04).
        await StopVm(backend)(p.withoutExtension(confPath));
      } else {
        unawaitedLogged(
          backend.killVmProcess(vm, confPath: confPath),
          AppLog.vmLifecycle,
          'kill $vm',
        );
      }
    } catch (e) {
      if (context.mounted) {
        showProcessOutputDialog(context, [ProcResult(1, '', '$e')]);
      }
    }
    return VmStopChoice.killed;
  }
  return VmStopChoice.cancelled;
}
