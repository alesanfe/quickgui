import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_process.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  String entry({
    required String kind,
    required String status,
    String target = 'vm',
    bool retryable = false,
    String code = 'X',
    String? retrySpec,
  }) {
    // Timestamps must stay inside the ACT-001 retention window —
    // fixed dates eventually age out and the entries never restore.
    final end = DateTime.now().toUtc();
    final start = end.subtract(const Duration(minutes: 5));
    var r = retryable ? ',"retryable":true,"failureCode":"$code"' : '';
    if (!retryable && code != 'X') r = ',"failureCode":"$code"';
    if (retrySpec != null) r += ',"retrySpec":$retrySpec';
    return '{"kind":"$kind","target":"$target","startedAt":'
        '"${start.toIso8601String()}","completedAt":'
        '"${end.toIso8601String()}","status":"$status",'
        '"message":"m"$r}';
  }

  Future<void> pump(
    WidgetTester tester,
    FakePreferencesRepository prefs,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesRepositoryProvider.overrideWithValue(prefs)],
        child: testApp(home: const ActivityPage()),
      ),
    );
    // Let the async history restore finish.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  testWidgets('tabs filter history by status', (tester) async {
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        entry(kind: 'start', status: 'succeeded', target: 'ok-vm'),
        entry(kind: 'stop', status: 'failed', target: 'bad-vm'),
        entry(kind: 'delete', status: 'cancelled', target: 'gone-vm'),
      ];
    await pump(tester, prefs);

    // All tab: three entries visible.
    expect(find.textContaining('ok-vm'), findsOneWidget);
    expect(find.textContaining('bad-vm'), findsOneWidget);
    expect(find.textContaining('gone-vm'), findsOneWidget);

    await tester.tap(find.text('Failed (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('bad-vm'), findsOneWidget);
    expect(find.textContaining('ok-vm'), findsNothing);

    await tester.tap(find.text('Cancelled (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('gone-vm'), findsOneWidget);
    expect(find.textContaining('bad-vm'), findsNothing);
  });

  testWidgets('kind filter narrows entries', (tester) async {
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        entry(kind: 'start', status: 'succeeded', target: 'a'),
        entry(kind: 'delete', status: 'succeeded', target: 'b'),
      ];
    await pump(tester, prefs);

    await tester.tap(find.text('Type'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Delete — b'), findsOneWidget);
    expect(find.textContaining('Start — a'), findsNothing);
  });

  testWidgets('retryable-only filter hides plain failures', (tester) async {
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        entry(kind: 'start', status: 'failed', target: 'hard'),
        entry(
          kind: 'stop',
          status: 'failed',
          target: 'soft',
          retryable: true,
          code: 'BACKEND_TIMEOUT',
        ),
      ];
    await pump(tester, prefs);

    await tester.tap(find.text('Retryable only'));
    await tester.pumpAndSettle();
    expect(find.textContaining('soft'), findsOneWidget);
    expect(find.textContaining('hard'), findsNothing);
    expect(find.textContaining('BACKEND_TIMEOUT'), findsOneWidget);
  });

  testWidgets('empty filtered state explains filters', (tester) async {
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        entry(kind: 'start', status: 'succeeded', target: 'a'),
      ];
    await pump(tester, prefs);

    await tester.tap(find.text('Failed'));
    await tester.pumpAndSettle();
    expect(
      find.text('No operations match the current filters.'),
      findsOneWidget,
    );
  });

  testWidgets('failure origin filter narrows by classified origin', (
    tester,
  ) async {
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        entry(
          kind: 'download',
          status: 'failed',
          target: 'net-vm',
          retryable: true,
          code: 'DOWNLOAD_NETWORK',
        ),
        entry(
          kind: 'download',
          status: 'failed',
          target: 'space-vm',
          code: 'DOWNLOAD_NO_SPACE',
        ),
      ];
    await pump(tester, prefs);

    // The chip only appears when classifiable origins exist.
    expect(find.text('Failure origin'), findsOneWidget);
    await tester.tap(find.text('Failure origin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Network').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('net-vm'), findsOneWidget);
    expect(find.textContaining('space-vm'), findsNothing);
  });

  testWidgets('paused visuals freeze the list while operations continue', (
    tester,
  ) async {
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        entry(kind: 'start', status: 'succeeded', target: 'frozen-vm'),
      ];
    await pump(tester, prefs);
    expect(find.textContaining('frozen-vm'), findsOneWidget);

    await tester.tap(find.byTooltip('Pause visual updates'));
    await tester.pumpAndSettle();
    expect(find.text('Visual updates paused'), findsOneWidget);

    // Operations keep completing underneath: record a new failure
    // through the real controller — the frozen view must not show it.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ActivityPage)),
    );
    container
        .read(activityProvider.notifier)
        .record(
          OperationKind.start,
          'live-vm',
          success: false,
          message: 'm',
          failureCode: 'X',
        );
    await tester.pump();
    expect(find.textContaining('live-vm'), findsNothing);
    expect(find.textContaining('frozen-vm'), findsOneWidget);

    // The banner reports the completion that landed underneath.
    expect(
      find.textContaining('operation(s) finished while paused'),
      findsOneWidget,
    );

    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(find.textContaining('live-vm'), findsOneWidget);
    expect(find.text('Visual updates paused'), findsNothing);
  });

  testWidgets('retry preview shows exactly what will run; cancel aborts', (
    tester,
  ) async {
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        entry(
          kind: 'start',
          status: 'failed',
          target: 'retry-vm',
          retryable: true,
          code: 'BACKEND_TIMEOUT',
          retrySpec: '{"command":"start","arguments":["--vm","retry-vm.conf"]}',
        ),
      ];
    await pump(tester, prefs);

    await tester.tap(find.byTooltip('Retry'));
    await tester.pumpAndSettle();

    // The dialog exposes the exact backend invocation before running.
    expect(find.textContaining('This will be attempt'), findsOneWidget);
    expect(
      find.text('start --vm retry-vm.conf', findRichText: true),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This will be attempt'), findsNothing);
    // The entry stays put — no retry was dispatched.
    expect(find.textContaining('retry-vm'), findsOneWidget);
  });

  testWidgets('download retry re-enters the download flow on confirm', (
    tester,
  ) async {
    final backend = FakeVirtualizationBackend()
      ..downloadProcess = FakeProcess();
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        entry(
          kind: 'download',
          status: 'failed',
          target: 'ubuntu-24.04',
          retryable: true,
          code: 'DOWNLOAD_NETWORK',
          retrySpec:
              '{"command":"quickget","arguments":["ubuntu","24.04"],'
              '"parameters":{"os":"ubuntu","release":"24.04",'
              '"directory":"."},"idempotent":true}',
        ),
      ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesRepositoryProvider.overrideWithValue(prefs),
          backendProvider.overrideWithValue(backend),
        ],
        child: testApp(home: const ActivityPage()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Retry'));
    await tester.pumpAndSettle();
    // The transparency dialog shows the quickget invocation.
    expect(
      find.text('quickget ubuntu 24.04', findRichText: true),
      findsOneWidget,
    );

    await tester.tap(find.text('Retry'));
    // Bounded pumps — the retried download renders indeterminate
    // progress, so pumpAndSettle would never converge.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The flow re-entered with the original parameters — not a bare
    // backend command.
    expect(backend.downloadCalls, [
      ['ubuntu', '24.04', ''],
    ]);
  });

  testWidgets('a pending cancellation disables the cancel action itself', (
    tester,
  ) async {
    // QGUI-P0-032 phase boundary: "requested" ≠ "cancelled" — while the
    // termination is still in flight the cancel affordance must not
    // stay live, because a second tap cannot do anything the first did
    // not. The download's fake process ignores termination, so the
    // cancelling state is observable instead of flashing past.
    final proc = FakeProcess()..hangOnTerminate = true;
    final backend = FakeVirtualizationBackend()..downloadProcess = proc;
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        entry(
          kind: 'download',
          status: 'failed',
          target: 'ubuntu-24.04',
          retryable: true,
          code: 'DOWNLOAD_NETWORK',
          retrySpec:
              '{"command":"quickget","arguments":["ubuntu","24.04"],'
              '"parameters":{"os":"ubuntu","release":"24.04",'
              '"directory":"."},"idempotent":true}',
        ),
      ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesRepositoryProvider.overrideWithValue(prefs),
          backendProvider.overrideWithValue(backend),
        ],
        child: testApp(home: const ActivityPage()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    // Re-enter the flow so a live download op exists.
    await tester.tap(find.byTooltip('Retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Cancel it — the process never dies, so the op sits in the
    // cancelling boundary state.
    await tester.tap(find.byTooltip('Cancel'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // The pending state is visible and the action is inert. (The
    // button's own label is a tooltip — LabeledIconButton renders
    // icon-only — so the visible state text is the status chip.)
    expect(find.text('Cancelling'), findsWidgets);
    final cancelButton = tester.widget<LabeledIconButton>(
      find.widgetWithIcon(LabeledIconButton, Icons.cancel_outlined),
    );
    expect(
      cancelButton.onPressed,
      isNull,
      reason:
          'an already-requested cancellation is an incompatible '
          'action — the affordance must disable, not silently no-op',
    );
  });

  testWidgets('a long history virtualizes instead of realizing every tile', (
    tester,
  ) async {
    // QGUI-P0-059: the retention cap is user-configurable into the
    // thousands — the history sliver must build lazily. 80 entries in
    // a small window put most of them below the fold; a plain ListView
    // would still realize all of them, the sliver must not.
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        for (var i = 0; i < 80; i++)
          entry(kind: 'start', status: 'succeeded', target: 'vm-$i'),
      ];
    await pump(tester, prefs);

    // Only the entries near the fold are realized — a plain ListView
    // would have all 80 vm targets in the tree regardless of scroll
    // position. (Order-agnostic on purpose: the virtualization proof
    // is the count, not which end is visible.)
    int realized() {
      var count = 0;
      for (var i = 0; i < 80; i++) {
        if (find
            .textContaining('vm-$i', skipOffstage: false)
            .evaluate()
            .isNotEmpty) {
          count++;
        }
      }
      return count;
    }

    expect(realized(), lessThan(30));

    // The rest still scroll into existence lazily — after jumping to
    // the end the realized window has moved, not grown to the full 80.
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(realized(), lessThan(30));
    // And the bottom of the list is genuinely reachable: whichever
    // extreme of the history was off-screen at the top is on-screen
    // now (the history order decides which one — either way, one of
    // them flipped).
    final firstAtStart = find.textContaining('vm-0').evaluate().isNotEmpty;
    final lastAtStart = find.textContaining('vm-79').evaluate().isNotEmpty;
    expect(firstAtStart != lastAtStart, isTrue);
  });
}
