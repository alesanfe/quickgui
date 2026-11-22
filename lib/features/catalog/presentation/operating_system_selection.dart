import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'package:quickgui/features/catalog/application/load_catalog.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/presentation/catalog_labels.dart';
import 'package:quickgui/features/catalog/presentation/catalog_filters.dart';
import 'package:quickgui/features/catalog/presentation/os_icon.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/presentation/shared/process_output_dialog.dart';
import 'package:quickgui/shared/components/molecules/empty_state.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';

class OperatingSystemSelection extends ConsumerStatefulWidget {
  const OperatingSystemSelection({super.key});

  @override
  ConsumerState<OperatingSystemSelection> createState() =>
      _OperatingSystemSelectionState();
}

class _OperatingSystemSelectionState
    extends ConsumerState<OperatingSystemSelection> {
  String term = "";
  final focusNode = FocusNode();
  final _search = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  int _retry = 0;
  Future<List<OperatingSystem>>? _retryCatalogue;
  Map<CatalogTagCategory, Set<String>> _filters = {};

  @override
  void initState() {
    focusNode.requestFocus();
    super.initState();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    focusNode.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Per-OS catalogue actions: `--show` prints the release matrix,
  /// `--open-homepage` opens the project page, `--update` refreshes the
  /// cached release data for that OS.
  Future<void> _osAction(OperatingSystem os, String action) async {
    final flag = switch (action) {
      'show' => '--show',
      'homepage' => '--open-homepage',
      'url' => '--url',
      _ => '--update',
    };
    ProcResult result;
    try {
      result = await ref.read(backendProvider).runQuickget([flag, os.code]);
    } catch (e) {
      if (!mounted) return;
      showAppFailureSnackBar(context, e);
      return;
    }
    if (!mounted) return;
    if (flag == '--open-homepage') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.exitCode == 0
                ? context.t('Opened homepage for {0}', args: [os.name])
                : context.t(
                    'Could not open homepage ({0})',
                    args: ['${result.exitCode}'],
                  ),
          ),
        ),
      );
    } else {
      showProcessOutputDialog(context, [result]);
    }
  }

  @override
  Widget build(BuildContext context) {
    // One watch for the whole list — a per-row ref.watch inside
    // itemBuilder registered a dependency per visible row (VISTA-040).
    final icons = ref.watch(osIconsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('Select operating system')),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          child: Padding(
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
                          controller: _search,
                          decoration: InputDecoration.collapsed(
                            hintText: context.t('Search operating system'),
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
          ),
        ),
      ),
      body: Scrollbar(
        controller: _scrollController,
        child: FutureBuilder(
          // _retry re-runs loadOperatingSystems when the catalogue fails;
          // the provider holds a fixed Future, so a retry must bypass it.
          future: _retry == 0
              ? ref.watch(osCatalogueProvider)
              : (_retryCatalogue ??= loadOperatingSystems(
                  ref.read(backendProvider),
                )),
          builder:
              (
                BuildContext context,
                AsyncSnapshot<List<OperatingSystem>> snapshot,
              ) {
                if (snapshot.hasError || snapshot.data == null) {
                  if (snapshot.connectionState == ConnectionState.done ||
                      snapshot.hasError) {
                    return _errorState(context);
                  }
                }
                if (snapshot.hasData) {
                  final List<OperatingSystem> list = snapshot.data!
                      .where(
                        (os) => os.matchesCatalogue(
                          term,
                          CatalogFilter(selected: _filters),
                          label: (id) => catalogTagLabel(context, id),
                        ),
                      )
                      .toList();
                  // OS-003: "no matches for X" is a different state
                  // from "catalogue unavailable" — name the term and
                  // offer a one-tap clear instead of a dead list.
                  if (list.isEmpty && snapshot.data!.isNotEmpty) {
                    return Column(
                      children: [
                        _catalogueFilters(snapshot.data!),
                        Expanded(child: _noMatchState(context)),
                      ],
                    );
                  }
                  if (list.isEmpty) {
                    return Center(
                      child: Text(context.t('The catalogue is empty')),
                    );
                  }
                  return Column(
                    children: [
                      _catalogueFilters(snapshot.data!),
                      Text(
                        context.t(
                          '{0} systems match',
                          args: ['${list.length}'],
                        ),
                      ),
                      Expanded(
                        child: ListView.builder(
                          controller: _scrollController,
                          itemCount: list.length,
                          itemBuilder: (context, index) =>
                              _osCard(context, list[index], icons),
                        ),
                      ),
                    ],
                  );
                } else {
                  return _loadingState(context);
                }
              },
        ),
      ),
    );
  }

  Iterable<String> _cardTags(OperatingSystem os) {
    final bases = os.tags
        .where(
          (id) =>
              catalogTagCategories[id]?.contains(CatalogTagCategory.base) ==
              true,
        )
        .toList();
    if (bases.contains('ubuntu-based')) bases.remove('debian-based');
    return [
      os.metadata.family.tagId,
      ...os.tags
          .where(
            (id) =>
                catalogTagCategories[id]?.contains(
                  CatalogTagCategory.purpose,
                ) ==
                true,
          )
          .take(2),
      ...bases.take(1),
      if (os.tags.contains('popular')) 'popular',
    ].take(5);
  }

  Widget _catalogueFilters(List<OperatingSystem> systems) => CatalogFilters(
    systems: systems,
    selected: _filters,
    onChanged: (value) => setState(() => _filters = value),
  );

  Widget _osCard(
    BuildContext context,
    OperatingSystem item,
    Map<String, String> icons,
  ) {
    // Decorative — the row's name text announces the OS; OsIcon falls
    // back to a deterministic letter avatar for catalogue entries
    // without a bundled SVG (89% of them).
    final icon = OsIcon(code: item.code, icons: icons);
    return Card(
      child: ListTile(
        title: Text(item.name),
        // A "0 versions" subtitle reads as a broken
        // catalogue — only show the count when the
        // backend actually reported versions. The second line is the
        // one-liner `quickget --show` reports for the OS.
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final id in _cardTags(item))
                  Chip(
                    label: Text(
                      catalogTagLabel(context, id),
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    side: BorderSide.none,
                  ),
              ],
            ),
            if (item.versions.isNotEmpty)
              Text(
                item.versions.length == 1
                    ? context.t('1 version')
                    : context.t(
                        '{0} versions',
                        args: ['${item.versions.length}'],
                      ),
              ),
            if (item.description != null)
              Text(
                item.description!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
        leading: icon,
        // Menu + chevron: tapping the row navigates,
        // and the chevron advertises that affordance.
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PopupMenuButton<String>(
              tooltip: context.t('Details'),
              icon: const Icon(Icons.more_vert),
              onSelected: (action) => action == 'metadata'
                  ? showCatalogMetadata(context, item)
                  : _osAction(item, action),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'metadata',
                  child: Text(context.t('Catalogue metadata')),
                ),
                // Iconed entries scan faster than four
                // bare text lines (VISTA-035).
                PopupMenuItem(
                  value: 'show',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.info_outline, size: 20),
                    title: Text(context.t('Show release info')),
                  ),
                ),
                PopupMenuItem(
                  value: 'homepage',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.public, size: 20),
                    title: Text(context.t('Open homepage')),
                  ),
                ),
                PopupMenuItem(
                  value: 'url',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.link, size: 20),
                    title: Text(context.t('Show download URLs')),
                  ),
                ),
                PopupMenuItem(
                  value: 'update',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.fact_check_outlined, size: 20),
                    title: Text(context.t('Check for updates')),
                  ),
                ),
              ],
            ),
            Icon(
              Icons.chevron_right,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ],
        ),
        onTap: () {
          Navigator.of(context).pop(item);
        },
      ),
    );
  }

  Widget _loadingState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(context.t('Loading available downloads')),
        ],
      ),
    );
  }

  Widget _errorState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.cloud_off,
            size: 48,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 16),
          Text(
            context.t(
              'Could not load the OS catalogue. Check that quickget is installed and try again.',
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => setState(() {
              _retry++;
              _retryCatalogue = null;
            }),
            icon: const Icon(Icons.refresh),
            label: Text(context.t('Retry')),
          ),
        ],
      ),
    );
  }

  Widget _noMatchState(BuildContext context) {
    return Center(
      child: EmptyState(
        icon: Icons.search_off,
        title: context.t('No results'),
        message: context.t('No operating systems match "{0}"', args: [term]),
        action: OutlinedButton(
          onPressed: () {
            setState(() {
              term = '';
              _search.clear();
              _filters = {};
            });
          },
          child: Text(context.t('Clear search')),
        ),
      ),
    );
  }
}
