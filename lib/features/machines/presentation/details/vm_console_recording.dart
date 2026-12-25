// Frame-capture recording for the VM console — periodic snapshots
// encoded to GIF on stop, plus destination/format pickers. Same
// library (`part of` vm_console_page), extension on the page State.
// Extension members on _VmConsolePageState are part of the same
// library, but `setState` is @protected on State and the analyzer
// does not treat extension code as State instance members.
// ignore_for_file: invalid_use_of_protected_member
part of 'vm_console_page.dart';

// Recording tuning — moved out of the State class when the cluster
// was extracted; only the recording code reads them.
const _recMaxFrames = 150;
const _recIntervalMs = 400;
const _recMaxWidth = 640;
const _recordingsKeep = 10;

extension on _VmConsolePageState {
  /// QGUI-P1-024 screenshot policy — "no auto-save": the framebuffer is
  /// already in memory (VNC stream or screendump, both modes), so a
  /// still capture needs no backend round-trip and writes NOTHING until
  /// the user picks a destination. This is deliberately separate from
  /// `quickemu --screenshot`, whose timestamped file lands in the VM
  /// directory whether the user wants it or not.
  Future<void> _takeScreenshot() async {
    final frame = _frame;
    if (frame == null) return;
    try {
      final data = await frame.toByteData();
      if (data == null || !mounted) return;
      final width = frame.width;
      final height = frame.height;
      final rgba = data.buffer.asUint8List();
      // PNG encode of a full-resolution frame is CPU-heavy and
      // `Future(fn)` would still run it on the UI isolate — this one
      // really leaves: plain bytes + dimensions cross the isolate
      // boundary, the image construction happens inside.
      final bytes = await Isolate.run<Uint8List>(() {
        final shot = img.Image.fromBytes(
          width: width,
          height: height,
          bytes: rgba.buffer,
          numChannels: 4,
        );
        return img.encodePng(shot);
      });
      if (!mounted) return;
      final target = await FilePicker.saveFile(
        dialogTitle: context.t('Save screenshot'),
        fileName: '${widget.vm}-console.png',
        bytes: bytes,
        mimeType: 'image/png',
      );
      if (target == null || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.t('Saved to {0}', args: ['$target']))),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.t('Could not capture the frame'))),
      );
    }
  }

  /// Toggles frame capture: periodic ui.Image→img.Image snapshots
  /// (downscaled) while recording; on stop encodes an animated GIF via
  /// the `image` package and asks where to save it.
  Future<void> _toggleRecording() async {
    if (_recording) {
      _stopRecording();
      return;
    }
    setState(() {
      _recording = true;
      _recPaused = false;
      _recFrames.clear();
    });
    _captureFrame();
    _recTimer = Timer.periodic(
      const Duration(milliseconds: _recIntervalMs),
      (_) => _captureFrame(),
    );
  }

  /// Pause keeps captured frames but stops grabbing new ones; resume
  /// restarts the ticker where it left off. A paused recording still
  /// encodes whatever was captured on stop.
  void _togglePauseRecording() {
    if (!_recording) return;
    setState(() => _recPaused = !_recPaused);
    if (_recPaused) {
      _recTimer?.cancel();
      _recTimer = null;
    } else {
      _recTimer = Timer.periodic(
        const Duration(milliseconds: _recIntervalMs),
        (_) => _captureFrame(),
      );
    }
  }

  void _stopRecording() {
    _recTimer?.cancel();
    _recTimer = null;
    setState(() {
      _recording = false;
      _recPaused = false;
    });
    unawaited(_saveRecording());
  }

  /// One snapshot per tick — ui.Image → RGBA bytes → img.Image,
  /// downscaled so a long capture stays in tens of MB, not GB.
  /// Fired unawaited from timers/listeners — a bad frame must not
  /// escape to the zone.
  Future<void> _captureFrame() async {
    try {
      final frame = _frame;
      if (frame == null || _recFrames.length >= _recMaxFrames) {
        if (_recFrames.length >= _recMaxFrames) _stopRecording();
        return;
      }
      final data = await frame.toByteData();
      if (data == null || !mounted) return;
      var f = img.Image.fromBytes(
        width: frame.width,
        height: frame.height,
        bytes: data.buffer,
        numChannels: 4,
      );
      if (f.width > _recMaxWidth) {
        f = img.copyResize(
          f,
          width: _recMaxWidth,
          interpolation: img.Interpolation.average,
        );
      }
      // A guest resolution change mid-recording yields frames of a
      // different size — GIF/ffmpeg need a homogeneous canvas, so
      // later frames stretch to the first frame's dimensions instead
      // of anchoring at the origin over stale pixels.
      final first = _recFrames.isEmpty ? null : _recFrames.first;
      if (first != null &&
          (f.width != first.width || f.height != first.height)) {
        f = img.copyResize(
          f,
          width: first.width,
          height: first.height,
          interpolation: img.Interpolation.average,
        );
      }
      f.frameDuration = _recIntervalMs ~/ 10; // GIF delay is centiseconds
      _recFrames.add(f);
      setState(() {});
    } catch (_) {
      // Undecodable/odd-sized frame — skip this tick.
    }
  }

  Future<void> _saveRecording() async {
    try {
      await _saveRecordingUnsafe();
    } catch (_) {
      // Recording export is best-effort — fired unawaited from
      // _stopRecording, a FS/encoder failure must not reach the zone.
    }
  }

  Future<void> _saveRecordingUnsafe() async {
    final frames = List<img.Image>.of(_recFrames);
    _recFrames.clear();
    if (frames.length < 2 || !mounted) return;
    // ffmpeg opens real video formats; without it GIF is the only path.
    var format = 'gif';
    if (_ffmpegAvailable) {
      format = await _pickRecordingFormat() ?? 'gif';
      if (!mounted) return;
    }
    Uint8List? bytes;
    var ext = 'gif';
    var mime = 'image/gif';
    if (format != 'gif') {
      final encoded = await const VideoEncoder().encode(frames, format: format);
      if (encoded != null) {
        bytes = Uint8List.fromList(encoded);
        ext = format;
        mime = format == 'mp4' ? 'video/mp4' : 'video/webm';
      }
      // ffmpeg failure falls through to the GIF path below.
    }
    if (bytes == null) {
      final anim = img.Image(
        width: frames.first.width,
        height: frames.first.height,
      )..frames.addAll(frames);
      // GIF encode is CPU-heavy — run it off the UI isolate.
      bytes = await Future<Uint8List>(
        () => img.encodeGif(anim, samplingFactor: 20),
      );
      ext = 'gif';
      mime = 'image/gif';
    }
    if (!mounted) return;
    // DISP-07 rotation: "VM folder" writes under <vmdir>/recordings/
    // and keeps only the newest _recordingsKeep files per format;
    // "Choose location" preserves the saveFile flow untouched.
    final dest = await _pickRecordingDest();
    if (dest == null || !mounted) return;
    if (dest == 'vm') {
      // The VM directory is <pooldir>/<conf-stem>/ — one level BELOW
      // the conf's directory (<pooldir>/<name>.conf), not the pool
      // root itself. A shared <pooldir>/recordings/ would mix every
      // VM's captures and let rotation delete another VM's files.
      final recDir = Directory(
        p.join(
          p.dirname(widget.confPath),
          p.basenameWithoutExtension(widget.confPath),
          'recordings',
        ),
      );
      await recDir.create(recursive: true);
      final stamp = clock
          .now()
          .toIso8601String()
          .replaceAll(':', '')
          .split('.')
          .first;
      final target = p.join(recDir.path, '${widget.vm}-console-$stamp.$ext');
      File(target).writeAsBytesSync(bytes, flush: true);
      final pruned = rotateRecordings(recDir, ext, keep: _recordingsKeep);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            pruned > 0
                ? context.t(
                    'Saved to {0} — {1} old recording(s) rotated out',
                    args: [target, '$pruned'],
                  )
                : context.t('Saved to {0}', args: [target]),
          ),
        ),
      );
      return;
    }
    // file_picker 12: saveFile writes the bytes itself, returns the URI.
    final target = await FilePicker.saveFile(
      dialogTitle: context.t('Save recording'),
      fileName: '${widget.vm}-console.$ext',
      bytes: bytes,
      mimeType: mime,
    );
    if (target == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.t('Saved to {0}', args: ['$target']))),
    );
  }

  Future<String?> _pickRecordingDest() => showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text(dialogContext.t('Save recording')),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(dialogContext, 'vm'),
          child: Text(
            dialogContext.t(
              'VM folder — auto-rotates, keeps last {0}',
              args: ['$_recordingsKeep'],
            ),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(dialogContext, 'file'),
          child: Text(dialogContext.t('Choose location…')),
        ),
      ],
    ),
  );

  /// Format chooser shown once per recording stop when ffmpeg exists —
  /// GIF keeps zero dependencies, MP4/WebM trade size for quality.
  Future<String?> _pickRecordingFormat() => showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text(dialogContext.t('Recording format')),
      children: [
        for (final f in const ['gif', 'mp4', 'webm'])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, f),
            child: Text(
              f == 'gif'
                  ? 'GIF — ${dialogContext.t('no ffmpeg needed')}'
                  : '${f.toUpperCase()} — ${dialogContext.t('smaller, needs ffmpeg')}',
            ),
          ),
      ],
    ),
  );
}
