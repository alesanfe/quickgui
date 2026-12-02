import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/presentation/shared/ssh_connect_dialog.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';

import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// `probeSsh` stays in flight until the test completes the completer —
/// the only way to drive the dialog through the mid-probe states the
/// race fix targets.
class _GatedSshBackend extends FakeVirtualizationBackend {
  final probeGates = <Completer<ProcResult>>[];

  @override
  Future<ProcResult> probeSsh({
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  }) {
    final c = Completer<ProcResult>();
    probeGates.add(c);
    return c.future;
  }
}

Widget _launcher(void Function(BuildContext) go) {
  return ProviderScope(
    child: testApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => go(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

void _openSshDialog(BuildContext context, _GatedSshBackend backend) {
  showSshConnectDialog(
    context,
    backend: backend,
    prefs: FakePreferencesRepository(),
    vm: 'vm1',
    confPath: 'vm1.conf',
    sshPort: '2222',
    terminalEmulator: 'xterm',
    // Hermetic keyring — no real `secret-tool` I/O in tests.
    secrets: SecretStore(
      runner: (exe, args, {workingDirectory}) async =>
          ProcessResult(0, 1, '', ''),
    ),
  );
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  testWidgets('closing the dialog mid-probe drops the verdict', (tester) async {
    final backend = _GatedSshBackend();
    await tester.pumpWidget(_launcher((c) => _openSshDialog(c, backend)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Test'));
    await tester.pump(); // probe enters flight, gate opens
    expect(backend.probeGates, hasLength(1));

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    // The verdict arrives after dismissal — it must be discarded
    // silently: no setState-after-dispose, no orphan snackbar.
    backend.probeGates.single.complete(const ProcResult(0, 'ok', ''));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('Test is single-flight while a probe runs', (tester) async {
    final backend = _GatedSshBackend();
    await tester.pumpWidget(_launcher((c) => _openSshDialog(c, backend)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Test'));
    await tester.pump();
    // A second tap hits the disabled button — no second probe.
    await tester.tap(find.text('Test'));
    await tester.pump();
    expect(backend.probeGates, hasLength(1));

    backend.probeGates.single.complete(const ProcResult(0, '', ''));
    await tester.pumpAndSettle();
    expect(find.text('Connection and credentials accepted'), findsOneWidget);

    // And the verdict re-arms the button for a fresh probe.
    await tester.tap(find.text('Test'));
    await tester.pump();
    expect(backend.probeGates, hasLength(2));
  });

  testWidgets('editing inputs mid-probe supersedes the verdict', (
    tester,
  ) async {
    final backend = _GatedSshBackend();
    await tester.pumpWidget(_launcher((c) => _openSshDialog(c, backend)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Test'));
    await tester.pump();
    expect(backend.probeGates, hasLength(1));

    // User edits the username while the probe is in flight — the
    // in-flight verdict no longer describes what's on screen.
    await tester.enterText(find.byType(TextField).first, 'otheruser');
    await tester.pump();

    backend.probeGates.single.complete(const ProcResult(0, 'ok', ''));
    await tester.pumpAndSettle();
    expect(find.text('Connection and credentials accepted'), findsNothing);
    expect(tester.takeException(), isNull);

    // The button is armed again — the superseded probe freed its slot.
    await tester.tap(find.text('Test'));
    await tester.pump();
    expect(backend.probeGates, hasLength(2));
  });

  testWidgets('a failing probe after dismissal is harmless', (tester) async {
    final backend = _GatedSshBackend();
    await tester.pumpWidget(_launcher((c) => _openSshDialog(c, backend)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Test'));
    await tester.pump();

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    backend.probeGates.single.complete(const ProcResult(28, '', 'refused'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a throwing probe after dismissal is harmless', (tester) async {
    final backend = _GatedSshBackend();
    await tester.pumpWidget(_launcher((c) => _openSshDialog(c, backend)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Test'));
    await tester.pump();

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    backend.probeGates.single.completeError(StateError('backend gone'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
