import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';

/// Stores the remote `quickemu-api` bearer token encrypted at rest
/// (QGUI-SEC-01).
///
/// SharedPreferences serializes to a plain JSON file — a raw token
/// there is recoverable by anything that reads the profile dir. The
/// token is sealed with AES-256-GCM under a key stretched with
/// SHA-256 from the host's `machine-id` plus an app salt: the file
/// alone no longer reveals the token to a copied-profile attacker
/// (same model as a local keyring when none is available). When no
/// machine-id is readable the store degrades to plaintext — identical
/// exposure to the pre-existing behavior, never a regression.
///
/// Wire format in the pref: `v1.<base64(nonce|ciphertext|mac)>`.
/// Values without the prefix are legacy plaintext: they read back
/// verbatim and are re-sealed on the next [write].
class ApiTokenStore {
  ApiTokenStore(this._prefs, {String? Function()? machineId})
    : _machineId = machineId ?? _readMachineId;

  final PreferencesRepository _prefs;
  final String? Function() _machineId;

  static const _prefix = 'v1.';
  static const _salt = 'quickgui/remote-api-token/v1';
  static final _aead = AesGcm.with256bits();

  /// Reads the token, migrating a legacy plaintext value to sealed
  /// form on the spot (best effort — a failed re-seal still returns
  /// the correct token). Null when unset or unrecoverable.
  Future<String?> read() async {
    final raw = await _prefs.get(prefQuickemuApiToken);
    if (raw is! String || raw.isEmpty) return null;
    if (!raw.startsWith(_prefix)) {
      write(raw);
      return raw;
    }
    final key = await _key();
    if (key == null) return null;
    try {
      final box = SecretBox.fromConcatenation(
        base64.decode(raw.substring(_prefix.length)),
        nonceLength: _aead.nonceLength,
        macLength: _aead.macAlgorithm.macLength,
      );
      return utf8.decode(await _aead.decrypt(box, secretKey: key));
    } on SecretBoxAuthenticationError {
      // Wrong machine-id (moved profile) or tampered blob — the user
      // re-enters the token rather than seeing garbage.
      return null;
    } on FormatException {
      return null;
    } on ArgumentError {
      // Truncated/corrupt blob — too short to even hold nonce+MAC.
      return null;
    }
  }

  /// Seals (or clears) the stored token. Empty clears the pref — an
  /// empty ciphertext would still read as '' but leaves dead weight.
  Future<void> write(String token) async {
    token = token.trim();
    if (token.isEmpty) {
      await _prefs.remove(prefQuickemuApiToken);
      return;
    }
    final key = await _key();
    if (key == null) {
      await _prefs.set(prefQuickemuApiToken, token);
      return;
    }
    final box = await _aead.encrypt(utf8.encode(token), secretKey: key);
    await _prefs.set(
      prefQuickemuApiToken,
      '$_prefix${base64.encode(box.concatenation())}',
    );
  }

  Future<SecretKey?> _key() async {
    final id = _machineId();
    if (id == null || id.isEmpty) return null;
    final hash = await Sha256().hash(utf8.encode('$_salt\x00$id'));
    return SecretKey(hash.bytes);
  }

  /// Stable host identity for the sealing key: systemd/dbus
  /// machine-id. Null when neither file is readable (non-systemd
  /// hosts, macOS) — the store then degrades to plaintext.
  static String? _readMachineId() {
    for (final p in const ['/etc/machine-id', '/var/lib/dbus/machine-id']) {
      try {
        final id = File(p).readAsStringSync().trim();
        if (id.isNotEmpty) return id;
      } on FileSystemException {
        // unreadable/absent — try the next location
      }
    }
    return null;
  }
}
