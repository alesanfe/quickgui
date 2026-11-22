import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/guest_xrandr.dart';
import 'package:quickgui/features/machines/presentation/details/vm_connection_view.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/infrastructure/media/recording_rotation.dart';
import 'package:quickgui/infrastructure/media/video_encoder.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/vnc/console_scale.dart';
import 'package:quickgui/infrastructure/vnc/keymap.dart';
import 'package:quickgui/infrastructure/vnc/ppm.dart';
import 'package:quickgui/infrastructure/vnc/reconnect_policy.dart';
import 'package:quickgui/infrastructure/vnc/rfb_client.dart';
import 'package:quickgui/infrastructure/vnc/sendkey_names.dart';
import 'package:quickgui/shared/widgets/labeled_icon.dart';
import 'package:window_manager/window_manager.dart';

part 'vm_console_input.dart';
part 'vm_console_ui.dart';

/// Embedded console: prefers a live RFB/VNC stream (full physical
/// keyboard, pointer, clipboard sync, scaling, fullscreen, reconnection
/// with backoff) and falls back to `quickemu --screenshot` screendump
/// polling when the VM exposes no VNC endpoint.
/// [VmConnectionView] remains as the full-featured external fallback.
class VmConsolePage extends ConsumerStatefulWidget {
  const VmConsolePage({required this.vm, required this.confPath, super.key});

  /// VM name (basename of the .conf).
  final String vm;

  /// Absolute path of the .conf — forwarded to the external-viewer pane.
  final String confPath;

  @override
  ConsumerState<VmConsolePage> createState() => _VmConsolePageState();
}

