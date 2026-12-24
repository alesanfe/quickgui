import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/features/machines/application/conf_sync.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/application/structured_action.dart';
import 'package:quickgui/features/machines/domain/forms/vm_inputs.dart';
import 'package:quickgui/shared/dialogs/confirm_dialog.dart';
import 'package:quickgui/shared/dialogs/plain_text_dialog.dart';
import 'package:quickgui/shared/dialogs/validated_text_dialog.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/widgets/disabled_reason.dart';
import 'package:quickgui/shared/widgets/scroll_dialog.dart';
import 'package:quickgui/features/machines/presentation/shared/process_output_dialog.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_input_messages.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:path/path.dart' as path;
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';
import 'package:quickgui/shared/components/molecules/dense_checkbox_tile.dart';
import 'package:quickgui/shared/components/molecules/dense_menu_item.dart';
part 'vm_snapshots_ops.dart';
part 'vm_snapshots_sections.dart';

/// 'YYYY-MM-DD HH:MM' from the contract's unix timestamp; '' when
/// the backend did not provide one.
String formatSnapshotDate(dynamic date) {
  // The timestamp comes from the backend envelope — a 1e400 literal
  // decodes to Infinity (round() throws) and an out-of-range value
  // makes DateTime throw RangeError; unix seconds beyond year 3000
  // are not a plausible snapshot date either way.
  if (date is! num || !date.isFinite || date < 0 || date > 32503680000) {
    return '';
  }
  final dt = DateTime.fromMillisecondsSinceEpoch((date * 1000).round())
      .toLocal();
  final s = dt.toString();
  return s.length >= 16 ? s.substring(0, 16) : s;
}

/// Snapshot management panel: lists existing snapshots with date and
/// on-disk size, and exposes create/apply/delete/info. Used as a tab in
/// the VM page and wrapped in a dialog by [showSnapshotsDialog].
class VmSnapshotsView extends ConsumerStatefulWidget {
  const VmSnapshotsView({required this.vm, required this.confPath, super.key});

  /// Test seam: golden/capture runs pin this so the date-suffixed tag
  /// hint does not drift with the wall clock. Null → clock.now().
  @visibleForTesting
  static DateTime Function()? todayOverride;

  static DateTime _today() => todayOverride?.call() ?? clock.now();

  final String vm;
  final String confPath;

  @override
  ConsumerState<VmSnapshotsView> createState() => _VmSnapshotsViewState();
}

class _VmSnapshotsViewState extends ConsumerState<VmSnapshotsView> {
  VirtualizationBackend get _backend => ref.read(trackedBackendProvider);
  List<SnapshotEntry>? _snapshots;
  List<SnapshotEntry> _tree = const [];
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final snapshots = await _backend.listSnapshots(widget.confPath);
      final tree = await _backend.snapshotTree(widget.confPath);
      if (!mounted) return;
      setState(() {
        _snapshots = snapshots;
        _tree = tree;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = presentedFailureMessage(context, e));
    }
  }

  final _tagController = TextEditingController();
  final _descController = TextEditingController();
  bool _withMemory = false;
  bool _quiesce = false;

  @override
  void dispose() {
    _tagController.dispose();
    _descController.dispose();
    super.dispose();
  }

  /// Cadence key → localized label. Literal `context.t()` arms keep
  /// the msgids visible to the i18n extractor.
  static String _periodLabel(BuildContext context, String key) => switch (key) {
    'hourly' => context.t('Hourly'),
    'daily' => context.t('Daily'),
    'weekly' => context.t('Weekly'),
    _ => key,
  };

  /// `--snapshot-policy <verb>` — retention engine status / manual
  /// run. `units` would install systemd timers, so it stays out.
  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(child: Text(_error!));
    }
    final snapshots = _snapshots;
    final tag = _tagController.text.trim();
    // Total memory-state footprint across snapshots — snapshots with
    // live RAM images grow fast, so the sum belongs in the header,
    // not only per row.
    final totalStateSize = [
      for (final s in snapshots ?? const <SnapshotEntry>[])
        if (s.vmStateSize != null) s.vmStateSize!.toInt(),
    ].fold<int>(0, (a, b) => a + b);
    return Column(
      // mainAxisSize.min lets the dialog shrink to content when the
      // snapshot list is empty; when rows exist the Expanded below
      // still claims the bounded height.
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Every section lives inside the one scroll view — at large
        // text scales the fixed header block alone can exceed the
        // viewport, so it must scroll with the cards instead of
        // overflowing the Column (RenderFlex bottom overflow).
        Expanded(
          child: ListView(
            children: [
              if (_tree.isNotEmpty) _treeSection(),
              // Global create section (QGUI-SNAP-001): the tag field
              // and its options belong to "create a new snapshot" —
              // per-snapshot actions live on each list card instead.
              ..._createSection(tag),
              // Global actions on the list header; uncommon ones live
              // under More so a single primary action stays obvious
              // (SNAP-002/003).
              _existingHeader(totalStateSize),
              ..._snapshotTiles(snapshots),
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> showSnapshotsDialog(
  BuildContext context, {
  required String vm,
  required String confPath,
}) {
  return QDialog.show<void>(
    context,
    title: context.t('Snapshots {0}', args: [vm]),
    width: 720,
    // The view scrolls internally via its own Expanded ListView; bound
    // its height so the dialog shell stays stable.
    child: SizedBox(
      height: (MediaQuery.sizeOf(context).height * 0.6).clamp(260.0, 560.0),
      child: VmSnapshotsView(vm: vm, confPath: confPath),
    ),
    actions: [
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.t('Close')),
      ),
    ],
  );
}
