import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/guest_ps.dart';

void main() {
  const sample = '''
USER         PID %CPU %MEM    VSZ   RSS TTY      STAT START   TIME COMMAND
root           1  0.1  0.4  21500  8400 ?        Ss   10:00   0:02 /sbin/init
qemu         412 45.3 12.1 999999 12345 pts/0    R+   10:05   1:23 qemu-system-x86_64 -m 4G
alesanfe     777  0.0  0.1  10000  2000 ?        S    10:06   0:00 /usr/lib/gvfs/gvfsd-trash --spawner :1.4
''';

  test('parses a realistic ps aux listing', () {
    final procs = parsePsAux(sample)!;
    expect(procs, hasLength(3));
    expect(procs[1].command, 'qemu-system-x86_64 -m 4G');
    expect(procs[1].cpu, 45.3);
    expect(procs[1].user, 'qemu');
    expect(procs[1].pid, 412);
  });

  test('top limit truncates the list', () {
    final procs = parsePsAux(sample, top: 2)!;
    expect(procs, hasLength(2));
    expect(procs.last.command, startsWith('qemu'));
  });

  test('malformed lines are skipped, empty result returns null', () {
    expect(parsePsAux(''), isNull);
    expect(parsePsAux('USER PID\n'), isNull);
    expect(parsePsAux('header\ngarbage line here\n123 not-a-pid'), isNull);
    // One bad line does not poison the good ones.
    const mixed = '$sample\nnot a process row\n';
    expect(parsePsAux(mixed), hasLength(3));
  });
}