class _VmConsolePageState extends ConsumerState<VmConsolePage>
    with WidgetsBindingObserver {
  ui.Image? _frame;
  Timer? _timer;
  bool _running = true;
  bool _busy = false;
  String? _error;
  final _text = TextEditingController();

  // VNC streaming mode — preferred when the VM publishes an RFB port.
  RfbClient? _vnc;
  StreamSubscription<List<RfbRect>>? _vncSub;
  StreamSubscription<String>? _cutSub;
  Uint8List? _fb;
  bool _vncActive = false;
  int _pointerMask = 0;
  bool _decoding = false;

  // Physical keyboard (QG-001): tracked keysyms so nothing stays
  // "pressed" in the guest when focus is lost.
  final _keyFocus = FocusNode(debugLabel: 'console');
  final _keyTracker = RfbKeyTracker();
  bool _grabbed = false;
  bool _prefGrab = true;

  // Scaling (QG-004).
  ConsoleScaleMode _scaleMode = ConsoleScaleMode.fit;
  double _zoom = 1.0;
  final _scrollX = ScrollController();
  final _scrollY = ScrollController();

  // DISP-04: auto-resize the guest to the viewport via the guest agent
  // (`xrandr --fb` — virtio-gpu only; silently skipped when absent).
  bool _autoResize = false;
  int? _guestDpi;
  Size _lastRequestedSize = Size.zero;
  Timer? _resizeDebounce;
  bool _resizeInFlight = false;

  // DISP-07: console recording — framebuffer snapshots downscaled to
  // ≤640px wide, ~2.5fps, capped at 150 frames (~1min) → animated GIF.
  bool _recording = false;
  bool _recPaused = false;
  bool _ffmpegAvailable = false;
  Timer? _recTimer;
  final _recFrames = <img.Image>[];
  static const _recMaxFrames = 150;
  static const _recIntervalMs = 400;
  static const _recMaxWidth = 640;
  static const _recordingsKeep = 10;

  // Clipboard (QG-005).
  bool _clipboardSync = true;

  // Fullscreen (QG-003).
  bool _fullscreen = false;
  bool _dropping = false;
  bool _overlayVisible = true;
  Timer? _overlayTimer;

  // Reconnection (QG-006).
  static const _reconnectPolicy = ReconnectPolicy();
  VncConnectionState _vncState = VncConnectionState.connecting;
  int _retryAttempt = 0;
  Timer? _retryTimer;
  bool _everConnected = false;

  static const _keyChords = [
    'ctrl-alt-delete',
    'ctrl-alt-f1',
    'ctrl-alt-f2',
    'alt-tab',
    'alt-f4',
    'ret',
    'esc',
    'super',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPrefs();
    _init();
    unawaited(
      commandAvailable('ffmpeg').then((v) {
        if (mounted) setState(() => _ffmpegAvailable = v);
      }),
    );
  }

  /// Console preferences — grab/clipboard toggles are global, the scale
  /// mode is remembered per VM (QG-004).
  Future<void> _loadPrefs() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    final grab = await prefs.getAs<bool>(prefConsoleKeyboardGrab);
    final clip = await prefs.getAs<bool>(prefConsoleClipboardSync);
    final scale = await prefs.getAs<String>(
      '$prefConsoleScaleMode${widget.vm}',
    );
    final ar = await prefs.getAs<bool>('$prefConsoleAutoResize${widget.vm}');
    final dpi = await prefs.getAs<int>('$prefConsoleGuestDpi${widget.vm}');
    if (!mounted) return;
    setState(() {
      _prefGrab = grab ?? true;
      _clipboardSync = clip ?? true;
      _scaleMode = consoleScaleModeParse(scale);
      _autoResize = ar ?? false;
      _guestDpi = dpi;
    });
  }

  Future<void> _savePref(String key, Object? value) =>
      ref.read(preferencesRepositoryProvider).set(key, value);

  /// Prefers the live RFB stream when the VM publishes a VNC endpoint
  /// (`vnc,PORT,HOST` in `<vm>.ports` or `vnc_listen` in the .conf);
  /// otherwise falls back to screendump polling.
  Future<void> _init() async {
    final endpoint = _vncEndpoint();
    if (endpoint != null) {
      _connectVncWithRetry(endpoint.$1, endpoint.$2);
      return;
    }
    _fallbackToScreendump();
  }

  /// Resolves the (host, port) pair QEMU's `-vnc host:display` maps to:
  /// TCP 5900 + display number. Published as `vnc,port,host` in
  /// `<vm>.ports` by quickemu; falls back to `vnc_listen` in the conf.
  (String, int)? _vncEndpoint() => vncEndpointFor(widget.confPath, widget.vm);

  // ------------------------------------------------------------------
  // Connection + reconnection (QG-006)
  // ------------------------------------------------------------------

  /// Drives the connect → retry → give-up cycle. The first successful
  /// connection marks [_everConnected] so later drops read as
  /// "connection lost" rather than "VM starting".
  void _connectVncWithRetry(String host, int port) {
    _retryTimer?.cancel();
    _retryTimer = null;
    unawaited(
      _connectVnc(host, port).then((ok) {
        if (!mounted || ok) return;
        setState(() {
          _vncState = _everConnected
              ? VncConnectionState.reconnecting
              : VncConnectionState.starting;
        });
        _scheduleRetry(host, port);
      }),
    );
  }

  // ------------------------------------------------------------------
  // Guest auto-resize (DISP-04)
  // ------------------------------------------------------------------

  /// Debounced viewport→guest resolution. Called from the viewport's
  /// LayoutBuilder; fires `xrandr --fb` through the guest agent when the
  /// size settles — virtio-gpu guests re-scanout, others silently no-op.
  void _maybeResizeGuest(Size viewport) {
    if (!_autoResize || !_vncActive) return;
    final w = viewport.width.round().clamp(640, 4096);
    final h = viewport.height.round().clamp(480, 4096);
    final target = Size(w.toDouble(), h.toDouble());
    if ((_lastRequestedSize.width - target.width).abs() < 8 &&
        (_lastRequestedSize.height - target.height).abs() < 8) {
      return;
    }
    _lastRequestedSize = target;
    _resizeDebounce?.cancel();
    _resizeDebounce = Timer(const Duration(milliseconds: 700), () {
      if (!mounted || _resizeInFlight) return;
      _resizeInFlight = true;
      ref
          .read(backendProvider)
          .guestExec(widget.confPath, [
            'sh',
            '-c',
            'xrandr --fb ${w}x$h 2>/dev/null || xrandr -s ${w}x$h 2>/dev/null || true',
          ])
          .whenComplete(() => _resizeInFlight = false);
    });
  }

  /// DISP-06: guest font/UI scale — `xrandr --dpi` through the agent
  /// makes Qt/GTK-aware guests render bigger on HiDPI hosts. "Auto"
  /// matches the host devicePixelRatio; "Off" leaves the guest alone.
  Future<void> _pickGuestDpi() async {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final picked = await showDialog<int?>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(dialogContext.t('Guest DPI')),
        children: [
          for (final dpi in const [96, 120, 144, 168, 192])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, dpi),
              child: Text('$dpi'),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, (96 * dpr).round()),
            child: Text(dialogContext.t('Match host (×{0})', args: ['$dpr'])),
          ),
          const Divider(),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, -2),
            child: Text(dialogContext.t('Monitor setup…')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, -1),
            child: Text(dialogContext.t('Guest-managed (off)')),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == -2) {
      // Per-monitor branch — DPI stays untouched.
      await _showGuestMonitors();
      return;
    }
    setState(() => _guestDpi = picked < 0 ? null : picked);
    _savePref('$prefConsoleGuestDpi${widget.vm}', _guestDpi);
    if (picked > 0) _applyGuestDpi(picked);
  }

  void _applyGuestDpi(int dpi) {
    if (!_vncActive) return;
    ref.read(backendProvider).guestExec(widget.confPath, [
      'sh',
      '-c',
      'xrandr --dpi $dpi 2>/dev/null || true',
    ]);
  }

  /// DISP-06 multi-monitor: per-output controls — the agent runs
  /// `xrandr`, the dialog lists connected outputs and offers primary
  /// selection plus per-output scale (--scale), which is the X11 way
  /// to scale a single monitor without touching the global DPI.
  Future<void> _showGuestMonitors() async {
    if (!_vncActive) return;
    await showDialog<void>(
      context: context,
      builder: (context) => _GuestMonitorsDialog(
        backend: ref.read(backendProvider),
        confPath: widget.confPath,
      ),
    );
  }

  // ------------------------------------------------------------------
  // Console recording (DISP-07)
  // ------------------------------------------------------------------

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
  Future<void> _captureFrame() async {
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
    f.frameDuration = _recIntervalMs ~/ 10; // GIF delay is centiseconds
    _recFrames.add(f);
    setState(() {});
  }

  Future<void> _saveRecording() async {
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
      final recDir = Directory(
        p.join(p.dirname(widget.confPath), 'recordings'),
      );
      await recDir.create(recursive: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '')
          .split('.')
          .first;
      final target = p.join(recDir.path, '${widget.vm}-console-$stamp.$ext');
      await File(target).writeAsBytes(bytes);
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

  Future<bool> _connectVnc(String host, int port) async {
    final vnc = RfbClient();
    try {
      await vnc.connect(host, port);
    } catch (e) {
      AppLog.vmLifecycle.info('VNC connect to $host:$port failed: $e');
      await vnc.dispose();
      return false;
    }
    if (!mounted) {
      await vnc.dispose();
      return true;
    }
    _vnc = vnc;
    // Re-allocate on resolution change after reconnect (QG-006).
    _fb = Uint8List(vnc.width * vnc.height * 4);
    _vncSub = vnc.rects.listen(_composite);
    _cutSub = vnc.cutText.listen(_onGuestCutText);
    vnc.errors.listen((_) => _onVncLost(host, port));
    setState(() {
      _vncActive = true;
      _running = true;
      _everConnected = true;
      _retryAttempt = 0;
      _vncState = VncConnectionState.connected;
    });
    final dpi = _guestDpi;
    if (dpi != null) _applyGuestDpi(dpi);
    return true;
  }

  void _onVncLost(String host, int port) {
    if (!mounted || !_vncActive) return;
    _releaseAllKeys();
    _vncSub?.cancel();
    _vncSub = null;
    _cutSub?.cancel();
    _cutSub = null;
    unawaitedLogged(_vnc?.dispose(), AppLog.vmLifecycle, 'dispose vnc');
    _vnc = null;
    _vncActive = false;
    setState(() {
      _vncState = _everConnected
          ? VncConnectionState.reconnecting
          : VncConnectionState.starting;
    });
    AppLog.vmLifecycle.warning(
      'VNC connection lost for ${widget.vm} '
      '(state: $_vncState)',
    );
    _scheduleRetry(host, port);
  }

  /// Schedules the next attempt with exponential backoff; exhausting
  /// [ReconnectPolicy.maxAttempts] drops to screendump polling instead
  /// of retrying forever.
  void _scheduleRetry(String host, int port) {
    if (!mounted || _timer != null) return; // already on screendump
    if (!_reconnectPolicy.canRetry(_retryAttempt)) {
      AppLog.vmLifecycle.warning(
        'VNC reconnect attempts exhausted for ${widget.vm} — '
        'falling back to screendump',
      );
      _fallbackToScreendump();
      return;
    }
    final delay = _reconnectPolicy.delayFor(_retryAttempt);
    _retryAttempt++;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (!mounted) return;
      unawaited(
        _connectVnc(host, port).then((ok) {
          if (!mounted) return;
          if (!ok) _scheduleRetry(host, port);
        }),
      );
    });
    if (mounted) setState(() {});
  }

  /// Cancels pending reconnects — called when the VM is stopped from
  /// the console toolbar and on dispose.
  void _cancelReconnect() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _fallbackToScreendump() {
    _cancelReconnect();
    _releaseAllKeys();
    _vncSub?.cancel();
    _vncSub = null;
    _cutSub?.cancel();
    _cutSub = null;
    unawaitedLogged(_vnc?.dispose(), AppLog.vmLifecycle, 'dispose vnc');
    _vnc = null;
    _vncActive = false;
    _vncState = VncConnectionState.failed;
    _grab();
    _timer ??= Timer.periodic(const Duration(seconds: 2), (_) => _grab());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Minimise/background while a key is held would stick it guest-side
    // without this (QG-002: release on minimise).
    if (state != AppLifecycleState.resumed) {
      _releaseAllKeys();
      if (_grabbed) setState(() => _grabbed = false);
    }
  }

  // ------------------------------------------------------------------
  // Framebuffer
  // ------------------------------------------------------------------

  /// Applies one FramebufferUpdate to the pixel buffer and refreshes the
  /// decoded frame at most once per pending decode.
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelReconnect();
    _releaseAllKeys(); // QG-001: never leave keys held in the guest
    _timer?.cancel();
    _overlayTimer?.cancel();
    _resizeDebounce?.cancel();
    _recTimer?.cancel();
    _vncSub?.cancel();
    _cutSub?.cancel();
    unawaitedLogged(_vnc?.dispose(), AppLog.vmLifecycle, 'dispose vnc');
    _scrollX.dispose();
    _scrollY.dispose();
    _keyFocus.dispose();
    _text.dispose();
    _frame?.dispose();
    if (_fullscreen) {
      unawaited(windowManager.setFullScreen(false));
    }
    super.dispose();
  }

  // ------------------------------------------------------------------
  // UI
  // ------------------------------------------------------------------

  /// Visual affordance shown while files hover the console (S-12).
  Widget _dropOverlay(BuildContext context, ColorScheme scheme) {
    return IgnorePointer(
      child: ColoredBox(
        color: scheme.primary.withValues(alpha: 0.15),
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: scheme.primary, width: 2),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.upload_file, size: 40, color: scheme.primary),
                const SizedBox(height: 8),
                Text(context.t('Drop files to send them to the guest')),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Files dropped on the console → guest-agent push (S-12).
  /// Asks for the destination directory once, then pushes each file
  /// sequentially via `guest transfer` and reports per-file results.
  Future<void> _acceptDrop(List<DropItem> items) async {
    setState(() => _dropping = false);
    final files = items.where((i) => File(i.path).existsSync()).toList();
    if (files.isEmpty || !mounted) return;
    final dest = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController(text: '/tmp/');
        return AlertDialog(
          title: Text(
            context.t(
              'Send {0} file(s) to {1}',
              args: ['${files.length}', widget.vm],
            ),
          ),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: InputDecoration(
              labelText: context.t('Guest destination directory'),
              helperText: context.t('Guest agent must be running in the VM.'),
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: Text(context.t('Send')),
            ),
          ],
        );
      },
    );
    if (dest == null || dest.isEmpty || !mounted) return;
    final dir = dest.endsWith('/') ? dest : '$dest/';
    final backend = ref.read(backendProvider);
    var ok = 0;
    final failed = <String>[];
    for (final f in files) {
      final name = p.basename(f.path);
      try {
        final r = await backend.guestTransfer(
          widget.confPath,
          push: true,
          localPath: f.path,
          guestPath: dir + name,
        );
        if (r != null) {
          ok++;
        } else {
          failed.add(name);
        }
      } catch (_) {
        failed.add(name);
      }
      if (!mounted) return;
    }
    final msg = failed.isEmpty
        ? context.t('Sent {0} file(s) to {1}', args: ['$ok', dir])
        : context.t('Sent {0}, failed: {1}', args: ['$ok', failed.join(', ')]);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: _fullscreen
          ? null
          : AppBar(
              title: Text(context.t('Console — {0}', args: [widget.vm])),
              actions: _consoleActions(context),
            ),
      body: Column(
        children: [
          Expanded(
            child: MouseRegion(
              onHover: (_) {
                if (_fullscreen) _armOverlayTimer();
              },
              child: DropTarget(
                onDragDone: (d) => _acceptDrop(d.files),
                onDragEntered: (_) => setState(() => _dropping = true),
                onDragExited: (_) => setState(() => _dropping = false),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _consoleBody(context, scheme),
                    if (_fullscreen) _fullscreenOverlay(context),
                    if (_vncActive && _grabbed) _grabIndicator(context),
                    if (_vncActive && _scaleMode == ConsoleScaleMode.manual)
                      _zoomControls(context),
                    if (_vncState == VncConnectionState.reconnecting ||
                        _vncState == VncConnectionState.starting)
                      _reconnectBanner(context),
                    if (_dropping) _dropOverlay(context, scheme),
                  ],
                ),
              ),
            ),
          ),
          if (!_fullscreen) _controlsBar(context),
        ],
      ),
    );
  }
}

