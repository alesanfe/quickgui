import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/infrastructure/app_paths.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/process/system_process_runner.dart';

/// GUEST-06: encrypted-file fallback for hosts without a Secret Service
/// keyring (headless sessions, Flatpaks without the portal, minimal
/// WMs). Secrets are sealed by `openssl enc -aes-256-cbc -pbkdf2` into
/// per-entry blobs under `vaultDir` (`$XDG_DATA_HOME/quickgui/secrets`
/// by default), keyed by a random 256-bit key stored next to them with
/// mode 0600.
///
/// Honest scope: the key lives beside the data, so this protects
/// against plaintext harvesting (config backups, casual inspection,
/// `ps`/argv leaks) but not an attacker who already reads the user's
/// home dir. The OS keyring stays the preferred backend whenever it
/// answers — see `SecretStore`'s fallback wiring.
class FileSecretStore {
  FileSecretStore({
    this.runner = runHost,
    Future<Process> Function(String, List<String>)? spawner,
    String? vaultDir,
    String? home,
  }) : spawner = spawner ?? SystemProcessRunner().start,
       _vaultDir = vaultDir ?? p.join(appDataDir(home: home), 'secrets');

  final Future<ProcessResult> Function(
    String exe,
    List<String> args, {
    String? workingDirectory,
  })
  runner;
  final Future<Process> Function(String exe, List<String> args) spawner;
  final String _vaultDir;

  File get _keyFile => File(p.join(_vaultDir, 'vault.key'));

  /// Serializes first-time key creation: two concurrent stores on a
  /// fresh vault must not each generate a different vault.key — the
  /// loser's blobs would be sealed under a key that no longer exists.
  Future<void>? _keyInit;

  String _blobPath(List<String> attrs) => p.join(
    _vaultDir,
    '${sha256.convert(utf8.encode(attrs.join('\x00')))}.enc',
  );

  /// openssl present + vault dir writable (created on demand).
  Future<bool> available() async {
    try {
      if ((await runner('which', ['openssl'])).exitCode != 0) return false;
      await Directory(_vaultDir).create(recursive: true);
      return true;
    } on FileSystemException {
      return false;
    } on ProcessException {
      return false;
    }
  }

  Future<void> _ensureKey() {
    if (_keyFile.existsSync()) return Future<void>.value();
    return _keyInit ??= _createKey().whenComplete(() => _keyInit = null);
  }

  Future<void> _createKey() async {
    // Re-check inside the lock: a concurrent caller may have won the
    // race while this one was queued — adopt its key, never rotate.
    if (_keyFile.existsSync()) return;
    final key = _keyFile;
    final bytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
    await key.writeAsString(
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
    );
    await runner('chmod', ['600', key.path]);
    await runner('chmod', ['700', _vaultDir]);
  }

  Future<bool> storeEntry(
    String label,
    List<String> attrs,
    String secret,
  ) async {
    try {
      if (!await available()) return false;
      await _ensureKey();
      final proc = await spawner('openssl', [
        'enc',
        '-aes-256-cbc',
        '-pbkdf2',
        '-salt',
        '-out',
        _blobPath(attrs),
        '-pass',
        'file:${_keyFile.path}',
      ]);
      proc.stdin.write(secret);
      await proc.stdin.close();
      return await proc.exitCode == 0;
    } on FileSystemException {
      return false;
    } on ProcessException {
      return false;
    } on SocketException {
      // Broken pipe — the child died before reading stdin.
      return false;
    }
  }

  Future<String?> lookupEntry(List<String> attrs) async {
    try {
      final blob = _blobPath(attrs);
      if (!File(blob).existsSync() || !_keyFile.existsSync()) return null;
      final r = await runner('openssl', [
        'enc',
        '-d',
        '-aes-256-cbc',
        '-pbkdf2',
        '-in',
        blob,
        '-pass',
        'file:${_keyFile.path}',
      ]);
      if (r.exitCode != 0) return null;
      final out = '${r.stdout}';
      return out.isEmpty ? null : out;
    } on ProcessException {
      return null;
    }
  }

  Future<void> clearEntry(List<String> attrs) async {
    try {
      final f = File(_blobPath(attrs));
      if (f.existsSync()) await f.delete();
    } on FileSystemException {
      // Best-effort — mirrors the keyring store's delete semantics.
    }
  }

  /// Shell snippet that decrypts the blob for [attrs] — used to build
  /// `SSH_ASKPASS` helpers when the keyring backend is absent. Every
  /// path is single-quoted; no secret material lands in the script.
  String askpassCommand(List<String> attrs) {
    String q(String s) => "'${s.replaceAll("'", r"'\''")}'";
    return 'exec openssl enc -d -aes-256-cbc -pbkdf2 '
        '-in ${q(_blobPath(attrs))} -pass file:${q(_keyFile.path)}';
  }
}
