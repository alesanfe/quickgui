<div align="center">
<img src=".github/logo.png" alt="Quickgui" width="256" />

# Quickgui

**An elegant virtual machine manager for the desktop**

**Made with 💝 for <img src=".github/tux.png" align="top" width="24" alt="Tux (Linux)"/>**
<!--& <img src=".github/apple.png" align="top" width="24" alt="Apple (macOS)"/>-->
</div>


<p align="center">
  &nbsp;<a href="https://wimpysworld.io/discord" target="_blank"><img alt="Discord" src="https://img.shields.io/discord/712850672223125565?style=for-the-badge&logo=discord&logoColor=%23ffffff&label=Discord&labelColor=%234253e8&color=%23e4e2e2"></a>
</p>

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

Quickgui is a graphical user interface for the [Quickemu](https://github.com/quickemu-project/quickemu) virtual machine manager.
Quickgui enables you to create and manage virtual machines from a simple and elegant interface.
Nearly 1000 operating systems supported including Windows, macOS, BSDs, and 100s of Linux distros. All with automated downloads and configuration.

# Features

- Discover and download **nearly 1000 operating systems** powered by `quickget`
- Create virtual machines with **sensible, hardware-optimised defaults** powered by `quickemu`
- Start, stop and delete VMs from the **Manager** screen
- Reconnect to a running guest with **SPICE** or open a shell with **SSH**
- Host/guest **port mapping display** for SPICE and SSH
- Available for **Linux and macOS**, packaged as .deb, .rpm, AppImage, zip and Nix flake

# Installation

Quickgui depends on Quickemu. Most package managers will automatically install Quickemu when you install Quickgui.

If you don't have Quickemu installed then go and follow the Quickemu installation steps for your operating system:

- [**Quickemu Installation**](https://github.com/quickemu-project/quickemu/wiki/01-Installation)

## Debian

A .deb package is available for Debian on our [release page](https://github.com/quickemu-project/quickgui/releases).

- Download the latest .deb package
- Install it with `apt-get install ./quickgui-1.2.10+1-linux.deb`

## Fedora

A .rpm package is available for Fedora on our [release page](https://github.com/quickemu-project/quickgui/releases).

## NixOS

### Flake

[![FlakeHub](https://img.shields.io/endpoint?url=https://flakehub.com/f/quickemu-project/quickgui/badge)](https://flakehub.com/flake/quickemu-project/quickgui)

Stable releases of Quickgui are published to FlakeHub for NixOS users. See the Quickemu flake on FlakeHub for more details:

- <https://flakehub.com/flake/quickemu-project/quickgui>

### Nixpkgs

Add Quickgui to your `systemPackages`. For example:

```nix
systemPackages = with pkgs; [
  quickgui
];
```

## Ubuntu

Ubuntu users can install Quickgui using the [.deb package described above for Debian](#debian) or from our PPA.

```shell
sudo apt-add-repository ppa:flexiondotorg/quickemu
sudo apt-get update
sudo apt-get install quickgui
```

## Other Linux

We provide an AppImage and a pre-compiled binary of Quickemu in a .zip file.

### AppImage

The AppImage should work on most Linux distributions.

* [Download](https://github.com/quickemu-project/quickgui/releases) the latest AppImage.
* `chmod +x quickgui-1.2.10+1-linux.AppImage`
* `./quickgui-1.2.10+1-linux.AppImage`

### Pre-compiled binary

* [Download](https://github.com/quickemu-project/quickgui/releases) the latest .zip file.
* `unzip quickgui-1.2.10+1-linux.zip`
* `cd quickgui-1.2.10+1-linux`
* `chmod +x quickgui`
* `./quickgui`

## macOS

A .dmg is available for both Apple Silicon (`-macos-arm64`) and Intel
(`-macos-x64`) on our [release page](https://github.com/quickemu-project/quickgui/releases).

* Download the .dmg matching your Mac, open it and drag Quickgui to Applications.
* The image is unsigned — Gatekeeper will warn on first launch; right-click → **Open** to allow it.

Linux arm64 builds (`-linux-arm64`) of the AppImage, .deb, .rpm and .zip are published alongside the x64 ones.

# Building from source

To compile the Quickgui yourself:

* [Install Flutter](https://docs.flutter.dev/get-started/install/linux/desktop)
* `git clone https://github.com/quickemu-project/quickgui.git`
* `cd quickgui`
* `flutter pub get`
* `flutter config --enable-linux-desktop`
* `flutter build linux --release`

## Macos
This requires flutter to be installed as well as xcode development for macos and cocoapods.
```bash
git clone https://github.com/quickemu-project/quickgui.git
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
  AVX2 support. See the [Quickemu documentation](https://github.com/quickemu-project/quickemu/wiki/04-Advanced-quickemu-configuration)
  for details.
- **Linux guests**: install the SPICE guest tools inside the VM for clipboard
  sharing and automatic display resizing, e.g. `sudo apt install spice-agent`
  on Debian/Ubuntu.
- **Windows guests**: see the Quickemu wiki for post-install drivers and
  tooling.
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
