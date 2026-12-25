import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';
import 'package:quickgui/features/machines/domain/boot_verification.dart';
import 'package:quickgui/features/machines/domain/serial_console.dart';

/// QGUI-P0-020: orchestration of one verification boot.
///
/// The runner launches the VM with the serial socket forced, attaches
/// to it, feeds the milestone tracker from three evidence sources
/// (serial output, the QMP runstate poll, guest-agent probes) and ends
/// with a persisted verdict. Detection honesty rules the design:
///
///  - firmware evidence is the QMP prelaunch→running transition — the
///    firmware itself never logs to serial;
///  - everything past the kernel depends on the guest actually logging
///    to the serial console, which most desktop installs do not — the
///    verdict therefore reports what was *detected*, never what the
///    boot "should" have reached;
///  - a QEMU that dies before/during prelaunch is a host failure, a
///    stalled boot with a healthy QEMU is a guest failure.
///
/// Verification boots are starts too: callers must pass the start gate
/// before invoking the runner — the runner itself stays gate-agnostic
/// so it can be driven from tests without a preference stack.

/// Injectable serial seam — widget tests drive the tracker with fake
/// byte streams instead of unix sockets (which do not exist on every
/// dev host either).
abstract class SerialChannel {
  Stream<List<int>> get bytes;
  Future<void> close();
}

typedef SerialConnector = Future<SerialChannel> Function(String path);

class _SocketChannel implements SerialChannel {
  _SocketChannel(this._socket);
  final Socket _socket;

  @override
  Stream<List<int>> get bytes => _socket;

  @override
  Future<void> close() async {
    _socket.destroy();
  }
}

Future<SerialChannel> _systemConnect(String path) async {
  final socket = await Socket.connect(
    InternetAddress(path, type: InternetAddressType.unix),
    0,
    timeout: const Duration(seconds: 3),
  );
  return _SocketChannel(socket);
}

/// Live state of one running verification session — the dialog listens
/// to [events] and awaits [completion].
class BootVerificationSession {
  BootVerificationSession._();

  final _events = StreamController<void>.broadcast();
  final _completer = Completer<BootVerdict>();
  final tracker = BootMilestoneTracker();
  final stopwatch = Stopwatch()..start();

  /// True once QEMU launched — before that, cancel means "never mind"
  /// with no machine to stop.
  bool launched = false;

  /// Process death observed through the monitor poll — a host failure
  /// signal the verdict assembly consumes.
  bool qemuDied = false;
  String? launchError;

  var _cancelled = false;
  bool get cancelled => _cancelled;

  /// Fires after every state mutation listeners may care about — the
  /// payload is the tracker itself, so the stream stays untyped-void.
  Stream<void> get events => _events.stream;
  Future<BootVerdict> get completion => _completer.future;

  int get elapsedMs => stopwatch.elapsedMilliseconds;

  void notify() {
    if (!_events.isClosed) _events.add(null);
  }

  void cancel() => _cancelled = true;

  void complete(BootVerdict verdict) {
    if (!_completer.isCompleted) _completer.complete(verdict);
  }

  Future<void> dispose() async {
    stopwatch.stop();
    await _events.close();
  }
}

/// Firmware selection for the verification boot.
enum VerificationFirmware {
  bios('bios'),
  efi('efi');

  VerificationFirmware(this.id);
  final String id;
}

class BootVerificationRunner {
  BootVerificationRunner(
    this._backend,
    this._configStore, {
    SerialConnector? connectSerial,
    this._pollInterval = const Duration(milliseconds: 900),
    this._agentProbeInterval = const Duration(seconds: 4),
  }) : _connectSerial = connectSerial ?? _systemConnect;

  final VirtualizationBackend _backend;
  final VmConfigStore _configStore;
  final SerialConnector _connectSerial;
  final Duration _pollInterval;
  final Duration _agentProbeInterval;

  /// Directory inside the VM dir where evidence accumulates.
  static String evidenceDir(String vmDir) => '$vmDir/verification';

  /// The stable verdict file — only ever written by a completed
  /// verification, per the backlog's overwrite rule.
  static String stableVerdictPath(String vmDir) =>
      '${evidenceDir(vmDir)}/verdict.json';

