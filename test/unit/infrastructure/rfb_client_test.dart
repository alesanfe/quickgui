import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/vnc/rfb_client.dart';

/// A minimal in-process RFB server: completes the handshake with canned
/// bytes, records what the client sends, and replays scripted server
/// messages.
///
/// Handshake bytes the server *reads* (client version, security choice,
/// ClientInit) are consumed on a private buffer so they can never race
/// with the test-side take/takeMessage reads on [received].
class MockRfbServer {
  MockRfbServer._(this.server);

  final ServerSocket server;
  Socket? client;
  final received = BytesBuilder(copy: false);
  final _receivedWaiters = <Completer<void>>[];

  static Future<MockRfbServer> start() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    return MockRfbServer._(s);
  }

  int get port => server.port;

  void _push(Uint8List d) {
    received.add(d);
    for (final w in List<Completer<void>>.of(_receivedWaiters)) {
      if (!w.isCompleted) w.complete();
    }
    _receivedWaiters.clear();
  }

  Future<Uint8List> take(int n) async {
    while (received.length < n) {
      final c = Completer<void>();
      _receivedWaiters.add(c);
      await c.future;
    }
    final all = received.toBytes();
    received.clear();
    if (all.length > n) received.add(all.sublist(n));
    return Uint8List.fromList(all.sublist(0, n));
  }

  /// Reads the next client→server message of type [type], discarding
  /// any other message types (the client's periodic
  /// FramebufferUpdateRequests interleave otherwise).
  Future<Uint8List> takeMessage(int type) async {
    for (;;) {
      final t = (await take(1))[0];
      switch (t) {
        case 0: // SetPixelFormat — fixed 19B tail
          final rest = await take(19);
          if (t == type) return Uint8List.fromList([t, ...rest]);
        case 2: // SetEncodings — 3B pad+count, then count u32s
          final hdr = await take(3);
          final count = ByteData.sublistView(hdr).getUint16(1);
          final body = await take(count * 4);
          if (t == type) {
            return Uint8List.fromList([t, ...hdr, ...body]);
          }
        case 3: // FramebufferUpdateRequest — fixed 9B tail; skip
          await take(9);
        case 4: // KeyEvent — fixed 7B tail
          final rest = await take(7);
          if (t == type) return Uint8List.fromList([t, ...rest]);
        case 5: // PointerEvent — fixed 5B tail
          final rest = await take(5);
          if (t == type) return Uint8List.fromList([t, ...rest]);
        case 6: // ClientCutText — 7B pad+len, then len bytes
          final hdr = await take(7);
          final len = ByteData.sublistView(hdr).getUint32(3);
          final body = await take(len);
          if (t == type) {
            return Uint8List.fromList([t, ...hdr, ...body]);
          }
        default:
          throw StateError('unknown client message type $t');
      }
    }
  }

  /// Runs the scripted server side of the session. Handshake bytes are
  /// read from a private inbox — never [received].
  void serve({required List<int> serverInitTail}) {
    server.listen((sock) {
      client = sock;
      var forwarded = false;
      final inbox = BytesBuilder(copy: false);
      final inboxWaiters = <Completer<void>>[];

      Future<Uint8List> readWire(int n) async {
        while (inbox.length < n) {
          final c = Completer<void>();
          inboxWaiters.add(c);
          await c.future;
        }
        final all = inbox.toBytes();
        inbox.clear();
        if (all.length > n) inbox.add(all.sublist(n));
        return Uint8List.fromList(all.sublist(0, n));
      }

      sock.listen((d) {
        if (forwarded) {
          _push(d);
          return;
        }
        inbox.add(d);
        for (final w in List<Completer<void>>.of(inboxWaiters)) {
          if (!w.isCompleted) w.complete();
        }
        inboxWaiters.clear();
      });

      () async {
        sock.add('RFB 003.008\n'.codeUnits);
        await readWire(12); // client version
        sock.add([2, 1, 2]); // two security types: None + VNC-auth
        await readWire(1); // client picks 1
        sock.add([0, 0, 0, 0]); // SecurityResult OK
        await readWire(1); // ClientInit
        sock.add(serverInitTail); // ServerInit
        forwarded = true;
        // Any surplus already-read bytes belong to the post-handshake
        // stream — hand them to received.
        if (inbox.length > 0) {
          _push(inbox.toBytes());
          inbox.clear();
        }
      }();
    });
  }

  void send(List<int> bytes) => client?.add(bytes);

  /// Drops the accepted connection — the client sees a reset.
  void drop() => client?.destroy();

  Future<void> close() async {
    client?.destroy();
    await server.close();
  }
}

