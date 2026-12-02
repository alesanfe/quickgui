import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

/// A labelled cascading submenu inside [VmActionsMenu] — low-frequency
/// actions group under it so the root menu fits the window.
class _Submenu {
  const _Submenu(this.label, this.values, this.icon);
  final String label;
  final Set<String> values;
  final IconData icon;
}

/// Overflow menu for a VM: converts the builder's flat
/// PopupMenuEntry list into a grouped menu with section headers
/// (Configure / Lifecycle / Maintenance / Snapshots / Delete).
/// Rarely-used clusters cascade into submenus so the root menu
/// stays short enough to show without scrolling.
class VmActionsMenu extends StatelessWidget {
  const VmActionsMenu({
    required this.icon,
    required this.tooltip,
    required this.constraints,
    required this.onSelected,
    required this.itemBuilder,
    super.key,
  });

  final Widget icon;
  final String tooltip;
  final BoxConstraints constraints;
  final void Function(String) onSelected;
  final List<PopupMenuEntry<String>> Function(BuildContext) itemBuilder;

  /// A group is (header label, members); a member is either a flat
  /// value or a _Submenu that cascades the listed values one level.
  /// Snapshots/backups/exports share a Data & recovery group so the
  /// snapshot entry is no longer an orphan at the bottom
  /// (QGUI-MENU-001).
  static const _groups = <(String, List<Object>)>[
    // Lifecycle first — Start/Pause/Resume is the most frequent menu
    // operation; it used to sit below the whole Configure group
    // (VISTA-031).
    (
      'Lifecycle',
      [
        'start',
        'pause',
        'resume',
        _Submenu('Guest & power', {
          'reset',
          'suspend',
          'screenshot',
          'send-keys',
          'guest-agent',
          'serial-console',
          'monitor-console',
        }, Icons.terminal),
        _Submenu('Start options', {
          'start-profile',
          'start-offline',
          'launch-plan',
        }, Icons.tune),
      ],
    ),
    (
      'Configure',
      [
        'settings',
        'tags',
        _Submenu('Hardware', {
          'resources',
          'display',
          'bootnet',
          'devices',
          'shared',
        }, Icons.memory),
      ],
    ),
    ('Data & recovery', ['snapshot', 'backup', 'export']),
    (
      'Maintenance',
      [
        'resize',
        'clone',
        _Submenu('Advanced', {
          'folder',
          'config',
          'doctor',
          'verify',
          'migrate-toml',
          'move',
          'hotplug',
          'shortcut',
          'remove-shortcut',
        }, Icons.handyman),
      ],
    ),
  ];

  static bool _claimed(String? value) => _groups.any(
    (g) =>
        g.$2.any((m) => m is _Submenu ? m.values.contains(value) : m == value),
  );

  @override
  Widget build(BuildContext context) {
    final entries = itemBuilder(context)
        .whereType<PopupMenuItem<String>>()
        .toList();
    return MenuAnchor(
      // Lift the menu so its top clears the anchor row: the panel can
      // then extend to the viewport bottom and the full grouped list —
      // including Snapshots and Delete — shows without scrolling.
      alignmentOffset: const Offset(0, -112),
      builder: (context, controller, child) => IconButton(
        tooltip: tooltip,
        icon: icon,
        onPressed: () {
          if (controller.isOpen) {
            controller.close();
          } else {
            controller.open();
          }
        },
      ),
      menuChildren: [
        for (final group in _groups) ...[
          if (entries.any(
            (e) => group.$2.any(
              (m) => m is _Submenu ? m.values.contains(e.value) : m == e.value,
            ),
          )) ...[
            _header(context, _menuLabel(context, group.$1)),
            ..._groupChildren(context, group.$2, entries),
          ],
        ],
        // Safety net: values not claimed by any group still render —
        // silently dropping them makes menu entries unreachable.
        for (final entry in entries.where(
          (e) => e.value != 'delete' && !_claimed(e.value),
        ))
          _menuItem(context, entry),
        if (entries.any((e) => e.value == 'delete')) ...[
          const Divider(height: 8),
          for (final entry in entries.where((e) => e.value == 'delete'))
            _menuItem(context, entry),
        ],
      ],
    );
  }

  /// Group/submenu msgid → localized label. Literal `context.t()`
  /// arms keep every msgid visible to the i18n extractor — a dynamic
  /// `context.t(key)` would never reach the catalog.
  static String _menuLabel(BuildContext context, String msgid) =>
      switch (msgid) {
        'Lifecycle' => context.t('Lifecycle'),
        'Configure' => context.t('Configure'),
        'Data & recovery' => context.t('Data & recovery'),
        'Maintenance' => context.t('Maintenance'),
        'Guest & power' => context.t('Guest & power'),
        'Start options' => context.t('Start options'),
        'Hardware' => context.t('Hardware'),
        'Advanced' => context.t('Advanced'),
        _ => msgid,
      };

  /// A single menu entry — compact density keeps the full menu
  /// inside the window: less vertical padding per row means the
  /// destructive Delete stays visible without scrolling at ~800px
  /// heights.
  Widget _menuItem(BuildContext context, PopupMenuItem<String> entry) =>
      MenuItemButton(
        style: MenuItemButton.styleFrom(
          visualDensity: const VisualDensity(vertical: -2),
          padding: EdgeInsets.zero,
          minimumSize: const Size(0, 32),
        ),
        onPressed: !entry.enabled || entry.value == null
            ? null
            : () => onSelected(entry.value!),
        child: SizedBox(
          width: 240,
          // Strip the default vertical tile padding — the menu is
          // dense by design so every entry fits the window height.
          child: ListTileTheme(
            data: const ListTileThemeData(
              minVerticalPadding: 0,
              minTileHeight: 32,
            ),
            child: entry.child ?? const SizedBox(),
          ),
        ),
      );

  /// Section header above a group's entries.
  Widget _header(BuildContext context, String label) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
    child: Text(
      label.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.8,
      ),
    ),
  );

  /// A group's entries — submenu members cascade one level, flat
  /// members get a slight indent under the header so the visual
  /// hierarchy is readable without relying on order alone
  /// (QGUI-MENU-002).
  List<Widget> _groupChildren(
    BuildContext context,
    List<Object> members,
    List<PopupMenuItem<String>> entries,
  ) => [
    for (final member in members)
      if (member is _Submenu) ...[
        if (entries.any((e) => member.values.contains(e.value)))
          SubmenuButton(
            style: SubmenuButton.styleFrom(
              visualDensity: const VisualDensity(vertical: -2),
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 32),
            ),
            leadingIcon: Icon(member.icon),
            menuChildren: [
              for (final entry in entries.where(
                (e) => member.values.contains(e.value),
              ))
                _menuItem(context, entry),
            ],
            child: SizedBox(
              width: 240,
              child: Text(_menuLabel(context, member.label)),
            ),
          ),
      ] else ...[
        for (final entry in entries.where((e) => e.value == member))
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: _menuItem(context, entry),
          ),
      ],
  ];
}
