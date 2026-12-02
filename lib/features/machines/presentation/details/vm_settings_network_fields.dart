// Network-mode field + shared-segment member list for VM settings —
// split out of vm_settings_fields.dart. Same library (`part of`
// vm_settings_page), extension on _SectionCard.
part of 'vm_settings_page.dart';

extension on _SectionCard {
  /// Network mode picker — fixed modes map to known values; 'Bridged'
  /// reveals the interface field bound to the same controller
  /// (QGUI-NET-001).
  Widget _networkModeField(
    BuildContext context,
    String key,
    TextEditingController controller,
    String label,
    String? help,
    String? errorText,
  ) {
    const modes = {'', 'none', 'restrict', 'passt'};
    const bridgeToken = '__bridge__';
    const internalToken = '__internal__';
    const managedToken = '__qenet__';
    // internal:<seg> and qenet:<name> are their own modes — anything
    // else outside the fixed modes is a bridge interface name.
    final isInternal = controller.text.startsWith('internal:');
    final isQenet = controller.text.startsWith('qenet:');
    final isBridge =
        !isInternal && !isQenet && !modes.contains(controller.text);
    if (!state._networkBridgedInit) {
      state._networkBridgedInit = true;
      state._networkBridged = isBridge;
    }
    final selected = isInternal
        ? internalToken
        : isQenet
        ? managedToken
        : isBridge
        ? bridgeToken
        : controller.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          initialValue: selected,
          decoration: InputDecoration(
            labelText: label,
            helperText: help,
            helperMaxLines: 4,
            errorText: errorText,
            border: const OutlineInputBorder(),
          ),
          items: [
            DropdownMenuItem(
              value: '',
              child: Text(
                context.t('User NAT (default)'),
                style: TextStyle(
                  fontStyle: FontStyle.italic,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            DropdownMenuItem(
              value: 'restrict',
              child: Text(context.t('Isolated user network (restrict)')),
            ),
            const DropdownMenuItem(value: 'passt', child: Text('passt')),
            DropdownMenuItem(
              value: 'none',
              child: Text(context.t('Disconnected (none)')),
            ),
            DropdownMenuItem(
              value: internalToken,
              child: Text(context.t('Internal segment (VM↔VM only)…')),
            ),
            DropdownMenuItem(
              value: managedToken,
              child: Text(context.t('Managed host-only network (qenet)…')),
            ),
            DropdownMenuItem(
              value: bridgeToken,
              child: Text(context.t('Bridged interface…')),
            ),
          ],
          onChanged: (value) {
            state._networkBridged = value == bridgeToken;
            if (value == internalToken) {
              // Seed the segment name the launcher expects — the
              // suffix field below rewrites it as the user types.
              if (!controller.text.startsWith('internal:')) {
                controller.text = 'internal:';
              }
            } else if (value == managedToken) {
              if (!controller.text.startsWith('qenet:')) {
                controller.text = 'qenet:';
              }
            } else if (value != bridgeToken) {
              controller.text = value ?? '';
            }
            // controller edits trigger a rebuild via the field
            // listener; bridge/internal mode itself needs a poke.
            state.rebuildFields();
          },
        ),
        if (state._networkBridged) ...[
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            decoration: InputDecoration(
              labelText: context.t('Bridge interface'),
              hintText: 'br0',
              isDense: true,
              border: const OutlineInputBorder(),
            ),
            validator: (raw) => state._validateKey(key, raw ?? ''),
          ),
        ],
        if (isInternal) ...[
          const SizedBox(height: 8),
          TextFormField(
            initialValue: controller.text.substring('internal:'.length),
            onChanged: (v) {
              // Keep the internal: prefix while the field is empty —
              // dropping the mode entirely would flip the dropdown
              // back to NAT mid-typing; validation flags the name.
              controller.text = 'internal:$v';
            },
            decoration: InputDecoration(
              labelText: context.t('Internal segment name'),
              hintText: 'lab',
              helperText: context.t(
                'VMs sharing the name see each other; no host or '
                'Internet access, and no DHCP — set IPs in the guest.',
              ),
              helperMaxLines: 3,
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
          // NET-04: a segment is shared state across confs — show
          // which other library VMs join it so "who can reach this
          // VM" is answerable without opening every conf.
          _segmentMembers(context, controller.text, 'internal:'),
        ],
        if (isQenet) ...[
          const SizedBox(height: 8),
          TextFormField(
            initialValue: controller.text.substring('qenet:'.length),
            onChanged: (v) {
              controller.text = 'qenet:$v';
            },
            decoration: InputDecoration(
              labelText: context.t('Managed network name'),
              hintText: 'lan1',
              helperText: context.t(
                'Private host-only network with DHCP (quickemu-net); '
                'VMs on the same name reach each other and the host.',
              ),
              helperMaxLines: 3,
              isDense: true,
              border: const OutlineInputBorder(),
            ),
            validator: (raw) =>
                state._validateKey(key, raw == null ? 'qenet:' : 'qenet:$raw'),
          ),
          _segmentMembers(context, controller.text, 'qenet:'),
        ],
      ],
    );
  }

  /// Member list for a shared-segment network (`internal:`/`qenet:`)
  /// — the primary network key and every extra_nics row count as
  /// membership.
  Widget _segmentMembers(BuildContext context, String netValue, String prefix) {
    if (!netValue.startsWith(prefix)) return const SizedBox.shrink();
    final seg = netValue.substring(prefix.length);
    if (seg.isEmpty) return const SizedBox.shrink();
    final members = state.ref
        .watch(vmLibraryProvider)
        .asData
        ?.value
        .where((m) {
          if (m.name == state.widget.vmName) return false;
          if (m.values['network'] == '$prefix$seg') return true;
          return parseVmArray(m.values['extra_nics'] ?? '')
              .contains('$prefix$seg');
        })
        .map((m) => m.name)
        .toList();
    if (members == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            members.isEmpty ? Icons.hub_outlined : Icons.link,
            size: 16,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              members.isEmpty
                  ? context.t(
                      'No other VM is on "{0}" yet — give the same '
                      'segment name to another VM to link them.',
                      args: [seg],
                    )
                  : context.t('On "{0}": {1}', args: [seg, members.join(', ')]),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
