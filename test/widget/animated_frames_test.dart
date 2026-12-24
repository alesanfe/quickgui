import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/components/molecules/animated_frames.dart';

Future<ui.Image> _image(int seed) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 8, 8),
    Paint()..color = Color(0xFF000000 | seed),
  );
  return recorder.endRecording().toImage(8, 8);
}

void main() {
  // NOTE: AnimatedFrames owns every ui.Image it receives — tests must
  // NOT dispose them manually; the widget releases frames that leave
  // the ring on update and all of them on unmount.
  testWidgets('cycles frames on the flipbook timer', (tester) async {
    final a = await _image(0x111111);
    final b = await _image(0x222222);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnimatedFrames(
            frames: [a, b],
            width: 16,
            height: 16,
            frameInterval: const Duration(milliseconds: 100),
          ),
        ),
      ),
    );
    await tester.pump();
    RawImage raw() => tester.widget<RawImage>(find.byType(RawImage));
    expect(identical(raw().image, a), isTrue);
    await tester.pump(const Duration(milliseconds: 150));
    expect(identical(raw().image, b), isTrue);
    // +100 ms → t=250, two ticks total → index wraps to a.
    await tester.pump(const Duration(milliseconds: 100));
    expect(identical(raw().image, a), isTrue);
  });

  testWidgets('single frame renders statically without a timer', (
    tester,
  ) async {
    final a = await _image(0x333333);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnimatedFrames(frames: [a], width: 16, height: 16),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final raw = tester.widget<RawImage>(find.byType(RawImage));
    expect(identical(raw.image, a), isTrue);
  });

  testWidgets('empty frames render nothing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AnimatedFrames(frames: [])),
      ),
    );
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('shrink/grow updates repaint without crashing', (tester) async {
    final a = await _image(0x444444);
    final b = await _image(0x555555);
    final c = await _image(0x666666);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AnimatedFrames(frames: [a, b])),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AnimatedFrames(frames: [b, c])),
      ),
    );
    await tester.pump();
    final raw = tester.widget<RawImage>(find.byType(RawImage));
    expect(identical(raw.image, b) || identical(raw.image, c), isTrue);
    // Empty update disposes every held frame; unmount stays clean.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AnimatedFrames(frames: [])),
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpAndSettle();
  });

  testWidgets('disableAnimations freezes the flipbook on the newest frame', (
    tester,
  ) async {
    // QGUI-P1-057: the platform reduce-motion flag stops the cycling
    // timer entirely — no continuous decorative animation — and pins
    // the newest frame so the thumbnail never reads as stale.
    final a = await _image(0x777777);
    final b = await _image(0x888888);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            body: AnimatedFrames(
              frames: [a, b],
              width: 16,
              height: 16,
              frameInterval: const Duration(milliseconds: 100),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    RawImage raw() => tester.widget<RawImage>(find.byType(RawImage));
    expect(identical(raw().image, b), isTrue);
    // Well past several tick intervals — the frame must not move.
    await tester.pump(const Duration(milliseconds: 500));
    expect(identical(raw().image, b), isTrue);
  });

  testWidgets('leaving reduce-motion resumes the flipbook', (tester) async {
    final a = await _image(0x999999);
    final b = await _image(0xaaaaaa);
    Widget wrap(bool reduced) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: MaterialApp(
        home: Scaffold(
          body: AnimatedFrames(
            frames: [a, b],
            width: 16,
            height: 16,
            frameInterval: const Duration(milliseconds: 100),
          ),
        ),
      ),
    );
    await tester.pumpWidget(wrap(true));
    await tester.pump();
    RawImage raw() => tester.widget<RawImage>(find.byType(RawImage));
    expect(identical(raw().image, b), isTrue);
    await tester.pumpWidget(wrap(false));
    await tester.pump();
    // Unpinned, the ring renders by index again — index 0 is the
    // first (oldest) frame.
    expect(identical(raw().image, a), isTrue);
    await tester.pump(const Duration(milliseconds: 150));
    // Cycling again — one tick moved the index to the newest frame.
    expect(identical(raw().image, b), isTrue);
  });
}
