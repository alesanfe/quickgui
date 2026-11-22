# Flatpak packaging

Build and install Quickgui as a Flatpak:

```shell
flatpak-builder --user --install --force-clean \
    build-dir flatpak/io.github.quickemu_project.Quickgui.yml
flatpak run io.github.quickemu_project.Quickgui
```

Notes:

- The manifest builds from the local source tree and downloads the Flutter
  SDK pinned by version and sha256.
- `--filesystem=home` is granted because Quickgui stores VMs in a
  user-selected working directory and shells out to `quickget`/`quickemu`.
- Quickemu itself must be installed and reachable in `PATH`. Inside a
  sandbox that means bundling it or using `flatpak-spawn --host`; the
  `--talk-name=org.freedesktop.Flatpak` permission is included so a future
  `flatpak-spawn` integration is possible.

## Host-toolchain pitfalls (seen on a no-root dev box)

- **`tray_manager` deprecation → `-Werror`**: ayatana-appindicator ≥0.5.94
  marks `app_indicator_new` deprecated and the Flutter Linux template
  compiles plugin C with `-Werror`. The manifest sets
  `CXXFLAGS`/`CFLAGS=-Wno-deprecated-declarations` (same workaround as the
  GTK-sysroot recipe in `AGENTS.md`).
- **Flutter tool git-fetch stall**: the release tarball ships `.git`, so
  every `flutter` invocation tries to fetch `github.com/flutter/flutter`
  for its upgrade check — hours on slow links. The manifest removes the
  `origin` remote before building (`git -C flutter remote remove origin`).
- **`appstreamcli compose` "not found"**: flatpak-builder ≥1.4.x looks for
  `/usr/libexec/appstreamcli-compose` **on the host**. On hosts where the
  appstream-compose package isn't installed (or flatpak-builder was built
  with a non-`/usr` prefix), the export step fails *after* a fully
  successful build. Workaround — finish+export the app dir manually:

  ```shell
  APPDIR=build-dir/io.github.quickemu_project.Quickgui
  flatpak build-finish --command=quickgui "$APPDIR" \
      --share=network --share=ipc --socket=wayland \
      --socket=fallback-x11 --device=dri --filesystem=home \
      --talk-name=org.freedesktop.Notifications \
      --talk-name=org.freedesktop.Flatpak
  flatpak build-export repo "$APPDIR"
  flatpak --user remote-add --if-not-exists --no-gpg-verify local repo
  flatpak --user install local io.github.quickemu_project.Quickgui
  ```

  Only the composed AppStream catalog data is skipped — the app ships its
  `metainfo.xml` either way. Flathub/CI builders ship the compose addon,
  so the normal manifest path is unaffected.
