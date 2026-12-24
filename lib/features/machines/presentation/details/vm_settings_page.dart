import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/conf_sync.dart';
import 'package:quickgui/features/machines/domain/conf_validation.dart';
import 'package:quickgui/features/machines/presentation/shared/conf_validation_dialog.dart';
import 'package:quickgui/infrastructure/storage/conf_document.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:quickgui/shared/layout/app_breakpoints.dart';
import 'package:quickgui/features/machines/presentation/details/vm_config_editor.dart';
import 'package:quickgui/shared/dialogs/conf_conflict.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/shared/forms/extra_disks_editor.dart';
import 'package:quickgui/shared/forms/extra_nics_editor.dart';
import 'package:quickgui/shared/forms/gpu_picker_field.dart';
import 'package:quickgui/shared/forms/mac_field.dart';
import 'package:quickgui/shared/forms/path_picker_field.dart';
import 'package:quickgui/shared/forms/port_forward_editor.dart';
import 'package:quickgui/shared/forms/size_field.dart';
import 'package:quickgui/shared/forms/usb_device_editor.dart';
import 'package:quickgui/shared/forms/viewer_selector.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/components/molecules/filter_search_field.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
part 'vm_settings_form.dart';
part 'vm_settings_nav.dart';

part 'vm_settings_fields.dart';
part 'vm_settings_network_fields.dart';

/// A group of conf keys shown under one section header. [id] is a
/// stable identifier for the `?section=` filter — titles are
/// localised and cannot be matched against menu constants.
class _Section {
  const _Section(this.id, this.title, this.fields);

  final String id;
  final String title;
  final List<String> fields;
}

/// Full-screen VM configuration, replacing the modal conf dialogs
/// (QGUI-ALLSET-001…006).
///
/// Keys are read/written through the [vmConfigStoreProvider] so the file
/// keeps `key="value"` lines this page does not manage. Unknown keys are
/// editable from the "Advanced" section. Fields are grouped by domain,
/// the action bar is fixed, validation errors are navigable per section
/// and every specialised dialog (Resources, Boot & network, Devices)
/// reuses these same fields by passing [section] to filter the view.
class VmSettingsPage extends ConsumerStatefulWidget {
  const VmSettingsPage({required this.vmName, this.section, super.key});

  final String vmName;

  /// Section title(s) to show — `null` shows everything. Comma-split so
  /// menu entries can open e.g. "Boot & firmware,Network" as one view.
  final String? section;

  @override
  ConsumerState<VmSettingsPage> createState() => _VmSettingsPageState();
}

class _VmSettingsPageState extends ConsumerState<VmSettingsPage> {
  /// Whether the network field is in "bridged interface" mode — kept
  /// in state so clearing the bridge field mid-edit does not flip the
  /// mode dropdown back to NAT (QGUI-NET-001). The init flag defers
  /// the first derivation until the loaded conf is rendered.
  bool _networkBridged = false;
  bool _networkBridgedInit = false;

  static const _fixedKeys = {
    'guest_os',
    'ram',
    'cpu_cores',
    'disk_size',
    'boot',
    'network',
    'bridge',
    'vlan',
    'macaddr',
    'secureboot',
    'tpm',
    'display',
    'viewer',
    'sound_card',
    'sound_duplex',
    'public_dir',
    'usb_devices',
    'gpu_passthrough',
    'port_forwards',
    'fixed_iso',
    'floppy',
    'iso',
    'img',
    'width',
    'height',
    'fullscreen',
    'gl',
    'access',
    'ssh_access',
    'ssh_port',
    'spice_port',
    'spice_tls',
    'ipv6',
    'ipv6_net',
    'monitor',
    'serial',
    'keyboard',
    'keyboard_layout',
    'mouse',
    'usb_controller',
    'braille',
    'cpu_pinning',
    'extra_args',
    'ignore_tsc_warning',
    'extra_nics',
    'extra_macs',
    'extra_disks',
    'storage',
  };

