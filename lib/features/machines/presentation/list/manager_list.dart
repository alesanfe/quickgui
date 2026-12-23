// List chrome for the VM manager: list container, header, search,
// tag filters, selection toolbar and empty state. Same library,
// extension on _ManagerState (see manager_rows.dart for rationale).
// ignore_for_file: invalid_use_of_protected_member
part of 'manager.dart';

/// ORG-07: deterministic colour per tag name — stable across
/// sessions with no extra persistence; the palette sits on the
/// accent-safe Material 2014 swatch range.
Color tagColor(String tag) {
  const palette = [
    Color(0xFF4CAF50),
    Color(0xFF2196F3),
    Color(0xFFFF9800),
    Color(0xFF9C27B0),
    Color(0xFF00BCD4),
    Color(0xFFE91E63),
    Color(0xFF8BC34A),
    Color(0xFF3F51B5),
    Color(0xFFFF5722),
    Color(0xFF009688),
  ];
  var h = 0;
  for (final unit in tag.codeUnits) {
    h = (h * 31 + unit) & 0x7fffffff;
  }
  return palette[h % palette.length];
}

/// QG-045: foreground that stays readable on [fill]. The 0.179 pivot
/// is the luminance where black-on and white-on cross (≈4.58:1 either
/// way) — better than Material's brightness estimate, which leaves
/// mid-tones like green-500 under 3:1 with white text.
Color onTagColor(Color fill) =>
    fill.computeLuminance() > 0.179 ? Colors.black : Colors.white;

/// The deterministic tag dot. A swatch whose luminance bucket matches
/// the surface is invisible against it — cyan and lime dots vanish on
/// a light theme, indigo on a dark one — so those get a thin rim in
/// the contrasting luminance (QG-045).
Widget tagAvatar(BuildContext context, String tag, {double radius = 5}) {
  final c = tagColor(tag);
  final s = Theme.of(context).colorScheme.surface;
  final (hi, lo) = c.computeLuminance() > s.computeLuminance()
      ? (c.computeLuminance(), s.computeLuminance())
      : (s.computeLuminance(), c.computeLuminance());
  final lowContrast = (hi + 0.05) / (lo + 0.05) < 3.0;
  return Container(
    width: radius * 2,
    height: radius * 2,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: c,
      border: lowContrast ? Border.all(color: onTagColor(c)) : null,
    ),
  );
}

extension on _ManagerState {
  String _elapsed(BuildContext context, DateTime startedAt) {
    final s = clock.now().difference(startedAt).inSeconds;
    if (s < 60) return context.t('{0} s', args: ['$s']);
    return context.t('{0} min', args: ['${s ~/ 60}']);
  }

