<div align="center">
<img src=".github/logo.png" alt="Quickgui" width="256" />

# Quickgui

**An elegant virtual machine manager for the desktop**

**Made with 💝 for <img src=".github/tux.png" align="top" width="24" alt="Tux (Linux)"/>**
<!--& <img src=".github/apple.png" align="top" width="24" alt="Apple (macOS)"/>-->
</div>


## Contents

- [Introduction](#introduction)
- [Features](#features)
- [Installation](#installation)
- [Building from source](#building-from-source)
- [Usage](#usage)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [License](#license)

# Introduction

Quickgui is a graphical user interface for the [Quickemu](https://github.com/alesanfe/quickemu) virtual machine manager.
Quickgui enables you to create and manage virtual machines from a simple and elegant interface.
Nearly 1000 operating systems supported including Windows, macOS, BSDs, and 100s of Linux distros. All with automated downloads and configuration.

> **This repository is a ground-up rewrite (version 2.x) forked from
> [quickemu-project/quickgui](https://github.com/quickemu-project/quickgui).**
> It is designed to work with the Go implementation of Quickemu at
> [alesanfe/quickemu](https://github.com/alesanfe/quickemu), which speaks the
> versioned JSON contract this application requires. **The original Bash
> quickemu from quickemu-project will not work** — it does not emit the v1
> JSON envelope. See
> [Backend compatibility](docs/backend-integration/BACKEND_COMPATIBILITY.md).

# Features

- Discover and download **nearly 1000 operating systems** powered by `quickget`
- Create virtual machines with **sensible, hardware-optimised defaults** powered by `quickemu`
- Start, stop, pause, snapshot, clone, back up and delete VMs from the **Machines** screen
- Automated, hands-free provisioning workflows from the **Automation** screen
- Reconnect to a running guest with **SPICE** or open a shell with **SSH** — credentials stay in the system keyring
- Host/guest **port mapping display** for SPICE and SSH
- Operation centre with typed errors, cancellation and retry for long-running tasks
- Available for **Linux and macOS**

# Installation

## Requirements

### 1. The Quickemu backend (required)

Quickgui 2.x drives Quickemu through a versioned JSON contract
(`--capabilities` + `--format json` envelopes). That contract is implemented
by the Go rewrite of Quickemu — **the upstream Bash quickemu does not emit it
and is not compatible with this application**.

Build and install the backend (requires Go):

```shell
git clone https://github.com/alesanfe/quickemu.git
cd quickemu
go run ./tools/dev build
```

Then put the compiled entry points on your `PATH`:

```shell
export PATH="$PWD/bin:$PATH"
```

The binaries are `quickemu`, `quickget`, `quickgetc` and `quickreport`.
See the [backend repository](https://github.com/alesanfe/quickemu) for
packaged install options and system requirements (QEMU, KVM, `swtpm`…).

Minimum supported backend: quickemu **>= 4.9.8** emitting the v1 JSON
envelope — see
[Backend compatibility](docs/backend-integration/BACKEND_COMPATIBILITY.md).

### 2. Flutter (build time)

Flutter **>= 3.47.2 < 4.0.0** with Linux or macOS desktop support enabled.
See <https://docs.flutter.dev/get-started/install>.

## Prebuilt packages

There are no prebuilt releases of this fork yet — the .deb/.rpm/AppImage/dmg
packages published under `quickemu-project/quickgui` are the **upstream 1.x
application**, a different product that is not compatible with this backend.
Build from source as described below.

## Building from source

### Linux

```shell
git clone https://github.com/alesanfe/quickgui.git
cd quickgui
flutter pub get
flutter config --enable-linux-desktop
flutter build linux --release
```

The compiled application is in `build/linux/x64/release/bundle/`.
Optionally, native packages (.deb, .rpm, AppImage, zip) can be produced with
[fastforge](https://pub.dev/packages/fastforge):

```shell
dart pub global activate fastforge
fastforge package --platform=linux --targets=deb,rpm,appimage,zip
```

### macOS

This requires Flutter, Xcode development tools and CocoaPods.

```shell
git clone https://github.com/alesanfe/quickgui.git
cd quickgui
flutter pub get
flutter config --enable-macos-desktop
flutter build macos --release
```

The compiled application will be in `build/macos/Build/Products/Release/quickgui.app`.
You can run it with:

```shell
open ./build/macos/Build/Products/Release/quickgui.app
```

# Usage

<div align="center">
<small><b>Main Screen</b></small><br /><br />
<img src="docs/screenshots/screenshot_01_main.png" width="346" height="290" alt="Quickgui Main screen">
</div>

## Downloader

- From the main screen, click "Create new machines"
- Select the Operating System you want to install
- Select the Version of the operating system you want to use.
- Click the "Download" button.
  - The ISO will be downloaded

## First boot of a new VM

Some guests need a few extra steps after their first boot:

- **macOS guests**: macOS Ventura and newer require a host CPU with SSE 4.2 and
  AVX2 support. See the [backend documentation](https://github.com/alesanfe/quickemu)
  for details.
- **Linux guests**: install the SPICE guest tools inside the VM for clipboard
  sharing and automatic display resizing, e.g. `sudo apt install spice-agent`
  on Debian/Ubuntu.
- **Windows guests**: see the backend documentation for post-install drivers
  and tooling.
- When the download is complete, click the "Dismiss" button.

<div align="center">
<small><b>Downloader</b></small><br />
<img src="docs/screenshots/screenshot_02_downloader.png" width="346" height="290" alt="Quickgui Downloader">
</div>

## Manager

- From the main screen, click "Manage existing machines"
- The Manager screen will list available Quickemu VMs in the directory you have chosen to store them.
- Start a VM by clicking the "Play" (▶) button.
- Kill a running VM by clicking the "Stop" (■) button.
- Clicking the "Trash" (🗑) button will prompt you to delete the whole VM or just its disk image.

<div align="center">
<small><b>Manager</b></small><br />
<img src="docs/screenshots/screenshot_03_manager.png" width="346" height="290" alt="Quickgui Manager">
</div>

When a VM is running, Quickgui will display the host ports that are mapped to the SPICE and SSH ports on the guest. These ports are used to connect to the guest for display and SSH access.

### SPICE

If you close the SPICE display and wish to reconnect, you can click the "Connect display with SPICE" button. To open an SSH session, you can click the "Connect with SSH" button.

If the "Connect display with SPICE" button is disabled, the `spicy` client cannot be found. Ensure it is installed, and in your PATH (it should have been installed with `quickemu`).

### SSH

If the "Connect with SSH" button is disabled, an SSH server cannot be detected on the guest. Most guest operating systems will not install an SSH server by default, so if it was not an option during installation, you will need to install one yourself. It must be listening on port 22 (the default SSH port). Once a server is installed and running, it should be detected automatically.

"Connect with SSH" will open a terminal and attempt to connect to the guest. If the connection is successful, you will be prompted for the password. If the connection is unsuccessful, you might need to remove the host key for the guest from your `~/.ssh/known_hosts` file using something like `ssh-keygen -R [localhost]:22220`.

# Documentation

Developer documentation lives in [`docs/`](docs/):

- [Architecture overview](docs/architecture/overview.md) and [backend boundary ADR](docs/adr/0001-backend-boundary.md)
- [Quickemu backend integration](docs/backend-integration/quickemu.md)
- [State management](docs/state-management/README.md), [testing](docs/testing/README.md), [accessibility](docs/accessibility/README.md) and [security](docs/security/README.md)
- [Release process](docs/release/README.md)

# Contributing

Contributions are welcome: bug reports, feature requests, documentation fixes
and pull requests. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first —
commit messages must follow [Conventional Commits](https://www.conventionalcommits.org/).

- [Code of Conduct](CODE_OF_CONDUCT.md)
- [Security policy](SECURITY.md)

# License

Quickgui is distributed under the [MIT License](LICENSE).
