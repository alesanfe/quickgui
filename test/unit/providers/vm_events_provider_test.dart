import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/features/notifications/providers/notification_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../support/fakes/fake_host_probe.dart';
import '../../support/fakes/fake_preferences_repository.dart';

String _ev(int seq, String type, {String vm = 'vm1'}) =>
    '{"seq":$seq,"ts":"2026-01-01T00:00:0${seq}Z","event":"$type",'
    '"vm":"$vm","pid":42}';

void main() {
  late Directory dir;
  late Directory original;
  late FakePreferencesRepository prefs;
  late FakeHostProbe host;
  late File journal;

  LibraryMachine machine({String pool = ''}) => LibraryMachine(
    name: 'vm1',
    confPath: p.join(pool.isEmpty ? dir.path : pool, 'vm1', 'vm1.conf'),
    state: 'running',
    values: const {},
    pool: pool,
  );

  ProviderContainer container({String pool = ''}) => ProviderContainer(
    overrides: [
      preferencesRepositoryProvider.overrideWithValue(prefs),
      hostProbeProvider.overrideWithValue(host),
      vmLibraryProvider.overrideWith((_) async => [machine(pool: pool)]),
    ],
  );

  setUp(() {
    original = Directory.current;
    dir = Directory.systemTemp.createTempSync('qg-vmevents-');
    Directory.current = dir;
    prefs = FakePreferencesRepository();
    host = FakeHostProbe()..dir = dir.path;
    Directory(p.join(dir.path, 'vm1')).createSync();
    journal = File(p.join(dir.path, 'vm1', 'vm1.events.jsonl'));
  });

  tearDown(() {
    Directory.current = original;
    dir.deleteSync(recursive: true);
  });

  /// Subscribes to [vmEventsProvider] and collects emitted seqs for
  /// [ms]. Returns the collected seqs.
  Future<List<int>> collect(ProviderContainer c, [int ms = 400]) async {
    final seqs = <int>[];
    final sub = c.listen(vmEventsProvider, (_, next) {
      final e = next.asData?.value;
      if (e != null) seqs.add(e.seq);
    });
    addTearDown(sub.close);
    await Future<void>.delayed(Duration(milliseconds: ms));
    return seqs;
  }

  /// Condition-based variant of [collect] for positive expectations:
  /// waits until every seq in [want] has been observed, bounded by a
  /// generous timeout. Fixed windows are not a synchronization
  /// guarantee under full-suite load — file-watch delivery and the
  /// provider's async init hops compete with a dozen other isolates.
  Future<List<int>> collectUntil(
    ProviderContainer c,
    List<int> want, {
    int timeoutMs = 15000,
  }) async {
    final seqs = <int>[];
    final sub = c.listen(vmEventsProvider, (_, next) {
      final e = next.asData?.value;
      if (e != null) seqs.add(e.seq);
    });
    addTearDown(sub.close);
    final sw = Stopwatch()..start();
    while (!want.every(seqs.contains) && sw.elapsedMilliseconds < timeoutMs) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return seqs;
  }

  Map<String, int> storedCursors() {
    final raw = prefs.store[prefVmEventCursors];
    if (raw is! String) return const {};
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    return {for (final e in decoded.entries) '${e.key}': e.value as int};
  }

  /// Cursor flushes are fire-and-forget in the provider: poll the
  /// observable end state instead of sleeping a fixed beat. Under
  /// full-suite load a 200 ms sleep is not a synchronization
  /// guarantee (the flush future may not even have started), and when
  /// the flush lands quickly the fixed beat only wastes time.
  Future<void> waitForCursor(String path, int seq) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < const Duration(seconds: 5)) {
      if ((storedCursors()[path] ?? -1) >= seq) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail(
      'cursor for $path never reached $seq — stored: ${storedCursors()[path]}',
    );
  }

  test('a persisted cursor suppresses journal history', () async {
    // The consumer already surfaced seqs 1-3 last session — a restart
    // must not replay them as fresh notifications.
    journal.writeAsStringSync(
      '${_ev(1, 'vm.started')}\n${_ev(2, 'vm.paused')}\n${_ev(3, 'vm.stopped')}\n',
    );
    prefs.store[prefVmEventCursors] = jsonEncode({journal.path: 3});

    final c = container();
    addTearDown(c.dispose);
    expect(await collect(c), isEmpty);
  });

  test('first sight of a journal skips its pre-existing history', () async {
    // No cursor on record: the journal predates this consumer — its
    // history is not news and must not notify on first run.
    journal.writeAsStringSync(
      '${_ev(1, 'vm.started')}\n${_ev(2, 'vm.crashed')}\n',
    );

    final c = container();
    addTearDown(c.dispose);
    expect(await collect(c), isEmpty);
  });

  test('live appends emit and advance the persisted cursor', () async {
    // Cursor preloaded at 0: the journal is never "first sight", so
    // emission depends only on seq > cursor and cannot race provider
    // initialisation. (First-sight suppression is timing-sensitive by
    // design and has its own dedicated tests above.)
    prefs.store[prefVmEventCursors] = jsonEncode({journal.path: 0});
    final c = container();
    addTearDown(c.dispose);

    journal.writeAsStringSync(
      '${_ev(2, 'vm.stopped')}\n',
      mode: FileMode.append,
      flush: true,
    );
    expect(await collectUntil(c, [2]), [2]);
    await waitForCursor(journal.path, 2);
    expect(storedCursors()[journal.path], 2);
  });

  test('a restart resumes from the persisted cursor', () async {
    // Same determinism preloading as the sibling test: seqs above the
    // cursor emit regardless of when provider init finishes.
    prefs.store[prefVmEventCursors] = jsonEncode({journal.path: 0});
    final c1 = container();
    journal.writeAsStringSync(
      '${_ev(2, 'vm.stopped')}\n',
      mode: FileMode.append,
      flush: true,
    );
    expect(await collectUntil(c1, [2]), [2]);
    await waitForCursor(journal.path, 2);
    c1.dispose();

    // "Restart": new container, same prefs — only seqs above the
    // persisted cursor may surface. The replay path covers seq 3
    // whether it landed before or after the new watch starts.
    journal.writeAsStringSync(
      '${_ev(3, 'vm.started')}\n',
      mode: FileMode.append,
      flush: true,
    );
    final c2 = container();
    addTearDown(c2.dispose);
    expect(await collectUntil(c2, [3]), [3]);
  });

  /// Registers [extra] as a library pool dir (STO-04) and returns a
  /// container whose library lists [machine] under that pool.
  ProviderContainer pooledContainer(Directory extra) {
    prefs.store[prefExtraLibraryDirs] = jsonEncode([extra.path]);
    return container(pool: extra.path);
  }

  test('a pooled VM journal is tailed from its own pool', () async {
    // STO-04: the journal lives under the VM's pool dir, not the
    // primary working dir — live events must still surface.
    final extra = Directory(p.join(dir.path, 'extra-pool'))..createSync();
    Directory(p.join(extra.path, 'vm1')).createSync();
    final pooledJournal = File(p.join(extra.path, 'vm1', 'vm1.events.jsonl'));
    pooledJournal.writeAsStringSync('${_ev(1, 'vm.started')}\n');

    final c = pooledContainer(extra);
    addTearDown(c.dispose);
    expect(await collect(c, 300), isEmpty);

    pooledJournal.writeAsStringSync(
      '${_ev(2, 'vm.stopped')}\n',
      mode: FileMode.append,
      flush: true,
    );
    expect(await collect(c, 500), [2]);
  });

  test('vmRecentIssuesProvider counts issues under the VM pool', () async {
    final extra = Directory(p.join(dir.path, 'extra-pool'))..createSync();
    Directory(p.join(extra.path, 'vm1')).createSync();
    final ts = DateTime.now().toUtc().toIso8601String();
    File(p.join(extra.path, 'vm1', 'vm1.events.jsonl')).writeAsStringSync(
      '{"seq":1,"ts":"$ts","event":"vm.crashed","vm":"vm1","pid":42}\n',
    );

    final c = pooledContainer(extra);
    addTearDown(c.dispose);
    expect(await c.read(vmRecentIssuesProvider('vm1').future), 1);
  });

  test(
    'vmEventJournalProvider replays the journal under the VM pool',
    () async {
      final extra = Directory(p.join(dir.path, 'extra-pool'))..createSync();
      Directory(p.join(extra.path, 'vm1')).createSync();
      File(p.join(extra.path, 'vm1', 'vm1.events.jsonl'))
          .writeAsStringSync('${_ev(1, 'vm.started')}\n');

      final c = pooledContainer(extra);
      addTearDown(c.dispose);
      final seqs = <int>[];
      final sub = c.listen(vmEventJournalProvider('vm1'), (_, next) {
        final e = next.asData?.value;
        if (e != null) seqs.add(e.seq);
      });
      addTearDown(sub.close);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(seqs, contains(1));
    },
  );
}
