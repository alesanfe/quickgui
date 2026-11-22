part of 'vm_settings_page.dart';

/// Labels + choices + help live in the state so both the search filter
/// and the section card use one source of truth.
extension on _VmSettingsPageState {
  String _labelFor(BuildContext context, String key) => switch (key) {
    'ram' => context.t('Memory'),
    'cpu_cores' => context.t('CPU cores'),
    'disk_size' => context.t('Virtual disk capacity'),
    'boot' => context.t('Firmware'),
    'guest_os' => context.t('Guest OS'),
    'display' => context.t('Display'),
    'viewer' => context.t('Display viewer'),
    'sound_card' => context.t('Sound card'),
    'sound_duplex' => context.t('Audio codec (duplex)'),
    'network' => context.t('Network mode or bridge interface'),
    'bridge' => context.t('Legacy bridge interface'),
    'vlan' => context.t('VLAN ID (managed network)'),
    'macaddr' => context.t('MAC address'),
    'port_forwards' => context.t('Forwarded ports'),
    'public_dir' => context.t('Shared host folder'),
    'usb_devices' => context.t('USB devices'),
    'gpu_passthrough' => context.t('GPU passthrough'),
    'iso' => context.t('Installation ISO'),
    'img' => context.t('Recovery image'),
    'fixed_iso' => context.t('Additional ISO'),
    'floppy' => context.t('Floppy image'),
    'tpm' => context.t('TPM 2.0'),
    'secureboot' => context.t('Secure Boot'),
    'width' => context.t('Display width (px)'),
    'height' => context.t('Display height (px)'),
    'fullscreen' => context.t('Fullscreen'),
    'gl' => context.t('VirGL acceleration'),
    'access' => context.t('SPICE/display access'),
    'ssh_access' => context.t('SSH access mode'),
    'ssh_port' => context.t('SSH forwarded port'),
    'spice_port' => context.t('SPICE port'),
    'spice_tls' => context.t('SPICE TLS encryption'),
    'ipv6' => context.t('IPv6 (user networking)'),
    'ipv6_net' => context.t('IPv6 prefix (optional)'),
    'monitor' => context.t('QEMU monitor channel'),
    'serial' => context.t('Serial console channel'),
    'keyboard' => context.t('Keyboard device'),
    'keyboard_layout' => context.t('Keyboard layout (-k)'),
    'mouse' => context.t('Mouse device'),
    'usb_controller' => context.t('USB input controller'),
    'braille' => context.t('Braille support'),
    'cpu_pinning' => context.t('CPU pinning (core list)'),
    'preallocation' => context.t('Disk preallocation'),
    'disk_compress' => context.t('Disk compression'),
    'disk_encrypt' => context.t('Disk encryption'),
    'extra_args' => context.t('Extra QEMU arguments'),
    'ignore_tsc_warning' => context.t('Ignore TSC warning'),
    'extra_nics' => context.t('Additional network interfaces'),
    'extra_disks' => context.t('Additional disk images'),
    'storage' => context.t('System disk controller'),
    _ => key,
  };

