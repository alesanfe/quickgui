// Custom-check dialog for the automation page — split out of
// automation_form_checks.dart. Same library (`part of`
// automation_page), but a standalone StatefulWidget so the ~20-field
// form owns its state instead of closure-captured locals.
part of 'automation_page.dart';

/// "Add custom check" dialog — a type picker switching the parameter
/// fields, live engine-parity validation, severity/timeout/retries and
/// repair metadata. Pops with the assembled [AutomationCheck], or null
/// on cancel.
class _CustomCheckDialog extends StatefulWidget {
  const _CustomCheckDialog();

  @override
  State<_CustomCheckDialog> createState() => _CustomCheckDialogState();
}

class _CustomCheckDialogState extends State<_CustomCheckDialog> {
  final _name = TextEditingController();
  final _run = TextEditingController();
  final _expect = TextEditingController();
  final _param =
      TextEditingController(); // service/path/url/host/package/process
  final _param2 = TextEditingController(); // contains/mode
  final _port = TextEditingController();
  final _timeout = TextEditingController();
  final _retries = TextEditingController();
  final _needs = TextEditingController();
  final _metricValue = TextEditingController();
  final _repair = TextEditingController();
  var _repairAs = '';
  var _repairLevel = '';
  var _repairRisk = '';
  var _type = 'command';
  var _serviceState = 'active';
  var _severity = 'required';
  var _metric = 'disk-free-pct';
  var _op = '>';
  var _presetName = 'basic';
  var _deriveName = 'tool';
  final _platforms = <String>{};

