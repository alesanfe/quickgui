// Structured .conf editor dialog — per-key text/dropdown/path fields.
// Same library (`part of` manager), extension on _ManagerState.
// Extension members on _ManagerState are part of the same library,
// but `setState` is @protected on State and the analyzer does not
// treat extension code as State instance members.
part of 'manager.dart';

extension on _ManagerState {
  /// [title] names the purpose of the dialog (e.g. 'Resources') so the
  /// user sees a semantic heading instead of the raw .conf filename.
  /// [fieldBuilders] lets a key render a structured editor (path picker,
  /// viewer selector) instead of the generic text/dropdown field, and
  /// [helpers] attaches always-visible helper text (QGUI-UX-001).
  Future<void> _editVmConfValues(
    String currentVm,
    Map<String, String> keys, {
    required String title,
    Map<String, List<String>>? options,
    Map<
      String,
      Widget Function(
        BuildContext,
        TextEditingController,
        Map<String, TextEditingController>,
      )
    >?
    fieldBuilders,
    Map<String, String>? helpers,
    // Pending edits carried across a conflict-cancel reopen so no user
    // input is lost (QGUI-X-004).
    Map<String, String>? initialValues,
    // Cross-field gate run when Save is tapped — per-field editors only
    // see one side, so pair invariants (share_dirs ↔ share_tags count)
    // are enforced here. Returns the error to show, or null to proceed.
    String? Function(Map<String, String> values)? validateValues,
  }) async {
    // The editor speaks key="value" .conf syntax - a migrated VM may
    // expose its .toml as the backend path, so always edit the .conf
    // and re-migrate afterwards to keep TOML in sync.
    final confPath = path.join(
      ref.read(workingDirectoryProvider),
      (_vmConfFiles[currentVm] ?? '$currentVm.conf').replaceAll(
        RegExp(r'\.toml$'),
        '.conf',
      ),
    );
    final file = File(confPath);
    final existedAtOpen = file.existsSync();
    final String originalContent;
    try {
      // Sync IO like every other conf path: KB-scale files, and real
      // async file IO never drains inside the fake-async test zone.
      originalContent = existedAtOpen ? file.readAsStringSync() : '';
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.t(
                'Unable to load configuration: {0}',
                args: [presentedFailureMessage(context, e)],
              ),
            ),
          ),
        );
      }
      return;
    }
    // Baseline for the external-edit check — same fingerprint the raw
    // editor uses, so both surfaces agree on what "changed" means.
    final originalFingerprint = VmConfigFileStore.fingerprintOf(
      originalContent,
    );
    final lines = originalContent.isEmpty
        ? <String>[]
        : originalContent.split('\n');
    if (!mounted) return;
    final controllers = <String, TextEditingController>{};
    for (final key in keys.keys) {
      final re = RegExp('^${RegExp.escape(key)}="(.*)"');
      var current = '';
      for (final l in lines) {
        final m = re.firstMatch(l);
        if (m != null) current = decodeVmValue(m.group(1)!);
      }
      controllers[key] = TextEditingController(
        text: initialValues?[key] ?? current,
      );
    }
    final result = await QDialog.show<bool>(
      context,
      title: '$title — $currentVm',
      child: DisposeOnUnmount(
        onDispose: [for (final c in controllers.values) c.dispose],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: keys.entries.map((e) {
            final builder = fieldBuilders?[e.key];
            final opts = options?[e.key];
            final current = controllers[e.key]!.text;
            final helper = helpers?[e.key];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: builder != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        builder(context, controllers[e.key]!, controllers),
                        if (helper != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              helper,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ),
                      ],
                    )
                  : opts == null
                  ? TextField(
                      controller: controllers[e.key],
                      decoration: InputDecoration(
                        labelText: e.value,
                        helperText: helper,
                        helperMaxLines: 4,
                      ),
                    )
                  : DropdownButtonFormField<String>(
                      // Keep the current value as an extra item when it
                      // is not one of the known options — picking
                      // opts.first would silently rewrite the .conf on OK.
                      initialValue: current.isEmpty ? null : current,
                      decoration: InputDecoration(
                        labelText: e.value,
                        helperText: helper,
                        helperMaxLines: 4,
                      ),
                      items: {...opts, if (current.isNotEmpty) current}
                          .map(
                            (o) => DropdownMenuItem(value: o, child: Text(o)),
                          )
                          .toList(),
                      onChanged: (v) => controllers[e.key]!.text = v ?? '',
                    ),
            );
          }).toList(),
        ),
      ),
      actions: [
        const DialogCancelButton(result: false),
        FilledButton(
          onPressed: () {
            final error = validateValues?.call({
              for (final k in keys.keys) k: controllers[k]!.text,
            });
            if (error != null) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(error)));
              return;
            }
            Navigator.of(context).pop(true);
          },
          child: Text(context.t('Save')),
        ),
      ],
    );
    if (result != true) return;
    // Snapshot before the field widgets unmount — DisposeOnUnmount
    // releases the controllers, and the conflict-reopen path below
    // may run long after that.
    final values = {for (final k in keys.keys) k: controllers[k]!.text};
    // ConfDocument.applyEdits, same as the small editor: bash
    // `source` semantics are last-wins, so the edit must rewrite the
    // LAST occurrence of a duplicated key — replacing only the first
    // leaves the surviving duplicate winning and the edit silently
    // never applies.
    final doc = ConfDocument.parse(
      lines.isEmpty ? '' : '${lines.join('\n')}\n',
    );
    var content = doc.applyEdits({
      for (final key in keys.keys) key: values[key]!,
    }).serialize();
    // QGUI-X-004: the .conf may have been modified by Quickemu, another
    // editor or an external operation while this dialog was open. Never
    // overwrite silently — resolve via the shared 3-way merge dialog,
    // same contract as the raw config editor.
    try {
      final changedExternally = file.existsSync()
          ? VmConfigFileStore.fingerprint(confPath) != originalFingerprint
          : existedAtOpen; // deleted while editing is a conflict too
      if (changedExternally) {
        final disk = file.existsSync() ? file.readAsStringSync() : '';
        if (!mounted) return;
        final conflict = await showConfConflictDialog(
          context,
          confPath: confPath,
          original: originalContent,
          local: content,
          disk: disk,
        );
        switch (conflict?.action) {
          case ConfConflictAction.merge:
            content = conflict!.merged ?? content;
          case ConfConflictAction.overwrite:
            break;
          case ConfConflictAction.reload:
            // The on-disk version wins — nothing to write.
            return;
          case ConfConflictAction.saveCopy:
            if (mounted) {
              await pickAndSaveConfCopy(context, confPath, content);
            }
            return;
          case ConfConflictAction.cancel:
          case null:
            // Keep editing: reopen seeded with the pending edits so no
            // input is lost; the fresh disk state becomes the new
            // baseline.
            if (!mounted) return;
            return await _editVmConfValues(
              currentVm,
              keys,
              title: title,
              options: options,
              fieldBuilders: fieldBuilders,
              helpers: helpers,
              initialValues: values,
              validateValues: validateValues,
            );
        }
      }
      // Atomic commit (temp + verify + .bak + rename) under the conf
      // lock — a torn write must never corrupt the VM configuration,
      // and a concurrent quickgui-cli edit must not be clobbered.
      await VmConfigFileStore.writeAtomic(confPath, content);
      // Keep a migrated .toml in sync — the backend prefers it over
      // .conf.
      if (File(confPath.replaceAll(RegExp(r'\.conf$'), '.toml')).existsSync()) {
        try {
          await _backend.migrateConfToToml(confPath);
        } catch (_) {
          // Backend without --migrate-conf support: the .conf still applies.
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.t(
                'Could not save configuration: {0}',
                args: [presentedFailureMessage(context, e)],
              ),
            ),
          ),
        );
      }
    }
  }
}