  /// Reads the stable verdict, when one exists — the library's
  /// boot-verified surface consumes this.
  static BootVerdict? readStableVerdict(String vmDir) {
    try {
      final f = File(stableVerdictPath(vmDir));
      if (!f.existsSync()) return null;
      final map = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      return BootVerdict.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  /// Starts the verification session. The caller owns stopping the VM
  /// afterwards when desired — the runner only observes.
  ///
  /// [firmware] chooses the boot firmware; when it differs from the
  /// conf's effective firmware the conf key is temporarily overridden
  /// for the launch and restored once QEMU is up (or the launch
  /// fails). The override is crash-guarded: the original value rides in
  /// the session evidence so a later run can repair the conf.
  Future<BootVerificationSession> start({
    required String vmName,
    required String vmDir,
    required String confPath,
    required VerificationFirmware firmware,
    required Duration maxDuration,
  }) async {
    final session = BootVerificationSession._();
    unawaited(_run(session, vmName, vmDir, confPath, firmware, maxDuration));
    return session;
  }

  Future<void> _run(
    BootVerificationSession session,
    String vmName,
    String vmDir,
    String confPath,
    VerificationFirmware firmware,
    Duration maxDuration,
  ) async {
    final evidenceDirPath = evidenceDir(vmDir);
    IOSink? evidenceLog;
    String? confRestoreKey;
    String? confRestoreValue;
    var completed = false;
    var timedOut = false;
    BootFailureKind? failureKind;
    String? failureDetail;
    SerialChannel? serial;
    StreamSubscription<List<int>>? serialSub;

    Future<void> restoreConf() async {
      if (confRestoreKey == null) return;
      try {
        if (confRestoreValue == null) {
          _configStore.delete(confPath, confRestoreKey!);
        } else {
          _configStore.write(confPath, confRestoreKey!, confRestoreValue);
        }
      } catch (_) {
        /* best-effort restore — the evidence dir keeps the original */
      }
      confRestoreKey = null;
    }

    try {
      Directory(evidenceDirPath).createSync(recursive: true);
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '')
          .replaceAll('.', '');
      evidenceLog = File('$evidenceDirPath/evidence-$stamp.log').openWrite();

      // Firmware override — only touches the conf when the requested
      // firmware differs from what the conf resolves to today.
      final currentBoot = _configStore.read(confPath, 'boot');
      final currentIsEfi =
          currentBoot == null || currentBoot.toLowerCase().contains('efi');
      final wantsEfi = firmware == VerificationFirmware.efi;
      if (wantsEfi != currentIsEfi) {
        confRestoreKey = 'boot';
        confRestoreValue = currentBoot;
        File(
          '$evidenceDirPath/conf-restore.json',
        ).writeAsStringSync(jsonEncode({'key': 'boot', 'value': currentBoot}));
        if (wantsEfi) {
          _configStore.write(confPath, 'boot', 'efi');
        } else {
          _configStore.write(confPath, 'boot', 'legacy');
        }
      }

      // Launch with the serial socket forced — CLI override, no conf
      // write needed even for Windows/macOS guests. Structured
      // backends report spawn failures as typed throws, legacy ones
      // as non-zero exit codes — both are host launch failures.
      ProcResult launch;
      try {
        launch = await runVmActionOrLegacy(_backend, 'start', [
          '--vm',
          confPath,
          '--serial',
          'socket',
        ]);
      } catch (error) {
        session.launchError = '$error';
        failureKind = BootFailureKind.host;
        failureDetail = 'launch failed: $error';
        await restoreConf();
        return;
      }
      if (launch.exitCode != 0) {
        session.launchError = '${launch.stderr}${launch.stdout}'.trim();
        failureKind = BootFailureKind.host;
        failureDetail = 'launch failed: ${session.launchError}';
        await restoreConf();
        return;
      }
      session.launched = true;
      session.notify();

      // The conf override only needs to survive the launch — quickemu
      // merges conf at spawn time, so restore as soon as QEMU is up.
      await restoreConf();

      // Attach to the serial socket with a connect deadline — QEMU
      // creates it during early startup.
      serial = await _attachSerial(vmDir, vmName, session);
      serialSub = serial?.bytes.listen((chunk) {
        final text = const Utf8Decoder(allowMalformed: true).convert(chunk);
        evidenceLog?.write(text);
        session.tracker.ingestSerial(text, session.elapsedMs);
        session.notify();
      }, onError: (_) {});

      // Poll loop: runstate + agent probes until duration elapses,
      // cancel, or QEMU death. The monitor socket takes a moment to
      // bind after launch — silence only means death once the monitor
      // has answered at least once, or after the startup grace.
      var firmwareMarked = false;
      var monitorAnswered = false;
      var lastAgentProbe = 0;
      const monitorGraceMs = 15000;
      while (true) {
        await Future<void>.delayed(_pollInterval);
        if (session.cancelled) break;
        if (session.elapsedMs >= maxDuration.inMilliseconds) {
          timedOut = true;
          break;
        }

        final status = await _queryStatus(vmName);
        if (status == null) {
          final pastGrace = session.elapsedMs > monitorGraceMs;
          if (monitorAnswered || pastGrace) {
            session.qemuDied = true;
            failureKind = BootFailureKind.host;
            failureDetail = monitorAnswered
                ? 'QEMU monitor stopped answering — process died'
                : 'QEMU monitor never came up — process died early';
            break;
          }
          continue;
        }
        monitorAnswered = true;
        if (!firmwareMarked && status == 'running') {
          firmwareMarked = true;
          session.tracker.qmpRunning(session.elapsedMs);
          session.notify();
        }
        if (status != 'running' && status != 'prelaunch') {
          // paused/shutdown mid-verification counts as host-side too.
          session.qemuDied = true;
          failureKind = BootFailureKind.host;
          failureDetail = 'VM left the running state ($status)';
          break;
        }

        if (session.elapsedMs - lastAgentProbe >=
            _agentProbeInterval.inMilliseconds) {
          lastAgentProbe = session.elapsedMs;
          if (await _probeAgent(confPath)) {
            session.tracker.guestAgentResponsive(session.elapsedMs);
            session.notify();
          }
        }
      }

      completed =
          !session.cancelled &&
          failureKind == null &&
          (timedOut || session.elapsedMs >= maxDuration.inMilliseconds);
      if (!completed && failureKind == null && !session.cancelled) {
        // Loop exit without any terminal condition should be impossible;
        // classify defensively rather than crash the flow.
        failureKind = BootFailureKind.host;
        failureDetail = 'verification loop ended unexpectedly';
      }
      if (failureKind == null && !session.cancelled) {
        // Ran the full window: stall classification. Host failures were
        // already caught above; anything short of login without serial
        // evidence is a guest that never proved userspace.
        final furthest = session.tracker.furthest;
        if (furthest == null || furthest.index < BootMilestone.login.index) {
          failureKind = BootFailureKind.guest;
          failureDetail = furthest == null
              ? 'no boot evidence detected within the duration'
              : 'boot stalled at ${furthest.name}';
        }
      }
    } catch (error) {
      failureKind ??= BootFailureKind.host;
      failureDetail ??= '$error';
    } finally {
      session.tracker.endOfCapture(session.elapsedMs);
      await restoreConf();
      // The subscription must stop feeding the evidence log before
      // the sink closes — a late chunk written to a closed IOSink
      // throws inside the listener and surfaces as an unhandled
      // async error, corrupting the very diagnostics this runner
      // exists to produce. The in-try path used to cancel first, but
      // a throw mid-loop skipped that cancel entirely.
      try {
        await serialSub?.cancel();
      } catch (_) {}
      final verdict = BootVerdict(
        furthest: session.tracker.furthest,
        hits: session.tracker.hits,
        completed: completed,
        cancelled: session.cancelled,
        timedOut: timedOut,
        firmwareRequested: firmware.id,
        failureKind: failureKind,
        failureDetail: failureDetail,
      );
      _persistEvidence(evidenceDirPath, verdict, completed);
      await evidenceLog?.flush();
      await evidenceLog?.close();
      await serial?.close();
      session.complete(verdict);
      await session.dispose();
    }
  }

  Future<SerialChannel?> _attachSerial(
    String vmDir,
    String vmName,
    BootVerificationSession session,
  ) async {
    final deadline = session.elapsedMs + 12000;
    while (session.elapsedMs < deadline && !session.cancelled) {
      for (final path in serialSocketCandidates(vmDir, vmName)) {
        try {
          return await _connectSerial(path);
        } catch (_) {
          /* not bound yet — keep waiting */
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return null;
  }

  /// HMP `info status` → 'running'/'paused'/'prelaunch' — null when
  /// the monitor itself is unreachable (QEMU gone).
  Future<String?> _queryStatus(String vmName) async {
    try {
      final r = await _backend.monitorCommand(vmName, 'info status');
      if (r.exitCode != 0) return null;
      final out = '${r.stdout}${r.stderr}'.toLowerCase();
      if (out.contains('prelaunch')) return 'prelaunch';
      if (out.contains('paused') || out.contains('suspended')) {
        return 'paused';
      }
      if (out.contains('running')) return 'running';
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _probeAgent(String confPath) async {
    try {
      final r = await _backend.guestExec(confPath, const ['true']);
      return r != null;
    } catch (_) {
      return false;
    }
  }

  void _persistEvidence(
    String evidenceDirPath,
    BootVerdict verdict,
    bool completed,
  ) {
    try {
      // Every run writes its own timestamped verdict — the stable file
      // is reserved for completed runs so a cancelled or crashed
      // verification never clobbers a proven verdict.
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '')
          .replaceAll('.', '');
      File('$evidenceDirPath/verdict-$stamp.json').writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(verdict.toJson()),
      );
      if (completed) {
        File('$evidenceDirPath/verdict.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(verdict.toJson()),
        );
      }
    } catch (_) {
      /* evidence is best-effort — the in-memory verdict already won */
    }
  }
}
