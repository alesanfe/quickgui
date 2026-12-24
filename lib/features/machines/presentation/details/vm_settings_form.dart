// Validation/save/search section of the VM settings form. Same
// library, extension on _VmSettingsPageState; the split is mechanical.
// ignore_for_file: invalid_use_of_protected_member
part of 'vm_settings_page.dart';

extension on _VmSettingsPageState {
  /// Central per-key validation (QGUI-ALLSET-003): the same rules the
  /// form fields check, also usable to collect every error at once so
  /// the user can navigate to the first offending section.
  String? _validateKey(String key, String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    if (key == 'cpu_cores' &&
        (int.tryParse(value) == null ||
            int.parse(value) < 1 ||
            int.parse(value) > 1024)) {
      return context.t('Enter a positive CPU count');
    }
    if ((key == 'ram' || key == 'disk_size') &&
        !RegExp(r'^\d+(?:[KMGTP])?$', caseSensitive: false).hasMatch(value)) {
      return context.t('Use a size such as 4G or 512M');
    }
    if (key == 'macaddr' && !MacField.macPattern.hasMatch(value)) {
      return context.t('Enter a valid MAC address');
    }
    if (key == 'port_forwards' &&
        value
            .split(RegExp(r'[\s,]+'))
            .any((part) => !validPortForward(part.trim()))) {
      return context.t('Use port pairs from 1 to 65535, for example 8080:80');
    }
    if (key == 'network') {
      if (value == 'internal:' ||
          (value.startsWith('internal:') &&
              !RegExp(r'^internal:[a-zA-Z0-9_.-]+$').hasMatch(value))) {
        return context.t('Internal segments need a name (internal:name)');
      }
      if (value == 'qenet:' ||
          (value.startsWith('qenet:') &&
              !RegExp(r'^qenet:[a-zA-Z0-9_.-]+$').hasMatch(value))) {
        return context.t('Managed networks need a name (qenet:name)');
      }
      if (!RegExp(r'^[a-zA-Z0-9_.:-]*$').hasMatch(value)) {
        return context.t('Enter a network mode or a valid host bridge name');
      }
    }
    if ((key == 'width' || key == 'height') &&
        (int.tryParse(value) == null ||
            int.parse(value) < 1 ||
            int.parse(value) > 16384)) {
      return context.t('Enter a pixel count between 1 and 16384');
    }
    if ((key == 'ssh_port' || key == 'spice_port') &&
        (int.tryParse(value) == null ||
            int.parse(value) < 1 ||
            int.parse(value) > 65535)) {
      return context.t('Enter a port between 1 and 65535');
    }
    if (key == 'vlan' &&
        (int.tryParse(value) == null ||
            int.parse(value) < 1 ||
            int.parse(value) > 4094)) {
      return context.t('Enter an 802.1Q VLAN ID between 1 and 4094');
    }
    if (key == 'cpu_pinning' && !RegExp(r'^\d+(?:,\d+)*$').hasMatch(value)) {
      return context.t('Use a comma-separated core list, for example 0,1');
    }
    if (key == 'extra_nics' &&
        value
            .split(RegExp(r'[\s,]+'))
            .any(
              (e) => e.trim().isNotEmpty && !ExtraNicsEditor.isValidNicMode(e),
            )) {
      return context.t(
        'Use user, restrict, passt, bridge:<interface>, internal:<segment> or qenet:<name>[:vlan]',
      );
    }
    if (key == 'storage' && !{'nvme', 'sata', 'ide', 'scsi'}.contains(value)) {
      return context.t(
        'Use nvme, sata, ide or scsi — or leave empty for the OS default',
      );
    }
    if ((key == 'access' || key == 'ssh_access') &&
        !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(value)) {
      return context.t('Use local, remote or a host/IP address');
    }
    if (key == 'keyboard_layout' &&
        !RegExp(r'^[a-zA-Z][a-zA-Z_-]*$').hasMatch(value)) {
      return context.t('Use a QEMU layout name, for example es or en-us');
    }
    if (key == 'public_dir' && value.isNotEmpty) {
      // Host path sanity — the guest cannot mount a directory that
      // does not exist on the host.
      // dart:io Directory check is done by PathPickerField already.
    }
    return null;
  }

  /// Validates every managed field and returns key→message pairs.
  Map<String, String> _collectErrors() => {
    for (final e in _controllers.entries)
      if (_validateKey(e.key, e.value.text) case final msg? when msg.isNotEmpty)
        e.key: msg,
  };

