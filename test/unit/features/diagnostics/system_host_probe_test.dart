import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/diagnostics/infrastructure/system_host_probe.dart';

import '../../../support/fakes/fake_preferences_repository.dart';

HostRun scriptRunner(Map<String, ProcessResult> responses) {
  return (exe, args) async {
    final key = '$exe ${args.join(' ')}';
    return responses[key] ??
        responses[exe] ??
        (throw StateError('unexpected call: $key'));
  };
}

ProcessResult ok(Object stdout) => ProcessResult(0, 0, stdout, '');
ProcessResult fail([int code = 1]) => ProcessResult(0, code, '', 'err');

void main() {
  late FakePreferencesRepository prefs;

  SystemHostProbe probe(Map<String, ProcessResult> responses) =>
      SystemHostProbe(prefs, run: scriptRunner(responses));

  setUp(() => prefs = FakePreferencesRepository());

  group('hasTool', () {
    test('is true when which succeeds', () async {
      final p = probe({'which quickemu': ok('/usr/bin/quickemu')});
      expect(await p.hasTool('quickemu'), isTrue);
    });
    test('is false when which fails', () async {
      final p = probe({'which quickget': fail()});
      expect(await p.hasTool('quickget'), isFalse);
    });
  });

  group('workingDirectory', () {
    test('returns the stored preference', () async {
      prefs.store[prefWorkingDirectory] = '/data/vms';
      final p = probe({});
      expect(await p.workingDirectory(), '/data/vms');
    });
    test('falls back when the preference is empty or missing', () async {
      prefs.store[prefWorkingDirectory] = '   ';
      // whitespace is not empty so it is returned verbatim
      final p = probe({});
      expect(await p.workingDirectory(), '   ');
      prefs.store.remove(prefWorkingDirectory);
      expect(await p.workingDirectory(), isNotEmpty);
    });
  });

  group('freeSpaceBytes', () {
    const dfOut =
        'Filesystem     1024-blocks    Used Available Capacity Mounted on\n'
        '/dev/sda1        100000000 5000000  95000000       5% /data';
    test('parses the available column in KiB to bytes', () async {
      final p = probe({'df -Pk /data': ok(dfOut)});
      expect(await p.freeSpaceBytes('/data'), 95000000 * 1024);
    });
    test('is null when df fails', () async {
      final p = probe({'df -Pk /gone': fail()});
      expect(await p.freeSpaceBytes('/gone'), isNull);
    });
    test('is null on a single-line reply', () async {
      final p = probe({'df -Pk /x': ok('header only')});
      expect(await p.freeSpaceBytes('/x'), isNull);
    });
    test('is null when the available column is not numeric', () async {
      final p = probe({'df -Pk /x': ok('fs used avail\ndev 1 NaN')});
      expect(await p.freeSpaceBytes('/x'), isNull);
    });
  });

  group('terminalEmulator', () {
    test('uses the x-terminal-emulator alternative when supported', () async {
      final p = probe({
        'which x-terminal-emulator': ok('/usr/bin/x-terminal-emulator\n'),
        'readlink -f /usr/bin/x-terminal-emulator': ok('/usr/bin/kitty\n'),
      });
      expect(await p.terminalEmulator(), 'kitty');
    });
    test('returns null for an unsupported alternative', () async {
      final p = probe({
        'which x-terminal-emulator': ok('/usr/bin/x-terminal-emulator\n'),
        'readlink -f /usr/bin/x-terminal-emulator': ok('/usr/bin/ed\n'),
      });
      expect(await p.terminalEmulator(), isNull);
    });
    test('falls back to the candidate when readlink fails', () async {
      final p = probe({
        'which x-terminal-emulator': ok('/usr/bin/konsole\n'),
        'readlink -f /usr/bin/konsole': fail(),
      });
      expect(await p.terminalEmulator(), 'konsole');
    });
    test('scans the supported list when no alternative exists', () async {
      var calls = 0;
      final p = SystemHostProbe(
        prefs,
        run: (exe, args) async {
          calls++;
          // which x-terminal-emulator fails; the first scan hits gnome-terminal
          if (args.first == 'x-terminal-emulator') return fail();
          return args.first == 'alacritty' ||
                  args.first == 'cool-retro-term' ||
                  args.first == 'foot'
              ? fail()
              : ok('/usr/bin/${args.first}');
        },
      );
      expect(await p.terminalEmulator(), 'gnome-terminal');
      expect(calls, greaterThan(1));
    });
    test('returns null when nothing is installed', () async {
      final p = SystemHostProbe(prefs, run: (exe, args) async => fail());
      expect(await p.terminalEmulator(), isNull);
    });
  });

  group(
    'missingMacosRequirements',
    skip: Platform.isWindows
        ? '[platform] reads /proc/cpuinfo (Linux only)'
        : null,
    () {
      test('reports flags absent from the host cpu', () async {
        // /proc/cpuinfo is real here; pick a requirement the host lacks when
        // possible, otherwise assert the known-present flag is filtered out.
        final cpuinfo = await File('/proc/cpuinfo').readAsString();
        final hasSse42 = cpuinfo.toLowerCase().contains('sse4_2');
        final p = probe({});
        final missing = await p.missingMacosRequirements('ventura');
        expect(missing.contains('sse4_2'), isNot(hasSse42));
      });
      test('uses the default requirement for unknown releases', () async {
        final p = probe({});
        final missing = await p.missingMacosRequirements('hurd');
        final hasSse41 = (await File(
          '/proc/cpuinfo',
        ).readAsString()).toLowerCase().contains('sse4_1');
        expect(missing, hasSse41 ? isEmpty : ['sse4_1']);
      });
    },
  );

  group('usbDevices', () {
    const lsusbOut =
        'Bus 001 Device 002: ID 046d:c52b Logitech, Inc. Unifying Receiver\n'
        'Bus 003 Device 004: ID 0781:5567 SanDisk Corp. Cruzer Blade\n'
        'garbage line without an id\n';
    test('parses vendor:product pairs with their labels', () async {
      final p = probe({'lsusb': ok(lsusbOut)});
      expect(await p.usbDevices(), [
        (
          vendorId: '046d',
          productId: 'c52b',
          label: 'Logitech, Inc. Unifying Receiver',
        ),
        (
          vendorId: '0781',
          productId: '5567',
          label: 'SanDisk Corp. Cruzer Blade',
        ),
      ]);
    });
    test('is empty when lsusb fails', () async {
      final p = probe({'lsusb': fail()});
      expect(await p.usbDevices(), isEmpty);
    });
  });

  group('gpuDevices', () {
    const lspciOut =
        '00:02.0 VGA compatible controller [0300]: Intel Corporation UHD '
        'Graphics [8086:9b41] (rev 02)\n'
        '\tKernel driver in use: i915\n'
        '01:00.0 3D controller [0302]: NVIDIA Corporation GA107 '
        '[10de:25a9] (rev a1)\n'
        '\tKernel driver in use: nvidia\n'
        '02:00.0 Ethernet controller [0200]: Intel Corporation I350 '
        'Gigabit [8086:1521] (rev 01)\n'
        '\tKernel driver in use: igb\n'
        '00:1f.0 ISA bridge [0601]: Intel Corporation HM570 [8086:a106]\n';
    test('parses VGA/3D controllers with the PCI domain prefix', () async {
      final p = probe({'lspci -nnk': ok(lspciOut)});
      expect(await p.gpuDevices(), [
        (
          pciAddress: '0000:00:02.0',
          label: 'Intel Corporation UHD Graphics [8086:9b41] (rev 02)',
        ),
        (
          pciAddress: '0000:01:00.0',
          label: 'NVIDIA Corporation GA107 [10de:25a9] (rev a1)',
        ),
        (
          pciAddress: '0000:02:00.0',
          label: '[NIC] Intel Corporation I350 Gigabit [8086:1521] (rev 01) · in use: igb',
        ),
      ]);
    });
    test('is empty when lspci fails', () async {
      final p = probe({'lspci -nnk': fail()});
      expect(await p.gpuDevices(), isEmpty);
    });
  });

  group('iommuAvailable', () {
    test('is true when iommu groups exist', () async {
      final p = probe({
        'sh -c ls -d /sys/kernel/iommu_groups/* >/dev/null 2>&1': ok(''),
      });
      expect(await p.iommuAvailable(), isTrue);
    });
    test('is false when no groups exist', () async {
      final p = probe({
        'sh -c ls -d /sys/kernel/iommu_groups/* >/dev/null 2>&1': fail(),
      });
      expect(await p.iommuAvailable(), isFalse);
    });
  });

  group('diskImageUsageBytes', () {
    test('parses actual-size from qemu-img json output', () async {
      final p = probe({
        'qemu-img info --output=json /vms/disk.qcow2': ok(
          '{"virtual-size": 34359738368, "actual-size": 2147483648}',
        ),
      });
      expect(await p.diskImageUsageBytes('/vms/disk.qcow2'), 2147483648);
    });
    test('falls back to the file length when qemu-img fails', () async {
      final dir = Directory.systemTemp.createTempSync('qg-img-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/disk.raw')..writeAsBytesSync([0, 0, 0]);
      final p = probe({'qemu-img info --output=json ${f.path}': fail()});
      expect(await p.diskImageUsageBytes(f.path), 3);
    });
    test('is null for a missing file with no qemu-img data', () async {
      final p = probe({'qemu-img info --output=json /gone.img': fail()});
      expect(await p.diskImageUsageBytes('/gone.img'), isNull);
    });
  });

  test('canWriteToDirectory defers to the platform probe', () async {
    final dir = Directory.systemTemp.createTempSync('qg-probe-');
    addTearDown(dir.deleteSync);
    final p = probe({});
    expect(await p.canWriteToDirectory(dir.path), isTrue);
    expect(await p.canWriteToDirectory('${dir.path}/missing/sub'), isFalse);
  });

  test('homeDirectory and appVersion expose environment values', () {
    final p = probe({});
    expect(p.homeDirectory, Platform.environment['HOME'] ?? '');
    expect(p.appVersion, isNotEmpty);
  });

  test('isSshAlive does not hang on a silent port', () async {
    // A listener that accepts TCP but never sends a banner (a stale
    // forward or any non-SSH service) must resolve to false, not hang
    // the caller's future forever.
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((_) {}); // accept, never respond

    final p = probe({});
    final sw = Stopwatch()..start();
    expect(await p.isSshAlive(server.port), isFalse);
    expect(sw.elapsed, lessThan(const Duration(seconds: 8)));
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('isSshAlive is false on a closed port', () async {
    // Bind and release to get a guaranteed-free port.
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();
    expect(await probe({}).isSshAlive(port), isFalse);
  });

  test('isSshAlive matches a banner split across TCP chunks', () async {
    // TCP segmentation can land anywhere — 'SSH' straddling two
    // packets must still count. Per-chunk matching misses it and the
    // port reports dead while the guest is perfectly reachable.
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((sock) async {
      // Split INSIDE the 'SSH-' protocol id, and use a banner whose
      // software string has no 'SSH' substring of its own — per-chunk
      // matching must fail on both halves.
      sock.add('S'.codeUnits);
      await sock.flush();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      sock.add('SH-2.0-dropbear_2024.85\r\n'.codeUnits);
      await sock.flush();
    });

    expect(await probe({}).isSshAlive(server.port), isTrue);
  }, timeout: const Timeout(Duration(seconds: 15)));
}
