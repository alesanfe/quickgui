import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/widgets/shortcuts_dialog.dart';

import '../support/harness/test_app.dart';

void main() {
  testWidgets('shortcuts dialog lists app and console accelerators', (
    tester,
  ) async {
    await tester.pumpWidget(testApp(home: const ShortcutsDialog()));
    await tester.pumpAndSettle();

    // ACC-02: every accelerator in the app must be discoverable here —
    // including console keys that are forwarded to the guest.
    for (final label in [
      'Ctrl+1…7',
      'Ctrl+F',
      'Ctrl+N',
      'Ctrl+R',
      'Esc',
      'F1',
      'F11',
      'Ctrl+Alt+G',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('Console'), findsOneWidget);
    expect(find.text('Release keyboard input from the guest'), findsOneWidget);
  });
}