  /// Label for the explicit "unset" ('') dropdown choice — empty in the
  /// .conf means the backend applies its own default (VMFORM-01).
  String _defaultChoiceLabel(BuildContext context, String key) => switch (key) {
    'network' => context.t('User NAT (default)'),
    // Effective upstream defaults (quickemu-launch conf getters):
    // secureboot/tpm fall back to off, gl to on, boot to efi,
    // display to none — naming the real value beats 'Backend default'.
    'secureboot' ||
    'tpm' ||
    'spice_tls' ||
    'ipv6' => context.t('Off (default)'),
    'monitor' || 'serial' => context.t('Socket (default)'),
    'keyboard' => context.t('USB (default)'),
    'mouse' => context.t('Tablet (default)'),
    'usb_controller' => context.t('XHCI (default)'),
    'fullscreen' ||
    'braille' ||
    'ignore_tsc_warning' => context.t('Disabled (default)'),
    'gl' => context.t('On (default)'),
    'access' || 'ssh_access' => context.t('Local (default)'),
    'display' => context.t('None (default)'),
    'sound_card' => context.t('None (default)'),
    'boot' => context.t('EFI (default)'),
    _ => context.t('Default'),
  };
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.fields,
    required this.state,
    this.errorCount = 0,
    this.header,
    super.key,
  });

  final String title;
  final List<(String, TextEditingController)> fields;
  final _VmSettingsPageState state;
  final int errorCount;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    if (fields.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
                if (errorCount > 0)
                  Chip(
                    avatar: Icon(
                      Icons.error_outline,
                      size: 16,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    label: Text(
                      context.t('{0} invalid', args: ['$errorCount']),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (header != null) ...[header!, const SizedBox(height: 8)],
            for (final (key, controller) in fields)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: _field(context, key, controller),
              ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    BuildContext context,
    String key,
    TextEditingController controller,
  ) {
    final label = state._labelFor(context, key);
    final errorText = state._errors[key];
    final choices = _choicesFor(key);
    final help = _helpFor(context, key);

    // Structured editors share the same controllers/validators as the
    // specialised dialogs (QGUI-ALLSET-006).
    final structured = _structuredField(
      context,
      key,
      controller,
      label,
      help,
      errorText,
    );
    if (structured != null) return structured;
    if (choices != null && key != 'network') {
      // VMFORM-01: an empty .conf value used to render a blank dropdown —
      // ambiguous between "backend default" and "not configured". Every
      // choice list now carries an explicit '' item with a label; selecting
      // it keeps serialising the empty string, so saved confs are
      // unchanged. Per-key labels (e.g. User NAT for '') live in
      // _defaultChoiceLabel.
      final items = <String>{
        '',
        ...choices,
        if (controller.text.isNotEmpty) controller.text,
      };
      return DropdownButtonFormField<String>(
        initialValue: controller.text,
        decoration: InputDecoration(
          labelText: label,
          helperText: help,
          helperMaxLines: 4,
          errorText: errorText,
          border: const OutlineInputBorder(),
        ),
        items: items
            .map(
              (value) => DropdownMenuItem(
                value: value,
                child: value.isEmpty
                    ? Text(
                        state._defaultChoiceLabel(context, key),
                        style: TextStyle(
                          fontStyle: FontStyle.italic,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      )
                    : Text(value),
              ),
            )
            .toList(),
        onChanged: (value) => controller.text = value ?? '',
      );
    }
    final field = TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        helperText: help,
        helperMaxLines: 6,
        errorText: errorText,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      validator: (raw) => state._validateKey(key, raw ?? ''),
    );
    // Small numeric fields (cores, ports, px) get a matching width
    // instead of a full-row field for a 1-2 digit value (VISTA-037).
    const narrow = {
      'cpu_cores',
      'width',
      'height',
      'ssh_port',
      'spice_port',
      'vlan',
    };
    if (narrow.contains(key)) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: field,
      );
    }
    return field;
  }

  /// Fixed dropdown options per key — `null` means free text.
  List<String>? _choicesFor(String key) {
    return switch (key) {
      'boot' => ['efi', 'legacy'],
      'secureboot' || 'tpm' => ['on', 'off'],
      'network' => ['', 'none', 'restrict', 'passt'],
      'display' => ['spice', 'spice+vnc', 'sdl', 'gtk', 'none', 'vnc'],
      'fullscreen' ||
      'braille' ||
      'ignore_tsc_warning' ||
      'spice_tls' => ['', 'on'],
      'ipv6' => ['', 'on'],
      'gl' => ['', 'on', 'off'],
      'access' || 'ssh_access' => ['', 'local', 'remote'],
      'monitor' || 'serial' => ['', 'socket', 'telnet', 'none'],
      'keyboard' => ['', 'usb', 'virtio', 'ps2'],
      'mouse' => ['', 'tablet', 'usb', 'virtio', 'ps2'],
      'usb_controller' => ['', 'ehci', 'xhci', 'none'],
      // STO-07: values the launcher's whitelist accepts — anything else
      // fails validation on start.
      'preallocation' => ['', 'off', 'metadata', 'falloc', 'full'],
      // STO-09: '' keeps the tuned default (virtio-blk for most OSes);
      // the launcher emits the system disk on the chosen controller.
      'storage' => ['', 'nvme', 'sata', 'ide', 'scsi'],
      'disk_compress' => ['', 'zstd', 'zlib'],
      // STO-05: luks is the launcher's only cipher; it is qcow2-only.
      'disk_encrypt' => ['', 'luks'],
      'sound_card' => [
        '',
        'intel-hda',
        'ich9-intel-hda',
        'ac97',
        'es1370',
        'sb16',
        'usb-audio',
        'virtio-sound-pci',
        'none',
      ],
      'sound_duplex' => ['', 'hda-duplex', 'hda-micro', 'hda-output'],
      _ => null,
    };
  }

  /// Localised helper text per key — `null` when a field needs none.
  String? _helpFor(BuildContext context, String key) {
    return switch (key) {
      'network' => context.t(
        'restrict = isolated user network. none = disconnected. '
        'Bridged joins the host bridge interface (for example br0).',
      ),
      'disk_size' => context.t(
        'Declared capacity only — use Resize disk in the machine menu '
        'to grow the real image.',
      ),
      'port_forwards' => context.t(
        'Quickemu forwards both TCP and UDP on all host interfaces. Only available with user NAT/restricted networking. Saved rules apply at next launch; use "Apply port forwards" on a running machine for a live reload — rules it cannot apply stay pending, never shown as active.',
      ),
      'public_dir' => context.t(
        'Share only a trusted folder. Guest access can expose host files; permissions and guest tools still apply.',
      ),
      'usb_devices' => context.t(
        'USB vendor:product identifiers to pass through. Disconnecting host devices may interrupt other applications.',
      ),
      'gpu_passthrough' => context.t(
        'PCI address of a GPU or NIC dedicated to the guest, for example 0000:01:00.0. Requires VFIO/IOMMU set up on the host.',
      ),
      'access' => context.t(
        'local = host-only display access, remote = listen on all interfaces, or a specific host/IP to bind.',
      ),
      'spice_tls' => context.t(
        'Encrypts every SPICE channel with a per-VM certificate: the '
        'launcher generates a private CA plus server cert under '
        '<vm>/tls on first start (keys are 0600). Only applies to TCP '
        'access — remote or an explicit bind address; it is ignored on '
        'the local unix socket. Connect with '
        'spicy --spice-ca-file <vm>/tls/ca-cert.pem.',
      ),
      'ipv6' => context.t(
        'Enables the slirp IPv6 stack (fec0::/64 with DHCPv6/SLAAC) on '
        'user or restrict networking. Bridge and passt modes already '
        'reach IPv6 through the host and ignore this toggle.',
      ),
      'ipv6_net' => context.t(
        'Overrides the built-in fec0::/64 slirp prefix, for example '
        'fd00::/64. Implies IPv6 — the toggle does not need to be on. '
        'User/restrict modes only.',
      ),
      'vlan' => context.t(
        '802.1Q tag 1-4094 for the primary NIC on a managed '
        '(qenet) network: same-VLAN guests reach each other but are '
        'isolated from other VLANs and the gateway — use static IPs '
        'or an in-VLAN DHCP server. Ignored/invalid on other modes.',
      ),
      'monitor' || 'serial' => context.t(
        'telnet enables the matching Attach action in the VM menu; socket keeps a unix socket channel.',
      ),
      'cpu_pinning' => context.t(
        'Comma-separated host CPU ids to pin vCPUs to, for example 0,1. Must not exceed the available cores.',
      ),
      'extra_args' => context.t(
        'Appended verbatim to the QEMU command line. Unsupported or invalid flags prevent the VM from starting.',
      ),
      'secureboot' => context.t('Requires EFI firmware.'),
      'preallocation' => context.t(
        'full/falloc reserve the disk now (faster I/O, no thin '
        'provisioning); metadata allocates structures only; off is the '
        'default sparse image. Applies when the image is created.',
      ),
      'disk_compress' => context.t(
        'Compress the qcow2 image at create time — smaller disk at a '
        'small CPU cost (zstd recommended). Applies when the image is '
        'created.',
      ),
      'disk_encrypt' => context.t(
        'LUKS-encrypt the qcow2 image at create time. The key is a '
        '0600 <disk>.key file next to the image — losing it loses the '
        'disk. Requires qcow2; ignored once the image exists.',
      ),
      'tpm' => context.t('Needs the swtpm package on the host.'),
      'extra_nics' => context.t(
        'Extra NICs after the primary one: user, restrict, passt or '
        'bridge:<iface> per row, with an optional MAC each. Changes '
        'apply on the next boot.',
      ),
      'extra_disks' => context.t(
        'Additional disk images attached as virtio-blk drives. Format '
        'is optional (qcow2 default); missing files are skipped with '
        'a launch warning. Remote URIs also work: iscsi://, rbd:, '
        'nbd://, ssh://, gluster:// — credentials stay in the URI '
        'options QEMU itself parses. TRIM/discard (unmap) is passed '
        'through — guests that '
        'support it reclaim freed space.',
      ),
      'storage' => context.t(
        'Switches the system disk controller: nvme, sata (AHCI), ide '
        '(legacy ATA) or scsi (virtio-scsi). Only change it for guests '
        'that need it — existing installs may lose their boot device.',
      ),
      // Distinct conf key honoured by older quickemu — the Network mode
      // "Bridged" option writes the modern network= form, so this field
      // is labelled legacy and explains when to prefer it.
      'bridge' => context.t(
        'Older quickemu read bridge= for bridged networking. Prefer '
        'Network mode → Bridged on new backends; keep both only for '
        'mixed-version hosts.',
      ),
      _ => null,
    };
  }

  /// Specialised editors keyed by conf field — returns `null` for
  /// keys that fall back to dropdown/free-text handling.
  Widget? _structuredField(
    BuildContext context,
    String key,
    TextEditingController controller,
    String label,
    String? help,
    String? errorText,
  ) {
    switch (key) {
      case 'ram' || 'disk_size':
        // Short numeric inputs at full width invite misreading the
        // unit — cap them so the field matches its content (VISTA-037).
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: SizeField(
            controller: controller,
            label: label,
            helper: help,
            errorText: errorText,
            units: key == 'disk_size'
                ? const ['G', 'M', 'T']
                : const ['G', 'M'],
          ),
        );
      case 'macaddr':
        return MacField(controller: controller, label: label, helper: help);
      case 'extra_nics':
        // The parallel extra_macs controller is managed by the same
        // editor — positions pair 1:1 in the launcher's confList.
        return ExtraNicsEditor(
          controller: controller,
          macsController: state._controllerFor('extra_macs'),
          label: label,
          helper: help,
        );
      case 'extra_disks':
        return ExtraDisksEditor(
          controller: controller,
          label: label,
          helper: help,
        );
      case 'port_forwards':
        return PortForwardEditor(
          controller: controller,
          label: label,
          helper: help,
        );
      case 'usb_devices':
        return UsbDeviceEditor(
          controller: controller,
          label: label,
          helper: help,
          detectDevices: () => state.ref.read(hostProbeProvider).usbDevices(),
        );
      case 'gpu_passthrough':
        return GpuPickerField(
          controller: controller,
          label: label,
          helper: help,
          errorText: errorText,
          detectGpus: () => state.ref.read(hostProbeProvider).gpuDevices(),
          iommuAvailable: () =>
              state.ref.read(hostProbeProvider).iommuAvailable(),
        );
      case 'public_dir':
        return PathPickerField(
          controller: controller,
          label: label,
          helper: help,
        );
      // File-path fields get the same browse-and-validate treatment as
      // directories — a mistyped ISO path only failed at boot before.
      case 'iso' || 'img' || 'fixed_iso' || 'floppy':
        return PathPickerField(
          controller: controller,
          label: label,
          helper: help,
          isDirectory: false,
        );
      case 'viewer':
        return ViewerSelector(
          controller: controller,
          label: label,
          helper: help,
          available: state._viewerAvailable,
        );
      case 'network':
        return _networkModeField(
          context,
          key,
          controller,
          label,
          help,
          errorText,
        );
      default:
        return null;
    }
  }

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
