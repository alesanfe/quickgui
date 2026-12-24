import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/application/ports/automation_backend.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/presentation/automation_page.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_preferences_repository.dart';
import '../support/harness/test_app.dart';

/// AUT-TST-005: widget-level coverage of the run card — steps,
/// provisioning ops, checks, evidence inventory and the reconfigure
/// action — driven by a scripted JSONL stream through a fake backend.
class _FakeProc implements RunningProc {
  _FakeProc(this.lines);

  final List<String> lines;
  final _out = StreamController<List<int>>();
  final _err = StreamController<List<int>>();
  final _exit = Completer<int>();

  @override
  Stream<List<int>> get stdout => _out.stream;
  @override
  Stream<List<int>> get stderr => _err.stream;
  @override
  Future<int> get exitCode => _exit.future;
  @override
  bool kill() {
    if (!_exit.isCompleted) _exit.complete(137);
    return true;
  }

  @override
  Future<void> terminate({Duration grace = const Duration(seconds: 3)}) async {
    kill();
  }

  void emit() {
    for (final l in lines) {
      _out.add(utf8.encode('$l\n'));
    }
    unawaited(_out.close());
    unawaited(_err.close());
    // exitCode must lag the stream: the controller marks a run failed
    // when the process exits before a terminal event folds — a real
    // engine always emits run.completed first.
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 50),
        () => _exit.complete(0),
      ),
    );
  }
}

/// In-memory SecretStore — the real one shells out to secret-tool /
/// openssl, which never resolves inside the test's FakeAsync zone.
class _FakeSecrets extends SecretStore {
  @override
  Future<String?> lookup(String profileSlug) async => null;
  @override
  Future<bool> store(String profileSlug, String secret) async => true;
  @override
  Future<void> clear(String profileSlug) async {}
}

class _FakeBackend implements AutomationBackend {
  final List<String> reconfigureCalls = [];
  _FakeProc? lastProc;

  static const script = <String>[
    '{"seq":0,"ts":"2026-01-01T00:00:00Z","event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
    '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","os":"alpine","release":"v3.20","provider":"nocloud-image","steps":["resolve","acquire-image","prepare","launch","wait-ssh","provision","verify","shutdown","seal"]}}',
    '{"seq":2,"event":"step.started","run":"r1","data":{"step":"provision","index":6,"total":9}}',
    '{"seq":3,"event":"provision.file","run":"r1","data":{"destination":"/etc/motd","status":"started","index":1,"total":1}}',
    '{"seq":4,"event":"provision.file","run":"r1","data":{"destination":"/etc/motd","status":"completed","bytes":12}}',
    '{"seq":5,"event":"provision.command","run":"r1","data":{"name":"c1","status":"started","index":1,"total":1,"as":"root"}}',
    '{"seq":6,"event":"provision.command","run":"r1","data":{"name":"c1","status":"completed","rc":0,"as":"root","durationMs":5,"output":"ok"}}',
    '{"seq":7,"event":"step.completed","run":"r1","data":{"step":"provision","index":6,"total":9,"progress":0.66}}',
    '{"seq":8,"event":"verify.result","run":"r1","data":{"name":"ssh-alive","pass":true,"rc":0,"output":""}}',
    '{"seq":9,"event":"artifacts","run":"r1","data":{"directory":"/tmp/art","sealed":true,"files":[{"path":"events.jsonl","type":"event-log","size":100,"sha256":"abc"},{"path":"SHA256SUMS","type":"checksums","size":80}]}}',
    '{"seq":10,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":"/tmp/art"}}',
  ];

  @override
  Future<AutomationValidationResult?> validate(String profilePath) async =>
      null;

  @override
  Future<bool> checkAvailability() async => true;

  @override
  Future<AutomationPlanResult> plan(
    String profilePath, {
    Map<String, String>? environment,
  }) async => const AutomationPlanResult();

  @override
  Future<RunningProc> startRun(
    String profilePath,
    String workDir, {
    Map<String, String>? environment,
  }) async {
    // Emission is deferred: the controller only subscribes inside
    // _wire after startRun returns — emitting here would race the
    // listener attach. The test calls lastProc!.emit() in runAsync.
    return lastProc = _FakeProc(script);
  }

  @override
  Future<RunningProc> startAttachRun(
    String profilePath,
    String workDir,
    String attachTarget, {
    Map<String, String>? environment,
  }) => throw UnimplementedError();

  @override
  Future<RunningProc> resumeRun(
    String vmDir, {
    Map<String, String>? environment,
  }) => throw UnimplementedError();

  @override
  Future<RunningProc> reconfigureRun(
    String profilePath,
    String vmDir, {
    Map<String, String>? environment,
    String runId = '',
  }) async {
    reconfigureCalls.add('$profilePath|$vmDir|$runId');
    return _FakeProc(const [])..emit();
  }

