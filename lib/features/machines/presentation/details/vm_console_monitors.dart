part of 'vm_console_page.dart';

class _GuestMonitorsDialog extends StatefulWidget {
  const _GuestMonitorsDialog({required this.backend, required this.confPath});
  final VirtualizationBackend backend;
  final String confPath;

  @override
  State<_GuestMonitorsDialog> createState() => _GuestMonitorsDialogState();
}

class _GuestMonitorsDialogState extends State<_GuestMonitorsDialog> {
  List<XrandrOutput> _outputs = const [];
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<GuestExecResult?> _xrandr(List<String> argv) =>
      widget.backend.guestExec(widget.confPath, argv);

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      final r = await _xrandr(['xrandr']);
      if (!mounted) return;
      if (r == null || r.exitCode != 0) {
        setState(() {
          _busy = false;
          _error = r == null
              ? context.t('Guest agent not available')
              : '${r.stdout}${r.stderr}'.trim();
        });
        return;
      }
      final parsed = parseXrandrOutputs(r.stdout);
      setState(() {
        _busy = false;
        _outputs = parsed ?? const [];
        _error = parsed == null
            ? context.t(
                'No X11 outputs — Wayland guests manage monitors themselves',
              )
            : null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = presentedFailureMessage(context, e);
        });
      }
    }
  }

  Future<void> _apply(List<String> argv) async {
    setState(() => _busy = true);
    GuestExecResult? r;
    try {
      r = await _xrandr(argv);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = presentedFailureMessage(context, e);
      });
      return;
    }
    if (!mounted) return;
    final result = r;
    if (result != null && result.exitCode != 0) {
      setState(() {
        _busy = false;
        _error = '${result.stdout}${result.stderr}'.trim();
      });
      return;
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Guest monitors')),
    content: SizedBox(
      width: 420,
      child: _busy
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ),
                for (final o in _outputs)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      o.primary ? Icons.monitor : Icons.monitor_outlined,
                    ),
                    title: Text(o.name),
                    subtitle: Text('${o.width}×${o.height} +${o.x},${o.y}'),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        if (!o.primary)
                          TextButton(
                            onPressed: () => _apply([
                              'xrandr',
                              '--output',
                              o.name,
                              '--primary',
                            ]),
                            child: Text(context.t('Set primary')),
                          ),
                        PopupMenuButton<double>(
                          tooltip: context.t('Scale'),
                          onSelected: (s) => _apply([
                            'xrandr',
                            '--output',
                            o.name,
                            '--scale',
                            '${s}x$s',
                          ]),
                          itemBuilder: (context) => [
                            for (final s in const [0.75, 1.0, 1.25, 1.5, 2.0])
                              PopupMenuItem(value: s, child: Text('×$s')),
                          ],
                          child: const Icon(Icons.zoom_in, size: 18),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : _refresh,
        child: Text(context.t('Refresh')),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('Close')),
      ),
    ],
  );
}

/// Resolves the (host, port) pair QEMU's `-vnc host:display` maps to:
/// TCP 5900 + display number. Published as `vnc,port,host` in
/// `<vm>.ports` by quickemu; falls back to `vnc_listen` in the conf.
(String, int)? vncEndpointFor(String confPath, String vm) {
  final dir = p.dirname(confPath);
  // <vm>.ports lives inside the VM directory — vmDir anchors runtime
  // state at <confdir>/<vm>/<vm>.ports, the same path every other
  // .ports reader uses.
  final ports = File(p.join(dir, vm, '$vm.ports'));
  if (ports.existsSync()) {
    // .ports is external content and a file that stats fine can still
    // be unreadable — a failed read degrades to the conf fallback,
    // it must not throw into the console's unawaited _init.
    List<String> lines;
    try {
      lines = ports.readAsLinesSync();
    } catch (_) {
      lines = const [];
    }
    for (final line in lines) {
      final parts = line.split(',');
      if (parts.length >= 2 && parts[0].trim() == 'vnc') {
        final port = int.tryParse(parts[1]);
        if (port != null) {
          return (
            parts.length > 2 && parts[2].trim().isNotEmpty
                ? parts[2].trim()
                : '127.0.0.1',
            port,
          );
        }
      }
    }
  }
  final conf = File(confPath);
  if (!conf.existsSync()) return null;
  String? display;
  String? listen;
  List<String> lines;
  try {
    lines = conf.readAsLinesSync();
  } catch (_) {
    return null;
  }
  for (final line in lines) {
    final m = RegExp(r'^(\w+)\s*=\s*"?([^"#]*)"?').firstMatch(line);
    if (m == null) continue;
    if (m.group(1) == 'display') display = m.group(2)?.trim();
    if (m.group(1) == 'vnc_listen') listen = m.group(2)?.trim();
  }
  // quickemu-launch emits -vnc for both display modes (display.go) —
  // spice+vnc exists precisely to feed the embedded console.
  if (display != 'vnc' && display != 'spice+vnc') return null;
  listen ??= '127.0.0.1:0';
  final i = listen.lastIndexOf(':');
  final disp = int.tryParse(i >= 0 ? listen.substring(i + 1) : listen);
  if (disp == null) return null;
  final host = (i > 0 && listen.substring(0, i).isNotEmpty)
      ? listen.substring(0, i)
      : '127.0.0.1';
  return (host, 5900 + disp);
}
