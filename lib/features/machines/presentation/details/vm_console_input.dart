// Console input handling: clipboard sync, key events, grab,
// pointer, fullscreen and sendkey dispatch. Same library, extension
// on _VmConsolePageState.
// ignore_for_file: invalid_use_of_protected_member
part of 'vm_console_page.dart';

/// Characters QEMU's HMP argument splitter treats as delimiters or
/// syntax — stripped from values interpolated into monitor commands.
final _hmpUnsafeNameChars = RegExp('[^A-Za-z0-9._-]');

/// Maps Flutter's `PointerEvent.buttons` bitmask to the VNC button mask
/// (1=left, 2=middle, 4=right). Flutter orders primary/secondary/
/// middle; VNC orders left/middle/right — the middle and secondary
/// bits swap places between the two.
int _vncButtonMask(int buttons) {
  var mask = 0;
  if (buttons & kPrimaryButton != 0) mask |= 1;
  if (buttons & kMiddleMouseButton != 0) mask |= 2;
  if (buttons & kSecondaryButton != 0) mask |= 4;
  return mask;
}

extension on _VmConsolePageState {
  /// Guest pushed text via ServerCutText → host clipboard.
  Future<void> _onGuestCutText(String text) async {
    if (!_clipboardSync || text.isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (e) {
      AppLog.vmLifecycle.warning('guest cut-text clipboard write failed: $e');
    }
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
    compositeRfbRects(fb, vnc.width, vnc.height, rects);
    if (_decoding) return;
    _decoding = true;
    ui.decodeImageFromPixels(
      fb,
      vnc.width,
      vnc.height,
      ui.PixelFormat.bgra8888,
      (image) {
        _decoding = false;
        if (!mounted) {
          image.dispose();
          return;
        }
        setState(() {
          _frame?.dispose();
          _frame = image;
        });
      },
    );
  }

  /// Forwards a PointerEvent to the guest. The Listener lives inside
  /// the framebuffer-sized child, so [pos] already arrives in
  /// framebuffer coordinates regardless of the active scale mode —
  /// FittedBox performs the display transform.
  void _pointer(int mask, Offset pos) {
    final vnc = _vnc;
    if (vnc == null) return;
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
    if (!mounted) return;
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
    final ClipboardData? data;
    try {
      data = await Clipboard.getData('text/plain');
    } catch (e) {
      AppLog.vmLifecycle.warning('clipboard read failed: $e');
      return;
    }
    final text = data?.text;
    if (!mounted || text == null || text.isEmpty) return;
    bool? risky;
    try {
      risky = await ref
          .read(preferencesRepositoryProvider)
          .getAs<bool>(prefConfirmRiskyActions);
    } catch (_) {
      // Unreadable pref — keep the safe default (confirm risky pastes).
    }
    if (text.contains('\n') && (risky ?? true)) {
      if (!mounted) return;
      final ok = await showConfirmDialog(
        context,
        title: context.t('Paste into console'),
        message: context.t(
          'The clipboard contains {0} lines. Sending them will type '
          'each line into the guest — continue?',
          args: ['\n'.allMatches(text).length + 1],
        ),
        confirmLabel: context.t('Paste'),
      );
      if (!ok) return;
    }
    _vnc?.sendCutText(text);
  }

  static const _chordConfirmPrefixes = {'ctrl-alt-delete'};

  /// QEMU `sendkey` chords — sensitive ones ask first (QG-005).
  Future<void> _sendChord(String chord) async {
    if (_chordConfirmPrefixes.contains(chord)) {
      final ok = await showConfirmDialog(
        context,
        title: context.t('Send {0}', args: [chord]),
        message: context.t(
          'This sends a system-level key combination to the guest. '
          'Continue?',
        ),
        confirmLabel: context.t('Send'),
      );
      if (!ok) return;
    }
    await _send('sendkey $chord');
  }

  // ------------------------------------------------------------------
  // Screendump fallback (unchanged behaviour)
  // ------------------------------------------------------------------

  String get _tmpShot => p.join(
    Directory.systemTemp.path,
    // The name lands inside an HMP command line — a space would split
    // the screendump filename into stray arguments, so keep only
    // characters that survive QEMU's argument splitter untouched.
    'quickgui-console-${widget.vm.replaceAll(_hmpUnsafeNameChars, '_')}.ppm',
  );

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
    } catch (e) {
      AppLog.vmLifecycle.warning('console screendump failed: $e');
      if (mounted) {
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
    try {
      final result = await ref
          .read(backendProvider)
          .monitorCommand(widget.vm, command);
      if (!mounted) return;
      if (result.exitCode != 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${result.stdout}${result.stderr}'.trim())),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }
}
