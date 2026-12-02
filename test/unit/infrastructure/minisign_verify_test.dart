import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/networking/minisign_verify.dart';

// Fixture produced by PyNaCl (python3, Ed25519.sign(blake2b-512(msg)))
// — cross-implementation proof the wire format is right, not a
// self-consistent Dart round-trip.
const _pubBlob = 'RWT9ajglWr87Qot1v9Rzx3t+kllRvN3rxxEQ/yyyCWJIYZbpGBU60C87';
const _sigBlob =
    'RUT9ajglWr87QhkcATqVH+LGfC5kwtwZlk25aL9DCQStZg3zMSb94orWQCjMVbhcNuUTc4/i+bL6YGNgyuJF+c91HHjs70xiXAo=';

final Uint8List _msg = utf8.encode('SHA256SUMS content here\n' * 3);

String _pubFile() => 'untrusted comment: test key\n$_pubBlob\n';
String _sigFile() => 'untrusted comment: signature\n$_sigBlob\n';

void main() {
  test('parses the public key blob (Ed + keynum + pk)', () {
    final key = parseMinisignPubkey(_pubFile());
    expect(key, isNotNull);
    expect(key!.keynum.length, 8);
    expect(key.publicKey.length, 32);
  });

  test('verifies a real minisign-format signature', () async {
    final key = parseMinisignPubkey(_pubFile())!;
    expect(
      await verifyMinisign(key: key, sigFileText: _sigFile(), bytes: _msg),
      isTrue,
    );
  });

  test('rejects a tampered message', () async {
    final key = parseMinisignPubkey(_pubFile())!;
    final bad = List<int>.from(_msg)..[5] ^= 0xFF;
    expect(
      await verifyMinisign(key: key, sigFileText: _sigFile(), bytes: bad),
      isFalse,
    );
  });

  test('rejects a signature for a different keynum', () async {
    final key = parseMinisignPubkey(_pubFile())!;
    final other = MinisignKey(
      Uint8List.fromList(List.filled(8, 9)),
      key.publicKey,
    );
    expect(
      await verifyMinisign(key: other, sigFileText: _sigFile(), bytes: _msg),
      isFalse,
    );
  });

  test('malformed inputs return false, never throw', () async {
    final key = parseMinisignPubkey(_pubFile())!;
    expect(
      await verifyMinisign(key: key, sigFileText: 'garbage', bytes: _msg),
      isFalse,
    );
    expect(parseMinisignPubkey(''), isNull);
    // A corrupt .pub line that is not valid base64 must degrade to
    // null — the documented contract — not leak a FormatException.
    expect(parseMinisignPubkey('not-base64!!!'), isNull);
    expect(parseMinisignPubkey('untrusted comment: x\n%%%'), isNull);
  });
}