Uint8List serverInit({int w = 4, int h = 2, String name = 'qemu'}) {
  final b = BytesBuilder();
  b.add([w >> 8, w & 0xff, h >> 8, h & 0xff]);
  b.add(List.filled(16, 0)); // server pixel format (ignored)
  b.add([0, 0, 0, name.length]);
  b.add(name.codeUnits);
  return b.toBytes();
}

Uint8List frameUpdate(List<List<int>> rects) {
  final b = BytesBuilder();
  b.add([0, 0, rects.length >> 8, rects.length & 0xff]);
  for (final r in rects) {
    b.add(r);
  }
  return b.toBytes();
}

List<int> rawRect(int x, int y, int w, int h, List<int> pixels) => [
  x >> 8, x & 0xff, y >> 8, y & 0xff,
  w >> 8, w & 0xff, h >> 8, h & 0xff,
  0, 0, 0, 0, // Raw
  ...pixels,
];

void main() {
  late MockRfbServer server;
  late RfbClient client;

  setUp(() async {
    server = await MockRfbServer.start();
    client = RfbClient();
  });

  tearDown(() async {
    await client.dispose();
    await server.close();
  });

  test('handshake negotiates SecurityNone and parses ServerInit', () async {
    server.serve(serverInitTail: serverInit(w: 640, h: 480, name: 'vm1'));
    await client.connect('127.0.0.1', server.port);
    await pumpEventQueue();
    expect(client.width, 640);
    expect(client.height, 480);
    expect(client.serverName, 'vm1');
    // Client must have picked security type 1 (None).
    final fmt = await server.takeMessage(0);
    expect(fmt[4], 32); // bpp
    expect(fmt[5], 24); // depth
    expect(fmt[7], 1); // trueColour
    expect(fmt[14], 16); // rshift
    expect(fmt[15], 8); // gshift
    expect(fmt[16], 0); // bshift
    final enc = await server.takeMessage(2);
    expect(enc.sublist(4, 8), [0, 0, 0, 0]); // Raw
    expect(enc.sublist(8, 12), [0, 0, 0, 1]); // CopyRect
  });

  test('rejects an absurd framebuffer size instead of allocating it', () async {
    // width/height are u16 from the wire — a hostile/broken server can
    // declare 65535x65535 ≈ 17 GiB of framebuffer. Rejecting it in the
    // handshake keeps the downstream allocation bounded.
    server.serve(serverInitTail: serverInit(w: 65535, h: 65535));
    await expectLater(
      client.connect('127.0.0.1', server.port),
      throwsA(isA<StateError>()),
    );
  });

  test('parses a raw rectangle update', () async {
    server.serve(serverInitTail: serverInit(w: 8, h: 8));
    await client.connect('127.0.0.1', server.port);
    final updates = client.rects.first;
    // 1x2 rect at (3,4): pixels B,G,R,X x2
    server.send(
      frameUpdate([
        rawRect(3, 4, 1, 2, [10, 20, 30, 0, 40, 50, 60, 0]),
      ]),
    );
    final rects = await updates.timeout(const Duration(seconds: 2));
    expect(rects, hasLength(1));
    final r = rects.single;
    expect((r.x, r.y, r.width, r.height), (3, 4, 1, 2));
    expect(r.pixels!.sublist(0, 4), [10, 20, 30, 0]);
    expect(r.pixels!.sublist(4, 8), [40, 50, 60, 0]);
  });

  test('parses a CopyRect update', () async {
    server.serve(serverInitTail: serverInit(w: 16, h: 16));
    await client.connect('127.0.0.1', server.port);
    final updates = client.rects.first;
    server.send(
      frameUpdate([
        [0, 1, 0, 2, 0, 5, 0, 6, 0, 0, 0, 1, 0, 7, 0, 8], // x y w h enc=1 sx sy
      ]),
    );
    final r = (await updates.timeout(const Duration(seconds: 2))).single;
    expect(r.isCopyRect, isTrue);
    expect((r.srcX, r.srcY), (7, 8));
  });

  test('rejects a CopyRect whose source leaves the framebuffer', () async {
    // The compositor indexes the pixel buffer with srcX/srcY directly —
    // an out-of-bounds source is a protocol violation that must surface
    // on `errors` (→ reconnect) instead of reaching `_composite` as a
    // RangeError.
    server.serve(serverInitTail: serverInit(w: 16, h: 16));
    await client.connect('127.0.0.1', server.port);
    final errors = client.errors.first.timeout(
      const Duration(seconds: 2),
      onTimeout: () => 'no error surfaced',
    );
    // CopyRect dest (0,0,4x4) enc=1, source (15,15): 15+4 > 16.
    server.send(
      frameUpdate([
        [0, 0, 0, 0, 0, 4, 0, 4, 0, 0, 0, 1, 0, 15, 0, 15],
      ]),
    );
    final err = await errors;
    expect(err, isA<StateError>());
    expect((err as StateError).message, contains('copyrect'));
  });

  test('sendKey and sendPointer emit wire-format events', () async {
    server.serve(serverInitTail: serverInit());
    await client.connect('127.0.0.1', server.port);
    client.sendKey(Keysyms.enter, down: true);
    final key = await server.takeMessage(4);
    expect(key[1], 1); // down
    expect(ByteData.sublistView(key).getUint32(4), Keysyms.enter);
    client.sendPointer(1 | 4, 300, 200);
    final ptr = await server.takeMessage(5);
    expect(ptr, [5, 5, 1, 44, 0, 200]);
  });

  test('refuses servers without SecurityNone', () async {
    server.server.listen((sock) {
      sock.add('RFB 003.008\n'.codeUnits);
      sock.listen((_) {});
      sock.add([1, 2]); // only VNC-auth
    });
    await expectLater(
      client.connect('127.0.0.1', server.port),
      throwsA(isA<StateError>()),
    );
  });

  test('rejects a server name longer than the sanity cap', () async {
    // nameLen = 4 GiB — without the bound the client would wait on a
    // _read that never completes.
    final b = BytesBuilder()
      ..add([0, 4, 0, 2])
      ..add(List.filled(16, 0))
      ..add([0xff, 0xff, 0xff, 0xff]);
    server.serve(serverInitTail: b.toBytes());
    await expectLater(
      client.connect('127.0.0.1', server.port),
      throwsA(isA<StateError>()),
    );
  });

  test('rejects a rectangle outside the framebuffer', () async {
    server.serve(serverInitTail: serverInit());
    await client.connect('127.0.0.1', server.port);
    // 10x10 raw rect on a 4x2 framebuffer — w*h*4 would be a ~400B
    // wait, but a hostile 65535x65535 would be ~17 GiB.
    server.send(
      frameUpdate([
        [0, 0, 0, 0, 0, 10, 0, 10, 0, 0, 0, 0],
      ]),
    );
    await expectLater(
      client.errors.first.timeout(const Duration(seconds: 2)),
      completion(isA<StateError>()),
    );
  });

  test('a refused handshake closes the socket instead of leaking it', () async {
    // nTypes=0 → the server refuses before SecurityNone. connect()
    // throws, but without cleanup the accepted socket and its stream
    // subscription stay open forever — nothing else references them.
    final closed = Completer<void>();
    server.server.listen((sock) {
      // Peer FIN surfaces as onDone on the accepted socket's stream —
      // sock.done only completes on a LOCAL close, so it cannot see
      // the client hanging up.
      sock.listen(
        (_) {},
        onDone: () {
          if (!closed.isCompleted) closed.complete();
        },
      );
      sock.add('RFB 003.008\n'.codeUnits);
      sock.add(const [0, 0, 0, 0, 0]); // nTypes=0, reasonLen=0
    });
    await expectLater(
      client.connect('127.0.0.1', server.port),
      throwsA(isA<StateError>()),
    );
    await closed.future.timeout(const Duration(seconds: 2));
  });

  test(
    'close() does not emit a phantom error on voluntary disconnect',
    () async {
      // close() wakes the parked _read with a StateError — that is a
      // local shutdown, not a server/protocol failure, so it must not
      // reach `errors` (consumers treat every event as connection loss).
      server.serve(serverInitTail: serverInit());
      await client.connect('127.0.0.1', server.port);
      final errors = <Object>[];
      final sub = client.errors.listen(errors.add);
      await client.close();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(errors, isEmpty);
      await sub.cancel();
    },
  );

  test('rejects an oversized ServerCutText instead of desyncing', () async {
    // len declares ~20 MiB (> the 16 MiB cap) but only a trickle of
    // payload follows. Consuming a clamped prefix would leave the
    // remainder to be parsed as message headers — desync. The client
    // must reject the message outright.
    server.serve(serverInitTail: serverInit());
    await client.connect('127.0.0.1', server.port);
    final err = client.errors.first.timeout(const Duration(seconds: 2));
    server.send(const [
      3, 0, 0, 0, // ServerCutText + 3 pad bytes
      0x01, 0x40, 0x00, 0x01, // len = 20 971 521 > 16 MiB
      0x41, 0x41, 0x41, 0x41,
    ]);
    expect(await err, isA<StateError>());
  });

  test(
    'SetColorMapEntries consumes the colour data before the next message',
    () async {
      // RFC 6143 §7.5.1: after the type byte the header is
      // pad(1) + first-colour(2) + number-of-colours(2) + pad(2), then
      // number-of-colours * 6 bytes of RGB data. Reading `n` from the
      // trailing padding field instead leaves the colour bytes in the
      // stream — they get parsed as the next message header (desync).
      server.serve(serverInitTail: serverInit(w: 8, h: 8));
      await client.connect('127.0.0.1', server.port);
      final updates = client.rects.first;
      server.send([
        1, // SetColorMapEntries
        0, // padding
        0, 0, // first-colour
        0, 2, // number-of-colours = 2
        0, 0, // padding
        // colour 0: r=0x11 g=0x22 b=0x33, colour 1: r=0x44 g=0x55 b=0x66
        0, 0x11, 0, 0x22, 0, 0x33,
        0, 0x44, 0, 0x55, 0, 0x66,
        ...frameUpdate([
          rawRect(0, 0, 1, 1, [1, 2, 3, 0]),
        ]),
      ]);
      final rects = await updates.timeout(const Duration(seconds: 2));
      expect(rects.single.width, 1);
    },
  );

  test('surfaces an error when the server drops mid-message', () async {
    server.serve(serverInitTail: serverInit());
    await client.connect('127.0.0.1', server.port);
    // FrameUpdate header + 1 rect announced but only 4 of the 12
    // header bytes sent — then the server vanishes. The client must
    // surface the failure on errors, not hang awaiting the rest.
    server.send([0, 0, 0, 1, 0, 0]);
    server.drop();
    await expectLater(
      client.errors.first.timeout(const Duration(seconds: 2)),
      completion(isA<SocketException>()),
    );
  });
}
