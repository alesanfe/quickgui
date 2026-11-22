import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:tuple/tuple.dart';

import 'package:quickgui/features/catalog/domain/artifact_variant.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/shared/layout/app_breakpoints.dart';
import 'package:quickgui/features/catalog/presentation/option_selection.dart';
import 'package:quickgui/features/catalog/presentation/selection_chrome.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/presentation/shared/process_output_dialog.dart';

class VersionSelection extends ConsumerStatefulWidget {
  const VersionSelection({required this.operatingSystem, super.key});

  final OperatingSystem operatingSystem;

  @override
  ConsumerState<VersionSelection> createState() => _VersionSelectionState();
}

class _VersionSelectionState extends ConsumerState<VersionSelection> {
  String term = "";
  bool ascending = true;
  final Set<String> _facets = {};
  final focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    focusNode.requestFocus();
    super.initState();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    focusNode.dispose();
    super.dispose();
  }

  static const _facetLts = 'lts';
  static const _facetWithEditions = 'with-editions';
  static const _facetNoEditions = 'no-editions';

  List<Version> get _filtered {
    // One facet dimension → OR semantics: a version passes when it
    // satisfies ANY selected predicate (same rule as catalogue facets).
    bool facetOk(Version v) {
      if (_facets.isEmpty) return true;
      if (_facets.contains(_facetLts) && v.declaresLts) return true;
      if (_facets.contains(_facetWithEditions) && v.options.isNotEmpty) {
        return true;
      }
      if (_facets.contains(_facetNoEditions) && v.options.isEmpty) {
        return true;
      }
      return false;
    }

    final out = widget.operatingSystem.versions.where((version) {
      return version.version.toLowerCase().contains(term.toLowerCase()) &&
          facetOk(version);
    }).toList();
    out.sort(
      (a, b) => ascending
          ? compareVersionStrings(a.version, b.version)
          : compareVersionStrings(b.version, a.version),
    );
    return out;
  }

  void _clearFilters() {
    setState(() {
      term = "";
      _facets.clear();
    });
  }

  String _facetLabel(String id) => switch (id) {
    _facetLts => context.t('LTS'),
    _facetWithEditions => context.t('With editions'),
    _facetNoEditions => context.t('No editions'),
    _ => id,
  };

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    // Declared availability per release (quickget --variants); null
    // until loaded or when the backend predates the contract — badges
    // simply do not appear then, never guessed.
    final variants = ref
        .watch(osVariantsProvider(widget.operatingSystem.code))
        .value;
    _availability = variants == null
        ? const {}
        : availabilityByRelease(variants);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.t(
            'Select version for {0}',
            args: [widget.operatingSystem.name],
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          child: _searchBar(),
        ),
        actions: [
          SelectionSortButton(
            ascending: ascending,
            onToggle: () => setState(() => ascending = !ascending),
          ),
          // QGUI-VERSION-003: one global architecture check in the
          // header instead of a repeated competitive icon per row.
          OutlinedButton.icon(
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: Text(context.t('Check architectures')),
            onPressed: () async {
              final result = await ref.read(backendProvider).runQuickget([
                '--check-all-arch',
                widget.operatingSystem.code,
              ]);
              if (context.mounted) {
                showProcessOutputDialog(context, [result]);
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          SelectionFacetRow(
            dimensionLabel: context.t('Filter'),
            values: [
              for (final f in [_facetLts, _facetWithEditions, _facetNoEditions])
                _facetLabel(f),
            ],
            selected: {for (final f in _facets) _facetLabel(f)},
            onToggle: (label) {
              final id = switch (label) {
                _ when label == _facetLabel(_facetLts) => _facetLts,
                _ when label == _facetLabel(_facetWithEditions) =>
                  _facetWithEditions,
                _ => _facetNoEditions,
              };
              setState(() {
                if (!_facets.remove(id)) _facets.add(id);
              });
            },
          ),
          SelectionCountBar(
            shown: list.length,
            total: widget.operatingSystem.versions.length,
          ),
          Expanded(
            child: widget.operatingSystem.versions.isEmpty
                ? const SelectionEmptyState.unfiltered()
                : list.isEmpty
                ? SelectionEmptyState(onClear: _clearFilters)
                : Scrollbar(
                    controller: _scrollController,
                    child: ListView(
                      controller: _scrollController,
                      padding: const EdgeInsets.only(top: 4),
                      children: [
                        // C-08 / QGUI-VERSION-002: quickget does not
                        // declare release metadata (recommended/EOL) for
                        // most OSes, so we say so honestly once instead
                        // of guessing from version numbers per row. When
                        // some entry literally declares LTS in its name
                        // the banner would be false — the LTS chip
                        // replaces it.
                        if (!list.any((v) => v.declaresLts)) _metadataBanner(),
                        // Two columns at desktop widths — a long
                        // single-column list of one-line releases wastes
                        // half the viewport (VISTA-036).
                        for (var row = 0; row < _rowCount(list.length); row++)
                          _versionRow(list, row),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// App-bar search field filtering the version list.
  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Container(
        decoration: BoxDecoration(color: Theme.of(context).canvasColor),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Material(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.search),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    focusNode: focusNode,
                    decoration: InputDecoration.collapsed(
                      hintText: context.t('Search version'),
                    ),
                    onChanged: (value) {
                      setState(() {
                        term = value;
                      });
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Honest "no release metadata" banner — a proper icon + card so
  /// the message doesn't look broken.
  Widget _metadataBanner() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Card(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 20,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t(
                        'Recommendation unavailable — quickget does not report release metadata for this OS.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.t(
                        'Select a version to continue — Check architectures verifies host support before downloading.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int get _cols => context.isExpandedUp ? 2 : 1;

  int _rowCount(int itemCount) => (itemCount / _cols).ceil();

  /// One grid row of up to `_cols` version cards.
  Widget _versionRow(List<Version> list, int row) {
    final cols = _cols;
    final rowItems = list.skip(row * cols).take(cols).toList(growable: false);
    // Backend-default identity is the first catalogue entry (what
    // quickget uses when --release is omitted) — independent of the
    // filtered/sorted display order.
    final backendDefault = widget.operatingSystem.versions.firstOrNull;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in rowItems)
          Expanded(
            child: _versionCard(
              context,
              item,
              isDefault: item == backendDefault,
            ),
          ),
        if (rowItems.length < cols) const Expanded(child: SizedBox.shrink()),
      ],
    );
  }

  Map<String, ReleaseAvailability> _availability = const {};

  Widget _versionCard(
    BuildContext context,
    Version item, {
    required bool isDefault,
  }) {
    final avail = _availability[item.version];
    return Card(
      child: ListTile(
        title: Row(
          children: [
            Text(item.version),
            if (avail != null && avail.none) ...[
              const SizedBox(width: 8),
              // Every declared cell is gated — the release has no
              // installable variant; the tooltip names the reason.
              Tooltip(
                message: avail.reasons.join('\n'),
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  label: Text(context.t('Unavailable')),
                  labelStyle: Theme.of(context).textTheme.labelSmall,
                  avatar: const Icon(Icons.block, size: 14),
                ),
              ),
            ] else if (avail != null && avail.arches.length == 1) ...[
              const SizedBox(width: 8),
              // Arch-restricted release (e.g. editions only exist for
              // one arch) — real catalog availability, not a tag.
              Tooltip(
                message: avail.reasons.join('\n'),
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  label: Text(
                    context.t('{0} only', args: [avail.arches.first]),
                  ),
                  labelStyle: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ],
            if (item.declaresLts) ...[
              const SizedBox(width: 8),
              // Declared in the release name itself ("24.03-LTS") —
              // surfaced, not inferred.
              Chip(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                label: Text(context.t('LTS')),
                labelStyle: Theme.of(context).textTheme.labelSmall,
              ),
            ],
            if (isDefault) ...[
              const SizedBox(width: 8),
              // The first catalogue entry is quickget's default
              // release (picked when --release is omitted) — real
              // backend metadata, not an invented "recommended" badge.
              Chip(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                label: Text(context.t('Default')),
                labelStyle: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ],
        ),
        // Objective data only — no invented "recommended" badge: the
        // real edition list from the model.
        subtitle: item.options.isNotEmpty
            ? Text(item.options.map((o) => o.option).join(', '))
            : null,
        // QGUI-VERSION-102: the row is a selection, not just a label —
        // a chevron makes the affordance unambiguous.
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _select(item),
      ),
    );
  }

  void _select(Version item) {
    if (item.options.length > 1) {
      final navigator = Navigator.of(context);
      navigator
          .push<Option>(
            MaterialPageRoute(
              fullscreenDialog: true,
              builder: (context) => OptionSelection(
                item,
                metadata: widget.operatingSystem.metadata,
              ),
            ),
          )
          .then((selection) {
            if (selection != null && context.mounted) {
              navigator.pop(Tuple2<Version, Option?>(item, selection));
            }
          });
    } else {
      Navigator.of(context).pop(
        Tuple2<Version, Option?>(
          item,
          item.options.isEmpty ? null : item.options.first,
        ),
      );
    }
  }
}