  /// BUG-001/PERF-002: the VM inventory is virtualized — headers,
  /// group headers and rows are flattened into [_VmListEntry] items
  /// and only visible rows are built (with their per-row provider
  /// subscriptions). 5 000 machines no longer means 5 000 eager
  /// ListTiles; filtering stays O(n) on cheap strings, debounced.
  Widget _buildVmList() {
    final Color buttonColor = Theme.of(context).colorScheme.primary;
    final headers = <Widget>[];
    if (!_hasKvm) {
      headers.add(
        Card(
          color: Theme.of(context).colorScheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              context.t(
                'Hardware virtualisation (/dev/kvm) is not available; VMs will run slowly.',
              ),
            ),
          ),
        ),
      );
    }
    headers.addAll([
      _listHeader(),
      const Divider(thickness: 2),
      _searchField(),
    ]);
    final tags = ref.watch(vmTagsProvider);
    // UX-003: user tags and backend-declared `catalog_tags` are
    // different namespaces — user tags are editable, catalog tags are
    // read-only metadata. Keep them as separate sets so the filter
    // chips can mark which is which instead of silently merging.
    final userTags = {for (final values in tags.values) ...values}
      ..remove('_favorite');
    final catalogTags = {
      for (final vm in _currentVms)
        ...parseCatalogTags(_vmDetails[vm]?['catalog_tags']),
    };
    final allTags = {...userTags, ...catalogTags};
    headers.add(_filterChips(userTags, catalogTags, allTags));
    headers.add(const SizedBox(height: 12));
    if (_selectionMode) {
      headers.add(_selectionToolbar());
    }
    if (_currentVms.isEmpty) {
      headers.add(_emptyState());
    }
    final needle = _vmFilter.toLowerCase();
    final filteredVms = _currentVms.where((vm) {
      final vmTags = tags[vm] ?? const <String>[];
      final catalogTags = parseCatalogTags(_vmDetails[vm]?['catalog_tags']);
      final state = _vmStates[vm] ?? 'stopped';
      final text =
          '$vm ${vmTags.join(' ')} ${catalogTags.join(' ')} '
                  '${_vmDetails[vm]?['guest_os'] ?? ''}'
              .toLowerCase();
      final matchesState = switch (_statusFilter) {
        'all' => true,
        'favorite' => vmTags.contains('_favorite'),
        'new' => _newVmNames.contains(vm),
        // QGUI-P0-011 firmware taxonomy: quickemu treats a missing
        // boot key as EFI (the conf editor labels it exactly that),
        // so absent means UEFI here rather than "unknown".
        'uefi' => (_vmDetails[vm]?['boot'] ?? 'efi') != 'legacy',
        'bios' => _vmDetails[vm]?['boot'] == 'legacy',
        // QGUI-P0-011 boot-verdict taxonomy: the newest evidence wins
        // (catalog probe or user verification boot); a machine whose
        // conf changed after the test carries a *stale* verdict —
        // bootable then is not proof of bootable now.
        'bootok' =>
          _vmBootEvidence[vm]?.verdict == BootEvidenceVerdict.verified,
        'bootnone' => !_vmBootEvidence.containsKey(vm),
        'bootfw' =>
          _vmBootEvidence[vm]?.verdict == BootEvidenceVerdict.firmwareOnly,
        'bootstale' => _vmBootEvidence[vm]?.isStale(_vmModified[vm]) ?? false,
        _ => state == _statusFilter,
      };
      return text.contains(needle) &&
          matchesState &&
          (_tagFilter == null ||
              vmTags.contains(_tagFilter) ||
              catalogTags.contains(_tagFilter));
    }).toList();
    if (_currentVms.isNotEmpty && filteredVms.isEmpty) {
      headers.add(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(context.t('No machines match these filters')),
        ),
      );
    }
    // QGUI-P0-012: every sort key falls back to a name comparison on
    // ties (deterministic despite List.sort instability) and machines
    // missing the sorted value go last inside their group.
    sortVmNames(
      filteredVms,
      _vmSort,
      isRunning: (vm) => _activeVms.containsKey(vm),
      confOf: (vm) => _vmDetails[vm] ?? const {},
      modifiedOf: (vm) => _vmModified[vm],
      createdOf: (vm) => _vmCreated[vm],
      lastUsedOf: (vm) => _vmLastUsed[vm],
      verifiedOf: (vm) => _vmBootEvidence[vm]?.testedAt,
    );

    // QG-032 — when any visible VM carries a `group:name` tag, section
    // the list by collection (collapsible, state kept per name);
    // ungrouped machines sort last. Declared-but-empty collections
    // still render so they can receive drag & drop targets.
    final grouped = groupMachines(
      filteredVms,
      tags,
      declared: ref.watch(vmCollectionsProvider),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // ORG-06 grid: tile width is fixed (220) + 8 spacing, so the
        // column count derives from the padded content width.
        final gridColumns = _viewMode == 2
            ? _gridColumnsFor(constraints.maxWidth)
            : 1;
        final entries = _buildEntries(headers, grouped, gridColumns);
        if (_viewMode == 3) {
          entries.insert(0, _VmWidgetEntry(_tableHeader()));
        }
        return ListView.builder(
          padding: const EdgeInsets.all(16.0),
          itemCount: entries.length,
          itemBuilder: (context, index) =>
              _entryWidget(entries[index], buttonColor),
        );
      },
    );
  }

  /// Columns that fit in [width] for the fixed 220 px grid tiles.
  static int _gridColumnsFor(double width) {
    final cols = ((width - 32 + 8) / 228).floor();
    return cols < 1 ? 1 : cols;
  }

  /// Flattens headers + grouped VMs into lazily-built entries. Grid
  /// mode chunks each group's VMs into rows of [gridColumns] so a
  /// Wrap never materializes thousands of tiles at once; the last
  /// chunk of each group drops the inter-row gap exactly like the
  /// old single-Wrap layout did.
  List<_VmListEntry> _buildEntries(
    List<Widget> headers,
    Map<String?, List<String>> grouped,
    int gridColumns,
  ) {
    final entries = <_VmListEntry>[for (final h in headers) _VmWidgetEntry(h)];
    void addVmEntries(Iterable<String> vms) {
      if (_viewMode == 2) {
        final list = vms.toList(growable: false);
        for (var i = 0; i < list.length; i += gridColumns) {
          final end = i + gridColumns;
          entries.add(
            _VmGridEntry(
              list.sublist(i, end > list.length ? list.length : end),
              padBottom: end < list.length,
            ),
          );
        }
        return;
      }
      for (final vm in vms) {
        entries.add(_viewMode == 3 ? _VmTableRowEntry(vm) : _VmRowEntry(vm));
      }
    }

    if (!grouped.keys.any((key) => key != null)) {
      addVmEntries(grouped[null] ?? const []);
    } else {
      for (final entry in grouped.entries) {
        final collection = entry.key;
        if (collection != null) {
          // S-10: `group:a/b` tags nest — indent per depth and show
          // only the leaf segment; collapse state persists per path.
          entries.add(
            _VmGroupEntry(
              collection: collection,
              vms: entry.value,
              depth: '/'.allMatches(collection).length,
            ),
          );
          if (!_collapsedGroups.contains(collection)) {
            addVmEntries(entry.value);
          }
        } else {
          addVmEntries(entry.value);
        }
      }
      // Drag & drop target to ungroup — only visible while dragging
      // so the list keeps its normal shape otherwise.
      if (_draggingVm != null) entries.add(const _VmDropZoneEntry());
    }
    return entries;
  }

  /// Builds one flattened entry — only called for visible rows.
  Widget _entryWidget(_VmListEntry entry, Color buttonColor) {
    return switch (entry) {
      _VmWidgetEntry(:final child) => child,
      _VmRowEntry(:final vm) => _vmRowWidget(vm, buttonColor),
      _VmTableRowEntry(:final vm) => _draggableVm(vm, _tableRow(vm)),
      _VmGridEntry(:final vms, :final padBottom) => Padding(
        padding: EdgeInsets.only(bottom: padBottom ? 8 : 0),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final vm in vms) _draggableVm(vm, _gridTile(vm, buttonColor)),
          ],
        ),
      ),
      _VmGroupEntry(:final collection, :final vms, :final depth) =>
        _groupHeaderTile(collection, vms, depth),
      _VmDropZoneEntry() => _ungroupedDropZone(),
    };
  }

  /// One VM in list/card mode — a stable [ValueKey] keeps element
  /// state (checkbox, focus) attached to the VM across reorders.
  Widget _vmRowWidget(String vm, Color buttonColor) {
    final row = _buildRow(vm, buttonColor);
    final tile = _cards
        ? Card(
            key: ValueKey('vm-$vm'),
            child: Column(children: row),
          )
        : Column(key: ValueKey('vm-$vm'), children: row);
    return _draggableVm(vm, tile);
  }

  /// Wraps a VM widget so it can be dropped onto a collection header
  /// (S-10.4 drag & drop). While a drag is in flight the ungrouped
  /// drop zone entry appears at the end of the list.
  Widget _draggableVm(String vm, Widget child) {
    final extra = _selectionMode && _selection.contains(vm)
        ? _selection.length - 1
        : 0;
    return LongPressDraggable<String>(
      data: vm,
      feedback: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(extra > 0 ? '$vm (+$extra)' : vm),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: child),
      onDragStarted: () => setState(() => _draggingVm = vm),
      onDragEnd: (_) => setState(() => _draggingVm = null),
      onDraggableCanceled: (_, _) => setState(() => _draggingVm = null),
      child: child,
    );
  }

  /// Drop target shown at the end of the list while dragging —
  /// dropping here strips collection membership (ungroups).
  Widget _ungroupedDropZone() {
    return DragTarget<String>(
      onAcceptWithDetails: (details) =>
          unawaited(_assignToCollection(details.data, null)),
      builder: (context, candidates, rejected) => Container(
        height: 48,
        margin: const EdgeInsets.only(top: 8),
        decoration: BoxDecoration(
          border: Border.all(
            color: candidates.isNotEmpty
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.outline,
            width: candidates.isNotEmpty ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
          color: candidates.isNotEmpty
              ? Theme.of(context).colorScheme.primaryContainer
              : null,
        ),
        child: Center(child: Text(context.t('Drop here to ungroup'))),
      ),
    );
  }

  /// Drop-target wrapper around a collection header — dropping a VM
  /// row moves it into this collection.
  Widget _collectionDropTarget(String collection, Widget child) {
    return DragTarget<String>(
      onAcceptWithDetails: (details) =>
          unawaited(_assignToCollection(details.data, collection)),
      builder: (context, candidates, rejected) => Container(
        decoration: candidates.isNotEmpty
            ? BoxDecoration(
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                ),
                borderRadius: BorderRadius.circular(8),
              )
            : null,
        child: child,
      ),
    );
  }

  /// Collapsible collection header with bulk lifecycle actions —
  /// [vms] is the filtered group membership captured at build time,
  /// so bulk actions never touch VMs hidden by the active filters.
  Widget _groupHeaderTile(String collection, List<String> vms, int depth) {
    final collapsed = _collapsedGroups.contains(collection);
    final leaf = collection.split('/').last;
    return _collectionDropTarget(
      collection,
      ListTile(
        dense: true,
        contentPadding: EdgeInsets.only(left: 16.0 + depth * 16.0),
        leading: Icon(collapsed ? Icons.chevron_right : Icons.expand_more),
        title: Text(leaf, style: Theme.of(context).textTheme.titleSmall),
        subtitle: Text(context.t('{0} machines', args: ['${vms.length}'])),
        trailing: PopupMenuButton<String>(
          tooltip: context.t('Group actions'),
          itemBuilder: (context) => [
            PopupMenuItem(value: 'start', child: Text(context.t('Start all'))),
            PopupMenuItem(value: 'stop', child: Text(context.t('Stop all'))),
            PopupMenuItem(value: 'pause', child: Text(context.t('Pause all'))),
            PopupMenuItem(
              value: 'resume',
              child: Text(context.t('Resume all')),
            ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'rename',
              child: Text(context.t('Rename collection')),
            ),
            PopupMenuItem(
              value: 'delete',
              child: Text(context.t('Delete collection')),
            ),
          ],
          onSelected: (v) => switch (v) {
            'rename' => unawaited(_renameCollection(collection)),
            'delete' => unawaited(_deleteCollection(collection)),
            _ => unawaited(_runGroupAction(vms, v)),
          },
        ),
        onTap: () => setState(() {
          collapsed
              ? _collapsedGroups.remove(collection)
              : _collapsedGroups.add(collection);
          _saveCollapsedGroups();
        }),
      ),
    );
  }

  /// Working-directory picker — the list's top control.
  Widget _listHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(
            "${context.t('Directory where the machines are stored')}:",
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onSurface,
              backgroundColor: Theme.of(context).colorScheme.surface,
            ),
            onPressed: () async {
              try {
                final folder = await FilePicker.getDirectoryPath(
                  dialogTitle: context.t('Pick a folder'),
                );
                if (folder != null) {
                  await ref.read(workingDirectoryProvider.notifier).set(folder);
                  if (mounted) setState(() {});
                }
              } catch (e) {
                if (mounted) {
                  showAppFailureSnackBar(context, e);
                }
              }
            },
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: Text(ref.watch(workingDirectoryProvider)),
          ),
        ],
      ),
    );
  }

  /// Debounced search field (250 ms) feeding `_vmFilter`.
  Widget _searchField() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: FilterSearchField(
        focusNode: _searchFocus,
        hint: context.t('Search virtual machine'),
        onChanged: (value) {
          _searchDebounce?.cancel();
          _searchDebounce = Timer(const Duration(milliseconds: 250), () {
            if (mounted) setState(() => _vmFilter = value);
          });
        },
      ),
    );
  }

  /// Status filter chips + per-tag chips (user tags and backend
  /// `catalog_tags` merged, minus the reserved `_favorite` marker,
  /// which has its own filter chip).
  Widget _filterChips(
    Set<String> userTags,
    Set<String> catalogTags,
    Set<String> allTags,
  ) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final filter in [
          ('all', context.t('All')),
          ('running', context.t('Running')),
          ('stopped', context.t('Stopped')),
          ('paused', context.t('Paused')),
          ('stale', context.t('Warnings')),
          ('favorite', context.t('Favourites')),
          ('new', context.t('New')),
          ('uefi', context.t('UEFI')),
          ('bios', context.t('BIOS (legacy)')),
          ('bootok', context.t('Boot verified')),
          ('bootnone', context.t('Never boot-tested')),
          ('bootfw', context.t('Firmware-only boot')),
          ('bootstale', context.t('Stale boot verdict')),
        ])
          FilterChip(
            label: Text(filter.$2),
            tooltip: switch (filter.$1) {
              // 'New' alone reads as ambiguous — explain that it lists
              // machines created during this session's downloads.
              'new' => context.t('Machines installed recently'),
              _ => null,
            },
            selected: _statusFilter == filter.$1,
            onSelected: (_) => setState(() => _statusFilter = filter.$1),
          ),
        // UX-003: a tag present in both namespaces renders as the
        // user tag (the editable one); catalog-only tags get a
        // distinct avatar and an honest tooltip.
        for (final tag in allTags)
          FilterChip(
            // ORG-07: deterministic colour per tag name so the same
            // tag reads the same across sessions — no extra storage.
            avatar: userTags.contains(tag)
                ? tagAvatar(context, tag)
                : const Icon(Icons.sell_outlined, size: 14),
            label: Text(tag),
            tooltip: userTags.contains(tag)
                ? context.t('Your tag — editable via Edit tags')
                : context.t('Declared by the OS catalogue (read-only)'),
            selected: _tagFilter == tag,
            onSelected: (value) =>
                setState(() => _tagFilter = value ? tag : null),
          ),
      ],
    );
  }

  /// Multi-select action bar — batch ops over `_selection`, each
  /// incompatible state explained via DisabledReason (QGUI-MACH-003).
  Widget _selectionToolbar() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(context.t('{0} selected', args: ['${_selection.length}'])),
            TextButton(
              onPressed: () => setState(() {
                _selection.addAll(_currentVms);
              }),
              child: Text(context.t('Select all')),
            ),
            for (final action in [
              ('start', context.t('Start')),
              ('stop', context.t('Shut down')),
              ('pause', context.t('Pause')),
              ('resume', context.t('Resume')),
              ('check', context.t('Check VM')),
              ('export', context.t('Export')),
              ('backup', context.t('Backup')),
              ('tags', context.t('Edit tags')),
              ('delete', context.t('Delete')),
            ])
              if (_batchBusy ||
                  _selection.isEmpty ||
                  _batchActionReason(action.$1) != null)
                DisabledReason(
                  reason: _batchBusy
                      ? context.t('A batch operation is in progress')
                      : _selection.isEmpty
                      ? context.t('Select machines first')
                      : _batchActionReason(action.$1)!,
                  child: OutlinedButton(
                    onPressed: null,
                    child: Text(action.$2),
                  ),
                )
              else
                OutlinedButton(
                  onPressed: () => _batch(action.$1),
                  child: Text(action.$2),
                ),
            if (_batchBusy)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(),
              ),
          ],
        ),
      ),
    );
  }

  /// Empty inventory card with the create shortcut.
  Widget _emptyState() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: EmptyState(
          icon: Icons.computer,
          title: context.t('No virtual machines yet'),
          message: context.t(
            'Download an operating system or import a disk image to create your first machine.',
          ),
          action: GoRouter.maybeOf(context) == null
              ? null
              : FilledButton(
                  onPressed: () => context.go('/create'),
                  child: Text(context.t('Create a machine')),
                ),
        ),
      ),
    );
  }
}

