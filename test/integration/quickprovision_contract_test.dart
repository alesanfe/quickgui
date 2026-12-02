// Drift guard: the TOML AutomationProfile emits must stay loadable by
// the real quickprovision binary — the unit suite asserts strings,
// only this proves `loadProfile`/`validateProfile`/`planSteps` accept
// what the form writes. Skipped without a quickprovision binary.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/domain/dev_purposes.dart';
import 'package:quickgui/features/automation/infrastructure/quickprovision_backend.dart';
import 'package:quickgui/infrastructure/process/system_process_runner.dart';

import '../support/real_backend_probe.dart';
import '../support/skip_reasons.dart';

String? _provisionExe() {
  for (final exe in [
    p.join(
      p.normalize(p.join(Directory.current.path, '../quickemu/bin')),
      'quickprovision',
    ),
    'quickprovision',
  ]) {
    try {
      final r = Process.runSync(exe, ['--version']);
      if (r.exitCode == 0 && '${r.stdout}'.contains('quickprovision')) {
        return exe;
      }
    } on ProcessException {
      // next candidate
    }
  }
  return null;
}

void main() {
  final exe = _provisionExe();
  final skipMsg = exe != null || strictSkips
      ? null
      : skipReason(
          SkipKind.backend,
          'no quickprovision binary found — build the sibling checkout '
          '(cd ../quickemu && go run ./tools/dev build)',
        );
  final backend = QuickprovisionBackend(
    exe != null && exe.contains('/')
        ? DevTreeProcessRunner(SystemProcessRunner(), p.dirname(exe))
        : SystemProcessRunner(),
  );

  late Directory tmp;
  setUpAll(() {
    if (skipMsg != null) return;
    tmp = Directory.systemTemp.createTempSync('qg_qp_');
  });
  tearDownAll(() {
    if (skipMsg != null) return;
    tmp.deleteSync(recursive: true);
  });

  String writeProfile(AutomationProfile profile) {
    final f = File('${tmp.path}/${profile.slug}.toml')
      ..writeAsStringSync(profile.toToml());
    return f.path;
  }

  group('GUI-emitted profiles load and plan', () {
    test('linux profile with the full form surface plans', () async {
      final profile = AutomationProfile(
        os: 'ubuntu-server',
        release: '24.04',
        name: 'contract-linux',
        packages: const ['git', 'curl'],
        services: const ['qemu-guest-agent'],
        purposes: const ['python', 'docker'],
        env: const ['CI_TOKEN'],
        users: const [
          ProvisionUser(
            name: 'ci',
            shell: '/bin/bash',
            groups: ['docker'],
            sudo: true,
          ),
        ],
        sysctl: const {'fs.inotify.max_user_watches': '524288'},
        files: const [
          ProvisionFile(
            source: 'assets/motd',
            destination: '/etc/motd',
            mode: '644',
          ),
        ],
        commands: const [
          ProvisionCommand(name: 'update', run: 'apt-get update -qq'),
          ProvisionCommand(
            name: 'bounce',
            run: 'systemctl restart ssh',
            reboot: true,
          ),
        ],
        checks: defaultChecks(
          hostname: 'contract-linux',
          os: 'ubuntu-server',
          packages: const ['git', 'curl'],
        ),
        scrub: true,
      );
      final res = await backend.plan(writeProfile(profile));
      expect(
        res.plan,
        isNotNull,
        reason: 'plan rejected GUI TOML: ${res.error}',
      );
      expect(res.plan!.steps, isNotEmpty);
      expect(res.plan!.provider, 'ubuntu-autoinstall');
    });

    test('macos profile plans macos-recovery and is not interactive', () async {
      final profile = AutomationProfile(
        os: 'macos',
        release: 'sonoma',
        name: 'contract-macos',
        checks: defaultChecks(hostname: 'contract-macos', os: 'macos'),
      );
      final res = await backend.plan(writeProfile(profile));
      expect(
        res.plan,
        isNotNull,
        reason: 'plan rejected macOS TOML: ${res.error}',
      );
      expect(res.plan!.provider, 'macos-recovery');
      expect(res.plan!.interactive, isFalse);
      expect(res.plan!.steps, contains('provision'));
      expect(res.plan!.steps, contains('verify'));
    });

    test('golden macOS release resolves the golden provider', () async {
      // f8f9007 folded macos-golden into macos releases — the engine
      // keys the provider off os=macos + release=golden-*.
      final profile = AutomationProfile(
        os: 'macos',
        release: 'golden-sequoia',
        name: 'contract-golden',
        checks: defaultChecks(hostname: 'contract-golden', os: 'macos'),
      );
      final res = await backend.plan(writeProfile(profile));
      expect(
        res.plan,
        isNotNull,
        reason: 'plan rejected golden TOML: ${res.error}',
      );
      expect(res.plan!.provider, 'macos-golden');
      expect(res.plan!.steps, contains('bootstrap-ssh'));
    });

    test('windows profile plans windows-autounattend', () async {
      final profile = AutomationProfile(
        os: 'windows',
        release: '11',
        name: 'contract-windows',
        checks: defaultChecks(hostname: 'contract-win', os: 'windows'),
      );
      final res = await backend.plan(writeProfile(profile));
      expect(
        res.plan,
        isNotNull,
        reason: 'plan rejected windows TOML: ${res.error}',
      );
      expect(res.plan!.provider, 'windows-autounattend');
      expect(res.plan!.interactive, isFalse);
    });

    test('preset verify marker expands engine-side', () async {
      const profile = AutomationProfile(
        os: 'ubuntu-server',
        release: '24.04',
        name: 'contract-preset',
        checks: [
          AutomationCheck(name: 'basic', type: 'preset'),
          AutomationCheck(
            name: 'extra-proof',
            run: 'test -d /home/dev',
            needs: ['ssh-alive'],
          ),
        ],
      );
      final res = await backend.plan(writeProfile(profile));
      expect(
        res.plan,
        isNotNull,
        reason: 'plan rejected preset TOML: ${res.error}',
      );
    });

    // Every id the GUI picker offers must survive the engine's
    // catalogue — a drifted name fails the profile, so this feeds
    // the whole list through the real binary.
    test('every GUI dev-purpose id is in the engine catalogue', () async {
      final profile = AutomationProfile(
        os: 'ubuntu-server',
        release: '24.04',
        name: 'contract-purposes',
        purposes: [for (final p in devPurposes) p.id],
      );
      final res = await backend.plan(writeProfile(profile));
      expect(
        res.plan,
        isNotNull,
        reason: 'plan rejected purpose catalogue: ${res.error}',
      );
    });

    test('malformed TOML surfaces the engine error, not a crash', () async {
      final f = File('${tmp.path}/broken.toml')
        ..writeAsStringSync('[profile\nname = "oops"');
      final res = await backend.plan(f.path);
      expect(res.plan, isNull);
      expect(res.error, isNotNull);
      expect(res.error, contains('BAD_PROFILE'));
    });
  }, skip: skipMsg);

  group('event vocabulary drift', () {
    test('the binary emits every event name the parser folds', () {
      // The event surface lives in Go emit("…") calls — extract the
      // names from the sibling source and compare against the Dart
      // constants. A new engine event the GUI doesn't know about is
      // tolerated (generic describe) but should be a conscious choice.
      final dir = Directory(
        p.normalize(
          p.join(Directory.current.path, '../quickemu/tools/quickprovision'),
        ),
      );
      if (!dir.existsSync()) {
        markTestSkipped(
          skipReason(
            SkipKind.fixture,
            'quickprovision sources not next to the checkout',
          ),
        );
        return;
      }
      final emitted = <String>{};
      for (final f in dir.listSync().whereType<File>().where(
        (f) => f.path.endsWith('.go') && !f.path.endsWith('_test.go'),
      )) {
        for (final m in RegExp(
          r'emit\("([^"]+)"',
        ).allMatches(f.readAsStringSync())) {
          emitted.add(m.group(1)!);
        }
      }
      const known = {
        'protocol',
        'run.started',
        'run.resumed',
        'run.identity',
        'plan.resolved',
        'step.started',
        'step.progress',
        'step.completed',
        'step.failed',
        'provision.command',
        'provision.file',
        'provision.user',
        'provision.sysctl',
        'provision.scrub',
        'provision.skip',
        'provision.desktop',
        'verify.result',
        'verify.repair',
        'verify.summary',
        'verify.drift',
        'run.diagnostics',
        'guest.evidence',
        'desktop.evidence',
        'artifacts',
        'warning',
        'run.completed',
        'run.failed',
        'run.vm_deleted',
      };
      final unknown = emitted.difference(known);
      expect(
        unknown,
        isEmpty,
        reason: 'engine emits events the GUI does not model: $unknown',
      );
    });
  });
}
