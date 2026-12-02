import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'row_list_editor.dart';

/// Structured editor for `vendor:product` USB passthrough pairs
/// (QGUI-DEV-001): rows of two validated hex fields instead of raw
/// comma-separated syntax. [controller] keeps the quickemu text
/// (`046d:c52b, 0781:5567`) so serialisation is unchanged.
class UsbDeviceEditor extends StatelessWidget {
  const UsbDeviceEditor({
    required this.controller,
    required this.label,
    this.helper,
    this.detectDevices,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? helper;

  /// When provided, an extra "Detect on host" action lists the host's
  /// USB devices and lets the user pick them into rows — so nobody
  /// types IDs from memory (V-04).
  final Future<List<({String vendorId, String productId, String label})>>
  Function()?
  detectDevices;

  static final _hex4 = RegExp(r'^[0-9a-fA-F]{4}$');

  /// Whitespace splits too — hand-written confs use the backend's
  /// space-separated list form.
  static List<(String, String)> parse(String raw) => [
    for (final part in raw.split(RegExp(r'[\s,]+')))
      if (part.trim().isNotEmpty)
        switch (part.trim().split(':')) {
          [final v, final p] => (v.trim(), p.trim()),
          _ => (part.trim(), ''),
        },
  ];

  /// `vendor:product` pairs joined by `, `. A fragment with an empty
  /// product slot serialises verbatim — appending ':' would make
  /// 'a:b:c' grow a colon every edit cycle.
  static String serialise(List<(String, String)> rows) => rows
      .where((r) => r.$1.trim().isNotEmpty || r.$2.trim().isNotEmpty)
      .map((r) {
        final p = r.$2.trim();
        return p.isEmpty ? r.$1.trim() : '${r.$1.trim()}:$p';
      })
      .join(', ');

  Future<void> _detect(
    BuildContext context,
    List<List<String>> rows,
    void Function(List<String> values) addRow,
  ) async {
    final detect = detectDevices;
    if (detect == null) return;
    final devices = await detect();
    if (!context.mounted) return;
    if (devices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t('No USB devices found — is lsusb installed?'),
          ),
        ),
      );
      return;
    }
    final picked = await showDialog<(String, String)>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t('USB devices on this host')),
        children: [
          for (final d in devices)
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.pop(context, (d.vendorId, d.productId)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.label.isEmpty ? context.t('Unknown device') : d.label,
                    ),
                    Text(
                      '${d.vendorId}:${d.productId}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return;
    // Skip duplicates — passing the same device twice would confuse
    // the backend's passthrough setup.
    final exists = rows.any(
      (r) =>
          r[0].trim().toLowerCase() == picked.$1.toLowerCase() &&
          r[1].trim().toLowerCase() == picked.$2.toLowerCase(),
    );
    if (!exists) {
      addRow([picked.$1, picked.$2]);
    }
  }

  @override
  Widget build(BuildContext context) => RowListEditor(
    label: label,
    helper: helper,
    columns: [
      RowFieldSpec(context.t('Vendor ID'), hint: '046d'),
      RowFieldSpec(context.t('Product ID'), hint: 'c52b'),
    ],
    separators: const [
      Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text(':')),
    ],
    initialRows: [
      for (final (v, p) in parse(controller.text)) [v, p],
    ],
    onSync: (rows) => controller.text = UsbDeviceEditor.serialise([
      for (final r in rows) (r[0], r[1]),
    ]),
    validate: (context, rows) {
      for (final r in rows) {
        if (r[0].trim().isEmpty && r[1].trim().isEmpty) continue;
        if (!_hex4.hasMatch(r[0].trim()) || !_hex4.hasMatch(r[1].trim())) {
          return context.t(
            'Use 4-digit hexadecimal IDs, for example 046d:c52b',
          );
        }
      }
      return null;
    },
    addLabel: context.t('Add USB device'),
    removeTooltip: context.t('Remove device'),
    extraActions: detectDevices == null
        ? null
        : (context, rows, addRow) => [
            TextButton.icon(
              icon: const Icon(Icons.usb, size: 18),
              label: Text(context.t('Detect on this host')),
              onPressed: () => _detect(context, rows, addRow),
            ),
          ],
  );
}
