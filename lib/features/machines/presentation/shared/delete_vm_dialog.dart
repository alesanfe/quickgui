import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/machines/application/delete_vm.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';
import 'package:quickgui/features/machines/presentation/shared/process_output_dialog.dart';
import 'package:quickgui/shared/components/atoms/destructive_button.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';

/// Safe delete flow: previews the backend's delete plan (or the file
/// list as a fallback), then offers "delete disk only" vs "delete the
/// whole VM". Returns true when something was deleted.
Future<bool> showDeleteVmDialog(
  BuildContext context, {
  required VirtualizationBackend backend,
  required String vm,
  required String confPath,
}) async {
  // Preview what will be deleted via the backend's safe delete plan.
  // Name-keyed calls append `.conf` — pass the pool-resolved stem (STO-04).
  Result<DeletePlan>? planResult;
  try {
    planResult = await DeleteVm(backend).plan(p.withoutExtension(confPath));
  } catch (_) {
    // Plan failure falls back to the on-disk file listing below.
  }
  var planText = switch (planResult) {
    Ok<DeletePlan>(value: final v) when v.files.isNotEmpty => v.files.join(
      '\n',
    ),
    _ => '',
  };
  final planId = switch (planResult) {
    Ok<DeletePlan>(value: final v) => v.planId,
    _ => null,
  };
  if (planText.isEmpty) {
    // Backends without a delete plan still need to show exactly what is
    // about to be removed: the .conf plus every file in the VM folder.
    final vmDir = p.join(p.dirname(confPath), vm);
    final paths = <String>[confPath];
    try {
      final dir = Directory(vmDir);
      if (dir.existsSync()) {
        paths.addAll(dir.listSync(recursive: true).map((e) => e.path));
      }
    } catch (_) {
      // Unreadable VM dir — the conf path alone still previews.
    }
    paths.sort();
    planText = paths.join('\n');
  }
  if (!context.mounted) return false;
  final result = await showDialog<String?>(
    context: context,
    builder: (BuildContext context) {
      final error = Theme.of(context).colorScheme.error;
      return AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: error),
            const SizedBox(width: 8),
            Flexible(child: Text(context.t('Delete {0}', args: [vm]))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(
                'You are about to delete {0}. This cannot be undone. Would you like to delete the disk image but keep the configuration, or delete the whole VM?',
                args: [vm],
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: SingleChildScrollView(
                child: Text(
                  planText,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // Escape hatch: deleting is final, exporting is not — offer
            // the safer path explicitly before the destructive choices.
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
          // Deleting the disk destroys the user's data too — it must
          // read as destructive as deleting the whole VM, just lower
          // in the hierarchy (filled tonal, not a quiet text button).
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
  );
  if (result == null || result == 'cancel') return false;
  final args = [
    '--vm',
    confPath,
    '--delete-$result',
    if (planId != null) ...['--plan-id', planId],
  ];
  try {
    await runVmActionOrLegacy(backend, 'delete-$result', args);
  } catch (e) {
    if (context.mounted) {
      showProcessOutputDialog(context, [ProcResult(1, '', '$e')]);
    }
    return false;
  }
  return true;
}
