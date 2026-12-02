import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/downloads/providers/download_tasks_provider.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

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

  test('streams curl progress, succeeds and records history', () async {
    final op = container
        .read(downloadTasksProvider)
        .start(os: 'ubuntu', release: '24.04');
    expect(op.target, 'ubuntu-24.04');
    await drain();
    expect(backend.downloadCalls, [
      ['ubuntu', '24.04', ''],
    ]);
    // The op stays queued until the first output chunk marks it running.
    expect(op.state, isA<OperationQueued<Object?>>());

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
    expect(failed.code, 'download.exit_22');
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
    expect(failed.message, contains('quickget missing'));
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
