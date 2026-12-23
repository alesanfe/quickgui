// Extension members on _ManagerState are part of the same library, but
// `setState` is @protected on State and the analyzer does not treat
// extension code as State instance members. The split is mechanical —
// calls behave exactly as before.
// ignore_for_file: invalid_use_of_protected_member
part of 'manager.dart';

/// QGUI-P0-052 — the columnar table view. The column inventory is a
/// closed vocabulary: ids persist in [prefVmTableColumns] and unknown
/// entries from hand-edited prefs are dropped on load rather than
/// crashing the build. `name` is not part of the vocabulary because
/// it is always rendered — see the preference key documentation.
extension on _ManagerState {
  /// Every configurable column, in presentation order. The flex
  /// factors are shared by the header and the rows, which is what
  /// keeps cells aligned without a synchronous scroll controller.
  static const _tableColumnDefs = <(String id, int flex)>[
    ('state', 2),
    ('os', 2),
    ('ram', 1),
    ('cpu', 1),
    ('disk', 1),
    ('firmware', 1),
    ('modified', 2),
  ];

  /// Column ids that survive a round trip — order follows the user's
  /// stored preference, unknown ids are dropped, and a completely
  /// invalid store falls back to the default set.
  List<String> _sanitizeTableColumns(Object? stored) {
    const valid = {'state', 'os', 'ram', 'cpu', 'disk', 'firmware', 'modified'};
    const fallback = ['state', 'os', 'ram', 'cpu', 'disk'];
    if (stored is! List) return fallback;
    final cleaned = [
      for (final raw in stored)
        if (raw is String && valid.contains(raw)) raw,
    ];
    return cleaned.isEmpty ? fallback : cleaned;
  }

  Future<void> _loadTableColumns() async {
    final raw = await _prefs.getAs<String>(prefVmTableColumns);
    if (!mounted) return;
    List<Object?>? decoded;
    try {
      final d = raw == null ? null : jsonDecode(raw);
      if (d is List) decoded = d;
    } on FormatException {
      decoded = null;
    }
    setState(() => _tableColumns = _sanitizeTableColumns(decoded));
  }

  Future<void> _saveTableColumns() =>
      _prefs.set(prefVmTableColumns, jsonEncode(_tableColumns));

  String _tableColumnLabel(String id) => switch (id) {
    'state' => context.t('State'),
    'os' => context.t('OS'),
    'ram' => context.t('RAM'),
    'cpu' => context.t('CPUs'),
    'disk' => context.t('Disk'),
    'firmware' => context.t('Firmware'),
    'modified' => context.t('Modified'),
    _ => id,
  };

  /// The sort key a column header activates on tap, or null when the
  /// column is not sortable (firmware has no comparator — pretending
  /// otherwise would scramble the deterministic ordering contract).
  String? _tableColumnSortKey(String id) => switch (id) {
    'state' => 'running',
    'os' => 'os',
    'ram' => 'ram',
    'cpu' => 'cpu',
    'disk' => 'disk',
    'modified' => 'modified',
    _ => null,
  };

  String _tableCellText(String vm, String id) {
    final details = _vmDetails[vm] ?? const {};
    return switch (id) {
      'state' =>
        _activeVms.containsKey(vm)
            ? context.t('Running')
            : switch (_vmStates[vm] ?? 'stopped') {
                'paused' => context.t('Paused'),
                'stale' => context.t('Warning'),
                _ => context.t('Stopped'),
              },
      'os' => details['guest_os'] ?? '',
      'ram' => details['ram'] ?? '',
      'cpu' => details['cpu_cores'] ?? '',
      'disk' => details['disk_size'] ?? '',
      'firmware' => (details['boot'] ?? 'efi') == 'legacy' ? 'BIOS' : 'UEFI',
      'modified' => _modifiedLabel(vm),
      _ => '',
    };
  }

