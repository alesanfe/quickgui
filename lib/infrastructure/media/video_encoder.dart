import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:quickgui/infrastructure/process/host_process.dart';

/// Encodes captured console frames into real video via the host's
/// ffmpeg (DISP-07). GIF stays the built-in path; this class only runs
/// when `commandAvailable('ffmpeg')` is true — the UI must probe first
/// so hosts without ffmpeg never see the option.
class VideoEncoder {
  const VideoEncoder({this.runner = runHost});

  /// Process runner, injectable for tests (signature matches runHost).
  final Future<ProcessResult> Function(
    String exe,
    List<String> args, {
    String? workingDirectory,
  })
  runner;

  static const supportedFormats = ['mp4', 'webm'];

  /// Writes [frames] as a PNG sequence and encodes them to [format]
  /// (`mp4` → h264/yuv420p, `webm` → vp9) at [fps]. Returns the encoded
  /// bytes, or null when ffmpeg fails — callers fall back to GIF.
  Future<List<int>?> encode(
    List<img.Image> frames, {
    required String format,
    double fps = 2.5,
  }) async {
    if (!supportedFormats.contains(format) || frames.isEmpty) return null;
    final dir = await Directory.systemTemp.createTemp('quickgui-rec-');
    try {
      for (var i = 0; i < frames.length; i++) {
        await File('${dir.path}/f${i.toString().padLeft(4, '0')}.png')
            .writeAsBytes(img.encodePng(frames[i]));
      }
      final out = '${dir.path}/out.$format';
      final r = await runner('ffmpeg', [
        '-y',
        '-framerate',
        '$fps',
        '-i',
        '${dir.path}/f%04d.png',
        if (format == 'mp4') ...[
          '-c:v',
          'libx264',
          '-pix_fmt',
          'yuv420p',
          '-movflags',
          '+faststart',
        ] else ...[
          '-c:v',
          'libvpx-vp9',
          '-pix_fmt',
          'yuv420p',
          '-b:v',
          '0',
          '-crf',
          '32',
        ],
        out,
      ]);
      if (r.exitCode != 0) return null;
      final file = File(out);
      return file.existsSync() ? await file.readAsBytes() : null;
    } catch (_) {
      return null;
    } finally {
      // The PNG sequence is hundreds of MB per recording — every exit
      // path (ffmpeg failure included) must reap the temp dir, or a
      // host whose ffmpeg lacks the codec leaks it on every attempt.
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }
}