  /// Section titles that contain at least one invalid field — drives
  /// the red count badge on the section header.
  String? _sectionOf(String key) {
    for (final s in _sections(context)) {
      if (s.fields.contains(key)) return s.title;
    }
    if (_extraKeys.contains(key)) return context.t('Advanced (other keys)');
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    final errors = _collectErrors();
    // width/height are a pair upstream (ParamCheckConf) — reject a
    // half-set resolution here rather than letting launch fail.
    final w = _controllers['width']?.text.trim() ?? '';
    final h = _controllers['height']?.text.trim() ?? '';
    if ((w.isEmpty) != (h.isEmpty)) {
      errors['width'] = context.t('Width and height must be set together');
    }
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      _scrollToSection(_sectionOf(errors.keys.first));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t(
              'Fix {0} invalid value(s) before saving',
              args: ['${errors.length}'],
            ),
          ),
        ),
      );
      return;
    }
    setState(() {
      _errors = const {};
      _saving = true;
    });
    try {
      // Round-trip the whole file through saveRaw: the port has no
      // per-key remove, so managed keys are filtered out of the raw text
      // and rewritten with their edited values. Unknown keys and comments
      // survive untouched.
      final store = ref.read(vmConfigStoreProvider);
      final managed = _controllers.keys.toSet();
      final raw = await store.loadRaw(_confPath);
      if (!mounted) return;
      final kept = raw.split('\n').where((line) {
        final m = RegExp(r'^([a-zA-Z_][\w-]*)\s*=').firstMatch(line.trim());
        return m == null || !managed.contains(m.group(1));
      }).toList();
      // Drop the trailing empty element produced by split() so we do not
      // accumulate blank lines on every save.
      while (kept.isNotEmpty && kept.last.trim().isEmpty) {
        kept.removeLast();
      }
      for (final key in [..._VmSettingsPageState._fixedKeys, ..._extraKeys]) {
        final controller = _controllers[key];
        if (controller == null) continue;
        final value = controller.text.trim();
        if (value.isNotEmpty) {
          kept.add(
            _VmSettingsPageState._arrayKeys.contains(key)
                ? '$key=${encodeVmArray(value.split(',').map((item) => item.trim()).where((item) => item.isNotEmpty))}'
                : '$key="${encodeVmValue(value)}"',
          );
        }
      }
      var merged = '${kept.join('\n')}\n';
      if (raw != _rawLines.join('\n')) {
        final result = await showConfConflictDialog(
          context,
          confPath: _confAbs,
          original: _rawLines.join('\n'),
          local: merged,
          disk: raw,
        );
        if (!mounted) return;
        switch (result?.action) {
          case ConfConflictAction.reload:
            await _load();
            return;
          case ConfConflictAction.merge:
            merged = result?.merged ?? merged;
          case ConfConflictAction.overwrite:
            break;
          case ConfConflictAction.saveCopy:
            final path = await pickAndSaveConfCopy(context, _confAbs, merged);
            if (!mounted) return;
            if (path != null) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    context.t('Local copy saved to {0}', args: [path]),
                  ),
                ),
              );
            }
            return;
          case ConfConflictAction.cancel:
          case null:
            return;
        }
      }
      // QGUI-P0-027: semantic validation before persist, on the FINAL
      // merged content — the exact bytes about to be written. The field
      // validators above catch single-input errors; this catches what
      // values mean together (bootable media, firmware coherence, port
      // collisions) and what they mean against the host (overcommit,
      // missing files).
      final mergedDoc = ConfDocument.parse(merged);
      final facts = await assembleConfValidationFacts(
        ref.read(hostProbeProvider),
        p.dirname(_confAbs),
      );
      if (!mounted) return;
      final issues = validateConfEntries(mergedDoc.toMap(), facts: facts);
      if (mergedDoc.duplicateKeys.isNotEmpty) {
        issues.add(
          ConfIssue(
            ConfIssueSeverity.warning,
            'keys.duplicate',
            params: [mergedDoc.duplicateKeys.join(', ')],
          ),
        );
      }
      if (!await confirmConfSave(context, issues)) return;
      if (!mounted) return;
      await store.saveRaw(_confPath, merged);
      // The store wrote the .conf edit surface — re-migrate so a
      // migrated VM's backend-facing .toml picks the edits up.
      await remigrateConfIfNeeded(ref.read(backendProvider), _confAbs);
      if (!mounted) return;
      // Persisted — refresh the baseline so _isDirty is false and the
      // pop guard lets the route close.
      _rawLines = merged.split('\n');
      _allowPop = true;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.t('Configuration saved'))));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/machines/${Uri.encodeComponent(widget.vmName)}');
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.t(
                'Could not save configuration: {0}',
                args: [presentedFailureMessage(context, error)],
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