  final Map<String, TextEditingController> _controllers = {};
  final Map<String, GlobalKey> _sectionKeys = {};
  List<String> _rawLines = [];
  List<String> _extraKeys = [];
  bool _loading = true;
  // RES-03: host resources contextualise the VM allocation fields.
  int? _hostMemBytes;
  int _hostCpus = 0;
  bool _loadFailed = false;
  bool _advanced = false;
  bool _saving = false;
  bool _allowPop = false;
  String _search = '';
  Map<String, String> _errors = const {};
  Map<String, bool> _viewerAvailable = const {};
  final _form = GlobalKey<FormState>();
  static const _arrayKeys = {
    'port_forwards',
    'usb_devices',
    'extra_nics',
    'extra_macs',
    'extra_disks',
  };

  /// Conf locator: the pool-resolved absolute path when the pools
  /// know the VM (STO-04); the relative `<name>.conf` while they
  /// resolve — the conf store and backend args accept both.
  /// For direct file IO use `_confAbs`.
  String get _confPath =>
      ref.read(vmConfPathForProvider(widget.vmName)) ?? '${widget.vmName}.conf';

  String get _confAbs => p.isAbsolute(_confPath)
      ? _confPath
      : p.join(ref.read(workingDirectoryProvider), _confPath);

  List<String>? get _sectionFilter => widget.section
      ?.split(',')
      .map((s) => s.trim().toLowerCase())
      .where((s) => s.isNotEmpty)
      .toList();

