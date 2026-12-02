# Contributing

We welcome contributions to Quickgui.

- Help other Quickgui users by answering questions in the [Quickgui Discussions](https://github.com/orgs/quickemu-project/discussions/categories/quickgui) 🛟
- Improve the documentation in [this README](https://github.com/quickemu-project/quickgui/blob/main/README.md) and the [Quickgui Wiki](https://github.com/quickemu-project/quickgui/wiki) 📖
- File bug reports and feature requests in the [Quickgui Issues](https://github.com/quickemu-project/quickgui/issues) 📁
- Submit [Quickgui Pull requests](https://github.com/quickemu-project/quickgui/pulls) to fix bugs 🐞 or add new features ✨
  - Commit messages must [conform to the Conventional Commits specification](https://www.conventionalcommits.org/).

## Async & lifecycle policy

Quickgui runs on a single UI isolate; every `await`, `Timer` and
`StreamSubscription` is a boundary where the widget or State may stop
existing. The enforced rules:

1. **Guard after every gap.** After an `await`, touch `context` or call
   `setState` only behind `mounted`/`context.mounted`. Riverpod
   `ref.read` is safe pre-guard for input capture; the guard sits at
   the first UI-mutating statement.
2. **Terminal transitions are idempotent.** Async completions that can
   race a disposal or a user edit end in an explicit state write
   (connected / failed / cancelled) — never an implicit "last write
   wins". If user input invalidates the in-flight work, invalidate it
   with a generation counter (`probeGeneration` in
   `ssh_connect_dialog`, `_refreshGeneration` in `manager`) so a stale
   completion cannot overwrite fresher state.
3. **Dispose cancels everything.** `Timer`, `StreamSubscription`,
   `ChangeNotifier` listeners and `WidgetsBindingObserver`s are
   cancelled/removed in `dispose`. Callbacks that can fire after
   dispose (`didChangeAppLifecycleState`, delayed timers) must be
   no-ops on a defunct State — a periodic refresh may never resurrect
   it.
4. **Fire-and-forget is explicit.** Intentional un-awaited futures go
   through `unawaitedLogged(future, AppLog.X, 'what')` so failures are
   logged, not swallowed. Bare `unawaited` is reserved for futures that
   cannot fail meaningfully.
5. **Real IO needs a real-async window in tests.** `dart:io`
   (`File.readAsBytes`, `Socket.connect`, `ServerSocket.bind`) never
   resolves inside `testWidgets`' FakeAsync zone — wrap those sections
   in `tester.runAsync`, and gate nondeterministic IO behind
   `IOOverrides` or the fakes' `Completer` gates
   (`inventoryGate`) rather than sleeping.

Current async boundaries (audit map, keep current when adding one):
file watchers (`vm_event_log`, `VmIdleWatcher`), sockets (VNC
`rfb_client`, serial console, SSH probe), periodic timers (manager
refresh, VNC reconnect backoff, console screendump poll), process
handles (`ProcessRunner`), app-lifecycle observers, and the
notification/prefs write chains.
