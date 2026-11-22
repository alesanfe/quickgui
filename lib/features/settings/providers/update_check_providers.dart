import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:quickgui/infrastructure/networking/quickgui_releases.dart';
import 'package:quickgui/infrastructure/networking/update_install.dart';

/// Injectable seam around [fetchLatestQuickguiRelease]: tests substitute a
/// canned fetcher so no real network runs inside FakeAsync. The bool is
/// `includePrerelease` — the beta channel scans the releases listing.
final latestReleaseProvider =
    Provider<Future<ReleaseCheck> Function({bool includePrerelease})>(
      (ref) => fetchLatestQuickguiRelease,
    );

/// How this build was installed (flatpak/AppImage/deb/rpm/portable) —
/// injectable so tests exercise each channel's update action.
final installChannelProvider = Provider<InstallChannel>(
  (ref) => detectInstallChannel(),
);