/// DISP-06 multi-monitor: lists the guest's connected X11 outputs via
/// `xrandr` and applies per-output settings — primary selection and
/// per-output scale — leaving the global DPI alone.
class _GuestMonitorsDialog extends StatefulWidget {
  const _GuestMonitorsDialog({required this.backend, required this.confPath});
  final VirtualizationBackend backend;
  final String confPath;

  @override
  State<_GuestMonitorsDialog> createState() => _GuestMonitorsDialogState();
}

class _GuestMonitorsDialogState extends State<_GuestMonitorsDialog> {
  List<XrandrOutput> _outputs = const [];
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<GuestExecResult?> _xrandr(List<String> argv) =>
      widget.backend.guestExec(widget.confPath, argv);

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      final r = await _xrandr(['xrandr']);
      if (!mounted) return;
      if (r == null || r.exitCode != 0) {
        setState(() {
          _busy = false;
          _error = r == null
              ? context.t('Guest agent not available')
              : '${r.stdout}${r.stderr}'.trim();
        });
        return;
      }
      final parsed = parseXrandrOutputs(r.stdout);
      setState(() {
        _busy = false;
        _outputs = parsed ?? const [];
        _error = parsed == null
            ? context.t(
                'No X11 outputs — Wayland guests manage monitors themselves',
              )
            : null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _apply(List<String> argv) async {
    setState(() => _busy = true);
    final r = await _xrandr(argv);
    if (!mounted) return;
    if (r != null && r.exitCode != 0) {
      setState(() {
        _busy = false;
        _error = '${r.stdout}${r.stderr}'.trim();
      });
      return;
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Guest monitors')),
    content: SizedBox(
      width: 420,
      child: _busy
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ),
                for (final o in _outputs)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      o.primary ? Icons.monitor : Icons.monitor_outlined,
                    ),
                    title: Text(o.name),
                    subtitle: Text('${o.width}×${o.height} +${o.x},${o.y}'),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        if (!o.primary)
                          TextButton(
                            onPressed: () => _apply([
                              'xrandr',
                              '--output',
                              o.name,
                              '--primary',
                            ]),
                            child: Text(context.t('Set primary')),
                          ),
                        PopupMenuButton<double>(
                          tooltip: context.t('Scale'),
                          onSelected: (s) => _apply([
                            'xrandr',
                            '--output',
                            o.name,
                            '--scale',
                            '${s}x$s',
                          ]),
                          itemBuilder: (context) => [
                            for (final s in const [0.75, 1.0, 1.25, 1.5, 2.0])
                              PopupMenuItem(value: s, child: Text('×$s')),
                          ],
                          child: const Icon(Icons.zoom_in, size: 18),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : _refresh,
        child: Text(context.t('Refresh')),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('Close')),
      ),
    ],
  );
}

