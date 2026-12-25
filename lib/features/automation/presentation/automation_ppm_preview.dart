part of 'automation_page.dart';

/// AUT-EVI-006: in-app preview for QMP screendump artifacts. Decodes
/// the P6 PPM natively — no external app, no temporary PNG — and
/// shows it in a dialog. Unreadable files and corrupt headers
/// degrade to a snackbar; "Open" still launches the external viewer.
Future<void> showPpmPreview(BuildContext context, String path) async {
  final Uint8List bytes;
  try {
    // Screenshots are single-digit MB at most — sync IO keeps this
    // path testable; async file IO never drains under FakeAsync.
    bytes = File(path).readAsBytesSync();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.t('Cannot read screenshot'))),
      );
    }
    return;
  }
  final PpmImage ppm;
  try {
    ppm = decodePpm(bytes);
  } on FormatException {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.t('Not a valid PPM screenshot'))),
      );
    }
    return;
  }
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    ppm.rgba,
    ppm.width,
    ppm.height,
    ui.PixelFormat.rgba8888,
    c.complete,
    rowBytes: ppm.width * 4,
  );
  final ui.Image image = await c.future;
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 780),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${ppm.width}×${ppm.height} · '
                      '${path.split('/').last}',
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(ctx).textTheme.titleSmall,
                    ),
                  ),
                  LabeledIconButton(
                    icon: Icons.close,
                    label: context.t('Close'),
                    iconSize: 18,
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                maxScale: 8,
                child: Center(child: RawImage(image: image)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: TextButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(context.t('Open')),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  // Reuse the evidence browser's confined open —
                  // path already passed safeName upstream.
                  unawaited(runHost('xdg-open', [path]));
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
