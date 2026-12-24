import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/presentation/details/vm_console_page.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import 'package:image/image.dart' as img;

import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// Screendump-path backend: `monitorCommand('screendump <path>')` writes
/// a valid P6 PPM at the requested path so `_grab` decodes a real frame.
class _ScreendumpBackend extends FakeVirtualizationBackend {
  static final Uint8List _ppm = () {
    const w = 16;
    const h = 16;
    final b = BytesBuilder()..add('P6\n$w $h\n255\n'.codeUnits);
    b.add(Uint8List(w * h * 3));
    return b.takeBytes();
  }();

  @override
  Future<ProcResult> monitorCommand(String target, String command) async {
    const prefix = 'screendump ';
    if (command.startsWith(prefix)) {
      File(command.substring(prefix.length).trim()).writeAsBytesSync(_ppm);
    }
    return const ProcResult(0, '', '');
  }
}

/// Screendump backend whose framebuffer size the test flips mid-run —
/// simulates a guest resolution change while a recording is capturing.
/// 16x16 solid red becomes 8x8 solid green.
class _ResizingScreendumpBackend extends FakeVirtualizationBackend {
  bool small = false;
  int grabs = 0;
  final grabSizes = <int>[];

  static Uint8List _ppm(int w, int h, List<int> rgb) {
    final b = BytesBuilder()..add('P6\n$w $h\n255\n'.codeUnits);
    for (var i = 0; i < w * h; i++) {
      b.add(rgb);
    }
    return b.takeBytes();
  }

  Uint8List get _current =>
      small ? _ppm(8, 8, const [0, 255, 0]) : _ppm(16, 16, const [255, 0, 0]);

  @override
  Future<ProcResult> monitorCommand(String target, String command) async {
    const prefix = 'screendump ';
    if (command.startsWith(prefix)) {
      grabs++;
      grabSizes.add(small ? 8 : 16);
      File(command.substring(prefix.length).trim()).writeAsBytesSync(_current);
    }
    return const ProcResult(0, '', '');
  }
}

/// DISP-07 recording destination: "VM folder" must write under
/// `<vmdir>/recordings/` — the VM directory is `<pooldir>/<vm>/`, one
/// level BELOW the conf's directory (`<pooldir>/<vm>.conf`).
///
/// Harness note: dart:io awaits inside a testWidgets body never
/// complete (FakeAsync zone), so all file setup lives in setUp and
/// assertions use synchronous existsSync/listSync. Real IO the widget
/// performs (readAsBytes, writeAsBytes) is drained via runAsync.

