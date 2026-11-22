// Console input handling: clipboard sync, key events, grab,
// pointer, fullscreen and sendkey dispatch. Same library, extension
// on _VmConsolePageState.
// ignore_for_file: invalid_use_of_protected_member
part of 'vm_console_page.dart';

extension on _VmConsolePageState {
  /// Guest pushed text via ServerCutText → host clipboard.
  Future<void> _onGuestCutText(String text) async {
    if (!_clipboardSync || text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
  }

  // ------------------------------------------------------------------
  // Physical keyboard (QG-001/QG-002)
  // ------------------------------------------------------------------

  /// Handles a hardware key event while the console has focus.
  /// Returns handled so nothing bubbles to app shortcuts while grabbed.
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;

    // Release combo Ctrl+Alt+G — checked before forwarding so it never
    // reaches the guest (QG-002). Either left/right Ctrl counts.
    if (key == LogicalKeyboardKey.keyG &&
        event is KeyDownEvent &&
        (_keyTracker.isHeld(LogicalKeyboardKey.controlLeft) ||
            _keyTracker.isHeld(LogicalKeyboardKey.controlRight)) &&
        (_keyTracker.isHeld(LogicalKeyboardKey.altLeft) ||
            _keyTracker.isHeld(LogicalKeyboardKey.altRight))) {
      _releaseGrab();
      return KeyEventResult.handled;
    }

    // F11 toggles fullscreen host-side; everything else goes to the
    // guest (QG-003).
    if (key == LogicalKeyboardKey.f11 && event is KeyDownEvent) {
      _toggleFullscreen();
      return KeyEventResult.handled;
    }

    // In fullscreen the only way out besides F11 is Esc *when the
    // keyboard is not grabbed* — grabbed Esc belongs to the guest.
    if (key == LogicalKeyboardKey.escape &&
        _fullscreen &&
        !_grabbed &&
        event is KeyDownEvent) {
      _setFullscreen(false);
      return KeyEventResult.handled;
    }

    if (!_grabbed || !_vncActive) return KeyEventResult.ignored;

    final keysym = rfbKeysymFor(event);
    if (keysym == null || keysym < 0) return KeyEventResult.handled;

    final vnc = _vnc;
    if (vnc == null) return KeyEventResult.ignored;

    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      vnc.sendKey(_keyTracker.recordDown(key, keysym), down: true);
    } else if (event is KeyUpEvent) {
      final held = _keyTracker.release(key);
      vnc.sendKey(held ?? keysym, down: false);
    }
    return KeyEventResult.handled;
  }

  /// Sends key-up for every tracked key — prevents "stuck" guest keys
  /// (QG-001 acceptance: release on focus loss and console close).
  void _releaseAllKeys() {
    final vnc = _vnc;
    if (vnc == null) {
      _keyTracker.releaseAll();
      return;
    }
    for (final keysym in _keyTracker.releaseAll()) {
      vnc.sendKey(keysym, down: false);
    }
  }

  /// Ctrl+Alt+G (or losing the window) drops the grab: release the
  /// guest keys first, then unfocus so host shortcuts work again.
  void _releaseGrab() {
    _releaseAllKeys();
    setState(() => _grabbed = false);
    _keyFocus.unfocus();
  }

  void _requestGrab() {
    if (!_prefGrab || !_vncActive) return;
    _keyFocus.requestFocus();
    setState(() => _grabbed = true);
    _armOverlayTimer();
  }

  void _composite(List<RfbRect> rects) {
    final fb = _fb;
    final vnc = _vnc;
    if (fb == null || vnc == null) return;
    final w = vnc.width;
    for (final r in rects) {
      if (r.isCopyRect) {
        // Region copy inside the framebuffer.
        for (var row = 0; row < r.height; row++) {
          final src = ((r.srcY! + row) * w + r.srcX!) * 4;
          final dst = ((r.y + row) * w + r.x) * 4;
          fb.setRange(dst, dst + r.width * 4, fb, src);
        }
      } else {
        final px = r.pixels!;
        for (var row = 0; row < r.height; row++) {
          final dst = ((r.y + row) * w + r.x) * 4;
          final src = row * r.width * 4;
          fb.setRange(dst, dst + r.width * 4, px, src);
          // QEMU's unused byte may be 0 — force opaque alpha.
          for (var i = dst + 3; i < dst + r.width * 4; i += 4) {
            fb[i] = 0xff;
          }
        }
      }
    }
    if (_decoding) return;
    _decoding = true;
    ui.decodeImageFromPixels(fb, w, vnc.height, ui.PixelFormat.bgra8888, (
      image,
    ) {
      _decoding = false;
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _frame?.dispose();
        _frame = image;
      });
    });
  }

  /// Forwards a PointerEvent to the guest. The GestureDetector lives
  /// inside the framebuffer-sized child, so [pos] already arrives in
  /// framebuffer coordinates regardless of the active scale mode —
  /// FittedBox performs the display transform.
  void _pointer(int mask, Offset pos) {
    final vnc = _vnc;
    if (vnc == null) return;
    _pointerMask = mask;
    vnc.sendPointer(
      mask,
      pos.dx.round().clamp(0, vnc.width - 1),
      pos.dy.round().clamp(0, vnc.height - 1),
    );
  }

  // ------------------------------------------------------------------
  // Fullscreen (QG-003)
  // ------------------------------------------------------------------

  Future<void> _toggleFullscreen() => _setFullscreen(!_fullscreen);

  Future<void> _setFullscreen(bool value) async {
    if (_fullscreen == value) return;
    setState(() => _fullscreen = value);
    try {
      await windowManager.setFullScreen(value);
    } catch (e) {
      AppLog.vmLifecycle.warning('setFullScreen($value) failed: $e');
    }
    _armOverlayTimer();
  }

  /// Fullscreen overlay auto-hides after a few idle seconds; any
  /// pointer activity re-arms it so the release shortcut stays visible.
  void _armOverlayTimer() {
    _overlayTimer?.cancel();
    setState(() => _overlayVisible = true);
    _overlayTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _overlayVisible = false);
    });
  }

  // ------------------------------------------------------------------
  // Clipboard (QG-005)
  // ------------------------------------------------------------------

  /// Host → guest: pushes clipboard text as ClientCutText. Multi-line
  /// content asks for confirmation first — pasting several lines into a
  /// console can execute commands unintentionally.
  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text;
    if (!mounted || text == null || text.isEmpty) return;
    final risky = await ref
        .read(preferencesRepositoryProvider)
        .getAs<bool>(prefConfirmRiskyActions);
    if (text.contains('\n') && (risky ?? true)) {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(context.t('Paste into console')),
          content: Text(
            context.t(
              'The clipboard contains {0} lines. Sending them will type '
              'each line into the guest — continue?',
              args: ['\n'.allMatches(text).length + 1],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(context.t('Paste')),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    _vnc?.sendCutText(text);
  }

  static const _chordConfirmPrefixes = {'ctrl-alt-delete'};

  /// QEMU `sendkey` chords — sensitive ones ask first (QG-005).
  Future<void> _sendChord(String chord) async {
    if (_chordConfirmPrefixes.contains(chord)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(context.t('Send {0}', args: [chord])),
          content: Text(
            context.t(
              'This sends a system-level key combination to the guest. '
              'Continue?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(context.t('Send')),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _send('sendkey $chord');
  }

  // ------------------------------------------------------------------
  // Screendump fallback (unchanged behaviour)
  // ------------------------------------------------------------------

  String get _tmpShot =>
      p.join(Directory.systemTemp.path, 'quickgui-console-${widget.vm}.ppm');

  Future<void> _grab() async {
    if (_busy) return;
    _busy = true;
    try {
      // QEMU screendump is an HMP monitor command — going through the
      // port's monitorCommand keeps presentation off the raw-argv path.
      final result = await ref
          .read(backendProvider)
          .monitorCommand(widget.vm, 'screendump $_tmpShot');
      if (!mounted) return;
      if (result.exitCode == 0 && File(_tmpShot).existsSync()) {
        final bytes = await File(_tmpShot).readAsBytes();
        final image = await decodePpm(bytes);
        if (!mounted) {
          image?.dispose();
          return;
        }
        setState(() {
          _frame?.dispose();
          _frame = image;
          _running = image != null;
          _error = image == null ? context.t('Unsupported framebuffer') : null;
        });
      } else {
        setState(() {
          _running = false;
          _frame?.dispose();
          _frame = null;
        });
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _send(String command) async {
    final result = await ref
        .read(backendProvider)
        .monitorCommand(widget.vm, command);
    if (!mounted) return;
    if (result.exitCode != 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${result.stdout}${result.stderr}'.trim())),
      );
    }
  }
}
