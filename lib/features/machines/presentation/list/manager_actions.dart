part of 'manager.dart';

extension on _ManagerState {
  /// Routes a mutating VM action through the activity coordinator
  /// (QGUI-X-003): the op becomes visible in the Activity centre with
  /// the shared OperationState machine, and a second op on the same VM
  /// is refused instead of interleaving quickemu invocations (the UI
  /// half of R-001 — the file lock stays the backend's job). Returns
  /// null when the machine is already busy.
  Future<ProcResult?> _runVmOp(
    OperationKind kind,
    String vm,
    String command,
    List<String> args,
  ) {
    lastVmCommandLine = 'quickemu ${args.join(' ')}';
    return _runVmOpRaw(kind, vm, () => runVmAction(_backend, command, args));
  }

  /// [runVmAction] outside the busy-guard path (menu actions
  /// that bypass `_runVmOp`) — still records the CLI line for the
  /// output dialog's copyable command chip.
  Future<ProcResult> _runCmd(String command, List<String> args) {
    lastVmCommandLine = 'quickemu ${args.join(' ')}';
    return runVmAction(_backend, command, args);
  }

  /// Coordinator guard for use cases that do not return [ProcResult]
  /// (StartVm/StopVm/exportVm/linkedClone/...). Same busy semantics
  /// as [_runVmOp].
  Future<T?> _runVmOpRaw<T>(
    OperationKind kind,
    String vm,
    Future<T> Function() action,
  ) async {
    final activity = ref.read(activityProvider.notifier);
    if (activity.isBusyOn(vm)) {
      if (mounted) _operationBusySnack(vm);
      return null;
    }
    return await activity.run(kind, vm, (op) => action());
  }