  @override
  void dispose() {
    for (final c in [
      _name,
      _run,
      _expect,
      _param,
      _param2,
      _port,
      _timeout,
      _retries,
      _needs,
      _metricValue,
      _repair,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Repair metadata without a repair action fails engine-side —
  /// a `binary` check counts: it self-repairs by installing bin.
  bool _repairFieldsOk() =>
      (_repairAs.isEmpty && _repairLevel.isEmpty && _repairRisk.isEmpty) ||
      _repair.text.trim().isNotEmpty ||
      _type == 'binary';

  /// The candidate the engine would validate — only the fields the
  /// coded validator reads, so the mirror predicts rejection before
  /// the profile reaches quickprovision (backend stays authoritative).
  AutomationCheck _candidate() => AutomationCheck(
    name: _type == 'preset' ? _presetName : _name.text.trim(),
    type: _type,
    run: _run.text.trim(),
    expect: _expect.text.trim(),
    severity: _severity,
    timeoutSec: int.tryParse(_timeout.text.trim()) ?? 0,
    retries: int.tryParse(_retries.text.trim()) ?? 0,
    platforms: _platforms.toList(),
  );

  List<ProfileIssue> _compatIssues() =>
      checkCompatibilityIssues(_candidate(), 0);

  bool _fieldsValid() {
    switch (_type) {
      case 'preset':
        return true; // name comes from the preset picker
      case 'qmp':
      case 'qmp-probe':
      case 'proc':
      case 'snapshot':
      case 'manifest':
        return _name.text.trim().isNotEmpty;
      case 'derive':
        // name IS the target — the archetype dropdown always holds
        // a valid value; the mount archetype also needs the path.
        if (_deriveName == 'mount' && _param.text.trim().isEmpty) {
          return false;
        }
        return _name.text.trim().isNotEmpty;
      case 'mount':
      case 'sysctl':
      case 'dns':
        return _name.text.trim().isNotEmpty && _param.text.trim().isNotEmpty;
      case 'listener':
        final p = int.tryParse(_port.text.trim()) ?? 0;
        return _name.text.trim().isNotEmpty && p > 0 && p <= 65535;
      case 'version':
        return _name.text.trim().isNotEmpty &&
            _param.text.trim().isNotEmpty &&
            _expect.text.trim().isNotEmpty;
      case 'log':
        return _name.text.trim().isNotEmpty;
      case 'service':
      case 'file':
      case 'http':
      case 'package':
      case 'process':
      case 'binary':
        return _name.text.trim().isNotEmpty && _param.text.trim().isNotEmpty;
      case 'port':
        final p = int.tryParse(_port.text.trim()) ?? 0;
        return _name.text.trim().isNotEmpty && p > 0 && p <= 65535;
      case 'tcp':
        // port 0 = the run's SSH forward — valid and useful.
        final p = int.tryParse(_port.text.trim()) ?? 0;
        return _name.text.trim().isNotEmpty && p >= 0 && p <= 65535;
      case 'metric':
        return _name.text.trim().isNotEmpty && _metricValueNumber() != 0;
      default: // command + manual
        return _name.text.trim().isNotEmpty && _run.text.trim().isNotEmpty;
    }
  }

  /// double.tryParse accepts 'nan'/'inf' — non-finite input reads as
  /// 0 so it fails validation instead of serializing `value = NaN`
  /// (invalid TOML) into the profile.
  double _metricValueNumber() {
    final v = double.tryParse(_metricValue.text.trim());
    return v != null && v.isFinite ? v : 0;
  }

  AutomationCheck _buildCheck() => AutomationCheck(
    name: _type == 'preset' ? _presetName : _name.text.trim(),
    type: _type,
    run: _run.text.trim(),
    expect: _expect.text.trim(),
    severity: _severity,
    timeoutSec: int.tryParse(_timeout.text.trim()) ?? 0,
    retries: int.tryParse(_retries.text.trim()) ?? 0,
    needs: [
      for (final d in _needs.text.split(','))
        if (d.trim().isNotEmpty) d.trim(),
    ],
    service: _type == 'service' || _type == 'log' ? _param.text.trim() : '',
    state: _type == 'service' ? _serviceState : '',
    path:
        _type == 'file' ||
            _type == 'mount' ||
            _type == 'sysctl' ||
            (_type == 'derive' && _deriveName == 'mount')
        ? _param.text.trim()
        : '',
    contains: _type == 'file' ? _param2.text.trim() : '',
    mode: _type == 'file' ? _port.text.trim() : '',
    host: _type == 'port' || _type == 'tcp' || _type == 'dns'
        ? _param.text.trim()
        : '',
    port:
        _type == 'port' ||
            _type == 'tcp' ||
            _type == 'listener' ||
            (_type == 'derive' && _deriveName == 'web-service')
        ? int.tryParse(_port.text.trim()) ?? 0
        : 0,
    url: _type == 'http'
        ? _param.text.trim()
        : (_type == 'derive' && _deriveName == 'web-service'
              ? _param2.text.trim()
              : ''),
    package: _type == 'package' ? _param.text.trim() : '',
    process: _type == 'process' ? _param.text.trim() : '',
    bin: _type == 'binary' || _type == 'version' ? _param.text.trim() : '',
    derive: _type == 'derive' ? _deriveName : '',
    metric: _type == 'metric' ? _metric : '',
    op: _type == 'metric' || _type == 'version' ? _op : '',
    metricValue: _type == 'metric' || _type == 'log' ? _metricValueNumber() : 0,
    platforms: _platforms.toList(),
    repair: _repair.text.trim(),
    repairAs: _repair.text.trim().isNotEmpty && _repairAs.isNotEmpty
        ? _repairAs
        : '',
    repairLevel: _repair.text.trim().isNotEmpty || _type == 'binary'
        ? _repairLevel
        : '',
    repairRisk: _repair.text.trim().isNotEmpty || _type == 'binary'
        ? _repairRisk
        : '',
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Custom post-install check')),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: _type == 'preset'
                      ? DropdownButtonFormField<String>(
                          initialValue: _presetName,
                          decoration: InputDecoration(
                            labelText: context.t('Preset'),
                          ),
                          items: [
                            for (final p in const [
                              'basic',
                              'full',
                              'production',
                            ])
                              DropdownMenuItem(
                                value: p,
                                child: Text(checkPresetLabel(context, p)),
                              ),
                          ],
                          onChanged: (v) =>
                              setState(() => _presetName = v ?? 'basic'),
                        )
                      : TextField(
                          controller: _name,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: context.t('Name'),
                            hintText: context.t('e.g. docker-running'),
                          ),
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: _type,
                    decoration: InputDecoration(labelText: context.t('Type')),
                    items: [
                      for (final t in const [
                        'command',
                        'service',
                        'file',
                        'port',
                        'http',
                        'manual',
                        'metric',
                        'package',
                        'process',
                        'tcp',
                        'qmp',
                        'qmp-probe',
                        'proc',
                        'snapshot',
                        'manifest',
                        'binary',
                        'mount',
                        'listener',
                        'dns',
                        'version',
                        'log',
                        'sysctl',
                        'derive',
                        'preset',
                      ])
                        DropdownMenuItem(value: t, child: Text(t)),
                    ],
                    onChanged: (v) => setState(() => _type = v ?? 'command'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ..._typeFields(),
            const SizedBox(height: 12),
            ..._commonFields(),
            _issuesBanner(),
          ],
        ),
      ),
    ),
    actions: [
      const DialogCancelButton(),
      FilledButton(
        onPressed:
            _fieldsValid() && _repairFieldsOk() && _compatIssues().isEmpty
            ? () => Navigator.of(context).pop(_buildCheck())
            : null,
        child: Text(context.t('Add')),
      ),
    ],
  );
}
