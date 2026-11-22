// Extension members on _ManagerState are part of the same library, but
// `setState` is @protected on State and the analyzer does not treat
// extension code as State instance members. The split is mechanical —
// calls behave exactly as before.
// ignore_for_file: invalid_use_of_protected_member
part of 'manager.dart';

extension on _ManagerState {
  /// Short elapsed label for the in-progress chip: '12 s' under a
  /// minute, '3 min' above it.
  /// Warn chip when the VM journal recorded crashes or failed
  /// operations in the last 24 h — the journal is read once per
  /// library refresh, not tailed (QG-023/QG-041).
  Widget _journalBadge(String vm) {
    final issues = ref.watch(vmRecentIssuesProvider(vm)).asData?.value ?? 0;
    if (issues == 0) return const SizedBox.shrink();
    return Tooltip(
      message: context.t(
        '{0} journal event(s) need attention (24 h).',
        args: ['$issues'],
      ),
      child: Icon(
        Icons.warning_amber,
        size: 18,
        color: Theme.of(context).colorScheme.error,
      ),
    );
  }

  /// Compact chip for a connection endpoint — the label says which
  /// protocol, tapping copies the port to the clipboard.

  List<Widget> _buildRow(String currentVm, Color buttonColor) {
    final bool active = _activeVms.containsKey(currentVm);
    final bool sshy = _sshVms.contains(currentVm);
    final bool newVM = _newVmNames.contains(currentVm);
    // MACH-03: per-VM busy state — only this row shows the operation in
    // progress and locks its lifecycle actions, other rows stay usable.
    final busyOp = ref.watch(busyOperationProvider(currentVm));

    VmInfo vmInfo = VmInfo();
    String connectInfo = '';
    if (active) {
      vmInfo = _activeVms[currentVm]!;
      if (vmInfo.spicePort != null) {
        connectInfo += '${context.t('SPICE port')}: ${vmInfo.spicePort!} ';
      }
      if (vmInfo.sshPort != null && _terminalEmulator != null) {
        connectInfo += '${context.t('SSH port')}: ${vmInfo.sshPort!} ';
        _detectSsh(int.tryParse(vmInfo.sshPort!) ?? 0).then((sshRunning) {
          if (sshRunning && !sshy) {
            setState(() {
              _sshVms.add(currentVm);
            });
          } else if (!sshRunning && sshy) {
            setState(() {
              _sshVms.remove(currentVm);
            });
          }
        });
      }
      for (final extra in vmInfo.other) {
        connectInfo += '$extra ';
      }
    }
    // Decorative — the VM name text announces the machine; OsIcon
    // resolves -variant stems and falls back to a letter avatar.
    final osIcon = OsIcon(code: currentVm, icons: ref.read(osIconsProvider));
    return <Widget>[
      ListTile(
        selected: currentVm == _selectedVm,
        isThreeLine: _cards,
        onLongPress: () => _editTags([currentVm]),
        onTap: () {
          if (!context.isExpandedUp && GoRouter.maybeOf(context) != null) {
            context.push('/machines/${Uri.encodeComponent(currentVm)}');
          } else {
            setState(() => _selectedVm = currentVm);
          }
        },
        leading: _selectionMode
            ? Checkbox(
                value: _selection.contains(currentVm),
                onChanged: (value) => setState(() {
                  if (value == true) {
                    _selection.add(currentVm);
                  } else {
                    _selection.remove(currentVm);
                  }
                }),
              )
            : _rowLeading(currentVm, osIcon),
        // Live region so screen readers announce VM state transitions
        // (e.g. stopped → running) as the row updates.
        subtitle: _rowSubtitle(currentVm, busyOp),
        title: Row(
          children: [
            Flexible(child: Text(currentVm, overflow: TextOverflow.ellipsis)),
            if (_isTemplate(currentVm))
              Tooltip(
                message: context.t('Template'),
                child: Icon(
                  Icons.inventory_2_outlined,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: context.t('Favourite'),
              icon: Icon(
                (ref.watch(vmTagsProvider)[currentVm] ?? const <String>[])
                        .contains('_favorite')
                    ? Icons.star
                    : Icons.star_border,
                size: 18,
                semanticLabel: context.t('Favourite'),
              ),
              onPressed: () {
                final tags = ref.read(vmTagsProvider.notifier);
                unawaitedLogged(
                  tags.tagsFor(currentVm).contains('_favorite')
                      ? tags.removeTag(currentVm, '_favorite')
                      : tags.addTag(currentVm, '_favorite'),
                  AppLog.preferences,
                  'toggle favorite $currentVm',
                );
              },
            ),
            if (_cards) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${_vmDetails[currentVm]?['cpu_cores'] ?? '—'} CPU · ${_vmDetails[currentVm]?['ram'] ?? '—'} RAM',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
            if (newVM) const NewVmTag() else const SizedBox.shrink(),
            // STO-04: pool chip — only when the conf lives outside the
            // primary working directory, so it appears exactly when it
            // carries information.
            if (path.dirname(_confAbsOf(currentVm)) !=
                ref.read(workingDirectoryProvider))
              Tooltip(
                message: path.dirname(_confAbsOf(currentVm)),
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  label: Text(
                    path.basename(path.dirname(_confAbsOf(currentVm))),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
            if (File(path.join(_vmDir(currentVm), 'virtio-win.iso'))
                    .existsSync() ||
                File(path.join(_vmDir(currentVm), 'unattended.iso'))
                    .existsSync())
              Tooltip(
                message: context.t(
                  'VirtIO drivers / unattended install present',
                ),
                child: const Icon(Icons.download_done, size: 18),
              ),
            _journalBadge(currentVm),
          ],
        ),
        trailing: Opacity(
          // Busy rows read as busy: disabled buttons kept their custom
          // colours, so the action strip dims as a whole while the VM
          // has an operation in flight (VISTA-037).
          opacity: busyOp != null ? 0.45 : 1,
          child: _rowActions(
            currentVm,
            active: active,
            busyOp: busyOp,
            buttonColor: buttonColor,
            vmInfo: vmInfo,
            connectInfo: connectInfo,
            sshy: sshy,
          ),
        ),
      ),
      if (connectInfo.isNotEmpty)
        _connectTile(currentVm, vmInfo, connectInfo, sshy, buttonColor),
      const Divider(),
    ];
  }

  /// ORG-06: compact grid tile — thumbnail/icon, name, state, specs
  /// and the same action menu as list rows. Fixed width so Wrap can
  /// lay out however many fit; selection mode swaps the leading
  /// affordance for a checkbox like the list rows do.
  Widget _gridTile(String currentVm, Color buttonColor) {
    final active = _activeVms.containsKey(currentVm);
    final busyOp = ref.watch(busyOperationProvider(currentVm));
    final vmInfo = active ? _activeVms[currentVm]! : VmInfo();
    final connectInfo = active
        ? [
            if (vmInfo.spicePort != null)
              '${context.t('SPICE port')}: ${vmInfo.spicePort!}',
            if (vmInfo.sshPort != null)
              '${context.t('SSH port')}: ${vmInfo.sshPort!}',
            ...vmInfo.other,
          ].join(' ')
        : '';
    final osIcon = OsIcon(code: currentVm, icons: ref.read(osIconsProvider));
    final selected = currentVm == _selectedVm;
    return SizedBox(
      width: 220,
      child: Card(
        elevation: selected ? 2 : 0,
        color: selected
            ? Theme.of(context).colorScheme.secondaryContainer
            : null,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onLongPress: () => _editTags([currentVm]),
          onTap: () {
            if (!context.isExpandedUp && GoRouter.maybeOf(context) != null) {
              context.push('/machines/${Uri.encodeComponent(currentVm)}');
            } else {
              setState(() => _selectedVm = currentVm);
            }
          },
          child: Opacity(
            opacity: busyOp != null ? 0.45 : 1,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (_selectionMode)
                        Checkbox(
                          value: _selection.contains(currentVm),
                          onChanged: (value) => setState(() {
                            if (value == true) {
                              _selection.add(currentVm);
                            } else {
                              _selection.remove(currentVm);
                            }
                          }),
                        )
                      else
                        _rowLeading(currentVm, osIcon),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              currentVm,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            _gridStateLabel(currentVm),
                          ],
                        ),
                      ),
                      _journalBadge(currentVm),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_vmDetails[currentVm]?['cpu_cores'] ?? '—'} CPU · ${_vmDetails[currentVm]?['ram'] ?? '—'} RAM',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  _userTagBadges(currentVm),
                  _catalogTagBadges(currentVm),
                  if (busyOp != null)
                    Text(
                      operationKindLabel(context, busyOp.kind),
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (!active)
                        reasonedIconButton(
                          context: context,
                          icon: Icons.play_arrow_outlined,
                          color: buttonColor,
                          tooltip: context.t('Start the virtual machine'),
                          semanticLabel: context.t('Start the virtual machine'),
                          disabledReason: context.t(
                            'An operation is in progress',
                          ),
                          onPressed: busyOp != null
                              ? null
                              : () => _startVm(currentVm),
                        )
                      else
                        reasonedIconButton(
                          context: context,
                          icon: Icons.stop_circle,
                          color: Colors.red,
                          tooltip: context.t(
                            'Shut down or stop the virtual machine',
                          ),
                          semanticLabel: 'Stop',
                          disabledReason: context.t(
                            'An operation is in progress',
                          ),
                          onPressed: busyOp != null
                              ? null
                              : () => _stopVm(currentVm),
                        ),
                      VmActionsMenu(
                        icon: Icon(
                          Icons.more_vert,
                          semanticLabel: context.t('More actions'),
                        ),
                        tooltip: context.t('More actions'),
                        constraints: const BoxConstraints(maxHeight: 560),
                        onSelected: (choice) =>
                            _vmMenuAction(currentVm, choice),
                        itemBuilder: (context) => _vmMenuItems(
                          context,
                          currentVm,
                          active: active,
                          vmInfo: vmInfo,
                          connectInfo: connectInfo,
                          sshy: _sshVms.contains(currentVm),
                          buttonColor: buttonColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _gridStateLabel(String vm) {
    return Semantics(
      liveRegion: true,
      child: Text(
        switch (_vmStates[vm] ?? 'stopped') {
          'running' => context.t('Running'),
          'paused' => context.t('Paused'),
          'stale' => context.t('Stale (process exited unexpectedly)'),
          _ => context.t('Stopped'),
        },
        style: TextStyle(
          fontSize: 12,
          color: switch (_vmStates[vm]) {
            'running' => Colors.green,
            'paused' => Theme.of(context).colorScheme.tertiary,
            'stale' => Theme.of(context).colorScheme.error,
            _ => Theme.of(context).colorScheme.onSurfaceVariant,
          },
        ),
      ),
    );
  }

  /// Row subtitle: state label + (list-mode) CPU/RAM line + busy-op
  /// indicator. Live region so screen readers announce state
  /// transitions (stopped → running) as the row updates.
  /// Leading widget: live thumbnail when a screendump exists for the
  /// VM (S-11), else the OS icon, else the generic computer glyph.
  Widget _rowLeading(String vm, Widget osIcon) {
    final thumb = ref.watch(
      vmThumbnailProvider((
        vm: vm,
        conf: _confOf(vm),
        running: _activeVms.containsKey(vm),
      )),
    );
    final img = thumb.whenData((v) => v).value;
    if (img == null) return osIcon;
    return Tooltip(
      message: context.t('Last known console frame'),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: RawImage(image: img, width: 48, height: 32, fit: BoxFit.cover),
      ),
    );
  }

  /// UX-003: user tags as compact chips — same cap as the catalog
  /// badges, coloured by the deterministic [tagColor] so the two
  /// namespaces never read as the same thing.
  Widget _userTagBadges(String currentVm) {
    final tags =
        (ref.watch(vmTagsProvider)[currentVm] ?? const <String>[])
            .where((t) => t != '_favorite')
            .toList()
          ..sort();
    if (tags.isEmpty) return const SizedBox.shrink();
    const max = 3;
    final extra = tags.length - max;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        spacing: 4,
        children: [
          for (final tag in tags.take(max))
            Tooltip(
              message: context.t('Your tag — editable via Edit tags'),
              child: Chip(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                avatar: CircleAvatar(backgroundColor: tagColor(tag), radius: 4),
                label: Text(tag, style: const TextStyle(fontSize: 10)),
              ),
            ),
          if (extra > 0)
            Text('+$extra', style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }

  /// Backend-declared `catalog_tags` as compact chips — capped so a
  /// row stays one line tall; the tooltip carries the translated label.
  Widget _catalogTagBadges(String currentVm) {
    final tags = parseCatalogTags(
      _vmDetails[currentVm]?['catalog_tags'],
    ).toList()..sort();
    if (tags.isEmpty) return const SizedBox.shrink();
    const max = 3;
    final extra = tags.length - max;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        spacing: 4,
        children: [
          for (final tag in tags.take(max))
            Tooltip(
              message: catalogTagLabel(context, tag),
              child: Chip(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                label: Text(tag, style: const TextStyle(fontSize: 10)),
              ),
            ),
          if (extra > 0)
            Text('+$extra', style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }

  Widget _rowSubtitle(String currentVm, AppOperation? busyOp) {
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            switch (_vmStates[currentVm] ?? 'stopped') {
              'running' => context.t('Running'),
              'paused' => context.t('Paused'),
              'stale' => context.t('Stale (process exited unexpectedly)'),
              _ => context.t('Stopped'),
            },
            style: TextStyle(
              fontSize: 12,
              color: switch (_vmStates[currentVm]) {
                'running' => Colors.green,
                'paused' => Theme.of(context).colorScheme.tertiary,
                'stale' => Theme.of(context).colorScheme.error,
                _ => Theme.of(context).colorScheme.onSurfaceVariant,
              },
            ),
          ),
          // D-3: card mode shows the same line in the title row —
          // list mode surfaces it under the state.
          if (!_cards)
            Text(
              '${_vmDetails[currentVm]?['cpu_cores'] ?? '—'} CPU · ${_vmDetails[currentVm]?['ram'] ?? '—'} RAM',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          _userTagBadges(currentVm),
          _catalogTagBadges(currentVm),
          if (busyOp != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              // The running operation is tappable: it jumps to the
              // Activity centre where its progress/output lives.
              child: Tooltip(
                message: context.t('Open Activity'),
                child: InkWell(
                  onTap: GoRouter.maybeOf(context) != null
                      ? () => context.go('/activity')
                      : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The label text already announces
                      // 'X in progress' — the spinner is decor.
                      const ExcludeSemantics(
                        child: SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        // Elapsed time answers "is it stuck?" at a
                        // glance — a clone at 3 s and one at 3 min
                        // read very differently (VISTA-037).
                        context.t(
                          '{0} in progress · {1}',
                          args: [
                            operationKindLabel(context, busyOp.kind),
                            _elapsed(context, busyOp.startedAt),
                          ],
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.open_in_new,
                        size: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Row action strip: state indicator / start / stop / pause-resume /
  /// overflow menu. MACH-02: a running VM shows a state icon, not a
  /// disabled play button; M-03: disabled actions carry their reason.
  Widget _rowActions(
    String currentVm, {
    required bool active,
    required AppOperation? busyOp,
    required Color buttonColor,
    required VmInfo vmInfo,
    required String connectInfo,
    required bool sshy,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (active)
          Tooltip(
            message: context.t('Running'),
            child: Semantics(
              label: context.t('Running'),
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Icon(
                  Icons.play_circle_filled,
                  color: Colors.green,
                  size: 22,
                ),
              ),
            ),
          )
        else
          reasonedIconButton(
            context: context,
            icon: Icons.play_arrow_outlined,
            color: buttonColor,
            tooltip: context.t('Start the virtual machine'),
            // Localized — a hardcoded English label announces
            // the wrong language under es/de/etc.
            semanticLabel: context.t('Start the virtual machine'),
            disabledReason: context.t('An operation is in progress'),
            onPressed: busyOp != null ? null : () => _startVm(currentVm),
          ),
        reasonedIconButton(
          context: context,
          icon: active ? Icons.stop_circle : Icons.stop_circle_outlined,
          color: active ? Colors.red : null,
          tooltip: context.t('Shut down or stop the virtual machine'),
          semanticLabel: active ? 'Stop' : 'Not running',
          disabledReason: !active
              ? context.t('Available while the VM is running')
              : context.t('An operation is in progress'),
          onPressed: !active || busyOp != null
              ? null
              : () => _stopVm(currentVm),
        ),
        if (active)
          IconButton(
            icon: Icon(
              _vmStates[currentVm] == 'paused'
                  ? Icons.play_circle_outline
                  : Icons.pause_circle_outline,
              // Pause/resume uses the same tertiary colour as the
              // 'Paused' state label — semantic, not decorative.
              color: Theme.of(context).colorScheme.tertiary,
              semanticLabel: _vmStates[currentVm] == 'paused'
                  ? context.t('Resume')
                  : context.t('Pause'),
            ),
            tooltip: _vmStates[currentVm] == 'paused'
                ? context.t('Resume the virtual machine')
                : context.t('Pause the virtual machine'),
            onPressed: busyOp != null ? null : () => _pauseResumeVm(currentVm),
          ),
        VmActionsMenu(
          icon: Icon(Icons.more_vert, semanticLabel: context.t('More actions')),
          tooltip: context.t('More actions'),
          // Keep the menu inside the window: with ~17 items it exceeds
          // 800px and traps "Delete" below the fold.
          constraints: const BoxConstraints(maxHeight: 560),
          onSelected: (choice) => _vmMenuAction(currentVm, choice),
          itemBuilder: (context) => _vmMenuItems(
            context,
            currentVm,
            active: active,
            vmInfo: vmInfo,
            connectInfo: connectInfo,
            sshy: sshy,
            buttonColor: buttonColor,
          ),
        ),
      ],
    );
  }

  /// Connection tile: SPICE/SSH port chips + connect buttons (the SSH
  /// button carries its username dialog inline).
  Widget _connectTile(
    String currentVm,
    VmInfo vmInfo,
    String connectInfo,
    bool sshy,
    Color buttonColor,
  ) {
    return ListTile(
      // Connection endpoints as chips — tapping copies the port so
      // it can be pasted into a viewer/terminal.
      title: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (vmInfo.spicePort != null) CopyChip('SPICE', vmInfo.spicePort!),
          if (vmInfo.sshPort != null) CopyChip('SSH', vmInfo.sshPort!),
          for (final extra in vmInfo.other)
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text(extra, style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          reasonedIconButton(
            context: context,
            icon: Icons.monitor,
            color: (_spicy && vmInfo.spicePort != null) ? buttonColor : null,
            semanticLabel: context.t('Connect display with SPICE'),
            tooltip: context.t('Connect display with SPICE'),
            disabledReason: !_spicy
                ? context.t('SPICE client not found')
                : context.t('No SPICE display on this VM'),
            onPressed: !_spicy || vmInfo.spicePort == null
                ? null
                : () {
                    unawaitedLogged(
                      _backend.launchSpiceViewer(vmInfo.spicePort!),
                      AppLog.vmLifecycle,
                      'spice viewer :${vmInfo.spicePort!}',
                    );
                  },
          ),
          _sshButton(currentVm, vmInfo, sshy, buttonColor),
        ],
      ),
    );
  }

  /// SSH connect button — SVG icon so it carries its own DisabledReason
  /// wrapper (reasonedIconButton only covers IconData icons).
  Widget _sshButton(
    String currentVm,
    VmInfo vmInfo,
    bool sshy,
    Color buttonColor,
  ) {
    final button = IconButton(
      icon: SvgPicture.asset(
        'assets/images/console.svg',
        semanticsLabel: context.t('Connect with SSH'),
        colorFilter: ColorFilter.mode(
          sshy ? buttonColor : Colors.grey,
          BlendMode.srcIn,
        ),
      ),
      tooltip: !sshy
          ? context.t('SSH server not detected on guest')
          : _terminalEmulator == null
          ? context.t('No terminal emulator found')
          : context.t('Connect with SSH'),
      onPressed: !sshy || _terminalEmulator == null
          ? null
          : () async {
              // Shared SSH flow (QG-051 + GUEST-06): target picker,
              // per-VM credential profile, test/connect. Replaces the
              // old username-only inline dialog.
              final confPath = _confAbsOf(currentVm);
              await showSshConnectDialog(
                context,
                backend: _backend,
                prefs: _prefs,
                vm: currentVm,
                confPath: confPath,
                sshPort: vmInfo.sshPort!,
                terminalEmulator: _terminalEmulator!,
                guestAddresses:
                    ref.read(guestIpProvider(confPath)).asData?.value.ipv4 ??
                    const [],
              );
            },
    );
    if (!sshy || _terminalEmulator == null) {
      return DisabledReason(
        reason: !sshy
            ? context.t('SSH server not detected on guest')
            : context.t('No terminal emulator found'),
        child: button,
      );
    }
    return button;
  }
}
