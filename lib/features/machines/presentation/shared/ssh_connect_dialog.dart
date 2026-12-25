import 'package:quickgui/shared/components/molecules/copy_chip.dart';

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/widgets/dispose_on_unmount.dart';

/// SSH connect flow: asks for the guest username (remembered per VM),
/// lets the user pick the connection target — the forwarded host port
/// or a bridged guest address reported by the agent (QG-051) — offers
/// to drop the stale known_hosts entry, and launches the terminal
/// emulator running ssh.
///
/// GUEST-06: each VM also keeps a credential profile — an optional
/// identity file (prefs) and an optional password in the session
/// keyring (Secret Service via `secret-tool`). A stored password is
/// delivered to ssh through a generated `SSH_ASKPASS` helper that
/// exec's `secret-tool lookup`, so the secret never appears on argv,
/// in a file, or in the dialog on a second visit.
Future<void> showSshConnectDialog(
  BuildContext context, {
  required VirtualizationBackend backend,
  required PreferencesRepository prefs,
  required String vm,
  required String confPath,
  required String sshPort,
  required String terminalEmulator,
  List<String> guestAddresses = const [],
  SecretStore? secrets,
}) async {
  final secretStore = secrets ?? SecretStore();
  String? savedUser;
  String? savedTarget;
  String? savedIdentity;
  try {
    savedUser = await prefs.getAs<String>('sshUser_$vm');
    savedTarget = await prefs.getAs<String>('sshTarget_$vm');
    savedIdentity = await prefs.getAs<String>('sshIdentity_$vm');
  } catch (_) {
    // Unreadable prefs — the dialog opens with environment defaults.
  }
  if (!context.mounted) return;
  final usernameController = TextEditingController(
    text: savedUser ?? Platform.environment['USER'] ?? '',
  );
  final identityController = TextEditingController(text: savedIdentity ?? '');
  final passwordController = TextEditingController();
  // The guest-address path uses its own port (default 22 — sshd's
  // well-known port on the guest, not the forwarded host port).
  final guestPortController = TextEditingController(text: '22');
  String target = guestAddresses.contains(savedTarget) ? savedTarget! : '';
  // The keyring probe is lazy: the dialog renders instantly and the
  // credential section appears once `secret-tool` availability (and a
  // stored-password lookup) resolves — never blocking the first frame
  // on keyring IPC.
  var secretsAvailable = false;
  var storedPassword = false;
  var hadStoredPassword = false;
  var keyringProbed = false;
  var backendKind = SecretBackend.none;
  String? probeResult;
  bool probeOk = false;
  // Probe lifecycle (QG-003): `probing` disables a second Test while
  // one is in flight; `probeGeneration` invalidates an in-flight probe
  // when the user edits any credential/target field — last edit wins,
  // a superseded result is dropped instead of describing stale inputs.
  var probing = false;
  var probeGeneration = 0;

  /// Resolves which password the ssh run should offer, and writes the
  /// askpass helper that hands it over: a freshly-typed password is
  /// pushed to the keyring first, a stored one is reused as-is, and
  /// neither means key/agent auth only. Returns the helper path (or
  /// null for "no password"). The helper file carries no secret —
  /// it exec's `secret-tool lookup` — so leaving it beside the conf
  /// is safe.
  Future<String?> resolveAskpass() async {
    final typed = passwordController.text;
    if (typed.isNotEmpty) {
      final ok = await secretStore.storeEntry(
        'Quickgui SSH password for $vm',
        SecretStore.sshAttrs(vm),
        typed,
      );
      if (!ok) return null;
    } else if (!storedPassword) {
      return null;
    }
    final path = p.join(p.dirname(confPath), '.ssh-askpass-$vm.sh');
    try {
      File(path).writeAsStringSync(
        await secretStore.sshAskpassScriptFor(vm),
        flush: true,
      );
      await runHost('chmod', ['700', path]);
      return path;
    } on FileSystemException {
      return null;
    }
  }

  final result = await showDialog<bool>(
    context: context,
    // The controllers live in this closure — DisposeOnUnmount frees them
    // at unmount (after the exit transition), so the .text reads right
    // after `await showDialog` still see live controllers.
    builder: (BuildContext context) => DisposeOnUnmount(
      onDispose: [
        usernameController.dispose,
        identityController.dispose,
        passwordController.dispose,
        guestPortController.dispose,
      ],
      child: StatefulBuilder(
        builder: (context, setDialogState) {
          if (!keyringProbed) {
            keyringProbed = true;
            unawaited(() async {
              try {
                final kind = await secretStore.backend();
                if (kind == SecretBackend.none) return;
                final stored =
                    await secretStore.lookupEntry(SecretStore.sshAttrs(vm)) !=
                    null;
                if (!context.mounted) return;
                setDialogState(() {
                  backendKind = kind;
                  secretsAvailable = true;
                  storedPassword = stored;
                  hadStoredPassword = stored;
                });
              } catch (_) {
                // Keyring probe failure — the credentials section
                // simply stays hidden.
              }
            }());
          }
          // Any credential/target edit supersedes an in-flight probe and
          // clears a verdict that no longer describes the inputs on
          // screen (QG-003).
          void invalidateProbe() {
            probeGeneration++;
            if (probeResult != null || probing) {
              setDialogState(() {
                probing = false;
                probeResult = null;
              });
            }
          }

          return AlertDialog(
            title: Text(context.t('Launch SSH connection to {0}', args: [vm])),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: usernameController,
                    autofocus: true,
                    onChanged: (_) => invalidateProbe(),
                    decoration: InputDecoration(
                      hintText: context.t("SSH username"),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // GUEST-06: per-VM credential profile — identity file in
                  // prefs, password in the session keyring (never stored
                  // in prefs or echoed back once saved).
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: identityController,
                          onChanged: (_) => invalidateProbe(),
                          decoration: InputDecoration(
                            hintText: context.t('Identity file (optional)'),
                          ),
                        ),
                      ),
                      LabeledIconButton(
                        icon: Icons.folder_open,
                        label: context.t('Browse'),
                        iconSize: 20,
                        onPressed: () async {
                          final List<PlatformFile>? picked;
                          try {
                            picked = await FilePicker.pickFiles(
                              dialogTitle: context.t('Pick an identity file'),
                            );
                          } catch (_) {
                            return;
                          }
                          final path = picked.firstOrNull?.path;
                          // The user may have closed the dialog while the
                          // picker was up — never setState post-dismiss.
                          if (!context.mounted) return;
                          if (path != null && path.isNotEmpty) {
                            invalidateProbe();
                            setDialogState(
                              () => identityController.text = path,
                            );
                          }
                        },
                      ),
                    ],
                  ),
                  if (secretsAvailable) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: passwordController,
                      obscureText: true,
                      onChanged: (_) => invalidateProbe(),
                      decoration: InputDecoration(
                        hintText: storedPassword
                            ? context.t('Password (saved)')
                            : context.t('Password (optional)'),
                        helperText: backendKind == SecretBackend.file
                            ? context.t(
                                'Saved encrypted on this device — leave '
                                'empty to keep the stored one',
                              )
                            : context.t(
                                'Saved in the system keyring — leave empty to keep'
                                ' the stored one',
                              ),
                      ),
                    ),
                    if (storedPassword)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          icon: const Icon(Icons.delete_outline, size: 16),
                          label: Text(context.t('Clear stored password')),
                          onPressed: () {
                            invalidateProbe();
                            setDialogState(() => storedPassword = false);
                          },
                        ),
                      ),
                  ],
                  if (probeResult != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Icon(
                            probeOk ? Icons.check_circle : Icons.error_outline,
                            size: 16,
                            color: probeOk
                                ? Colors.green
                                : Theme.of(context).colorScheme.error,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              probeResult!,
                              style: TextStyle(
                                color: probeOk
                                    ? Colors.green
                                    : Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (guestAddresses.isNotEmpty) ...[
                    Text(
                      context.t('Connect via'),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    RadioGroup<String>(
                      groupValue: target,
                      onChanged: (v) {
                        invalidateProbe();
                        setDialogState(() => target = v ?? '');
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RadioListTile<String>(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              context.t(
                                'Forwarded port (localhost:{0})',
                                args: [sshPort],
                              ),
                            ),
                            value: '',
                          ),
                          for (final ip in guestAddresses)
                            RadioListTile<String>(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                context.t('Guest address {0}', args: [ip]),
                              ),
                              value: ip,
                            ),
                        ],
                      ),
                    ),
                    if (target.isNotEmpty)
                      TextField(
                        controller: guestPortController,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => invalidateProbe(),
                        decoration: InputDecoration(
                          hintText: context.t('Guest SSH port'),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () {
                  // Remove the stale known_hosts entry, e.g.
                  // when a new guest reuses the SSH port of a
                  // deleted VM.
                  unawaitedLogged(
                    backend.forgetSshHostKey(sshPort),
                    AppLog.vmLifecycle,
                    'forget ssh key :$sshPort',
                  );
                },
                child: Text(context.t('Forget host key')),
              ),
              TextButton(
                onPressed: () {
                  final user = usernameController.text;
                  final host = target.isEmpty ? 'localhost' : target;
                  final port = target.isEmpty
                      ? sshPort
                      : guestPortController.text;
                  final cmd =
                      'ssh -p $port ${user.isEmpty ? host : '$user@$host'}';
                  unawaited(
                    copyTextToClipboard(
                      context,
                      cmd,
                      message: context.t('Command copied'),
                    ),
                  );
                },
                child: Text(context.t('Copy command')),
              ),
              TextButton(
                onPressed: () {
                  final messenger = ScaffoldMessenger.of(context);
                  final okMsg = context.t('SSH config entry written');
                  final failPrefix = context.t('ssh-config failed');
                  // `quickemu ssh-config` writes a Host stanza into
                  // ~/.ssh/config — non-interactive, structured output.
                  unawaitedLogged(
                    backend
                        .sshConfig(confPath)
                        .then(
                          (r) => messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                r.exitCode == 0
                                    ? okMsg
                                    : '$failPrefix: '
                                          '${'${r.stderr}${r.stdout}'.trim()}',
                              ),
                            ),
                          ),
                        ),
                    AppLog.vmLifecycle,
                    'ssh-config $confPath',
                  );
                },
                child: Text(context.t('Save to SSH config')),
              ),
              TextButton(
                onPressed: () {
                  // Interactive SFTP needs a real TTY — run the backend's
                  // `sftp` verb inside the terminal emulator.
                  unawaitedLogged(
                    backend.launchVmToolInTerminal(
                      terminalEmulator,
                      'sftp',
                      confPath,
                    ),
                    AppLog.vmLifecycle,
                    'sftp $vm',
                  );
                  Navigator.pop(context, false);
                },
                child: Text(context.t('Open SFTP')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(context.t('Cancel')),
              ),
              TextButton(
                // Disabled while a probe is in flight — duplicate Tests
                // can't pile up (QG-003).
                onPressed: probing
                    ? null
                    : () async {
                        // GUEST-06 "test credential" — same resolution
                        // Connect uses: a freshly-typed password is
                        // stored first so the probe exercises exactly
                        // what would be offered.
                        final gen = ++probeGeneration;
                        setDialogState(() {
                          probing = true;
                          probeResult = null;
                        });
                        ProcResult r;
                        try {
                          final askpass = await resolveAskpass();
                          final isGuest = target.isNotEmpty;
                          r = await backend.probeSsh(
                            user: usernameController.text,
                            sshPort: isGuest
                                ? guestPortController.text
                                : sshPort,
                            host: isGuest ? target : null,
                            identityFile: identityController.text.trim().isEmpty
                                ? null
                                : identityController.text.trim(),
                            askpassScript: askpass,
                          );
                        } catch (_) {
                          // A throwing probe reports as refused — never
                          // as an unhandled async error.
                          if (!context.mounted || gen != probeGeneration) {
                            return;
                          }
                          setDialogState(() {
                            probing = false;
                            probeOk = false;
                            probeResult = context.t(
                              'Unreachable or credentials refused'
                              ' (exit {0})',
                              args: ['?'],
                            );
                          });
                          return;
                        }
                        // Closed or superseded by an edit mid-probe: the
                        // verdict describes inputs that no longer exist —
                        // drop it (QG-003).
                        if (!context.mounted || gen != probeGeneration) {
                          return;
                        }
                        setDialogState(() {
                          probing = false;
                          probeOk = r.exitCode == 0;
                          probeResult = probeOk
                              ? context.t('Connection and credentials accepted')
                              : context.t(
                                  'Unreachable or credentials refused'
                                  ' (exit {0})',
                                  args: ['${r.exitCode}'],
                                );
                        });
                      },
                child: Text(context.t('Test')),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(context.t('Connect')),
              ),
            ],
          );
        },
      ),
    ),
  );
  if (result != true) return;
  try {
    await prefs.set('sshUser_$vm', usernameController.text);
    await prefs.set('sshTarget_$vm', target);
    await prefs.set('sshIdentity_$vm', identityController.text.trim());
    if (hadStoredPassword && !storedPassword) {
      await secretStore.clearEntry(SecretStore.sshAttrs(vm));
    }
  } catch (_) {
    // Prefs/keyring write failure — the connect still proceeds with
    // the values the user just confirmed.
  }
  String? askpass;
  try {
    askpass = await resolveAskpass();
  } catch (_) {
    askpass = null; // keyring/script failure — connect without password.
  }
  final isGuest = target.isNotEmpty;
  unawaitedLogged(
    backend.connectSsh(
      terminalEmulator: terminalEmulator,
      user: usernameController.text,
      sshPort: isGuest ? guestPortController.text : sshPort,
      host: isGuest ? target : null,
      identityFile: identityController.text.trim().isEmpty
          ? null
          : identityController.text.trim(),
      askpassScript: askpass,
    ),
    AppLog.vmLifecycle,
    'ssh ${isGuest ? target : 'localhost'}:',
  );
}
