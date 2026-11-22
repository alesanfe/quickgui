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
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/widgets/labeled_icon.dart';

/// STO-04: storage-pool management — lists every library root with its
/// free space, registers extra dirs, and removes them from the view
/// (files on disk are never touched by removal — said so explicitly).
class PoolManagerDialog extends ConsumerWidget {
  const PoolManagerDialog({super.key});

  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => const PoolManagerDialog(),
  );

  Future<void> _addPool(WidgetRef ref, BuildContext context) async {
    final folder = await FilePicker.getDirectoryPath(
      dialogTitle: context.t('Pick a folder'),
    );
    if (folder == null || folder.isEmpty) return;
    final prefs = ref.read(preferencesRepositoryProvider);
    final raw = await prefs.get(prefExtraLibraryDirs);
    final dirs = [...parseLibraryDirPref(raw as String?), folder];
    await prefs.set(prefExtraLibraryDirs, jsonEncode(dirs.toSet().toList()));
    ref
      ..invalidate(libraryPoolsProvider)
      ..invalidate(vmLibraryProvider);
  }

  Future<void> _removePool(
    WidgetRef ref,
    BuildContext context,
    String path,
  ) async {
    // Guard: a pool that still holds machine configs is confirmed
    // explicitly — hiding it drops those VMs from the library until the
    // pool is re-registered (nothing on disk is touched).
    final vmCount = Directory(path)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.conf'))
        .length;
    if (vmCount > 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.t('Remove pool?')),
          content: Text(
            context.t(
              'This pool holds {0} machine(s) — they will disappear from the library until the pool is added back. Files on disk are not touched.',
              args: ['$vmCount'],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.t('Remove pool')),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    final prefs = ref.read(preferencesRepositoryProvider);
    final raw = await prefs.get(prefExtraLibraryDirs);
    final dirs = [
      for (final d in parseLibraryDirPref(raw as String?))
        if (p.normalize(d) != p.normalize(path)) d,
    ];
    await prefs.set(prefExtraLibraryDirs, jsonEncode(dirs));
    ref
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
                  pool.primary ? Icons.star_outline : Icons.folder_outlined,
                ),
                title: Text(
                  pool.primary
                      ? context.t('{0} (primary)', args: [pool.name])
                      : pool.name,
                ),
                subtitle: Text(
                  pool.path,
                  style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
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
                      IconButton(
                        icon: labeledIcon(
                          const Icon(Icons.remove_circle_outline),
                          context.t('Remove pool from the library'),
                        ),
                        tooltip: context.t('Remove pool from the library'),
                        onPressed: () => _removePool(ref, context, pool.path),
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
          onPressed: () => _addPool(ref, context),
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
