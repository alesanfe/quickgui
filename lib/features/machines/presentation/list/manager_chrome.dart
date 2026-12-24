// App chrome: app-bar actions and the details pane. Same library,
// extension on _ManagerState (see manager_rows.dart for rationale).
// ignore_for_file: invalid_use_of_protected_member
part of 'manager.dart';

extension on _ManagerState {
  /// ACT-002: backend-link banner — shown when the refresh loop knows
  /// the backend is unreachable, a refresh threw, or completed cycles
  /// stopped landing (a hung call holds `_getVmsInFlight` and
  /// `_refreshedAt` ages past three poll intervals).
  Widget? _backendBanner() {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color, title, subtitle) = switch (_backendLink) {
      BackendLinkState.disconnected => (
        Icons.cloud_off_outlined,
        scheme.error,
        context.t('Cannot reach Quickemu'),
        context.t(
          'The backend is not responding — the list shows local files only and actions may fail',
        ),
      ),
      _ when _refreshError != null => (
        Icons.error_outline,
        scheme.error,
        context.t('Refresh failed'),
        _refreshError!,
      ),
      _
          when _refreshedAt != null &&
              clock.now().difference(_refreshedAt!) > managerStaleThreshold =>
        (
          Icons.schedule,
          scheme.tertiary,
          context.t('Updates paused'),
          context.t(
            'Last refresh: {0} — a backend call may be hanging',
            args: [_refreshedAt!.toLocal().toString().substring(11, 19)],
          ),
        ),
      // No refresh has ever completed — covers both a pending first
      // probe and a hang later in the first cycle; an empty list with
      // zero explanation is worse than a transient banner.
      _ when _refreshedAt == null => (
        Icons.hourglass_top,
        scheme.tertiary,
        context.t('Connecting to backend…'),
        context.t('Waiting for the first library refresh'),
      ),
      _ => (null, scheme.onSurface, '', ''),
    };
    if (icon == null) return null;
    return Material(
      color: color.withValues(alpha: 0.12),
      child: NoticeBanner(
        icon: icon,
        color: color,
        title: title,
        subtitle: subtitle,
        action: TextButton(onPressed: _getVms, child: Text(context.t('Retry'))),
      ),
    );
  }

  /// QGUI-P0-062: unavailable-pool banner — a registered pool whose
  /// directory cannot be read (unmounted drive, network mount down)
  /// hides its machines from the library. Surface that instead of
  /// letting the library look emptier than it is; the action opens
  /// the pool manager, where the registration can be removed or the
  /// mount problem understood.
  Widget? _unavailablePoolsBanner() {
    final pools = ref.watch(libraryPoolsProvider).asData?.value;
    if (pools == null) return null;
    final unavailable = [
      for (final pool in pools)
        if (!pool.available) pool,
    ];
    if (unavailable.isEmpty) return null;
    final scheme = Theme.of(context).colorScheme;
    final names = unavailable.map((pool) => pool.name).join(', ');
    return Material(
      color: scheme.tertiary.withValues(alpha: 0.12),
      child: NoticeBanner(
        icon: Icons.warning_amber_outlined,
        color: scheme.tertiary,
        title: unavailable.length == 1
            ? context.t('Storage pool unavailable: {0}', args: [names])
            : context.t(
                '{0} storage pools unavailable',
                args: ['${unavailable.length}'],
              ),
        subtitle: context.t(
          'Machines stored there are hidden until the location can be '
          'read again — nothing has been deleted',
        ),
        action: TextButton(
          onPressed: () => PoolManagerDialog.show(context),
          child: Text(context.t('Manage pools')),
        ),
      ),
    );
  }

  /// QGUI-P0-062: shadowed-duplicate banner — a machine name claimed
  /// in two pools resolves to the first one everywhere in the app,
  /// so the copies in later pools are unreachable by name. They are
  /// not lost data, but the user must learn they exist: renaming or
  /// moving one copy is the only way to reach both.
  Widget? _shadowedDuplicatesBanner() {
    final shadowed = ref.watch(shadowedLibraryVmsProvider).asData?.value;
    if (shadowed == null || shadowed.isEmpty) return null;
    final scheme = Theme.of(context).colorScheme;
    final names = shadowed.map((dup) => dup.name).toSet().join(', ');
    return Material(
      color: scheme.tertiary.withValues(alpha: 0.12),
      child: NoticeBanner(
        icon: Icons.copy_all_outlined,
        color: scheme.tertiary,
        title: shadowed.length == 1
            ? context.t('Duplicated machine name: {0}', args: [names])
            : context.t(
                '{0} duplicated machine names',
                args: ['${shadowed.length}'],
              ),
        subtitle: context.t(
          'The same name exists in more than one storage pool — only the copy in the first pool can be reached. Rename or move one copy to use both.',
        ),
        action: TextButton(
          onPressed: () => PoolManagerDialog.show(context),
          child: Text(context.t('Manage pools')),
        ),
      ),
    );
  }

  /// App-bar actions — select/view/tags/refresh/trash plus the
  /// responsive new-machine button and sort menu (compact modes keep
  /// the same actions as icon+tooltip, M-12).
  List<Widget> _appBarActions() {
    return [
      ResponsiveAppAction(
        icon: Icons.checklist,
        label: context.t('Select'),
        tooltip: context.t('Select multiple'),
        onPressed: () => setState(() {
          _selectionMode = !_selectionMode;
          if (!_selectionMode) _selection.clear();
        }),
      ),
      ResponsiveAppAction(
        icon: switch (_viewMode) {
          0 => Icons.view_list,
          1 => Icons.grid_view,
          2 => Icons.view_agenda_outlined,
          _ => Icons.table_rows_outlined,
        },
        label: context.t('View'),
        tooltip: switch (_viewMode) {
          0 => context.t('List view'),
          1 => context.t('Card view'),
          2 => context.t('Grid view'),
          _ => context.t('Table view'),
        },
        onPressed: _cycleViewMode,
      ),
      if (_viewMode == 3)
        ResponsiveAppAction(
          icon: Icons.view_column_outlined,
          label: context.t('Columns'),
          tooltip: context.t('Choose table columns'),
          onPressed: _pickTableColumns,
        ),
      ResponsiveAppAction(
        icon: Icons.refresh,
        label: context.t('Refresh'),
        tooltip: _refreshedAt == null
            ? context.t('Refresh')
            : context.t(
                'Last refreshed: {0}',
                args: [_refreshedAt!.toLocal().toString().substring(11, 19)],
              ),
        onPressed: _getVms,
      ),
      // Library-management actions live in a labelled overflow menu —
      // seven equal-weight toolbar buttons scanned as noise (UX
      // audit), while menu items keep their labels discoverable.
      if (context.prefersCompactControls)
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          tooltip: context.t('More'),
          onSelected: _moreAction,
          itemBuilder: _moreItems,
        )
      else
        PopupMenuButton<String>(
          tooltip: context.t('More'),
          onSelected: _moreAction,
          itemBuilder: _moreItems,
          child: TextButton.icon(
            onPressed: null,
            icon: const Icon(Icons.more_vert, size: 18),
            label: Text(context.t('More')),
          ),
        ),
      // At narrow widths or large text scales the labelled button
      // cannot fit next to the title and the other actions — fall
      // back to an icon with the same action and a tooltip.
      if (GoRouter.maybeOf(context) != null)
        if (context.prefersCompactControls)
          LabeledIconButton(
            icon: Icons.add,
            label: context.t('New machine'),
            onPressed: () => context.go('/create'),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton.icon(
              onPressed: () => context.go('/create'),
              icon: const Icon(Icons.add),
              label: Text(context.t('New machine')),
            ),
          ),
      if (context.prefersCompactControls)
        PopupMenuButton<String>(
          icon: const Icon(Icons.sort),
          tooltip: _vmSortLabel(),
          onSelected: _selectVmSort,
          itemBuilder: _vmSortMenuItems,
        )
      else
        PopupMenuButton<String>(
          tooltip: context.t('Sort machines'),
          onSelected: _selectVmSort,
          itemBuilder: _vmSortMenuItems,
          child: TextButton.icon(
            onPressed: null,
            icon: const Icon(Icons.sort, size: 18),
            label: Text(_vmSortLabel()),
          ),
        ),
    ];
  }

  /// QGUI-P0-012: human label for the active sort key — drives both
  /// the menu tooltip and the wide-mode button text.
  String _vmSortLabel() => switch (_vmSort) {
    'running' => context.t('Sort: running first'),
    'os' => context.t('Sort: by OS'),
    'ram' => context.t('Sort: by RAM'),
    'cpu' => context.t('Sort: by CPU cores'),
    'disk' => context.t('Sort: by disk size'),
    'modified' => context.t('Sort: recently modified'),
    _ => context.t('Sort: by name'),
  };

  List<PopupMenuEntry<String>> _vmSortMenuItems(BuildContext context) => [
    for (final key in vmSortKeys)
      PopupMenuItem(value: key, child: Text(_vmSortItemLabel(key))),
  ];

  String _vmSortItemLabel(String key) => switch (key) {
    'running' => context.t('Running first'),
    'os' => context.t('Sort by OS'),
    'ram' => context.t('Sort by RAM'),
    'cpu' => context.t('Sort by CPU cores'),
    'disk' => context.t('Sort by disk size'),
    'modified' => context.t('Recently modified'),
    'created' => context.t('Recently added'),
    'lastused' => context.t('Recently used'),
    'verified' => context.t('Recently boot-tested'),
    _ => context.t('Sort by name'),
  };

  void _selectVmSort(String key) {
    if (!vmSortKeys.contains(key)) return;
    setState(() => _vmSort = key);
    unawaited(
      _prefs
          .set(prefVmSort, key)
          // Best-effort persist — a prefs write failure must not
          // escape the menu callback.
          .catchError((_) {}),
    );
  }

  /// QGUI-P0-012: the sort survives detail navigation and restarts.
  /// An unknown stored key degrades to name order rather than
  /// resurrecting a retired sort mode.
  Future<void> _loadVmSort() async {
    final String? stored;
    try {
      stored = await _prefs.getAs<String>(prefVmSort);
    } catch (_) {
      return; // prefs read failed — keep the default
    }
    if (!mounted) return;
    final key = stored;
    if (key == null || !vmSortKeys.contains(key)) return;
    setState(() => _vmSort = key);
  }

  /// QGUI-P0-052: the view mode survives restarts like the sort does.
  /// Out-of-range values (a future build adding modes, a hand-edited
  /// store) degrade to the list — the densest safe default.
  Future<void> _loadViewMode() async {
    final int? stored;
    try {
      stored = await _prefs.getAs<int>(prefVmViewMode);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final mode = stored;
    if (mode == null || mode < 0 || mode > 3) return;
    setState(() => _viewMode = mode);
  }

  void _cycleViewMode() {
    final next = (_viewMode + 1) % 4;
    setState(() => _viewMode = next);
    unawaited(_prefs.set(prefVmViewMode, next).catchError((_) {}));
  }

  /// Overflow-menu dispatcher for the library-management actions
  /// grouped under "More" (tags / collection / trash).
  void _moreAction(String value) {
    switch (value) {
      case 'tags':
        final vm = _selectedVm;
        if (vm != null) _editTags([vm]);
      case 'collection':
        unawaited(_createCollection());
      case 'trash':
        _showTrash();
    }
  }

  List<PopupMenuEntry<String>> _moreItems(BuildContext context) => [
    PopupMenuItem(
      value: 'tags',
      // Same disabled affordance as the former toolbar button — a
      // greyed menu entry still advertises the feature exists.
      enabled: _selectedVm != null,
      child: _menuRow(Icons.label_outline, context.t('Edit tags')),
    ),
    PopupMenuItem(
      value: 'collection',
      child: _menuRow(
        Icons.create_new_folder_outlined,
        context.t('New collection'),
      ),
    ),
    PopupMenuItem(
      value: 'trash',
      child: _menuRow(Icons.delete_outline, context.t('Trash')),
    ),
  ];

  Widget _menuRow(IconData icon, String label) => Row(
    children: [Icon(icon, size: 18), const SizedBox(width: 12), Text(label)],
  );

  /// Split view — VM list on the left, the persistent details pane
  /// for [vm] on the right (VISTA S-01).
  Widget _detailsPane(String vm) {
    final state = _vmStates[vm] ?? 'stopped';
    final active = state == 'running' || state == 'paused';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 5, child: _buildVmList()),
        const VerticalDivider(width: 1),
        Expanded(
          flex: 6,
          child: VmDetailsPane(
            name: vm,
            state: state,
            conf: _vmDetails[vm] ?? const {},
            probe: ref.read(hostProbeProvider),
            vmDir: _vmDir(vm),
            workingDir: ref.read(workingDirectoryProvider),
            onStart: active ? null : () => _startVm(vm),
            onStop: active ? () => _stopVm(vm) : null,
            onOpenDetails: GoRouter.maybeOf(context) == null
                ? null
                : () => context.push('/machines/${Uri.encodeComponent(vm)}'),
            onConfigure: () {
              if (GoRouter.maybeOf(context) != null) {
                context.push('/machines/${Uri.encodeComponent(vm)}/settings');
              } else {
                _editVmSettings(vm);
              }
            },
            onSnapshots: () => showSnapshotsDialog(
              context,
              vm: vm,
              confPath: _vmConfFiles[vm] ?? '$vm.conf',
            ),
            onDelete: () => _confirmDeleteVm(context, vm),
            onConsole: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => VmConsolePage(
                  vm: vm,
                  // Pool-resolved absolute conf — a pooled VM's runtime
                  // dir lives next to its conf, not in the primary pool.
                  confPath: _confAbsOf(vm),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
