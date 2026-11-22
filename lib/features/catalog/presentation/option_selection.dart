import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/presentation/selection_chrome.dart';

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

  /// Per-option resolved tag ids — computed once; facets and filtering
  /// both read this map.
  late final Map<String, Set<String>> _optionTags = _resolveTags();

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

  @override
  void dispose() {
    _scrollController.dispose();
    focusNode.dispose();
    super.dispose();
  }

  List<Option> get _filtered {
    final out = widget.version.options.where((e) {
      if (!e.option.toLowerCase().contains(term.toLowerCase())) {
        return false;
      }
      final tags = _optionTags[e.option] ?? const <String>{};
      return tagsMatchFacets(tags, _facets);
    }).toList();
    out.sort(
      (a, b) => ascending
          ? compareOptionStrings(a.option, b.option)
          : compareOptionStrings(b.option, a.option),
    );
    return out;
  }

  Map<String, List<String>> get _facetValues => facetValuesFor(
    widget.version.options.map((o) => _optionTags[o.option] ?? const {}),
  );

  bool get _showFacets => hasFacetValues(_facetValues);

  void _clearFilters() {
    setState(() {
      term = "";
      _facets.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    final facetValues = _facetValues;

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
                child: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Theme.of(context).canvasColor,
                    ),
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
                                  hintText: context.t('Search option'),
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
                      itemCount: list.length,
                      itemBuilder: (context, index) {
                        final item = list[index];
                        return Card(
                          child: ListTile(
                            title: Text(item.option),
                            onTap: () {
                              Navigator.of(context).pop(item);
                            },
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
