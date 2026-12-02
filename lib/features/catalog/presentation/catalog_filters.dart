import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/presentation/catalog_labels.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';

class CatalogFilters extends StatelessWidget {
  const CatalogFilters({
    required this.systems,
    required this.selected,
    required this.onChanged,
    super.key,
  });
  final List<OperatingSystem> systems;
  final Map<CatalogTagCategory, Set<String>> selected;
  final ValueChanged<Map<CatalogTagCategory, Set<String>>> onChanged;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: Text(context.t('Catalogue filters')),
    subtitle: Text(
      context.t(
        'Any tag within a category; all selected categories must match.',
      ),
    ),
    childrenPadding: const EdgeInsets.all(12),
    children: [
      if (selected.values.any((ids) => ids.isNotEmpty))
        TextButton(
          onPressed: () => onChanged({}),
          child: Text(context.t('Clear filters')),
        ),
      ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.3,
        ),
        child: SingleChildScrollView(
          child: Column(
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final category in CatalogTagCategory.values)
                    OutlinedButton(
                      onPressed: () => _choose(context, category),
                      child: Text(
                        '${catalogCategoryLabel(context, category)}'
                        '${selected[category]?.isNotEmpty == true ? ' (${selected[category]!.length})' : ''}',
                      ),
                    ),
                ],
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final entry in selected.entries)
                    for (final id in entry.value)
                      InputChip(
                        label: Text(catalogTagLabel(context, id)),
                        onDeleted: () => onChanged({
                          ...selected,
                          entry.key: {...entry.value}..remove(id),
                        }),
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Future<void> _choose(
    BuildContext context,
    CatalogTagCategory category,
  ) async {
    final draft = {...?selected[category]};
    final candidates =
        [
          for (final e in catalogTagCategories.entries)
            if (e.value.contains(category)) CatalogTag(e.key, category),
        ]..sort(
          (a, b) => catalogTagLabel(
            context,
            a.id,
          ).compareTo(catalogTagLabel(context, b.id)),
        );
    final counts = {
      for (final tag in candidates)
        tag.id: systems
            .where(
              (os) => os.matchesFilters(
                CatalogFilter(
                  selected: {
                    ...selected,
                    category: {tag.id},
                  },
                ),
              ),
            )
            .length,
    };
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(catalogCategoryLabel(context, category)),
          content: SizedBox(
            width: 480,
            height: 400,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(
                    'Counts reflect the other filters. Zero means no matching metadata, not incompatibility.',
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: [
                      for (final tag in candidates)
                        CheckboxListTile(
                          dense: true,
                          title: Text(catalogTagLabel(context, tag.id)),
                          subtitle: Text(tag.id),
                          secondary: Text('${counts[tag.id]}'),
                          value: draft.contains(tag.id),
                          onChanged: (value) => setDialogState(() {
                            value == true
                                ? draft.add(tag.id)
                                : draft.remove(tag.id);
                          }),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => setDialogState(draft.clear),
              child: Text(context.t('Clear')),
            ),
            const DialogCancelButton(),
            FilledButton(
              onPressed: () => Navigator.pop(context, draft),
              child: Text(context.t('Apply filters')),
            ),
          ],
        ),
      ),
    );
    if (result != null && context.mounted) {
      onChanged({...selected, category: result});
    }
  }
}