/// Flattened item model for the virtualized manager list (BUG-001):
/// headers are pre-built widgets (few, cheap), VM rows stay as names
/// until `itemBuilder` reaches them, and group headers carry their
/// filtered membership so bulk actions stay exact.
sealed class _VmListEntry {
  const _VmListEntry();
}

final class _VmWidgetEntry extends _VmListEntry {
  const _VmWidgetEntry(this.child);
  final Widget child;
}

final class _VmRowEntry extends _VmListEntry {
  const _VmRowEntry(this.vm);
  final String vm;
}

final class _VmTableRowEntry extends _VmListEntry {
  const _VmTableRowEntry(this.vm);
  final String vm;
}

final class _VmGridEntry extends _VmListEntry {
  const _VmGridEntry(this.vms, {required this.padBottom});
  final List<String> vms;
  final bool padBottom;
}

final class _VmGroupEntry extends _VmListEntry {
  const _VmGroupEntry({
    required this.collection,
    required this.vms,
    required this.depth,
  });
  final String collection;
  final List<String> vms;
  final int depth;
}

/// Marker for the "drop to ungroup" zone appended while a drag is
/// in flight (S-10.4).
final class _VmDropZoneEntry extends _VmListEntry {
  const _VmDropZoneEntry();
}

/// ONB-01: one numbered step in the first-run checklist.
Widget _onboardStep(BuildContext context, String n, String title, String body) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(radius: 12, child: Text(n)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              Text(body, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );
}
