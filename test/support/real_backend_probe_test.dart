// QGU-031 — real_backend_probe robustness: candidate precedence,
// failure classification (discovery vs version vs execution) and
// version/capabilities validation before the battery runs.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'real_backend_probe.dart';

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('probe_test');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Script that prints a canned capabilities envelope.
  String v1Script(String name, {String version = '9.9.9'}) {
    final payload =
        '{"command":"capabilities","data":{"applicationVersion":"$version",'
        '"capabilities":{"listVms":true}},"errors":[],'
        '"meta":{"quickemuVersion":"$version"},"schemaVersion":1,'
        '"success":true,"warnings":[]}';
    final f = File(p.join(tmp.path, name));
    f.writeAsStringSync("#!/bin/sh\ncat <<'EOF'\n$payload\nEOF\n");
    Process.runSync('chmod', ['+x', f.path]);
    return f.path;
  }

  String rawScript(String name, String body) {
    final f = File(p.join(tmp.path, name));
    f.writeAsStringSync('#!/bin/sh\n$body\n');
    Process.runSync('chmod', ['+x', f.path]);
    return f.path;
  }

  group('probeBackendExe classification', () {
    test('v1 envelope with capabilities → ok + version', () {
      final r = probeBackendExe(v1Script('qe_ok'));
      expect(r.ok, isTrue);
      expect(r.version, '9.9.9');
      expect(r.detail, isEmpty);
    });

    test('missing binary → cannot execute', () {
      final r = probeBackendExe(p.join(tmp.path, 'nope'));
      expect(r.ok, isFalse);
      expect(r.detail, contains('cannot execute'));
    });

    test('non-zero exit → classified with exit code', () {
      final r = probeBackendExe(rawScript('qe_fail', 'echo boom >&2\nexit 3'));
      expect(r.ok, isFalse);
      expect(r.detail, contains('exit 3'));
    });

    test('non-JSON stdout → no v1 envelope', () {
      final r = probeBackendExe(rawScript('qe_bash', 'echo "quickemu 4.x"'));
      expect(r.ok, isFalse);
      expect(r.detail, 'no v1 envelope');
    });

    test('schemaVersion 0 → not a v1 envelope', () {
      final r = probeBackendExe(
        rawScript('qe_v0', 'echo \'{"schemaVersion":0,"success":true}\''),
      );
      expect(r.ok, isFalse);
      expect(r.detail, 'not a v1 envelope');
    });

    test('success:false envelope → rejected', () {
      final r = probeBackendExe(
        rawScript(
          'qe_err',
          'echo \'{"schemaVersion":1,"success":false,"command":"capabilities","data":{},"errors":[{"code":"x"}]}\'',
        ),
      );
      expect(r.ok, isFalse);
      expect(r.detail, 'envelope rejected');
    });

    test('v1 envelope without capabilities payload → rejected', () {
      final r = probeBackendExe(
        rawScript(
          'qe_nocap',
          'echo \'{"schemaVersion":1,"success":true,"command":"capabilities","data":{},"meta":{"quickemuVersion":"1.0"}}\'',
        ),
      );
      expect(r.ok, isFalse);
      expect(r.detail, 'no capabilities payload');
    });

    test('wrong command field → rejected', () {
      final r = probeBackendExe(
        rawScript(
          'qe_wrongcmd',
          'echo \'{"schemaVersion":1,"success":true,"command":"vm-list","data":{"capabilities":{}},"meta":{}}\'',
        ),
      );
      expect(r.ok, isFalse);
      expect(r.detail, 'envelope rejected');
    });
  });

  group('resolveBackend precedence', () {
    test('first ok candidate wins; earlier rejections recorded', () {
      final ok = v1Script('qe_dev');
      var probes = 0;
      final res = resolveBackend(
        [
          (source: 'dev-tree', exe: p.join(tmp.path, 'missing')),
          (source: 'dev-tree', exe: ok),
          (source: 'PATH', exe: 'never-probed'),
        ],
        (exe) {
          probes++;
          if (exe == ok) return const BackendProbeResult.ok('9.9.9');
          return const BackendProbeResult.incompatible('cannot execute');
        },
      );
      expect(res.backend, isNotNull);
      expect(res.backend!.exe, ok);
      expect(res.backend!.source, 'dev-tree');
      expect(res.backend!.version, '9.9.9');
      expect(res.rejections, hasLength(1));
      expect(res.rejections.single, contains('dev-tree'));
      expect(probes, 2, reason: 'must stop at first ok candidate');
    });

    test('all candidates fail → null + every rejection explained', () {
      final res = resolveBackend([
        (source: 'dev-tree', exe: '/a'),
        (source: 'PATH', exe: '/b'),
      ], (exe) => const BackendProbeResult.incompatible('no v1 envelope'));
      expect(res.backend, isNull);
      expect(res.rejections, hasLength(2));
      expect(res.rejections[0], contains('dev-tree'));
      expect(res.rejections[1], contains('PATH'));
      expect(res.rejections[1], contains('no v1 envelope'));
    });

    test('empty candidate list → null, no rejections', () {
      final res = resolveBackend(
        const [],
        (_) => const BackendProbeResult.incompatible('x'),
      );
      expect(res.backend, isNull);
      expect(res.rejections, isEmpty);
    });
  });

  group('quickemuIntegrationSkip', () {
    test('returns null or a canonical [backend] skip reason', () {
      final skip = quickemuIntegrationSkip();
      if (skip != null) {
        expect(skip, contains('[backend]'));
      }
    });
  });
}
