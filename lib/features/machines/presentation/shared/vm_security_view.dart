import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:path/path.dart' as p;

import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';
import 'package:quickgui/features/machines/domain/x509_expiry.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';

/// SEC-01/SEC-02: dedicated security surface — effective Secure Boot and
/// TPM state, the host prerequisites they depend on (EFI firmware,
/// swtpm) and the Windows 11 readiness combination. The editable
/// toggles themselves live in the "Boot & firmware" settings section;
/// this panel is the status/validation view that section alone cannot
/// express (requested vs effective, host tool availability).
class VmSecurityView extends ConsumerWidget {
  const VmSecurityView({
    required this.vmName,
    required this.confPath,
    this.onEdit,
    this.certProbe = _defaultCertProbe,
    super.key,
  });

  final String vmName;
  final String confPath;

  /// Opens the boot&firmware settings section where the toggles live.
  final VoidCallback? onEdit;

  /// SEC-03: returns the raw `openssl x509 -enddate -noout` output for
  /// a cert path, or null when unreadable — injectable for tests.
  final Future<String?> Function(String certPath) certProbe;

  static Future<String?> _defaultCertProbe(String certPath) async {
    final r = await runHost('openssl', [
      'x509',
      '-enddate',
      '-noout',
      '-in',
      certPath,
    ]);
    return r.exitCode == 0 ? r.stdout as String : null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conf = ref.read(vmConfigStoreProvider).readKeys(confPath, const [
      'secureboot',
      'tpm',
      'boot',
      'guest_os',
      'disk_img',
      'disk_encrypt',
      'spice_tls',
      'access',
      'spice_port',
      'display',
    ]);
    final sb = (conf['secureboot'] ?? '').toLowerCase() == 'on';
    final tpm = (conf['tpm'] ?? '').toLowerCase() == 'on';
    final efi = (conf['boot'] ?? '').toLowerCase() == 'efi';
    // STO-05: a <disk>.key sidecar proves the qcow2 is LUKS-encrypted;
    // the flag alone only promises encryption at *create* time.
    final diskImg = conf['disk_img'] ?? '';
    final diskPath = p.isAbsolute(diskImg)
        ? diskImg
        : p.join(p.dirname(confPath), diskImg);
    final keyPath = '$diskPath.key';
    final luks = diskImg.isNotEmpty && File(keyPath).existsSync();
    final wantLuks = (conf['disk_encrypt'] ?? '').toLowerCase() == 'luks';
    // SEC-03: TLS only applies to the TCP SPICE endpoint — the local
    // unix socket needs no encryption, so the tile distinguishes
    // "ignored on local" from "active" and from "not yet generated".
    final wantTls = (conf['spice_tls'] ?? '').toLowerCase() == 'on';
    final access = (conf['access'] ?? '').toLowerCase();
    final tcpAccess = access.isNotEmpty && access != 'local';
    final tlsDir = p.join(p.dirname(confPath), 'tls');
    final tlsCert = p.join(tlsDir, 'server-cert.pem');
    final hasTls = wantTls && File(tlsCert).existsSync();
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(context.t('Security — {0}', args: [vmName])),
      content: SizedBox(
        width: 460,
        // Scrollable so the growing status list cannot overflow on
        // small windows — SEC-03's TLS tile tipped a 600px surface
        // into a RenderFlex overflow.
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _statusTile(
                context,
                icon: sb ? Icons.verified_user : Icons.gpp_maybe,
                ok: !sb || efi,
                title: 'Secure Boot',
                subtitle: sb
                    ? (efi
                          ? context.t('Enabled — signed boot chain enforced.')
                          : context.t(
                              'Enabled but boot is not EFI — Secure Boot '
                              'requires UEFI firmware.',
                            ))
                    : context.t('Disabled — the guest boots unsigned.'),
              ),
              FutureBuilder<bool>(
                future: ref.read(hostProbeProvider).hasTool('swtpm'),
                builder: (context, snap) {
                  final swtpm = snap.data ?? false;
                  return _statusTile(
                    context,
                    icon: tpm ? Icons.enhanced_encryption : Icons.no_encryption,
                    ok:
                        !tpm ||
                        (snap.connectionState != ConnectionState.done || swtpm),
                    title: 'TPM 2.0 (swtpm)',
                    subtitle: tpm
                        ? (swtpm
                              ? context.t(
                                  'Enabled — virtual TPM persists per VM.',
                                )
                              : snap.connectionState == ConnectionState.done
                              ? context.t(
                                  'Enabled but swtpm is missing on the '
                                  'host — install the swtpm package.',
                                )
                              : context.t('Checking host swtpm…'))
                        : context.t('Disabled — no virtual TPM.'),
                  );
                },
              ),
              const Divider(height: 24),
              _statusTile(
                context,
                icon: luks ? Icons.lock : Icons.lock_open,
                ok: luks || !wantLuks,
                title: context.t('Disk encryption'),
                subtitle: luks
                    ? context.t(
                        'LUKS encrypted — key file {0} (losing it loses '
                        'the disk).',
                        args: [keyPath],
                      )
                    : wantLuks
                    ? context.t(
                        'Configured for LUKS — applies when the disk '
                        'image is created; it is not encrypted yet.',
                      )
                    : context.t(
                        'Not encrypted — the disk reads as plain qcow2.',
                      ),
              ),
              if (luks)
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 4,
                    children: [
                      // STO-05 recovery path: the keyring keeps a copy of
                      // the passphrase so a deleted .key doesn't brick
                      // the disk. The file is still the boot-time source.
                      TextButton.icon(
                        icon: const Icon(Icons.backup, size: 18),
                        label: Text(context.t('Back up key to keyring')),
                        onPressed: () => _backupKey(context, keyPath),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.key, size: 18),
                        label: Text(context.t('Rotate disk key')),
                        onPressed: () => _rotateKey(context, ref),
                      ),
                    ],
                  ),
                ),
              if (!luks && wantLuks)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text(context.t('Restore key from keyring')),
                    onPressed: () => _restoreKey(context, keyPath),
                  ),
                ),
              const Divider(height: 24),
              _spiceTlsTile(
                context,
                wantTls,
                tcpAccess,
                hasTls,
                tlsDir,
                tlsCert,
              ),
              if (hasTls && tcpAccess)
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.copy, size: 18),
                        label: Text(context.t('Copy connect command')),
                        onPressed: () {
                          final host = access == 'remote' ? '<host>' : access;
                          final port = (conf['spice_port'] ?? '').isEmpty
                              ? '<port>'
                              : conf['spice_port']!;
                          Clipboard.setData(
                            ClipboardData(
                              text:
                                  'spicy --host $host --port $port '
                                  '--spice-ca-file ${p.join(tlsDir, 'ca-cert.pem')}',
                            ),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                context.t('Connect command copied'),
                              ),
                            ),
                          );
                        },
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(context.t('Regenerate certificates')),
                        onPressed: () => _regenerateTls(context, tlsDir),
                      ),
                    ],
                  ),
                ),
              _statusTile(
                context,
                icon: (sb && tpm) ? Icons.check_circle : Icons.info_outline,
                ok: sb && tpm,
                title: context.t('Windows 11 readiness'),
                subtitle: (sb && tpm)
                    ? context.t('Secure Boot + TPM 2.0 satisfied.')
                    : context.t(
                        'Windows 11 guests need both Secure Boot and '
                        'TPM 2.0 enabled.',
                      ),
              ),
              const SizedBox(height: 8),
              Text(
                context.t(
                  'Changes apply on the next boot; TPM state lives in the '
                  'VM directory and resetting it breaks encrypted guest '
                  'data.',
                ),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (onEdit != null)
          FilledButton.tonal(
            onPressed: () {
              Navigator.pop(context);
              onEdit!();
            },
            child: Text(context.t('Open firmware settings')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.t('Close')),
        ),
      ],
    );
  }

  /// STO-05 hardening: rotates the LUKS passphrase — `--luks-rekey`
  /// converts the image under a fresh random key and swaps key+image.
  /// Requires the VM stopped; the disk is fully rewritten so the user
  /// confirms first.
  Future<void> _rotateKey(BuildContext context, WidgetRef ref) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Rotate disk key')),
        content: Text(
          context.t(
            'A new passphrase will be generated and the disk fully '
            're-encrypted. The VM must be stopped and this can take a '
            'while for large disks. Continue?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Rotate')),
          ),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    final r = await runVmActionOrLegacy(
      ref.read(trackedBackendProvider),
      'luks-rekey',
      ['--vm', confPath, '--luks-rekey'],
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r.exitCode == 0
              ? context.t('Disk key rotated.')
              : '${r.stderr}${r.stdout}'.trim(),
        ),
      ),
    );
  }

  /// STO-05 key-store SO: copies the LUKS passphrase into the session
  /// keyring (Secret Service). It's a *backup* — the .key file stays
  /// the boot-time source, and rotating the key refreshes this copy
  /// only when the user backs up again.
  Future<void> _backupKey(BuildContext context, String keyPath) async {
    final store = SecretStore();
    final messenger = ScaffoldMessenger.of(context);
    if (!await store.available()) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(context.t('System keyring unavailable'))),
      );
      return;
    }
    final key = await File(keyPath).readAsString();
    final ok = await store.storeEntry(
      'Quickgui LUKS key for $vmName',
      SecretStore.luksAttrs(confPath),
      key.trim(),
    );
    if (!context.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? context.t(
                  'Key backed up to the system keyring — repeat after '
                  'each rotation',
                )
              : context.t('Keyring backup failed'),
        ),
      ),
    );
  }

  /// STO-05 recovery path: writes the keyring copy back to
  /// `<disk>.key` (0600) when the file was lost — the passphrase is
  /// what it was at backup time.
  Future<void> _restoreKey(BuildContext context, String keyPath) async {
    final store = SecretStore();
    final messenger = ScaffoldMessenger.of(context);
    final key = await store.lookupEntry(SecretStore.luksAttrs(confPath));
    if (!context.mounted) return;
    if (key == null || key.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(context.t('No keyring backup found for this disk')),
        ),
      );
      return;
    }
    await File(keyPath).writeAsString('$key\n');
    await runHost('chmod', ['600', keyPath]);
    if (!context.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(context.t('Key restored to {0}', args: [keyPath])),
      ),
    );
  }

  /// SEC-03 renew/revoke: for a private per-VM CA, deleting the
  /// tls dir is both — the old material can no longer verify
  /// anything and the launcher signs a fresh pair on the next
  /// start. Destructive, so it confirms first; the VM should be
  /// stopped.
  Future<void> _regenerateTls(BuildContext context, String tlsDir) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Regenerate SPICE certificates')),
        content: Text(
          context.t(
            'The current CA and server cert under {0} will be deleted '
            'and re-created on the next start. Clients must trust the '
            'new CA file to connect again. The VM should be stopped. '
            'Continue?',
            args: [tlsDir],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Regenerate')),
          ),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    try {
      Directory(tlsDir).deleteSync(recursive: true);
    } on FileSystemException {
      // Missing/partial dir is fine — nothing to revoke.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.t(
            'Certificates deleted — they will be re-created on the next start',
          ),
        ),
      ),
    );
    Navigator.pop(context);
  }

  /// SEC-03 cert status: off → local-only → pending generation →
  /// active with expiry from `openssl x509 -enddate`. A readable but
  /// expired cert flips the tile red and explains the rotate path.
  Widget _spiceTlsTile(
    BuildContext context,
    bool wantTls,
    bool tcpAccess,
    bool hasTls,
    String tlsDir,
    String tlsCert,
  ) {
    if (!wantTls) {
      return _statusTile(
        context,
        icon: Icons.lock_open,
        ok: true,
        title: 'SPICE TLS',
        subtitle: context.t(
          'Disabled — remote SPICE endpoints serve cleartext channels.',
        ),
      );
    }
    if (!tcpAccess) {
      return _statusTile(
        context,
        icon: Icons.lock_outline,
        ok: true,
        title: 'SPICE TLS',
        subtitle: context.t(
          'Configured — ignored while access is the local unix socket.',
        ),
      );
    }
    if (!hasTls) {
      return _statusTile(
        context,
        icon: Icons.lock_clock,
        ok: true,
        title: 'SPICE TLS',
        subtitle: context.t(
          'Configured — the per-VM CA and server cert are generated '
          'under {0} on first start.',
          args: [tlsDir],
        ),
      );
    }
    return FutureBuilder<String?>(
      future: certProbe(tlsCert),
      builder: (context, snap) {
        var ok = true;
        final String subtitle;
        if (snap.connectionState != ConnectionState.done) {
          subtitle = context.t('Enabled — checking certificate validity…');
        } else {
          final raw = snap.data;
          final expiry = raw == null ? null : parseX509NotAfter(raw);
          if (expiry == null) {
            ok = false;
            subtitle = context.t(
              'Enabled — cert in {0}, but its validity is unreadable.',
              args: [tlsDir],
            );
          } else if (expiry.isBefore(DateTime.now().toUtc())) {
            ok = false;
            subtitle = context.t(
              'Enabled but the server cert expired on {0} — delete '
              '{1} to regenerate it on the next start.',
              args: [_fmtDate(expiry), tlsDir],
            );
          } else {
            subtitle = context.t(
              'Enabled — every channel is TLS and the server cert is '
              'valid until {0}.',
              args: [_fmtDate(expiry)],
            );
          }
        }
        return _statusTile(
          context,
          icon: ok ? Icons.lock : Icons.lock_reset,
          ok: ok,
          title: 'SPICE TLS',
          subtitle: subtitle,
        );
      },
    );
  }

  static String _fmtDate(DateTime d) => d.toIso8601String().substring(0, 10);

  Widget _statusTile(
    BuildContext context, {
    required IconData icon,
    required bool ok,
    required String title,
    required String subtitle,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: ok ? cs.primary : cs.error),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
