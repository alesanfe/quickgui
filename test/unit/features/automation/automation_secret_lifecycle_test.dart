import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../../support/fakes/fake_automation_backend.dart';
import '../../../support/fakes/fake_preferences_repository.dart';

/// In-memory SecretStore — the real one shells out to secret-tool /
/// openssl, which never resolves inside tests.
class _FakeSecrets extends SecretStore {
  final Map<String, String> secrets = {};
  final Map<String, String> cliSecrets = {};

  @override
  Future<String?> lookup(String profileSlug) async => secrets[profileSlug];

  @override
  Future<String?> lookupEntry(List<String> attrs) async =>
      cliSecrets[attrs.isEmpty ? '' : attrs.last];

  @override
  Future<bool> store(String profileSlug, String secret) async {
    secrets[profileSlug] = secret;
    return true;
  }

  @override
  Future<void> clear(String profileSlug) async => secrets.remove(profileSlug);
}

/// `_runSlug` marks which profile's keyring secret the *current* run
/// injected. It must be re-evaluated on every run entry point: a
/// successful run clears the slug it actually used — never a stale
/// slug left over from an earlier failed run, or the previous
/// profile's password is deleted from the keyring and its resume
/// loses credentials.
void main() {
  late Directory workDir;
  late ProviderContainer container;
  late FakeAutomationBackend backend;
  late _FakeSecrets secrets;

  AutomationController ctl() =>
      container.read(automationControllerProvider.notifier);

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('aut-secret-');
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

  test("a successful run does not clear a previous profile's secret", () async {
    // Profile A carries a password: the keyring entry is stored before
    // spawn and — because the run fails — intentionally kept for a
    // later resume. `_runSlug` stays 'failing' after the failure.
    const failing = AutomationProfile(
      os: 'alpine',
      release: '3.21',
      name: 'Failing',
      password: 'pw-fail',
    );
    backend.spawnError = Exception('no engine');
    await expectLater(
      ctl().start(failing, workDir.path),
      throwsA(isA<Exception>()),
    );
    await pumpEventQueue();
    expect(secrets.secrets, contains('failing'));

    // Profile B has no password — its success must not touch the
    // keyring at all, least of all profile A's entry.
    backend.spawnError = null;
    backend.nextProc = FakeRunningProc(const [
      '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"clean","os":"alpine","release":"v3.21","provider":"nocloud-image","steps":["resolve"]}}',
      '{"seq":2,"event":"run.completed","run":"r1","data":{"vm":"clean","dir":"/tmp/vm","artifacts":"/tmp/art"}}',
    ]);
    const clean = AutomationProfile(
      os: 'alpine',
      release: '3.21',
      name: 'Clean',
    );
    await ctl().start(clean, workDir.path);
    backend.lastProc!.emit();
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 150));

    expect(secrets.secrets, contains('failing'));
  });

  test(
    'reconfigure injects the secret under the live password_env key',
    () async {
      // Hand-written profiles are a supported path — a commented-out
      // password_env above the real one must not win the lookup, or the
      // engine resolves the live key and never sees the secret.
      final toml = File('${workDir.path}/decoy.toml')
        ..writeAsStringSync(
          'name = "decoy"\n'
          '# password_env = "DECOY_VAR"\n'
          'password_env = "REAL_VAR"\n',
        );
      secrets.secrets['decoy'] = 'pw';
      await ctl().reconfigure(profilePath: toml.path, vmDir: workDir.path);
      final env = backend.lastEnvironment;
      expect(env?['REAL_VAR'], 'pw');
      expect(env?.containsKey('DECOY_VAR') ?? false, isFalse);
    },
  );

  test('reconfigure injects only the [provision] env vars', () async {
    // `env = [...]` is a [provision] key — an env array under another
    // table must not shadow it, or the declared vars never arrive.
    final toml = File('${workDir.path}/scoped.toml')
      ..writeAsStringSync(
        'name = "scoped"\n'
        '[identity]\n'
        'env = ["WRONG_VAR"]\n'
        '[provision]\n'
        'env = ["RIGHT_VAR"]\n',
      );
    secrets.cliSecrets['RIGHT_VAR'] = 'right-pw';
    secrets.cliSecrets['WRONG_VAR'] = 'wrong-pw';
    await ctl().reconfigure(profilePath: toml.path, vmDir: workDir.path);
    final env = backend.lastEnvironment;
    expect(env?['RIGHT_VAR'], 'right-pw');
    expect(env?.containsKey('WRONG_VAR') ?? false, isFalse);
  });
}