  String _modifiedLabel(String vm) {
    final modified = _vmModified[vm];
    if (modified == null) return '';
    // Same shape as the details pane timestamps — short ISO-ish.
    final local = modified.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}';
  }

  int _tableColumnFlex(String id) {
    for (final def in _tableColumnDefs) {
      if (def.$1 == id) return def.$2;
    }
    return 1;
  }

  /// Header row — rendered as the first entry in table mode. Tapping
  /// a sortable column label switches the library sort to that key;
  /// the active sort column shows an arrow so the ordering the user
  /// sees is never a mystery.
  Widget _tableHeader() {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );
    Widget cell(String id, {int flex = 1}) {
      final sortKey = _tableColumnSortKey(id);
      final active = sortKey != null && _vmSort == sortKey;
      final label = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              _tableColumnLabel(id),
              style: labelStyle,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (active)
            Icon(
              Icons.arrow_downward,
              size: 14,
              color: theme.colorScheme.primary,
            ),
        ],
      );
      if (sortKey == null) {
        return Expanded(flex: flex, child: label);
      }
      return Expanded(
        flex: flex,
        child: InkWell(
          onTap: () {
            setState(() => _vmSort = sortKey);
            unawaited(_prefs.set(prefVmSort, sortKey));
          },
          child: Semantics(
            button: true,
            label: context.t('Sort by {0}', args: [_tableColumnLabel(id)]),
            child: label,
          ),
        ),
      );
    }

    return Container(
      key: const ValueKey('table-header'),
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: InkWell(
              onTap: () {
                setState(() => _vmSort = 'name');
                unawaited(_prefs.set(prefVmSort, 'name'));
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      context.t('Name'),
                      style: labelStyle,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_vmSort == 'name')
                    Icon(
                      Icons.arrow_downward,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                ],
              ),
            ),
          ),
          for (final id in _tableColumns) cell(id, flex: _tableColumnFlex(id)),
        ],
      ),
    );
  }

  /// One compact table row. Selection/navigation mirrors the list
  /// rows exactly — the details pane (or the routed page) stays the
  /// action surface — and a busy VM dims its lifecycle cell rather
  /// than inventing a second per-row action vocabulary.
  Widget _tableRow(String vm) {
    final theme = Theme.of(context);
    final selected = vm == _selectedVm;
    final busy = ref.watch(busyOperationProvider(vm)) != null;
    final running = _activeVms.containsKey(vm);
    return InkWell(
      key: ValueKey('table-row-$vm'),
      onTap: () {
        if (!context.isExpandedUp && GoRouter.maybeOf(context) != null) {
          context.push('/machines/${Uri.encodeComponent(vm)}');
        } else {
          setState(() => _selectedVm = vm);
        }
      },
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.surfaceContainerHighest : null,
          border: Border(
            bottom: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  if (running)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(
                        Icons.circle,
                        size: 8,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  Flexible(child: Text(vm, overflow: TextOverflow.ellipsis)),
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.only(left: 6),
                      child: SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                ],
              ),
            ),
            for (final id in _tableColumns)
              Expanded(
                flex: _tableColumnFlex(id),
                child: Text(
                  _tableCellText(vm, id),
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Column picker — a checkbox menu anchored to the chrome action.
  /// The name column is absent on purpose (fixed); every other column
  /// toggles, with the guard that the last visible column cannot be
  /// unchecked — an empty table reads as data loss.
  Future<void> _pickTableColumns() async {
    final selection = Set<String>.of(_tableColumns);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(context.t('Table columns')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final def in _tableColumnDefs)
                CheckboxListTile(
                  dense: true,
                  title: Text(_tableColumnLabel(def.$1)),
                  value: selection.contains(def.$1),
                  onChanged: selection.contains(def.$1) && selection.length == 1
                      ? null
                      : (checked) => setDialogState(() {
                          if (checked ?? false) {
                            selection.add(def.$1);
                          } else {
                            selection.remove(def.$1);
                          }
                        }),
                ),
            ],
          ),
          actions: [
            const DialogCancelButton(result: false),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.t('Apply')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      // Column order always follows the definition inventory, not the
      // toggle order — a stable layout is worth more than remembering
      // the sequence the user happened to check things in.
      _tableColumns = [
        for (final def in _tableColumnDefs)
          if (selection.contains(def.$1)) def.$1,
      ];
    });
    await _saveTableColumns();
  }
}
