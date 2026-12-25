import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/shell/app_shell.dart';
import 'package:quickgui/infrastructure/tray/app_tray.dart';
import 'package:tray_manager/tray_manager.dart';

void main() {
  group('shouldHideToTray', () {
    test('hides only when preference, tray and no force-quit align', () {
      expect(
        shouldHideToTray(preference: true, trayReady: true, forceQuit: false),
        isTrue,
      );
      // The force-quit case is the protection-critical one: a tray
      // Quit must fall through to the running-machines dialog even
      // when every hide precondition holds.
      expect(
        shouldHideToTray(preference: true, trayReady: true, forceQuit: true),
        isFalse,
      );
      expect(
        shouldHideToTray(preference: false, trayReady: true, forceQuit: false),
        isFalse,
      );
      // Without a working tray the preference degrades to a normal
      // close rather than stranding the app invisible.
      expect(
        shouldHideToTray(preference: true, trayReady: false, forceQuit: false),
        isFalse,
      );
    });
  });

  group('AppTray quit routing', () {
    test('the quit entry invokes the wired onQuit instead of a bare '
        'destroy — the shell callback carries the protection flow', () async {
      var quitInvoked = 0;
      final tray = AppTray(onQuit: () async => quitInvoked++);
      await tray.onTrayMenuItemClick(MenuItem(key: 'quit', label: 'Quit'));
      expect(quitInvoked, 1);
    });

    test('non-quit entries never touch the quit path', () async {
      var quitInvoked = 0;
      var refreshed = 0;
      final tray = AppTray(
        onQuit: () async => quitInvoked++,
        onRefresh: () => refreshed++,
      );
      await tray.onTrayMenuItemClick(
        MenuItem(key: 'refresh', label: 'Refresh'),
      );
      expect(refreshed, 1);
      expect(quitInvoked, 0);
    });
  });
}
