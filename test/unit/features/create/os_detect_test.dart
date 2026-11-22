import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/create/domain/os_detect.dart';

void main() {
  group('guessGuestOs', () {
    test('detects common Linux families', () {
      expect(guessGuestOs('ubuntu-24.04-desktop-amd64.iso'), 'ubuntu');
      expect(guessGuestOs('Fedora-Workstation-41.iso'), 'fedora');
      expect(guessGuestOs('archlinux-2025.01.01.iso'), 'archlinux');
      expect(guessGuestOs('linuxmint-22-cinnamon.iso'), 'linuxmint');
      expect(guessGuestOs('kali-linux-2024.4.iso'), 'kali');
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
  });
}
