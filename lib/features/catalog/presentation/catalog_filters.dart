import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/presentation/catalog_labels.dart';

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
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.t('Cancel')),
            ),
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

Future<void> showCatalogMetadata(
  BuildContext context,
  OperatingSystem os,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(os.name),
    content: SizedBox(
      width: 640,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(
                'Descriptive tags are curated. Unknown or untested does not mean broken. Architecture declarations describe the system, not every release.',
              ),
            ),
            const SizedBox(height: 12),
            for (final category in CatalogTagCategory.values) ...[
              Text(
                catalogCategoryLabel(context, category),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              SelectableText(
                os.tags
                        .where(
                          (id) =>
                              catalogTagCategories[id]?.contains(category) ==
                              true,
                        )
                        .isEmpty
                    ? context.t('Not reported')
                    : os.tags
                          .where(
                            (id) =>
                                catalogTagCategories[id]?.contains(category) ==
                                true,
                          )
                          .map((id) => catalogTagLabel(context, id))
                          .join(' · '),
              ),
              const SizedBox(height: 8),
            ],
            if (os.metadata.ranking != null) Text(os.metadata.ranking!.reason),
            const Divider(),
            Text(
              context.t('Evidence and scope'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final claim in os.metadata.claims)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: SelectableText(
                  '${catalogTagLabel(context, claim.tag)} — ${claim.evidence.kind.name}\n'
                  '${claim.evidence.source}\n'
                  '${claim.release ?? '*'} / ${claim.edition ?? '*'} / ${claim.architecture ?? '*'}'
                  '${claim.evidence.observedAt == null ? '' : '\n${claim.evidence.observedAt!.toIso8601String()}'}',
                ),
              ),
            for (final artifact in os.metadata.artifacts)
              ExpansionTile(
                title: Text(
                  '${artifact.release.isEmpty ? '*' : artifact.release} / '
                  '${artifact.edition.isEmpty ? '*' : artifact.edition} / '
                  '${artifact.architecture ?? context.t('Not reported')}',
                ),
                children: [
                  SelectableText(
                    os.metadata
                        .tagsFor(
                          release: artifact.release,
                          edition: artifact.edition,
                          architecture: artifact.architecture,
                        )
                        .map((id) => catalogTagLabel(context, id))
                        .join(' · '),
                  ),
                  for (final entry in <String, Object?>{
                    context.t('Minimum RAM (MiB)'):
                        artifact.requirements.minimumRamMiB,
                    context.t('Recommended RAM (MiB)'):
                        artifact.requirements.recommendedRamMiB,
                    context.t('Minimum disk (GiB)'):
                        artifact.requirements.minimumDiskGiB,
                    context.t('Recommended disk (GiB)'):
                        artifact.requirements.recommendedDiskGiB,
                    context.t('Minimum CPU cores'):
                        artifact.requirements.minimumCpuCores,
                    context.t('UEFI required'):
                        artifact.requirements.requiresUefi,
                    context.t('TPM required'):
                        artifact.requirements.requiresTpm,
                    context.t('Image format'): artifact.format,
                    context.t('Language'): artifact.language,
                    context.t('Download size (bytes)'): artifact.downloadBytes,
                    context.t('Checksum'): artifact.checksum,
                    context.t('Download URL'): artifact.downloadUrl,
                    context.t('Publication date'): artifact.publishedAt
                        ?.toIso8601String(),
                    context.t('End of support'): artifact.endOfSupport
                        ?.toIso8601String(),
                  }.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: SelectableText(
                        '${entry.key}: ${entry.value is bool ? (entry.value == true ? context.t('Yes') : context.t('No')) : entry.value ?? context.t('Not reported')}',
                      ),
                    ),
                  for (final claim in artifact.claims)
                    SelectableText(
                      '${catalogTagLabel(context, claim.tag)} — ${claim.evidence.source}'
                      '${claim.evidence.observedAt == null ? '' : '\n${claim.evidence.observedAt!.toIso8601String()}'}',
                    ),
                  for (final test in artifact.tests)
                    SelectableText(
                      '${test.result} — ${test.testedAt.toIso8601String()}\n'
                      'Quickemu ${test.quickemuVersion}, QEMU ${test.qemuVersion}\n'
                      '${test.hostArchitecture} → ${test.guestArchitecture}, ${test.firmware}, ${test.acceleration}\n'
                      '${test.evidence.source}\n${test.knownIssues.join('\n')}',
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('Close')),
      ),
    ],
  ),
);
