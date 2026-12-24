import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_automation_backend.dart';
import '../support/fakes/fake_preferences_repository.dart';

class _FakeSecrets extends SecretStore {
  final Map<String, String> secrets = {};

  @override
  Future<String?> lookup(String profileSlug) async => secrets[profileSlug];

  @override
  Future<String?> lookupEntry(List<String> attrs) async => null;

  @override
  Future<bool> store(String profileSlug, String secret) async {
    secrets[profileSlug] = secret;
    return true;
  }

  @override
  Future<void> clear(String profileSlug) async => secrets.remove(profileSlug);
}

/// QGUI-P0-038 decoy-secret artifact sweep — the taxonomy letter asks
/// for exactly this shape of proof: plant a recognisable secret, drive
/// the flow, then search EVERY artifact the flow produces for it. The
/// decoy is deliberately unambiguous so a match can never be noise.
///
/// The sanctioned channel exists and must keep working — the decoy
/// DOES reach the child process environment (positive control). What
/// must never carry it: process arguments visible in `ps`, the
/// profile TOML on disk, activity-centre entries and error text.
void main() {
  const decoy = 'DEC0Y-pw-9f27c1-never-leak';

  late Directory workDir;
  late ProviderContainer container;
  late FakeAutomationBackend backend;
  late _FakeSecrets secrets;

  AutomationController ctl() =>
      container.read(automationControllerProvider.notifier);

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('decoy-sweep-');
    backend = FakeAutomationBackend();
    secrets = _FakeSecrets();
    container = ProviderContainer(
      overrides: [
        automationBackendProvider.overrideWithValue(backend),
        automationSecretsProvider.overrideWithValue(secrets),
        preferencesRepositoryProvider.overrideWithValue(
          FakePreferencesRepository(),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await workDir.delete(recursive: true);
    });
  });

  /// Recursive sweep: every file under the work directory, as text.
  String diskArtifacts() {
    final b = StringBuffer();
    for (final f in workDir.listSync(recursive: true).whereType<File>()) {
      try {
        b.writeln(f.readAsStringSync());
      } catch (_) {
        // Binary or unreadable files cannot carry the plaintext decoy
        // in any encoding this sweep cares about.
      }
    }
    return b.toString();
  }

  test(
    'the decoy reaches the env but no artifact on the success path',
    () async {
      const profile = AutomationProfile(
        os: 'alpine',
        release: '3.21',
        name: 'Decoyrun',
        password: decoy,
      );
      backend.nextProc = FakeRunningProc(const [
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"decoyrun","os":"alpine","release":"v3.21","provider":"nocloud-image","steps":["resolve"]}}',
        '{"seq":2,"event":"run.completed","run":"r1","data":{"vm":"decoyrun","dir":"/tmp/vm","artifacts":"/tmp/art"}}',
      ]);

      await ctl().start(profile, workDir.path);
      backend.lastProc!.emit();
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 150));

      // Positive control: the sanctioned channel DID carry the decoy —
      // the run cannot authenticate without it, so a sweep that passes
      // because the secret never went anywhere would prove nothing.
      // (The keyring entry itself is intentionally cleared once the run
      // seals, so the control targets the process environment, not the
      // store.)
      expect(
        backend.lastEnvironment?.values,
        contains(decoy),
        reason:
            'the child environment is the sanctioned channel — it '
            'must carry the secret or the run could never authenticate',
      );

      // Artifact 1 — process arguments (visible in `ps` to every user
      // on the host). The fake records them in `calls`.
      final args = backend.calls.join('\n');
      expect(
        args.contains(decoy),
        isFalse,
        reason:
            'process arguments are world-visible — the secret must '
            'travel the environment, never the command line',
      );

      // Artifact 2 — everything written under the work directory: the
      // profile TOML, run journals, logs. GUEST-06: the TOML carries
      // password_env, never the secret itself.
      final disk = diskArtifacts();
      expect(
        disk.contains(decoy),
        isFalse,
        reason:
            'nothing on disk may carry the plaintext secret — the '
            'TOML references the env var, the keyring holds the value',
      );
      // And the reference IS there — the positive control for artifact 2:
      expect(
        disk.contains('password_env'),
        isTrue,
        reason:
            'the TOML must reference the env var or the sweep above '
            'would pass vacuously on an unwritten profile',
      );
    },
  );

  test('the failure path leaks no decoy into errors either', () async {
    const profile = AutomationProfile(
      os: 'alpine',
      release: '3.21',
      name: 'Decoyfail',
      password: decoy,
    );
    // A spawn failure whose message echoes input — the adversarial
    // worst case: the backend itself hands the secret back inside an
    // error, and every downstream sink must still mask it.
    backend.spawnError = Exception('engine missing while resolving $decoy');
    await expectLater(ctl().start(profile, workDir.path), throwsA(anything));
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 150));

    // The profile TOML still must not carry the secret — the failure
    // happened after writeProfile.
    expect(
      diskArtifacts().contains(decoy),
      isFalse,
      reason:
          'a failed run leaves the same on-disk contract — no '
          'plaintext secret in any artifact',
    );
    expect(
      backend.calls.join('\n').contains(decoy),
      isFalse,
      reason: 'no spawn happened, so no argument vector may mention it',
    );

    // The error surfaces: the run state the UI renders...
    final run = container.read(automationControllerProvider).run;
    expect(
      run?.error.contains(decoy) ?? false,
      isFalse,
      reason:
          'the UI error text must mask secrets a failing backend '
          'echoed — echoing is indistinguishable from coincidence, so '
          'the mask is applied at ingestion',
    );
    // ...and the persisted activity entry — the artifact that would
    // outlive the session.
    final history = container.read(activityProvider).history;
    final entries = history.map((e) => e.message).join('\n');
    expect(
      entries.contains(decoy),
      isFalse,
      reason:
          'activity history persists across sessions — a leak '
          'here is permanent, so the spawn-failure message is masked',
    );
    // Positive control: the mask DID engage — the surfaces carry the
    // redaction marker, proving the error text flowed and was scrubbed
    // rather than never arriving at all.
    expect(
      (run?.error ?? '').contains('«redacted»'),
      isTrue,
      reason:
          'the redaction marker proves the echoed secret reached '
          'the surface and was masked there',
    );
  });
}
