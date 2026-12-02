part of 'manager.dart';

extension on _ManagerState {
  /// Shows the clone dialog and returns `(name, linked, targetPool)`,
  /// or null on cancel. The space/backing-file facts are precomputed
  /// by the caller so the tree stays pure UI.
  Future<(String, bool, String)?> _showCloneDialog(
    BuildContext context, {
    required String currentVm,
    required bool running,
    required int sourceBytes,
    required int? freeBytes,
    required String backingDesc,
    required List<LibraryPool> pools,
    required String defaultTarget,
  }) async {
    var linked = false;
    var targetPool = defaultTarget;
    // The controller lives outside the StatefulBuilder — recreating it
    // on every setState would reset the typed name to the default.
    final controller = TextEditingController(text: '$currentVm-copy');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => DisposeOnUnmount(
        onDispose: [controller.dispose],
        child: StatefulBuilder(
          builder: (context, setState) {
            return QDialog(
              title: linked
                  ? context.t('Create linked clone of {0}', args: [currentVm])
                  : context.t('Clone {0}', args: [currentVm]),
              width: 480,
              actions: [
                const DialogCancelButton(),
                // The confirm action disables itself while the name is
                // invalid — the reason stays keyboard-accessible next
                // to the button (QGUI-UX-002/004).
                Builder(
                  builder: (context) {
                    final v = controller.text.trim();
                    final inputError = VmNameInput.dirty(v).error;
                    // CLONE-01: a syntactically valid name can still clash
                    // with an existing machine (or a leftover VM folder)
                    // — surface it live, before the backend is invoked.
                    final taken =
                        _currentVms.contains(v) ||
                        File(path.join(targetPool, '$v.conf')).existsSync() ||
                        Directory(path.join(targetPool, v)).existsSync();
                    final error = v.isEmpty
                        ? context.t('Enter a name')
                        : inputError != null
                        ? context.vmNameError(inputError) ??
                              context.t('Enter a name')
                        : taken
                        ? context.t(
                            'A machine named {0} already exists',
                            args: [v],
                          )
                        : (!linked &&
                              sourceBytes > 0 &&
                              freeBytes != null &&
                              sourceBytes > freeBytes)
                        ? context.t('Not enough free space on the host')
                        : null;
                    final label = linked
                        ? context.t('Create linked clone')
                        : context.t('Clone');
                    if (error != null) {
                      return DisabledReason(
                        reason: error,
                        child: FilledButton(
                          onPressed: null,
                          child: Text(label),
                        ),
                      );
                    }
                    return FilledButton(
                      onPressed: () => Navigator.of(context).pop(v),
                      child: Text(label),
                    );
                  },
                ),
              ],
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RadioGroup<String>(
                    groupValue: linked ? 'linked' : 'full',
                    onChanged: (v) => setState(() => linked = v == 'linked'),
                    child: Column(
                      children: [
                        RadioListTile<String>(
                          value: 'full',
                          title: Text(context.t('Full clone')),
                          subtitle: Text(
                            context.t(
                              'Copies the whole disk — independent, uses as much space as the original.',
                            ),
                          ),
                        ),
                        RadioListTile<String>(
                          value: 'linked',
                          title: Text(context.t('Linked clone')),
                          subtitle: Text(
                            context.t(
                              'Shares the source disk — instant and small, but moving or deleting {0} breaks the clone.',
                              args: [currentVm],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (running)
                    FieldHelp(
                      description: context.t(
                        'The machine is running — cloning an active disk may produce an inconsistent copy.',
                      ),
                      constraint: context.t(
                        'Stop the machine first for a reliable clone.',
                      ),
                    ),
                  // Linked mode does not copy the source — the clone's
                  // qcow2 overlay only stores writes, but reads depend on
                  // the backing file staying in place (VISTA-036).
                  if (linked)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        context.t(
                          'Needs only the qcow2 overlay (a few MB); reads share {0} — deleting or moving it breaks the clone.',
                          args: [backingDesc],
                        ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  // Space requirement for the full-copy mode — the
                  // linked mode adds only a small qcow2 overlay.
                  if (!linked && sourceBytes > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        freeBytes == null
                            ? context.t(
                                'Needs ≈{0} of free space (source size)',
                                args: [formatBytes(sourceBytes)],
                              )
                            : sourceBytes > freeBytes
                            ? context.t(
                                'Needs ≈{0}, only {1} free on the host',
                                args: [
                                  formatBytes(sourceBytes),
                                  formatBytes(freeBytes),
                                ],
                              )
                            : context.t(
                                'Needs ≈{0}; {1} free on the host',
                                args: [
                                  formatBytes(sourceBytes),
                                  formatBytes(freeBytes),
                                ],
                              ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: freeBytes != null && sourceBytes > freeBytes
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: controller,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: context.t('New VM name'),
                      helperText: context.t(
                        'Ports and other identifiers are regenerated for the clone.',
                      ),
                      helperMaxLines: 3,
                      // CLONE-01: availability shows in the field itself —
                      // a green check when the name is valid and free.
                      suffixIcon: (() {
                        final v = controller.text.trim();
                        final valid =
                            v.isNotEmpty && VmNameInput.dirty(v).error == null;
                        final free =
                            valid &&
                            !_currentVms.contains(v) &&
                            !File(path.join(targetPool, '$v.conf'))
                                .existsSync() &&
                            !Directory(path.join(targetPool, v)).existsSync();
                        if (!valid) return null;
                        return Icon(
                          free ? Icons.check_circle : Icons.error,
                          size: 18,
                          color: free
                              ? Colors.green
                              : Theme.of(context).colorScheme.error,
                        );
                      })(),
                      errorText: context.vmNameError(
                        VmNameInput.dirty(controller.text.trim()).error,
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  // STO-04: target pool — full clones can land in any
                  // registered pool via --into; linked clones must stay
                  // next to their backing file (the op writes a bare
                  // disk, not a conf, into another root).
                  if (pools.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: DropdownButtonFormField<String>(
                        initialValue: targetPool,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.t('Destination pool'),
                          helperText: linked
                              ? context.t(
                                  'Linked clones stay next to their backing disk',
                                )
                              : null,
                        ),
                        items: [
                          for (final pool in pools)
                            DropdownMenuItem(
                              value: pool.path,
                              child: Text(
                                '${pool.name} — ${pool.path}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          // The source dir may not be a declared pool —
                          // a backend-known VM whose conf lives outside
                          // every scanned root resolves targetPool to the
                          // working directory; without the extra item the
                          // initialValue is not among items and the
                          // dropdown asserts.
                          if (!pools.any((p) => p.path == targetPool))
                            DropdownMenuItem(
                              value: targetPool,
                              child: Text(
                                targetPool,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: linked
                            ? null
                            : (v) {
                                if (v != null) {
                                  setState(() => targetPool = v);
                                }
                              },
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
    // [controller] is released by DisposeOnUnmount after the exit
    // transition finishes — disposing here would race a field rebuild.
    return name == null ? null : (name, linked, targetPool);
  }
}
