import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/downloads/providers/download_tasks_provider.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';

import '../../../support/fakes/fake_host_probe.dart';
import '../../../support/fakes/fake_preferences_repository.dart';
import '../../../support/fakes/fake_process.dart';
import '../../../support/fakes/fake_virtualization_backend.dart';

void main() {
  late Directory directory;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeProcess process;
  late ProviderContainer container;

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-download-tasks-');
    Directory.current = directory;
    backend = FakeVirtualizationBackend()..downloadProcess = FakeProcess();
    process = backend.downloadProcess!;
    preferences = FakePreferencesRepository();
    container = ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        hostProbeProvider.overrideWithValue(FakeHostProbe()),
        preferencesRepositoryProvider.overrideWithValue(preferences),
      ],
    );
    addTearDown(container.dispose);
  });

  tearDown(() {
    Directory.current = original;
    directory.deleteSync(recursive: true);
  });

  /// The task body is fire-and-forget inside the provider; real event
  /// loop delays let its awaits complete (plain test zone, not FakeAsync).
  Future<void> drain([int times = 4]) async {
    for (var i = 0; i < times; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
  }

  /// Polls the activity history until a matching entry lands — the
  /// gated startAfter chain is several async hops deep, so a fixed
  /// drain count is a load-sensitive guess.
  Future<void> untilHistory(
    ProviderContainer c,
    bool Function(OperationHistoryEntry) test,
  ) async {
    for (var i = 0; i < 60; i++) {
      if (c.read(activityProvider).history.any(test)) return;
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    fail('history never gained the expected entry');
  }

  test('streams curl progress, succeeds and records history', () async {
    final op = container
        .read(downloadTasksProvider)
        .start(os: 'ubuntu', release: '24.04');
    expect(op.target, 'ubuntu-24.04');
    await drain();
    expect(backend.downloadCalls, [
      ['ubuntu', '24.04', ''],
    ]);
    // Dispatch transitions the op to running immediately — a spawn
    // stalled on a slow mirror must never look unstarted.
    expect(op.state, isA<OperationRunning<Object?>>());

    process.emitErr(' 42.5% more\n');
    await drain(1);
    final running = op.state as OperationRunning<Object?>;
    expect(running.progress, closeTo(0.425, 0.001));

    File('${directory.path}/ubuntu-24.04.conf')
        .writeAsStringSync('guest_os="linux"\n');
    process.finish(0);
    await drain();

    expect(op.state, isA<OperationSucceeded<Object?>>());
    expect(preferences.store[prefNewlyInstalledVms], contains('ubuntu-24.04'));
    expect(preferences.store[prefDownloadHistory], isNotEmpty);
  });

  test('applies customConf to the generated .conf on success', () async {
    File('${directory.path}/ubuntu-24.04.conf')
        .writeAsStringSync('guest_os="linux"\nram="4G"\n');
    container
        .read(downloadTasksProvider)
        .start(
          os: 'ubuntu',
          release: '24.04',
          configuration: {'ram': '8G', 'cpu_cores': '4'},
        );
    await drain();
    process.finish(0);
    await drain();

    final written = File('${directory.path}/ubuntu-24.04.conf')
        .readAsStringSync();
    expect(written, contains('ram="8G"'));
    expect(written, contains('cpu_cores="4"'));
  });

  test(
    'firmware and acceleration preferences are written into new machines',
    () async {
      // QGUI-P1-065: the preference wins over quickget's generated
      // default — that is precisely what "preferred" means.
      preferences.store[prefDefaultFirmware] = 'legacy';
      preferences.store[prefDefaultAcceleration] = 'tcg';
      File('${directory.path}/ubuntu-24.04.conf')
          .writeAsStringSync('guest_os="linux"\nboot="efi"\n');
      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      await drain();
      process.finish(0);
      await drain();

      final written = File('${directory.path}/ubuntu-24.04.conf')
          .readAsStringSync();
      expect(written, contains('boot="legacy"'));
      expect(written, contains('qemu_accel="tcg"'));
    },
  );

  test('explicit configuration wins over firmware preferences', () async {
    // The per-download configuration is the user's direct intent for
    // this machine — preferences never override it.
    preferences.store[prefDefaultFirmware] = 'legacy';
    File('${directory.path}/ubuntu-24.04.conf')
        .writeAsStringSync('guest_os="linux"\n');
    container
        .read(downloadTasksProvider)
        .start(os: 'ubuntu', release: '24.04', configuration: {'boot': 'efi'});
    await drain();
    process.finish(0);
    await drain();

    final written = File('${directory.path}/ubuntu-24.04.conf')
        .readAsStringSync();
    expect(written, contains('boot="efi"'));
    expect(written, isNot(contains('boot="legacy"')));
  });

  test(
    'auto firmware/acceleration leave the generated conf untouched',
    () async {
      File('${directory.path}/ubuntu-24.04.conf')
          .writeAsStringSync('guest_os="linux"\nboot="efi"\n');
      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      await drain();
      process.finish(0);
      await drain();

      final written = File('${directory.path}/ubuntu-24.04.conf')
          .readAsStringSync();
      expect(written, contains('boot="efi"'));
      expect(written, isNot(contains('qemu_accel')));
    },
  );

  group('download queue (QGUI-P1-065)', () {
    test('downloads beyond the cap stay queued until a slot frees', () async {
      preferences.store[prefMaxConcurrentDownloads] = 1;
      // Two independent fake processes — the backend hands one per spawn.
      final second = FakeProcess();
      backend.downloadProcesses = [process, second];
      File('${directory.path}/ubuntu-24.04.conf')
          .writeAsStringSync('guest_os="linux"\n');
      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      final op2 = container
          .read(downloadTasksProvider)
          .start(os: 'debian', release: '12');
      await drain();

      // First is running, second never spawned — still queued.
      expect(backend.downloadCalls, hasLength(1));
      expect(op2.state, isA<OperationQueued<Object?>>());

      // Finish the first — the slot frees and the second spawns.
      process.finish(0);
      await untilHistory(
        container,
        (e) => e.target == 'ubuntu-24.04' && e.status.name == 'succeeded',
      );
      await drain();
      expect(backend.downloadCalls, hasLength(2));

      second.finish(1); // failure is irrelevant — the dispatch is the point
      await drain();
    });

    test('cancelling a queued download dequeues it immediately', () async {
      preferences.store[prefMaxConcurrentDownloads] = 1;
      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      final op2 = container
          .read(downloadTasksProvider)
          .start(os: 'debian', release: '12');
      await drain();
      expect(backend.downloadCalls, hasLength(1));

      await container.read(activityProvider.notifier).cancel(op2);
      await drain();
      expect(op2.state, isA<OperationCancelled<Object?>>());

      // Freeing the first slot must not resurrect the cancelled one.
      process.finish(0);
      await drain();
      await drain();
      expect(backend.downloadCalls, hasLength(1));
    });

    test('cap zero means unlimited — everything spawns at once', () async {
      preferences.store[prefMaxConcurrentDownloads] = 0;
      final second = FakeProcess();
      backend.downloadProcesses = [process, second];
      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      container.read(downloadTasksProvider).start(os: 'debian', release: '12');
      await drain();
      expect(backend.downloadCalls, hasLength(2));
      process.finish(1);
      second.finish(1);
      await drain();
    });
  });

  test(
    'raising the concurrency cap dispatches queued downloads at once',
    () async {
      // Regression: the pump only re-entered on completions and new
      // enqueues — a cap raised mid-session left the queue waiting for
      // a finish that could be minutes away, with a slot sitting free.
      await container
          .read(uiPreferencesProvider.notifier)
          .setMaxConcurrentDownloads(1);
      final second = FakeProcess();
      backend.downloadProcesses = [process, second];
      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      container.read(downloadTasksProvider).start(os: 'debian', release: '12');
      await drain();
      // Cap 1: only the first dispatch happened.
      expect(backend.downloadCalls, hasLength(1));

      await container
          .read(uiPreferencesProvider.notifier)
          .setMaxConcurrentDownloads(2);
      await drain();
      // The freed slot dispatches the queued download without waiting
      // for the first to finish.
      expect(backend.downloadCalls, hasLength(2));

      process.finish(0);
      second.finish(0);
      await drain();
    },
  );

  group('auto-retry (QGUI-P1-065)', () {
    test(
      'a retryable failure re-dispatches automatically within budget',
      () async {
        preferences.store[prefAutoRetryEnabled] = true;
        preferences.store[prefAutoRetryAttempts] = 2;
        container.read(activityProvider.notifier).autoRetryDelay =
            const Duration(milliseconds: 60);
        final retryProc = FakeProcess();
        backend.downloadProcesses = [process, retryProc];

        container
            .read(downloadTasksProvider)
            .start(os: 'ubuntu', release: '24.04');
        await drain();
        process.emitErr('dial tcp: lookup example.com: no such host\n');
        process.finish(6);
        // One short drain — enough to record the failure, well short
        // of the 60 ms backoff.
        await drain(1);

        // The original failure is recorded as retryable — no second
        // spawn yet, the backoff has not elapsed.
        final entry = container
            .read(activityProvider)
            .history
            .firstWhere((e) => e.kind == OperationKind.download);
        expect(entry.retryable, isTrue);
        expect(backend.downloadCalls, hasLength(1));

        // Past the backoff, the retry dispatches by itself.
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await drain();
        expect(backend.downloadCalls, hasLength(2));

        retryProc.finish(6);
        await drain();
      },
    );

    test('auto-retry off by default — failures wait for the user', () async {
      final retryProc = FakeProcess();
      backend.downloadProcesses = [process, retryProc];
      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      await drain();
      process.emitErr('dial tcp: lookup example.com: no such host\n');
      process.finish(6);
      await drain();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await drain();
      expect(backend.downloadCalls, hasLength(1));
    });

    test('the attempts budget is honoured — no infinite retry loop', () async {
      preferences.store[prefAutoRetryEnabled] = true;
      preferences.store[prefAutoRetryAttempts] = 2;
      container.read(activityProvider.notifier).autoRetryDelay = const Duration(
        milliseconds: 40,
      );
      final second = FakeProcess();
      final third = FakeProcess();
      backend.downloadProcesses = [process, second, third];

      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      await drain();
      process.emitErr('dial tcp: no such host\n');
      process.finish(6);
      await drain();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await drain();
      expect(backend.downloadCalls, hasLength(2));

      // The retry fails too — budget (2 total) is now exhausted.
      second.emitErr('dial tcp: no such host\n');
      second.finish(6);
      await drain();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await drain();
      expect(backend.downloadCalls, hasLength(2));
    });

    test('disabling auto-retry mid-flight stops pending timers', () async {
      // Regression: the dispatch must re-read the policy at fire time —
      // a user who turns the feature off while a backoff timer is
      // pending means "stop retrying", and the timer must not inherit
      // the scheduling-moment policy.
      await container
          .read(uiPreferencesProvider.notifier)
          .setAutoRetryEnabled(true);
      await container
          .read(uiPreferencesProvider.notifier)
          .setAutoRetryAttempts(2);
      container.read(activityProvider.notifier).autoRetryDelay = const Duration(
        milliseconds: 90,
      );
      final retryProc = FakeProcess();
      backend.downloadProcesses = [process, retryProc];

      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      await drain();
      process.emitErr('dial tcp: no such host\n');
      process.finish(6);
      await drain(1);

      // The user regrets it before the backoff elapses.
      await container
          .read(uiPreferencesProvider.notifier)
          .setAutoRetryEnabled(false);

      await Future<void>.delayed(const Duration(milliseconds: 200));
      await drain();
      expect(backend.downloadCalls, hasLength(1));
    });

    test('shrinking the attempts budget mid-flight stops the chain', () async {
      // Regression: a tightened budget must apply to timers already
      // scheduled — otherwise the setting lies about the ceiling.
      await container
          .read(uiPreferencesProvider.notifier)
          .setAutoRetryEnabled(true);
      await container
          .read(uiPreferencesProvider.notifier)
          .setAutoRetryAttempts(2);
      container.read(activityProvider.notifier).autoRetryDelay = const Duration(
        milliseconds: 40,
      );
      final second = FakeProcess();
      final third = FakeProcess();
      backend.downloadProcesses = [process, second, third];

      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      await drain();
      process.emitErr('dial tcp: no such host\n');
      process.finish(6);
      await drain();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await drain();
      expect(backend.downloadCalls, hasLength(2));

      // The retry is in flight when the user cuts the budget to 1.
      await container
          .read(uiPreferencesProvider.notifier)
          .setAutoRetryAttempts(1);
      second.emitErr('dial tcp: no such host\n');
      second.finish(6);
      await drain();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await drain();
      expect(backend.downloadCalls, hasLength(2));
    });
  });

  test(
    'a manual retry inside the backoff window never forks the chain',
    () async {
      // Regression: the original failure's timer stayed armed while
      // the manual retry ran — when the manual retry failed, the
      // original timer still fired, forking the chain into two
      // racing retry series that drained the budget twice.
      await container
          .read(uiPreferencesProvider.notifier)
          .setAutoRetryEnabled(true);
      await container
          .read(uiPreferencesProvider.notifier)
          .setAutoRetryAttempts(4);
      container.read(activityProvider.notifier).autoRetryDelay = const Duration(
        milliseconds: 120,
      );
      final manual = FakeProcess();
      final continuation = FakeProcess();
      backend.downloadProcesses = [process, manual, continuation];

      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04');
      await drain();
      process.emitErr('dial tcp: no such hostXXX1');
      process.finish(6);
      await drain(1);

      // The user retries manually well inside the 120 ms backoff.
      final failed = container
          .read(activityProvider)
          .history
          .firstWhere((e) => e.kind == OperationKind.download);
      container.read(downloadTasksProvider).retryDownload(failed);
      await drain();
      expect(backend.downloadCalls, hasLength(2));

      // The manual retry fails fast — long before the original
      // timer fires. Its own failure schedules the next attempt.
      manual.emitErr('dial tcp: no such hostXXX2');
      manual.finish(6);
      await drain();

      // Past every backoff window: exactly ONE continuation may
      // fire — the chain must progress linearly, never fork.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await drain();
      expect(backend.downloadCalls, hasLength(3));

      continuation.finish(6);
      await drain();
    },
  );

  test('operation target carries the edition slug', () async {
    // Museum machines share one "vom-latest" release — the edition is
    // the only thing distinguishing 395 operations in Activity.
    File('${directory.path}/xv6.conf').writeAsStringSync('guest_os="linux"\n');
    final op = container
        .read(downloadTasksProvider)
        .start(os: 'vom', release: 'latest', edition: 'xv6');
    expect(op.target, 'vom-latest-xv6');
    await drain();
    process.finish(0);
    await drain();
    expect(op.state, isA<OperationSucceeded<Object?>>());
  });

  test('a non-zero exit fails the op and keeps output', () async {
    final op = container
        .read(downloadTasksProvider)
        .start(os: 'ubuntu', release: '24.04');
    await drain();
    process.emitErr('curl: (22) The requested URL returned error: 404');
    process.finish(22);
    await drain();

    final failed = op.state as OperationFailed<Object?>;
    // E10: the raw exit code becomes a stable classified code; the
    // full output still survives in the tile's detail buffer.
    expect(failed.code, 'DOWNLOAD_EXIT_22');
    expect(failed.retryable, isFalse);
    expect(op.output, contains('error: 404'));
  });

  test('cancel kills the process and lands in cancelled', () async {
    final op = container
        .read(downloadTasksProvider)
        .start(os: 'ubuntu', release: '24.04');
    await drain();
    await container.read(activityProvider.notifier).cancel(op);
    await drain();

    expect(process.killed, isTrue);
    expect(op.state, isA<OperationCancelled<Object?>>());
  });

  test('a backend start failure lands in the failed state', () async {
    backend.downloadError = StateError('quickget missing');
    final op = container
        .read(downloadTasksProvider)
        .start(os: 'ubuntu', release: '24.04');
    await drain();

    final failed = op.state as OperationFailed<Object?>;
    expect(failed.code, 'download.failed');
    // P0-035: the tile message is presented user-facing text, never
    // the raw exception; the technical detail rides the output
    // channel (empty process output here, so the exception is it).
    expect(failed.message, isNot(contains('quickget missing')));
    expect(op.output, contains('quickget missing'));
  });

  test('download history stays capped instead of growing forever', () async {
    preferences.store[prefDownloadHistory] = List<String>.generate(
      150,
      (i) => 'old-$i — 2020-01-01T00:00:00.000',
    );
    final op = container
        .read(downloadTasksProvider)
        .start(os: 'ubuntu', release: '24.04');
    await drain(1);
    File('${directory.path}/ubuntu-24.04.conf')
        .writeAsStringSync('guest_os="linux"\n');
    process.finish(0);
    await drain();

    expect(op.state, isA<OperationSucceeded<Object?>>());
    final history = preferences.store[prefDownloadHistory]! as List;
    expect(history, hasLength(100));
    expect(history.last, startsWith('ubuntu-24.04'));
  });

  test('edition downloads resolve the edition-qualified conf name', () async {
    // quickget names the conf after its VM dir: <os>-<release>[-<edition>].conf.
    // With an edition the bare '<os>-<release>.conf' never exists — the
    // lookup must try the edition-qualified name BEFORE falling back to
    // "newest .conf", or a newer unrelated conf steals the pick and the
    // customConf/history land on the wrong VM.
    final op = container
        .read(downloadTasksProvider)
        .start(
          os: 'ubuntu',
          release: '24.04',
          edition: 'pro',
          configuration: {'cpu_cores': '4'},
        );
    await drain();
    final conf = File('${directory.path}/ubuntu-24.04-pro.conf')
      ..writeAsStringSync('guest_os="linux"\n');
    // A newer unrelated .conf — without the edition-aware lookup the
    // mtime fallback picks THIS file instead.
    final decoy = File('${directory.path}/zzz-decoy.conf')
      ..writeAsStringSync('guest_os="linux"\n');
    decoy.setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));
    process.finish(0);
    await drain();

    expect(op.state, isA<OperationSucceeded<Object?>>());
    expect(
      preferences.store[prefNewlyInstalledVms],
      contains('ubuntu-24.04-pro'),
    );
    expect(conf.readAsStringSync(), contains('cpu_cores="4"'));
    expect(decoy.readAsStringSync(), isNot(contains('cpu_cores')));
  });

  test('concurrent downloads do not lose newly-installed entries', () async {
    // The post-download persist is a read-modify-write on
    // prefNewlyInstalledVms — two downloads finishing together both
    // read the pre-write set and the later writer drops the earlier
    // VM. The persist block must be serialized per DownloadTasks.
    final gated = _NiGatedPrefs();
    final c = ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        preferencesRepositoryProvider.overrideWithValue(gated),
      ],
    );
    addTearDown(c.dispose);

    File('${directory.path}/ubuntu-24.04.conf')
        .writeAsStringSync('guest_os="linux"\n');
    c.read(downloadTasksProvider).start(os: 'ubuntu', release: '24.04');
    await drain();
    process.finish(0);
    await drain(6); // tail 1 parks inside the gated set()

    // Second download while the first persist is still parked.
    backend.downloadProcess = FakeProcess();
    final process2 = backend.downloadProcess!;
    File('${directory.path}/debian-12.conf')
        .writeAsStringSync('guest_os="linux"\n');
    c.read(downloadTasksProvider).start(os: 'debian', release: '12');
    await drain();
    process2.finish(0);
    await drain(6); // tail 2 reads the still-empty set, then parks too

    gated.niGate.complete();
    await drain(8);

    final installed = gated.store[prefNewlyInstalledVms]! as List<Object?>;
    expect(installed, containsAll(['ubuntu-24.04', 'debian-12']));
  });

  test('startAfter starts the machine through the gate on success', () async {
    backend.jsonResponses['start'] = const {'success': true};
    container
        .read(downloadTasksProvider)
        .start(os: 'ubuntu', release: '24.04', startAfter: true);
    File('${directory.path}/ubuntu-24.04.conf')
        .writeAsStringSync('guest_os="linux"\nram="1G"\n');
    process.finish(0);
    await drain(8);

    // The download succeeded and a follow-up start reached the backend.
    expect(backend.jsonCalls.where((c) => c.first == 'start'), isNotEmpty);
    await untilHistory(container, (e) => e.kind == OperationKind.start);
    final startOps = container
        .read(activityProvider)
        .history
        .where((o) => o.kind == OperationKind.start);
    expect(startOps.first.status, OperationStatus.succeeded);
  });

  test('startAfter surfaces a gate block in the activity feed', () async {
    backend.inventoryResult = VmInventory({
      for (final n in ['a', 'b', 'c', 'd'])
        n: {'vm': n, 'state': 'running', 'ram': '4G'},
    });
    backend.jsonResponses['start'] = const {'success': true};
    container
        .read(downloadTasksProvider)
        .start(os: 'ubuntu', release: '24.04', startAfter: true);
    File('${directory.path}/ubuntu-24.04.conf')
        .writeAsStringSync('guest_os="linux"\nram="1G"\n');
    process.finish(0);
    await drain(8);

    // Cap saturated: the start never reaches the backend and the op
    // reports the block.
    expect(backend.jsonCalls.where((c) => c.first == 'start'), isEmpty);
    await untilHistory(container, (e) => e.kind == OperationKind.start);
    final startOps = container
        .read(activityProvider)
        .history
        .where((o) => o.kind == OperationKind.start);
    expect(startOps.first.status, OperationStatus.failed);
    expect(startOps.first.failureCode, 'vm.start_blocked');
  });

  test('no startAfter means no start op after the download', () async {
    backend.jsonResponses['start'] = const {'success': true};
    container.read(downloadTasksProvider).start(os: 'ubuntu', release: '24.04');
    File('${directory.path}/ubuntu-24.04.conf')
        .writeAsStringSync('guest_os="linux"\n');
    process.finish(0);
    await drain(8);

    expect(backend.jsonCalls.where((c) => c.first == 'start'), isEmpty);
    expect(
      container
          .read(activityProvider)
          .history
          .where((o) => o.kind == OperationKind.start),
      isEmpty,
    );
  });

  test(
    'transient failures classify retryable with a structured spec',
    () async {
      final op = container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04', edition: 'server');
      await drain();
      process.emitErr('dial tcp: lookup example.com: no such host\n');
      process.finish(6);
      await drain();

      final failed = op.state as OperationFailed<Object?>;
      expect(failed.code, 'DOWNLOAD_NETWORK');
      expect(failed.retryable, isTrue);
      // The history row carries the bounded summary, not the raw blob.
      expect(failed.message, contains('network error'));

      final spec = op.retrySpec;
      expect(spec, isNotNull);
      expect(spec!.command, 'quickget');
      expect(spec.parameters!['os'], 'ubuntu');
      expect(spec.parameters!['release'], '24.04');
      expect(spec.parameters!['edition'], 'server');
      expect(spec.idempotent, isTrue);
    },
  );

  test('deterministic failures stay non-retryable', () async {
    final op = container
        .read(downloadTasksProvider)
        .start(os: 'ubuntu', release: '24.04');
    await drain();
    process.emitErr('download failed: HTTP 404\n');
    process.finish(1);
    await drain();

    final failed = op.state as OperationFailed<Object?>;
    expect(failed.code, 'DOWNLOAD_HTTP_404');
    expect(failed.retryable, isFalse);
  });

  test(
    'retryDownload re-enters the flow with the original parameters',
    () async {
      container
          .read(downloadTasksProvider)
          .start(os: 'ubuntu', release: '24.04', edition: 'server');
      await drain();
      process.emitErr('dial tcp: lookup example.com: no such host\n');
      process.finish(6);
      await drain();

      final entry = container
          .read(activityProvider)
          .history
          .firstWhere((e) => e.kind == OperationKind.download);
      expect(entry.retryable, isTrue);

      // The retry spawns a fresh quickget for the same request.
      final retryProcess = FakeProcess();
      backend.downloadProcess = retryProcess;
      container.read(downloadTasksProvider).retryDownload(entry);
      await drain();
      expect(backend.downloadCalls, [
        ['ubuntu', '24.04', 'server'],
        ['ubuntu', '24.04', 'server'],
      ]);

      // Completion of the retry reconciles the original failure.
      File('${directory.path}/ubuntu-24.04-server.conf')
          .writeAsStringSync('guest_os="linux"\n');
      retryProcess.finish(0);
      await drain(8);
      await untilHistory(
        container,
        (e) => e.id == entry.id && e.lifecycle == OperationLifecycle.recovered,
      );
    },
  );
}

/// Parks only the prefNewlyInstalledVms write so a test can hold one
/// download's persist mid-flight while a second download runs its own.
class _NiGatedPrefs extends FakePreferencesRepository {
  final niGate = Completer<void>();

  @override
  Future<void> set(String key, Object? value) async {
    if (key == prefNewlyInstalledVms) await niGate.future;
    await super.set(key, value);
  }
}
