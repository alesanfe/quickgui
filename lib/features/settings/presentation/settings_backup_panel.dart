// Settings backup & restore section (QGUI-P1-063) — same library,
// extension on _SettingsPageState.
part of 'settings_page.dart';

extension on _SettingsPageState {
  /// Automatic snapshots live next to the rest of the app data, inside
  /// the active profile when one is selected — a profile's backup must
  /// never leak into another profile's configuration. Resolved through
  /// a provider so tests never touch the real app-data tree.
  Directory get _settingsBackupsDir => ref.read(settingsBackupsDirProvider);

  String get _backupAppVersion =>
      AppVersion.packageInfo?.version ?? ref.read(hostProbeProvider).appVersion;

  (String, List<(String, Widget)>) _backupSection() {
    return (
      context.t('Backup and restore'),
      [
        (
          'export backup save settings configuration',
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: Text(context.t('Export settings')),
            subtitle: Text(
              context.t(
                'Writes your configuration to a file you can carry to '
                'another machine — credentials and histories are never '
                'included',
              ),
            ),
            onTap: _exportSettings,
          ),
        ),
        (
          'import restore load settings configuration backup',
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: Text(context.t('Import settings')),
            subtitle: Text(
              context.t(
                'Restores a backup file — you pick which settings apply, '
                'and the current configuration is snapshotted first',
              ),
            ),
            onTap: _importSettings,
          ),
        ),
        (
          'automatic backups snapshots restore points delete',
          ListTile(
            leading: const Icon(Icons.history),
            title: Text(context.t('Automatic backups')),
            subtitle: Text(context.t('Snapshots taken before every restore')),
            onTap: _showAutomaticBackups,
          ),
        ),
      ],
    );
  }

  Future<void> _exportSettings() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    final json = await exportSettingsBackup(
      prefs,
      appVersion: _backupAppVersion,
    );
    if (!mounted) return;
    final uri = await FilePicker.saveFile(
      dialogTitle: context.t('Export settings'),
      fileName: 'quickgui-settings.json',
      bytes: utf8.encode('$json\n'),
    );
    final path = uri?.toFilePath();
    if (path == null || path.isEmpty) return;
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.t('Settings exported'))));
  }

  Future<void> _importSettings() async {
    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(
        dialogTitle: context.t('Import settings'),
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
    } catch (_) {
      return;
    }
    final file = picked.firstOrNull;
    if (file == null || !mounted) return;
    // A backup is a few KB of preference scalars — the size guard
    // keeps a multi-GB mis-pick out of memory, same as profile TOML.
    final int size;
    try {
      size = await file.xFile.length();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (size < 0 || size > 1024 * 1024) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t('Settings backup files must be 1 MB or smaller'),
          ),
        ),
      );
      return;
    }
    List<int>? bytes;
    try {
      // asyncfile:deliberate — XFile (file_picker) exposes only async
      // reads, and the picker platform channel already makes this
      // flow undrivable in widget tests regardless of IO style.
      bytes = await file.readAsBytes();
    } on FileSystemException {
      bytes = null;
    }
    if (bytes == null || !mounted) return;
    // Lenient decode — the picker's extension filter only checks the
    // name, so a binary renamed to `.json` must not throw here; the
    // document validator rejects it with a user-readable reason.
    await _restoreFromJson(utf8.decode(bytes, allowMalformed: true));
  }

  /// Shared restore flow for imported files and automatic snapshots:
  /// validate, preview what changes, snapshot the live configuration,
  /// apply, hot-refresh the cached settings surfaces.
  Future<void> _restoreFromJson(String raw) async {
    final SettingsBackup backup;
    try {
      backup = decodeSettingsBackup(raw);
    } on SettingsBackupFormatException catch (e) {
      if (!mounted) return;
      await QDialog.show<void>(
        context,
        title: context.t('Cannot restore settings'),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.t('Dismiss')),
          ),
        ],
        child: Text(e.reason),
      );
      return;
    }
    if (!mounted) return;
    final prefs = ref.read(preferencesRepositoryProvider);
    final currentKeys = await prefs.keys();
    final current = <String, Object?>{};
    for (final key in backup.values.keys) {
      current[key] = currentKeys.contains(key) ? await prefs.get(key) : null;
    }
    if (!mounted) return;
    final changes = diffSettingsBackup(current, backup);
    if (changes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t('Every setting in that backup already applies'),
          ),
        ),
      );
      return;
    }
    final selected = await showDialog<Set<String>>(
      context: context,
      builder: (context) =>
          _RestorePreviewDialog(backup: backup, changes: changes),
    );
    if (selected == null || selected.isEmpty || !mounted) return;
    // Pre-restore snapshot BEFORE any write — a restore that the user
    // regrets is itself restorable from the automatic backups.
    await writeAutomaticSettingsBackup(
      prefs,
      _settingsBackupsDir,
      appVersion: _backupAppVersion,
    );
    await applySettingsBackup(prefs, backup, selected);
    await _hotApplyRestored();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.t(
            'Restored {0} settings — the previous configuration is in '
            'the automatic backups',
            args: ['${selected.length}'],
          ),
        ),
      ),
    );
  }

  /// Pushes restored values into the surfaces that cache preferences
  /// in memory: theme/locale, UI behaviour preferences and the working
  /// directory. Everything else reads the store at point of use.
  Future<void> _hotApplyRestored() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    final loaded = await LoadSettings(
      prefs,
      supportedLocales: supportedLocales,
      systemLocale: Platform.localeName,
    )();
    if (loaded case Ok(:final value)) {
      ref.read(settingsProvider.notifier).applyRestored(value);
    }
    await ref.read(uiPreferencesProvider.notifier).reload();
    final wd = await prefs.get(prefWorkingDirectory);
    if (wd is String && wd.isNotEmpty) {
      ref.read(workingDirectoryProvider.notifier).apply(wd);
    }
  }

  Future<void> _showAutomaticBackups() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _AutomaticBackupsDialog(
        backupsDir: _settingsBackupsDir,
        onRestore: _restoreFromJson,
      ),
    );
  }
}

