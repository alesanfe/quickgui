import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Minimal RFB 3.8 server stub — speaks the handshake `RfbClient`
/// expects (SecurityNone) and answers each FramebufferUpdateRequest
/// with a fixed stripe pattern, so a widget test gets a genuinely
/// connected VNC session over a loopback socket. All IO is real —
/// tests must alternate `runAsync` windows with `pump()` to let the
/// wire traffic land inside the fake-async zone.
class FakeRfbServer {
  FakeRfbServer({this.width = 640, this.height = 400});

  final int width;
  final int height;

  /// Accept the socket then destroy it immediately — the client's
  /// handshake read hits EOF, `_connectVnc` returns false and the page
  /// enters `VncConnectionState.starting` (the 'Waiting for the
  /// display to come up…' overlay) while the retry backoff runs.
  bool rejectHandshake = false;

  /// Client→server PointerEvents recorded as `[mask, x, y]` — lets a
  /// test assert the button state the guest actually saw (e.g. a drag
  /// must end with mask 0 or the button stays pressed guest-side).
  final pointerEvents = <List<int>>[];

  /// Client→server KeyEvents recorded as `[down, keysym]`.
  final keyEvents = <List<int>>[];

  ServerSocket? _server;
  final _clients = <Socket>{};

  int get port => _server?.port ?? 0;

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(
      (c) {
        _clients.add(c);
        unawaited(
          _serve(c).whenComplete(() {
            _clients.remove(c);
            c.destroy();
          }),
        );
      },
      // A reset pending accept must not escape as an unhandled zone
      // error — kick() closes the listener while clients may still be
      // handshaking.
      onError: (_) {},
    );
  }

  Future<void> stop() async {
    for (final c in List.of(_clients)) {
      c.destroy();
    }
    _clients.clear();
    await _server?.close();
    _server = null;
  }

  /// Close every live client socket and stop accepting — simulates
  /// the display server dying mid-session so the client's `onDone`
  /// fires `_onVncLost` → 'Connection lost — reconnecting'. Graceful
  /// close (FIN), not destroy: an abrupt RST surfaces as an uncaught
  /// SocketException in the test zone. Call inside a `runAsync`
  /// window so the drop lands at a deterministic point of the
  /// fake-async pump sequence.
  void kick() {
    for (final c in List.of(_clients)) {
      unawaited(c.close());
    }
    unawaited(_server?.close());
    _server = null;
  }

  /// Full frame as horizontal bands — visually obvious but constant,
  /// so the composited golden never drifts.
  Uint8List _framePixels() {
    final px = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      // BGRA — bottom byte unused.
      final (b, g, r) = switch (y * 4 ~/ height) {
        0 => (140, 60, 30), // navy-ish top band
        1 => (30, 150, 60),
        2 => (60, 60, 160),
        _ => (200, 160, 40),
      };
      for (var x = 0; x < width; x++) {
        final i = (y * width + x) * 4;
        px[i] = b;
        px[i + 1] = g;
        px[i + 2] = r;
        px[i + 3] = 0;
      }
    }
    return px;
  }

  Future<void> _serve(Socket c) async {
    if (rejectHandshake) {
      c.destroy();
      return;
    }
    final inbox = BytesBuilder(copy: false);
    var closed = false;
    final waiters = <Completer<void>>[];
    c.listen(
      (d) {
        inbox.add(d);
        for (final w in List.of(waiters)) {
          if (!w.isCompleted) w.complete();
        }
        waiters.clear();
      },
      onDone: () {
        closed = true;
        for (final w in waiters) {
          if (!w.isCompleted) w.complete();
        }
      },
      onError: (_) {
        closed = true;
        for (final w in waiters) {
          if (!w.isCompleted) w.complete();
        }
      },
    );

    Future<Uint8List> read(int n) async {
      while (inbox.length < n) {
        if (closed) throw StateError('client closed');
        final w = Completer<void>();
        waiters.add(w);
        await w.future;
      }
      final all = inbox.toBytes();
      inbox.clear();
      if (all.length > n) inbox.add(all.sublist(n));
      return Uint8List.fromList(all.sublist(0, n));
    }

    int u16(Uint8List b, int o) => (b[o] << 8) | b[o + 1];
    int u32(Uint8List b, int o) =>
        (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

    void sendUpdate({required bool full}) {
      if (!full) {
        c.add(const [0, 0, 0, 0]); // empty FramebufferUpdate
        return;
      }
      final pixels = _framePixels();
      // FramebufferUpdate: type + pad + nRects, then one 12-byte rect
      // header (x, y, w, h, encoding=raw) and its pixels.
      final header = ByteData(16)
        ..setUint8(0, 0) // FramebufferUpdate
        ..setUint8(1, 0) // pad
        ..setUint16(2, 1) // nRects
        ..setUint16(4, 0) // x
        ..setUint16(6, 0) // y
        ..setUint16(8, width)
        ..setUint16(10, height)
        ..setUint32(12, 0); // encoding: raw
      c.add(header.buffer.asUint8List());
      c.add(pixels);
    }

    try {
      c.add('RFB 003.008\n'.codeUnits);
      await read(12); // client version banner
      c.add([1, 1]); // one security type: SecurityNone
      await read(1); // client's choice
      c.add(const [0, 0, 0, 0]); // SecurityResult: OK
      await read(1); // ClientInit (shared flag)
      // ServerInit: width, height, 16-byte pixel format, name length,
      // name. Pixel format mirrors the client's own override — unused.
      const name = 'fake-rfb';
      final serverInit = BytesBuilder()
        ..add([(width >> 8) & 0xff, width & 0xff])
        ..add([(height >> 8) & 0xff, height & 0xff])
        ..add(const [
          32, 24, 0, 1, // bpp, depth, bigEndian, trueColour
          0, 255, 0, 255, 0, 255, // rmax gmax bmax
          16, 8, 0, // shifts
          0, 0, 0, // padding
        ])
        ..add(const [0, 0, 0, 0])
        ..add(name.codeUnits);
      final init = serverInit.toBytes();
      init[20 + 3] = name.length; // u32-be name length
      c.add(init);

      for (;;) {
        final type = (await read(1))[0];
        switch (type) {
          case 0:
            await read(19); // SetPixelFormat
          case 1:
            await read(7); // SetColorMapEntries header (no entries)
          case 2:
            final hdr = await read(3); // SetEncodings: pad + u16 count
            await read(u16(hdr, 1) * 4);
          case 3:
            final req = await read(9); // FramebufferUpdateRequest
            sendUpdate(full: req[0] == 0);
          case 4:
            final ev = await read(7); // KeyEvent: down + pad + u32 keysym
            keyEvents.add([
              ev[0],
              (ev[3] << 24) | (ev[4] << 16) | (ev[5] << 8) | ev[6],
            ]);
          case 5:
            final ev = await read(5); // PointerEvent: mask + u16 x + u16 y
            pointerEvents.add([
              ev[0],
              (ev[1] << 8) | ev[2],
              (ev[3] << 8) | ev[4],
            ]);
          case 6:
            final hdr = await read(7); // ClientCutText: pad + u32 len
            await read(u32(hdr, 3));
          default:
            throw StateError('unknown client message $type');
        }
      }
    } catch (_) {
      // Closed mid-read — teardown path.
    }
  }
}