/// Resolves the (host, port) pair QEMU's `-vnc host:display` maps to:
/// TCP 5900 + display number. Published as `vnc,port,host` in
/// `<vm>.ports` by quickemu; falls back to `vnc_listen` in the conf.
(String, int)? vncEndpointFor(String confPath, String vm) {
  final dir = p.dirname(confPath);
  final ports = File(p.join(dir, '$vm.ports'));
  if (ports.existsSync()) {
    for (final line in ports.readAsLinesSync()) {
      final parts = line.split(',');
      if (parts.length >= 2 && parts[0] == 'vnc') {
        final port = int.tryParse(parts[1]);
        if (port != null) {
          return (parts.length > 2 ? parts[2] : '127.0.0.1', port);
        }
      }
    }
  }
  final conf = File(confPath);
  if (!conf.existsSync()) return null;
  String? display;
  String? listen;
  for (final line in conf.readAsLinesSync()) {
    final m = RegExp(r'^(\w+)\s*=\s*"?([^"#]*)"?').firstMatch(line);
    if (m == null) continue;
    if (m.group(1) == 'display') display = m.group(2);
    if (m.group(1) == 'vnc_listen') listen = m.group(2);
  }
  if (display != 'vnc') return null;
  listen ??= '127.0.0.1:0';
  final i = listen.lastIndexOf(':');
  final disp = int.tryParse(i >= 0 ? listen.substring(i + 1) : listen);
  if (disp == null) return null;
  final host = (i > 0 && listen.substring(0, i).isNotEmpty)
      ? listen.substring(0, i)
      : '127.0.0.1';
  return (host, 5900 + disp);
}
