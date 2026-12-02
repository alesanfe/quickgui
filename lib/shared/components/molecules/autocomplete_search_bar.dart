import 'package:flutter/material.dart';

/// Search row used by the catalogue pickers: a search icon plus a
/// collapsed [TextField] bound to the autocomplete's [focusNode],
/// inside a canvas-coloured bar. Keeps the three picker search bars
/// (OS, version, option) identical.
class AutocompleteSearchBar extends StatelessWidget {
  const AutocompleteSearchBar({
    required this.hint,
    required this.focusNode,
    required this.onChanged,
    this.controller,
    super.key,
  });

  final String hint;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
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
                    controller: controller,
                    decoration: InputDecoration.collapsed(hintText: hint),
                    onChanged: onChanged,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
