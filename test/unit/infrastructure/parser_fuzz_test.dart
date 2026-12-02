import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/guest_df.dart';
import 'package:quickgui/features/machines/domain/guest_free.dart';
import 'package:quickgui/features/machines/domain/guest_loadavg.dart';
import 'package:quickgui/features/machines/domain/guest_offline.dart';
import 'package:quickgui/features/machines/domain/guest_ps.dart';
import 'package:quickgui/features/machines/domain/guest_windows.dart';
import 'package:quickgui/features/machines/domain/guest_xrandr.dart';
import 'package:quickgui/features/machines/domain/usb_device_classify.dart';
import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:quickgui/features/machines/domain/x509_expiry.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';
import 'package:quickgui/infrastructure/quickemu/vm_event_log.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

/// QA-06: adversarial-input battery for every parser on the trust
/// boundary — .conf content (sourced by bash on the quickemu side),
/// backend stdout envelopes and guest-agent replies. None of these may
/// throw, mis-associate keys or silently corrupt values, whatever the
/// input. A seeded Random keeps failures reproducible.
void main() {
  final random = Random(0x5eed);

  String fuzz([int maxLen = 200]) {
    // BMP-only alphabet: picking a lone surrogate half would produce
    // unencodable UTF-16 — the store rightly refuses that write, which
    // the unpaired-surrogate case below asserts explicitly.
    const alphabet = 'abcXYZ019_=\\"\$` \n\r\t()[]{}.,;:!#%&|<>*?/-áé\'~^@';
    return String.fromCharCodes(
      List.generate(
        random.nextInt(maxLen + 1),
        (_) => alphabet.codeUnitAt(random.nextInt(alphabet.length)),
      ),
    );
  }

  group('conf parsers never throw and never mis-associate keys', () {
    late Directory dir;
    const store = VmConfigFileStore();

    setUp(() => dir = Directory.systemTemp.createTempSync('fuzz-'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('readKeys survives hostile files and metachar keys', () {
      for (var i = 0; i < 200; i++) {
        final path = '${dir.path}/f$i.conf';
        File(path).writeAsStringSync(
          List.generate(random.nextInt(20), (_) => fuzz(80)).join('\n'),
        );
        const keys = ['ram', 'a.b', r'a$b', 'a(b', 'x*y', 'k[0]', r'a\b'];
        expect(
          () => store.readKeys(path, keys),
          returnsNormally,
          reason: 'file $i',
        );
        final result = store.readKeys(path, keys);
        for (final k in keys) {
          expect(result, contains(k));
        }
      }
    });

    test('metachar keys only match their literal name', () {
      final path = '${dir.path}/meta.conf';
      File(path).writeAsStringSync(
        'axb="WRONG"\na.b="RIGHT"\naqb="WRONG2"\na\$b="RIGHT2"\n',
      );
      final result = store.readKeys(path, ['a.b', r'a$b', 'axb']);
      expect(result['a.b'], 'RIGHT');
      expect(result[r'a$b'], 'RIGHT2');
      expect(result['axb'], 'WRONG');
    });

    test('write/read round-trips arbitrary values', () {
      const keys = ['ram', 'a.b', r'a$b', 'a(b', 'x*y', 'k[0]', r'a\b'];
      for (var i = 0; i < 150; i++) {
        final path = '${dir.path}/w$i.conf';
        final key = keys[random.nextInt(keys.length)];
        final value = fuzz(120);
        store.write(path, key, value);
        final read = store.read(path, key);
        final expected = value.replaceAll('\r', '').replaceAll('\n', '');
        expect(read, expected, reason: 'round-trip of ${jsonEncode(value)}');
      }
    });

    test('unpaired surrogates are rejected, never silently mangled', () {
      final path = '${dir.path}/sur.conf';
      // A lone surrogate cannot round-trip through UTF-8 — the staged-
      // write verification must throw instead of persisting mojibake.
      expect(
        () => store.write(path, 'k', 'a\ud800b'),
        throwsA(isA<VmConfigWriteException>()),
      );
      expect(File(path).existsSync(), isFalse);
    });

    test('write never corrupts sibling lines', () {
      final path = '${dir.path}/sib.conf';
      store.write(path, 'keep', r'v"\$`álido');
      for (var i = 0; i < 100; i++) {
        store.write(path, 'fuzzed', fuzz(60));
        expect(store.read(path, 'keep'), r'v"\$`álido');
      }
    });
  });

  group('value codec round-trips and array parser never throws', () {
    test('decode(encode(v)) == v minus stripped newlines', () {
      for (var i = 0; i < 300; i++) {
        final v = fuzz(100);
        expect(
          decodeVmValue(encodeVmValue(v)),
          v.replaceAll('\r', '').replaceAll('\n', ''),
        );
      }
    });

    test('parseVmArray survives fuzz and decodes each element', () {
      for (var i = 0; i < 300; i++) {
        expect(() => parseVmArray(fuzz(60)), returnsNormally);
      }
      final items = List.generate(10, (_) => fuzz(30));
      expect(
        parseVmArray(encodeVmArray(items)),
        items.map((v) => v.replaceAll('\r', '').replaceAll('\n', '')),
      );
    });

    test('validPortForward accepts only numeric host:guest pairs', () {
      for (var i = 0; i < 300; i++) {
        expect(() => validPortForward(fuzz(30)), returnsNormally);
      }
      expect(validPortForward('0:80'), isFalse);
      expect(validPortForward('65536:80'), isFalse);
      expect(validPortForward('-1:80'), isFalse);
      expect(validPortForward('8080:80'), isTrue);
    });
  });

  group('backend/guest output parsers return null rather than crash', () {
    test('os catalogue parsers', () {
      for (var i = 0; i < 300; i++) {
        final s = fuzz();
        expect(() => parseOsCatalogueJson(s), returnsNormally);
        expect(() => parseOsCatalogueCsv(s), returnsNormally);
      }
    });

    test('csv catalogue keeps column positions on quoted commas', () {
      // A display name containing a comma must arrive quoted — a naive
      // split(',') shifts every later column and mis-identifies the OS.
      const csv =
          'Display Name,OS,Release,Option,Downloader\n'
          '"ReactOS, Community",reactos,latest,,curl\n'
          'plain,plainos,1.0,opt,wget\n'
          '"say ""hi""",quoted,2.0,,axel\n';
      final rows = parseOsCatalogueCsv(csv);
      expect(rows[0], ['ReactOS, Community', 'reactos', 'latest', '', 'curl']);
      expect(rows[1], ['plain', 'plainos', '1.0', 'opt', 'wget']);
      expect(rows[2], ['say "hi"', 'quoted', '2.0', '', 'axel']);
    });

    test('envelope extension types never throw on wrong-typed values', () {
      // A corrupt ops-journal line or half-written stats payload must
      // degrade to null/empty at getter time — TypeError here crashes
      // the activity view or the monitor card.
      const hostile = <String, dynamic>{
        'operationId': 42,
        'id': true,
        'type': ['x'],
        'state': 3.14,
        'vm': <String, dynamic>{},
        'profile': 7,
        'seq': 'notnum',
        'progress': 'x',
        'error': 0,
        'message': false,
        'steps': 'notalist',
        'event': 9,
        'data': 'notamap',
        'cpus': 'notnum',
        'ram': <Object?>[],
        'memory': 'notamap',
        'disk_bytes': true,
        'block': 'notamap',
        'net': 5,
        'blockio': {'return': 'notalist'},
        'pid': 'x',
        'runtime': 'y',
        'allowedOps': 'z',
        'name': 1,
        'tag': 2,
        'date': 's',
        'size': <String, dynamic>{},
        'file': <Object?>[],
        'desc': 0,
        'deletedAt': 4,
        'capabilities': 'nope',
        'schemaVersion': 'v',
        'applicationVersion': 0,
        'os_name': 1,
        'alive': 'yes',
        'exitCode': 'rc',
        'stdout': 0,
        'ok': 'maybe',
        'frozen': 'no',
        'bdf': <Object?>[],
        'driver': 9,
        'iommuGroup': 'g',
        'class': 0,
        'guest_os': <Object?>[],
        'output': 1,
        'code': 2,
        'provider': 3,
        'warnings': 'w',
        'interactive': 'i',
        'vms': 'x',
      };
      expect(() {
        const op = OperationEntry(hostile);
        op.id;
        op.type;
        op.state;
        op.vm;
        op.seq;
        op.steps;
        const j = JournalEvent(hostile);
        j.seq;
        j.type;
        j.data;
        const st = VmStats(hostile);
        st.cpus;
        st.cpuCount;
        st.balloonBytes;
        st.blockTotals;
        st.netdevTotals;
        st.blockIoErrors;
        const i2 = VmInspection(hostile);
        i2.pid;
        i2.allowedOps;
        const sn = SnapshotEntry(hostile);
        sn.name;
        sn.date;
        sn.depth;
        const t2 = TrashEntry(hostile);
        t2.vm;
        t2.size;
        const b = BackupEntry(hostile);
        b.name;
        b.size;
        const c = BackendCapabilities(hostile);
        c.capabilities;
        c.supports('x');
        const h = HostInfo(hostile);
        h.schemaVersion;
        const g = GuestInfo(hostile);
        g.osName;
        const p2 = GuestPing(hostile);
        p2.alive;
        const e = GuestExecResult(hostile);
        e.exitCode;
        e.stdout;
        const tr = GuestTransferResult(hostile);
        tr.ok;
        const f = GuestFsFreezeResult(hostile);
        f.ok;
        f.frozenCount;
        const v = VfioDevice(hostile);
        v.bdf;
        v.isNetwork;
        const inv = InventoryEntry(hostile);
        inv.guestOs;
        const tm = TomlMigration(hostile);
        tm.ok;
        const r = VmJsonReply(hostile);
        r.data;
        const pp = ProvisionPlan(hostile);
        pp.steps;
        pp.interactive;
        const o = BackendOpStatus(hostile);
        o.state;
        o.retryable;
      }, returnsNormally);
      // And well-formed data still flows through.
      const good = VmStats(<String, dynamic>{
        'cpus': {
          'return': [<String, dynamic>{}, <String, dynamic>{}],
        },
        'memory': {
          'return': {'actual': 1024},
        },
        'blockio': {
          'return': [
            {
              'device': 'd0',
              'inserted': {'io-status': 'failed'},
            },
          ],
        },
      });
      expect(good.cpuCount, 2);
      expect(good.balloonBytes, 1024);
      expect(good.blockIoErrors, ['d0:failed']);
    });

    test('journal event parser', () {
      for (var i = 0; i < 300; i++) {
        expect(() => VmEvent.tryParse(fuzz(150)), returnsNormally);
      }
      // seq-shaped but wrong-typed fields must degrade to null/empty,
      // never throw (the journal file is backend-written but editable).
      for (final line in [
        '{"seq":"1"}',
        '{"seq":1.5}',
        '{"seq":1,"event":123,"vm":[1],"pid":"x","ts":42,"data":"y"}',
        '{"seq":-9999999999999999,"event":"vm.crashed"}',
      ]) {
        expect(() => VmEvent.tryParse(line), returnsNormally);
      }
      expect(
        VmEvent.tryParse('{"seq":1,"event":"vm.started","vm":"a"}'),
        isNotNull,
      );
      expect(VmEvent.tryParse('{"event":"vm.started"}'), isNull);
    });

    test('guest-agent metric parsers', () {
      for (var i = 0; i < 300; i++) {
        final s = fuzz();
        expect(() => parseFreeK(s), returnsNormally, reason: s);
        expect(() => parseDfKT(s), returnsNormally, reason: s);
        expect(() => parseLoadavg(s), returnsNormally, reason: s);
      }
      // Field counts and units must be wrong-proofed.
      expect(parseFreeK('Mem: not-a-number 1 2 3'), isNull);
      expect(parseLoadavg('a b c'), isNull);
      expect(parseDfKT('df: no file systems processed'), isNull);
    });

    test('windows CSV parsers', () {
      for (var i = 0; i < 300; i++) {
        final s = fuzz();
        expect(() => parseWinMemCsv(s), returnsNormally, reason: s);
        expect(() => parseWinDiskCsv(s), returnsNormally, reason: s);
        expect(() => parseWinProcCsv(s), returnsNormally, reason: s);
        expect(() => parseWinLoadCsv(s), returnsNormally, reason: s);
      }
      // CSV headers alone or malformed rows must not yield half-parsed
      // results presented as real metrics.
      expect(parseWinMemCsv('Total,Free\n'), isNull);
      expect(parseWinLoadCsv('"CpuQueue","Pct"\n"x","y"'), isNull);
    });

    test('virt-ls offline listing parser', () {
      for (var i = 0; i < 300; i++) {
        final s = fuzz();
        expect(() => parseVirtLs(s), returnsNormally, reason: s);
      }
      // '.'/'..' and 'total N' preamble lines are skipped, never
      // surfaced as files.
      final entries = parseVirtLs(
        'total 4\n'
        'drwxr-xr-x  2 root root 4096 Jan  1  1970 .\n'
        'drwxr-xr-x 24 root root 4096 Jan  1  1970 ..\n'
        '-rw-r--r--  1 root root  220 Jan  1  1970 .bash_logout\n',
      );
      expect(entries, isNotNull);
      expect(entries!.map((e) => e.name), isNot(contains('..')));
      expect(entries.map((e) => e.name), contains('.bash_logout'));
    });

    test('guest ps parser', () {
      for (var i = 0; i < 300; i++) {
        final s = fuzz();
        expect(() => parsePsAux(s), returnsNormally, reason: s);
      }
      // Header-only and empty input yield null (nothing parseable),
      // matching the "no structured output" contract.
      expect(parsePsAux('USER PID %CPU\n'), isNull);
      expect(parsePsAux(''), isNull);
    });

    test('xrandr output parser', () {
      for (var i = 0; i < 300; i++) {
        final s = fuzz();
        expect(() => parseXrandrOutputs(s), returnsNormally, reason: s);
      }
      expect(parseXrandrOutputs(''), isNull);
      // Wayland sessions have no xrandr — the parser must not invent
      // outputs from unrelated text.
      expect(parseXrandrOutputs("can't find display"), isNull);
    });

    test('x509 notAfter parser', () {
      for (var i = 0; i < 300; i++) {
        final s = fuzz();
        expect(() => parseX509NotAfter(s), returnsNormally, reason: s);
      }
      expect(parseX509NotAfter(''), isNull);
      expect(parseX509NotAfter('notAfter=not a date'), isNull);
      // A real openssl line parses to the documented instant.
      expect(parseX509NotAfter('notAfter=Feb 14 12:00:00 2030 GMT'), isNotNull);
    });

    test('usb device classification', () {
      for (var i = 0; i < 300; i++) {
        final s = fuzz();
        expect(() => looksLikeWebcam(s), returnsNormally, reason: s);
        expect(
          () => webcamsFirst<String>([s, 'cam'], (x) => x),
          returnsNormally,
          reason: s,
        );
      }
    });
  });

  test('parseVariantsJson survives a malformed tags field', () {
    // One variant carrying a non-List `tags` must not nuke the whole
    // availability matrix — the cast threw inside the comprehension
    // and the outer catch returned null for every entry.
    final json = jsonEncode({
      'ok': true,
      'data': {
        'variants': [
          {
            'os': 'ubuntu',
            'release': '24.04',
            'edition': '',
            'arch': 'amd64',
            'available': true,
            'tags': 'oops-not-a-list',
          },
          {
            'os': 'debian',
            'release': '12',
            'edition': '',
            'arch': 'arm64',
            'available': false,
            'reason': 'no image',
            'tags': ['netinst'],
          },
        ],
      },
    });
    final variants = parseVariantsJson(json);
    expect(variants, isNotNull);
    expect(variants, hasLength(2));
    expect(variants!.first.os, 'ubuntu');
    expect(variants.last.arch, 'arm64');
    expect(variants.last.tags, ['netinst']);
  });

  test('parseOsCatalogueJson skips a non-Map row instead of nulling all', () {
    // A stray scalar element in the catalogue array threw on
    // `e['Display Name']` and the outer catch returned null — losing
    // every OS row because of one bad entry.
    final rows = parseOsCatalogueJson(
      jsonEncode([
        {
          'Display Name': 'Ubuntu 24.04',
          'OS': 'ubuntu',
          'Release': '24.04',
          'Option': '',
          'Downloader': 'quickget',
        },
        'corrupt-scalar-row',
        {
          'Display Name': 'Debian 12',
          'OS': 'debian',
          'Release': '12',
          'Option': '',
          'Downloader': 'quickget',
        },
      ]),
    );
    expect(rows, isNotNull);
    expect(rows, hasLength(2));
    expect(rows!.first[0], 'Ubuntu 24.04');
    expect(rows.last[1], 'debian');
  });
}
