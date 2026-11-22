import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/vm_profile.dart';

void main() {
  group('recommendedProfileFor', () {
    test('modern Windows releases get the TPM/Secure Boot profile', () {
      for (final release in ['10', '11', null]) {
        expect(
          recommendedProfileFor('windows', release: release).id,
          'windows',
          reason: 'release=$release',
        );
      }
      expect(
        recommendedProfileFor('windows-server', release: '2022').id,
        'windows',
      );
    });

    test('legacy Windows releases must not get TPM/Secure Boot', () {
      for (final release in ['7', '8', '8.1', 'xp', 'vista']) {
        final p = recommendedProfileFor('windows', release: release);
        expect(p.id, 'legacy-windows', reason: 'release=$release');
        expect(p.extraConf, isNot(contains('tpm')));
        expect(p.extraConf, isNot(contains('secureboot')));
      }
    });

    test('windows 11 profile requests TPM and Secure Boot', () {
      final p = recommendedProfileFor('windows', release: '11');
      expect(p.extraConf['tpm'], 'on');
      expect(p.extraConf['secureboot'], 'on');
    });

    test('macos gets the macOS profile', () {
      expect(recommendedProfileFor('macos').id, 'macos');
    });

    test('well-known desktop distros get the desktop profile', () {
      for (final code in ['ubuntu', 'fedora', 'linuxmint', 'bazzite', 'kali']) {
        expect(recommendedProfileFor(code).id, 'desktop', reason: code);
      }
    });

    test('desktop BSDs get the desktop profile', () {
      for (final code in ['freebsd', 'ghostbsd', 'openbsd']) {
        expect(recommendedProfileFor(code).id, 'desktop', reason: code);
      }
    });

    test('unknown and lightweight systems fall back to light', () {
      for (final code in [
        'alpine',
        'tinylinux',
        'haiku',
        '',
        'nonexistent-os',
      ]) {
        expect(recommendedProfileFor(code).id, 'light', reason: code);
      }
    });

    test('every profile serialises to conf entries', () {
      for (final p in vmProfiles) {
        final conf = p.toConf();
        if (p.ram.isNotEmpty) expect(conf['ram'], p.ram);
        if (p.cpuCores.isNotEmpty) expect(conf['cpu_cores'], p.cpuCores);
        if (p.diskSize.isNotEmpty) expect(conf['disk_size'], p.diskSize);
      }
    });
  });
}
