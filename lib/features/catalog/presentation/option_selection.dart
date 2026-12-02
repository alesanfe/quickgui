import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'package:quickgui/features/catalog/domain/catalog_grouping.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/presentation/selection_chrome.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/widgets/labeled_icon.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/components/molecules/autocomplete_search_bar.dart';
import 'package:quickgui/shared/components/molecules/dense_checkbox_tile.dart';
part 'option_selection_media.dart';

class OptionSelection extends StatefulWidget {
  const OptionSelection(this.version, {this.metadata, super.key});

  final Version version;

  /// OS-level metadata used to resolve per-edition facet tags
  /// (`tagsFor(release, edition)`). Null on legacy paths — the facet
  /// UI then stays hidden and behaviour matches the old picker.
  final CatalogSystemMetadata? metadata;

  @override
  State<OptionSelection> createState() => _OptionSelectionState();
}

class _OptionSelectionState extends State<OptionSelection> {
  String term = "";
  bool ascending = true;
  final focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final Map<String, Set<String>> _facets = {};
  CatalogGroupBy _groupBy = CatalogGroupBy.family;
  CatalogAdvancedFilter _advFilter = CatalogAdvancedFilter();
  final Set<String> _collapsedGroups = {};

  /// Per-option resolved tag ids — computed once; facets and filtering
  /// both read this map.
  late final Map<String, Set<String>> _optionTags = _resolveTags();

  /// Per-option curator attributes (family/era/interface/emulator +
  /// screenshot/source/pre-release flags) — computed once for grouping
  /// and the advanced filter.
  late final Map<String, CatalogOptionAttributes> _attrs = {
    for (final o in widget.version.options) o.option: catalogAttributes(o),
  };

  /// Whether any option carries curator detail worth grouping/filtering
  /// (OS Museum machines). Detail-less catalogues keep the flat picker.
  late final bool _richOptions = widget.version.options.any(catalogRichOption);

  Map<String, Set<String>> _resolveTags() {
    final meta = widget.metadata;
    if (meta == null) return const {};
    return {
      for (final o in widget.version.options)
        o.option: meta.tagsFor(
          release: widget.version.version,
          edition: o.option,
        ),
    };
  }

  @override
  void initState() {
    focusNode.requestFocus();
    super.initState();
  }

