import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/infrastructure/process/process_runner.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';

import '../../support/fakes/fake_preferences_repository.dart';
import '../../support/fakes/fake_process_runner.dart';

void main() {
  late Directory original;
  late Directory sandbox;
  late FakePreferencesRepository prefs;
  late ProviderContainer container;

  setUp(() {
    original = Directory.current;
    sandbox = Directory.systemTemp.createTempSync('qg-wd-');
    prefs = FakePreferencesRepository();
    container = ProviderContainer(
      overrides: [preferencesRepositoryProvider.overrideWithValue(prefs)],
    );
  });

  tearDown(() {
    container.dispose();
    Directory.current = original;
    if (sandbox.existsSync()) sandbox.deleteSync(recursive: true);
  });

  test('initial state is the process cwd', () {
    expect(container.read(workingDirectoryProvider), Directory.current.path);
  });

  test('apply updates state without persisting the pref or touching cwd', () {
    container.read(workingDirectoryProvider.notifier).apply(sandbox.path);
    expect(container.read(workingDirectoryProvider), sandbox.path);
    // The process cwd is deliberately left alone — spawns carry the
    // directory explicitly, so nothing needs the ambient cwd anymore.
    expect(Directory.current.path, original.path);
    expect(prefs.store.containsKey(prefWorkingDirectory), isFalse);
  });

  test('set persists the pref and applies', () async {
    await container.read(workingDirectoryProvider.notifier).set(sandbox.path);
    expect(container.read(workingDirectoryProvider), sandbox.path);
    expect(Directory.current.path, original.path);
    expect(prefs.store[prefWorkingDirectory], sandbox.path);
  });

  test('set stores the canonical path for a picked symlink', () async {
    final real = Directory('${sandbox.path}/real')..createSync();
    final link = Link('${sandbox.path}/alias')..createSync(real.path);
    await container.read(workingDirectoryProvider.notifier).set(link.path);
    expect(container.read(workingDirectoryProvider), real.path);
    expect(prefs.store[prefWorkingDirectory], real.path);
  });

  // QGUI-M-005: the cwd can be deleted under the process (tmp purges,
  // external cleanup) — reads must degrade to an empty root instead of
  // throwing PathNotFoundException, and apply() recovers at the state
  // level without needing the (broken) cwd at all.
  test('deleted cwd degrades to empty root and apply() recovers state', () {
    final gone = Directory.systemTemp.createTempSync('qg-wd-gone-');
    Directory.current = gone;
    gone.deleteSync();
    final c = ProviderContainer(
      overrides: [preferencesRepositoryProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    expect(c.read(workingDirectoryProvider), '');
    c.read(workingDirectoryProvider.notifier).apply(sandbox.path);
    expect(c.read(workingDirectoryProvider), sandbox.path);
  });

  // Spawned processes carry the chosen directory explicitly: the
  // runner decorates with the provider value, and a per-call override
  // always wins (QGUI-M-005).
  test(
    'runner injects the working dir and honours per-call override',
    () async {
      final inner = FakeProcessRunner();
      inner.results['ls'] = ProcessResult(0, 0, '', '');
      final runner = WorkingDirectoryRunner(inner, () => sandbox.path);
      await runner.run('ls', []);
      await runner.run('ls', [], workingDirectory: '/other');
      expect(inner.workingDirs, [sandbox.path, '/other']);
    },
  );
}
