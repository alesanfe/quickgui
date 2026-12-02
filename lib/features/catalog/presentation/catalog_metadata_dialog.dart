import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/presentation/catalog_labels.dart';

/// Curated catalogue metadata dialog — descriptive tags per category,
/// ranking rationale, evidence claims and per-artifact requirements.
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