/// Preview of what a restore would change, with per-key selection —
/// the letter's "selective restore": nothing applies that the user
/// did not see and confirm.
class _RestorePreviewDialog extends StatefulWidget {
  const _RestorePreviewDialog({required this.backup, required this.changes});

  final SettingsBackup backup;
  final List<BackupValueChange> changes;

  @override
  State<_RestorePreviewDialog> createState() => _RestorePreviewDialogState();
}

class _RestorePreviewDialogState extends State<_RestorePreviewDialog> {
  late final Set<String> _selected = {
    for (final change in widget.changes) change.key,
  };

  @override
  Widget build(BuildContext context) {
    final created = widget.backup.createdAt.millisecondsSinceEpoch == 0
        ? context.t('unknown date')
        : widget.backup.createdAt.toLocal().toString().split('.').first;
    return QDialog(
      title: context.t('Restore settings'),
      width: 640,
      actions: [
        const DialogCancelButton(),
        FilledButton.icon(
          icon: const Icon(Icons.restore, size: 18),
          label: Text(
            context.t('Restore {0} settings', args: ['${_selected.length}']),
          ),
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.of(context).pop(_selected),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t(
              'Backup written {0} by QuickGUI {1}. Settings absent from '
              'the backup are left untouched — restoring never deletes.',
              args: [created, widget.backup.appVersion],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton(
                onPressed: () => setState(() {
                  _selected
                    ..clear()
                    ..addAll(widget.changes.map((c) => c.key));
                }),
                child: Text(context.t('Select all')),
              ),
              TextButton(
                onPressed: () => setState(_selected.clear),
                child: Text(context.t('Select none')),
              ),
            ],
          ),
          for (final change in widget.changes)
            CheckboxListTile(
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: _selected.contains(change.key),
              onChanged: (checked) => setState(() {
                if (checked ?? false) {
                  _selected.add(change.key);
                } else {
                  _selected.remove(change.key);
                }
              }),
              title: Text(change.key),
              subtitle: Text(
                change.current == null
                    ? context.t(
                        'not set → {0}',
                        args: [_shortValue(change.incoming)],
                      )
                    : context.t(
                        '{0} → {1}',
                        args: [
                          _shortValue(change.current),
                          _shortValue(change.incoming),
                        ],
                      ),
              ),
            ),
        ],
      ),
    );
  }

  /// One-line preview of a value — histories and lists would
  /// otherwise flood the dialog.
  static String _shortValue(Object? value) {
    final text = value is List ? '[${value.length} entries]' : '$value';
    return text.length <= 60 ? text : '${text.substring(0, 57)}…';
  }
}

/// Automatic snapshot list: date + size per the letter, restorable and
/// deletable, oldest pruned automatically by the writer.
class _AutomaticBackupsDialog extends StatefulWidget {
  const _AutomaticBackupsDialog({
    required this.backupsDir,
    required this.onRestore,
  });

  final Directory backupsDir;

  /// Runs the shared restore flow in the owning page — the preview
  /// dialog opens after this one closes.
  final void Function(String raw) onRestore;

  @override
  State<_AutomaticBackupsDialog> createState() =>
      _AutomaticBackupsDialogState();
}

class _AutomaticBackupsDialogState extends State<_AutomaticBackupsDialog> {
  List<SettingsBackupFile> _backups = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final backups = await listAutomaticSettingsBackups(widget.backupsDir);
    if (!mounted) return;
    setState(() {
      _backups = backups;
      _loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final backups = _backups;
    return QDialog(
      title: context.t('Automatic backups'),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t('Close')),
        ),
      ],
      child: !_loaded
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          : backups.isEmpty
          ? Text(
              context.t(
                'No automatic backups yet — one is written before every '
                'settings restore.',
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(
                    'The newest {0} snapshots are kept; older ones are '
                    'pruned automatically.',
                    args: ['$keepAutomaticSettingsBackups'],
                  ),
                ),
                const SizedBox(height: 8),
                for (final backup in backups)
                  ListTile(
                    dense: true,
                    title: Text(
                      backup.modified.toLocal().toString().split('.').first,
                    ),
                    subtitle: Text(formatBytes(backup.sizeBytes)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: context.t('Restore this backup'),
                          icon: Icon(
                            Icons.restore,
                            size: 18,
                            semanticLabel: context.t('Restore this backup'),
                          ),
                          onPressed: () {
                            // Sync read of a KB-scale file — real async
                            // file IO never drains in fake-async widget
                            // tests, and blocking for microseconds here
                            // is simpler than teaching tests to wait.
                            final raw = backup.file.readAsStringSync();
                            // Close before the preview opens so the two
                            // dialogs never stack.
                            Navigator.of(context).pop();
                            widget.onRestore(raw);
                          },
                        ),
                        IconButton(
                          tooltip: context.t('Delete this backup'),
                          icon: Icon(
                            Icons.delete_outline,
                            size: 18,
                            semanticLabel: context.t('Delete this backup'),
                          ),
                          onPressed: () async {
                            await deleteAutomaticSettingsBackup(backup.file);
                            await _reload();
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
