import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/shared/dialogs/confirm_dialog.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/widgets/dispose_on_unmount.dart';

/// Managed qenet networks panel (NET-02/NET-03): lists `quickemu-net
/// ls` rows and offers create / destroy / doctor via the host tool.
/// Missing tool degrades to a hint — the launcher auto-provisions
/// nets anyway.
class ManagedNetworksDialog extends StatefulWidget {
  const ManagedNetworksDialog({super.key});

  @override
  State<ManagedNetworksDialog> createState() => _ManagedNetworksDialogState();
}

class _ManagedNetworksDialogState extends State<ManagedNetworksDialog> {
  List<String> _rows = const [];
  String? _notice;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _run(List<String> args) async {
    setState(() => _busy = true);
    final r = await runHost('quickemu-net', args);
    if (!mounted) return;
    final out = '${r.stdout}${r.stderr}'.trim();
    setState(
      () => _notice = r.exitCode == 0 ? (out.isEmpty ? null : out) : out,
    );
    await _refresh();
  }

  Future<void> _refresh() async {
    final probe = await commandAvailable('quickemu-net');
    if (!mounted) return;
    if (!probe) {
      setState(() {
        _rows = const [];
        _busy = false;
        _notice = context.t(
          'quickemu-net not found — managed networks are created automatically on first use',
        );
      });
      return;
    }
    final r = await runHost('quickemu-net', ['ls']);
    if (!mounted) return;
    setState(() {
      _rows = '${r.stdout}'.trim().isEmpty
          ? const []
          : '${r.stdout}'.trim().split('\n');
      _busy = false;
    });
  }

  Future<void> _create() async {
    final nameCtl = TextEditingController();
    final subnetCtl = TextEditingController();
    String? nameErr;
    String? subnetErr;
    final created = await showDialog<bool>(
      context: context,
      // DisposeOnUnmount frees the controllers at unmount (after the
      // exit transition) — the .text reads right after `await` still
      // see them live.
      builder: (c) => DisposeOnUnmount(
        onDispose: [nameCtl.dispose, subnetCtl.dispose],
        child: StatefulBuilder(
          builder: (c, setD) {
            String? checkName(String v) {
              final t = v.trim();
              if (t.isEmpty) return c.t('Name is required');
              if (!RegExp(r'^[a-zA-Z0-9_-]{1,32}$').hasMatch(t)) {
                return c.t('Letters, digits, - and _ only');
              }
              return null;
            }

            String? checkSubnet(String v) {
              final t = v.trim();
              if (t.isEmpty) return null;
              return RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}/\d{1,2}$')
                      .hasMatch(t)
                  ? null
                  : c.t('Use a.b.c.d/nn');
            }

            final valid =
                checkName(nameCtl.text) == null &&
                checkSubnet(subnetCtl.text) == null;
            return AlertDialog(
              title: Text(c.t('New managed network')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtl,
                    autofocus: true,
                    onChanged: (v) => setD(() => nameErr = checkName(v)),
                    decoration: InputDecoration(
                      labelText: c.t('Network name'),
                      errorText: nameErr,
                    ),
                  ),
                  TextField(
                    controller: subnetCtl,
                    onChanged: (v) => setD(() => subnetErr = checkSubnet(v)),
                    onSubmitted: (_) {
                      if (valid) Navigator.pop(c, true);
                    },
                    decoration: InputDecoration(
                      labelText: c.t('Subnet (optional)'),
                      hintText: '10.99.0.0/24',
                      errorText: subnetErr,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: Text(c.t('Cancel')),
                ),
                FilledButton(
                  onPressed: valid ? () => Navigator.pop(c, true) : null,
                  child: Text(c.t('Create')),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (created != true || !mounted) return;
    final args = ['create', nameCtl.text.trim()];
    if (subnetCtl.text.trim().isNotEmpty) {
      args.addAll(['--subnet', subnetCtl.text.trim()]);
    }
    await _run(args);
  }

  Future<void> _destroy(String row) async {
    final name = row.split(':').first;
    final ok = await showConfirmDialog(
      context,
      title: context.t('Destroy network?'),
      message: context.t(
        'This removes "{0}" and its DHCP leases.',
        args: [name],
      ),
      confirmLabel: context.t('Destroy'),
      destructive: true,
    );
    if (ok) await _run(['destroy', name]);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.t('Managed networks')),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_rows.isEmpty && !_busy && _notice == null)
              Text(context.t('No managed networks')),
            for (final row in _rows)
              ListTile(
                dense: true,
                leading: const Icon(Icons.hub_outlined),
                title: Text(row.split(':').first),
                subtitle: Text(row.substring(row.indexOf(':') + 1).trim()),
                trailing: LabeledIconButton(
                  icon: Icons.delete_outline,
                  label: context.t('Destroy network'),
                  onPressed: _busy ? null : () => _destroy(row),
                ),
              ),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _notice!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.health_and_safety_outlined),
          label: Text(context.t('Health check')),
          onPressed: _busy ? null : () => _run(['doctor']),
        ),
        TextButton.icon(
          icon: const Icon(Icons.add),
          label: Text(context.t('New network')),
          onPressed: _busy ? null : _create,
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.t('Close')),
        ),
      ],
    );
  }
}
