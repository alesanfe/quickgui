import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/shared/components/organisms/section_card.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';

/// Live resource monitor for a running VM (S-08): balloon memory,
/// disk I/O rates and process CPU% sampled from QMP `--stats` plus
/// `/proc/<pid>/stat`, drawn as sparklines over the last ~120 samples.
/// MET-04: a range selector filters the visible window (1m/5m/all).
class VmMonitorCard extends ConsumerStatefulWidget {
  const VmMonitorCard({required this.confPath, super.key});

  final String confPath;

  @override
  ConsumerState<VmMonitorCard> createState() => _VmMonitorCardState();
}

class _VmMonitorCardState extends ConsumerState<VmMonitorCard> {
  /// Null means "show the whole buffer".
  Duration? _range = const Duration(minutes: 5);
  int? _ramLimit;

  /// MET-02: metric keys hidden via the filter chips — lets the user
  /// pick which series to compare instead of always showing all six.
  final Set<String> _hidden = {};

  bool _reconnecting = false;

  /// STO-10: tap-to-reconnect on the Disk I/O error chip — asks the
  /// backend to blockdev-reopen every failed block node (the only
  /// QEMU-supported retry for a dead remote transport). The sampler
  /// clears the chip on its next round when the reopen sticks.
  Future<void> _reconnectDisks() async {
    final vm = widget.confPath
        .split('/')
        .last
        .replaceAll(RegExp(r'\.conf$'), '');
    setState(() => _reconnecting = true);
    final r = await ref.read(backendProvider).reconnectDisks(vm);
    if (!mounted) return;
    setState(() => _reconnecting = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r.exitCode == 0
              ? context.t('Failed disks reopened')
              : context.t('Reconnect failed — the endpoint may still be down'),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // Allocated RAM from the conf (ram="4G") → balloon threshold base.
    final raw = ref.read(vmConfigStoreProvider).read(widget.confPath, 'ram');
    _ramLimit = _parseSize(raw);
  }

  /// Parses "4G"/"4096M"/"2T" conf sizes into bytes.
  static int? _parseSize(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final m = RegExp(
      r'^(\d+)([KMGTP]?)',
      caseSensitive: false,
    ).firstMatch(raw.trim());
    if (m == null) return null;
    final n = int.tryParse(m.group(1)!);
    if (n == null) return null;
    const mult = {
      '': 1,
      'K': 1 << 10,
      'M': 1 << 20,
      'G': 1 << 30,
      'T': 1 << 40,
    };
    return n * (mult[m.group(2)!.toUpperCase()] ?? 1);
  }

  @override
  Widget build(BuildContext context) {
    final all =
        ref
            .watch(vmStatsSamplerProvider(widget.confPath))
            .whenData((v) => v)
            .value ??
        const <VmSample>[];
    final range = _range;
    final cutoff = DateTime.now().subtract(range ?? const Duration(days: 365));
    final samples = all.where((s) => !s.at.isBefore(cutoff)).toList();
    if (samples.isEmpty) {
      return const SizedBox.shrink();
    }
    final last = samples.last;
    return SectionCard(context.t('Resources'), [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Row(
          children: [
            Expanded(
              child: SegmentedButton<Duration?>(
                showSelectedIcon: false,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  textStyle: Theme.of(context).textTheme.labelSmall,
                ),
                segments: [
                  ButtonSegment(
                    value: const Duration(minutes: 1),
                    label: Text(context.t('1m')),
                  ),
                  ButtonSegment(
                    value: const Duration(minutes: 5),
                    label: Text(context.t('5m')),
                  ),
                  ButtonSegment(
                    value: const Duration(minutes: 15),
                    label: Text(context.t('15m')),
                  ),
                  ButtonSegment(value: null, label: Text(context.t('All'))),
                ],
                selected: {_range},
                onSelectionChanged: (s) => setState(() => _range = s.first),
              ),
            ),
            // MET-08: export the full persisted history (not just the
            // visible range) to CSV or JSON for external analysis.
            PopupMenuButton<String>(
              icon: const Icon(Icons.download_outlined, size: 18),
              tooltip: context.t('Export metrics'),
              onSelected: _export,
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'csv',
                  child: Text(context.t('Export CSV')),
                ),
                PopupMenuItem(
                  value: 'json',
                  child: Text(context.t('Export JSON')),
                ),
              ],
            ),
          ],
        ),
      ),
      // MET-07: threshold alerts — CPU sustained >95% or guest memory
      // balloon >90% of allocated RAM surface as warning chips with
      // the breached metric named, not just a red tint.
      if ((last.cpuPercent ?? 0) > 95 ||
          (last.balloonBytes != null &&
              _ramLimit != null &&
              last.balloonBytes! > _ramLimit! * 0.9) ||
          last.blockIoErrors.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Wrap(
            spacing: 8,
            children: [
              if ((last.cpuPercent ?? 0) > 95)
                Tooltip(
                  message: context.t('CPU above 95%'),
                  child: Chip(
                    avatar: Icon(
                      Icons.warning_amber,
                      size: 16,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    label: Text(context.t('High CPU')),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              if (last.balloonBytes != null &&
                  _ramLimit != null &&
                  last.balloonBytes! > _ramLimit! * 0.9)
                Tooltip(
                  message: context.t('Memory above 90% of allocation'),
                  child: Chip(
                    avatar: Icon(
                      Icons.warning_amber,
                      size: 16,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    label: Text(context.t('High memory')),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              // STO-10: query-block io-status ≠ ok — a remote disk
              // (iSCSI/NBD/RBD…) has hit a transport error; the chip
              // names the failing devices and acts as the reconnect
              // control (--reconnect-disks → blockdev-reopen).
              if (last.blockIoErrors.isNotEmpty)
                Tooltip(
                  message: context.t(
                    'Disk I/O error on {0} — tap to reopen the connection',
                    args: [last.blockIoErrors.join(', ')],
                  ),
                  child: ActionChip(
                    avatar: Icon(
                      Icons.cloud_off_outlined,
                      size: 16,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    label: Text(context.t('Disk I/O error')),
                    visualDensity: VisualDensity.compact,
                    onPressed: _reconnecting ? null : _reconnectDisks,
                  ),
                ),
            ],
          ),
        ),
      // MET-02: metric picker — toggle chips select which series are
      // drawn so the user can isolate or compare a subset.
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Wrap(
          spacing: 6,
          children: [
            for (final (key, label) in [
              ('mem', context.t('Memory')),
              ('cpu', context.t('CPU')),
              ('net', context.t('Network')),
              ('disk', context.t('Disk')),
            ])
              FilterChip(
                label: Text(label),
                selected: !_hidden.contains(key),
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    setState(() => v ? _hidden.remove(key) : _hidden.add(key)),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (!_hidden.contains('mem'))
                  _metric(
                    context,
                    context.t('Memory (balloon)'),
                    last.balloonBytes == null
                        ? context.t('n/a')
                        : formatBytes(last.balloonBytes!.toInt()),
                    _spark(
                      samples,
                      context.t('Memory (balloon)'),
                      (s) => s.balloonBytes?.toDouble(),
                    ),
                  ),
                if (!_hidden.contains('mem') && !_hidden.contains('cpu'))
                  const SizedBox(width: 24),
                if (!_hidden.contains('cpu'))
                  _metric(
                    context,
                    context.t(
                      'CPU{0}',
                      args: [
                        if (last.cpuCount == null)
                          ''
                        else
                          ' (${last.cpuCount} vCPU)',
                      ],
                    ),
                    last.cpuPercent == null
                        ? '—'
                        : '${last.cpuPercent!.toStringAsFixed(1)}%',
                    _spark(
                      samples,
                      context.t('CPU'),
                      (s) => s.cpuPercent?.toDouble(),
                    ),
                  ),
              ],
            ),
            if (!_hidden.contains('net')) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  _metric(
                    context,
                    context.t('Net RX'),
                    _rate(last.netRxBps),
                    _spark(
                      samples,
                      context.t('Net RX'),
                      (s) => s.netRxBps?.toDouble(),
                    ),
                  ),
                  const SizedBox(width: 24),
                  _metric(
                    context,
                    context.t('Net TX'),
                    _rate(last.netTxBps),
                    _spark(
                      samples,
                      context.t('Net TX'),
                      (s) => s.netTxBps?.toDouble(),
                    ),
                  ),
                ],
              ),
            ],
            if (!_hidden.contains('disk')) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  _metric(
                    context,
                    context.t('Disk read'),
                    _rate(last.diskReadBps),
                    _spark(
                      samples,
                      context.t('Disk read'),
                      (s) => s.diskReadBps?.toDouble(),
                    ),
                  ),
                  const SizedBox(width: 24),
                  _metric(
                    context,
                    context.t('Disk write'),
                    _rate(last.diskWriteBps),
                    _spark(
                      samples,
                      context.t('Disk write'),
                      (s) => s.diskWriteBps?.toDouble(),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ]);
  }

  String _rate(num? bps) => bps == null ? '—' : '${formatBytes(bps.toInt())}/s';

  /// MET-08: dump the persisted JSONL history to CSV or JSON at a
  /// user-picked path. Reads the file (not the buffer) so the export
  /// covers the whole retention window, not the 120-sample tail.
  Future<void> _export(String format) async {
    final vm = widget.confPath
        .split('/')
        .last
        .replaceAll(RegExp(r'\.conf\$'), '');
    final hist = File(
      '${File(widget.confPath).parent.path}/.thumbnails/$vm.metrics.jsonl',
    );
    if (!hist.existsSync()) return;
    final lines = hist.readAsLinesSync();
    final records = [for (final l in lines) VmSample.fromJson(jsonDecode(l))]
        .whereType<VmSample>()
        .toList();
    final ext = format == 'csv' ? 'csv' : 'json';
    final String out;
    if (format == 'csv') {
      final b = StringBuffer(
        'at,balloon_bytes,cpu_percent,disk_rd_bps,'
        'disk_wr_bps,net_rx_bps,net_tx_bps\n',
      );
      for (final s in records) {
        b.writeln(
          [
            s.at.toIso8601String(),
            s.balloonBytes ?? '',
            s.cpuPercent ?? '',
            s.diskReadBps ?? '',
            s.diskWriteBps ?? '',
            s.netRxBps ?? '',
            s.netTxBps ?? '',
          ].join(','),
        );
      }
      out = b.toString();
    } else {
      out = const JsonEncoder.withIndent('  ')
          .convert(records.map((s) => s.toJson()).toList());
    }
    await FilePicker.saveFile(
      dialogTitle: context.t('Export metrics'),
      fileName: '$vm-metrics.$ext',
      allowedExtensions: [ext],
      type: FileType.custom,
      bytes: utf8.encode(out),
    );
  }

  Widget _metric(
    BuildContext context,
    String label,
    String value,
    Widget plot,
  ) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelSmall),
          Text(value, style: Theme.of(context).textTheme.titleMedium),
          SizedBox(height: 28, child: plot),
        ],
      ),
    );
  }

  /// MET-02: sparkline with scale + hover tooltip. The painter keeps
  /// the last value at the right edge and the tooltip reports max and
  /// the window the buffer covers — a flat line at "0" would otherwise
  /// hide a dead sampler.
  Widget _spark(
    Iterable<VmSample> samples,
    String label,
    double? Function(VmSample) get,
  ) {
    final vals = <({double v, DateTime at})>[
      for (final s in samples)
        if (get(s) != null) (v: get(s)!, at: s.at),
    ];
    if (vals.length < 2) {
      return Center(
        child: Text(
          context.t('no data'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }
    final max = vals.map((e) => e.v).reduce((a, b) => a > b ? a : b);
    final min = vals.map((e) => e.v).reduce((a, b) => a < b ? a : b);
    final span = vals.last.at.difference(vals.first.at);
    final spanLabel = span.inMinutes >= 1
        ? '${span.inMinutes} min'
        : '${span.inSeconds} s';
    final tip =
        '$label — '
        '${context.t('last {0} · max {1} · min {2} over {3}', args: [_fmt(vals.last.v), _fmt(max), _fmt(min), spanLabel])}';
    return Tooltip(
      message: tip,
      child: CustomPaint(
        painter: _SparkPainter([for (final e in vals) e.v], max: max),
        size: const Size(double.infinity, 28),
      ),
    );
  }

  String _fmt(double v) {
    if (v >= 1 << 20 || v == v.roundToDouble() && v >= 1 << 10) {
      return formatBytes(v.toInt());
    }
    return v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);
  }
}

/// Minimal sparkline — one polyline normalised to its own max.
class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, {required this.max});
  final List<double> values;
  final double max;

  @override
  void paint(Canvas canvas, Size size) {
    if (max <= 0) return;
    final paint = Paint()
      ..color = const Color(0xFF4C9AFF)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - (values[i] / max) * size.height;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.values != values;
}
