// Covers the wizard-draft serialization contract (QGUI-P0-017):
// round-trip fidelity, tolerant decode of corruption/version drift,
// and the no-secrets shape of the stored state.
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/create/domain/wizard_draft.dart';

void main() {
  WizardDraft sample() => WizardDraft(
    step: 2,
    importImage: false,
    osCode: 'ubuntu',
    version: '24.04',
    option: 'desktop',
    profileId: 'linux',
    profileAuto: false,
    ram: '8G',
    cores: '4',
    disk: '128G',
    viewer: 'spicy',
    startAfter: false,
    savedAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
  );

  test('round-trips every field', () {
    final restored = WizardDraft.tryDecode(sample().encode());
    expect(restored, isNotNull);
    expect(restored!.step, 2);
    expect(restored.importImage, isFalse);
    expect(restored.osCode, 'ubuntu');
    expect(restored.version, '24.04');
    expect(restored.option, 'desktop');
    expect(restored.profileId, 'linux');
    expect(restored.profileAuto, isFalse);
    expect(restored.ram, '8G');
    expect(restored.cores, '4');
    expect(restored.disk, '128G');
    expect(restored.viewer, 'spicy');
    expect(restored.startAfter, isFalse);
    expect(restored.savedAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
  });

  test('null catalogue selections stay null', () {
    final draft = WizardDraft(
      step: 0,
      importImage: true,
      osCode: null,
      version: null,
      option: null,
      profileId: 'linux',
      profileAuto: true,
      ram: '4G',
      cores: '4',
      disk: '64G',
      viewer: '',
      startAfter: true,
      savedAt: DateTime.utc(2026),
    );
    final restored = WizardDraft.tryDecode(draft.encode())!;
    expect(restored.osCode, isNull);
    expect(restored.version, isNull);
    expect(restored.option, isNull);
  });

  test('corrupt JSON decodes to null instead of throwing', () {
    expect(WizardDraft.tryDecode('not json'), isNull);
    expect(WizardDraft.tryDecode('{broken'), isNull);
    expect(WizardDraft.tryDecode(''), isNull);
    expect(WizardDraft.tryDecode('[1,2,3]'), isNull);
  });

  test('missing required fields decode to null', () {
    expect(WizardDraft.tryDecode('{"v":1,"step":2}'), isNull);
    // wrong types too
    expect(
      WizardDraft.tryDecode(
        '{"v":1,"step":"2","import":false,"profile":"x","ram":"4G",'
        '"cores":"4","disk":"64G","viewer":"","startAfter":true,'
        '"savedAt":"2026-01-01T00:00:00.000Z"}',
      ),
      isNull,
    );
  });

  test('a newer schema version is dropped, never half-applied', () {
    final future = sample().encode().replaceFirst('"v":1', '"v":99');
    expect(WizardDraft.tryDecode(future), isNull);
  });

  test('out-of-range steps clamp into the valid stepper range', () {
    final raw = sample().encode().replaceFirst('"step":2', '"step":17');
    expect(WizardDraft.tryDecode(raw)!.step, 4);
  });

  test('missing profileAuto degrades to auto, the safe default', () {
    final encoded = sample().encode();
    // strip the profileAuto key entirely
    final raw = encoded.replaceFirst('"profileAuto":false,', '');
    expect(WizardDraft.tryDecode(raw)!.profileAuto, isTrue);
  });

  test('the serialized form carries no secret-shaped fields', () {
    // Regression guard for the storage contract: credentials belong
    // in the secret store, never in this draft.
    final json = sample().encode();
    for (final word in ['password', 'secret', 'token', 'ssh', 'key']) {
      expect(json.contains(word), isFalse, reason: '"$word" leaked');
    }
  });
}
