import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';

/// Compact search/filter input shared by the list pages: dense field,
/// leading search icon and a clear button that appears once a query
/// is present. Keeps the affordance identical across Machines,
/// Activity, Settings, the serial console and external-run filters.
class FilterSearchField extends StatefulWidget {
  const FilterSearchField({
    required this.hint,
    required this.onChanged,
    this.controller,
    this.focusNode,
    this.value,
    this.outlined = false,
    this.iconSize,
    this.style,
    this.contentPadding,
    super.key,
  });

  final String hint;
  final ValueChanged<String> onChanged;

  /// Bound controller — when provided, the clear button empties it
  /// instead of relying on [value].
  final TextEditingController? controller;
  final FocusNode? focusNode;

  /// Current query for state-managed callers (settings pages); when
  /// [controller] is set the field reads the query from it instead.
  /// Without either, an internal controller mirrors [value] so the
  /// visible text always matches the active filter.
  final String? value;

  /// Outline border — page-level search bars (settings, activity)
  /// use it; inline filters inside dense toolbars leave it off.
  final bool outlined;

  /// Smaller icon inside tight toolbars (serial console, run filters).
  final double? iconSize;
  final TextStyle? style;
  final EdgeInsetsGeometry? contentPadding;

  @override
  State<FilterSearchField> createState() => _FilterSearchFieldState();
}

class _FilterSearchFieldState extends State<FilterSearchField> {
  /// Owned only when the caller passed no controller; mirrors the
  /// widget's `value` so a state-managed query stays visible (and
  /// followable) in the field itself.
  TextEditingController? _owned;

  TextEditingController get _effective =>
      widget.controller ?? (_owned ??= TextEditingController());

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _owned = TextEditingController(text: widget.value ?? '');
    }
  }

  @override
  void didUpdateWidget(FilterSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final owned = _owned;
    final v = widget.value;
    // External resets ("clear filters") must reach the visible text;
    // skip when already equal so typing never resets the cursor.
    if (widget.controller == null &&
        owned != null &&
        v != null &&
        owned.text != v) {
      owned.text = v;
    }
  }

  @override
  void dispose() {
    _owned?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _effective.text;
    return TextField(
      controller: _effective,
      focusNode: widget.focusNode,
      style: widget.style,
      decoration: InputDecoration(
        isDense: true,
        prefixIcon: Icon(Icons.search, size: widget.iconSize),
        hintText: widget.hint,
        border: widget.outlined ? const OutlineInputBorder() : null,
        contentPadding: widget.contentPadding,
        suffixIcon: query.isEmpty
            ? null
            : LabeledIconButton(
                icon: Icons.clear,
                label: context.t('Clear search'),
                iconSize: widget.iconSize,
                onPressed: () {
                  _effective.clear();
                  widget.onChanged('');
                },
              ),
      ),
      onChanged: widget.onChanged,
    );
  }
}
