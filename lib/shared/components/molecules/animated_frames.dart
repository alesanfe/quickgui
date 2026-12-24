import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Flipbook playback of decoded frames (S-11 animated thumbnails):
/// cycles [frames] at [frameInterval] while more than one frame is
/// available; a single frame renders statically with no timer.
///
/// Ownership: this widget disposes every [ui.Image] it is given that
/// is not part of the latest [frames] list, and all remaining frames
/// on unmount — matching the producer contract in
/// `vmThumbnailProvider`, which never disposes yielded images.
class AnimatedFrames extends StatefulWidget {
  const AnimatedFrames({
    required this.frames,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.frameInterval = const Duration(milliseconds: 400),
    super.key,
  });

  /// Decoded frames, oldest first — the last entry is the newest.
  final List<ui.Image> frames;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Duration frameInterval;

  @override
  State<AnimatedFrames> createState() => _AnimatedFramesState();
}

class _AnimatedFramesState extends State<AnimatedFrames> {
  Timer? _timer;
  int _index = 0;
  List<ui.Image> _owned = const [];

  /// QGUI-P1-057 reduce-motion: the flipbook is a continuous
  /// decorative animation — the one shape the motion budget forbids
  /// outright. When the platform asks for reduced motion the ring
  /// freezes on the newest frame instead of cycling; the frames keep
  /// updating underneath so nothing reads as stale.
  bool _motionReduced = false;

  @override
  void initState() {
    super.initState();
    _owned = List.of(widget.frames);
    _syncTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // MediaQuery is inherited — initState is too early to read it.
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced != _motionReduced) {
      _motionReduced = reduced;
      _syncTimer();
    }
  }

  @override
  void didUpdateWidget(AnimatedFrames oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.frames, widget.frames)) {
      // Frames that left the ring belong to this widget now — release
      // them so evicted screendumps don't pin textures forever.
      for (final img in _owned) {
        if (!widget.frames.contains(img)) {
          try {
            img.dispose();
          } catch (_) {
            /* already disposed elsewhere — never crash a paint */
          }
        }
      }
      _owned = List.of(widget.frames);
      if (_index >= widget.frames.length) _index = 0;
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (widget.frames.length > 1 && !_motionReduced) {
      _timer = Timer.periodic(widget.frameInterval, (_) {
        if (mounted) setState(() => _index++);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final img in _owned) {
      try {
        img.dispose();
      } catch (_) {
        /* already disposed — ignore */
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.frames.isEmpty) return const SizedBox.shrink();
    // Reduced motion pins the newest frame (the last in the ring) —
    // the thumbnail still reflects current machine output, it just
    // does not move.
    final img = _motionReduced
        ? widget.frames.last
        : widget.frames[_index % widget.frames.length];
    return RawImage(
      image: img,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
    );
  }
}