  /// Compact one-line summary for the list subtitle — museum name
  /// (when it differs from the slug), version, release date and
  /// curator, whichever are present.
  String _detailSubtitle(Map<String, Object?> detail, String slug) {
    String? s(String k) {
      final v = detail[k];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final parts = <String>[];
    final name = s('name');
    if (name != null && name != slug) parts.add(name);
    final variant = s('variant_name');
    if (variant != null) parts.add(variant);
    final version = s('version');
    if (version != null) parts.add('v$version');
    final date = s('release_date');
    if (date != null) parts.add(date);
    final by = s('provided_by');
    if (by != null) parts.add(by);
    return parts.join(' · ');
  }

  /// Label/value rows for one museum metadata record — shared by the
  /// primary curator card and each secondary (INFO2.*) installation.
  /// [headerHasName] drops the Name row when a section header already
  /// shows it. Keys absent from the record are skipped, so primary-only
  /// fields (related_os, meta_source, size) never render for
  /// secondaries and vice versa.
  List<(String, String)> _metadataRows(
    Map<String, Object?> d,
    BuildContext context, {
    bool headerHasName = false,
  }) {
    String? s(String k) {
      final v = d[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
      if (v is num) return '$v';
      if (v is List) {
        final parts = [
          for (final e in v)
            if (e is String && e.isNotEmpty) e,
        ];
        if (parts.isNotEmpty) return parts.join(', ');
      }
      return null;
    }

    final rows = <(String, String)>[
      for (final e in <String, String>{
        if (!headerHasName) context.t('Name'): s('name') ?? '',
        context.t('Version'): s('version') ?? '',
        context.t('Release date'): s('release_date') ?? '',
        context.t('Original release date'): s('orig_release_date') ?? '',
        context.t('Build date'): s('build_date') ?? '',
        context.t('Platform'): s('platform') ?? '',
        context.t('Variant'): s('variant_name') ?? '',
        context.t('Release level'): s('release_level') ?? '',
        context.t('Provided by'): s('provided_by') ?? '',
        context.t('Developers'): s('developers') ?? '',
        context.t('Base variant'): s('base_variant') ?? '',
        context.t('UI types'): s('ui_types') ?? '',
        context.t('Boot script'): s('boot_script') ?? '',
        context.t('Emulator version'): s('emulator_version') ?? '',
        context.t('Network'): s('network_addresses') ?? '',
        context.t('Also known as'): s('other_names') ?? '',
        context.t('Launch instructions'): s('launch_instructions') ?? '',
        context.t('Related to'): s('related_os') ?? '',
        context.t('Source'): s('orig_source_url') ?? '',
        context.t('Metadata source'): s('meta_source') ?? '',
        context.t('Description'): s('long_description') ?? '',
        context.t('Short description'): s('short_description') ?? '',
      }.entries)
        if (e.value.isNotEmpty) (e.key, e.value),
    ];
    if (d['size'] is num && (d['size']! as num).isFinite) {
      rows.add((context.t('Size'), formatBytes((d['size']! as num).toInt())));
    }
    return rows;
  }

  /// Label/value rows for one OS/distribution taxonomy record — the
  /// museum's `os` object resolved from Base-Variant. The record's
  /// name rides the section header, so it is not repeated as a row.
  List<(String, String)> _osRows(
    Map<String, Object?> os,
    BuildContext context,
  ) {
    String? s(String k) {
      final v = os[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
      if (v is num) return '$v';
      if (v is List) {
        final parts = [
          for (final e in v)
            if (e is String && e.isNotEmpty) e,
        ];
        if (parts.isNotEmpty) return parts.join(', ');
      }
      return null;
    }

    final rows = <(String, String)>[
      for (final e in <String, String>{
        context.t('Introduced'): s('introduced') ?? '',
        context.t('Discontinued'): s('discontinued') ?? '',
        context.t('OS developers'): s('developers') ?? '',
        context.t('Countries'): s('countries') ?? '',
        context.t('Basic architectures'): s('basic_architectures') ?? '',
        context.t('OS family'): s('family_name') ?? '',
        context.t('Family path'): s('family') ?? '',
        context.t('CPU types'): s('cpu_types') ?? '',
        context.t('OS UI types'): s('ui_types') ?? '',
        context.t('OS aliases'): s('other_names') ?? '',
        context.t('Parent variant'): s('parent') ?? '',
      }.entries)
        if (e.value.isNotEmpty) (e.key, e.value),
    ];
    if (os['is_os'] == true) {
      rows.add((context.t('OS type'), context.t('Operating system')));
    } else if (os['is_os'] == false) {
      rows.add((context.t('OS type'), context.t('Software component')));
    }
    return rows;
  }

  List<Widget> _detailRowsWidgets(
    List<(String, String)> rows,
    BuildContext ctx,
  ) => [
    for (final (label, value) in rows) ...[
      Text(
        label,
        style: Theme.of(ctx).textTheme.labelSmall
            ?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
      ),
      SelectableText(value),
      const SizedBox(height: 10),
    ],
  ];

  /// Section for one resolved OS/distribution record: a titled header
  /// carrying the variant's Long-Name, then its label/value rows.
  List<Widget> _osSection(
    Map<String, Object?> os,
    BuildContext context,
    BuildContext ctx,
  ) => [
    const SizedBox(height: 8),
    Text(
      '${context.t('OS / distribution')}: ${os['name'] ?? os['family_name'] ?? ''}',
      style: Theme.of(ctx).textTheme.titleSmall,
    ),
    ..._detailRowsWidgets(_osRows(os, context), ctx),
  ];

  @override
  void dispose() {
    _scrollController.dispose();
    focusNode.dispose();
    super.dispose();
  }

  /// Searchable text for one option — the slug plus, for curator
  /// editions, the museum name, OS name and family so "windows" finds
  /// "NT-based Windows" machines and "bsd" finds the BSD family.
  String _searchText(Option e) {
    final d = e.detail;
    if (d == null) return e.option.toLowerCase();
    String? s(String k) {
      final v = d[k];
      return v is String ? v : null;
    }

    final os = d['os'];
    final osName = os is Map ? os['name'] : null;
    final osFamily = os is Map ? os['family_name'] : null;
    return [
      e.option,
      s('name'),
      s('variant_name'),
      s('version'),
      if (osName is String) osName,
      if (osFamily is String) osFamily,
    ].whereType<String>().join(' ').toLowerCase();
  }

  List<Option> get _filtered {
    final needle = term.toLowerCase();
    final filter = _richOptions ? _advFilter : CatalogAdvancedFilter();
    final out = widget.version.options.where((e) {
      if (needle.isNotEmpty && !_searchText(e).contains(needle)) {
        return false;
      }
      final tags = _optionTags[e.option] ?? const <String>{};
      if (!tagsMatchFacets(tags, _facets)) return false;
      if (_richOptions && !filter.matches(_attrs[e.option]!)) return false;
      return true;
    }).toList();
    out.sort(
      (a, b) => ascending
          ? compareOptionStrings(a.option, b.option)
          : compareOptionStrings(b.option, a.option),
    );
    return out;
  }

  /// Groups [options] into ordered sections for the current [_groupBy].
  /// Groups sort alphabetically by label with the unknown bucket last;
  /// items keep the caller's order (already sorted above).
  List<_OptionGroup> _groups(List<Option> options) {
    final byKey = <String, List<Option>>{};
    for (final o in options) {
      final key = catalogGroupKey(_attrs[o.option]!, _groupBy);
      byKey.putIfAbsent(key, () => []).add(o);
    }
    final groups = [
      for (final e in byKey.entries)
        _OptionGroup(key: e.key, label: _groupLabel(e.key), items: e.value),
    ];
    groups.sort((a, b) {
      final au = a.key == catalogUnknownKey;
      final bu = b.key == catalogUnknownKey;
      if (au != bu) return au ? 1 : -1;
      return a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });
    return groups;
  }

  /// Flattened list entries — group headers plus their items — used by
  /// the ListView builder. Collapsed groups contribute only their
  /// header row.
  List<_ListEntry> _entries(List<Option> options) {
    final entries = <_ListEntry>[];
    for (final g in _groups(options)) {
      final collapseKey = '$_groupBy|${g.key}';
      final collapsed = _collapsedGroups.contains(collapseKey);
      entries.add(
        _ListEntry.header(
          collapseKey,
          g.label,
          g.items.length,
          collapsed: collapsed,
        ),
      );
      if (!collapsed) {
        entries.addAll([for (final o in g.items) _ListEntry.item(o)]);
      }
    }
    return entries;
  }

  /// Display label for a group key. Family/era/emulator keys are museum
  /// data shown verbatim; interface keys and the unknown bucket are
  /// localized.
  String _groupLabel(String key) {
    if (key == catalogUnknownKey) return context.t('Uncategorized');
    return switch (_groupBy) {
      CatalogGroupBy.interface => switch (key) {
        'gui' => context.t('Graphical'),
        'cli' => context.t('Text (CLI)'),
        'tui' => context.t('TUI'),
        _ => context.t('Other'),
      },
      CatalogGroupBy.emulator => catalogEmulatorName(key),
      _ => key,
    };
  }

  /// Display label for an advanced-filter chip value.
  String _attrLabel(String dimension, String key) => switch (dimension) {
    'interface' => switch (key) {
      'gui' => context.t('Graphical'),
      'cli' => context.t('Text (CLI)'),
      'tui' => context.t('TUI'),
      _ => context.t('Other'),
    },
    'emulator' => catalogEmulatorName(key),
    _ => key == catalogUnknownKey ? context.t('Uncategorized') : key,
  };

  /// Distinct attribute values present across ALL options for one
  /// filter dimension — chips offer only values that can match.
  Set<String> _filterValues(String dimension) {
    final values = <String>{};
    for (final o in widget.version.options) {
      final a = _attrs[o.option]!;
      values.add(switch (dimension) {
        'family' => a.family,
        'era' => a.era,
        'interface' => a.interfaceKind,
        'emulator' => a.emulator,
        _ => '',
      });
    }
    values.remove('');
    return values;
  }

  void _toggleGroup(String collapseKey) => setState(() {
    if (!_collapsedGroups.remove(collapseKey)) {
      _collapsedGroups.add(collapseKey);
    }
  });

  void _openAdvancedFilter() {
    final draft = CatalogAdvancedFilter(
      families: {..._advFilter.families},
      eras: {..._advFilter.eras},
      interfaces: {..._advFilter.interfaces},
      emulators: {..._advFilter.emulators},
      onlyWithScreenshots: _advFilter.onlyWithScreenshots,
      onlyWithSource: _advFilter.onlyWithSource,
      onlyPreRelease: _advFilter.onlyPreRelease,
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          Widget dim(String key, String label, Set<String> selected) {
            final values = _filterValues(key).toList()
              ..sort(
                (a, b) => _attrLabel(
                  key,
                  a,
                ).toLowerCase().compareTo(_attrLabel(key, b).toLowerCase()),
              );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Text(
                    label,
                    style: Theme.of(sheetContext).textTheme.titleSmall,
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final v in values)
                      FilterChip(
                        label: Text(_attrLabel(key, v)),
                        selected: selected.contains(v),
                        onSelected: (on) => setSheetState(() {
                          if (on) {
                            selected.add(v);
                          } else {
                            selected.remove(v);
                          }
                        }),
                      ),
                  ],
                ),
              ],
            );
          }

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 16,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t('Advanced filter'),
                      style: Theme.of(sheetContext).textTheme.titleMedium,
                    ),
                    dim('family', context.t('OS family'), draft.families),
                    dim('era', context.t('Era'), draft.eras),
                    dim('interface', context.t('Interface'), draft.interfaces),
                    dim('emulator', context.t('Emulator'), draft.emulators),
                    DenseCheckboxTile(
                      title: Text(context.t('Only with screenshots')),
                      value: draft.onlyWithScreenshots,
                      onChanged: (v) => setSheetState(
                        () => draft.onlyWithScreenshots = v ?? false,
                      ),
                    ),
                    DenseCheckboxTile(
                      title: Text(context.t('Only with source URL')),
                      value: draft.onlyWithSource,
                      onChanged: (v) => setSheetState(
                        () => draft.onlyWithSource = v ?? false,
                      ),
                    ),
                    DenseCheckboxTile(
                      title: Text(context.t('Pre-release only')),
                      value: draft.onlyPreRelease,
                      onChanged: (v) => setSheetState(
                        () => draft.onlyPreRelease = v ?? false,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => setSheetState(() {
                            draft.families.clear();
                            draft.eras.clear();
                            draft.interfaces.clear();
                            draft.emulators.clear();
                            draft.onlyWithScreenshots = false;
                            draft.onlyWithSource = false;
                            draft.onlyPreRelease = false;
                          }),
                          child: Text(context.t('Clear')),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            setState(() {
                              _advFilter = CatalogAdvancedFilter(
                                families: {...draft.families},
                                eras: {...draft.eras},
                                interfaces: {...draft.interfaces},
                                emulators: {...draft.emulators},
                                onlyWithScreenshots: draft.onlyWithScreenshots,
                                onlyWithSource: draft.onlyWithSource,
                                onlyPreRelease: draft.onlyPreRelease,
                              );
                            });
                            Navigator.of(sheetContext).pop();
                          },
                          child: Text(context.t('Apply')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Map<String, List<String>> get _facetValues => facetValuesFor(
    widget.version.options.map((o) => _optionTags[o.option] ?? const {}),
  );

  bool get _showFacets => hasFacetValues(_facetValues);

  void _clearFilters() {
    setState(() {
      term = "";
      _facets.clear();
      _advFilter = CatalogAdvancedFilter();
    });
  }

  /// One option card — shared by the flat and grouped lists.
  Widget _optionCard(Option item, BuildContext context) {
    final detail = item.detail;
    final emuKey = _attrs[item.option]?.emulator ?? catalogUnknownKey;
    final periodEmu = catalogPeriodEmulatorKey(emuKey);
    return Card(
      child: ListTile(
        title: Text(item.option),
        subtitle: detail == null
            ? null
            : Text(
                _detailSubtitle(detail, item.option),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
        trailing: detail == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Period-accurate launchers (86Box/Bochs/PCE/MAME)
                  // cannot be honoured — quickemu always spawns QEMU.
                  // Surface the limitation at pick time, not only in
                  // the download recap.
                  if (periodEmu)
                    Tooltip(
                      message: context.t(
                        'Targets {0} — Quickemu runs QEMU',
                        args: [catalogEmulatorName(emuKey)],
                      ),
                      child: Icon(
                        Icons.warning_amber_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.tertiary,
                      ),
                    ),
                  LabeledIconButton(
                    icon: Icons.info_outline,
                    label: context.t('Details'),
                    iconSize: 18,
                    onPressed: () => _showDetailDialog(context, item),
                  ),
                ],
              ),
        onTap: () {
          Navigator.of(context).pop(item);
        },
      ),
    );
  }

  /// Group-by selector + advanced-filter button — only for editions that
  /// carry curator metadata (OS Museum machines).
  Widget _groupToolbar(BuildContext context) {
    final filterCount = _advFilter.activeCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Row(
        children: [
          Text(
            context.t('Group'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<CatalogGroupBy>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: [
                  for (final g in CatalogGroupBy.values)
                    ButtonSegment(
                      value: g,
                      label: Text(switch (g) {
                        CatalogGroupBy.family => context.t('Family'),
                        CatalogGroupBy.era => context.t('Era'),
                        CatalogGroupBy.interface => context.t('Interface'),
                        CatalogGroupBy.emulator => context.t('Emulator'),
                        CatalogGroupBy.none => context.t('None'),
                      }),
                    ),
                ],
                selected: {_groupBy},
                onSelectionChanged: (s) => setState(() => _groupBy = s.first),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Badge(
            isLabelVisible: filterCount > 0,
            label: Text('$filterCount'),
            child: IconButton(
              icon: labeledIcon(
                const Icon(Icons.filter_list),
                context.t('Advanced filter'),
              ),
              tooltip: context.t('Advanced filter'),
              onPressed: _openAdvancedFilter,
            ),
          ),
        ],
      ),
    );
  }

  /// Section header row for the grouped list — tap toggles collapse.
  Widget _groupHeader(_ListEntry entry, BuildContext context) {
    return InkWell(
      onTap: () => _toggleGroup(entry.key!),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Row(
          children: [
            Icon(
              entry.collapsed ? Icons.chevron_right : Icons.expand_more,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                entry.label!,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(color: Theme.of(context).colorScheme.primary),
              ),
            ),
            Text(
              '${entry.count}',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    final facetValues = _facetValues;
    final grouped = _richOptions && _groupBy != CatalogGroupBy.none;
    final entries = grouped ? _entries(list) : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('Select option')),
        actions: [
          SelectionSortButton(
            ascending: ascending,
            onToggle: () => setState(() => ascending = !ascending),
          ),
        ],
        bottom: widget.version.options.length <= 6
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(kToolbarHeight),
                child: AutocompleteSearchBar(
                  hint: context.t('Search option'),
                  focusNode: focusNode,
                  onChanged: (value) => setState(() => term = value),
                ),
              ),
      ),
      body: Column(
        children: [
          if (_showFacets)
            for (final cat in selectionFacetCategories)
              SelectionFacetRow(
                dimensionLabel: facetCategoryLabel(context, cat),
                values: [
                  for (final v in facetValues[cat] ?? const <String>[])
                    selectionTagLabel(v),
                ],
                selected: {
                  for (final v in _facets[cat] ?? const <String>{})
                    selectionTagLabel(v),
                },
                onToggle: (label) {
                  // Labels are display forms; map back to tag ids.
                  final catValues = facetValues[cat] ?? const <String>[];
                  final id = catValues.firstWhere(
                    (v) => selectionTagLabel(v) == label,
                    orElse: () => label,
                  );
                  setState(() {
                    final sel = _facets.putIfAbsent(cat, () => {});
                    if (!sel.remove(id)) sel.add(id);
                    if (sel.isEmpty) _facets.remove(cat);
                  });
                },
              ),
          if (_richOptions) _groupToolbar(context),
          SelectionCountBar(
            shown: list.length,
            total: widget.version.options.length,
          ),
          Expanded(
            child: widget.version.options.isEmpty
                ? const SelectionEmptyState.unfiltered()
                : list.isEmpty
                ? SelectionEmptyState(onClear: _clearFilters)
                : Scrollbar(
                    controller: _scrollController,
                    child: ListView.builder(
                      controller: _scrollController,
                      itemCount: entries?.length ?? list.length,
                      itemBuilder: (context, index) {
                        if (entries != null) {
                          final entry = entries[index];
                          if (entry.isHeader) {
                            return _groupHeader(entry, context);
                          }
                          return _optionCard(entry.option!, context);
                        }
                        return _optionCard(list[index], context);
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// One labelled section of grouped options.
class _OptionGroup {
  const _OptionGroup({
    required this.key,
    required this.label,
    required this.items,
  });

  final String key;
  final String label;
  final List<Option> items;
}

/// Flattened list row — either a collapsible group header or one option
/// card. [key] identifies the header for collapse toggling.
class _ListEntry {
  _ListEntry.header(this.key, this.label, this.count, {this.collapsed = false})
    : option = null;
  _ListEntry.item(this.option)
    : key = null,
      label = null,
      count = 0,
      collapsed = false;

  final String? key;
  final String? label;
  final int count;
  final bool collapsed;
  final Option? option;

  bool get isHeader => option == null;
}
