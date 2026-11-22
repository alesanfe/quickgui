/// ACT-002: connectivity state of the quickemu/quickget backend as
/// observed by the manager's refresh loop. Surfaced as a banner so a
/// dead backend never degrades silently into pid-file guesses.
enum BackendLinkState {
  /// No probe has completed yet (first refresh still in flight).
  unknown,

  /// `checkAvailability` answered true on the latest refresh —
  /// backend binaries are runnable.
  connected,

  /// `checkAvailability` answered false, or the refresh threw before
  /// completing — the VM list may be showing local files only and
  /// backend actions will fail.
  disconnected,
}

/// How long without a completed refresh before the manager shows the
/// "updates paused" banner. Three missed 5s poll cycles by default;
/// mutable so widget tests can shrink it (DateTime.now is real time
/// under testWidgets — fake-clock pumps cannot age it).
Duration managerStaleThreshold = const Duration(seconds: 15);
