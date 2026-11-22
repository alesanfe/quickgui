// Real legacy-backend test: when `quickemu` on PATH predates the v1
// envelope (the bash 4.9.9 still installed on some systems), the
// structured call must fail envelope-missing and whitelisted commands
// must fall back to the text protocol — while contract-only commands
// must surface a typed failure instead of a raw usage dump.
//
// Detection: probe `quickemu --vm x.conf --status --format json` — a
// structured backend answers a JSON envelope; a legacy one prints its
// usage banner. Skipped entirely when the backend speaks v1.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_backend.dart';
import 'package:quickgui/infrastructure/process/system_process_runner.dart';

void main() {
  final hasQemu = Process.runSync('which', ['quickemu']).exitCode == 0;

  // Probe synchronously so `skip` is known at declaration time.
  var isLegacy = false;
  Directory? tmp;
  var confPath = '';
  if (hasQemu) {
    tmp = Directory.systemTemp.createTempSync('qg_legacy_');
    confPath = '${tmp.path}/legacy.conf';
    File(confPath)
        .writeAsStringSync('guest_os="linux"\nram="256M"\ndisplay="none"\n');
    final probe = Process.runSync('quickemu', [
      '--vm',
      confPath,
      '--status',
      '--format',
      'json',
    ]);
    final out = '${probe.stdout}'.trim();
    isLegacy = !(out.startsWith('{') && out.contains('schemaVersion'));
    if (!isLegacy) {
      tmp.deleteSync(recursive: true);
      tmp = null;
    }
  }
  final skipMsg = !hasQemu
      ? 'quickemu not on PATH'
      : (isLegacy ? null : 'backend on PATH speaks the v1 envelope');

  final backend = QuickemuBackend(SystemProcessRunner());

  tearDownAll(() {
    tmp?.deleteSync(recursive: true);
  });

  test('whitelisted command falls back to the text protocol', () async {
    // 'kill' on a stopped VM: bash quickemu exits 0 with
    // "Killing x - x is not running." The structured attempt must fail
    // envelope-missing first, then the legacy run must succeed.
    final r = await runVmActionOrLegacy(backend, 'kill', [
      '--vm',
      confPath,
      '--kill',
    ]);
    expect(r.exitCode, 0, reason: 'legacy --kill stdout=${r.stdout}');
  }, skip: skipMsg);

  test('neverFallback command surfaces a typed failure', () async {
    // 'status' exists only inside the structured contract — the bash
    // backend cannot answer it, so the caller must get an AppFailure,
    // not a raw usage banner.
    await expectLater(
      runVmActionOrLegacy(backend, 'status', ['--vm', confPath, '--status']),
      throwsA(isA<AppFailure>()),
    );
  }, skip: skipMsg);

  test('non-whitelisted command never falls back', () async {
    // 'suspend' has no legacy equivalent — envelope-missing must
    // propagate as AppFailure rather than degrading to text.
    await expectLater(
      runVmActionOrLegacy(backend, 'suspend', ['--vm', confPath, '--suspend']),
      throwsA(isA<AppFailure>()),
    );
  }, skip: skipMsg);
}
