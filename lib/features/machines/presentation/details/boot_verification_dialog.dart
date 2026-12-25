import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/boot_verification_runner.dart';
import 'package:quickgui/features/machines/application/start_gate_check.dart';
import 'package:quickgui/features/machines/domain/boot_verification.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/shared/dialogs/message_dialog.dart';

/// QGUI-P0-020: the verification-boot dialog.
///
/// Three phases in one dialog: configuration (firmware + duration),
/// live observation (the milestone checklist fills in real time as the
/// tracker detects evidence) and the verdict. Cancellation stops the
/// observation; the machine itself keeps running unless the user asked
/// for a shutdown at the end — a verification boot is a test, so the
/// shutdown offer defaults on.
class BootVerificationDialog extends ConsumerStatefulWidget {
  const BootVerificationDialog({
    required this.vmName,
    required this.vmDir,
    required this.confPath,
    this.connectSerial,
    super.key,
  });

  final String vmName;
  final String vmDir;
  final String confPath;

  /// Test seam: the serial attach defaults to real unix sockets, which
  /// widget tests cannot drive — they inject a fake channel instead.
  final SerialConnector? connectSerial;

  @override
  ConsumerState<BootVerificationDialog> createState() =>
      _BootVerificationDialogState();
}

class _BootVerificationDialogState
    extends ConsumerState<BootVerificationDialog> {
  VerificationFirmware _firmware = VerificationFirmware.efi;
  Duration _duration = const Duration(minutes: 2);
  bool _stopAfter = true;

  BootVerificationSession? _session;
  StreamSubscription<void>? _sub;
  BootVerdict? _verdict;

  bool get _running => _session != null && _verdict == null;

  @override
  void initState() {
    super.initState();
    // Preselect the firmware the conf resolves to today — verification
    // against the *other* firmware is the explicit choice.
    final boot = ref.read(vmConfigStoreProvider).read(widget.confPath, 'boot');
    if (boot != null && !boot.toLowerCase().contains('efi')) {
      _firmware = VerificationFirmware.bios;
    }
    // QGUI-P1-065: the configured default seeds the timeout — still a
    // per-run choice below, the preference only changes where it starts.
    _duration = Duration(
      minutes: ref.read(uiPreferencesProvider).bootVerificationTimeoutMinutes,
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    // QGUI-P0-021: a verification boot is a start — admission control
    // applies here the same as everywhere. The gate runs at launch
    // time, not dialog-open time: minutes may pass between the two.
    await ref.read(uiPreferencesProvider.notifier).ensureLoaded();
    if (!mounted) return;
    final limits = ref.read(uiPreferencesProvider);
    final confKeys = ref.read(vmConfigStoreProvider).readKeys(widget.confPath, [
      'ram',
      'ssh_port',
      'spice_port',
      'port_forwards',
    ]);
    final decision =
        await StartGateCheck(
          ref.read(backendProvider),
          ref.read(hostProbeProvider),
        ).evaluate(
          widget.vmName,
          maxRunning: limits.maxRunningVms,
          reserveMb: limits.hostRamReserveMb,
          confRam: confKeys['ram'],
          confValues: confKeys,
        );
    if (!mounted) return;
    if (!decision.allowed) {
      await showMessageDialog(
        context,
        title: context.t('Cannot start the machine'),
        message: switch (decision.reason) {
          StartBlockReason.cap => context.t(
            'The configured maximum of simultaneous machines is already running. Stop one first, or raise the limit in Settings.',
          ),
          StartBlockReason.memory => context.t(
            'Not enough memory available on the host for this machine and the configured reserve.',
          ),
          StartBlockReason.portConflict => context.t(
            'A host port this machine needs is already taken: {0}. Another machine or program is using it — free the port or choose a different one in the machine settings.',
            args: [
              (decision.conflicts ?? const [])
                  .map((c) => '${c.service} ${c.port}')
                  .join(', '),
            ],
          ),
          null => '',
        },
      );
      return;
    }
    final runner = BootVerificationRunner(
      ref.read(backendProvider),
      ref.read(vmConfigStoreProvider),
      connectSerial: widget.connectSerial,
    );
    final session = await runner.start(
      vmName: widget.vmName,
      vmDir: widget.vmDir,
      confPath: widget.confPath,
      firmware: _firmware,
      maxDuration: _duration,
    );
    if (!mounted) {
      session.cancel();
      return;
    }
    setState(() => _session = session);
    _sub = session.events.listen((_) {
      if (mounted) setState(() {});
    });
    final verdict = await session.completion;
    if (!mounted) return;
    setState(() => _verdict = verdict);
    if (_stopAfter && session.launched && !session.qemuDied) {
      // ACPI powerdown — graceful when the guest supports it; the
      // alternative (kill) risks the guest filesystem mid-write.
      unawaited(
        ref
            .read(backendProvider)
            .monitorCommand(widget.vmName, 'system_powerdown'),
      );
    }
  }

  void _cancel() {
    _session?.cancel();
  }

  String _milestoneLabel(BootMilestone m) => switch (m) {
    BootMilestone.firmware => context.t('Firmware'),
    BootMilestone.bootloader => context.t('Bootloader'),
    BootMilestone.kernel => context.t('Kernel'),
    BootMilestone.installer => context.t('Installer'),
    BootMilestone.login => context.t('Login'),
    BootMilestone.desktop => context.t('Desktop'),
  };

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return AlertDialog(
      title: Text(context.t('Verification boot — {0}', args: [widget.vmName])),
      content: SizedBox(
        width: 480,
        child: session == null ? _configPhase() : _observePhase(),
      ),
      actions: [
        if (session == null) ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.t('Cancel')),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.play_arrow),
            label: Text(context.t('Start verification')),
            onPressed: _start,
          ),
        ] else if (_running) ...[
          TextButton(
            onPressed: _cancel,
            child: Text(context.t('Cancel verification')),
          ),
        ] else ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.t('Close')),
          ),
        ],
      ],
    );
  }

  Widget _configPhase() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t(
            'Boots the machine as a temporary test and collects the milestones it reaches (firmware, bootloader, kernel, installer, login, desktop). Evidence and the verdict are saved inside the machine folder.',
          ),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<VerificationFirmware>(
          initialValue: _firmware,
          decoration: InputDecoration(labelText: context.t('Firmware')),
          items: [
            DropdownMenuItem(
              value: VerificationFirmware.efi,
              child: Text(context.t('UEFI')),
            ),
            DropdownMenuItem(
              value: VerificationFirmware.bios,
              child: Text(context.t('Legacy BIOS')),
            ),
          ],
          onChanged: (v) => setState(() => _firmware = v ?? _firmware),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<Duration>(
          initialValue: _duration,
          decoration: InputDecoration(labelText: context.t('Maximum duration')),
          items: [
            for (final minutes in {
              1,
              2,
              5,
              10,
              _duration.inMinutes,
            }.toList()..sort())
              DropdownMenuItem(
                value: Duration(minutes: minutes),
                child: Text(context.t('{0} minutes', args: ['$minutes'])),
              ),
          ],
          onChanged: (v) => setState(() => _duration = v ?? _duration),
        ),
        const SizedBox(height: 12),
        CheckboxListTile(
          value: _stopAfter,
          onChanged: (v) => setState(() => _stopAfter = v ?? true),
          title: Text(context.t('Shut down the machine when finished')),
          subtitle: Text(
            context.t('Requests an ACPI shutdown once the verdict is in.'),
          ),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
      ],
    );
  }

  Widget _observePhase() {
    final session = _session!;
    final verdict = _verdict;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_running)
          Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Text(
                context.t(
                  'Observing — {0}s of {1}s',
                  args: [
                    '${session.elapsedMs ~/ 1000}',
                    '${_duration.inSeconds}',
                  ],
                ),
              ),
            ],
          ),
        const SizedBox(height: 8),
        for (final m in BootMilestone.values) _milestoneRow(session, m),
        if (verdict != null) ...[const Divider(), _verdictSummary(verdict)],
      ],
    );
  }

  Widget _milestoneRow(BootVerificationSession session, BootMilestone m) {
    final hit = session.tracker.hits.where((h) => h.milestone == m).firstOrNull;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(
            hit == null ? Icons.radio_button_unchecked : Icons.check_circle,
            size: 18,
            color: hit == null ? Theme.of(context).disabledColor : Colors.green,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(_milestoneLabel(m))),
          if (hit != null)
            Text(
              '${(hit.atMs / 1000).toStringAsFixed(1)}s',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  Widget _verdictSummary(BootVerdict verdict) {
    final theme = Theme.of(context);
    final String headline;
    final Color color;
    if (verdict.cancelled) {
      headline = context.t('Verification cancelled — no verdict recorded');
      color = theme.disabledColor;
    } else if (verdict.failureKind == BootFailureKind.host) {
      headline = context.t(
        'Host failure: {0}',
        args: [verdict.failureDetail ?? ''],
      );
      color = theme.colorScheme.error;
    } else if (verdict.failureKind == BootFailureKind.guest) {
      headline = context.t(
        'Guest did not complete boot: {0}',
        args: [verdict.failureDetail ?? ''],
      );
      color = theme.colorScheme.error;
    } else if (verdict.furthest != null) {
      headline = context.t(
        'Boot verified up to: {0}',
        args: [_milestoneLabel(verdict.furthest!)],
      );
      color = Colors.green;
    } else {
      headline = context.t('No boot evidence was detected');
      color = theme.colorScheme.error;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          headline,
          style: theme.textTheme.titleSmall?.copyWith(color: color),
        ),
        const SizedBox(height: 4),
        Text(
          context.t(
            'Evidence saved in {0}',
            args: [BootVerificationRunner.evidenceDir(widget.vmDir)],
          ),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// Opens the verification-boot dialog for [vmName].
Future<void> showBootVerificationDialog(
  BuildContext context, {
  required String vmName,
  required String vmDir,
  required String confPath,
  SerialConnector? connectSerial,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => BootVerificationDialog(
      vmName: vmName,
      vmDir: vmDir,
      confPath: confPath,
      connectSerial: connectSerial,
    ),
  );
}
