import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/application/ports/automation_backend.dart';
import 'package:quickgui/features/automation/presentation/automation_page.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_automation_backend.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/harness/test_app.dart';

/// AUT-DISC widget coverage: the found-runs card must render
/// discovered summaries, surface partial-scan failures honestly and
/// stay usable under aggressive text scaling. Scans themselves are
/// driven inside `runAsync` — real directory IO never completes in
/// the test's FakeAsync zone.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory workDir;
  late Completer<String> workDirGate;

  AutomationUiState ui(WidgetTester t) =>
      ProviderScope.containerOf(t.element(find.byType(AutomationPage)))
          .read(automationControllerProvider);

  AutomationController ctl(WidgetTester t) =>
      ProviderScope.containerOf(t.element(find.byType(AutomationPage)))
          .read(automationControllerProvider.notifier);

  /// Pumps the page with the workdir gated on [workDirGate] — the
  /// gate never completes, so the page's own listener never fires a
  /// competing scan; tests drive discoverRuns via [scanRuns].
  Future<void> pumpPage(
    WidgetTester t,
    FakeAutomationBackend backend, {
    TextScaler? textScaler,
  }) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          automationBackendProvider.overrideWithValue(backend),
          automationAvailableProvider.overrideWith((ref) async => true),
          automationWorkDirProvider.overrideWith((ref) => workDirGate.future),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
          osCatalogueProvider.overrideWithValue(
            Future.value([
              OperatingSystem('Test OS', 'testos')
                ..versions.add(Version('1.0')),
            ]),
          ),
          osIconsProvider.overrideWithValue(const {}),
        ],
        child: testApp(
          home: textScaler == null
              ? const AutomationPage()
              : MediaQuery(
                  data: MediaQueryData(textScaler: textScaler),
                  child: const AutomationPage(),
                ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  /// Drives discoverRuns inside runAsync — the scan's real
  /// directory IO only completes on the real event loop. The
  /// workdir gate stays pending forever so the page's own listener
  /// never fires a competing scan.
  Future<void> scanRuns(WidgetTester t) async {
    await t.runAsync(() => ctl(t).discoverRuns(workDir.path));
    await t.pump();
    await t.pumpAndSettle();
  }

  /// The card sits at the end of the page's ListView — below the
  /// fold on the default test surface. Scroll it into view; its
  /// Column builds eagerly so `skipOffstage: false` then finds the
  /// row actions too.
  Future<void> revealCard(WidgetTester t) async {
    await t.scrollUntilVisible(
      find.text('Runs found on this machine'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
  }

  AutomationRunSummary extRun({
    String runId = 'run-1',
    String status = 'running',
    String profile = 'alpine-dev.toml',
    String origin = 'cli',
    bool resumable = true,
  }) => AutomationRunSummary(
    runId: runId,
    vmDir: '${workDir.path}/vm0',
    status: status,
    profile: profile,
    origin: origin,
    opId: 'op-$runId',
    resumable: resumable,
    completedIndex: 3,
    currentStep: 'verify',
    updatedAt: '2026-11-22T10:00:00Z',
    provider: 'quickprovision',
  );

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('aut-ext-');
    workDirGate = Completer<String>();
    addTearDown(() => workDir.delete(recursive: true));
  });

  Future<void> vmDirs(int n) async {
    for (var i = 0; i < n; i++) {
      await Directory('${workDir.path}/vm$i').create(recursive: true);
    }
  }

  testWidgets('found-runs card renders summaries with actions', (t) async {
    final backend = FakeAutomationBackend()
      ..runs = [
        extRun(),
        extRun(
          runId: 'run-2',
          status: 'completed',
          profile: 'debian-ci.toml',
          resumable: false,
        ),
      ];
    // A single VM dir: the fake returns the whole `runs` list per
    // dir, so extra dirs would duplicate every row.
    await t.runAsync(() => vmDirs(1));
    await pumpPage(t, backend);
    await scanRuns(t);
    await revealCard(t);

    expect(find.text('Runs found on this machine'), findsOneWidget);
    expect(find.text('alpine-dev.toml'), findsOneWidget);
    expect(find.text('debian-ci.toml'), findsOneWidget);
    // Status/journal/origin/step detail line.
    expect(find.textContaining('running'), findsWidgets);
    expect(find.textContaining('journal:'), findsNothing);
    // Row actions + card-level refresh (built eagerly, may sit
    // below the fold inside the card's Column).
    expect(find.byTooltip('Scan again'), findsOneWidget);
    expect(
      find.byTooltip('Poll run status', skipOffstage: false),
      findsNWidgets(2),
    );
    expect(find.byTooltip('Hide run', skipOffstage: false), findsNWidgets(2));
    // Resume renders only for the resumable run — the completed
    // one doesn't offer a dead action.
    expect(find.text('Resume', skipOffstage: false), findsOneWidget);
    // Two runs → the free-text filter appears.
    expect(find.text('Filter runs…'), findsOneWidget);
    // State reached the provider, not just the widget tree.
    expect(ui(t).externalRuns, hasLength(2));
  });

  testWidgets('partial scan failure shows the incomplete-list note', (t) async {
    final backend = _FlakyBackend()
      ..failDirs.add('${workDir.path}/vm1')
      ..runs = [extRun()];
    await t.runAsync(() => vmDirs(3));
    await pumpPage(t, backend);
    await scanRuns(t);
    await revealCard(t);

    expect(find.text('Runs found on this machine'), findsOneWidget);
    expect(find.textContaining('could not be inspected'), findsOneWidget);
    expect(find.textContaining('1 VM folder'), findsOneWidget);
    // The healthy dirs still listed their runs — partial, not empty.
    expect(find.text('alpine-dev.toml'), findsOneWidget);
    expect(ui(t).discoveryFailures, 1);
  });

  testWidgets('page stays legible at 2.0 text scale', (t) async {
    // 2048×1536 @2x ≈ 1024×768 logical — the smallest realistic
    // desktop surface with maximum accessibility text.
    t.view.physicalSize = const Size(2048, 1536);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await pumpPage(
      t,
      FakeAutomationBackend(),
      textScaler: const TextScaler.linear(2.0),
    );
    // Overflow throws inside the test — reaching these assertions
    // means the form laid out without hitting a RenderFlex error.
    expect(find.text('Operating system'), findsOneWidget);
    expect(find.text('Preview plan'), findsOneWidget);
    expect(find.text('Start automation run'), findsOneWidget);
  });

  testWidgets('a rejecting workdir provider cannot leak timer errors', (
    t,
  ) async {
    var failWorkdir = false;
    final backend = FakeAutomationBackend()..runs = [extRun()];
    await t.runAsync(() => vmDirs(1));
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          automationBackendProvider.overrideWithValue(backend),
          automationAvailableProvider.overrideWith((ref) async => true),
          // Healthy at first (card builds + scans run); flips to an
          // erroring future once failWorkdir is set + refreshed.
          automationWorkDirProvider.overrideWith(
            (ref) => failWorkdir
                ? Future<String>.error(StateError('workdir probe'))
                : workDirGate.future,
          ),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
          osCatalogueProvider.overrideWithValue(
            Future.value([
              OperatingSystem('Test OS', 'testos')
                ..versions.add(Version('1.0')),
            ]),
          ),
          osIconsProvider.overrideWithValue(const {}),
        ],
        child: testApp(home: const AutomationPage()),
      ),
    );
    workDirGate.complete(workDir.path);
    await t.pumpAndSettle();
    await scanRuns(t);
    // Builds _ExternalRunsCard → initState arms the rescan timer.
    await revealCard(t);
    // Fail the provider: the page's ref.listen consumes the AsyncError
    // state; the timer's scan gets it via ref.read(provider.future) —
    // the unawaited scan future must swallow it, not leak to the zone.
    failWorkdir = true;
    final container = ProviderScope.containerOf(
      t.element(find.byType(AutomationPage)),
    );
    // Re-resolve the provider — the body's new future rejects; the
    // refresh future itself is consumed here so it cannot leak.
    unawaited(
      Future<void>.value(container.refresh(automationWorkDirProvider))
          .catchError((Object _) {}),
    );
    // The adaptive delay may be up to ~132s after earlier scans —
    // pump past the max so the rescan timer definitely fires.
    await t.pump(const Duration(seconds: 200));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}

/// Backend whose listRuns fails for chosen dirs — exercises the
/// AUT-DISC-007 partial-failure path end to end. Only `vm0` carries
/// runs so row counts stay exact across the 3-dir scan.
class _FlakyBackend extends FakeAutomationBackend {
  final Set<String> failDirs = {};

  @override
  Future<List<AutomationRunSummary>> listRuns(String vmDir) async {
    calls.add('listRuns:$vmDir');
    if (failDirs.contains(vmDir)) throw StateError('permission denied');
    return vmDir.endsWith('vm0') ? runs : const [];
  }
}
