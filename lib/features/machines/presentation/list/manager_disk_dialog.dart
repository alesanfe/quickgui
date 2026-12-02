part of 'manager.dart';

extension on _ManagerState {
  /// Shows the resize dialog and returns the new size string (e.g.
  /// "80G"), or null on cancel. `freeBytes` comes pre-probed so the
  /// tree stays pure UI.
  Future<String?> _showResizeDiskDialog(
    BuildContext context, {
    required String currentVm,
    required String currentSize,
    required int? freeBytes,
  }) async {
    // Structured number+unit field (QGUI-RESIZE-001): the current size
    // and the grow-only constraint are persistent text, not stuffed
    // into the label where long translations truncate.
    final controller = TextEditingController(text: currentSize);
    final size = await showDialog<String>(
      context: context,
      builder: (context) => DisposeOnUnmount(
        onDispose: [controller.dispose],
        child: StatefulBuilder(
          builder: (context, setState) => QDialog(
            title: context.t('Resize disk of {0}', args: [currentVm]),
            width: 480,
            actions: [
              const DialogCancelButton(),
              // Disabled while the value is not a larger size than the
              // current one — the comparison runs on bytes so 512M <
              // 32G is handled correctly (QGUI-RESIZE-003).
              Builder(
                builder: (context) {
                  final v = controller.text.trim();
                  final isSize = RegExp(
                    r'^\d+(?:\.\d+)?[KMGT]$',
                    caseSensitive: false,
                  ).hasMatch(v);
                  final parse = _sizeToBytes(v);
                  final current = _sizeToBytes(currentSize);
                  final tooSmall =
                      parse != null && current != null && parse <= current;
                  // RESIZE-03: growth beyond the host's free space can
                  // not complete — block rather than warn.
                  final insufficient =
                      freeBytes != null &&
                      parse != null &&
                      current != null &&
                      parse > current &&
                      parse - current > freeBytes;
                  // parse == null with size-shaped input means the
                  // digits overflowed to Infinity — unparseable is
                  // still "enter a size", not an enabled Resize.
                  final error = !isSize || parse == null
                      ? context.t('Enter a size')
                      : (tooSmall
                            ? context.t(
                                'The new size must be larger than {0}',
                                args: [currentSize],
                              )
                            : (insufficient
                                  ? context.t(
                                      'Not enough free space on the host',
                                    )
                                  : null));
                  if (error != null) {
                    return DisabledReason(
                      reason: error,
                      child: FilledButton(
                        onPressed: null,
                        child: Text(context.t('Resize')),
                      ),
                    );
                  }
                  return FilledButton(
                    onPressed: () => Navigator.of(context).pop(v.toUpperCase()),
                    child: Text(context.t('Resize')),
                  );
                },
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t('Current size: {0}', args: [currentSize]),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                SizeField(
                  controller: controller,
                  autofocus: true,
                  label: context.t('New size'),
                  units: const ['G', 'M', 'T'],
                  allowEmpty: false,
                  onChanged: () => setState(() {}),
                ),
                FieldHelp(
                  description: context.t(
                    'Disks can only grow — shrinking is not supported.',
                  ),
                  constraint: context.t(
                    'The new size must be larger than the current one and the machine should be stopped.',
                  ),
                ),
                if (freeBytes != null)
                  Builder(
                    builder: (context) {
                      final currentBytes = _sizeToBytes(currentSize);
                      const margin = 5 * 1024 * 1024 * 1024;
                      // Growth cannot exceed the host's free space while
                      // keeping the 5 GB safety margin — say so up front
                      // instead of failing on submit (RESIZE-03).
                      final maxBytes = (currentBytes ?? 0) + freeBytes - margin;
                      final body = Theme.of(context).textTheme.bodySmall;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          Text(
                            context.t(
                              'Maximum with current free space: {0}',
                              args: [formatBytes(maxBytes.clamp(0, 1 << 60))],
                            ),
                            style: body,
                          ),
                          if (currentBytes != null) ...[
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final gb in const [10, 25, 50])
                                  if (currentBytes + (gb << 30) <= maxBytes)
                                    ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text('+$gb GB'),
                                      onPressed: () {
                                        controller.text =
                                            '${(currentBytes + (gb << 30)) >> 30}G';
                                        setState(() {});
                                      },
                                    ),
                              ],
                            ),
                            // A slider between current and maximum makes
                            // the safe growth range tangible (VISTA-036).
                            if (maxBytes > currentBytes)
                              Builder(
                                builder: (context) {
                                  final minGb = (currentBytes >> 30).toDouble();
                                  final maxGb = (maxBytes >> 30).toDouble();
                                  final curGb =
                                      (_sizeToBytes(controller.text.trim()) ??
                                          currentBytes) >>
                                      30;
                                  return Slider(
                                    min: minGb,
                                    max: maxGb,
                                    divisions: (maxGb - minGb).round().clamp(
                                      1,
                                      500,
                                    ),
                                    label: '${curGb.clamp(minGb, maxGb)} GB',
                                    value: curGb.toDouble().clamp(minGb, maxGb),
                                    onChanged: (v) {
                                      controller.text = '${v.round()}G';
                                      setState(() {});
                                    },
                                  );
                                },
                              ),
                          ],
                        ],
                      );
                    },
                  ),
                // RESIZE-03: free space now and after the operation, with
                // a warning once the remainder drops under the safety
                // margin — growing the disk could otherwise starve the
                // host filesystem.
                if (freeBytes != null)
                  Builder(
                    builder: (context) {
                      final parse = _sizeToBytes(controller.text.trim());
                      final current = _sizeToBytes(currentSize);
                      final grows =
                          parse != null && current != null && parse > current;
                      final after = grows
                          ? freeBytes - (parse - current)
                          : freeBytes;
                      const margin = 5 * 1024 * 1024 * 1024;
                      final low = grows && after < margin;
                      final body = Theme.of(context).textTheme.bodySmall;
                      final errorColor = Theme.of(context).colorScheme.error;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 8),
                          Text(
                            context.t(
                              'Free space on host: {0}',
                              args: [formatBytes(freeBytes)],
                            ),
                            style: body,
                          ),
                          if (grows)
                            Text(
                              context.t(
                                'Free after resize: {0}',
                                args: [formatBytes(after < 0 ? 0 : after)],
                              ),
                              style: body?.copyWith(
                                color: low ? errorColor : null,
                              ),
                            ),
                          if (low)
                            Text(
                              context.t(
                                'Less than {0} would remain free on the host.',
                                args: ['5 GB'],
                              ),
                              style: body?.copyWith(color: errorColor),
                            ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    // [controller] is released by DisposeOnUnmount once the exit
    // transition ends — disposing here would race a field rebuild.
    return size;
  }

  /// `4G` → bytes for the grow-only comparison (QGUI-RESIZE-003).
  static int? _sizeToBytes(String v) {
    final m = RegExp(
      r'^(\d+(?:\.\d+)?)([KMGT])$',
      caseSensitive: false,
    ).firstMatch(v.trim());
    if (m == null) return null;
    final n = double.parse(m.group(1)!);
    const mult = {'K': 1 << 10, 'M': 1 << 20, 'G': 1 << 30, 'T': 1 << 40};
    // Unbounded digits parse to Infinity — and Infinity.round() throws.
    final bytes = n * mult[m.group(2)!.toUpperCase()]!;
    return bytes.isFinite ? bytes.round() : null;
  }
}
