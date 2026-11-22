import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/media/recording_rotation.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('rot-'));
  tearDown(() => dir.deleteSync(recursive: true));

  File rec(String name, DateTime mtime) {
    final f = File('${dir.path}/$name')..writeAsBytesSync([0]);
    f.setLastModifiedSync(mtime);
    return f;
  }

  test('keeps the newest `keep` files of the matching format', () {
    final base = DateTime(2025);
    for (var i = 0; i < 12; i++) {
      rec('r$i.mp4', base.add(Duration(seconds: i)));
    }
    expect(rotateRecordings(dir, 'mp4', keep: 10), 2);
    expect(dir.listSync().length, 10);
    // The two oldest were pruned.
    expect(File('${dir.path}/r0.mp4').existsSync(), isFalse);
    expect(File('${dir.path}/r1.mp4').existsSync(), isFalse);
    expect(File('${dir.path}/r11.mp4').existsSync(), isTrue);
  });

  test('other extensions are untouched', () {
    final base = DateTime(2025);
    for (var i = 0; i < 5; i++) {
      rec('r$i.mp4', base.add(Duration(seconds: i)));
      rec('r$i.gif', base.add(Duration(seconds: i)));
    }
    expect(rotateRecordings(dir, 'mp4', keep: 3), 2);
    expect(dir.listSync().where((f) => f.path.endsWith('.gif')).length, 5);
  });

  test('under the cap nothing is removed', () {
    rec('r0.webm', DateTime(2025));
    expect(rotateRecordings(dir, 'webm', keep: 10), 0);
  });
}
