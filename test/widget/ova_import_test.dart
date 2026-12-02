import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/create/domain/ovf_descriptor.dart';
import 'package:quickgui/features/create/presentation/import_image.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

class _Harness extends ConsumerWidget {
  const _Harness({required this.ovaPath});

  final String ovaPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ovf = OvfDescriptor.parse(
      '<Envelope><VirtualSystem><Name>test-vm</Name></VirtualSystem></Envelope>',
    );
    return Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () => confirmOvaImport(context, ref, ovaPath, ovf),
          child: const Text('go'),
        ),
      ),
    );
  }
}

void main() {
  late Directory dir;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository prefs;
  late ProviderContainer container;

  setUp(() {
    original = Directory.current;
    dir = Directory.systemTemp.createTempSync('qg-ova-');
    Directory.current = dir;
    backend = FakeVirtualizationBackend();
    prefs = FakePreferencesRepository();
    container = ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        preferencesRepositoryProvider.overrideWithValue(prefs),
        hostProbeProvider.overrideWithValue(FakeHostProbe()..dir = dir.path),
      ],
    );
    addTearDown(container.dispose);
  });

  tearDown(() {
    Directory.current = original;
    dir.deleteSync(recursive: true);
  });

  Future<void> pumpAndImport(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: testApp(home: const _Harness(ovaPath: '/tmp/test.ova')),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
  }

  testWidgets('a successful import shows the backend output', (tester) async {
    // runVmAction projects the envelope's data payload into stdout —
    // the result dialog must show it, not an empty body.
    backend.jsonResponses['ova-import'] = {
      'ok': true,
      'data': {'message': 'imported 2 disks into pool'},
    };
    await pumpAndImport(tester);

    expect(find.text('Virtual machine imported'), findsOneWidget);
    expect(find.textContaining('imported 2 disks'), findsOneWidget);
  });

  testWidgets('a typed backend failure fails the op instead of throwing', (
    tester,
  ) async {
    // ova-import has no legacy fallback — a typed failure must surface
    // as a failed operation + error dialog, never an uncaught
    // AppFailure that leaves the activity entry stuck "running".
    backend.jsonErrors['ova-import'] = const AppFailure(
      AppFailureKind.diskFormat,
      'OVA_INVALID',
      'disk image is corrupt',
    );
    await pumpAndImport(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Error'), findsOneWidget);
    expect(find.textContaining('disk image is corrupt'), findsOneWidget);
    final op = container
        .read(activityProvider)
        .history
        .where((e) => e.target == 'test-vm')
        .lastOrNull;
    expect(op?.status, OperationStatus.failed);
  });
}
