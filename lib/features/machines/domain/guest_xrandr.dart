/// DISP-06: one connected output in `xrandr` output —
/// `Virtual-1 connected primary 1920x1080+0+0 (…) 0mm x 0mm`.
class XrandrOutput {
  const XrandrOutput(
    this.name, {
    required this.primary,
    required this.width,
    required this.height,
    required this.x,
    required this.y,
  });
  final String name;
  final bool primary;
  final int width;
  final int height;
  final int x;
  final int y;
}

/// Parses `xrandr` connected-output lines. Disconnected outputs are
/// skipped; a missing geometry (0x0+0+0) still yields an entry since
/// the output exists. Returns null when nothing parses (non-Xorg
/// guest, wayland, agent error text).
List<XrandrOutput>? parseXrandrOutputs(String out) {
  final re = RegExp(
    r'^(\S+)\s+connected\s+(primary\s+)?(\d+)x(\d+)\+(\d+)\+(\d+)',
  );
  final outputs = <XrandrOutput>[];
  for (final line in out.split('\n')) {
    final m = re.firstMatch(line.trim());
    if (m == null) continue;
    outputs.add(
      XrandrOutput(
        m.group(1)!,
        primary: m.group(2) != null,
        width: int.parse(m.group(3)!),
        height: int.parse(m.group(4)!),
        x: int.parse(m.group(5)!),
        y: int.parse(m.group(6)!),
      ),
    );
  }
  return outputs.isEmpty ? null : outputs;
}
