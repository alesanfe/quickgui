import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:io';

import 'package:quickgui/features/diagnostics/domain/diagnostics_report.dart';
import 'package:quickgui/features/diagnostics/presentation/report_problem_dialog.dart';
import 'package:quickgui/features/machines/domain/forms/vm_inputs.dart';
import 'package:quickgui/features/machines/presentation/shared/ssh_connect_dialog.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_input_messages.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/shared/dialogs/pin_dialog.dart';
import 'package:quickgui/shared/dialogs/validated_text_dialog.dart';
import 'package:quickgui/shared/forms/size_field.dart';

import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// ACC-02: the automated half of docs/accessibility/keyboard-
/// verification.md — representative dialogs must traverse every
/// focusable by Tab, submit on Enter where wired, and dismiss on Esc.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  /// Pumps [child] with a button that opens it, taps the button and
  /// returns the live BuildContext of the dialog.
  Future<BuildContext> openDialog(
    WidgetTester tester,
    Future<void> Function(BuildContext) open,
  ) async {
    await tester.pumpWidget(
      testApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => open(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return tester.element(find.byType(Dialog).first);
  }

  testWidgets('validated dialog: autofocus lands in the field', (tester) async {
    await openDialog(
      tester,
      (context) => showValidatedTextDialog<VmNameError>(
        context: context,
        title: 'Clone',
        label: 'New VM name',
        confirmLabel: 'OK',
        initialValue: '',
        dirty: VmNameInput.dirty,
        message: (context, e) => context.vmNameError(e),
      ),
    );
    final focus = FocusManager.instance.primaryFocus;
    expect(focus?.context?.widget, isA<Focus>());
    expect(
      tester
                  .element(find.byWidget(focus!.context!.widget))
                  .findAncestorWidgetOfExactType<EditableText>() !=
              null ||
          (focus.context!.widget as Focus).debugLabel == 'EditableText',
      isTrue,
    );
  });

  testWidgets('validated dialog: Tab reaches Cancel and confirm', (
    tester,
  ) async {
    await openDialog(
      tester,
      (context) => showValidatedTextDialog<VmNameError>(
        context: context,
        title: 'Clone',
        label: 'New VM name',
        confirmLabel: 'OK',
        // Valid input keeps the confirm button enabled — a disabled
        // action is correctly skipped by traversal.
        initialValue: 'vm2',
        dirty: VmNameInput.dirty,
        message: (context, e) => context.vmNameError(e),
      ),
    );
    final visited = <FocusNode?>{};
    final start = FocusManager.instance.primaryFocus;
    // Tab until focus wraps back to the start or 20 presses pass.
    for (var i = 0; i < 20; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final now = FocusManager.instance.primaryFocus;
      if (identical(now, start) && visited.isNotEmpty) break;
      visited.add(now);
    }
    // Field → Cancel → confirm: at least three distinct focus targets.
    expect(visited.length, greaterThanOrEqualTo(2));
  });

  testWidgets('validated dialog: Enter submits valid input', (tester) async {
    String? result;
    await tester.pumpWidget(
      testApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showValidatedTextDialog<VmNameError>(
                context: context,
                title: 'Clone',
                label: 'New VM name',
                confirmLabel: 'OK',
                initialValue: '',
                dirty: VmNameInput.dirty,
                message: (context, e) => context.vmNameError(e),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'newvm');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(result, 'newvm');
  });

  testWidgets('alert dialog: Esc dismisses without action', (tester) async {
    var confirmed = false;
    await openDialog(tester, (context) async {
      confirmed =
          await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Sure?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Do it'),
                ),
              ],
            ),
          ) ??
          false;
    });
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(confirmed, isFalse);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('alert dialog: Tab cycles only inside the modal', (tester) async {
    await openDialog(
      tester,
      (context) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Pick'),
          content: TextButton(onPressed: () {}, child: const Text('inside')),
          actions: [
            TextButton(onPressed: () {}, child: const Text('A')),
            TextButton(onPressed: () {}, child: const Text('B')),
          ],
        ),
      ),
    );
    // Drive enough Tabs to wrap at least twice over a small dialog.
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      // Focus must never escape the modal onto the launcher button.
      final widget = FocusManager.instance.primaryFocus?.context?.widget;
      final inDialog =
          widget != null &&
          tester
                  .element(find.byWidget(widget))
                  .findAncestorWidgetOfExactType<Dialog>() !=
              null;
      expect(inDialog, isTrue, reason: 'focus escaped at Tab #$i');
    }
  });

  group('report wizard', () {
    const report = DiagnosticsReport(
      quickguiVersion: '2.0.0',
      backendAvailable: true,
      kvmAvailable: true,
      workingDirectory: '/vms',
    );

    Future<void> openReport(WidgetTester tester) async {
      await tester.pumpWidget(
        testApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const ReportProblemDialog(
                  report: report,
                  homeDirectory: '/home/tester',
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('opens with autofocus in the description field', (
      tester,
    ) async {
      await openReport(tester);
      final widget = FocusManager.instance.primaryFocus?.context?.widget;
      expect(
        widget != null &&
            tester
                    .element(find.byWidget(widget))
                    .findAncestorWidgetOfExactType<EditableText>() !=
                null,
        isTrue,
        reason: 'autofocus did not reach the description field',
      );
    });

    testWidgets('step switch moves focus into the new step', (tester) async {
      await openReport(tester);
      await tester.tap(find.text('Review diagnostics'));
      await tester.pumpAndSettle();
      // The 'Review diagnostics' button is gone — focus must land on
      // the step-1 Back action, not on the removed widget.
      final focused = FocusManager.instance.primaryFocus?.context?.widget;
      final onBack =
          focused != null &&
          tester
                  .element(find.byWidget(focused))
                  .findAncestorWidgetOfExactType<TextButton>() !=
              null &&
          find
              .descendant(
                of: find.byWidget(focused),
                matching: find.text('Back'),
              )
              .evaluate()
              .isNotEmpty;
      expect(
        onBack,
        isTrue,
        reason: 'focus stranded on the removed step-0 button',
      );
      // And Back returns focus to the description field.
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      final backFocused = FocusManager.instance.primaryFocus?.context?.widget;
      expect(
        backFocused != null &&
            tester
                    .element(find.byWidget(backFocused))
                    .findAncestorWidgetOfExactType<EditableText>() !=
                null,
        isTrue,
      );
    });
  });

  group('PIN dialog', () {
    testWidgets('wrong PIN keeps the dialog open with the error', (
      tester,
    ) async {
      String? result;
      var checks = 0;
      await tester.pumpWidget(
        testApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showPinDialog(
                  context: context,
                  title: 'Unlock vm',
                  verify: (pin) {
                    checks++;
                    return pin == '4321' ? null : 'Wrong PIN';
                  },
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '1234');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // Rejected: dialog stays, error is shown so the next attempt is
      // typed immediately (ACC-02 #8).
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Wrong PIN'), findsOneWidget);
      expect(result, isNull);
      expect(checks, 1);
      await tester.enterText(find.byType(TextField).first, '4321');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(result, '4321');
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('autofocus lands in the PIN field', (tester) async {
      await openDialog(
        tester,
        (context) => showPinDialog(context: context, title: 'Unlock vm'),
      );
      final widget = FocusManager.instance.primaryFocus?.context?.widget;
      expect(
        widget != null &&
            tester
                    .element(find.byWidget(widget))
                    .findAncestorWidgetOfExactType<EditableText>() !=
                null,
        isTrue,
      );
    });
  });
  group('ssh connect dialog', () {
    Future<void> openSsh(WidgetTester tester) async {
      await openDialog(
        tester,
        (context) => showSshConnectDialog(
          context,
          backend: FakeVirtualizationBackend(),
          prefs: FakePreferencesRepository(),
          vm: 'vm1',
          confPath: 'vm1.conf',
          sshPort: '2222',
          terminalEmulator: 'xterm',
          // Hermetic keyring: every probe fails fast → the credential
          // section never touches real keyring I/O in the audit.
          secrets: SecretStore(
            runner: (exe, args, {workingDirectory}) async =>
                ProcessResult(0, 1, '', ''),
          ),
        ),
      );
    }

    testWidgets('autofocus lands in the username field', (tester) async {
      await openSsh(tester);
      final widget = FocusManager.instance.primaryFocus?.context?.widget;
      expect(
        widget != null &&
            tester
                    .element(find.byWidget(widget))
                    .findAncestorWidgetOfExactType<EditableText>() !=
                null,
        isTrue,
      );
    });

    testWidgets('Tab traverses fields to the action buttons', (tester) async {
      await openSsh(tester);
      final visited = <FocusNode?>{};
      final start = FocusManager.instance.primaryFocus;
      for (var i = 0; i < 20; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final now = FocusManager.instance.primaryFocus;
        if (identical(now, start) && visited.isNotEmpty) break;
        visited.add(now);
      }
      // username → identity → target/port → Cancel/Test/Connect:
      // the traversal must reach several distinct controls.
      expect(visited.length, greaterThanOrEqualTo(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Esc dismisses without connecting', (tester) async {
      await openSsh(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('size field (resize disk dialog)', () {
    testWidgets('autofocus lands in the amount field', (tester) async {
      await tester.pumpWidget(
        testApp(
          home: Scaffold(
            body: SizeField(
              controller: TextEditingController(text: '32G'),
              label: 'New size',
              autofocus: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final widget = FocusManager.instance.primaryFocus?.context?.widget;
      expect(
        widget != null &&
            tester
                    .element(find.byWidget(widget))
                    .findAncestorWidgetOfExactType<EditableText>() !=
                null,
        isTrue,
      );
    });
  });
}
