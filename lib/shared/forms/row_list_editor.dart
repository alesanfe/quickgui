import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/shared/widgets/labeled_icon.dart';

/// One editable column inside a [RowListEditor] row.
class RowFieldSpec {
  const RowFieldSpec(
    this.label, {
    this.hint,
    this.flex = 1,
    this.keyboardType,
    this.browseForDirectory = false,
  });

  final String label;
  final String? hint;
  final int flex;
  final TextInputType? keyboardType;

  /// Adds a folder-pick button after the field that writes the chosen
  /// path into it — avoids splitting paths typed with spaces.
  final bool browseForDirectory;
}

/// Shared row-list editor (QGUI-DEV-001): a list of removable rows, each
/// holding one TextEditingController per [columns] entry. Every edit
/// re-serialises through [onSync] so the caller's storage format
/// (comma pairs, space lists, two controllers…) stays unchanged, and
/// [validate] surfaces the first problem as a single error line.
class RowListEditor extends StatefulWidget {
  const RowListEditor({
    required this.columns,
    required this.initialRows,
    required this.onSync,
    required this.validate,
    required this.addLabel,
    required this.removeTooltip,
    this.label,
    this.helper,
    this.separators = const [],
    this.extraActions,
    super.key,
  });

  final List<RowFieldSpec> columns;

  /// Initial cell values — `initialRows[r][c]` seeds row r, column c.
  final List<List<String>> initialRows;

  /// Called after every edit with the raw cell texts as `rows[r][c]`;
  /// the caller trims/serialises them into its controller(s).
  final void Function(List<List<String>> rows) onSync;

  /// Returns the first validation problem across rows, or null.
  final String? Function(BuildContext context, List<List<String>> rows)
  validate;

  final String addLabel;
  final String removeTooltip;
  final String? label;
  final String? helper;

  /// Widget rendered between column i and i+1 — e.g. an arrow or a ':'
  /// (must hold `columns.length - 1` entries when non-empty).
  final List<Widget> separators;

  /// Extra buttons laid out beside "Add" — `rows` are the current cell
  /// values and `addRow` appends a row, e.g. a host-detected device.
  final List<Widget> Function(
    BuildContext context,
    List<List<String>> rows,
    void Function(List<String> values) addRow,
  )?
  extraActions;

  @override
  State<RowListEditor> createState() => _RowListEditorState();
}

class _RowListEditorState extends State<RowListEditor> {
  late List<List<TextEditingController>> _rows;

  @override
  void initState() {
    super.initState();
    _rows = [
      for (final values in widget.initialRows)
        [for (final v in values) TextEditingController(text: v)],
    ];
  }

  @override
  void dispose() {
    for (final row in _rows) {
      for (final cell in row) {
        cell.dispose();
      }
    }
    super.dispose();
  }

  List<List<String>> get _values => [
    for (final row in _rows) [for (final cell in row) cell.text],
  ];

  void _sync() {
    widget.onSync(_values);
    setState(() {});
  }

  void _addRow([List<String>? values]) {
    _rows.add([
      for (var c = 0; c < widget.columns.length; c++)
        TextEditingController(
          text: values != null && c < values.length ? values[c] : '',
        ),
    ]);
    _sync();
  }

  void _removeRow(int i) {
    for (final cell in _rows[i]) {
      cell.dispose();
    }
    _rows.removeAt(i);
    _sync();
  }

  /// NET-01: row order is load-bearing (extra_macs pairs by position),
  /// so rows move one slot at a time rather than via drag handles.
  void _moveRow(int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= _rows.length) return;
    final row = _rows.removeAt(i);
    _rows.insert(j, row);
    _sync();
  }

  /// Deep copy — each duplicated cell gets its own controller so the
  /// copy doesn't fight the original for the same editing state.
  void _duplicateRow(int i) {
    _rows.insert(i + 1, [
      for (final cell in _rows[i]) TextEditingController(text: cell.text),
    ]);
    _sync();
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.validate(context, _values);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.label != null)
          Text(widget.label!, style: Theme.of(context).textTheme.labelLarge),
        if (widget.helper != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: Text(
              widget.helper!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        for (var i = 0; i < _rows.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                for (var c = 0; c < widget.columns.length; c++) ...[
                  if (c > 0 && widget.separators.length >= c)
                    widget.separators[c - 1],
                  Expanded(
                    flex: widget.columns[c].flex,
                    child: TextFormField(
                      controller: _rows[i][c],
                      keyboardType: widget.columns[c].keyboardType,
                      decoration: InputDecoration(
                        labelText: widget.columns[c].label,
                        hintText: widget.columns[c].hint,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => _sync(),
                    ),
                  ),
                  if (widget.columns[c].browseForDirectory)
                    IconButton(
                      tooltip: context.t('Browse'),
                      icon: labeledIcon(
                        const Icon(Icons.folder_open, size: 20),
                        context.t('Browse'),
                      ),
                      onPressed: () async {
                        final dir = await FilePicker.getDirectoryPath(
                          dialogTitle: context.t('Pick a folder'),
                        );
                        if (dir != null && dir.isNotEmpty) {
                          _rows[i][c].text = dir;
                          _sync();
                        }
                      },
                    ),
                ],
                IconButton(
                  tooltip: context.t('Move up'),
                  icon: labeledIcon(
                    const Icon(Icons.arrow_upward, size: 18),
                    context.t('Move up'),
                  ),
                  onPressed: i == 0 ? null : () => _moveRow(i, -1),
                ),
                IconButton(
                  tooltip: context.t('Move down'),
                  icon: labeledIcon(
                    const Icon(Icons.arrow_downward, size: 18),
                    context.t('Move down'),
                  ),
                  onPressed: i == _rows.length - 1
                      ? null
                      : () => _moveRow(i, 1),
                ),
                IconButton(
                  tooltip: context.t('Duplicate'),
                  icon: labeledIcon(
                    const Icon(Icons.copy, size: 18),
                    context.t('Duplicate'),
                  ),
                  onPressed: () => _duplicateRow(i),
                ),
                IconButton(
                  tooltip: widget.removeTooltip,
                  icon: labeledIcon(
                    const Icon(Icons.remove_circle_outline),
                    widget.removeTooltip,
                  ),
                  onPressed: () => _removeRow(i),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.add, size: 18),
                label: Text(widget.addLabel),
                onPressed: _addRow,
              ),
              ...?widget.extraActions?.call(context, _values, _addRow),
            ],
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline,
                  size: 16,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
