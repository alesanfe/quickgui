import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'mac_field.dart';
import 'row_list_editor.dart';

/// NET-01/NET-05: structured editor for `extra_nics` (+ parallel
/// `extra_macs`). Each row is a NIC mode (`user`, `restrict`, `passt`,
/// `bridge:<iface>`) with an optional MAC. The launcher pairs
/// `extra_macs[i]` with `extra_nics[i]`, so MACs must form a prefix —
/// a gap row cannot be followed by a MAC'd one (validated inline).
class ExtraNicsEditor extends StatelessWidget {
  const ExtraNicsEditor({
    required this.controller,
    required this.macsController,
    required this.label,
    this.helper,
    super.key,
  });

  /// Bound to `extra_nics` — comma list of modes.
  final TextEditingController controller;

  /// Bound to `extra_macs` — comma list parallel to the modes.
  final TextEditingController macsController;
  final String label;
  final String? helper;

  static const modes = {'user', 'restrict', 'passt'};

  static bool isValidNicMode(String v) {
    final m = v.trim();
    // The backend splits extra_nics on whitespace AND commas — a mode
    // with internal whitespace ('bridge: br0') would reload as two
    // broken entries, so it must be rejected at edit time.
    if (m.contains(' ') || m.contains('\t')) return false;
    return modes.contains(m) ||
        (m.startsWith('bridge:') && m.length > 'bridge:'.length) ||
        // NET-04: isolated VM↔VM segment (socket,mcast in the launcher).
        (m.startsWith('internal:') && m.length > 'internal:'.length) ||
        // NET-02/07: managed net with optional 802.1Q tag.
        (m.startsWith('qenet:') && m.length > 'qenet:'.length);
  }

  /// Parses `user, bridge:br0` → rows; MACs come from [macsRaw].
  /// Whitespace splits too — hand-written confs use the backend's
  /// space-separated list form. Empty fragments are dropped before
  /// indexing so nic↔mac positions stay aligned.
  static List<List<String>> parseRows(String nicsRaw, String macsRaw) {
    final macs = [
      for (final m in macsRaw.split(RegExp(r'[\s,]+')))
        if (m.trim().isNotEmpty) m.trim(),
    ];
    final nics = [
      for (final n in nicsRaw.split(RegExp(r'[\s,]+')))
        if (n.trim().isNotEmpty) n.trim(),
    ];
    return [
      for (final (i, n) in nics.indexed)
        [n, if (i < macs.length) macs[i] else ''],
    ];
  }

  static String _joinModes(List<List<String>> rows) =>
      rows.map((r) => r[0].trim()).where((m) => m.isNotEmpty).join(', ');

  /// Serialises MACs while they form a valid prefix; on a gap the
  /// raw typed list still goes through so the inline error explains
  /// what the launcher would pair wrongly.
  static String _joinMacs(List<List<String>> rows) {
    final macs = <String>[];
    var closed = false;
    for (final r in rows) {
      if (r[0].trim().isEmpty) continue;
      final mac = r[1].trim();
      if (mac.isEmpty) {
        closed = true;
        continue;
      }
      macs.add(closed ? '' : mac);
    }
    return macs.where((m) => m.isNotEmpty).join(', ');
  }

  @override
  Widget build(BuildContext context) => RowListEditor(
    label: label,
    helper: helper,
    columns: [
      RowFieldSpec(
        context.t('Mode'),
        hint: 'user / bridge:br0 / internal:lab',
        flex: 3,
      ),
      RowFieldSpec(context.t('MAC (optional)'), hint: '52:54:00:…', flex: 2),
    ],
    initialRows: parseRows(controller.text, macsController.text),
    onSync: (rows) {
      controller.text = _joinModes(rows);
      macsController.text = _joinMacs(rows);
    },
    validate: (context, rows) {
      var macLess = false;
      for (final r in rows) {
        final mode = r[0].trim();
        final mac = r[1].trim();
        if (mode.isEmpty && mac.isEmpty) continue;
        if (!isValidNicMode(mode)) {
          return context.t(
            'Use user, restrict, passt, bridge:<interface>, internal:<segment> or qenet:<name>[:vlan]',
          );
        }
        if (mac.isNotEmpty && !MacField.macPattern.hasMatch(mac)) {
          return context.t('Enter a valid MAC address');
        }
        if (mac.isEmpty) {
          macLess = true;
        } else if (macLess) {
          return context.t(
            'A NIC without MAC can only come after the MAC-addressed ones — positions pair 1:1',
          );
        }
      }
      return null;
    },
    addLabel: context.t('Add network interface'),
    removeTooltip: context.t('Remove interface'),
  );
}
