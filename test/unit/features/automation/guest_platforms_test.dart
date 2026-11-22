import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/domain/guest_platforms.dart';

void main() {
  group('guestPlatformFor', () {
    test('Linux catalogue codes resolve to linux', () {
      for (final code in ['ubuntu', 'debian', 'archlinux', 'fedora']) {
        expect(guestPlatformFor(code), 'linux', reason: code);
      }
    });

    test('explicit osFamilies table entries win over fallbacks', () {
      const expected = {
        'mikrotik-chr': 'routeros',
        'pfsense': 'freebsd',
        'opnsense': 'freebsd',
        'truenas-scale': 'linux', // not in the table — falls through
        'smartos': 'illumos',
        'openindiana': 'illumos',
        'haiku': 'haiku',
        'hirens': 'windows',
        'reactos': 'unknown',
        'plan9': 'unknown',
        'gnu-hurd': 'unknown',
        'freedos': 'unknown',
      };
      for (final entry in expected.entries) {
        expect(guestPlatformFor(entry.key), entry.value, reason: entry.key);
      }
    });

    test('substring fallbacks catch family codes added later', () {
      expect(guestPlatformFor('windows-11'), 'windows');
      expect(guestPlatformFor('macos-15'), 'macos');
      expect(guestPlatformFor('solaris-11'), 'illumos');
      expect(guestPlatformFor('myrouteros-box'), 'routeros');
      // A BSD code absent from the table must not guess a family.
      expect(guestPlatformFor('frobnitzbsd'), 'unknown');
    });
  });

  group('platformsCompatible', () {
    test('empty gate is universal', () {
      expect(platformsCompatible('ubuntu', const []), isTrue);
      expect(platformsCompatible('reactos', const []), isTrue);
    });

    test('matching family passes, mismatch fails', () {
      expect(platformsCompatible('ubuntu', const ['linux']), isTrue);
      expect(platformsCompatible('ubuntu', const ['windows']), isFalse);
      expect(platformsCompatible('pfsense', const ['freebsd']), isTrue);
      expect(platformsCompatible('pfsense', const ['linux']), isFalse);
      expect(platformsCompatible('smartos', const ['illumos']), isTrue);
      expect(platformsCompatible('hirens', const ['windows']), isTrue);
    });

    test('unknown guests never satisfy a declared gate', () {
      expect(platformsCompatible('reactos', const ['linux']), isFalse);
      expect(platformsCompatible('plan9', const ['linux', 'windows']), isFalse);
    });

    test('multi-family gates accept any listed family', () {
      const posixish = [
        'linux',
        'macos',
        'freebsd',
        'openbsd',
        'netbsd',
        'dragonflybsd',
        'illumos',
      ];
      expect(platformsCompatible('debian', posixish), isTrue);
      expect(platformsCompatible('openbsd', posixish), isTrue);
      expect(platformsCompatible('windows', posixish), isFalse);
      expect(platformsCompatible('mikrotik-chr', posixish), isFalse);
    });
  });
}
