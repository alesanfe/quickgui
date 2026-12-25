import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:quickgui/infrastructure/media/video_encoder.dart';

void main() {
  List<img.Image> frames(int n) => [
    for (var i = 0; i < n; i++) img.Image(width: 8, height: 8),
  ];

  test('rejects unsupported formats and empty input', () async {
    const enc = VideoEncoder();
    expect(await enc.encode(frames(2), format: 'avi'), isNull);
    expect(await enc.encode(const [], format: 'mp4'), isNull);
  });

  test('mp4 args request h264/yuv420p over a PNG sequence', () async {
    List<String>? args;
    String? exe;
    final enc = VideoEncoder(
      runner: (e, a, {workingDirectory}) async {
        exe = e;
        args = a;
        // Fake ffmpeg: create the expected output file so encode()
        // reads it back as the "encoded" payload.
        final out = a.last;
        File(out).writeAsBytesSync([1, 2, 3]);
        return ProcessResult(0, 0, '', '');
      },
    );
    final bytes = await enc.encode(frames(3), format: 'mp4');
    expect(bytes, [1, 2, 3]);
    expect(exe, 'ffmpeg');
    expect(args, containsAll(['-c:v', 'libx264', '-pix_fmt', 'yuv420p']));
    expect(args!.join(' '), contains('f%04d.png'));
  });

  test('webm args request vp9', () async {
    List<String>? args;
    final enc = VideoEncoder(
      runner: (e, a, {workingDirectory}) async {
        args = a;
        File(a.last).writeAsBytesSync([9]);
        return ProcessResult(0, 0, '', '');
      },
    );
    await enc.encode(frames(1), format: 'webm');
    expect(args, containsAll(['-c:v', 'libvpx-vp9']));
  });

  test('non-zero ffmpeg exit returns null instead of throwing', () async {
    final enc = VideoEncoder(
      runner: (e, a, {workingDirectory}) async =>
          ProcessResult(0, 1, '', 'boom'),
    );
    expect(await enc.encode(frames(2), format: 'mp4'), isNull);
  });

  int stagingDirCount() => Directory.systemTemp
      .listSync()
      .whereType<Directory>()
      .where((d) => d.path.contains('quickgui-rec-'))
      .length;

  test('a failing ffmpeg reaps the PNG staging dir', () async {
    final before = stagingDirCount();
    final enc = VideoEncoder(
      runner: (e, a, {workingDirectory}) async =>
          ProcessResult(0, 1, '', 'boom'),
    );
    expect(await enc.encode(frames(4), format: 'mp4'), isNull);
    // The early return used to skip the delete — hundreds of MB of
    // frames orphaned per failed encode, invisible from the UI.
    expect(stagingDirCount(), before);
  });

  test('a successful encode reaps the PNG staging dir too', () async {
    final before = stagingDirCount();
    final enc = VideoEncoder(
      runner: (e, a, {workingDirectory}) async {
        File(a.last).writeAsBytesSync([1]);
        return ProcessResult(0, 0, '', '');
      },
    );
    expect(await enc.encode(frames(2), format: 'mp4'), isNotNull);
    expect(stagingDirCount(), before);
  });
}
