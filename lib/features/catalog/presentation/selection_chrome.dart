import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/shared/widgets/labeled_icon.dart';

/// Shared chrome for the version/option pickers (E9): result-count
/// line, facet chip row, sort toggle and the empty-results state with
/// a clear action, so both screens behave identically.
class SelectionCountBar extends StatelessWidget {
  const SelectionCountBar({
    required this.shown,
    required this.total,
    super.key,
  });

  final int shown;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          context.t('{0} of {1}', args: ['$shown', '$total']),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class SelectionEmptyState extends StatelessWidget {
  const SelectionEmptyState({required this.onClear, super.key});

  /// Shown when the source list itself is empty — no filters applied,
  /// so there is nothing to clear.
  const SelectionEmptyState.unfiltered({super.key}) : onClear = null;

  final VoidCallback? onClear;

  bool get _unfiltered => onClear == null;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.search_off,
            size: 40,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            _unfiltered
                ? context.t('Nothing to select here yet.')
                : context.t('No results match the current filters.'),
          ),
          if (onClear != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onClear,
              icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
              label: Text(context.t('Clear filters')),
            ),
          ],
        ],
      ),
    );
  }
}

/// Wrap of facet [FilterChip]s with a dimension label — values are
/// already display labels resolved by the caller.
class SelectionFacetRow extends StatelessWidget {
  const SelectionFacetRow({
    required this.dimensionLabel,
    required this.values,
    required this.selected,
    required this.onToggle,
    super.key,
  });

  final String dimensionLabel;
  final List<String> values;
  final Set<String> selected;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            dimensionLabel,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          for (final v in values)
            FilterChip(
              label: Text(v),
              selected: selected.contains(v),
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onToggle(v),
            ),
        ],
      ),
    );
  }
}

/// Sort-direction toggle shared by both pickers.
class SelectionSortButton extends StatelessWidget {
  const SelectionSortButton({
    required this.ascending,
    required this.onToggle,
    super.key,
  });

  final bool ascending;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: ascending
          ? context.t('Sort descending')
          : context.t('Sort ascending'),
      icon: labeledIcon(
        Icon(ascending ? Icons.arrow_upward : Icons.arrow_downward, size: 18),
        ascending ? context.t('Sort descending') : context.t('Sort ascending'),
      ),
      onPressed: onToggle,
    );
  }
}

/// Natural version-string compare: numeric runs compare numerically so
/// `9.7` sorts before `10.0` (plain lexicographic order does not).
int compareVersionStrings(String a, String b) {
  final ra = RegExp(r'\d+|\D+').allMatches(a);
  final rb = RegExp(r'\d+|\D+').allMatches(b);
  final ia = ra.iterator;
  final ib = rb.iterator;
  while (true) {
    final ha = ia.moveNext();
    final hb = ib.moveNext();
    if (!ha && !hb) return 0;
    if (!ha) return -1;
    if (!hb) return 1;
    final ta = ia.current.group(0)!;
    final tb = ib.current.group(0)!;
    final na = int.tryParse(ta);
    final nb = int.tryParse(tb);
    // Ties on numeric value or case still need a deterministic order —
    // List.sort is not stable, so compare() == 0 for distinct strings
    // makes sorts non-idempotent. Fall back to the raw token text.
    final cmp = (na != null && nb != null)
        ? (na == nb ? ta.compareTo(tb) : na.compareTo(nb))
        : () {
            final lower = ta.toLowerCase().compareTo(tb.toLowerCase());
            return lower != 0 ? lower : ta.compareTo(tb);
          }();
    if (cmp != 0) return cmp;
  }
}

/// Case-insensitive compare for edition names — raw-text tiebreak keeps
/// it a total order so unstable sorts stay deterministic.
int compareOptionStrings(String a, String b) {
  final lower = a.toLowerCase().compareTo(b.toLowerCase());
  return lower != 0 ? lower : a.compareTo(b);
}

/// Facet dimensions offered for edition filtering, in display order —
/// the categories that actually differentiate editions.
const selectionFacetCategories = ['desktop', 'purpose', 'installation'];

String facetCategoryLabel(BuildContext context, String category) =>
    switch (category) {
      'desktop' => context.t('Desktop'),
      'purpose' => context.t('Purpose'),
      'installation' => context.t('Install'),
      _ => category,
    };

/// Groups tag ids into facet values per category — only
/// [selectionFacetCategories] are surfaced. Category membership comes
/// from the generated vocabulary (category names as strings).
Map<String, Set<String>> groupTagsByFacetCategory(Iterable<String> tags) {
  final out = <String, Set<String>>{};
  for (final id in tags) {
    final cats = catalogTagCategories[id] ?? const {};
    for (final cat in cats) {
      if (selectionFacetCategories.contains(cat.name)) {
        (out[cat.name] ??= {}).add(id);
      }
    }
  }
  return out;
}

/// Whether [tags] satisfy the active facet selections: every selected
/// category must intersect the option's tag set (AND across categories,
/// OR within a category — same rule as the catalogue filters).
bool tagsMatchFacets(Set<String> tags, Map<String, Set<String>> selected) {
  for (final entry in selected.entries) {
    if (entry.value.isEmpty) continue;
    if (tags.intersection(entry.value).isEmpty) return false;
  }
  return true;
}

/// Kebab-case tag id → display label.
String selectionTagLabel(String id) {
  if (id.isEmpty) return id;
  return id
      .split('-')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

/// All tag ids present across a set of per-option tag sets, grouped by
/// facet category — used to build the facet chip rows.
Map<String, List<String>> facetValuesFor(Iterable<Set<String>> optionTagSets) {
  final grouped = <String, Set<String>>{};
  for (final tags in optionTagSets) {
    for (final e in groupTagsByFacetCategory(tags).entries) {
      (grouped[e.key] ??= {}).addAll(e.value);
    }
  }
  final out = <String, List<String>>{};
  for (final e in grouped.entries) {
    out[e.key] = e.value.toList()..sort();
  }
  return out;
}

/// True when at least one option carries a facet-relevant tag — hides
/// the facet UI entirely for OSes without declared/curated edition
/// metadata instead of showing an empty bar.
bool hasFacetValues(Map<String, List<String>> values) =>
    values.values.any((v) => v.isNotEmpty);
