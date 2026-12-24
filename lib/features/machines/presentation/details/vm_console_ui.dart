// UI sections for the VM console page — same library, extension on
// _VmConsolePageState so all private state stays reachable. The split is
// mechanical; setState calls inside extensions trip the analyzer's
// protected-member check.
// ignore_for_file: invalid_use_of_protected_member
part of 'vm_console_page.dart';

extension on _VmConsolePageState {
  List<Widget> _consoleActions(BuildContext context) {
    return [
      // Keyboard-grab toggle (QG-002) — visible state at all times.
      IconButton(
        tooltip: _grabbed
            ? context.t('Release keyboard (Ctrl+Alt+G)')
            : context.t('Capture keyboard input'),
        isSelected: _grabbed,
        icon: labeledIcon(
          Icon(_grabbed ? Icons.keyboard : Icons.keyboard_outlined),
          _grabbed
              ? context.t('Release keyboard (Ctrl+Alt+G)')
              : context.t('Capture keyboard input'),
        ),
        onPressed: _vncActive ? (_grabbed ? _releaseGrab : _requestGrab) : null,
      ),
      // Scaling mode picker (QG-004).
      PopupMenuButton<ConsoleScaleMode>(
        tooltip: context.t('Console scaling'),
        icon: const Icon(Icons.aspect_ratio),
        initialValue: _scaleMode,
        onSelected: (mode) {
          setState(() => _scaleMode = mode);
          _savePref(
            '$prefConsoleScaleMode${widget.vm}',
            consoleScaleModeName(mode),
          );
        },
        itemBuilder: (context) => [
          _scaleItem(ConsoleScaleMode.fit, context.t('Fit to window')),
          _scaleItem(ConsoleScaleMode.stretch, context.t('Stretch')),
          _scaleItem(ConsoleScaleMode.native, context.t('Native size')),
          _scaleItem(ConsoleScaleMode.integer, context.t('Integer scale')),
          _scaleItem(ConsoleScaleMode.manual, context.t('Manual zoom')),
          _scaleItem(
            ConsoleScaleMode.devicePixels,
            context.t('Device pixels (1:1 physical)'),
          ),
          PopupMenuItem<ConsoleScaleMode>(
            enabled: false,
            child: Text(
              context.t(
                'Host display scale: ×{0}',
                args: [
                  switch (MediaQuery.devicePixelRatioOf(context)) {
                    final d when d == d.truncateToDouble() => '${d.truncate()}',
                    final d => '$d',
                  },
                ],
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem<ConsoleScaleMode>(
            enabled: _vncActive,
            onTap: _pickGuestDpi,
            child: Text(
              _guestDpi == null
                  ? context.t('Guest DPI…')
                  : context.t('Guest DPI: {0}', args: ['$_guestDpi']),
            ),
          ),
        ],
      ),
      // Clipboard sync + paste (QG-005).
      // Paste is the safe direction — an explicit user action that
      // already confirms before typing — so it must NOT be coupled to
      // the passive sync toggle: what needs consent is the guest
      // silently writing the host clipboard, not the user choosing to
      // type their own clipboard into the guest. The gate matches the
      // type field's: paste types through sendkey/HMP, which works in
      // screendump mode exactly like the text below.
      LabeledIconButton(
        icon: Icons.paste,
        label: context.t('Paste clipboard into guest'),
        onPressed: _running ? _pasteClipboard : null,
      ),
      IconButton(
        tooltip: _clipboardSync
            ? context.t('Clipboard sync: on')
            : context.t('Clipboard sync: off'),
        isSelected: _clipboardSync,
        icon: labeledIcon(
          Icon(_clipboardSync ? Icons.sync : Icons.sync_disabled),
          _clipboardSync
              ? context.t('Clipboard sync: on')
              : context.t('Clipboard sync: off'),
        ),
        onPressed: _toggleClipboardSync,
      ),
      // DISP-04: guest resolution follows the window via the agent.
      IconButton(
        tooltip: _autoResize
            ? context.t('Guest auto-resize: on')
            : context.t('Guest auto-resize: off'),
        isSelected: _autoResize,
        icon: labeledIcon(
          Icon(_autoResize ? Icons.fit_screen : Icons.fit_screen_outlined),
          _autoResize
              ? context.t('Guest auto-resize: on')
              : context.t('Guest auto-resize: off'),
        ),
        onPressed: _vncActive
            ? () {
                setState(() => _autoResize = !_autoResize);
                _savePref('$prefConsoleAutoResize${widget.vm}', _autoResize);
                if (_autoResize) _lastRequestedSize = Size.zero;
              }
            : null,
      ),
      // QGUI-P1-024: user-controlled still capture — nothing is written
      // until the save picker confirms a destination ("no auto-save").
      IconButton(
        tooltip: context.t('Save a screenshot…'),
        icon: labeledIcon(
          const Icon(Icons.photo_camera_outlined),
          context.t('Save a screenshot…'),
        ),
        onPressed: _frame != null ? _takeScreenshot : null,
      ),
      // DISP-07: record the framebuffer to an animated GIF.
      IconButton(
        tooltip: _recording
            ? context.t(
                'Stop recording ({0} frames)',
                args: [_recFrames.length],
              )
            : context.t('Record console to GIF'),
        isSelected: _recording,
        icon: labeledIcon(
          Icon(
            _recording ? Icons.stop_circle : Icons.fiber_manual_record,
            color: _recording ? Theme.of(context).colorScheme.error : null,
          ),
          _recording
              ? context.t(
                  'Stop recording ({0} frames)',
                  args: [_recFrames.length],
                )
              : context.t('Record console to GIF'),
        ),
        onPressed: _vncActive || _frame != null ? _toggleRecording : null,
      ),
      if (_recording)
        IconButton(
          tooltip: _recPaused
              ? context.t('Resume recording')
              : context.t('Pause recording'),
          isSelected: _recPaused,
          icon: labeledIcon(
            Icon(_recPaused ? Icons.play_arrow : Icons.pause),
            _recPaused
                ? context.t('Resume recording')
                : context.t('Pause recording'),
          ),
          onPressed: _togglePauseRecording,
        ),
      LabeledIconButton(
        icon: Icons.fullscreen,
        label: context.t('Fullscreen (F11)'),
        onPressed: _toggleFullscreen,
      ),
      LabeledIconButton(
        icon: Icons.refresh,
        label: context.t('Refresh'),
        onPressed: _grab,
      ),
      LabeledIconButton(
        icon: Icons.open_in_new,
        label: context.t('Open external viewer'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                VmConnectionView(vm: widget.vm, confPath: widget.confPath),
          ),
        ),
      ),
    ];
  }

  PopupMenuItem<ConsoleScaleMode> _scaleItem(
    ConsoleScaleMode mode,
    String label,
  ) {
    return PopupMenuItem(
      value: mode,
      child: Row(
        children: [
          if (_scaleMode == mode)
            const Icon(Icons.check, size: 18)
          else
            const SizedBox(width: 18),
          const SizedBox(width: 8),
          Text(label),
        ],
      ),
    );
  }

  /// Visible keyboard-grab indicator with the release combination
  /// spelled out (QG-002).
  Widget _grabIndicator(BuildContext context) {
    return Positioned(
      top: 8,
      left: 8,
      child: Semantics(
        label: context.t('Keyboard captured'),
        child: Chip(
          avatar: const Icon(Icons.keyboard, size: 16),
          label: Text(context.t('Keyboard captured — Ctrl+Alt+G to release')),
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }

  /// Manual zoom controls (QG-004) — only visible in manual mode.
  Widget _zoomControls(BuildContext context) {
    return Positioned(
      top: 8,
      right: 8,
      child: Card(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LabeledIconButton(
              icon: Icons.zoom_out,
              label: context.t('Zoom out'),
              iconSize: 18,
              onPressed: () =>
                  setState(() => _zoom = (_zoom - 0.25).clamp(0.25, 8.0)),
              visualDensity: VisualDensity.compact,
            ),
            SizedBox(
              width: 44,
              child: Text(
                '${(_zoom * 100).round()}%',
                textAlign: TextAlign.center,
              ),
            ),
            LabeledIconButton(
              icon: Icons.zoom_in,
              label: context.t('Zoom in'),
              iconSize: 18,
              onPressed: () =>
                  setState(() => _zoom = (_zoom + 0.25).clamp(0.25, 8.0)),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }

  /// QGUI-P1-024 headless/degraded visibility: screendump mode is a
  /// read-only picture of the guest — without this banner nothing
  /// explains why clicking the console does nothing and the keyboard
  /// capture is off. Typing still works through the field below
  /// (sendkey needs no display server), so the message says exactly
  /// what is and is not available.
  Widget _viewOnlyBanner(BuildContext context) {
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.visibility_outlined, size: 18),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Text(
                    context.t(
                      'View-only display — refreshes every 2 s. The mouse '
                      'is unavailable; type with the field below.',
                    ),
                    softWrap: true,
                  ),
                ),
                IconButton(
                  tooltip: context.t('Dismiss'),
                  icon: labeledIcon(
                    const Icon(Icons.close, size: 18),
                    context.t('Dismiss'),
                  ),
                  onPressed: () => setState(() => _viewOnlyDismissed = true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Reconnection state (QG-006): "VM starting" for the first attempt,
  /// "connection lost" once a session had been established.
  Widget _reconnectBanner(BuildContext context) {
    final starting = _vncState == VncConnectionState.starting;
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Text(
                  starting
                      ? context.t('Waiting for the display to come up…')
                      : context.t(
                          'Connection lost — reconnecting ({0})…',
                          args: ['$_retryAttempt'],
                        ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _fallbackToScreendump,
                  child: Text(context.t('Cancel')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Minimal overlay while fullscreen: release hint + exit button, auto
  /// hidden after idle (QG-003).
  Widget _fullscreenOverlay(BuildContext context) {
    return AnimatedPositioned(
      // QGUI-P1-057: reduced motion snaps the overlay in place instead
      // of sliding it in.
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      top: _overlayVisible ? 8 : -64,
      left: 0,
      right: 0,
      child: Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _grabbed
                      ? context.t('Ctrl+Alt+G releases the keyboard')
                      : context.t('F11 or Esc exits fullscreen'),
                ),
                LabeledIconButton(
                  icon: Icons.fullscreen_exit,
                  label: context.t('Exit fullscreen'),
                  onPressed: () => _setFullscreen(false),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _consoleBody(BuildContext context, ColorScheme scheme) {
    return Container(
      color: Colors.black,
      width: double.infinity,
      // Live region: screen readers learn when the console is
      // live vs the VM having stopped.
      child: Semantics(
        liveRegion: true,
        label: _running
            ? context.t('Live console')
            : context.t('Machine is not running'),
        child: _running
            ? (_frame == null
                  ? const Center(child: CircularProgressIndicator())
                  : _vncActive
                  ? _vncViewport(context)
                  : InteractiveViewer(
                      child: Center(child: RawImage(image: _frame)),
                    ))
            : Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.monitor,
                      size: 64,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _error ??
                          context.t(
                            'The machine is not running — start it to use the console.',
                          ),
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  /// Interactive VNC viewport: physical keyboard via [Focus], pointer
  /// via gestures, scale mode via [consoleTransform]. Clicking the
  /// framebuffer grabs the keyboard (QG-002).
  Widget _vncViewport(BuildContext context) {
    final vnc = _vnc;
    if (vnc == null) return const SizedBox.shrink();
    return Focus(
      focusNode: _keyFocus,
      onKeyEvent: _onKeyEvent,
      onFocusChange: (hasFocus) {
        // Losing focus must never leave keys held guest-side.
        if (!hasFocus) {
          _releaseAllKeys();
          if (_grabbed) setState(() => _grabbed = false);
        }
        setState(() {});
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          // DISP-04: when enabled, the guest resolution follows the
          // viewport instead of the picture being scaled.
          _maybeResizeGuest(constraints.biggest);
          final t = consoleTransform(
            fbSize: Size(vnc.width.toDouble(), vnc.height.toDouble()),
            viewport: constraints.biggest,
            mode: _scaleMode,
            zoom: _zoom,
            devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          );
          final image = Listener(
            // Button state comes from raw pointer events, not the tap
            // recognizer: onTapDown only fires after kPressTimeout or
            // when the tap wins the arena, and a drag wins it first —
            // tracking buttons here keeps drags pressing guest-side.
            onPointerDown: (e) =>
                _pointer(_vncButtonMask(e.buttons), e.localPosition),
            onPointerMove: (e) {
              if (e.buttons != 0) {
                _pointer(_vncButtonMask(e.buttons), e.localPosition);
              }
            },
            onPointerUp: (e) => _pointer(0, e.localPosition),
            onPointerCancel: (e) => _pointer(0, e.localPosition),
            child: GestureDetector(
              onTap: _grabbed ? null : _requestGrab,
              child: MouseRegion(
                cursor: _grabbed
                    ? SystemMouseCursors.none
                    : SystemMouseCursors.basic,
                child: RawImage(image: _frame),
              ),
            ),
          );
          return Container(
            decoration: BoxDecoration(
              border: Border.all(
                // Visible focus indicator (QG-001 acceptance).
                color: _grabbed
                    ? Theme.of(context).colorScheme.primary
                    : Colors.transparent,
                width: 2,
              ),
            ),
            child: t.scrollable
                ? Scrollbar(
                    controller: _scrollX,
                    thumbVisibility: true,
                    notificationPredicate: (n) => n.depth == 1,
                    child: Scrollbar(
                      controller: _scrollY,
                      thumbVisibility: true,
                      notificationPredicate: (n) => n.depth == 0,
                      child: SingleChildScrollView(
                        controller: _scrollX,
                        scrollDirection: Axis.horizontal,
                        child: SingleChildScrollView(
                          controller: _scrollY,
                          child: SizedBox(
                            width: vnc.width * t.scale,
                            height: vnc.height * t.scale,
                            child: FittedBox(
                              fit: BoxFit.fill,
                              child: SizedBox(
                                width: vnc.width.toDouble(),
                                height: vnc.height.toDouble(),
                                child: image,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : Center(
                    child: SizedBox(
                      width: t.dst.width,
                      height: t.dst.height,
                      child: FittedBox(
                        fit: BoxFit.fill,
                        child: SizedBox(
                          width: vnc.width.toDouble(),
                          height: vnc.height.toDouble(),
                          child: image,
                        ),
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }

  Widget _controlsBar(BuildContext context) {
    return Material(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    enabled: _running,
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      labelText: context.t('Type text into the machine'),
                    ),
                    onSubmitted: (_) => _typeText(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _running ? _typeText : null,
                  child: Text(context.t('Type')),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final chord in _VmConsolePageState._keyChords)
                  ActionChip(
                    label: Text(chord),
                    onPressed: _running ? () => _sendChord(chord) : null,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// QGUI-P1-024 clipboard policy: enabling sync is a privacy-relevant
  /// decision, so the first enable shows exactly what the guest gains
  /// — once, persisted, never a per-toggle nag. Disabling never asks.
  Future<void> _toggleClipboardSync() async {
    if (_clipboardSync) {
      setState(() => _clipboardSync = false);
      unawaited(_savePref(prefConsoleClipboardSync, false));
      return;
    }
    final prefs = ref.read(preferencesRepositoryProvider);
    bool acked;
    try {
      acked = await prefs.getAs<bool>(prefConsoleClipboardAcked) ?? false;
    } catch (_) {
      // Unreadable preference store — the safe direction is asking
      // again, never assuming consent.
      acked = false;
    }
    if (!mounted) return;
    if (!acked) {
      final enable = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(dialogContext.t('Enable clipboard sync?')),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Text(
              dialogContext.t(
                'While sync is on, software inside the guest can replace '
                'your host clipboard at any moment — whatever you copied '
                'is silently lost, and pasted content may come from the '
                'guest rather than from you.\n\n'
                'Typing into the guest always asks first either way. '
                'Avoid copying passwords or sensitive data while sync '
                'is enabled.',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(dialogContext.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(dialogContext.t('Enable sync')),
            ),
          ],
        ),
      );
      if (enable != true || !mounted) return;
      try {
        await prefs.set(prefConsoleClipboardAcked, true);
      } catch (_) {
        // A lost ack only re-asks on the next enable — it must not
        // veto the consent the user just gave.
      }
      if (!mounted) return;
    }
    setState(() => _clipboardSync = true);
    unawaited(_savePref(prefConsoleClipboardSync, true));
  }

  void _typeText() {
    final t = _text.text;
    if (t.isEmpty) return;
    _text.clear();
    // Iterate code points, not UTF-16 units — split('') would cut
    // non-BMP characters into lone surrogates and send garbage keysyms.
    for (final cp in t.runes) {
      if (_vncActive) {
        _typeRfb(cp);
      } else {
        // --type maps chars to sendkey chords and SKIPS unmapped ones;
        // do the same here via HMP — a null name must not become a
        // phantom 'spc' keystroke in the guest.
        final name = keyName(String.fromCharCode(cp));
        if (name != null) _send('sendkey $name');
      }
    }
  }

  /// Typed text goes through RFB KeyEvents — Latin-1 maps 1:1; C0
  /// controls and higher code points take the special/Unicode paths.
  void _typeRfb(int cp) {
    final vnc = _vnc;
    if (vnc == null) return;
    final mapped = rfbTypedKeysym(cp);
    if (mapped == null) return;
    final (keysym, shift) = mapped;
    if (shift) vnc.sendKey(Keysyms.shiftL, down: true);
    vnc
      ..sendKey(keysym, down: true)
      ..sendKey(keysym, down: false);
    if (shift) vnc.sendKey(Keysyms.shiftL, down: false);
  }
}
