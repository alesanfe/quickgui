/// OVF descriptor → quickemu conf mapping (S-14.1/S-14.2).
///
/// Pure domain: parses the OVF XML envelope (OVF 1.x, as emitted by
/// VirtualBox and VMware) and extracts the fields quickemu can honour.
/// Unsupported elements are reported, never silently dropped — the
/// importer must surface them to the user.
library;

/// Parsed OVF envelope: the translatable VM description plus the
/// disk files referenced inside the package.
class OvfDescriptor {
  const OvfDescriptor._({
    this.name = '',
    this.cpuCount,
    this.memoryMb,
    this.diskRefs = const [],
    this.networkMode,
    this.unsupported = const [],
  });

  final String name;
  final int? cpuCount;
  final int? memoryMb;

  /// Disk image hrefs carried inside the package (vmdk/vdi/vhd/qcow2).
  final List<String> diskRefs;

  /// 'nat' | 'bridged' | null — OVF networks map to quickemu `network=`.
  final String? networkMode;

  /// Elements seen but not translatable (e.g. sound, USB controllers,
  /// shared folders) — shown to the user as import warnings.
  final List<String> unsupported;

  /// Quickemu conf keys derived from the descriptor. Only keys with a
  /// real OVF source are emitted — quickemu defaults cover the rest.
  Map<String, String> get confOverrides => {
    if (cpuCount != null) 'cpu_cores': '$cpuCount',
    if (memoryMb != null) 'ram': '${memoryMb}M',
    if (networkMode == 'bridged') 'network': 'bridge',
  };

  /// Minimal OVF parse: name, cpu/mem RASD items, disk file refs,
  /// network mode. Regex-based (no xml dep) — OVF envelopes are
  /// well-formed vendor output, not hostile input, but malformed XML
  /// yields an empty descriptor rather than a crash.
  factory OvfDescriptor.parse(String xml) {
    final name =
        RegExp('<VirtualSystem[^>]*ovf:id="([^"]+)"')
            .firstMatch(xml)
            ?.group(1) ??
        RegExp('<Name>([^<]+)</Name>').firstMatch(xml)?.group(1) ??
        '';

    // RASD items: <Item>…ResourceType>3 (CPU) / 4 (RAM)…VirtualQuantity —
    // order of RASD children varies by exporter, so scan per-Item.
    // Returns the quantity plus the item's own AllocationUnits — the
    // units must be read from THIS item: another resource declaring
    // 'byte * 2^10' must not rescale the RAM quantity.
    ({int? quantity, String units})? rasdScan(String type) {
      for (final m in RegExp(
        '<Item>(.*?)</Item>',
        dotAll: true,
      ).allMatches(xml)) {
        final item = m.group(1)!;
        if (!item.contains('<rasd:ResourceType>$type<')) continue;
        final q = RegExp(
          r'<rasd:(?:Virtual)?Quantity>(\d+)</rasd:(?:Virtual)?Quantity>',
        ).firstMatch(item);
        if (q == null) continue;
        final units =
            RegExp('<rasd:AllocationUnits>([^<]*)</rasd:AllocationUnits>')
                .firstMatch(item)
                ?.group(1) ??
            '';
        return (quantity: int.tryParse(q.group(1)!), units: units);
      }
      return null;
    }

    final cpu = rasdScan('3')?.quantity;
    final ram = rasdScan('4');
    var mem = ram?.quantity;
    // AllocationUnits byte * 2^10 → KiB; convert to MiB. Absent units
    // in VMware output default to MiB, VirtualBox declares MiB anyway.
    if (mem != null && (ram?.units ?? '').contains('byte * 2^10')) {
      mem = (mem / 1024).round();
    }

    final fileById = <String, String>{};
    // Attribute order varies by exporter (VirtualBox writes href
    // before id; our own OVA writes id first) — scan each attr.
    for (final m in RegExp(r'<(?:ovf:)?File\b[^>]*>').allMatches(xml)) {
      var id = '';
      var href = '';
      for (final a in RegExp(
        'ovf:(id|href)="([^"]+)"',
      ).allMatches(m.group(0)!)) {
        if (a.group(1) == 'id') {
          id = a.group(2)!;
        } else {
          href = a.group(2)!;
        }
      }
      if (id.isNotEmpty && href.isNotEmpty) fileById[id] = href;
    }
    final disks = <String>{
      for (final m in RegExp(
        '<(?:ovf:)?Disk[^>]*ovf:fileRef="([^"]+)"',
      ).allMatches(xml))
        fileById[m.group(1)!] ?? m.group(1)!,
      for (final m in RegExp(
        '<(?:ovf:)?Disk[^>]*ovf:href="([^"]+)"',
      ).allMatches(xml))
        m.group(1)!,
    }.toList();

    final net = RegExp('<(?:rasd:)?Connection[^>]*>([^<]+)</')
        .firstMatch(xml)
        ?.group(1)
        ?.toLowerCase();
    final networkMode = net == null
        ? null
        : (net.contains('bridged') ? 'bridged' : 'nat');

    final unsupported = <String>[
      if (xml.contains('ResourceType>6<')) 'scsi-controller',
      if (xml.contains('ResourceType>23<')) 'usb',
      if (xml.contains('ResourceType>35<')) 'sound',
      if (xml.contains('SharedFolder')) 'shared-folders',
      if (xml.contains('ResourceType>20<')) 'floppy/optical media',
    ];
    return OvfDescriptor._(
      name: name,
      cpuCount: cpu,
      memoryMb: mem,
      diskRefs: disks,
      networkMode: networkMode,
      unsupported: unsupported,
    );
  }
}