  void _operationBusySnack(String vm) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.t('Another operation is already running for {0}', args: [vm]),
        ),
      ),
    );
  }

  /// Fresh state for one VM — registry inspect when the contract
  /// supports it, pid-file probe otherwise; when both are available
  /// and disagree, the live pid wins (registry and pid file derive
  /// from the same process, and a live process is the ground truth
  /// for "is it running") (QGUI-X-004).
  Future<String> _freshVmState(String vm) async {
    final pidFile = File(path.join(_vmDir(vm), '$vm.pid'));
    final pid = pidFile.existsSync()
        ? int.tryParse(pidFile.readAsStringSync().trim())
        : null;
    final pidAlive = pid != null && await _probe.isPidAlive(pid);
    final caps = _backendCaps?.capabilities;
    if (caps?['structuredStatus'] == true) {
      final inspected = await InspectVm(_backend)(vm);
      if (inspected case Ok(:final value)) {
        final s = '${value.state}';
        return pidAlive ? 'running' : s;
      }
    }
    if (pid == null) return 'stopped';
    return pidAlive ? 'running' : 'stale';
  }

  /// Re-checks the VM's .conf on disk and — for state-dependent
  /// actions — its live state, before executing. The row data was
  /// captured at the last refresh; an external start/stop/delete or a
  /// removed .conf must not let a stale action run. On divergence the
  /// library refreshes and the user is told why nothing ran
  /// (QGUI-X-004).
  Future<bool> _revalidateVm(
    String currentVm, {
    required bool stateSensitive,
  }) async {
    final conf = (_vmConfFiles[currentVm] ?? '$currentVm.conf').replaceAll(
      RegExp(r'\.toml$'),
      '.conf',
    );
    if (!File(conf).existsSync() || !_currentVms.contains(currentVm)) {
      _getVms();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.t(
                '{0} no longer exists — the machine list was refreshed.',
                args: [currentVm],
              ),
            ),
          ),
        );
      }
      return false;
    }
    if (!stateSensitive) return true;
    final fresh = await _freshVmState(currentVm);
    if (!mounted) return false;
    final cached = _vmStates[currentVm] ?? 'stopped';
    if (fresh != cached) {
      _getVms();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t(
              '{0} is now "{1}" — the action no longer applies. The list was refreshed.',
              args: [currentVm, fresh],
            ),
          ),
        ),
      );
      return false;
    }
    return true;
  }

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
    final originalContent = existedAtOpen ? await file.readAsString() : '';
    // Baseline for the external-edit check — same fingerprint the raw
    // editor uses, so both surfaces agree on what "changed" means.
    final originalFingerprint = VmConfigFileStore.fingerprintOf(
      originalContent,
    );
    final lines = originalContent.isEmpty
        ? <String>[]
        : originalContent.split('\n');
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
    if (!mounted) return;
    final result = await QDialog.show<bool>(
      context,
      title: '$title — $currentVm',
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
                        .map((o) => DropdownMenuItem(value: o, child: Text(o)))
                        .toList(),
                    onChanged: (v) => controllers[e.key]!.text = v ?? '',
                  ),
          );
        }).toList(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.t('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(context.t('Save')),
        ),
      ],
    );
    if (result != true) return;
    for (final key in keys.keys) {
      final value = encodeVmValue(controllers[key]!.text);
      final re = RegExp('^${RegExp.escape(key)}="');
      var replaced = false;
      for (var i = 0; i < lines.length; i++) {
        if (re.hasMatch(lines[i])) {
          lines[i] = '$key="$value"';
          replaced = true;
          break;
        }
      }
      if (!replaced) lines.add('$key="$value"');
    }
    var content = '${lines.join('\n')}\n';
    // QGUI-X-004: the .conf may have been modified by Quickemu, another
    // editor or an external operation while this dialog was open. Never
    // overwrite silently — resolve via the shared 3-way merge dialog,
    // same contract as the raw config editor.
    final changedExternally = file.existsSync()
        ? VmConfigFileStore.fingerprint(confPath) != originalFingerprint
        : existedAtOpen; // deleted while editing is a conflict too
    if (changedExternally) {
      final disk = file.existsSync() ? await file.readAsString() : '';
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
            initialValues: {for (final k in keys.keys) k: controllers[k]!.text},
          );
      }
    }
    // Atomic commit (temp + verify + .bak + rename) under the conf
    // lock — a torn write must never corrupt the VM configuration,
    // and a concurrent quickgui-cli edit must not be clobbered.
    await VmConfigFileStore.writeAtomic(confPath, content);
    // Keep a migrated .toml in sync — the backend prefers it over .conf.
    if (File(confPath.replaceAll(RegExp(r'\.conf$'), '.toml')).existsSync()) {
      try {
        await _backend.migrateConfToToml(confPath);
      } catch (_) {
        // Backend without --migrate-conf support: the .conf still applies.
      }
    }
  }

  void _showProcessOutput(List<ProcResult> results, {String? command}) {
    final output = results
        .map((r) => '${r.stdout}${r.stderr}')
        .where((s) => s.trim().isNotEmpty)
        .join('\n')
        .trim();
    final anyFailed = results.any((r) => r.exitCode != 0);
    if (output.isEmpty && !anyFailed) {
      return;
    }
    var wrapLines = true;
    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          // stdout and stderr are labelled channels — not colour-coded
          // hints — and the exit code is explicit (QGUI-OUTPUT-001/002).
          const mono = TextStyle(fontFamily: 'monospace', fontSize: 12);
          return QDialog(
            title: context.t('Command output'),
            width: 640,
            trailing: IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: context.t('Toggle line wrap'),
              icon: Icon(
                wrapLines ? Icons.wrap_text : Icons.format_align_left,
                size: 20,
                semanticLabel: context.t('Toggle line wrap'),
              ),
              onPressed: () => setDialogState(() => wrapLines = !wrapLines),
            ),
            actions: [
              if (output.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(context.t('Copy')),
                  onPressed: () async {
                    await copyTextToClipboard(context, output);
                  },
                ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t('Dismiss')),
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (command != null) _commandChip(context, command, mono),
                if (wrapLines)
                  _outputSections(context, results, output, mono)
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: _outputSections(context, results, output, mono),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Labelled stdout/stderr channel blocks — the exit code is
  /// explicit, channels are labelled rather than colour-coded hints
  /// (QGUI-OUTPUT-001/002).
  List<Widget> _resultBody(
    BuildContext context,
    ProcResult r,
    TextStyle mono,
  ) => [
    if ('${r.stdout}'.trim().isNotEmpty) ...[
      const SizedBox(height: 4),
      Text(
        context.t('Standard output'),
        style: Theme.of(context).textTheme.labelSmall,
      ),
      SelectableText('${r.stdout}'.trim(), style: mono),
    ],
    if ('${r.stderr}'.trim().isNotEmpty) ...[
      const SizedBox(height: 4),
      Text(
        context.t('Standard error'),
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: Theme.of(context).colorScheme.error),
      ),
      SelectableText(
        '${r.stderr}'.trim(),
        style: mono.copyWith(color: Theme.of(context).colorScheme.error),
      ),
    ],
  ];

  /// Exit-code header plus channel body per result — multi-command
  /// runs (e.g. check + report) render each result as a collapsible
  /// block with failures staying open (VISTA-036).
  Widget _outputSections(
    BuildContext context,
    List<ProcResult> results,
    String output,
    TextStyle mono,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final r in results) ...[
          if (results.length > 1)
            Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(left: 12, bottom: 8),
                dense: true,
                visualDensity: VisualDensity.compact,
                initiallyExpanded: r.exitCode != 0,
                title: Text(
                  r.exitCode == 0
                      ? context.t('Exit code: 0 (success)')
                      : context.t(
                          'Exit code: {0} (failed)',
                          args: ['${r.exitCode}'],
                        ),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: r.exitCode == 0
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : Theme.of(context).colorScheme.error,
                  ),
                ),
                children: _resultBody(context, r, mono),
              ),
            )
          else ...[
            Text(
              r.exitCode == 0
                  ? context.t('Exit code: 0 (success)')
                  : context.t(
                      'Exit code: {0} (failed)',
                      args: ['${r.exitCode}'],
                    ),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: r.exitCode == 0
                    ? Theme.of(context).colorScheme.onSurfaceVariant
                    : Theme.of(context).colorScheme.error,
              ),
            ),
            ..._resultBody(context, r, mono),
          ],
        ],
        if (output.isEmpty) Text(context.t('The command produced no output.')),
      ],
    );
  }

  /// The exact invocation as a copyable chip — the user can paste it
  /// into a terminal to reproduce the run.
  Widget _commandChip(BuildContext context, String command, TextStyle mono) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tooltip(
        message: context.t('Copy command'),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () async {
            await copyTextToClipboard(context, command);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.terminal, size: 14),
                const SizedBox(width: 6),
                Flexible(child: SelectableText(command, style: mono)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Single structured editor for every conf surface (QGUI-ALLSET-006):
  /// the sectioned VmSettingsPage is pushed as a full route, with
  /// [section] filtering it to the domain group the menu named.
  void _openVmSettings(String currentVm, [String? section]) {
    final page = VmSettingsPage(vmName: currentVm, section: section);
    if (GoRouter.maybeOf(context) != null) {
      final query = section == null
          ? ''
          : '?section=${Uri.encodeComponent(section)}';
      context.push(
        '/machines/${Uri.encodeComponent(currentVm)}/settings$query',
      );
    } else {
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (context) => page));
    }
  }

  void _editVmSettings(String currentVm) => _openVmSettings(currentVm);
}
