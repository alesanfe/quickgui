// BUG-001/PERF-002: the Machines Manager list must stay virtualized —
// with hundreds of VMs only visible rows (plus scroll cache) are
// built. Before the fix every row was an eager ListView child, so
// 1 000 machines meant 1 000 ListTiles + provider subscriptions.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  const vmCount = 250;
  late Directory directory;
  late Directory original;

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-vlist-');
    Directory.current = directory;
    for (var i = 0; i < vmCount; i++) {
      final name = 'vm-${i.toString().padLeft(3, '0')}';
      File('${directory.path}/$name.conf')
          .writeAsStringSync('guest_os="linux"\nram="2G"\ndisk_size="16G"\n');
    }
  });
  tearDown(() {
    Directory.current = original;
    directory.deleteSync(recursive: true);
  });

  testWidgets('only visible rows are built for a large inventory', (
    tester,
  ) async {
    final backend = FakeVirtualizationBackend()
      ..vms = [
        for (var i = 0; i < vmCount; i++) 'vm-${i.toString().padLeft(3, '0')}',
      ]
      ..capabilities = {'capabilities': <String, dynamic>{}};
    final preferences = FakePreferencesRepository()
      ..store[prefWorkingDirectory] = directory.path;
    final host = FakeHostProbe()..dir = directory.path;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          osIconsProvider.overrideWithValue({}),
        ],
        child: testApp(home: const Manager()),
      ),
    );
    await tester.pumpAndSettle();

    // Every row carries exactly one favourite toggle — counting them
    // counts built rows, not inventory size.
    final builtRows = find.byIcon(Icons.star_border).evaluate().length;
    expect(
      builtRows,
      lessThan(60),
      reason:
          'expected virtualization — got $builtRows built rows '
          'for $vmCount machines at ${tester.view.physicalSize}',
    );
    // The tail of the inventory is not built until scrolled to.
    expect(find.text('vm-249'), findsNothing);

    // Scrolling to the bottom must still reach every VM —
    // virtualization must not drop entries.
    var reached = false;
    for (var i = 0; i < 60 && !reached; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -900));
      await tester.pumpAndSettle();
      reached = find.text('vm-249').evaluate().isNotEmpty;
    }
    expect(reached, isTrue, reason: 'vm-249 unreachable after scrolling');
    expect(find.text('vm-249'), findsWidgets);
  });
}