  @override
  Future<ProcResult> cancel(String vmDir, String operationId) async =>
      const ProcResult(0, '', '');

  @override
  Future<AutomationOpStatus?> status(String vmDir, String operationId) async =>
      null;

  @override
  Future<List<AutomationRunSummary>> listRuns(String vmDir) async => const [];

  @override
  Future<AutomationIntegrityResult?> verifyArtifacts(
    String artifactsDir,
  ) async => null;
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  testWidgets('run card renders steps, provisioning ops, checks, '
      'evidence and the reconfigure action', (t) async {
    // createSync: real async IO never completes inside testWidgets'
    // FakeAsync zone — synchronous fs calls are the only option here.
    final workDir = Directory.systemTemp.createTempSync('qgui-auto-');
    addTearDown(() => workDir.deleteSync(recursive: true));
    final backend = _FakeBackend();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          automationBackendProvider.overrideWithValue(backend),
          automationAvailableProvider.overrideWith((ref) async => true),
          automationWorkDirProvider.overrideWith((ref) async => workDir.path),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
          automationSecretsProvider.overrideWithValue(_FakeSecrets()),
        ],
        child: testApp(home: const AutomationPage()),
      ),
    );
    await t.pumpAndSettle();

    // Drive a full run through the controller — the fake stream folds
    // into the run card without any real quickprovision process.
    // runAsync: writeProfile does real file IO + chmod, which never
    // completes inside the test's FakeAsync zone.
    final container = ProviderScope.containerOf(
      t.element(find.byType(AutomationPage)),
    );
    await t.runAsync(
      () => container
          .read(automationControllerProvider.notifier)
          .start(
            const AutomationProfile(
              os: 'alpine',
              release: 'v3.20',
              name: 'testvm',
            ),
            workDir.path,
          ),
    );
    // The JSONL stream lives on the real event loop (created inside
    // runAsync) — emit and let it flush there, then settle frames.
    await t.runAsync(() async {
      backend.lastProc?.emit();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pumpAndSettle();

    // Run identity + lifecycle.
    expect(find.textContaining('testvm'), findsWidgets);
    expect(find.text('Event log'), findsOneWidget);
    // Provisioning section: file + command lifecycle rows.
    expect(find.text('Provisioning'), findsOneWidget);
    expect(find.text('/etc/motd'), findsOneWidget);
    expect(find.text('c1'), findsOneWidget);
    // Checks section with the passing verify result.
    expect(find.text('Checks'), findsOneWidget);
    expect(find.text('ssh-alive'), findsOneWidget);
    // Evidence browser: sealed badge + artifact rows.
    expect(find.text('Evidence'), findsOneWidget);
    expect(find.text('events.jsonl'), findsWidgets);
    expect(find.text('SHA256SUMS'), findsWidgets);
    // Terminal actions: reconfigure + machines + new run.
    expect(find.text('Re-apply provisioning'), findsOneWidget);
    expect(find.text('Open in Machines'), findsOneWidget);
    expect(find.text('New run'), findsOneWidget);
  });

  testWidgets('reconfigure confirm dialog launches the engine call', (t) async {
    // createSync: real async IO never completes inside testWidgets'
    // FakeAsync zone — synchronous fs calls are the only option here.
    final workDir = Directory.systemTemp.createTempSync('qgui-auto-');
    addTearDown(() => workDir.deleteSync(recursive: true));
    final backend = _FakeBackend();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          automationBackendProvider.overrideWithValue(backend),
          automationAvailableProvider.overrideWith((ref) async => true),
          automationWorkDirProvider.overrideWith((ref) async => workDir.path),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
          automationSecretsProvider.overrideWithValue(_FakeSecrets()),
        ],
        child: testApp(home: const AutomationPage()),
      ),
    );
    await t.pumpAndSettle();
    final container = ProviderScope.containerOf(
      t.element(find.byType(AutomationPage)),
    );
    await t.runAsync(
      () => container
          .read(automationControllerProvider.notifier)
          .start(
            const AutomationProfile(
              os: 'alpine',
              release: 'v3.20',
              name: 'testvm',
            ),
            workDir.path,
          ),
    );
    await t.runAsync(() async {
      backend.lastProc?.emit();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pumpAndSettle();

    await t.ensureVisible(find.text('Re-apply provisioning'));
    await t.pumpAndSettle();
    await t.tap(find.text('Re-apply provisioning'));
    await t.pumpAndSettle();
    expect(find.text('Re-apply provisioning?'), findsOneWidget);
    await t.tap(find.text('Re-apply'));
    await t.pumpAndSettle();

    expect(backend.reconfigureCalls, hasLength(1));
    expect(
      backend.reconfigureCalls.single,
      contains('automation-profiles/testvm.toml'),
    );
    expect(backend.reconfigureCalls.single, contains('/tmp/vm'));
  });
}
