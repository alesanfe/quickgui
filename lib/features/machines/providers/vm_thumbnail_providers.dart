import 'dart:async';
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
import 'package:quickgui/shared/providers/window_visibility_provider.dart';

/// Per-VM console thumbnail (S-11): frames decoded from the screendump
/// stream under `<vmdir>/.thumbnails/<vm>.ppm`, refreshed via
/// `quickemu --screenshot` while the VM runs. The stream yields the
/// frame ring (newest last, capped at [_maxFrames]) so rows can play
/// a flipbook animation; stopped VMs and custom images yield a single
/// static frame. Missing/failed captures yield whatever is on disk —
/// the row falls back to the OS icon when nothing decodes.
typedef VmThumbRequest = ({String vm, String conf, bool running});

/// VM-001: bound concurrent `quickemu --screenshot` spawns — scrolling
/// a large list must not fan out one QMP process per visible row.
/// Non-blocking: a thumbnail refresh is opportunistic — when all slots
/// are busy the previous frame stays and the next tick retries.
int _screenshotInFlight = 0;
const int _maxScreenshotInFlight = 4;

bool _tryAcquireScreenshotSlot() {
  if (_screenshotInFlight >= _maxScreenshotInFlight) return false;
  _screenshotInFlight++;
  return true;
}

void _releaseScreenshotSlot() => _screenshotInFlight--;

/// Frames kept per VM — ~16 s of console history at the capture
/// cadence, played back as a subtle flipbook.
const int _maxFrames = 8;

/// Capture cadence for running VMs. Deliberately slower than the
/// metrics sampler: a screendump is a full framebuffer write, not a
/// counter read.
const _captureInterval = Duration(seconds: 2);

// ignore: specify_nonobvious_property_types
final vmThumbnailProvider = StreamProvider.autoDispose
    .family<List<ui.Image>, VmThumbRequest>((ref, req) async* {
      final prefs = ref.read(preferencesRepositoryProvider);
      if (await prefs.getAs<bool>(prefLiveThumbnails) == false) return;
      final dir = p.join(p.dirname(req.conf), '.thumbnails');
      // Ownership contract: the provider NEVER disposes yielded
      // images — the consuming widget owns every ui.Image it receives
      // (it disposes frames that leave the ring on update and all of
      // them on unmount). Evicted frames stay alive until the widget
      // drops them, which is what keeps a mid-flipbook frame paintable.
      final images = <ui.Image>[];
      // Cancellable delay — a pending Future.delayed timer would
      // outlive the provider on dispose.
      Timer? pendingTimer;
      ref.onDispose(() => pendingTimer?.cancel());
      Future<void> wait(Duration d) {
        final done = Completer<void>();
        pendingTimer = Timer(d, done.complete);
        return done.future;
      }

      Future<ui.Image?> decode(File f) async {
        try {
          // 256 px cap: rows render at 48×32 — decoding the native
          // framebuffer would cache a multi-MB texture per VM.
          return await decodePpm(await f.readAsBytes(), maxDimension: 256);
        } catch (_) {
          return null; // corrupt capture — placeholder instead of a crash
        }
      }

      // ORG-03: a user-provided image wins over live capture — any
      // `<vm>.custom.{png,jpg,jpeg,webp}` in .thumbnails is decoded
      // through the Flutter codecs and the capture loop is skipped.
      if (Directory(dir).existsSync()) {
        for (final e in Directory(dir).listSync()) {
          final name = p.basename(e.path);
          if (name.startsWith('${req.vm}.custom.') && e is File) {
            try {
              // targetWidth downsamples during decode — a 4K custom
              // image doesn't pin a full-res texture for a row avatar.
              final codec = await ui.instantiateImageCodec(
                await e.readAsBytes(),
                targetWidth: 256,
              );
              images.add((await codec.getNextFrame()).image);
              yield List<ui.Image>.unmodifiable(images);
            } catch (_) {
              /* unreadable custom image — icon fallback */
            }
            return;
          }
        }
      }

      final file = File(p.join(dir, '${req.vm}.ppm'));
      // Seed with the last persisted frame so stopped VMs — and the
      // first paint of a running one — show something immediately.
      if (file.existsSync()) {
        final img = await decode(file);
        if (img != null) {
          images.add(img);
          yield List<ui.Image>.unmodifiable(images);
        }
      }
      if (!req.running) return;

      for (;;) {
        if (!ref.mounted) return;
        // QA-05 parity with the metrics sampler: a hidden window
        // can't see thumbnails — skip QMP round-trips until visible.
        while (ref.mounted && ref.read(windowHiddenProvider)) {
          await wait(_captureInterval);
        }
        if (!ref.mounted) return;
        var captured = false;
        if (_tryAcquireScreenshotSlot()) {
          try {
            await file.parent.create(recursive: true);
            // QMP screendump → PPM. Failure is silent: the last known
            // frame (or null) is the honest fallback.
            final r = await runVmActionOrLegacy(
              ref.read(backendProvider),
              'screenshot',
              ['--vm', req.conf, '--screenshot', file.path],
            );
            captured = r.exitCode == 0;
          } catch (_) {
            /* capture failed — keep previous frames */
          } finally {
            _releaseScreenshotSlot();
          }
        }
        if (captured && file.existsSync()) {
          final img = await decode(file);
          if (img != null) {
            images.add(img);
            if (images.length > _maxFrames) images.removeAt(0);
            yield List<ui.Image>.unmodifiable(images);
          }
        }
        await wait(_captureInterval);
      }
    });
