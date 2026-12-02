import 'dart:io';

import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/process/system_process_runner.dart';
import 'package:quickgui/infrastructure/secrets/file_secret_store.dart';

/// Which backend actually holds secrets — drives honest UI labels
/// ("system keyring" vs "encrypted file on this device").
enum SecretBackend { keyring, file, none }

/// GUEST-06: thin wrapper over `secret-tool` (libsecret Secret
/// Service) so credentials live in the session keyring (GNOME Keyring
/// / KWallet) instead of profile files. When no keyring answers — a
/// headless session or a Flatpak without the portal — every operation
/// falls back to [FileSecretStore]'s openssl-sealed local vault, so
/// secrets still never land in plaintext. Methods are best-effort: a
/// missing tool or locked keyring degrades to null / no-op rather
/// than failing the run.
class SecretStore {
  SecretStore({
    this.runner = runHost,
    Future<Process> Function(String, List<String>)? spawner,
    FileSecretStore? fallback,
    String? vaultDir,
    String? home,
  }) : spawner = spawner ?? SystemProcessRunner().start,
       fallback =
           fallback ??
           FileSecretStore(runner: runner, vaultDir: vaultDir, home: home);

  /// Injectable for tests — signature matches [runHost].
  final Future<ProcessResult> Function(
    String exe,
    List<String> args, {
    String? workingDirectory,
  })
  runner;

  /// Injectable spawn for the stdin-piped `store` path — Flatpak
  /// forwards the sandboxed process's stdin to the host command, so
  /// piping the secret works across the boundary without argv or
  /// env leaks.
  final Future<Process> Function(String exe, List<String> args) spawner;

  /// Encrypted-file fallback used when no Secret Service answers.
  final FileSecretStore fallback;

  static const _attrs = ['service', 'quickgui-automation'];

  Future<bool> _keyringUp() async {
    try {
      return (await runner('which', ['secret-tool'])).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  /// True when either the keyring or the encrypted-file fallback can
  /// hold secrets.
  Future<bool> available() async =>
      await _keyringUp() || await fallback.available();

  /// Which backend will serve the next operation — keyring first,
  /// encrypted file when the keyring is absent, none when neither can.
  Future<SecretBackend> backend() async {
    if (await _keyringUp()) return SecretBackend.keyring;
    if (await fallback.available()) return SecretBackend.file;
    return SecretBackend.none;
  }

  /// Stores [secret] under the automation profile's slug.
  Future<bool> store(String profileSlug, String secret) => storeEntry(
    'Quickgui automation password for $profileSlug',
    [..._attrs, 'profile', profileSlug],
    secret,
  );

  /// Looks up the stored secret for [profileSlug], or null when absent.
  Future<String?> lookup(String profileSlug) =>
      lookupEntry([..._attrs, 'profile', profileSlug]);

  /// Deletes the stored secret — called when a run seals so the
  /// keyring doesn't accumulate entries for one-off installs.
  Future<void> clear(String profileSlug) =>
      clearEntry([..._attrs, 'profile', profileSlug]);

  /// Generic entry store: the secret goes through stdin — `secret-tool
  /// store` never takes it on argv, and this keeps it out of `ps` and
  /// the flatpak-spawn command line. [attrs] stay non-sensitive
  /// metadata — [label] is what the keyring UI shows the user.
  Future<bool> storeEntry(
    String label,
    List<String> attrs,
    String secret,
  ) async {
    if (await _keyringUp()) {
      try {
        final proc = await spawner('secret-tool', [
          'store',
          '--label=$label',
          ...attrs,
        ]);
        proc.stdin.write(secret);
        await proc.stdin.close();
        if (await proc.exitCode == 0) return true;
      } on ProcessException {
        // Fall through to the encrypted-file vault.
      } on SocketException {
        // Broken pipe — the child died before reading stdin; the
        // vault fallback still applies.
      }
    }
    return await fallback.storeEntry(label, attrs, secret);
  }

  /// Generic entry lookup — keyring first, vault second; null when
  /// absent or the backend is locked/missing.
  Future<String?> lookupEntry(List<String> attrs) async {
    if (await _keyringUp()) {
      try {
        final r = await runner('secret-tool', ['lookup', ...attrs]);
        if (r.exitCode == 0) {
          // secret-tool prints the stored bytes verbatim — no
          // trailing newline is added, so trimming here would eat
          // intentional edge whitespace that the vault fallback
          // preserves.
          final out = '${r.stdout}';
          if (out.isNotEmpty) return out;
        }
      } on ProcessException {
        // Fall through to the vault.
      }
    }
    return await fallback.lookupEntry(attrs);
  }

  /// Generic entry delete — clears both backends so a secret written
  /// before the keyring went away can't resurface later. Best-effort,
  /// a locked keyring must not fail the caller.
  Future<void> clearEntry(List<String> attrs) async {
    try {
      await runner('secret-tool', ['clear', ...attrs]);
    } on ProcessException {
      // Best-effort cleanup — a locked keyring must not fail the run.
    }
    await fallback.clearEntry(attrs);
  }

  /// Per-VM SSH credential attrs (GUEST-06) — `quickgui-ssh` service
  /// keyed by VM name; used by the SSH connect dialog for the optional
  /// keyring password and the generated askpass helper.
  static List<String> sshAttrs(String vm) => [
    'service',
    'quickgui-ssh',
    'vm',
    vm,
  ];

  /// Per-VM LUKS key backup attrs (STO-05) — `quickgui-luks` keyed by
  /// conf path so a pool-moved VM keeps its own backup slot.
  static List<String> luksAttrs(String confPath) => [
    'service',
    'quickgui-luks',
    'disk',
    confPath,
  ];

  /// Guest-tool env secrets (API keys) — `quickgui-cli` keyed by the
  /// environment variable name the profile declares in provision.env.
  /// The GUI stores by var name so any declared var resolves without
  /// hard-coding a tool list.
  static List<String> cliVarAttrs(String envVar) => [
    'service',
    'quickgui-cli',
    'var',
    envVar,
  ];

  /// Shell script for `SSH_ASKPASS` that reads the per-VM password
  /// from the keyring — the file carries no secret material, so it can
  /// live in the VM dir without leaking anything to disk or argv.
  /// Args are single-quoted: VM names come from filenames and must not
  /// inject shell syntax into the generated script.
  static String sshAskpassScript(String vm) {
    final quoted = [
      for (final a in sshAttrs(vm)) "'${a.replaceAll("'", r"'\''")}'",
    ].join(' ');
    return '#!/bin/sh\nexec secret-tool lookup $quoted\n';
  }

  /// Backend-aware variant of [sshAskpassScript]: the keyring helper
  /// exec's `secret-tool lookup`; on a keyring-less host it decrypts
  /// the vault blob via openssl instead. Either way the generated
  /// file carries no secret material.
  Future<String> sshAskpassScriptFor(String vm) async =>
      await backend() == SecretBackend.file
      ? '#!/bin/sh\n${fallback.askpassCommand(sshAttrs(vm))}\n'
      : sshAskpassScript(vm);
}
