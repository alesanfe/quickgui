import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/infrastructure/settings/api_token_store.dart';

import '../../support/fakes/fake_preferences_repository.dart';

/// QGUI-SEC-01: the remote-API bearer token is sealed at rest —
/// the prefs blob is ciphertext, legacy plaintext still reads back
/// (and migrates), and a moved/tampered blob fails closed.
void main() {
  ApiTokenStore store(FakePreferencesRepository prefs, {String? id}) =>
      ApiTokenStore(prefs, machineId: () => id ?? 'machine-abc');

  test('write seals the token — the stored blob is not the secret', () async {
    final prefs = FakePreferencesRepository();
    final s = store(prefs);
    await s.write('t0p-secret');
    final raw = prefs.store[prefQuickemuApiToken]! as String;
    expect(raw, startsWith('v1.'));
    expect(raw, isNot(contains('t0p-secret')));
    expect(await s.read(), 't0p-secret');
  });

  test('legacy plaintext reads back and migrates to sealed form', () async {
    final prefs = FakePreferencesRepository();
    prefs.store[prefQuickemuApiToken] = 'old-plain';
    final s = store(prefs);
    expect(await s.read(), 'old-plain');
    // Opportunistic migration rewrites the value — give the
    // fire-and-forget write a turn.
    await Future<void>.delayed(Duration.zero);
    expect(prefs.store[prefQuickemuApiToken], startsWith('v1.'));
  });

  test(
    'blob sealed under a different machine-id fails closed (null)',
    () async {
      final prefs = FakePreferencesRepository();
      await store(prefs, id: 'machine-A').write('tok');
      expect(await store(prefs, id: 'machine-B').read(), isNull);
    },
  );

  test('tampered ciphertext fails closed (null)', () async {
    final prefs = FakePreferencesRepository();
    await store(prefs).write('tok');
    prefs.store[prefQuickemuApiToken] = 'v1.AAAA';
    expect(await store(prefs).read(), isNull);
  });

  test('no machine-id degrades to plaintext, never a regression', () async {
    final prefs = FakePreferencesRepository();
    final s = store(prefs, id: '');
    await s.write('plain-tok');
    expect(prefs.store[prefQuickemuApiToken], 'plain-tok');
    expect(await s.read(), 'plain-tok');
  });

  test('empty write clears the pref', () async {
    final prefs = FakePreferencesRepository();
    final s = store(prefs);
    await s.write('tok');
    await s.write('  ');
    expect(prefs.store.containsKey(prefQuickemuApiToken), isFalse);
  });
}
