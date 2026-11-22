import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/infrastructure/vnc/ppm.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

/// Per-VM console thumbnail (S-11): the last known screendump under
/// `<vmdir>/.thumbnails/<vm>.ppm`, refreshed via `quickemu --screenshot`
/// when the VM is running and the file is older than 60 s. Stopped VMs
/// keep their last frame; missing/failed captures return null and the
/// row falls back to the OS icon.
typedef VmThumbRequest = ({String vm, String conf, bool running});

/// VM-001: bound concurrent `quickemu --screenshot` spawns — scrolling
/// a large list must not fan out one QMP process per visible row.
/// Non-blocking: a thumbnail refresh is opportunistic — when all slots
/// are busy the stale frame stays and the next staleness cycle retries.
int _screenshotInFlight = 0;
const int _maxScreenshotInFlight = 4;

bool _tryAcquireScreenshotSlot() {
  if (_screenshotInFlight >= _maxScreenshotInFlight) return false;
  _screenshotInFlight++;
  return true;
}

void _releaseScreenshotSlot() => _screenshotInFlight--;

// ignore: specify_nonobvious_property_types
final vmThumbnailProvider = FutureProvider.family<ui.Image?, VmThumbRequest>((
  ref,
  req,
) async {
  final prefs = ref.read(preferencesRepositoryProvider);
  if (await prefs.getAs<bool>(prefLiveThumbnails) == false) return null;
  final dir = p.join(p.dirname(req.conf), '.thumbnails');
  // ORG-03: a user-provided image wins over live capture — any
  // `<vm>.custom.{png,jpg,jpeg,webp}` in .thumbnails is decoded
  // through the Flutter codecs and screendump refresh is skipped.
  if (Directory(dir).existsSync()) {
    for (final e in Directory(dir).listSync()) {
      final name = p.basename(e.path);
      if (name.startsWith('${req.vm}.custom.') && e is File) {
        try {
          // targetWidth downsamples during decode — a 4K custom image
          // doesn't pin a full-res texture for a 48 px row avatar.
          final codec = await ui.instantiateImageCodec(
            await e.readAsBytes(),
            targetWidth: 256,
          );
          return (await codec.getNextFrame()).image;
        } catch (_) {
          return null; // unreadable custom image — icon fallback
        }
      }
    }
  }
  final file = File(p.join(dir, '${req.vm}.ppm'));
  final stale =
      !file.existsSync() ||
      DateTime.now().difference(file.lastModifiedSync()).inSeconds >= 60;
  if (req.running && stale && _tryAcquireScreenshotSlot()) {
    try {
      await file.parent.create(recursive: true);
      // QMP screendump → PPM. Failure is silent: the last known frame
      // (or null) is the honest fallback.
      try {
        await runVmActionOrLegacy(ref.read(backendProvider), 'screenshot', [
          '--vm',
          req.conf,
          '--screenshot',
          file.path,
        ]);
      } catch (_) {}
    } finally {
      _releaseScreenshotSlot();
    }
  }
  if (!file.existsSync()) return null;
  try {
    // 256 px cap: rows render at 48×32 — decoding the native framebuffer
    // would cache a multi-MB texture per VM for the app's lifetime.
    return await decodePpm(await file.readAsBytes(), maxDimension: 256);
  } catch (_) {
    return null; // corrupt capture — placeholder instead of a crash
  }
});
