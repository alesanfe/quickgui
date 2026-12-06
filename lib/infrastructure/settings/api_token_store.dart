import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';

/// Stores the remote `quickemu-api` bearer token in the system secret
/// store (QGUI-SEC-01).
///
/// The token goes through [SecretStore] — GNOME Keyring / KWallet via
/// `secret-tool`, or the openssl-sealed vault when no Secret Service
/// answers — so it never sits in the SharedPreferences JSON file.
///
/// The pref key is kept only as a migration source for values written
/// by older builds: plaintext (pre-keyring builds) or a `v1.`
/// machine-id-sealed blob (intermediate builds). [read] moves a
/// recovered legacy value into the secret store and scrubs the pref;
/// unrecoverable blobs are dropped so the user re-enters the token.
class ApiTokenStore {
  ApiTokenStore(
    this._prefs, {
    SecretStore? secrets,
    String? Function()? machineId,
  }) : _secrets = secrets ?? SecretStore(),
       _machineId = machineId ?? _readMachineId;

  final PreferencesRepository _prefs;
  final SecretStore _secrets;
  final String? Function() _machineId;

  /// Keyring/vault coordinates for the remote-API token — sibling of
  /// the automation/ssh/luks/cli service slots in [SecretStore].
  static const _entryAttrs = ['service', 'quickgui-api', 'kind', 'token'];
  static const _label = 'Quickgui remote API bearer token';

  // Legacy `v1.` sealing — only reachable for blobs written by the
  // short-lived machine-id build; the decoder exists solely to migrate
  // them into the real store.
  static const _prefix = 'v1.';
  static const _salt = 'quickgui/remote-api-token/v1';
  static final _aead = AesGcm.with256bits();

  /// The configured token, or null. Migrates a legacy pref value into
  /// the secret store on the spot.
  Future<String?> read() async {
    final stored = await _secrets.lookupEntry(_entryAttrs);
    if (stored != null) {
      // Scrub a stray legacy copy — after this the secret exists only
      // in the keyring/vault.
      if (await _prefs.get(prefQuickemuApiToken) != null) {
        await _prefs.remove(prefQuickemuApiToken);
      }
      return stored;
    }
    final raw = await _prefs.get(prefQuickemuApiToken);
    if (raw is! String || raw.isEmpty) return null;
    final token = raw.startsWith(_prefix) ? await _unseal(raw) : raw;
    if (token == null) {
      await _prefs.remove(prefQuickemuApiToken);
      return null;
    }
    await write(token);
    return token;
  }

  /// Stores (or clears, when empty) the token. When no secret backend
  /// is available at all — no keyring, no openssl — the legacy pref is
  /// kept as a last resort rather than silently dropping the token the
  /// user just typed.
  Future<void> write(String token) async {
    token = token.trim();
    await _prefs.remove(prefQuickemuApiToken);
    if (token.isEmpty) {
      await _secrets.clearEntry(_entryAttrs);
      return;
    }
    if (!await _secrets.storeEntry(_label, _entryAttrs, token)) {
      await _prefs.set(prefQuickemuApiToken, token);
    }
  }

  /// Decodes a legacy `v1.` blob under the machine-id key. Null when
  /// the host has no machine-id or the blob does not authenticate.
  Future<String?> _unseal(String raw) async {
    final id = _machineId();
    if (id == null || id.isEmpty) return null;
    try {
      final hash = await Sha256().hash(utf8.encode('$_salt\x00$id'));
      final bytes = base64.decode(raw.substring(_prefix.length));
      // Truncated/corrupt blob — too short to even hold nonce+MAC
      // (fromConcatenation would throw ArgumentError, an Error).
      if (bytes.length < _aead.nonceLength + _aead.macAlgorithm.macLength) {
        return null;
      }
      final box = SecretBox.fromConcatenation(
        bytes,
        nonceLength: _aead.nonceLength,
        macLength: _aead.macAlgorithm.macLength,
      );
      return utf8.decode(
        await _aead.decrypt(box, secretKey: SecretKey(hash.bytes)),
      );
    } on SecretBoxAuthenticationError {
      return null;
    } on Exception {
      // Bad base64, truncated blob, wrong length — any decode failure
      // means the legacy value is unrecoverable.
      return null;
    }
  }

  /// Stable host identity for the legacy seal key. Null when neither
  /// file is readable — the pref blob is then unrecoverable by design
  /// (the machine moved) and the user re-enters the token.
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
