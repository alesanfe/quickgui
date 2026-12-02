import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/application/ports/automation_backend.dart';
import 'package:quickgui/features/automation/domain/automation_run.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../../support/fakes/fake_automation_backend.dart';
import '../../../support/fakes/fake_preferences_repository.dart';

/// AUT-DISC: discovery must stay cheap — single-flight scans,
/// terminal-verdict caching and bounded pools are asserted by
/// counting engine processes, not wall-clock time.
void main() {
  late Directory workDir;
  late ProviderContainer container;
  late _CountingBackend backend;

  AutomationController ctl() =>
      container.read(automationControllerProvider.notifier);

  AutomationUiState ui() => container.read(automationControllerProvider);

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('aut-disc-');
    backend = _CountingBackend();
    container = ProviderContainer(
      overrides: [
        automationBackendProvider.overrideWithValue(backend),
        preferencesRepositoryProvider.overrideWithValue(
          FakePreferencesRepository(),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await workDir.delete(recursive: true);
    });
  });

  /// Creates [n] VM dirs under the workdir.
  Future<void> vmDirs(int n) async {
    for (var i = 0; i < n; i++) {
      await Directory('${workDir.path}/vm$i').create(recursive: true);
    }
  }

  AutomationRunSummary summary({
    String runId = 'run-1',
    String status = 'running',
    String opId = 'op-1',
    String updatedAt = '2026-11-22T10:00:00Z',
  }) => AutomationRunSummary(
    runId: runId,
    vmDir: '${workDir.path}/vm0',
    status: status,
    opId: opId,
    updatedAt: updatedAt,
  );

  test('single-flight: concurrent triggers collapse into one scan', () async {
    await vmDirs(2);
    backend.listGate = Completer<void>();
    // First scan parks inside listRuns; the second request must wait
    // and coalesce into exactly one follow-up — never overlap.
    final first = ctl().discoverRuns(workDir.path);
    await pumpEventQueue();
    final second = ctl().discoverRuns(workDir.path);
    final third = ctl().discoverRuns(workDir.path);
    backend.listGate!.complete();
    await Future.wait([first, second, third]);
    // 2 dirs × (scan1 + one coalesced scan2) — never 3 scans.
    expect(backend.listCalls, 4);
  });

  test(
    'terminal journal verdicts are cached — zero status() next scan',
    () async {
      await vmDirs(1);
      backend.runs = [summary()];
      backend.statusResult = const AutomationOpStatus(
        id: 'op-1',
        state: 'completed',
      );
      await ctl().discoverRuns(workDir.path);
      expect(backend.statusCalls, 1);
      expect(ui().externalRuns.single.journalState, 'completed');
      await ctl().discoverRuns(workDir.path);
      // Same identity (opId+updatedAt) → verdict is sticky, free.
      expect(backend.statusCalls, 1);
      expect(ui().externalRuns.single.journalState, 'completed');
    },
  );

  test('completed summaries skip status() entirely', () async {
    await vmDirs(1);
    backend.runs = [summary(status: 'completed')];
    await ctl().discoverRuns(workDir.path);
    expect(backend.statusCalls, 0);
  });

  test('runs without opId are listed but never polled', () async {
    await vmDirs(1);
    backend.runs = [summary(opId: '')];
    await ctl().discoverRuns(workDir.path);
    expect(backend.statusCalls, 0);
    expect(ui().externalRuns, hasLength(1));
  });

  test(
    'live runs are re-polled every scan (non-terminal not cached)',
    () async {
      await vmDirs(1);
      backend.runs = [summary()];
      backend.statusResult = const AutomationOpStatus(
        id: 'op-1',
        state: 'running',
      );
      await ctl().discoverRuns(workDir.path);
      await ctl().discoverRuns(workDir.path);
      expect(backend.statusCalls, 2);
    },
  );

  test('a state.json update (new updatedAt) forces a fresh verdict', () async {
    await vmDirs(1);
    backend.runs = [summary()];
    backend.statusResult = const AutomationOpStatus(
      id: 'op-1',
      state: 'completed',
    );
    await ctl().discoverRuns(workDir.path);
    backend.runs = [summary(updatedAt: '2026-11-22T10:30:00Z')];
    backend.statusResult = const AutomationOpStatus(
      id: 'op-1',
      state: 'failed',
    );
    await ctl().discoverRuns(workDir.path);
    expect(backend.statusCalls, 2);
    expect(ui().externalRuns.single.journalState, 'failed');
  });

  test('one failing VM dir does not hide the others', () async {
    await vmDirs(3);
    backend.failDirs.add('${workDir.path}/vm1');
    backend.runs = [summary()];
    await ctl().discoverRuns(workDir.path);
    // vm0 + vm2 listed (2 runs), vm1 failed → partial flag set.
    expect(ui().externalRuns, hasLength(2));
    expect(ui().discoveryFailures, 1);
  });

  test('empty workdir yields an empty list, not an error', () async {
    await ctl().discoverRuns(workDir.path);
    expect(ui().externalRuns, isEmpty);
    expect(ui().discoveryFailures, 0);
  });

  test('hidden runs stay filtered; showHiddenRuns restores them', () async {
    await vmDirs(1);
    backend.runs = [summary()];
    await ctl().discoverRuns(workDir.path);
    expect(ui().externalRuns, hasLength(1));
    await ctl().hideExternalRun(ui().externalRuns.single);
    expect(ui().externalRuns, isEmpty);
    expect(ui().hiddenRunKeys, hasLength(1));
    // Rescan with the run still hidden → stays filtered.
    await ctl().discoverRuns(workDir.path);
    expect(ui().externalRuns, isEmpty);
    // Unhide → the rescan surfaces it again (evidence untouched).
    await ctl().showHiddenRuns();
    expect(ui().hiddenRunKeys, isEmpty);
    expect(ui().externalRuns, hasLength(1));
  });

  test('adaptive delay backs off while scans change nothing', () async {
    await vmDirs(1);
    backend.runs = [summary()];
    // First scan always "changes" (empty → found) → stays at 30 s.
    await ctl().discoverRuns(workDir.path);
    var delay = ctl().discoveryDelay;
    expect(delay.inSeconds, inInclusiveRange(27, 33));
    // Second identical scan → idle 1 → ~60 s.
    await ctl().discoverRuns(workDir.path);
    delay = ctl().discoveryDelay;
    expect(delay.inSeconds, inInclusiveRange(54, 66));
    // Third → idle 2 → ~120 s ceiling.
    await ctl().discoverRuns(workDir.path);
    delay = ctl().discoveryDelay;
    expect(delay.inSeconds, inInclusiveRange(108, 132));
    // A changed snapshot resets the backoff to the fast interval.
    backend.runs = [summary(runId: 'run-2')];
    await ctl().discoverRuns(workDir.path);
    delay = ctl().discoveryDelay;
    expect(delay.inSeconds, inInclusiveRange(27, 33));
  });

  test('manual refresh resets the adaptive backoff', () async {
    await vmDirs(1);
    backend.runs = [summary()];
    await ctl().discoverRuns(workDir.path);
    await ctl().discoverRuns(workDir.path);
    await ctl().discoverRuns(workDir.path);
    expect(ctl().discoveryDelay.inSeconds, greaterThan(60));
    await ctl().discoverRuns(workDir.path, manual: true);
    expect(ctl().discoveryDelay.inSeconds, lessThan(40));
  });

  test(
    'engine-emitted terminal journalState costs zero status() calls',
    () async {
      await vmDirs(1);
      // New-engine payloads carry the journal verdict inline — failed
      // and cancelled runs no longer pay the extra poll the gap
      // documented (AUT-DISC-003b).
      backend.runs = [
        summary(status: 'failed').copyWith(journalState: 'failed'),
        summary(
          runId: 'run-2',
          status: 'cancelled',
        ).copyWith(journalState: 'cancelled'),
        summary(runId: 'run-3').copyWith(journalState: 'completed'),
      ];
      await ctl().discoverRuns(workDir.path);
      expect(backend.statusCalls, 0);
      expect(ui().externalRuns.map((s) => s.journalState), [
        'failed',
        'cancelled',
        'completed',
      ]);
      // The verdicts seeded the cache: a follow-up scan whose payload
      // dropped journalState (mixed engine fleet) still avoids polls.
      backend.runs = [
        summary(status: 'failed'),
        summary(runId: 'run-2', status: 'cancelled'),
        summary(runId: 'run-3'),
      ];
      await ctl().discoverRuns(workDir.path);
      expect(backend.statusCalls, 0);
      expect(ui().externalRuns.first.journalState, 'failed');
    },
  );

  test('non-terminal journalState still polls status()', () async {
    await vmDirs(1);
    backend.runs = [summary().copyWith(journalState: 'running')];
    backend.statusResult = const AutomationOpStatus(
      id: 'op-1',
      state: 'running',
    );
    await ctl().discoverRuns(workDir.path);
    expect(backend.statusCalls, 1);
    expect(ui().externalRuns.single.journalState, 'running');
  });

  test('failed status on an old engine polls once, then caches', () async {
    await vmDirs(1);
    // Pre-journalState payload: status='failed' isn't isTerminal, so
    // the first scan pays one status() — the verdict then sticks.
    backend.runs = [summary(status: 'failed')];
    backend.statusResult = const AutomationOpStatus(
      id: 'op-1',
      state: 'failed',
    );
    await ctl().discoverRuns(workDir.path);
    expect(backend.statusCalls, 1);
    expect(ui().externalRuns.single.journalState, 'failed');
    await ctl().discoverRuns(workDir.path);
    expect(backend.statusCalls, 1);
  });

  test('switching workdir drops cached journal verdicts', () async {
    await vmDirs(1);
    backend.runs = [summary()];
    backend.statusResult = const AutomationOpStatus(
      id: 'op-1',
      state: 'completed',
    );
    await ctl().discoverRuns(workDir.path);
    expect(backend.statusCalls, 1);
    // Same dir → cache hit, no new status() call.
    await ctl().discoverRuns(workDir.path);
    expect(backend.statusCalls, 1);
    // New workdir → cache cleared → one fresh verdict.
    final other = await Directory.systemTemp.createTemp('aut-disc2-');
    addTearDown(() => other.delete(recursive: true));
    await Directory('${other.path}/vmX').create(recursive: true);
    backend.runs = [
      summary().copyWith(vmDir: '${other.path}/vmX', runId: 'run-9'),
    ];
    await ctl().discoverRuns(other.path);
    expect(backend.statusCalls, 2);
  });

  test('a throwing status() counts as a miss — no zone leak', () async {
    // The 3 s status poll runs _pollStatus unawaited — a propagating
    // throw would escape the zone on EVERY tick. refreshStatus shares
    // the same path, so driving it asserts the guard directly.
    final local = ProviderContainer(
      overrides: [
        automationBackendProvider.overrideWithValue(_ThrowingStatusBackend()),
        preferencesRepositoryProvider.overrideWithValue(
          FakePreferencesRepository(),
        ),
      ],
    );
    addTearDown(local.dispose);
    final run = AutomationRun()
      ..opId = 'op-1'
      ..vmDir = workDir.path
      ..status = AutomationRunStatus.running;
    await local.read(automationControllerProvider.notifier).refreshStatus(run);
  });
}

/// status() always throws — the transport-dead case the poll must
/// degrade to a counted miss instead of propagating.
class _ThrowingStatusBackend extends FakeAutomationBackend {
  @override
  Future<AutomationOpStatus?> status(String vmDir, String opId) async {
    throw StateError('transport dead');
  }
}

/// Backend that counts engine processes and can park listRuns on a
/// gate — the assertions are about HOW MANY spawns happen, which is
/// the cost model the redesign targets.
class _CountingBackend extends FakeAutomationBackend {
  int listCalls = 0;
  int statusCalls = 0;
  Completer<void>? listGate;
  final Set<String> failDirs = {};

  @override
  Future<List<AutomationRunSummary>> listRuns(String vmDir) async {
    listCalls++;
    calls.add('listRuns:$vmDir');
    final gate = listGate;
    if (gate != null) await gate.future;
    if (failDirs.contains(vmDir)) throw StateError('boom');
    return [for (final r in runs) r.copyWith(vmDir: vmDir)];
  }

  @override
  Future<AutomationOpStatus?> status(String vmDir, String operationId) async {
    statusCalls++;
    calls.add('status:$vmDir:$operationId');
    return statusResult;
  }
}
