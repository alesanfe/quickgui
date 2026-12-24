import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:path/path.dart' as p;

import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/domain/library_pool.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/dialogs/confirm_dialog.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';

/// STO-04: storage-pool management — lists every library root with its
/// free space, registers extra dirs, and removes them from the view
/// (files on disk are never touched by removal — said so explicitly).
class PoolManagerDialog extends ConsumerWidget {
  const PoolManagerDialog({super.key});

  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => const PoolManagerDialog(),
  );

  Future<void> _addPool(BuildContext context) async {
    // The container and prefs outlive this dialog — capture them before
    // the picker await so a close mid-flight cannot strand the write.
    final container = ProviderScope.containerOf(context, listen: false);
    final prefs = container.read(preferencesRepositoryProvider);
    final String? folder;
    try {
      folder = await FilePicker.getDirectoryPath(
        dialogTitle: context.t('Pick a folder'),
      );
    } catch (_) {
      return;
    }
    if (folder == null || folder.isEmpty) return;
    try {
      final raw = await prefs.get(prefExtraLibraryDirs);
      final dirs = [...parseLibraryDirPref(raw as String?), folder];
      await prefs.set(prefExtraLibraryDirs, jsonEncode(dirs.toSet().toList()));
    } catch (_) {
      return; // prefs backend failure — the pool is not registered.
    }
    container
      ..invalidate(libraryPoolsProvider)
      ..invalidate(vmLibraryProvider);
  }

  Future<void> _removePool(BuildContext context, String path) async {
    // Same lifetime rule as _addPool: the container outlives the dialog,
    // so capture it before the confirmation await.
    final container = ProviderScope.containerOf(context, listen: false);
    final prefs = container.read(preferencesRepositoryProvider);
    // Guard: a pool that still holds machine configs is confirmed
    // explicitly — hiding it drops those VMs from the library until the
    // pool is re-registered (nothing on disk is touched).
    // A vanished dir provably holds nothing the library can see —
    // remove silently. Exists-but-unreadable → null → still confirm,
    // since emptiness cannot be proven.
    int? vmCount = 0;
    if (Directory(path).existsSync()) {
      try {
        vmCount = Directory(path)
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.conf'))
            .length;
      } on FileSystemException {
        vmCount = null;
      }
    }
    if (vmCount != 0) {
      final confirmed = await showConfirmDialog(
        context,
        title: context.t('Remove pool?'),
        message: vmCount == null
            ? context.t(
                'This pool cannot be read — it may still hold machines that would disappear from the library until the pool is added back. Files on disk are not touched.',
              )
            : context.t(
                'This pool holds {0} machine(s) — they will disappear from the library until the pool is added back. Files on disk are not touched.',
                args: ['$vmCount'],
              ),
        confirmLabel: context.t('Remove pool'),
      );
      if (!confirmed) return;
    }
    try {
      final raw = await prefs.get(prefExtraLibraryDirs);
      final dirs = [
        for (final d in parseLibraryDirPref(raw as String?))
          if (p.normalize(d) != p.normalize(path)) d,
      ];
      await prefs.set(prefExtraLibraryDirs, jsonEncode(dirs));
    } catch (_) {
      return; // prefs backend failure — the pool stays registered.
    }
    container
      ..invalidate(libraryPoolsProvider)
      ..invalidate(vmLibraryProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pools = ref.watch(libraryPoolsProvider).asData?.value ?? const [];
    return AlertDialog(
      title: Text(context.t('Storage pools')),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final pool in pools)
              ListTile(
                dense: true,
                leading: Icon(
                  !pool.available
                      ? Icons.warning_amber_outlined
                      : pool.primary
                      ? Icons.star_outline
                      : Icons.folder_outlined,
                  color: pool.available
                      ? null
                      : Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  pool.primary
                      ? context.t('{0} (primary)', args: [pool.name])
                      : pool.name,
                ),
                subtitle: Text(
                  pool.available
                      ? pool.path
                      // QGUI-P0-062: the honest state — the machines are
                      // not deleted, the location cannot be read right
                      // now (unmounted drive, network mount down).
                      : context.t(
                          '{0} — location unavailable; its machines are '
                          'hidden until it can be read again',
                          args: [pool.path],
                        ),
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: pool.available ? 'monospace' : null,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (pool.freeBytes != null)
                      Text(
                        context.t(
                          '{0} free',
                          args: [formatBytes(pool.freeBytes!)],
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (!pool.primary)
                      LabeledIconButton(
                        icon: Icons.remove_circle_outline,
                        label: context.t('Remove pool from the library'),
                        onPressed: () => _removePool(context, pool.path),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Text(
              context.t(
                'Removing a pool only hides it — its files stay on '
                'disk untouched. The library shows machines from every '
                'registered pool.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () => _addPool(context),
          icon: const Icon(Icons.add),
          label: Text(context.t('Add pool')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.t('Close')),
        ),
      ],
    );
  }
}