/// Byte length of the first .gif in [dir], or -1 when none exists.
/// Used as a stability probe: writeAsBytes is not atomic, so a .gif
/// whose size is non-zero and unchanged across two drain rounds is
/// complete, while a partial write is still growing.
int _firstGifSize(Directory dir) {
  if (!dir.existsSync()) return -1;
  for (final f in dir.listSync().whereType<File>()) {
    if (f.path.endsWith('.gif')) return f.lengthSync();
  }
  return -1;
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory pool;

  setUp(() async {
    pool = await Directory.systemTemp.createTemp('qg-rec-pool');
    // Layout: <pool>/x.conf + <pool>/x/ — and deliberately NO x.ports
    // so the console takes the screendump path (no VNC endpoint).
    await Directory(p.join(pool.path, 'x')).create();
    File(p.join(pool.path, 'x.conf')).writeAsStringSync('name="x"\n');
  });

  tearDown(() async {
    await pool.delete(recursive: true);
  });

  testWidgets('a VM-folder recording lands inside the VM directory', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(_ScreendumpBackend()),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
        ],
        child: testApp(
          home: VmConsolePage(vm: 'x', confPath: p.join(pool.path, 'x.conf')),
        ),
      ),
    );

    // Drain until the first screendump decodes into _frame (RawImage).
    // runAsync gives the real file/codec futures event-loop turns;
    // pump advances the fake clock for timers.
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 80));
      if (find.byType(RawImage).evaluate().isNotEmpty) break;
    }
    expect(find.byType(RawImage), findsOneWidget);

    // Start recording — the button flips to a stop icon.
    await tester.tap(find.byIcon(Icons.fiber_manual_record));
    await tester.pump();
    // Capture ticks run every 400ms of FAKE time — pump past several
    // intervals while runAsync drains each tick's toByteData IO.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 450));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
    }

    await tester.tap(find.byIcon(Icons.stop_circle));
    await tester.pump();
    // _saveRecording is unawaited — GIF encode + dialog need drains.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 80));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      if (find.textContaining('VM folder').evaluate().isNotEmpty) break;
    }
    expect(find.textContaining('VM folder'), findsOneWidget);
    await tester.tap(find.textContaining('VM folder'));
    await tester.pump();

    // recDir.create + writeAsBytes are real IO — drain, then assert
    // synchronously (no dart:io awaits inside the fake zone). The
    // encode time is load-dependent, so drain until the artifact
    // lands instead of a fixed number of rounds: under full-suite
    // load ten rounds need not be enough, and when the encoder is
    // fast the extra budget is never spent.
    final vmRecordings = Directory(p.join(pool.path, 'x', 'recordings'));
    // writeAsBytes is not atomic: the .gif appears before its content
    // lands, so existence alone is not a safe sync point. Wait until
    // the same non-zero size is observed in two consecutive drains —
    // a finished write is stable, a partial one is still growing.
    var lastSize = -1;
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 40));
      final size = _firstGifSize(vmRecordings);
      if (size > 0 && size == lastSize) break;
      lastSize = size;
    }

    expect(
      vmRecordings.existsSync(),
      isTrue,
      reason: 'recordings must live under <vmdir>/recordings',
    );
    expect(
      vmRecordings.listSync().whereType<File>().where(
        (f) => f.path.endsWith('.gif'),
      ),
      isNotEmpty,
    );
    expect(
      Directory(p.join(pool.path, 'recordings')).existsSync(),
      isFalse,
      reason: "the pool root must not collect every VM's recordings",
    );
  });

  // A guest resolution change mid-recording used to leave
  // heterogeneous frames in _recFrames — the GIF encoder anchors a
  // smaller frame at the canvas origin, so the transition segment
  // rendered as a corner patch over stale pixels. Frames must be
  // normalized to one size before encode.
  testWidgets('recording survives a mid-capture resolution change', (
    tester,
  ) async {
    final backend = _ResizingScreendumpBackend();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
        ],
        child: testApp(
          home: VmConsolePage(vm: 'x', confPath: p.join(pool.path, 'x.conf')),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 80));
      if (find.byType(RawImage).evaluate().isNotEmpty) break;
    }
    expect(find.byType(RawImage), findsOneWidget);

    await tester.tap(find.byIcon(Icons.fiber_manual_record));
    await tester.pump();
    // A few 16x16 red frames.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 450));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
    }
    // Guest shrinks to 8x8 — the next screendump grabs decode the new
    // size while captures keep ticking. _grab's real IO (file read +
    // codec) needs generous runAsync windows or _busy skips ticks.
    backend.small = true;
    // Starvation ceilings, not timing expectations: under full-suite
    // load the codec/file IO can lose several seconds per tick, so the
    // capture loop gets far more iterations than a quiet box needs —
    // the contains(8) guard exits early whenever a grab lands.
    for (var i = 0; i < 15 && !backend.grabSizes.contains(8); i++) {
      await tester.pump(const Duration(seconds: 2));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(backend.grabSizes, contains(8));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 450));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
    }

    await tester.tap(find.byIcon(Icons.stop_circle));
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 80));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      if (find.textContaining('VM folder').evaluate().isNotEmpty) break;
    }
    expect(find.textContaining('VM folder'), findsOneWidget);
    await tester.tap(find.textContaining('VM folder'));
    await tester.pump();
    // Same stable-size drain as the sibling scenario: the artifact
    // must be complete, not merely present — writeAsBytes is not
    // atomic and a partial GIF fails to decode.
    final vmRecordings = Directory(p.join(pool.path, 'x', 'recordings'));
    var lastSize = -1;
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 40));
      final size = _firstGifSize(vmRecordings);
      if (size > 0 && size == lastSize) break;
      lastSize = size;
    }

    final gifs = vmRecordings
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.gif'))
        .toList();
    expect(gifs, isNotEmpty);
    final anim = img.decodeGif(gifs.first.readAsBytesSync());
    expect(anim, isNotNull);
    expect(
      backend.grabs,
      greaterThanOrEqualTo(3),
      reason:
          'the screendump grab must run before, during and after '
          'the resolution flip for the scenario to exercise the bug',
    );
    expect(
      backend.grabSizes,
      containsAll(<int>[16, 8]),
      reason: 'expected at least one 8x8 grab after the flip',
    );
    // Frames captured during the 8x8-green period must cover the whole
    // 16x16 canvas — a raw 8x8 frame would leave the bottom-right
    // quadrant showing whatever the previous frame had there.
    var sawFullGreen = false;
    for (final f in anim!.frames) {
      if (f.width != 16 || f.height != 16) continue;
      final tl = f.getPixel(2, 2);
      final br = f.getPixel(13, 13);
      bool greenish(img.Pixel p) => p.g > 150 && p.r < 120 && p.b < 120;
      if (greenish(tl) && greenish(br)) {
        sawFullGreen = true;
        break;
      }
    }
    expect(
      sawFullGreen,
      isTrue,
      reason:
          'a small-frame capture must be normalized to the canvas, '
          'not anchored at the origin leaving stale pixels',
    );
  });
}
