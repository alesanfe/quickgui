import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:quickgui/features/machines/domain/vm_event.dart';

export 'package:quickgui/features/machines/domain/vm_event.dart'
    show VmEvent, VmEventGap;

/// Reads and tails a VM event journal directly — no backend process
/// spawn per poll (QG-022). Existing lines are replayed once (those
/// with `seq > sinceSeq`), then file modifications stream new ones.
class VmEventLog {
  VmEventLog(this.filePath);

  /// `<vmdir>/<vm>.events.jsonl`.
  final String filePath;

  /// Events since [sinceSeq], then live-appended ones. Completes when
  /// the listener is cancelled; journal errors surface as [VmEventGap]
  /// rather than killing the stream.
  Stream<VmEvent> watch({int sinceSeq = 0}) {
    late StreamController<VmEvent> controller;
    StreamSubscription<FileSystemEvent>? sub;
    var offset = 0;
    var lastSeq = sinceSeq;
    var replayed = false;
    var busy = false;
    var pending = false;

    Future<void> drainOnce() async {
      try {
        final file = File(filePath);
        final len = await file.length().then((v) => v, onError: (_) => 0);
        if (len < offset) {
          // Truncated/rotated under our byte cursor — continuity is
          // lost: resync from the top and flag it.
          offset = 0;
          if (!controller.isClosed) {
            controller.add(const VmEventGap('journal truncated'));
          }
        }
        final raf = await file.open();
        try {
          await raf.setPosition(offset);
          final chunk = await raf.read(len - offset);
          offset = len;
          // Only whole lines: a partial tail line is re-read once its
          // newline lands. Scan BYTES, not the decoded string: 0x0A
          // never occurs inside a multibyte sequence, and
          // allowMalformed's U+FFFD re-encodes to a different length —
          // a string-based cursor would drift on invalid bytes and
          // the next drain would start mid-line, losing events.
          final lastNl = chunk.lastIndexOf(0x0a);
          if (lastNl < 0) {
            offset = len - chunk.length;
          } else {
            offset = len - chunk.length + lastNl + 1;
            final region = chunk.sublist(0, lastNl);
            var pos = 0;
            for (var i = 0; i <= region.length; i++) {
              if (i == region.length || region[i] == 0x0a) {
                final line = utf8.decode(
                  region.sublist(pos, i),
                  allowMalformed: true,
                );
                pos = i + 1;
                final e = VmEvent.tryParse(line);
                if (e == null || e.seq <= lastSeq) continue;
                // Gaps only matter on the live tail — a journal that
                // already contains holes replays them silently.
                if (replayed && e.seq > lastSeq + 1) {
                  controller.add(
                    VmEventGap('missed seqs ${lastSeq + 1}..${e.seq - 1}'),
                  );
                }
                lastSeq = e.seq;
                controller.add(e);
              }
            }
          }
        } finally {
          await raf.close();
        }
        replayed = true;
      } catch (_) {
        // Unreadable journal (perm, transient lock): keep listening.
      }
    }

    Future<void> drain() async {
      // A watch event arriving mid-drain must not be dropped: mark it
      // and re-run so appended lines are not lost until the next
      // unrelated dir change.
      if (busy) {
        pending = true;
        return;
      }
      busy = true;
      try {
        do {
          pending = false;
          await drainOnce();
        } while (pending);
      } finally {
        busy = false;
      }
    }

    // When the VM dir does not exist yet (hand-placed/imported conf,
    // never launched), the journal watch cannot arm — and dart:io
    // reports a missing watched path asynchronously, never through
    // try/catch. Instead of a polling timer (a perpetual 2 s wakeup
    // for every open stream, and a pending-timer invariant violation
    // in widget tests), watch the POOL dir — it always exists because
    // the machine's conf lives in it — for the moment the VM dir
    // appears, then arm the real watch. No timers, no polling.
    StreamSubscription<FileSystemEvent>? poolSub;

    controller = StreamController<VmEvent>(
      onListen: () {
        unawaited(drain());

        void tryArm() {
          if (sub != null || controller.isClosed) return;
          if (!File(filePath).parent.existsSync()) return;
          try {
            // Any change inside the VM dir re-drains — comparing
            // e.path is brittle across separators/casing, and
            // drain() is a no-op when the journal size did not
            // change.
            sub = File(filePath).parent
                .watch(events: FileSystemEvent.modify | FileSystemEvent.create)
                .listen(
                  (_) => unawaited(drain()),
                  onError: (_) {
                    final dead = sub;
                    sub = null;
                    unawaited(dead?.cancel() ?? Future<void>.value());
                  },
                );
            unawaited(poolSub?.cancel() ?? Future<void>.value());
            poolSub = null;
            // Arming is not enough on its own: anything written into
            // the journal between listen and this moment produced no
            // watch event. Drain once so the handoff is seamless —
            // the watch covers what comes after, this covers what
            // came before.
            unawaited(drain());
          } catch (_) {
            // Raced a deletion between existsSync and watch — the
            // pool watcher below will trigger another attempt.
          }
        }

        tryArm();
        if (sub == null) {
          try {
            poolSub = File(filePath).parent.parent
                .watch(events: FileSystemEvent.create)
                .listen((_) => tryArm(), onError: (_) {});
          } catch (_) {
            // Even the pool is unwatchable — replay-only stream, the
            // degradation the original design always had.
          }
        }
      },
      onCancel: () {
        unawaited(poolSub?.cancel() ?? Future<void>.value());
        return sub?.cancel();
      },
    );
    return controller.stream;
  }

  /// Event types that count as health issues — crashes plus any
  /// `*.failed` operation result the backend records (heuristic:
  /// failure verbs all share the `.failed` suffix in the journal).
  static bool _isIssue(String type) =>
      type == 'vm.crashed' || type.endsWith('.failed') || type == 'vm.stale';

  /// One-shot count of issue events newer than [window] — the health
  /// card reads this without keeping a journal tail alive (QG-041).
  /// Events without a parseable `ts` still count: a seq-ordered
  /// journal entry with no timestamp is more likely recent than not.
  Future<int> recentIssueCount(Duration window, {DateTime? now}) async {
    try {
      return _countIssuesInText(
        await File(filePath).readAsString(),
        window,
        now,
      );
    } catch (_) {
      return 0;
    }
  }

  /// Synchronous variant for contexts where async file I/O cannot be
  /// awaited (e.g. fake-async test zones).
  int recentIssueCountSync(Duration window, {DateTime? now}) {
    try {
      return _countIssuesInText(File(filePath).readAsStringSync(), window, now);
    } catch (_) {
      return 0;
    }
  }

  int _countIssuesInText(String text, Duration window, DateTime? now) {
    final cutoff = (now ?? clock.now()).subtract(window);
    var count = 0;
    for (final line in text.split('\n')) {
      final e = VmEvent.tryParse(line);
      if (e == null || !_isIssue(e.type)) continue;
      final ts = e.ts;
      if (ts != null && ts.isBefore(cutoff)) continue;
      count++;
    }
    return count;
  }

  /// The current last sequence in the journal — the resume cursor a
  /// consumer persists so a restart loses no events (QG-023).
  Future<int> lastSeq() async {
    try {
      final text = await File(filePath).readAsString();
      var last = 0;
      for (final line in text.split('\n')) {
        final e = VmEvent.tryParse(line);
        if (e != null && e.seq > last) last = e.seq;
      }
      return last;
    } catch (_) {
      return 0;
    }
  }
}
