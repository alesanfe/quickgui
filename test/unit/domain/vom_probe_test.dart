import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/vom_probe.dart';

void main() {
  test('parses a full probe report', () {
    final report = vomProbeReportFromMap({
      'slug': 'ms-dos-8-fd',
      'verdict': 'os-booted',
      'detail': 'guest text on VGA console',
      'boot_script': 'qemu_fd',
      'conf': 'vom-latest-ms-dos-8-fd.conf',
      'samples': [
        {'at': 15, 'pixels': 4897, 'colors': 2, 'vga': 'SeaBIOS ...'},
      ],
      'qemu_secs': 45.9,
      'qemu_version': 'QEMU emulator version 10.2.1',
      'tested_at': '2026-11-23T11:58:43Z',
    });
    expect(report, isNotNull);
    expect(report!.slug, 'ms-dos-8-fd');
    expect(report.verdict, 'os-booted');
    expect(report.detail, 'guest text on VGA console');
    expect(report.bootScript, 'qemu_fd');
    expect(report.qemuVersion, 'QEMU emulator version 10.2.1');
    expect(report.testedAt, DateTime.utc(2026, 11, 23, 11, 58, 43));
    expect(report.level, VomProbeLevel.ok);
  });

  test('missing verdict yields null', () {
    expect(vomProbeReportFromMap({}), isNull);
    expect(vomProbeReportFromMap({'verdict': 42}), isNull);
    expect(vomProbeReportFromMap({'verdict': ''}), isNull);
  });

  test('unknown future verdict parses and ranks info', () {
    final report = vomProbeReportFromMap({
      'slug': 'future-os',
      'verdict': 'quantum-booted',
      'detail': 'new producer detail',
      'extra_field': {'nested': true},
    });
    expect(report, isNotNull);
    expect(report!.verdict, 'quantum-booted');
    expect(report.level, VomProbeLevel.info);
    expect(report.testedAt, isNull);
    expect(report.bootScript, isNull);
  });

  test('verdict severity mapping', () {
    VomProbeLevel levelOf(String v) =>
        vomProbeReportFromMap({'verdict': v})!.level;
    expect(levelOf('os-booted'), VomProbeLevel.ok);
    expect(levelOf('guest-active'), VomProbeLevel.info);
    expect(levelOf('inconclusive'), VomProbeLevel.info);
    expect(levelOf('bios-only'), VomProbeLevel.warn);
    expect(levelOf('no-media'), VomProbeLevel.warn);
    expect(levelOf('not-downloaded'), VomProbeLevel.warn);
    expect(levelOf('guest-error'), VomProbeLevel.bad);
    expect(levelOf('qemu-error'), VomProbeLevel.bad);
    expect(levelOf('shutdown'), VomProbeLevel.bad);
  });

  test('malformed tested_at degrades to null, not a throw', () {
    final report = vomProbeReportFromMap({
      'verdict': 'os-booted',
      'tested_at': 'not-a-date',
    });
    expect(report!.testedAt, isNull);
  });
}