  @override
  void initState() {
    super.initState();
    _advanced = ref.read(uiPreferencesProvider).advancedConfig;
    _load();
    _loadViewerAvailability();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadViewerAvailability() async {
    final probe = ref.read(hostProbeProvider);
    final result = <String, bool>{};
    try {
      for (final v in const ['spicy', 'remote-viewer']) {
        result[v] = await probe.hasTool(v);
      }
    } catch (_) {
      // Probe failure — viewers stay "unknown" rather than escaping.
    }
    if (mounted) setState(() => _viewerAvailable = result);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final raw = await ref.read(vmConfigStoreProvider).loadRaw(_confPath);
      final (ramBytes: hostMem, cpuCount: hostCpus) = await ref
          .read(hostProbeProvider)
          .hostResources();
      if (!mounted) return;
      final lines = raw.split('\n');
      final found = <String>{};
      for (final line in lines) {
        final m = RegExp(r'^([a-zA-Z_][\w-]*)\s*=').firstMatch(line.trim());
        if (m != null) found.add(m.group(1)!);
      }
      setState(() {
        _rawLines = lines;
        _extraKeys = (found.difference(_fixedKeys)).toList()..sort();
        _hostMemBytes = hostMem;
        _hostCpus = hostCpus;
        _loading = false;
      });
      // Controllers were built from the previous _rawLines — resync
      // them to the fresh values or "Reload from disk" keeps showing
      // (and a later save would rewrite) the stale edits.
      for (final e in _controllers.entries) {
        e.value.text = _current(e.key);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _loading = false;
      });
    }
  }

  String _current(String key) {
    // Conf semantics are last-wins (bash `source`, ConfDocument.toMap)
    // — scan backwards so a duplicated key shows its effective value,
    // not the stale first occurrence.
    for (var i = _rawLines.length - 1; i >= 0; i--) {
      final line = _rawLines[i];
      if (_arrayKeys.contains(key)) {
        final m = RegExp('^${RegExp.escape(key)}=\\((.*)\\)\\s*\$')
            .firstMatch(line.trim());
        if (m != null) return parseVmArray(m.group(1)!).join(', ');
      }
      final m = RegExp('^${RegExp.escape(key)}="(.*)"').firstMatch(line.trim());
      if (m != null) return decodeVmValue(m.group(1)!);
    }
    return '';
  }

  static int? _sizeBytes(String v) {
    final m = RegExp(
      r'^(\d+(?:\.\d+)?)([KMGT])$',
      caseSensitive: false,
    ).firstMatch(v.trim());
    if (m == null) return null;
    final n = double.parse(m.group(1)!);
    const mult = {'K': 1 << 10, 'M': 1 << 20, 'G': 1 << 30, 'T': 1 << 40};
    final bytes = n * mult[m.group(2)!.toUpperCase()]!;
    return bytes.isFinite ? bytes.round() : null;
  }

  /// RES-03: shows the host's RAM/CPU next to the allocation fields and
  /// warns once the VM would claim over 80 % of either resource.
  Widget? _resourcesHeader(BuildContext context) {
    final mem = _hostMemBytes;
    if (mem == null && _hostCpus <= 0) return null;
    final ram = _sizeBytes(_current('ram'));
    final cores = int.tryParse(_current('cpu_cores').trim()) ?? 0;
    final over =
        (mem != null && ram != null && ram > (mem * 0.8).round()) ||
        (_hostCpus > 0 && cores > (_hostCpus * 0.8).round());
    final scheme = Theme.of(context).colorScheme;
    final text =
        'Host: ${mem != null ? formatBytes(mem) : context.t('unknown')} RAM · $_hostCpus CPU';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.computer_outlined,
              size: 16,
              color: over ? scheme.error : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                over
                    ? context.t(
                        '{0} — this VM would claim over 80% of the host',
                        args: [text],
                      )
                    : text,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: over ? scheme.error : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Builder(
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _presetChips(context),
              if (mem != null && mem > 0) ...[
                const SizedBox(height: 8),
                // Share-of-host bar: "4G of 16 GB" reads instantly —
                // raw numbers alone made over-commit easy to miss.
                _shareOfHost(
                  context,
                  share: ((_sizeBytes(_controllerFor('ram').text) ?? 0) / mem)
                      .clamp(0.0, 1.0),
                  label: context.t(
                    '{0} of {1} allocated',
                    args: [
                      if (_controllerFor('ram').text.trim().isEmpty)
                        '—'
                      else
                        _controllerFor('ram').text.trim(),
                      formatBytes(mem),
                    ],
                  ),
                ),
              ],
              if (_hostCpus > 0) ...[
                const SizedBox(height: 6),
                // Same share-of-host bar for CPU cores — over-commit
                // is as easy to miss on cores as on RAM (VISTA-036).
                _shareOfHost(
                  context,
                  share:
                      ((int.tryParse(_controllerFor('cpu_cores').text.trim()) ??
                                  0) /
                              _hostCpus)
                          .clamp(0.0, 1.0),
                  label: context.t(
                    '{0} of {1} cores allocated',
                    args: [
                      if (_controllerFor('cpu_cores').text.trim().isEmpty)
                        '—'
                      else
                        _controllerFor('cpu_cores').text.trim(),
                      '$_hostCpus',
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Preset chips — ChoiceChip marks which preset the current values
  /// match; 'Custom' labels every other combination.
  Widget _presetChips(BuildContext context) {
    // Labels are translated eagerly so each msgid stays a literal
    // `context.t()` the i18n extractor can see (dynamic keys never
    // reach the catalog).
    final presets = [
      (context.t('Light'), '2G', '2'),
      (context.t('Balanced'), '4G', '4'),
      (context.t('Performance'), '8G', '8'),
    ];
    final ram = _controllerFor('ram').text.trim();
    final cpu = _controllerFor('cpu_cores').text.trim();
    final matchesPreset = presets.any((p) => p.$2 == ram && p.$3 == cpu);
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final preset in presets)
          ChoiceChip(
            visualDensity: VisualDensity.compact,
            selected: preset.$2 == ram && preset.$3 == cpu,
            label: Text(preset.$1),
            tooltip:
                '${preset.$2} RAM · ${preset.$3} CPU — ${context.t('applies to Memory and CPU cores')}',
            onSelected: (_) {
              _controllerFor('ram').text = preset.$2;
              _controllerFor('cpu_cores').text = preset.$3;
            },
          ),
        if (!matchesPreset)
          Chip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.tune, size: 16),
            label: Text(context.t('Custom')),
          ),
      ],
    );
  }

  /// Half-width share-of-host bar plus its "X of Y allocated" label —
  /// shared by the RAM and CPU indicators.
  Widget _shareOfHost(
    BuildContext context, {
    required double share,
    required String label,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          SizedBox(
            width: constraints.maxWidth * 0.5,
            child: LinearProgressIndicator(
              value: share,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              color: share > 0.8
                  ? Theme.of(context).colorScheme.error
                  : Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }

  /// Public rebuild hook for the stateless section card — field-mode
  /// switches (e.g. network → bridged) need a setState from outside
  /// `State` without touching the protected member directly.
  void rebuildFields() => setState(() {});

  TextEditingController _controllerFor(String key) => _controllers.putIfAbsent(
    key,
    // A listener per controller keeps _isDirty (and the enabled state of
    // the Save button) live while the user types in any field.
    () => TextEditingController(text: _current(key))
      ..addListener(() {
        if (mounted) setState(() {});
      }),
  );

  /// True when any field differs from the loaded configuration.
  bool get _isDirty => _controllers.entries.any(
    (e) => e.value.text.trim() != _current(e.key).trim(),
  );

  /// Intercepts navigation away (back button, swipe, system close)
  /// while edits are unsaved — offers Save, Discard and Keep editing.
  Future<void> _onPopAttempt() async {
    if (_allowPop) return;
    if (!_isDirty) {
      _releaseAndPop();
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Discard unsaved changes?')),
        content: Text(
          context.t('Your edits to this configuration have not been saved.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: Text(context.t('Keep editing')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: Text(context.t('Discard')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: Text(context.t('Save')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == 'cancel') return;
    if (choice == 'discard') {
      _releaseAndPop();
      return;
    }
    await _save();
  }

  /// Releases the pop guard, then pops once PopScope has rebuilt with
  /// `canPop: true`.
  void _releaseAndPop() {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.canPop()) context.pop();
    });
  }

  List<_Section> _sections(BuildContext context) => [
    _Section('general', context.t('General'), ['guest_os', 'iso', 'img']),
    _Section('resources', context.t('Resources'), [
      'ram',
      'cpu_cores',
      'disk_size',
      'cpu_pinning',
      'preallocation',
      'disk_compress',
      'disk_encrypt',
    ]),
    _Section('boot', context.t('Boot & firmware'), [
      'boot',
      'secureboot',
      'tpm',
      'ignore_tsc_warning',
    ]),
    _Section('network', context.t('Network'), [
      'network',
      'bridge',
      'vlan',
      'macaddr',
      'extra_nics',
      'port_forwards',
      'access',
      'ssh_access',
      'ssh_port',
      'spice_port',
      'spice_tls',
      'ipv6',
      'ipv6_net',
    ]),
    _Section('display', context.t('Display & sound'), [
      'display',
      'viewer',
      'sound_card',
      'sound_duplex',
      'width',
      'height',
      'fullscreen',
      'gl',
    ]),
    _Section('devices', context.t('Devices'), [
      'usb_devices',
      'gpu_passthrough',
      'usb_controller',
      'keyboard',
      'keyboard_layout',
      'mouse',
      'braille',
    ]),
    _Section('sharing', context.t('Sharing'), [
      'public_dir',
      'fixed_iso',
      'floppy',
      'extra_disks',
      'storage',
    ]),
    _Section('console', context.t('Console'), ['monitor', 'serial']),
    _Section('tuning', context.t('Advanced tuning'), ['extra_args']),
  ];

  @override
  Widget build(BuildContext context) {
    final allSections = _sections(context);
    final filter = _sectionFilter;
    final sections = [
      for (final s in allSections)
        if (filter == null || filter.contains(s.id)) s,
    ];
    for (final s in sections) {
      _sectionKeys.putIfAbsent(s.title, GlobalKey.new);
    }
    if (_advanced && _extraKeys.isNotEmpty) {
      _sectionKeys.putIfAbsent(
        context.t('Advanced (other keys)'),
        GlobalKey.new,
      );
    }
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onPopAttempt();
      },
      child: CallbackShortcuts(
        // Ctrl+S saves like the button does — a desktop form is expected
        // to honour the save accelerator (QGUI-X-002).
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
            if (!_saving && _isDirty) _save();
          },
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(context.t('Settings — {0}', args: [widget.vmName])),
            actions: _appBarActions(),
          ),
          body: _body(sections, filter),
          // Fixed action bar (ALLSET-002): cancel/save always visible,
          // unsaved-changes indicator and an error summary next to Save.
          bottomNavigationBar: _loading || _loadFailed ? null : _actionBar(),
        ),
      ),
    );
  }
}
