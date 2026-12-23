// QGUI-P0-020: the verification-boot orchestrator end to end with
// fakes — launch wiring, serial evidence, firmware override restore,
// cancel semantics and the stable-verdict overwrite rule.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/machines/application/boot_verification_runner.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/domain/boot_verification.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

import '../../../support/fakes/fake_virtualization_backend.dart';

/// Programmable monitor/agent behaviour over the stock fake.
class _VerificationBackend extends FakeVirtualizationBackend {
  String monitorStatus = 'running';
  bool monitorAnswers = true;
  bool agentReady = false;

  @override
  Future<ProcResult> monitorCommand(String target, String command) async {
    if (!monitorAnswers) return const ProcResult(1, '', 'gone');
    return ProcResult(0, 'VM status: $monitorStatus', '');
  }

  @override
  Future<GuestExecResult?> guestExec(
    String confPath,
    List<String> argv, {
    bool shell = false,
  }) async {
    if (!agentReady) {
      throw StateError('agent_not_ready');
    }
    return const GuestExecResult({'exit_code': 0});
  }
}

class _FakeChannel implements SerialChannel {
  final controller = StreamController<List<int>>();

  @override
  Stream<List<int>> get bytes => controller.stream;

  @override
  Future<void> close() => controller.close();
}

void main() {
  late Directory tmp;
  late String vmDir;
  late String confPath;
  late _VerificationBackend backend;
  late VmConfigFileStore store;
  late _FakeChannel channel;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vboot_test');
    vmDir = '${tmp.path}/linux-test';
    Directory(vmDir).createSync(recursive: true);
    confPath = '${tmp.path}/linux-test.conf';
    File(confPath).writeAsStringSync('guest_os="linux"\nram="2G"\n');
    backend = _VerificationBackend();
    backend.jsonResponses['start'] = const {'success': true};
    store = const VmConfigFileStore();
    channel = _FakeChannel();
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  BootVerificationRunner runner() => BootVerificationRunner(
    backend,
    store,
    connectSerial: (_) async => channel,
    pollInterval: const Duration(milliseconds: 15),
    agentProbeInterval: const Duration(milliseconds: 40),
  );

  Future<BootVerificationSession> start({
    VerificationFirmware firmware = VerificationFirmware.efi,
    Duration duration = const Duration(milliseconds: 600),
  }) => runner().start(
    vmName: 'linux-test',
    vmDir: vmDir,
    confPath: confPath,
    firmware: firmware,
    maxDuration: duration,
  );

  test('full window: serial evidence reaches the persisted verdict', () async {
    final session = await start();
    channel.controller.add('GNU GRUB version 2.06\n'.codeUnits);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    channel.controller.add('[ 0.0] Linux version 6.8.0\n'.codeUnits);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    channel.controller.add('alpine login:'.codeUnits);
    backend.agentReady = true;

    final verdict = await session.completion.timeout(
      const Duration(seconds: 10),
    );
    expect(verdict.completed, isTrue);
    expect(verdict.cancelled, isFalse);
    expect(verdict.furthest, BootMilestone.login);
    expect(
      verdict.hits.map((h) => h.milestone),
      containsAllInOrder([
        BootMilestone.firmware,
        BootMilestone.bootloader,
        BootMilestone.kernel,
        BootMilestone.login,
      ]),
    );
    // Evidence persisted: timestamped verdict AND the stable file.
    final dir = Directory(BootVerificationRunner.evidenceDir(vmDir));
    expect(dir.existsSync(), isTrue);
    expect(
      File(BootVerificationRunner.stableVerdictPath(vmDir)).existsSync(),
      isTrue,
    );
    final stable = BootVerificationRunner.readStableVerdict(vmDir);
    expect(stable?.furthest, BootMilestone.login);
  });

  test('serial forced via CLI override and firmware conf restored', () async {
    // Conf has no boot key (efi by default); requesting bios writes
    // boot="legacy" for the launch and restores it afterwards.
    final session = await start(firmware: VerificationFirmware.bios);
    await session.completion.timeout(const Duration(seconds: 10));

    final startCall = backend.jsonCalls.firstWhere(
      (c) => c.first == 'start',
      orElse: () => const [],
    );
    expect(startCall, isNotEmpty);
    expect(startCall.join(' '), contains('--serial socket'));

    // The override is gone once the launch consumed it.
    expect(File(confPath).readAsStringSync(), isNot(contains('boot')));
  });

  test('firmware override preserves a pre-existing boot value', () async {
    File(confPath).writeAsStringSync('guest_os="linux"\nboot="efi"\n');
    final session = await start(firmware: VerificationFirmware.bios);
    await session.completion.timeout(const Duration(seconds: 10));
    expect(File(confPath).readAsStringSync(), contains('boot="efi"'));
  });

  test('launch failure is a host failure with no stable verdict', () async {
    backend.jsonResponses.remove('start');
    backend.jsonErrors['start'] = const AppFailure(
      AppFailureKind.processGone,
      'SPAWN_FAILED',
      'qemu missing',
    );
    final session = await start();
    final verdict = await session.completion.timeout(
      const Duration(seconds: 10),
    );
    expect(verdict.failureKind, BootFailureKind.host);
    expect(verdict.failureDetail, contains('launch failed'));
    expect(
      File(BootVerificationRunner.stableVerdictPath(vmDir)).existsSync(),
      isFalse,
    );
  });

  test('cancel never writes the stable verdict', () async {
    final session = await start(duration: const Duration(seconds: 30));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    session.cancel();
    final verdict = await session.completion.timeout(
      const Duration(seconds: 10),
    );
    expect(verdict.cancelled, isTrue);
    expect(verdict.completed, isFalse);
    expect(
      File(BootVerificationRunner.stableVerdictPath(vmDir)).existsSync(),
      isFalse,
    );
  });

  test('monitor death mid-boot is a host failure', () async {
    final session = await start(duration: const Duration(seconds: 30));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    backend.monitorAnswers = false;
    final verdict = await session.completion.timeout(
      const Duration(seconds: 10),
    );
    expect(verdict.failureKind, BootFailureKind.host);
    expect(verdict.failureDetail, contains('monitor'));
  });

  test('a guest that never proves userspace is a guest failure', () async {
    final session = await start();
    // No serial evidence at all — the window just elapses.
    final verdict = await session.completion.timeout(
      const Duration(seconds: 10),
    );
    expect(verdict.failureKind, BootFailureKind.guest);
    expect(verdict.completed, isTrue);
  });
}
