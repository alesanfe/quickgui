import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Minimal minisign-compatible detached-signature verification.
///
/// Format (jedisct1/minisign):
///   pubkey file — comment line(s), then a base64 line holding
///                 "Ed" | keynum(8B, LE) | ed25519-pk(32B)
///   .minisig   — comment line, then a base64 line holding
///                 "ED" | keynum(8B, LE) | sig(64B)   (prehashed)
///   signature  — Ed25519 over BLAKE2b-512(message)
///
/// The trusted comment/global signature that follow are advisory and
/// not checked; the primary signature is what authenticates the file.
class MinisignKey {
  MinisignKey(this.keynum, this.publicKey);
  final Uint8List keynum;
  final List<int> publicKey;
}

/// Parses a `.pub` file's key blob. Returns null on malformed input.
MinisignKey? parseMinisignPubkey(String pubFileText) {
  for (final line in pubFileText.split('\n')) {
    final t = line.trim();
    if (t.isEmpty || t.startsWith('untrusted comment:')) continue;
    List<int> raw;
    try {
      raw = base64Decode(t);
    } catch (_) {
      continue;
    }
    if (raw.length >= 42 && raw[0] == 0x45 && raw[1] == 0x64) {
      return MinisignKey(
        Uint8List.fromList(raw.sublist(2, 10)),
        raw.sublist(10, 42),
      );
    }
  }
  return null;
}

/// The release signing public key shipped with the app — artifacts
/// signed by the matching private key (GitHub secret
/// `QUICKGUI_MINISIGN_KEY`, used by release.yml) verify here.
const releaseSigningPubkey =
    'RWTxPqehZs+hmAxDEqJcAZgN0av94lprKVhISYWT9RD8PLyhBBhAQ2GY';

/// Extracts the primary signature blob from a `.minisig` file.
/// Returns null when missing or the keynum doesn't match [key].
Uint8List? minisignSignature(String sigFileText, MinisignKey key) {
  for (final line in sigFileText.split('\n')) {
    final t = line.trim();
    if (t.isEmpty || t.startsWith('untrusted comment:')) continue;
    Uint8List raw;
    try {
      raw = base64Decode(t);
    } catch (_) {
      continue;
    }
    // "ED" prehashed (blake2b) or "Ed" legacy raw — minisign always
    // emits "ED" for files; accept both tags since the payload is
    // Ed25519 over the blake2b digest either way in our usage.
    if (raw.length >= 74 &&
        raw[0] == 0x45 &&
        (raw[1] == 0x44 || raw[1] == 0x64)) {
      final sigKeynum = raw.sublist(2, 10);
      var match = true;
      for (var i = 0; i < 8; i++) {
        if (sigKeynum[i] != key.keynum[i]) match = false;
      }
      if (match) return Uint8List.fromList(raw.sublist(10, 74));
      return null;
    }
  }
  return null;
}

/// Verifies [sigFileText] against [bytes] with [key]. Async because
/// the crypto implementation is async; returns false rather than
/// throwing on malformed input — callers report 'mismatch'.
Future<bool> verifyMinisign({
  required MinisignKey key,
  required String sigFileText,
  required List<int> bytes,
}) async {
  final sigBytes = minisignSignature(sigFileText, key);
  if (sigBytes == null) return false;
  try {
    final digest = await Blake2b().hash(bytes);
    return await Ed25519().verify(
      digest.bytes,
      signature: Signature(
        sigBytes,
        publicKey: SimplePublicKey(key.publicKey, type: KeyPairType.ed25519),
      ),
    );
  } catch (_) {
    return false;
  }
}
