// Screenshot viewer + bundled-shot fetcher + option detail dialog
// for the option picker. Same library (`part of`
// option_selection), extension on the page State.
part of 'option_selection.dart';

extension on _OptionSelectionState {
  /// Fullscreen viewer for one hosted museum screenshot.
  void _showScreenshot(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: InteractiveViewer(
          child: Image.network(
            url,
            errorBuilder: (_, _, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Text(context.t('Could not load screenshot')),
            ),
          ),
        ),
      ),
    );
  }

  /// Fullscreen viewer for one locally-extracted museum screenshot.
  void _showLocalScreenshot(BuildContext context, String path) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: InteractiveViewer(
          child: Image.file(
            File(path),
            errorBuilder: (_, _, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Text(context.t('Could not load screenshot')),
            ),
          ),
        ),
      ),
    );
  }

  /// Preview strip for deb-bundled museum screenshots extracted by
  /// `quickget vom-shots` into the local cache — same strip layout as
  /// the hosted screenshots but backed by Image.file.
  List<Widget> _localShotStrip(List<String> paths, BuildContext context) => [
    if (paths.isNotEmpty) ...[
      GestureDetector(
        onTap: () => _showLocalScreenshot(context, paths.first),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.file(
            File(paths.first),
            height: 180,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
      if (paths.length > 1)
        SizedBox(
          height: 56,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: paths.length - 1,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (ctx, i) => GestureDetector(
              onTap: () => _showLocalScreenshot(context, paths[i + 1]),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.file(
                  File(paths[i + 1]),
                  height: 56,
                  width: 84,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const SizedBox(width: 84, height: 56),
                ),
              ),
            ),
          ),
        ),
      const SizedBox(height: 10),
    ],
  ];

  /// Runs `quickget vom-shots <slug>` to extract the museum screenshots
  /// bundled inside the machine's -info deb (~100 KB) and returns the
  /// local file paths. Fail-closed: any error yields an empty list so
  /// the UI shows the failure rather than a stale strip.
  Future<List<String>> _fetchBundledShots(
    BuildContext context,
    String slug,
  ) async {
    try {
      final backend = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(backendProvider);
      final r = await backend.runQuickget(['vom-shots', slug]);
      // The verb prints one JSON object per line-stream; take the last
      // non-empty line (progress chatter precedes it).
      final line = '${r.stdout}'
          .trim()
          .split('\n')
          .lastWhere((l) => l.trim().startsWith('{'), orElse: () => '');
      if (line.isEmpty) return const [];
      final m = jsonDecode(line);
      if (m is! Map) return const [];
      final shots = m['shots'];
      if (shots is! List) return const [];
      return [
        for (final p in shots)
          if (p is String && File(p).existsSync()) p,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Preview strip for the museum site's hosted screenshots — the
  /// first image large, the rest as a tappable thumbnail row. Hidden
  /// entirely when the edition has none or every load fails.
  List<Widget> _screenshotStrip(List<String> shots, BuildContext context) => [
    if (shots.isNotEmpty) ...[
      GestureDetector(
        onTap: () => _showScreenshot(context, shots.first),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.network(
            shots.first,
            height: 180,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
      if (shots.length > 1)
        SizedBox(
          height: 56,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: shots.length - 1,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (ctx, i) => GestureDetector(
              onTap: () => _showScreenshot(context, shots[i + 1]),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.network(
                  shots[i + 1],
                  height: 56,
                  width: 84,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const SizedBox(width: 84, height: 56),
                ),
              ),
            ),
          ),
        ),
      const SizedBox(height: 10),
    ],
  ];

  /// Full curator card for editions that carry `Detail` metadata —
  /// every declared field rendered as label/value rows, plus the OS
  /// taxonomy section and one section per secondary (INFO2.*)
  /// installation when present. Unknown keys are ignored so newer
  /// backends degrade gracefully.
  void _showDetailDialog(BuildContext context, Option item) {
    final d = item.detail!;
    Map<String, Object?>? asMap(Object? v) =>
        v is Map ? Map<String, Object?>.from(v) : null;
    final rows = _metadataRows(d, context);
    final osRec = asMap(d['os']);
    final shots = <String>[
      if (d['screenshots'] is List)
        for (final u in d['screenshots']! as List)
          if (u is String && u.isNotEmpty) u,
    ];
    if (shots.isNotEmpty) {
      rows.add((context.t('Screenshots'), '${shots.length}'));
    }
    final secondaries = <Map<String, Object?>>[
      if (d['secondary'] is List)
        for (final e in d['secondary']! as List)
          if (e is Map) Map<String, Object?>.from(e),
    ];
    // Screenshots bundled inside the machine's -info deb: not hosted
    // anywhere, extracted on demand via `quickget vom-shots`.
    final debShots = d['deb_shots'] is num && (d['deb_shots']! as num).isFinite
        ? (d['deb_shots']! as num).toInt()
        : 0;
    var localShots = <String>[];
    var shotsLoading = false;
    var shotsDone = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: Text(item.option),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ..._screenshotStrip(shots, context),
                  if (localShots.isNotEmpty)
                    ..._localShotStrip(localShots, context)
                  else if (debShots > 0 && !shotsDone)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TextButton.icon(
                        onPressed: shotsLoading
                            ? null
                            : () async {
                                setDialog(() => shotsLoading = true);
                                final found = await _fetchBundledShots(
                                  context,
                                  item.option,
                                );
                                setDialog(() {
                                  localShots = found;
                                  shotsLoading = false;
                                  shotsDone = true;
                                });
                              },
                        icon: shotsLoading
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                              ),
                        label: Text(
                          shotsLoading
                              ? context.t('Fetching…')
                              : context.t(
                                  'Load bundled screenshots ({0})',
                                  args: ['$debShots'],
                                ),
                        ),
                      ),
                    ),
                  if (shotsDone && localShots.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        context.t('Screenshots unavailable'),
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                    ),
                  ..._detailRowsWidgets(rows, ctx),
                  if (osRec != null) ..._osSection(osRec, context, ctx),
                  for (final (i, sec) in secondaries.indexed) ...[
                    const SizedBox(height: 8),
                    Text(
                      '${context.t('Secondary install')} ${i + 1}: '
                      '${sec['name'] ?? ''}',
                      style: Theme.of(ctx).textTheme.titleSmall,
                    ),
                    ..._detailRowsWidgets(
                      _metadataRows(sec, context, headerHasName: true),
                      ctx,
                    ),
                    if (asMap(sec['os']) case final secOS?)
                      ..._osSection(secOS, context, ctx),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(context.t('Close')),
            ),
          ],
        ),
      ),
    );
  }
}
