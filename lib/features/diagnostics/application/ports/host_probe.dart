/// Port for host facts the diagnostics use case needs; implemented in
/// infrastructure, faked in tests.
abstract class HostProbe {
  Future<bool> hasTool(String name);
  Future<bool> hasKvm();
  Future<String> workingDirectory();
  Future<int?> freeSpaceBytes(String directory);
  String get homeDirectory;
  String get appVersion;

  /// Whether the app can create files in [path].
  Future<bool> canWriteToDirectory(String path);

  /// Whether [path] names a directory that can be read right now —
  /// false for an unmounted removable drive, a network mount that is
  /// down or a broken symlink. QGUI-P0-062 keeps this behind the probe
  /// so library reconciliation never touches the filesystem directly
  /// (and tests can fake an unavailable pool without one).
  Future<bool> directoryExists(String path);

  /// A writable directory to fall back to when the current one is
  /// read-only (e.g. an AppImage mount point).
  String get fallbackWorkingDirectory;

  /// The detected terminal emulator, or null when none of the supported
  /// ones is installed.
  Future<String?> terminalEmulator();

  /// Host CPU/OS requirements missing to run the macOS [release] guest.
  /// Empty when the host satisfies them or cannot be determined.
  Future<List<String>> missingMacosRequirements(String release);

  /// Whether a process with [pid] is alive on the host. Uses `kill -0`
  /// through the host runner so it also works from inside Flatpak.
  Future<bool> isPidAlive(int pid);

  /// Whether [pid] is alive AND looks like [vmName]'s qemu — pid reuse
  /// is real on a busy desktop (a crashed VM's pid is recycled within
  /// minutes), and bare liveness then marks a dead machine as running:
  /// the close-protection dialog fires for a phantom, and the library
  /// shows state nothing can act on. Implementations read the process
  /// command line and degrade to plain liveness where it cannot be
  /// had (Windows, hidden cmdline) — never worse than [isPidAlive].
  Future<bool> isVmProcess(int pid, String vmName);

  /// Whether an SSH banner is served on localhost:[port] — used to tell a
  /// running VM's forwarded ssh port from an unresponsive one.
  Future<bool> isSshAlive(int port);

  /// QGUI-P1-044: whether *anything* listens on localhost TCP [port]
  /// — protocol-agnostic occupancy for the start gate's conflict
  /// check, where an SSH banner must not be required (a squatter is
  /// usually not SSH). False when nothing answers or the probe itself
  /// fails: occupation that cannot be established must never invent a
  /// start refusal.
  Future<bool> isTcpPortOccupied(int port);

  /// Host RAM in bytes (null when undeterminable) and logical CPU
  /// count — used to contextualise VM resource allocation (RES-03).
  Future<({int? ramBytes, int cpuCount})> hostResources();

  /// QGUI-P0-021: memory the host can hand out *now* without
  /// swapping (Linux `MemAvailable`, macOS free+inactive estimate),
  /// null when undeterminable. The start gate degrades to its
  /// process cap alone when this probe cannot answer — blocking
  /// every start on a probe failure is strictly worse than no
  /// preflight at all.
  Future<int?> hostAvailableMemoryBytes();

  /// USB devices visible on the host, parsed from `lsusb` — feeds the
  /// USB passthrough picker so users do not have to memorise
  /// vendor:product pairs.
  Future<List<({String vendorId, String productId, String label})>>
  usbDevices();

  /// `vendor:product` ids already claimed by running QEMU processes —
  /// a device passed to one VM cannot be attached to another until it
  /// is released. Parsed from `/proc/*/cmdline` usb-host arguments.
  Future<Set<String>> usbBusyIds();

  /// GPU/3D/display controllers on the host parsed from `lspci -nn` —
  /// feeds the GPU passthrough picker.
  Future<List<({String pciAddress, String label})>> gpuDevices();

  /// Whether IOMMU groups are configured on the host — GPU passthrough
  /// requires VT-d/AMD-Vi; the picker warns when this is absent.
  Future<bool> iommuAvailable();

  /// Actual bytes used by the disk image at [path], via
  /// `qemu-img info --output=json`; falls back to the file length when
  /// the tool or the image metadata is unavailable.
  Future<int?> diskImageUsageBytes(String path);

  /// Display-server session type ('wayland' | 'x11' | '' when
  /// headless) — reported in diagnostics so bug reports capture
  /// whether the app runs native Wayland or through XWayland (PLAT-09).
  String get sessionType;

  /// Raw session environment markers for diagnostics
  /// (`wayland_display`, `x11_display`, `gdk_backend`, `flatpak`).
  Map<String, dynamic> sessionEnvironment();
}
