import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/domain/installation_capabilities.dart';
import 'package:quickgui/features/create/domain/download_flags.dart';

void main() {
  group('installationCapabilitiesFor', () {
    test('ubuntu-server supports unattended install (autoinstall)', () {
      final caps = installationCapabilitiesFor(osCode: 'ubuntu-server');
      expect(caps.supports(InstallationCapability.unattendedInstall), isTrue);
      expect(
        caps.verdict(InstallationCapability.unattendedInstall).reason,
        'unattended-supported',
      );
      expect(caps.supports(InstallationCapability.cloudInitSeed), isTrue);
      expect(caps.supports(InstallationCapability.unattendedOptOut), isFalse);
    });

    test('windows guests support unattended + opt-out', () {
      for (final code in ['windows', 'windows-server', 'windows-11']) {
        final caps = installationCapabilitiesFor(osCode: code);
        expect(
          caps.supports(InstallationCapability.unattendedInstall),
          isTrue,
          reason: code,
        );
        expect(
          caps.supports(InstallationCapability.unattendedOptOut),
          isTrue,
          reason: code,
        );
        expect(caps.supports(InstallationCapability.cloudInitSeed), isTrue);
      }
    });

    test('generic Linux distros cannot use --unattended', () {
      for (final code in ['debian', 'fedora', 'archlinux', 'ubuntu', 'mint']) {
        final caps = installationCapabilitiesFor(osCode: code);
        final v = caps.verdict(InstallationCapability.unattendedInstall);
        expect(v.state, CapabilityState.unsupported, reason: code);
        expect(v.reason, 'quickget-unattended-scope');
        expect(
          caps.supports(InstallationCapability.unattendedOptOut),
          isFalse,
          reason: code,
        );
        // cloud-init seed mechanism is universal
        expect(caps.supports(InstallationCapability.cloudInitSeed), isTrue);
      }
    });

    test('*-cloud codes get automatic cloud-init', () {
      for (final code in [
        'ubuntu-cloud',
        'debian-cloud',
        'alma-cloud',
        'fedora-cloud',
        'opensuse-cloud',
        'alpine-cloud',
        'arch-cloud',
        'centos-stream-cloud',
        'rocky-cloud',
      ]) {
        final caps = installationCapabilitiesFor(osCode: code);
        expect(
          caps.supports(InstallationCapability.cloudInitAutomatic),
          isTrue,
          reason: code,
        );
      }
      expect(
        installationCapabilitiesFor(osCode: 'ubuntu')
            .supports(InstallationCapability.cloudInitAutomatic),
        isFalse,
      );
    });

    test('curated tags can mark unattended support/partial', () {
      final supported = installationCapabilitiesFor(
        osCode: 'custom-os',
        tags: {'unattended-supported'},
      );
      expect(
        supported.supports(InstallationCapability.unattendedInstall),
        isTrue,
      );
      final partial = installationCapabilitiesFor(
        osCode: 'custom-os',
        tags: {'unattended-partial'},
      );
      expect(
        partial.verdict(InstallationCapability.unattendedInstall).state,
        CapabilityState.partial,
      );
      expect(
        partial.supports(InstallationCapability.unattendedInstall),
        isTrue,
      );
    });

    test('automation-broken downgrades every gated capability', () {
      final caps = installationCapabilitiesFor(
        osCode: 'ubuntu-server',
        tags: {'automation-broken'},
      );
      for (final c in [
        InstallationCapability.unattendedInstall,
        InstallationCapability.unattendedOptOut,
        InstallationCapability.cloudInitSeed,
      ]) {
        expect(caps.verdict(c).state, CapabilityState.unsupported);
        expect(caps.verdict(c).reason, 'automation-broken');
      }
    });

    test('unknown capability is never treated as supported', () {
      final caps = installationCapabilitiesFor(osCode: 'mystery-os');
      // cloudInitAutomatic has no positive evidence → unknown
      expect(
        caps.verdict(InstallationCapability.cloudInitAutomatic).state,
        CapabilityState.unknown,
      );
      expect(caps.supports(InstallationCapability.cloudInitAutomatic), isFalse);
    });
  });

  group('buildDownloadFlags', () {
    InstallationCapabilities capsFor(String code) =>
        installationCapabilitiesFor(osCode: code);

    test('ubuntu-server unattended produces --unattended', () {
      final flags = buildDownloadFlags(
        osCode: 'ubuntu-server',
        capabilities: capsFor('ubuntu-server'),
        installMode: InstallMode.unattended,
      );
      expect(flags, contains('--unattended'));
    });

    test('windows manual produces --disable-unattended', () {
      final flags = buildDownloadFlags(
        osCode: 'windows',
        capabilities: capsFor('windows'),
        installMode: InstallMode.manual,
      );
      expect(flags, contains('--disable-unattended'));
      expect(flags, isNot(contains('--unattended')));
    });

    test('rejects --unattended for unsupported artifacts', () {
      expect(
        () => buildDownloadFlags(
          osCode: 'debian',
          capabilities: capsFor('debian'),
          installMode: InstallMode.unattended,
          release: '12.15.0',
          edition: 'standard',
        ),
        throwsA(
          isA<UnsupportedDownloadOption>()
              .having((e) => e.option, 'option', '--unattended')
              .having((e) => e.osCode, 'osCode', 'debian')
              .having((e) => e.release, 'release', '12.15.0')
              .having((e) => e.edition, 'edition', 'standard')
              .having(
                (e) => e.capability,
                'capability',
                InstallationCapability.unattendedInstall,
              ),
        ),
      );
    });

    test('rejects --disable-unattended where nothing is automatic', () {
      expect(
        () => buildDownloadFlags(
          osCode: 'ubuntu-server',
          capabilities: capsFor('ubuntu-server'),
          installMode: InstallMode.manual,
        ),
        throwsA(isA<UnsupportedDownloadOption>()),
      );
    });

    test('rejects --cloud-init when seed unsupported (defensive)', () {
      final broken = InstallationCapabilities.resolved(const {
        InstallationCapability.cloudInitSeed: CapabilityVerdict.unsupported(
          'automation-broken',
        ),
      });
      expect(
        () => buildDownloadFlags(
          osCode: 'debian',
          capabilities: broken,
          cloudInit: true,
        ),
        throwsA(isA<UnsupportedDownloadOption>()),
      );
    });

    test('manual mode suppresses --cloud-init like before', () {
      final flags = buildDownloadFlags(
        osCode: 'windows',
        capabilities: capsFor('windows'),
        installMode: InstallMode.manual,
        cloudInit: true,
      );
      expect(flags, isNot(contains('--cloud-init')));
    });

    test('arch and trust flags preserved', () {
      final flags = buildDownloadFlags(
        osCode: 'debian',
        capabilities: capsFor('debian'),
        arch: 'arm64',
        minimumTrust: 'B',
        cloudInit: true,
      );
      expect(flags, [
        '--arch',
        'arm64',
        '--cloud-init',
        '--minimum-trust',
        'B',
      ]);
    });

    test('default mode emits no install flags', () {
      final flags = buildDownloadFlags(
        osCode: 'debian',
        capabilities: capsFor('debian'),
      );
      expect(flags, isEmpty);
    });
  });

  group('capabilityBlockKey', () {
    test('maps unsupported verdicts to stable keys', () {
      expect(
        capabilityBlockKey(
          InstallationCapability.unattendedInstall,
          const CapabilityVerdict.unsupported('quickget-unattended-scope'),
        ),
        'install-blocked-unattended-scope',
      );
      expect(
        capabilityBlockKey(
          InstallationCapability.unattendedOptOut,
          const CapabilityVerdict.unsupported('no-auto-unattended'),
        ),
        'install-blocked-no-auto-unattended',
      );
      expect(
        capabilityBlockKey(
          InstallationCapability.unattendedInstall,
          const CapabilityVerdict.unsupported('automation-broken'),
        ),
        'install-blocked-automation',
      );
      expect(
        capabilityBlockKey(
          InstallationCapability.unattendedInstall,
          const CapabilityVerdict.supported(),
        ),
        '',
      );
    });
  });
}
