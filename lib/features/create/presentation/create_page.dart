import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/create/presentation/import_image.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/create/presentation/create_wizard_page.dart';
import 'package:quickgui/features/create/presentation/download_controls.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
import 'package:quickgui/shared/widgets/logo.dart';

/// Classifies a dropped file path for [CreatePage]: 'conf' registers an
/// existing VM, 'archive' goes to `quickemu --import`, 'image' enters
/// the disk-image import flow (validated downstream), 'unsupported'
/// shows feedback and does nothing.
String dropKindFor(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.conf')) return 'conf';
  if (lower.endsWith('.tar.gz') || lower.endsWith('.tgz')) return 'archive';
  const imageExts = {
    '.iso',
    '.img',
    '.qcow2',
    '.vdi',
    '.vmdk',
    '.vhdx',
    '.raw',
  };
  final dot = lower.lastIndexOf('.');
  if (dot >= 0 && imageExts.contains(lower.substring(dot))) return 'image';
  return 'unsupported';
}

/// "Create" section: pick an OS/version from the quickget catalogue or
/// import an existing disk image (drag & drop or file picker).
class CreatePage extends ConsumerStatefulWidget {
  const CreatePage({super.key});

  @override
  ConsumerState<CreatePage> createState() => _CreatePageState();
}

class _CreatePageState extends ConsumerState<CreatePage> {
  @override
  void initState() {
    super.initState();
    final prefs = ref.read(preferencesRepositoryProvider);
    prefs.getAs<String>(prefWorkingDirectory).then((pref) async {
      // `ref` throws once the widget is unmounted — check before the
      // first read, not just before the setState-equivalents below.
      if (!mounted) return;
      final writable = await ref
          .read(hostProbeProvider)
          .canWriteToDirectory(ref.read(workingDirectoryProvider));
      if (!mounted) return;
      if (pref != null && pref.isNotEmpty && Directory(pref).existsSync()) {
        ref.read(workingDirectoryProvider.notifier).apply(pref);
      } else if (!writable) {
        // e.g. when launched from a read-only AppImage mount point.
        final home = ref.read(hostProbeProvider).fallbackWorkingDirectory;
        await ref.read(workingDirectoryProvider.notifier).set(home);
      }
    });
  }

  Future<void> _importImage() => importImageWithPicker(context, ref);

  bool _dragging = false;

  /// Routes a dropped file by extension: disk images go through the
  /// import flow, exported .tar.gz archives through `quickemu --import`,
  /// and .conf files are registered by copying them into the working dir.
  Future<void> _handleDrop(String path) async {
    switch (dropKindFor(path)) {
      case 'conf':
        final name = path.split(Platform.pathSeparator).last;
        try {
          await File(path).copy(
            '${ref.read(workingDirectoryProvider)}${Platform.pathSeparator}$name',
          );
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.t('Added {0}', args: [name]))),
          );
        } catch (e) {
          if (!mounted) return;
          showAppFailureSnackBar(context, e);
        }
      case 'archive':
        final okMessage = context.t('Virtual machine imported');
        String message;
        try {
          await ref.read(backendProvider).runVmJson('import', [
            '--import',
            path,
          ]);
          message = okMessage;
        } on AppFailure catch (e) {
          message = e.userMessage;
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      case 'image':
        if (!mounted) return;
        await importImageFile(context, ref, path);
      default:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.t('Unsupported file type for drop: {0}', args: [path]),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.t('Create a virtual machine'))),
      body: DropTarget(
        onDragDone: (detail) {
          for (final file in detail.files) {
            if (file.path.isNotEmpty) {
              _handleDrop(file.path);
              break;
            }
          }
        },
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        child: AnimatedContainer(
          // QGUI-P1-057: zero-duration when the platform asks for
          // reduced motion — the drag highlight still appears, it
          // just does not tween.
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            border: _dragging
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 3,
                  )
                : null,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              // Vertical centering when the content is shorter than the
              // viewport — a top-anchored form on a 800px window read
              // as stranded whitespace (UX audit); scroll still works
              // when it overflows.
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Logo(height: 56),
                    _workingDirectoryRow(),
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Center(
                        // Bounded width keeps the three-step picker usable
                        // on wide windows instead of stretching edge to edge.
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 720),
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(8.0),
                                child: Text(
                                  context.t(
                                    'Pick an operating system and a version, or import an existing image.',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                              // Persistent dashed target — the drop affordance
                              // was invisible until a drag was already over
                              // the page; now it is always advertised.
                              _dropHint(),
                              const DownloadControls(),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _importActions(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Working-directory label + folder picker button — wraps to a
  /// second line at large text scales instead of truncating
  /// mid-sentence (VISTA-027); neutral styling so the path doesn't
  /// read as an error.
  Widget _workingDirectoryRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              "${context.t('Directory where the machines are stored')}:",
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 2,
            child: Tooltip(
              message: ref.watch(workingDirectoryProvider),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.onSurface,
                ),
                onPressed: () async {
                  final wd = ref.read(workingDirectoryProvider.notifier);
                  final folder = await FilePicker.getDirectoryPath(
                    dialogTitle: context.t('Pick a folder'),
                  );
                  if (folder != null && folder.isNotEmpty) {
                    await wd.set(folder);
                  }
                },
                child: Text(
                  ref.watch(workingDirectoryProvider),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Always-visible dashed drop target — highlights while a drag is
  /// over the page.
  Widget _dropHint() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CustomPaint(
        painter: _DashedRRectPainter(
          color: _dragging
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.outline,
          borderRadius: 12,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.file_download_outlined,
                size: 20,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  context.t(
                    'Drop a disk image, .conf or exported archive here',
                  ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Import image + guided-creation buttons.
  Widget _importActions() {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.upload_file),
          label: Text(context.t('Import a disk image')),
          onPressed: _importImage,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.auto_fix_high),
          label: Text(context.t('Guided creation')),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (context) => const CreateWizardPage(),
            ),
          ),
        ),
      ],
    );
  }
}

/// Dashed rounded-rect stroke for the drag-and-drop target — the
/// universal "drop zone" affordance.
class _DashedRRectPainter extends CustomPainter {
  _DashedRRectPainter({required this.color, required this.borderRadius});

  final Color color;
  final double borderRadius;

  static const double _dash = 6;
  static const double _gap = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(borderRadius),
        ),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + _dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + _gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter old) =>
      old.color != color || old.borderRadius != borderRadius;
}
