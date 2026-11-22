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
      IconButton(
        tooltip: context.t('Paste clipboard into guest'),
        icon: labeledIcon(
          const Icon(Icons.paste),
          context.t('Paste clipboard into guest'),
        ),
        onPressed: _vncActive && _clipboardSync ? _pasteClipboard : null,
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
        onPressed: () {
          setState(() => _clipboardSync = !_clipboardSync);
          _savePref(prefConsoleClipboardSync, _clipboardSync);
        },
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
      IconButton(
        tooltip: context.t('Fullscreen (F11)'),
        icon: labeledIcon(
          const Icon(Icons.fullscreen),
          context.t('Fullscreen (F11)'),
        ),
        onPressed: _toggleFullscreen,
      ),
      IconButton(
        tooltip: context.t('Refresh'),
        icon: labeledIcon(const Icon(Icons.refresh), context.t('Refresh')),
        onPressed: _grab,
      ),
      IconButton(
        tooltip: context.t('Open external viewer'),
        icon: labeledIcon(
          const Icon(Icons.open_in_new),
          context.t('Open external viewer'),
        ),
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
            IconButton(
              tooltip: context.t('Zoom out'),
              icon: labeledIcon(
                const Icon(Icons.zoom_out, size: 18),
                context.t('Zoom out'),
              ),
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  setState(() => _zoom = (_zoom - 0.25).clamp(0.25, 8.0)),
            ),
            SizedBox(
              width: 44,
              child: Text(
                '${(_zoom * 100).round()}%',
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              tooltip: context.t('Zoom in'),
              icon: labeledIcon(
                const Icon(Icons.zoom_in, size: 18),
                context.t('Zoom in'),
              ),
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  setState(() => _zoom = (_zoom + 0.25).clamp(0.25, 8.0)),
            ),
          ],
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
      duration: const Duration(milliseconds: 200),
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
                IconButton(
                  tooltip: context.t('Exit fullscreen'),
                  icon: labeledIcon(
                    const Icon(Icons.fullscreen_exit),
                    context.t('Exit fullscreen'),
                  ),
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
          final image = GestureDetector(
            onTapDown: (d) => _pointer(1, d.localPosition),
            onTapUp: (d) => _pointer(0, d.localPosition),
            onSecondaryTapDown: (d) => _pointer(4, d.localPosition),
            onSecondaryTapUp: (d) => _pointer(0, d.localPosition),
            onPanUpdate: (d) => _pointer(_pointerMask, d.localPosition),
            onTap: _grabbed ? null : _requestGrab,
            child: MouseRegion(
              cursor: _grabbed
                  ? SystemMouseCursors.none
                  : SystemMouseCursors.basic,
              child: RawImage(image: _frame),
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

  void _typeText() {
    final t = _text.text;
    if (t.isEmpty) return;
    _text.clear();
    for (final ch in t.split('')) {
      if (_vncActive) {
        _typeRfb(ch);
      } else {
        // --type maps chars to sendkey chords; do the same here via HMP.
        _send('sendkey ${keyName(ch)}');
      }
    }
  }

  /// Typed text goes through RFB KeyEvents — Latin-1 maps 1:1; C0
  /// controls and higher code points take the special/Unicode paths.
  void _typeRfb(String ch) {
    final vnc = _vnc;
    if (vnc == null) return;
    final c = ch.codeUnitAt(0);
    int? keysym;
    var shift = false;
    if (ch == '\n') {
      keysym = Keysyms.enter;
    } else if (ch == '\t') {
      keysym = Keysyms.tab;
    } else if (c >= 0x20 && c <= 0x7e) {
      keysym = c;
      // Shifted ASCII symbols and uppercase need Shift held.
      shift = (c >= 0x41 && c <= 0x5a) || r'!@#$%^&*()_+{}|:"<>?~'.contains(ch);
    } else if (c > 0x7e) {
      // Latin-1 direct; higher → UCS keysym (QEMU drops unknowns).
      keysym = c <= 0xff ? c : 0x01000000 | c;
    }
    if (keysym == null) return;
    if (shift) vnc.sendKey(Keysyms.shiftL, down: true);
    vnc
      ..sendKey(keysym, down: true)
      ..sendKey(keysym, down: false);
    if (shift) vnc.sendKey(Keysyms.shiftL, down: false);
  }
}
