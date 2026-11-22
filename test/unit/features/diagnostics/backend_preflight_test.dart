import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/diagnostics/domain/backend_preflight.dart';
import 'package:quickgui/features/diagnostics/domain/preflight_catalog.dart';
import 'package:quickgui/features/diagnostics/infrastructure/system_backend_preflight.dart';

import '../../../support/fakes/fake_host_probe.dart';

PreflightItem item(
  String id, {
  PreflightStatus status = PreflightStatus.ok,
  PreflightSeverity severity = PreflightSeverity.required,
}) => PreflightItem(id: id, title: id, status: status, severity: severity);

PreflightRun runner(Map<String, ProcessResult> responses) {
  return (exe, args) async {
    final key = '$exe ${args.join(' ')}';
    return responses[key] ?? responses[exe] ?? ProcessResult(0, 1, '', '');
  };
}

ProcessResult ok(Object stdout) => ProcessResult(0, 0, stdout, '');
ProcessResult fail() => ProcessResult(0, 1, '', 'err');

void main() {
  group('BackendPreflight model', () {
    test('blockers only counts required missing/degraded', () {
      final pf = BackendPreflight([
        item('a'),
        item('b', status: PreflightStatus.missing),
        item(
          'c',
          status: PreflightStatus.missing,
          severity: PreflightSeverity.optional,
        ),
        item('d', status: PreflightStatus.degraded),
      ]);
      expect(pf.blockers.map((i) => i.id), ['b', 'd']);
      expect(pf.isReady, isFalse);
      expect(pf.warnings.map((i) => i.id), ['c']);
    });

    test('isReady when no required item is missing', () {
      final pf = BackendPreflight([
        item('a'),
        item(
          'b',
          status: PreflightStatus.missing,
          severity: PreflightSeverity.recommended,
        ),
      ]);
      expect(pf.isReady, isTrue);
      expect(pf.warnings, hasLength(1));
    });

    test('byId finds an item', () {
      final pf = BackendPreflight([item('kvm')]);
      expect(pf.byId('kvm')?.id, 'kvm');
      expect(pf.byId('nope'), isNull);
    });
  });

  group('detectPreflightPlatform', () {
    test('macOS wins regardless of PM probes', () {
      expect(
        detectPreflightPlatform(
          isLinux: false,
          isMacOS: true,
          hasApt: true,
          hasDnf: true,
          hasPacman: true,
          hasZypper: true,
          hasNix: true,
        ),
        PreflightPlatform.macos,
      );
    });
    test('nix beats rpm/deb managers on Linux', () {
      expect(
        detectPreflightPlatform(
          isLinux: true,
          isMacOS: false,
          hasApt: true,
          hasDnf: true,
          hasNix: true,
          hasPacman: false,
          hasZypper: false,
        ),
        PreflightPlatform.nixos,
      );
    });
    test('fedora before arch/suse/debian', () {
      expect(
        detectPreflightPlatform(
          isLinux: true,
          isMacOS: false,
          hasApt: true,
          hasDnf: true,
          hasNix: false,
          hasPacman: true,
          hasZypper: true,
        ),
        PreflightPlatform.fedora,
      );
    });
    test('debian when only apt present', () {
      expect(
        detectPreflightPlatform(
          isLinux: true,
          isMacOS: false,
          hasApt: true,
          hasDnf: false,
          hasNix: false,
          hasPacman: false,
          hasZypper: false,
        ),
        PreflightPlatform.debian,
      );
    });
    test('other on non-linux non-macos', () {
      expect(
        detectPreflightPlatform(
          isLinux: false,
          isMacOS: false,
          hasApt: false,
          hasDnf: false,
          hasNix: false,
          hasPacman: false,
          hasZypper: false,
        ),
        PreflightPlatform.other,
      );
    });
  });

  group('remediationForTool', () {
    test('quickemu maps to a package command on debian', () {
      final steps = remediationForTool('quickemu', PreflightPlatform.debian);
      expect(steps.single.command, 'sudo apt install quickemu');
    });
    test('quickemu maps to brew on macos', () {
      final steps = remediationForTool('quickemu', PreflightPlatform.macos);
      expect(steps.single.command, 'brew install quickemu');
    });
    test('unknown tool yields no steps', () {
      expect(remediationForTool('nope', PreflightPlatform.debian), isEmpty);
    });
    test('other platform falls back to a docs url', () {
      final steps = remediationForTool('quickemu', PreflightPlatform.other);
      expect(steps.single.url, isNotNull);
    });
    test('qemu-img uses distro-correct package', () {
      expect(
        remediationForTool('qemu-img', PreflightPlatform.fedora).single.command,
        'sudo dnf install qemu-img',
      );
    });
  });

  group('backendRemediation', () {
    test('includes install step + docs link', () {
      final steps = backendRemediation(PreflightPlatform.debian);
      expect(steps.any((s) => s.command != null), isTrue);
      expect(steps.any((s) => s.url != null), isTrue);
    });
    test('macOS adds a Homebrew PATH note', () {
      final steps = backendRemediation(PreflightPlatform.macos);
      expect(
        steps.any((s) => s.note != null && s.note!.contains('Homebrew')),
        isTrue,
      );
    });
    test('linux does not add the Homebrew note', () {
      final steps = backendRemediation(PreflightPlatform.debian);
      expect(steps.any((s) => s.note != null), isFalse);
    });
  });

  group('kvmRemediation / gtkRemediation', () {
    test('kvm yields an instruction note', () {
      final steps = kvmRemediation();
      expect(steps.single.note, contains('/dev/kvm'));
    });
    test('gtk on debian gives apt command', () {
      final steps = gtkRemediation(PreflightPlatform.debian);
      expect(steps.first.command, contains('libgtk-3-0'));
    });
    test('gtk on macos gives no command (app bundle)', () {
      final steps = gtkRemediation(PreflightPlatform.macos);
      expect(steps.every((s) => s.command == null), isTrue);
    });
  });

  group('SystemBackendPreflight', () {
    late FakeHostProbe host;

    setUp(() => host = FakeHostProbe());

    Map<String, ProcessResult> allPresent() => {
      'which quickemu': ok('/usr/bin/quickemu'),
      'which quickget': ok('/usr/bin/quickget'),
      'which qemu-img': ok('/usr/bin/qemu-img'),
      'which qemu-system-x86_64': ok('/usr/bin/qemu-system-x86_64'),
      'which swtpm': ok('/usr/bin/swtpm'),
      'which apt-get': ok('/usr/bin/apt-get'),
      'which dnf': fail(),
      'which pacman': fail(),
      'which zypper': fail(),
      'which nix': fail(),
      'pkg-config --exists gtk+-3.0': ok(''),
    };

    test('all present → ready, no blockers', () async {
      final pf = await SystemBackendPreflight(
        host,
        run: runner(allPresent()),
        isLinux: true,
        isMacOS: false,
        pathExists: (_) => false,
      ).run();
      expect(pf.isReady, isTrue);
      expect(pf.blockers, isEmpty);
      expect(pf.byId('backend')!.status, PreflightStatus.ok);
    });

    test('missing quickemu → backend blocker with remediation', () async {
      final responses = allPresent()
        ..['which quickemu'] = fail()
        ..['which quickget'] = fail();
      final pf = await SystemBackendPreflight(
        host,
        run: runner(responses),
        isLinux: true,
        isMacOS: false,
        pathExists: (_) => false,
      ).run();
      final backend = pf.byId('backend')!;
      expect(backend.status, PreflightStatus.missing);
      expect(backend.blocks, isTrue);
      expect(backend.remediation, isNotEmpty);
      expect(pf.isReady, isFalse);
    });

    test('quickemu found via Homebrew but not PATH → degraded', () async {
      final responses = allPresent()
        ..['which quickemu'] = fail()
        ..['which quickget'] = fail();
      final pf = await SystemBackendPreflight(
        host,
        run: runner(responses),
        isLinux: false,
        isMacOS: true,
        // brew prefixes "exist" on disk
        pathExists: (path) =>
            path == '/opt/homebrew/bin/quickemu' ||
            path == '/opt/homebrew/bin/quickget' ||
            path == '/opt/homebrew/bin/qemu-img' ||
            path == '/opt/homebrew/bin/qemu-system-x86_64' ||
            path == '/opt/homebrew/bin/swtpm',
      ).run();
      final backend = pf.byId('backend')!;
      expect(backend.status, PreflightStatus.degraded);
      expect(backend.foundAt, contains('/opt/homebrew/bin/quickemu'));
      expect(backend.remediation.any((s) => s.note != null), isTrue);
      // degraded still blocks (required severity)
      expect(backend.blocks, isTrue);
    });

    test('missing KVM surfaces as warning not blocker', () async {
      host.kvm = false;
      final pf = await SystemBackendPreflight(
        host,
        run: runner(allPresent()),
        isLinux: true,
        isMacOS: false,
        pathExists: (_) => true, // gtk lib "present"
      ).run();
      final kvm = pf.byId('kvm')!;
      expect(kvm.status, PreflightStatus.missing);
      expect(kvm.blocks, isFalse);
      expect(pf.warnings.map((i) => i.id), contains('kvm'));
      expect(pf.isReady, isTrue);
    });

    test('missing GTK3 on linux is a required blocker', () async {
      final pf = await SystemBackendPreflight(
        host,
        run: runner({...allPresent(), 'pkg-config --exists gtk+-3.0': fail()}),
        isLinux: true,
        isMacOS: false,
        pathExists: (_) => false, // no gtk lib on disk
      ).run();
      final gtk = pf.byId('gtk3')!;
      expect(gtk.status, PreflightStatus.missing);
      expect(gtk.blocks, isTrue);
      expect(pf.isReady, isFalse);
    });

    test('GTK not checked on macOS', () async {
      final pf = await SystemBackendPreflight(
        host,
        run: runner(allPresent()),
        isLinux: false,
        isMacOS: true,
        pathExists: (_) => false,
      ).run();
      expect(pf.byId('gtk3'), isNull);
    });
  });
}
