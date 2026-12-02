import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/create/domain/os_detect.dart';

void main() {
  group('guessGuestOs', () {
    test('detects common Linux families as linux', () {
      expect(guessGuestOs('ubuntu-24.04-desktop-amd64.iso'), 'linux');
      expect(guessGuestOs('Fedora-Workstation-41.iso'), 'linux');
      expect(guessGuestOs('archlinux-2025.01.01.iso'), 'linux');
      expect(guessGuestOs('linuxmint-22-cinnamon.iso'), 'linux');
      expect(guessGuestOs('kali-linux-2024.4.iso'), 'linux');
    });

    test('detects windows, macos and bsd images', () {
      expect(guessGuestOs('windows-11-23H2.iso'), 'windows');
      expect(guessGuestOs('win10_en-us.iso'), 'windows');
      expect(guessGuestOs('macos-sonoma.iso'), 'macos');
      expect(guessGuestOs('FreeBSD-14.2-RELEASE.iso'), 'freebsd');
    });

    test('returns null for unrecognised names instead of guessing wrong', () {
      expect(guessGuestOs('my-backup-disk.qcow2'), isNull);
      expect(guessGuestOs('random-image.iso'), isNull);
      expect(guessGuestOs(''), isNull);
    });

    test('still detects compound distro names', () {
      expect(guessGuestOs('rockylinux-9.4.iso'), 'linux');
      expect(guessGuestOs('almalinux-9.5.iso'), 'linux');
      expect(guessGuestOs('kalilinux-2024.4.iso'), 'linux');
      expect(guessGuestOs('elementaryos-7.1.iso'), 'linux');
      expect(guessGuestOs('zorinos-17.iso'), 'linux');
      expect(guessGuestOs('slackware64-15.0-install.iso'), 'linux');
      expect(guessGuestOs('kolibrios-1.0.iso'), 'kolibrios');
      expect(guessGuestOs('Windows11_23H2.iso'), 'windows');
      expect(guessGuestOs('windowsserver-2022.iso'), 'windows');
      expect(guessGuestOs('macosx-14.iso'), 'macos');
      expect(guessGuestOs('pop!-os_22.04.iso'), 'linux');
      expect(guessGuestOs('tails-5.18-amd64.iso'), 'linux');
      expect(guessGuestOs('ubuntu-mate-22.04.iso'), 'linux');
      expect(guessGuestOs('opensuse-tumbleweed.iso'), 'linux');
    });

    test('returns null for lookalike names sharing an OS prefix', () {
      expect(guessGuestOs('tailscale-1.78.1.iso'), isNull);
      expect(guessGuestOs('popcorn.iso'), isNull);
      expect(guessGuestOs('archer-firmware.iso'), isNull);
      expect(guessGuestOs('kalimba-songs.iso'), isNull);
      expect(guessGuestOs('solusvm.iso'), isNull);
    });

    test('returns coarse guest_os values, not catalog OS names', () {
      // guest_os is the launcher's coarse category — quickget's
      // guestFor maps every Linux distro to 'linux'; catalog names
      // like 'ubuntu'/'debian' are NOT recognised guest_os values and
      // would trigger the "not a recognised guest_os" warning.
      expect(guessGuestOs('ubuntu-24.04-desktop-amd64.iso'), 'linux');
      expect(guessGuestOs('debian-12.5.iso'), 'linux');
      expect(guessGuestOs('fedora-41.iso'), 'linux');
      expect(guessGuestOs('archlinux-2025.01.iso'), 'linux');
      expect(guessGuestOs('linuxmint-22.iso'), 'linux');
      expect(guessGuestOs('kali-linux-2024.4.iso'), 'linux');
      expect(guessGuestOs('rockylinux-9.4.iso'), 'linux');
      expect(guessGuestOs('almalinux-9.5.iso'), 'linux');
      expect(guessGuestOs('centos-stream-9.iso'), 'linux');
      expect(guessGuestOs('centos-7-x86_64.iso'), 'linux');
      expect(guessGuestOs('truenas-scale-24.10.iso'), 'linux');
      expect(guessGuestOs('truenas-core-24.10.iso'), 'linux');
      expect(guessGuestOs('qubes-4.2.iso'), 'linux');
      expect(guessGuestOs('tails-5.18-amd64.iso'), 'linux');
      expect(guessGuestOs('nixos-24.05.iso'), 'linux');
      expect(guessGuestOs('opensuse-tumbleweed.iso'), 'linux');
      expect(guessGuestOs('zorinos-17.iso'), 'linux');
      expect(guessGuestOs('pop!-os_22.04.iso'), 'linux');
    });

    test('keeps the special guest_os categories the launcher knows', () {
      expect(guessGuestOs('windows-11-23H2.iso'), 'windows');
      expect(guessGuestOs('windows-server-2022.iso'), 'windows-server');
      expect(guessGuestOs('windows_server_2022.iso'), 'windows-server');
      expect(guessGuestOs('win10_en-us.iso'), 'windows');
      expect(guessGuestOs('macos-sonoma.iso'), 'macos');
      expect(guessGuestOs('FreeBSD-14.2-RELEASE.iso'), 'freebsd');
      expect(guessGuestOs('ghostbsd-24.0.iso'), 'freebsd');
      expect(guessGuestOs('OpenBSD-7.6.iso'), 'openbsd');
      expect(guessGuestOs('NetBSD-10.0.iso'), 'netbsd');
      expect(guessGuestOs('DragonFlyBSD-7.0.iso'), 'dragonflybsd');
      expect(guessGuestOs('haiku-r1.iso'), 'haiku');
      expect(guessGuestOs('kolibrios-1.0.iso'), 'kolibrios');
      expect(guessGuestOs('reactos-0.4.15.iso'), 'reactos');
      expect(guessGuestOs('batocera-41.iso'), 'batocera');
      expect(guessGuestOs('openindiana-illumos.iso'), 'solaris');
    });
  });
}
