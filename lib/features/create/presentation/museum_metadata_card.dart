import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:quickgui/features/catalog/domain/catalog_grouping.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';

/// Museum-metadata recap card for curator editions (OS Museum machines).
///
/// Surfaces the same `Detail` map the option picker grouped and
/// filtered on — name, version, date, size, intended emulator, UI
/// types, screenshot count, OS taxonomy and provenance — inside the
/// pre-download customise dialog so the user sees what the slug
/// actually resolves to before committing.
///
/// Renders [SizedBox.shrink] for plain catalogue editions that carry
/// no curator detail, so callers can drop it into a list unconditionally.
class MuseumMetadataCard extends StatelessWidget {
  /// The `Option.detail` map emitted by `quickget --list-json`.
  final Map<String, dynamic>? detail;

  /// The selected option slug — used to suppress a redundant "Name"
  /// row when the museum name equals the slug itself.
  final String slug;

  const MuseumMetadataCard({
    required this.detail,
    required this.slug,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final d = detail;
    if (d == null) return const SizedBox.shrink();

    String? s(String k) {
      final v = d[k];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final name = s('name');
    final version = s('version');
    final date = s('release_date');
    final size = d['size'];
    final bootScript = s('boot_script');
    final uiTypes = s('ui_types');
    final source = s('orig_source_url');
    final debShots = d['deb_shots'];
    final webShots = d['screenshots'];
    // Catalog numbers come from a network JSON — a 1e400 literal
    // decodes to Infinity and num.toInt() throws on it.
    final shotCount =
        (debShots is num && debShots.isFinite ? debShots.toInt() : 0) +
        (webShots is List ? webShots.length : 0);
    final osMap = d['os'];
    final osName = osMap is Map ? osMap['name'] : null;

    // Only render when real curator metadata exists — a stray detail
    // map without any of these fields is not a museum machine.
    if (name == null &&
        version == null &&
        date == null &&
        size == null &&
        bootScript == null &&
        source == null &&
        shotCount == 0 &&
        osName == null) {
      return const SizedBox.shrink();
    }

    final periodEmu = catalogNeedsPeriodEmulator(bootScript);
    final emuName = catalogEmulatorName(catalogEmulatorKey(bootScript));
    final rows = <(String, String)>[
      if (name != null && name != slug) (context.t('Name'), name),
      if (version != null) (context.t('Version'), version),
      if (date != null) (context.t('Release date'), date),
      if (size is num && size.isFinite)
        (context.t('Size'), formatBytes(size.toInt())),
      if (bootScript != null) (context.t('Emulator'), '$emuName ($bootScript)'),
      if (uiTypes != null) (context.t('UI types'), uiTypes),
      if (shotCount > 0) (context.t('Screenshots'), '$shotCount'),
      if (osName is String && osName.isNotEmpty) (context.t('OS'), osName),
    ];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest
            .withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.museum_outlined,
                size: 16,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                context.t('Museum metadata'),
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 110,
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          if (periodEmu)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 15,
                    color: Theme.of(context).colorScheme.tertiary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      context.t(
                        'This machine targets {0}; Quickemu always launches QEMU, so it will run with reduced period accuracy.',
                        args: [emuName],
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.tertiary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (source != null && source.startsWith('http'))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: InkWell(
                onTap: () => launchUrl(Uri.parse(source)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.open_in_new,
                      size: 14,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        context.t('Original source'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          decoration: TextDecoration.underline,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
