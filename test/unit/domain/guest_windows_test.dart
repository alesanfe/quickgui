import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/guest_windows.dart';

void main() {
  group('parseWinMemCsv', () {
    test('parses Win32_OperatingSystem CSV into byte counts', () {
      final parsed = parseWinMemCsv(
        '#TYPE Selected.System.Management.Automation.PSObject\n'
        '"TotalVisibleMemorySize","FreePhysicalMemory"\n'
        '"8388608","4194304"\n',
      );
      expect(parsed, isNotNull);
      expect(parsed!['total'], 8388608 * 1024);
      expect(parsed['free'], 4194304 * 1024);
      expect(parsed['used'], (8388608 - 4194304) * 1024);
    });

    test('non-CSV output returns null (caller shows raw text)', () {
      expect(parseWinMemCsv('free -k\nMem: 123'), isNull);
      expect(parseWinMemCsv(''), isNull);
    });
  });

  group('parseWinDiskCsv', () {
    test('parses fixed-disk rows', () {
      final rows = parseWinDiskCsv(
        '"DeviceID","Size","FreeSpace"\n'
        '"C:","100000000000","40000000000"\n'
        '"D:","500000000000","499000000000"\n',
      );
      expect(rows, hasLength(2));
      expect(rows![0].device, 'C:');
      expect(rows[0].used, 60000000000);
      expect(rows[1].free, 499000000000);
    });
  });

  group('parseWinProcCsv', () {
    test('parses top-process rows', () {
      final rows = parseWinProcCsv(
        '"Name","Id","CPU","WorkingSet64"\n'
        '"chrome","4242","123.5","104857600"\n'
        '"svchost","100","","1048576"\n',
      );
      expect(rows, hasLength(2));
      expect(rows![0].name, 'chrome');
      expect(rows[0].cpu, 123.5);
      expect(rows[1].cpu, 0); // empty CPU column → 0
      expect(rows[1].workingSet, 1048576);
    });

    test('an unquoted empty field does not shift the columns', () {
      // ConvertTo-Csv emits $null as a bare empty field — the regex
      // cell reader dropped it, shifting WorkingSet64 into the CPU
      // slot and leaving WorkingSet64 missing → whole list → null.
      final rows = parseWinProcCsv(
        'Name,Id,CPU,WorkingSet64\n'
        'svchost,100,,1048576\n'
        'chrome,4242,123.5,104857600\n',
      );
      expect(rows, isNotNull);
      expect(rows, hasLength(2));
      expect(rows![0].name, 'svchost');
      expect(rows[0].cpu, 0);
      expect(rows[0].workingSet, 1048576);
      expect(rows[1].name, 'chrome');
      expect(rows[1].cpu, 123.5);
      expect(rows[1].workingSet, 104857600);
    });

    test('escaped quotes and commas inside quoted fields stay intact', () {
      // "" is the CSV escape for a literal quote; the regex reader
      // split it into two cells and shifted every later column.
      final parsed = parseWinLoadCsv(
        'LoadPercentage,Note,Processes\n'
        '"37","say ""hi"", ok","142"\n',
      );
      expect(parsed, {'Load %': 37, 'Processes': 142});
    });
  });

  group('parseWinLoadCsv', () {
    test('parses load percentage and process count', () {
      final parsed = parseWinLoadCsv(
        '"LoadPercentage","Processes"\n"37","142"\n',
      );
      expect(parsed, {'Load %': 37, 'Processes': 142});
    });
  });
}
