@TestOn('vm')
@Tags(['capture'])
library;

import 'dart:async'
    show
        Completer,
        EventSink,
        StreamController,
        StreamSubscription,
        StreamTransformer,
        unawaited;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'package:clock/clock.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:flutter_svg/svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/shell/app_shell.dart';
import 'package:quickgui/shared/components/molecules/filter_search_field.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/widgets/dependency_warning.dart';
import 'package:quickgui/shared/widgets/lined_text_field.dart';
import 'package:quickgui/shared/widgets/scroll_dialog.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/secret_store_provider.dart';
import 'package:quickgui/capabilities/capability_manifest.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/app/theme/app_theme.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/os_family.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/presentation/operating_system_selection.dart';
import 'package:quickgui/features/catalog/presentation/version_selection.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/automation/application/ports/automation_backend.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/presentation/automation_page.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/features/catalog/presentation/option_selection.dart';
import 'package:quickgui/features/create/presentation/import_image.dart';
import 'package:quickgui/features/create/presentation/create_page.dart';
import 'package:quickgui/features/create/presentation/create_wizard_page.dart';
import 'package:quickgui/features/create/presentation/downloader_page_button.dart';
import 'package:quickgui/features/diagnostics/domain/backend_preflight.dart';
import 'package:quickgui/features/diagnostics/presentation/debget_not_found_page.dart';
import 'package:quickgui/features/diagnostics/presentation/diagnostics_page.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/home/presentation/dashboard_page.dart';
import 'package:quickgui/features/catalog/infrastructure/os_icon_assets.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/backend_link.dart';
import 'package:quickgui/features/machines/domain/vm_lock.dart';
import 'package:quickgui/features/machines/domain/vom_probe.dart';
import 'package:quickgui/features/machines/presentation/details/vm_console_page.dart';
import 'package:quickgui/features/machines/presentation/details/vm_monitor_card.dart';
import 'package:quickgui/features/machines/presentation/details/vm_page.dart';
import 'package:quickgui/features/machines/presentation/details/vm_settings_page.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_snapshots_view.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/features/settings/presentation/settings_page.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/features/settings/providers/settings_providers.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/features/settings/providers/update_check_providers.dart';
import 'package:quickgui/infrastructure/networking/quickgui_releases.dart';
import 'package:quickgui/infrastructure/quickemu/api/quickemu_api_client.dart';
import 'package:quickgui/infrastructure/networking/update_install.dart';
import 'package:quickgui/infrastructure/secrets/file_secret_store.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';

import '../support/fakes/fake_automation_backend.dart';
import '../support/fakes/fake_file_picker.dart';
import '../support/fakes/fake_rfb_server.dart';
import '../support/fakes/fake_process.dart';
import '../support/fakes/fake_backend_preflight.dart';
import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

import 'package:quickgui/features/machines/application/ports/proc.dart';

/// Real fonts so text and icons render as in the app — every family declared
/// in FontManifest.json (Roboto via alchemist, MaterialIcons, package fonts).
Future<void> _loadAllFonts() async {
  final bundle = rootBundle;
  List<dynamic> manifest;
  try {
    manifest = json.decode(
      await bundle.loadString('FontManifest.json'),
    ) as List<dynamic>;
  } catch (_) {
    manifest = const [];
  }
  for (final e in manifest) {
    final entry = e as Map<String, dynamic>;
    var family = entry['family'] as String;
    if (family.startsWith('packages/alchemist/')) {
      family = family.substring('packages/alchemist/'.length);
    }
    final loader = FontLoader(family);
    for (final f in entry['fonts'] as List<dynamic>) {
      loader.addFont(
        bundle.load((f as Map<String, dynamic>)['asset'] as String),
      );
    }
    try {
      await loader.load();
    } catch (_) {
      // Asset unavailable in the test bundle — fall back below.
    }
  }
  // Explicit fallbacks: Roboto ships with alchemist, MaterialIcons with the
  // framework.
  for (final (family, assets) in [
    (
      'Roboto',
      [
        'Regular',
        'Medium',
        'Bold',
      ].map((w) => 'packages/alchemist/assets/fonts/Roboto/Roboto-$w.ttf'),
    ),
    // The .conf editor uses fontFamily 'monospace'; map it to Roboto so
    // captures show real text instead of missing-glyph boxes.
    (
      'monospace',
      ['Regular']
          .map((w) => 'packages/alchemist/assets/fonts/Roboto/Roboto-$w.ttf'),
    ),
    ('MaterialIcons', ['fonts/MaterialIcons-Regular.otf'].map((p) => p)),
  ]) {
    final loader = FontLoader(family);
    var added = false;
    for (final a in assets) {
      try {
        loader.addFont(bundle.load(a));
        added = true;
      } catch (_) {}
    }
    if (added) {
      try {
        await loader.load();
      } catch (_) {}
    }
  }
}

/// Fixed path so the rendered "machines directory" label is deterministic
/// and the goldens stay stable across runs. Recreated in setUpAll with
/// minimal valid .conf files so the Manager lists VMs (it scans
/// Directory.current pointed to by the workingDirectory pref).
/// QUICKGUI_CAPTURE_DIR relocates the sandbox on hosts where /tmp is
/// quota-constrained — regenerate goldens under the same override so
/// the rendered label stays consistent.
final Directory _vmDir = Directory(
  Platform.environment['QUICKGUI_CAPTURE_DIR'] ?? '/tmp/qg_capture_vms',
);

/// Genuinely empty working directory for first-run captures — the
/// Manager scans real .conf files, so an empty library needs an empty
/// dir on disk, not just empty providers (ONB-01).
final Directory _emptyVmDir = Directory(
  '${Platform.environment['QUICKGUI_CAPTURE_DIR'] ?? '/tmp/qg_capture_vms'}_empty',
);

/// Stable asset dir for fixtures built once per suite run (real tar
/// creation is async) — _resetVmDir would wipe them between tests.
final Directory _assetDir = Directory(
  '${Platform.environment['QUICKGUI_CAPTURE_DIR'] ?? '/tmp/qg_capture_vms'}_assets',
);

/// Second registered library pool — the import pool picker only opens
/// when >1 pool exists, so the fixture needs a real existing dir (the
/// pools provider drops non-existent paths).
final Directory _extraPoolDir = Directory(
  '${Platform.environment['QUICKGUI_CAPTURE_DIR'] ?? '/tmp/qg_capture_vms'}_pool2',
);

/// Bundled `icons/quickemu/*.svg` paths by OS code — populated in
/// setUpAll via [loadOsIcons] so captures paint the same per-OS icons
/// the shipped app does.
late final Map<String, String> _osIcons;

/// The Manager writes the workingDirectory pref into the process-global
/// Directory.current — restore it per test so a deleted dir never
/// cascades into later captures.
late final Directory _originalCwd;

/// Recreate the VM sandbox before EVERY test (not setUpAll): a mid-suite
/// failure must not leave a deleted Directory.current for the rest.
void _resetVmDir() {
  Directory.current = _originalCwd;
  if (_vmDir.existsSync()) _vmDir.deleteSync(recursive: true);
  _vmDir.createSync(recursive: true);
  for (final name in ['ubuntu-24.04', 'windows-11', 'debian-12']) {
    File('${_vmDir.path}/$name.conf').writeAsStringSync(
      'guest_os="linux"\n'
      'disk_img="$name/disk.qcow2"\n'
      'ram="4G"\n'
      'cpu_cores="2"\n'
      'disk_size="32G"\n'
      'boot="efi"\n'
      'display="spice"\n',
    );
    Directory('${_vmDir.path}/$name').createSync();
    // A disk file gives the details pane a real mtime ("Last used:
    // today") and a path the fake probe can report usage for.
    File('${_vmDir.path}/$name/disk.qcow2')
        .writeAsBytesSync(List.filled(128, 0));
    // The console's screendump fallback polls
    // <tmp>/quickgui-console-<vm>.ppm via real IO — a leftover from
    // 474's seed (or an earlier suite run on this machine) flips a
    // stopped-VM console into a decode-pending spinner race.
    final shot = File(
      p.join(Directory.systemTemp.path, 'quickgui-console-$name.ppm'),
    );
    if (shot.existsSync()) shot.deleteSync();
  }
  if (_emptyVmDir.existsSync()) _emptyVmDir.deleteSync(recursive: true);
  _emptyVmDir.createSync(recursive: true);
}

/// Handle to the FakeRfbServer the harness most recently started —
/// captures that kick the session mid-test (473) reach it through
/// here; assigned by the interactionVnc factory, read by the interact.
FakeRfbServer? _liveRfbStub;

/// Fake catalogue entry used by both the OS-selection page and the
/// version-selection page.
final OperatingSystem _captureOs = OperatingSystem('Ubuntu', 'ubuntu')
  ..versions = [
    Version('24.04')..options.add(Option('desktop', 'qemu')),
    Version('25.04')..options.add(Option('desktop', 'qemu')),
    Version('25.10')..options.add(Option('desktop', 'qemu')),
  ]
  // Intrinsic, not via _captureOsList: captures that embed _captureOs in
  // an interactionCatalogue render its row before the shared list's
  // lazy initializer runs, so the description must live on the object
  // itself or the golden depends on suite access order.
  ..description = 'Debian-based Linux desktop — free, secure and easy to use.';

/// >6 options — the threshold at which OptionSelection mounts its
/// AutocompleteSearchBar (≤6 renders no search field at all).
final Version _manyOptionsVersion = Version('24.04')
  ..options.addAll([
    for (final name in const [
      'desktop',
      'server',
      'cloud',
      'minimal',
      'netinst',
      'kvm',
      'docker',
    ])
      Option(name, 'qemu'),
  ]);

/// Deep version history — real distros carry 15+ releases; the
/// 3-version _captureOs never exercises VersionSelection's scrollable
/// regime (634_versions_many).
final OperatingSystem _manyVersionsOs = OperatingSystem('Debian', 'debian')
  ..versions = [
    for (final v in const [
      '8',
      '9',
      '10',
      '11',
      '11.1',
      '11.2',
      '11.3',
      '11.4',
      '11.5',
      '11.6',
      '11.7',
      '11.8',
      '11.9',
      '11.10',
      '11.11',
      '12',
      '12.1',
      '12.2',
      '12.3',
      '13',
    ])
      Version(v)..options.add(Option('desktop', 'qemu')),
  ];

/// Museum-style version whose option carries curator `detail` — the
/// option-detail dialog and the advanced-filter sheet only render on
/// editions with that metadata (catalogRichOption).
final Version _museumVersion = Version('6.22')
  ..options.add(
    Option(
      'full',
      'qemu',
      detail: <String, Object?>{
        'name': 'MS-DOS',
        'version': '6.22',
        'release_date': '1994-08-24',
        'platform': 'x86',
        'variant_name': 'Full install',
        'provided_by': 'OS Museum',
        'developers': 'Microsoft',
        'family_name': 'dos',
        'ui_types': 'cli',
        'boot_script': 'qemu',
        'release_level': 'stable',
        'os': <String, Object?>{
          'name': 'MS-DOS',
          'family_name': 'dos',
          'ui_types': 'cli',
        },
      },
    ),
  );

/// Museum option whose detail carries a `secondary` list (INFO2.*) —
/// the detail dialog then renders a 'Secondary install N' section per
/// entry (mainframe-style companion installs).
final Version _museumSecondaryVersion = Version('21.1')
  ..options.add(
    Option(
      'full',
      'qemu',
      detail: <String, Object?>{
        'name': 'MVS/TSO',
        'version': '21.1',
        'provided_by': 'OS Museum',
        'os': <String, Object?>{'name': 'MVS', 'family_name': 'mainframe'},
        'secondary': <Object?>[
          <String, Object?>{
            'name': 'MVS Turnkey',
            'description': 'Pre-built MVS 3.8j system',
            'os': <String, Object?>{'name': 'MVS', 'family_name': 'mainframe'},
          },
        ],
      },
    ),
  );

/// Museum option WITH hosted screenshot URLs — a separate fixture so
/// the detail/filter captures above stay free of the preview strip
/// (and its Image.network error states).
final Version _museumShotsVersion = Version('6.22')
  ..options.add(
    Option(
      'full',
      'qemu',
      detail: <String, Object?>{
        'name': 'MS-DOS',
        'version': '6.22',
        'provided_by': 'OS Museum',
        'screenshots': <Object?>[
          'https://example.invalid/shots/msdos-setup.png',
          'https://example.invalid/shots/msdos-prompt.png',
        ],
        'os': <String, Object?>{'name': 'MS-DOS', 'family_name': 'dos'},
      },
    ),
  );

/// Same museum option plus `deb_shots` — the detail dialog then offers
/// 'Load bundled screenshots (N)' (311 feeds `vom-shots` a real PNG).
final Version _museumDebShotsVersion = Version('6.22')
  ..options.add(
    Option(
      'full',
      'qemu',
      detail: <String, Object?>{
        'name': 'MS-DOS',
        'version': '6.22',
        'provided_by': 'OS Museum',
        'deb_shots': 2,
        'os': <String, Object?>{'name': 'MS-DOS', 'family_name': 'dos'},
      },
    ),
  );

/// Five museum editions spanning every grouping dimension — family
/// (dos/unix/windows), era (1970s–2000s), interface (gui/cli/tui) and
/// emulator (qemu/86box/bochs/pce) all produce multi-item sections, so
/// the group-by captures (789–793) show real headers, collapse and the
/// applied-filter badge instead of _museumVersion's single 'full' row.
final Version _museumGroupsVersion = Version('3.11')
  ..options.addAll([
    Option(
      'win31',
      'qemu',
      detail: <String, Object?>{
        'name': 'Windows 3.1',
        'version': '3.11',
        'release_date': '1992-03-10',
        'ui_types': 'gui',
        'boot_script': 'qemu',
        'provided_by': 'OS Museum',
        'orig_source_url': 'https://archive.org/details/win31',
        'screenshots': <Object?>['https://example.invalid/w31.png'],
        'os': <String, Object?>{'name': 'Windows', 'family_name': 'windows'},
      },
    ),
    Option(
      'msdos622',
      'qemu',
      detail: <String, Object?>{
        'name': 'MS-DOS',
        'version': '6.22',
        'release_date': '1994-08-24',
        'ui_types': 'cli',
        'boot_script': 'qemu',
        'provided_by': 'OS Museum',
        'os': <String, Object?>{'name': 'MS-DOS', 'family_name': 'dos'},
      },
    ),
    Option(
      'xenix',
      'qemu',
      detail: <String, Object?>{
        'name': 'Xenix',
        'version': '2.3.4',
        'release_date': '1988-05-01',
        'ui_types': 'tui',
        'boot_script': '86box',
        'provided_by': 'OS Museum',
        'os': <String, Object?>{'name': 'Xenix', 'family_name': 'unix'},
      },
    ),
    Option(
      'unixv7',
      'qemu',
      detail: <String, Object?>{
        'name': 'Unix V7',
        'version': '7th Edition',
        'release_date': '1979-01-01',
        'ui_types': 'cli',
        'boot_script': 'bochs',
        'provided_by': 'OS Museum',
        'os': <String, Object?>{'name': 'Unix', 'family_name': 'unix'},
      },
    ),
    Option(
      'winxp',
      'qemu',
      detail: <String, Object?>{
        'name': 'Windows XP',
        'version': '5.1',
        'release_date': '2001-10-25',
        'release_level': 'beta',
        'ui_types': 'gui',
        'boot_script': 'pce',
        'provided_by': 'OS Museum',
        'os': <String, Object?>{'name': 'Windows', 'family_name': 'windows'},
      },
    ),
  ]);

/// Ubuntu with fully populated catalogue metadata — claims, ranking
/// rationale and two artifacts (one rich with requirements+checksum+
/// URL, one sparse → 'Not reported' rows). `_captureOs` carries no
/// metadata, so 70's dialog renders the empty regime; 785/786/838
/// cover the populated one. A function (not a shared list) so each
/// capture gets fresh OperatingSystem objects — catalogue consumers
/// must never observe mutations leaked across tests.
List<OperatingSystem> _catalogMetadataRich() => [
  OperatingSystem('Ubuntu', 'ubuntu')
    ..versions = [
      Version('24.04')..options.add(Option('desktop', 'qemu')),
      Version('24.04')..options.add(Option('server', 'qemu')),
    ]
    ..metadata = CatalogSystemMetadata(
      family: osFamilyFor('ubuntu'),
      ranking: const CatalogRanking(
        reason:
            'Ranked first: active LTS with verified downloads and '
            'documented unattended install path.',
        evidence: CatalogEvidence(
          source: 'quickgui curation notes',
          kind: CatalogEvidenceKind.editorial,
        ),
      ),
      claims: const [
        CatalogClaim(
          'verified',
          CatalogEvidence(
            source: 'releases.ubuntu.com SHA256SUMS',
            kind: CatalogEvidenceKind.upstream,
          ),
          release: '24.04',
          edition: 'desktop',
        ),
        CatalogClaim(
          'official-source',
          CatalogEvidence(
            source: 'quickget catalog declaration',
            kind: CatalogEvidenceKind.backend,
          ),
        ),
        CatalogClaim(
          'active',
          CatalogEvidence(
            source: 'ubuntu.com release cadence',
            kind: CatalogEvidenceKind.upstream,
          ),
        ),
        CatalogClaim(
          'maintained',
          CatalogEvidence(
            source: 'ubuntu.com security updates',
            kind: CatalogEvidenceKind.upstream,
          ),
        ),
      ],
      artifacts: [
        CatalogArtifactMetadata(
          release: '24.04',
          edition: 'desktop',
          architecture: 'amd64',
          format: 'iso',
          language: 'en',
          downloadBytes: 5900000000,
          checksum: 'sha256:9f2a1c…e7b4',
          downloadUrl: Uri.parse(
            'https://releases.ubuntu.com/24.04/ubuntu-24.04-desktop-amd64.iso',
          ),
          publishedAt: DateTime(2026, 4),
          requirements: const SystemRequirements(
            minimumRamMiB: 4096,
            recommendedRamMiB: 8192,
            minimumDiskGiB: 25,
            recommendedDiskGiB: 50,
            minimumCpuCores: 2,
            requiresUefi: true,
            requiresTpm: false,
          ),
        ),
        const CatalogArtifactMetadata(
          release: '24.04',
          edition: 'server',
          architecture: 'amd64',
        ),
      ],
    ),
  _captureOs,
];

/// tag-vocabulary arm ids that render through claims (non-execution,
/// category-valid) — generated from catalog_labels.dart ×
/// tag_vocabulary.g.dart; the 25 execution-tag ids are covered by
/// [_catalogExecTagsOs] artifact test results instead.
const _catalogTagLabelIds = <String>[
  '9front',
  '9legacy',
  'abandoned',
  'accessibility',
  'active',
  'advanced',
  'advanced-pick',
  'alma-linux',
  'alpine',
  'android',
  'android-interface',
  'android-open-source-project',
  'android-x86',
  'animators',
  'anonymity',
  'answer-file',
  'antivirus',
  'antix',
  'apparmor',
  'apple-silicon',
  'appliance-image',
  'appliance-os',
  'arabic',
  'arch',
  'archive-source',
  'archived',
  'archlinux',
  'arm-device',
  'arm32',
  'arm64',
  'artists',
  'artix',
  'atomic',
  'atomic-updates',
  'audio-engineers',
  'audio-production',
  'auditors',
  'authentication-required',
  'autoinstall',
  'automation-untested',
  'autoyast',
  'available-unverified',
  'aws',
  'azure',
  'backup',
  'backup-server',
  'bare-metal',
  'beginner-friendly',
  'beginner-pick',
  'beos',
  'binary-distribution',
  'bios-compatible',
  'bios-only',
  'blackarch',
  'blissos',
  'boot-manager',
  'boot-repair',
  'bsd',
  'btrfs',
  'budgie',
  'buildroot',
  'cachyos',
  'calculate-linux',
  'catalan',
  'centos',
  'centos-stream',
  'children',
  'chinese',
  'chromebook',
  'chromeos-interface',
  'chromiumos',
  'cinnamon',
  'cli-only',
  'cloud',
  'cloud-administrators',
  'cloud-image',
  'cloud-image-format',
  'cloud-init',
  'cloud-instances',
  'cloud-platform',
  'commercial',
  'community',
  'community-favorite',
  'community-maintained',
  'community-source',
  'compartmentalization',
  'compressed',
  'container-host',
  'container-image',
  'container-native',
  'content-creators',
  'corepure64',
  'cosmic',
  'couch-gaming',
  'creative',
  'custom-desktop',
  'daily-use',
  'data-recovery',
  'debian',
  'debian-edu',
  'declarative',
  'deepin-desktop',
  'deprecated-entry',
  'designers',
  'desktop',
  'desktop-agnostic',
  'developer',
  'developers',
  'development-build',
  'devops-engineers',
  'devuan',
  'diagnostics',
  'digital-forensics',
  'discontinued',
  'disk-cloning',
  'disk-image',
  'disk-repair',
  'dos',
  'download-auth-required',
  'dragonflybsd',
  'duplicate-candidate',
  'edge',
  'education',
  'elementary-os',
  'embedded',
  'embedded-devices',
  'endeavour-os',
  'engineers',
  'english-only',
  'enlightenment',
  'enterprise',
  'enterprise-users',
  'enthusiasts',
  'evaluation',
  'experimental',
  'expert',
  'families',
  'fatdog64',
  'featured',
  'fedora',
  'fedora-coreos',
  'firewall',
  'firmware',
  'firmware-image',
  'firmware-tools',
  'first-boot-setup',
  'fixed-release',
  'fluxbox',
  'forensic-analysts',
  'free-software',
  'freebsd',
  'freedos',
  'freestanding-os',
  'freeware',
  'french',
  'from-scratch',
  'full-disk-encryption',
  'funtoo',
  'gamers',
  'gamescope',
  'gaming',
  'garuda',
  'gcp',
  'general-purpose',
  'gentoo',
  'german',
  'ghostbsd',
  'gnome',
  'gnu-hurd',
  'gpu-passthrough',
  'graphical-installer',
  'guix-system',
  'haiku',
  'haiku-desktop',
  'hardened',
  'hardenedbsd',
  'hardware-acceleration',
  'hardware-test',
  'headless',
  'help-desk',
  'hidden',
  'historical',
  'hobbyists',
  'home-server',
  'home-users',
  'homelab',
  'hyper-v',
  'hypervisor',
  'hypervisor-os',
  'hyprland',
  'i3',
  'ignition',
  'illumos',
  'image-based',
  'img',
  'immutable',
  'immutable-system',
  'inactive',
  'incident-responders',
  'incident-response',
  'independent',
  'installation-media',
  'installer',
  'intel-mac',
  'intermediate',
  'iot',
  'iso',
  'isolation',
  'it-support',
  'japanese',
  'kali',
  'kde-plasma',
  'kickstart',
  'kiosk',
  'kiosk-interface',
  'knoppix',
  'korean',
  'kubernetes',
  'kubernetes-administrators',
  'kubuntu',
  'laptop',
  'large-enterprise',
  'law-enforcement',
  'legacy-cpu',
  'legacy-entry',
  'legacy-hardware',
  'legacy-hardware-users',
  'lightweight',
  'lineageos',
  'linux',
  'linux-knowledge-required',
  'linux-mint',
  'live',
  'live-installer',
  'lomiri',
  'loongarch64',
  'low-memory',
  'lts',
  'lubuntu',
  'lvm',
  'lxde',
  'lxqt',
  'mac',
  'macos',
  'macos-aqua',
  'mageia',
  'mail-server',
  'maintained',
  'maintenance-mode',
  'malware-analysis',
  'mandriva',
  'manjaro',
  'manual-download',
  'mate',
  'media-center',
  'memory-test',
  'metadata-incomplete',
  'minimal',
  'minix',
  'mips',
  'mips64',
  'miracle-wm',
  'mirror-source',
  'missing-checksum',
  'mixed-license',
  'mobile',
  'mobile-users',
  'modern-hardware',
  'moksha',
  'monitoring',
  'multiarch',
  'multilingual',
  'multimedia',
  'multiple-desktops',
  'musicians',
  'mx-linux',
  'nas',
  'needs-review',
  'netboot',
  'netbsd',
  'network-administrators',
  'network-appliance',
  'network-boot',
  'network-installer',
  'network-security',
  'networking-knowledge-required',
  'new',
  'nightly',
  'nixos',
  'no-technical-knowledge-required',
  'nomadbsd',
  'non-systemd',
  'official-source',
  'offline-installer',
  'omnios',
  'open-source',
  'openbox',
  'openbsd',
  'openindiana',
  'openmandriva',
  'openrc',
  'openstack',
  'opensuse',
  'opensuse-microos',
  'opensuse-slowroll',
  'openwrt',
  'operating-system-study',
  'oracle-linux',
  'original',
  'os2',
  'osint',
  'ostree',
  'other',
  'ova',
  'pantheon',
  'parabola',
  'partitioning',
  'partitioning-knowledge-required',
  'password-recovery',
  'pc',
  'pclinuxos',
  'penetration-testers',
  'pentesting',
  'pentoo',
  'personal-users',
  'phosh',
  'plan9',
  'plasma-mobile',
  'pop-os',
  'popular',
  'portable',
  'porteus',
  'portuguese',
  'postmarketos',
  'power-users',
  'ppc',
  'ppc64',
  'ppc64le',
  'preinstalled-image',
  'preseed',
  'primary-school-students',
  'primeos',
  'privacy',
  'privacy-users',
  'programming-knowledge-required',
  'proprietary',
  'prototype',
  'proxmox',
  'puppy-linux',
  'pxe',
  'qcow2',
  'qemu-guest-agent',
  'qtile',
  'quickemu-untested',
  'raspberry-pi',
  'raw-image',
  'reactos',
  'read-only-root',
  'recently-updated',
  'recommended',
  'recovery',
  'recovery-image',
  'red-teamers',
  'redistributable',
  'redistribution-restricted',
  'redox',
  'regional-distribution',
  'regional-use',
  'remixos',
  'reproducible',
  'rescue',
  'research-grade',
  'research-os',
  'researchers',
  'resource-intensive',
  'retro-gamers',
  'reverse-engineering',
  'rhel',
  'riscv64',
  'rocky-linux',
  'rolling-release',
  'rosa-linux',
  'router',
  'runit',
  'russian',
  's390x',
  's6',
  'salix',
  'san',
  'scientific',
  'scientists',
  'secondary-school-students',
  'secure-boot',
  'secure-boot-required',
  'secure-erase',
  'security',
  'security-beginners',
  'security-knowledge-required',
  'security-professionals',
  'security-training',
  'self-hosting',
  'selinux',
  'semi-rolling',
  'server',
  'server-hardware',
  'signature-missing',
  'single-board-computer',
  'single-board-computers',
  'site-reliability-engineers',
  'slackel',
  'slackware',
  'slax',
  'smartos',
  'snapshot',
  'solaris',
  'solus',
  'source-based',
  'spanish',
  'sparc',
  'spice',
  'stable',
  'staff-pick',
  'standard-resources',
  'storage',
  'storage-administrators',
  'students',
  'subscription',
  'superseded',
  'suse',
  'sway',
  'sysadmins',
  'systemd',
  'tablet',
  'tarball',
  'teachers',
  'telephony',
  'testing',
  'text-installer',
  'tiny-core',
  'tpm',
  'tpm-required',
  'transactional',
  'trending',
  'trinity',
  'ubuntu',
  'ubuntu-budgie',
  'ubuntu-cinnamon',
  'ubuntu-core',
  'ubuntu-mate',
  'ubuntu-server',
  'ubuntu-studio',
  'ubuntu-unity',
  'uefi-compatible',
  'uefi-only',
  'uefi-required',
  'ukui',
  'unity',
  'university-students',
  'unix',
  'unstable',
  'unsupported-download',
  'utility',
  'vendor-maintained',
  'vendor-supported',
  'verified-boot',
  'very-lightweight',
  'vhd',
  'vhdx',
  'video-editors',
  'video-production',
  'virtio',
  'virtual-machine',
  'virtual-machines',
  'virtualization',
  'virtualization-administrators',
  'virtualization-knowledge-required',
  'vmdk',
  'vmware',
  'vocational-students',
  'void',
  'vpn',
  'vulnerable-lab',
  'wayland',
  'web-interface',
  'windows',
  'windows-nt',
  'windows-pe',
  'windows-server',
  'windows-shell',
  'workstation',
  'x11',
  'x86',
  'x86_64',
  'xen',
  'xfce',
  'xubuntu',
  'zenwalk',
  'zfs',
  'zorin-os',
  // Uncategorized vocabulary ids — present in `labels` and the
  // catalogTagLabel switch but absent from catalogCategoryVocabulary,
  // so isValid rejects them as claims and tagsFor() can never emit
  // them. They still render: the metadata dialog's claims loop calls
  // catalogTagLabel(claim.tag) for every claim without an isValid
  // gate, and load_catalog's tag-declaration path adds claims without
  // filtering — so seeded claims exercise their arms faithfully.
  'alpine-based',
  'android-based',
  'arch-based',
  'buildroot-based',
  'chromiumos-based',
  'debian-based',
  'fedora-based',
  'freebsd-based',
  'freestanding',
  'gentoo-based',
  'hurd',
  'lfs-based',
  'mandriva-based',
  'netbsd-based',
  'nixos-based',
  'openbsd-based',
  'rhel-based',
  'routeros',
  'slackware-based',
  'suse-based',
  'ubuntu-based',
  'void-based',
  'window-manager',
  'x86-64',
  'yocto-based',
];

/// The four ids whose labels the satisfied-tag pruning would hide from
/// a dense claim set (manual-install/no-install-required suppress
/// automation-untested; unknown-status/download-untested yield to any
/// same-category sibling) — claimed alone so each survives.
/// Download-status ids split by evidence rule (catalog_metadata
/// isValid): mechanism tags only need non-editorial evidence so they
/// ride the unscoped claims; verification tags additionally need
/// observedAt + release + edition, which scopes them out of
/// tagsFor() — they surface through the artifact claims in
/// [_catalogExecTagsOs] instead.
const _catalogTagLabelMechanism = <String>{
  'archive-source',
  'authentication-required',
  'available-unverified',
  'community-source',
  'manual-download',
  'mirror-source',
  'missing-checksum',
  'official-source',
  'signature-missing',
  'unsupported-download',
};

const _catalogScopedDownloadIds = <String>[
  'available',
  'broken-link',
  'checksum-mismatch',
  'checksum-verified',
  'product-key-required',
  'registration-required',
  'removed-upstream',
  'signature-invalid',
  'signature-verified',
  'temporarily-unavailable',
  'verified',
];

const _catalogTagLabelEdgeIds = <String>[
  'download-untested',
  'manual-install',
  'no-install-required',
  'unknown-status',
];

List<OperatingSystem> _catalogTagLabelsOs() => [
  OperatingSystem('Tag coverage', 'tagcov')
    ..versions = [Version('1.0')..options.add(Option('desktop', 'qemu'))]
    ..metadata = CatalogSystemMetadata(
      family: osFamilyFor('ubuntu'),
      claims: [
        for (final id in _catalogTagLabelIds)
          CatalogClaim(
            id,
            _catalogTagLabelMechanism.contains(id)
                ? const CatalogEvidence(
                    source: 'capture tag seed',
                    kind: CatalogEvidenceKind.upstream,
                  )
                : const CatalogEvidence(
                    source: 'capture tag seed',
                    kind: CatalogEvidenceKind.editorial,
                  ),
          ),
      ],
    ),
  _captureOs,
];

List<OperatingSystem> _catalogTagLabelsEdgeOs() => [
  OperatingSystem('Edge tags', 'edgetags')
    ..versions = [Version('1.0')..options.add(Option('desktop', 'qemu'))]
    ..metadata = CatalogSystemMetadata(
      family: osFamilyFor('ubuntu'),
      claims: [
        for (final id in _catalogTagLabelEdgeIds)
          CatalogClaim(
            id,
            const CatalogEvidence(
              source: 'capture tag seed',
              kind: CatalogEvidenceKind.editorial,
            ),
          ),
      ],
    ),
  _captureOs,
];

/// Execution-tag labels can never arrive via claims (tagsFor drops
/// them) — they surface through artifact test `supportedTags`, split
/// by result semantics: pass yields the non-failure set, fail yields
/// exactly the four failure tags.
List<OperatingSystem> _catalogExecTagsOs() => [
  OperatingSystem('Exec tags', 'exectags')
    ..versions = [Version('1.0')..options.add(Option('desktop', 'qemu'))]
    ..metadata = CatalogSystemMetadata(
      family: osFamilyFor('ubuntu'),
      artifacts: [
        CatalogArtifactMetadata(
          release: '24.04',
          edition: 'desktop',
          architecture: 'x86-64',
          // Verification download-status tags are claim-scoped — they
          // only enter tagsFor() for this release/edition, so they can
          // only render inside the expanded artifact tile.
          claims: [
            for (final id in _catalogScopedDownloadIds)
              CatalogClaim(
                id,
                CatalogEvidence(
                  source: 'capture dl seed',
                  kind: CatalogEvidenceKind.upstream,
                  observedAt: DateTime(2026, 6),
                ),
                release: '24.04',
                edition: 'desktop',
              ),
          ],
          tests: [
            CatalogTestResult(
              quickemuVersion: '4.9',
              qemuVersion: '9.2',
              hostArchitecture: 'x86_64',
              guestArchitecture: 'x86-64',
              firmware: 'ovmf',
              acceleration: 'kvm',
              testedAt: DateTime(2026, 6),
              result: 'pass',
              evidence: const CatalogEvidence(
                source: 'capture exec seed',
                kind: CatalogEvidenceKind.test,
              ),
              verifiedTags: const {
                'audio-working',
                'bios-tested',
                'boots-successfully',
                'clipboard-working',
                'display-working',
                'efi-tested',
                'first-boot-successful',
                'guest-agent-working',
                'installs-successfully',
                'kvm',
                'kvm-tested',
                'network-working',
                'qemu',
                'quickemu-experimental',
                'quickemu-supported',
                'quickemu-unsupported',
                'quickgui-tested',
                'shared-folder-working',
                'tcg-tested',
                'unattended-partial',
                'unattended-supported',
              },
            ),
            CatalogTestResult(
              quickemuVersion: '4.9',
              qemuVersion: '9.2',
              hostArchitecture: 'x86_64',
              guestArchitecture: 'x86-64',
              firmware: 'ovmf',
              acceleration: 'kvm',
              testedAt: DateTime(2026, 6),
              result: 'fail',
              evidence: const CatalogEvidence(
                source: 'capture exec seed',
                kind: CatalogEvidenceKind.test,
              ),
              verifiedTags: const {
                'automation-broken',
                'boot-failure',
                'install-failure',
                'known-issues',
              },
            ),
          ],
        ),
      ],
    ),
  _captureOs,
];

/// Two realistic snapshot rows (as `quickemu snapshots list --json`
/// returns them) — feeds the rename/export row buttons.
/// Capability matrix that disables every `_cap()`-gated VM-menu verb —
/// the "minimal backend" profile behind captures 865/866.
const Map<String, dynamic> _minimalMenuCaps = {
  'snapshots': false,
  'safeDeletePlan': false,
  'verifiedArchives': false,
  'screenshot': false,
  'sendKeys': false,
  'monitorCommands': false,
  'profiles': false,
  'diskOps': false,
  'clone': false,
  'exportImport': false,
  'tomlConfig': false,
  'hotplug': false,
};

/// Writes a synthetic S-11 flipbook frame (`.thumbnails/<vm>.ppm`) —
/// gradient + window rect + taskbar so the 48×32 row thumbnail reads
/// as a desktop, not noise. Shared by 864 (all rows) and 875 (the
/// reset-thumbnail fallback rows).
void _writeCapturePpm(String vm, int r0, int g0, int b0) {
  const w = 96;
  const h = 64;
  final px = BytesBuilder();
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var r = r0 + x ~/ 8;
      var g = g0 + y ~/ 8;
      var bl = b0 + (x + y) ~/ 16;
      // window rect + taskbar give the frame readable structure.
      if (x > 14 && x < 78 && y > 8 && y < 48) {
        r = 235;
        g = 235;
        bl = 235;
      }
      if (y >= h - 6) {
        r = 25;
        g = 25;
        bl = 25;
      }
      px.add([r, g, bl]);
    }
  }
  File(p.join(_vmDir.path, '.thumbnails', '$vm.ppm'))
    ..createSync(recursive: true)
    ..writeAsBytesSync([...'P6\n$w $h\n255\n'.codeUnits, ...px.toBytes()]);
}

const List<Map<String, dynamic>> _snapRows = [
  {
    'name': 'before-upgrade',
    'date': 1762150000,
    'size': 10485760,
    'vm-state-size': 0,
    'desc': 'Clean install before dist-upgrade',
  },
  {
    'name': 'daily-2026-11-02',
    'date': 1762000000,
    'size': 52428800,
    'vm-state-size': 268435456,
  },
];

/// Deep snapshot history — QEMU VMs accumulate 10+ snapshots; the
/// 2-row _snapRows never exercises the Snapshots tab's scrollable
/// regime (635_snapshots_tab).
final List<Map<String, dynamic>> _snapRowsMany = [
  for (final (i, name) in [
    'golden-image',
    'pre-upgrade',
    'weekly-2026-11-17',
    'weekly-2026-11-10',
    'weekly-2026-11-03',
    'monthly-2026-10',
    'before-kernel-6.12',
    'net-install-done',
    'first-boot-ok',
    'baseline',
    'post-clone',
    'scratch',
  ].indexed)
    {
      'name': name,
      'date': 1762200000 - i * 86400 * 7,
      'size': 33554432 + i * 4194304,
      'vm-state-size': i.isEven ? 268435456 : 0,
      if (i == 0) 'desc': 'Known-good image after monthly patching',
    },
];

/// Hierarchical snapshot tree for the 'Snapshot tree' block
/// (SNAP-04): base → weekly-sync → hotfix-net chain plus a sibling
/// weekly-sync-2 — exercises depth indent, '└─' prefixes and the
/// per-node delete-branch descendant counts (673/674).
final List<Map<String, dynamic>> _snapTreeItems = [
  {'name': 'base', 'depth': 0},
  {'name': 'weekly-sync', 'depth': 1},
  {'name': 'hotfix-net', 'depth': 2},
  {'name': 'weekly-sync-2', 'depth': 1},
];

/// Realistic multi-entry slice of the quickget catalogue (~950 upstream) —
/// enough rows for the OS-selection capture to exercise list density and
/// scrolling (VISTA-029 N-2). Icons resolve to the generic fallback so the
/// render stays deterministic (SVG assets would race FakeAsync).
final List<OperatingSystem> _captureOsList = [
  _captureOs,
  OperatingSystem('Kubuntu', 'kubuntu'),
  OperatingSystem('Ubuntu MATE', 'ubuntu-mate'),
  OperatingSystem('Xubuntu', 'xubuntu'),
  // Versions on these three let the Create "Quick start" row render its
  // four one-tap cards instead of a lonely Ubuntu (VISTA-035).
  OperatingSystem('Debian', 'debian')
    ..versions = [Version('13')..options.add(Option('desktop', 'qemu'))],
  OperatingSystem('Fedora', 'fedora')
    ..versions = [Version('42')..options.add(Option('desktop', 'qemu'))],
  OperatingSystem('Linux Mint', 'linuxmint'),
  OperatingSystem('Arch Linux', 'archlinux'),
  OperatingSystem('openSUSE', 'opensuse'),
  OperatingSystem('Pop!_OS', 'popos'),
  OperatingSystem('Zorin OS', 'zorin'),
  OperatingSystem('NixOS', 'nixos'),
  OperatingSystem('Windows 11', 'windows')
    ..versions = [Version('11')..options.add(Option('desktop', 'qemu'))],
  OperatingSystem('FreeDOS', 'freedos'),
  // Icon-less entries exercise the OsIcon letter-avatar fallback —
  // one resolved through the -variant rule, one plain avatar.
  OperatingSystem('Windows Server', 'windows-server'),
  OperatingSystem('Qubes OS', 'qubes')
    ..description = 'Security-focused OS built on Xen isolation.',
];

/// Fixed machine library for dashboard captures — mirrors the three VMs
/// written into [_vmDir] by [_resetVmDir].
const _captureMachines = <LibraryMachine>[
  LibraryMachine(
    name: 'debian-12',
    confPath: '/vms/debian-12.conf',
    state: 'stopped',
    values: {'cpu_cores': '2', 'ram': '2G'},
  ),
  LibraryMachine(
    name: 'ubuntu-24.04',
    confPath: '/vms/ubuntu-24.04.conf',
    state: 'running',
    values: {'cpu_cores': '4', 'ram': '4G'},
    pid: 42424,
  ),
  LibraryMachine(
    name: 'windows-11',
    confPath: '/vms/windows-11.conf',
    state: 'stopped',
    values: {'cpu_cores': '8', 'ram': '8G'},
  ),
];

/// Synchronous [VmConfigStore]: `loadRaw`/`saveRaw` resolve on the
/// microtask queue so dialogs never wait on real file IO inside
/// `testWidgets`.
class _SyncVmConfigStore extends VmConfigFileStore {
  /// [dir] mirrors the app's baseDir injection — relative confs resolve
  /// inside the VM sandbox, not the ambient process cwd (QGUI-M-005).
  _SyncVmConfigStore(String dir) : _dir = dir, super(baseDir: () => dir);
  final String _dir;

  String _resolve(String confPath) =>
      p.isAbsolute(confPath) ? confPath : p.join(_dir, confPath);

  @override
  Future<String> loadRaw(String confPath) =>
      Future.value(File(_resolve(confPath)).readAsStringSync());

  @override
  Future<void> saveRaw(String confPath, String content) async =>
      File(_resolve(confPath)).writeAsStringSync(content);
}

List<Override> _appOverrides({
  required bool dark,
  bool backendAvailable = true,
  ProcResult? actionResult,
  Map<String, Map<String, dynamic>>? jsonResponses,
  FakeHostProbe? probe,
  String? runningVm,
  bool emptyLibrary = false,
  List<Map<String, dynamic>>? trashItems,
  FakeAutomationBackend? automation,
  Map<String, dynamic>? guestExec,
  bool offlineTools = false,
  List<Map<String, dynamic>>? snapshots,
  String? extraPool,
  Map<String, Object?>? prefs,
  Map<String, AppFailure>? jsonErrors,
  bool downloadProc = false,
  BackendPreflight? preflight,
  SecretStore? secrets,
  String? workingDir,
  // Last-word knob for seeds no dedicated parameter covers — a
  // paused/stale inventory state, a hung or throwing refresh, a down
  // backend. Applied after every default above so it can override any.
  void Function(FakeVirtualizationBackend b)? backendSetup,
  // Release-check outcome the pinned latestReleaseProvider answers —
  // 287 seeds an errorKind so the updates dialog paints its failure
  // body instead of the update-available pair.
  Future<ReleaseCheck> Function({bool includePrerelease})? releaseCheck,
  // `quickprovision` on PATH — 308 paints the automation EmptyState.
  bool automationAvailable = true,
  // Per-capture OS catalogue — 316 needs a macOS entry that the shared
  // _captureOsList deliberately lacks (adding it globally would reflow
  // every OS-list golden).
  List<OperatingSystem>? catalogue,
  // Non-null → the catalogue future completes with this error so the
  // OS-selection 'Could not load the OS catalogue' empty state shows.
  Object? catalogueError,
  // Non-null → the pinned vmLibraryProvider throws it — the
  // dashboard/manager 'Could not load machines' error card (the real
  // pool scan is replaced by this override, so backend-side knobs
  // like listVmsError never reach it).
  Object? libraryError,
  // Non-null → diagnosticsProvider is replaced by one that throws it
  // — the Diagnostics page's centred 'Error: …' + Retry body. Same
  // StateError-not-Exception caveat as libraryError: Riverpod retries
  // Exception failures so the provider would never settle.
  Object? diagnosticsError,
  // vmProbeReportProvider does real async file IO that can never
  // resolve inside the fake-async zone — 325 swaps in an identical
  // sync-read provider so the real parse + tile path still runs.
  bool syncVmProbe = false,
  // REL-003: non-false → capabilityManifestProvider answers the real
  // bundled manifest so diagnostics' 'Backend compatibility' skew rows
  // render (the shared default stays null — the asset future never
  // resolves inside FakeAsync).
  bool realCapabilityManifest = false,
  // Per-capture library rows — 482 needs members carrying
  // network/extra_nics so _segmentMembers can render the populated
  // branch; the shared _captureMachines rows carry neither key.
  List<LibraryMachine>? machines,
  // Pinned ApiDiscovery for the Settings 'Remote API' tile — the real
  // provider probes sockets that can never answer inside fake-async,
  // so without this the status-coloured detail line never renders.
  ApiDiscovery? apiDiscovery,
}) => [
  backendProvider.overrideWithValue(() {
    final b = FakeVirtualizationBackend()
      ..available = backendAvailable
      ..vms = emptyLibrary
          ? const <String>[]
          : ['ubuntu-24.04', 'windows-11', 'debian-12']
      ..trashItems = trashItems ?? const []
      ..guestExecResult = guestExec
      ..offlineTools = offlineTools
      ..snapshots = snapshots ?? const []
      ..states = {
        ?runningVm: {'name': runningVm, 'state': 'running', 'pid': runningPid},
      }
      ..capabilities = {
        'schemaVersion': 1,
        'applicationVersion': '4.9.9',
        'capabilities': {'snapshots': true, 'safeDeletePlan': false},
      }
      ..lastActionResult = actionResult
      ..jsonResponses.addAll(jsonResponses ?? const {})
      ..jsonErrors.addAll(jsonErrors ?? const {})
      ..downloadProcess = downloadProc ? FakeProcess() : null;
    backendSetup?.call(b);
    return b;
  }()),
  hostProbeProvider.overrideWithValue(
    probe ??
        (FakeHostProbe()
          // With a second pool registered the primary must exist too —
          // the pools provider drops dirs that don't exist on disk,
          // and the probe's default dir is a nonexistent path.
          ..dir = extraPool == null ? '/home/tester/vms' : _vmDir.path
          ..diskUsage = {
            // Keys are the absolute paths the details pane resolves
            // (`<workingDir>/<disk_img>`) since V-03 path resolution.
            for (final name in ['ubuntu-24.04', 'windows-11', 'debian-12'])
              '${_vmDir.path}/$name/disk.qcow2': 2 * 1024 * 1024 * 1024,
          }),
  ),
  backendPreflightProbeProvider.overrideWithValue(
    FakeBackendPreflightProbe(preflight),
  ),
  osCatalogueProvider.overrideWithValue(
    catalogueError != null
        // Delayed, not Future.error — the failure must land only
        // after the page's FutureBuilder has attached its error
        // handler, or the zone reports an unhandled async error.
        ? Future<List<OperatingSystem>>.delayed(
            Duration.zero,
            () => throw Exception('$catalogueError'),
          )
        : Future.value(catalogue ?? _captureOsList),
  ),
  // Reads/writes the real .conf files on disk, but stays synchronous so
  // captures don't depend on real file IO completing under FakeAsync.
  vmConfigStoreProvider.overrideWithValue(
    _SyncVmConfigStore(emptyLibrary ? _emptyVmDir.path : _vmDir.path),
  ),
  preferencesRepositoryProvider.overrideWithValue(
    FakePreferencesRepository()
      ..store['workingDirectory'] = emptyLibrary
          ? _emptyVmDir.path
          : _vmDir.path
      // STO-04: the pool picker only opens when the library has >1
      // pool, so the import-pool captures register a second real dir.
      ..store['extraLibraryDirs'] = extraPool == null
          ? '[]'
          : jsonEncode(<String>[extraPool])
      ..store.addAll(prefs ?? const <String, Object?>{})
      ..store['downloadHistory'] = <String>[
        'ubuntu-24.04 desktop — completed',
        'debian-12 netinst — completed',
      ],
  ),
  initialSettingsProvider.overrideWithValue(
    SettingsState(
      themeMode: dark ? AppThemePreference.dark : AppThemePreference.light,
    ),
  ),
  // Pin the availability probe so the automation form renders
  // regardless of whether the capture host has quickprovision installed.
  automationAvailableProvider.overrideWith((ref) async => automationAvailable),
  // Fake automation backend: the page's discoverRuns() calls
  // listRuns() per VM dir, which the real backend serves by spawning
  // `quickprovision list` — a real Process.start inside FakeAsync
  // leaves a pending timer and kills the capture.
  automationBackendProvider.overrideWithValue(
    automation ?? FakeAutomationBackend(),
  ),
  // The dashboard lists machines via a real directory scan — pin a
  // fixed library so captures are host-independent. libraryError takes
  // the propagation path instead: it seeds the error one provider
  // upstream so the real vmLibraryProvider body rethrows it. The throw
  // must be an Error, not an Exception — Riverpod's default retry
  // (ProviderContainer.defaultRetry) re-runs providers that fail with
  // an Exception, parking them at AsyncLoading-with-error for the whole
  // backoff, and `when(error:)` never sees a settled AsyncError.
  if (libraryError != null)
    libraryPoolsProvider.overrideWith(
      (ref) async => throw StateError('$libraryError'),
    )
  else
    vmLibraryProvider.overrideWith(
      (ref) async =>
          machines ??
          (emptyLibrary ? const <LibraryMachine>[] : _captureMachines),
    ),
  if (diagnosticsError != null)
    diagnosticsProvider.overrideWith(
      (ref) async => throw StateError('$diagnosticsError'),
    ),
  // Real bundled OS icons — the default provider is empty, which would
  // paint generic laptop placeholders the shipped app never shows.
  osIconsProvider.overrideWithValue(_osIcons),
  // Pinned release check — the default fetcher hits api.github.com for
  // real, so the updates dialog (and its golden) would depend on the
  // capture host's network. '99.0.0' is newer than any appVersion the
  // fixtures report, keeping the update-available branch deterministic.
  latestReleaseProvider.overrideWithValue(
    releaseCheck ??
        ({bool includePrerelease = false}) async => (
          version: '99.0.0',
          errorKind: null,
          errorDetail: null,
          notes: 'Capture fixture release notes.',
          assets: const <ReleaseAsset>[],
          prerelease: false,
        ),
  ),
  // Fixed install channel — detectInstallChannel() probes the host
  // (flatpak/AppImage/dpkg), which would change the dialog's action
  // label between capture machines.
  installChannelProvider.overrideWithValue(InstallChannel.portable),
  // Same FakeAsync constraint as the preflight probe — the manifest
  // asset never resolves inside the capture zone, and the report's
  // timeout guard would leave a pending Timer at teardown.
  capabilityManifestProvider.overrideWith(
    (ref) async =>
        realCapabilityManifest ? _realCaptureCapabilityManifest : null,
  ),
  // Keyring/SSH/LUKS secrets — the real store would call
  // `secret-tool`; captures override per-ID with a fake-runner store.
  secretStoreProvider.overrideWithValue(secrets ?? SecretStore()),
  // AppShell's quit path scans workingDirectoryProvider (which reads
  // Directory.current, not the pref) for live pid files — pin it to
  // the sandbox only for captures that exercise that path.
  if (workingDir != null)
    workingDirectoryProvider.overrideWith(
      () => _FixedWorkingDirectory(workingDir),
    ),
  // 325 — the real provider awaits file.readAsString(), a real IO
  // future that never resolves inside the capture's fake-async zone.
  // Same lookup + tolerant parse, but read synchronously.
  if (syncVmProbe)
    vmProbeReportProvider.overrideWith((ref, vmDir) async {
      ref.watch(vmLibraryProvider);
      final file = File(p.join(vmDir, '.vom-probe.json'));
      if (!file.existsSync()) return null;
      try {
        final decoded = jsonDecode(file.readAsStringSync());
        if (decoded is! Map<String, dynamic>) return null;
        return vomProbeReportFromMap(decoded);
      } catch (_) {
        return null;
      }
    }),
  if (apiDiscovery != null)
    apiServiceProvider.overrideWith((ref) async => apiDiscovery),
];

Widget _app({
  required bool dark,
  Widget? home,
  RouterConfig<Object>? router,
  bool backendAvailable = true,
  ProcResult? actionResult,
  Map<String, Map<String, dynamic>>? jsonResponses,
  FakeHostProbe? probe,
  String? runningVm,
  bool emptyLibrary = false,
  List<Map<String, dynamic>>? trashItems,
  FakeAutomationBackend? automation,
  Map<String, dynamic>? guestExec,
  bool offlineTools = false,
  List<Map<String, dynamic>>? snapshots,
  String? extraPool,
  Map<String, Object?>? prefs,
  Map<String, AppFailure>? jsonErrors,
  bool downloadProc = false,
  BackendPreflight? preflight,
  SecretStore? secrets,
  String? workingDir,
  // Last-word knob for seeds no dedicated parameter covers — a
  // paused/stale inventory state, a hung or throwing refresh, a down
  // backend. Applied after every default above so it can override any.
  void Function(FakeVirtualizationBackend b)? backendSetup,
  Future<ReleaseCheck> Function({bool includePrerelease})? releaseCheck,
  bool automationAvailable = true,
  List<OperatingSystem>? catalogue,
  Object? catalogueError,
  Object? libraryError,
  Object? diagnosticsError,
  bool syncVmProbe = false,
  List<LibraryMachine>? machines,
  bool realCapabilityManifest = false,
  ApiDiscovery? apiDiscovery,
  // Accessibility theme — app.dart picks AppTheme.highContrast from
  // the pref; the harness bypasses that selection, so captures opt in
  // explicitly (the _text200 loop covers scale, nothing covered HC).
  bool highContrast = false,
  // Translated-surface captures — the delegate serves the matching
  // preloaded .po; null keeps the English default.
  Locale? locale,
}) => ProviderScope(
  overrides: _appOverrides(
    dark: dark,
    backendAvailable: backendAvailable,
    actionResult: actionResult,
    jsonResponses: jsonResponses,
    probe: probe,
    runningVm: runningVm,
    emptyLibrary: emptyLibrary,
    trashItems: trashItems,
    automation: automation,
    guestExec: guestExec,
    offlineTools: offlineTools,
    snapshots: snapshots,
    extraPool: extraPool,
    prefs: prefs,
    jsonErrors: jsonErrors,
    downloadProc: downloadProc,
    preflight: preflight,
    secrets: secrets,
    workingDir: workingDir,
    backendSetup: backendSetup,
    releaseCheck: releaseCheck,
    automationAvailable: automationAvailable,
    catalogue: catalogue,
    catalogueError: catalogueError,
    libraryError: libraryError,
    diagnosticsError: diagnosticsError,
    syncVmProbe: syncVmProbe,
    machines: machines,
    realCapabilityManifest: realCapabilityManifest,
    apiDiscovery: apiDiscovery,
  ),
  // platform: linux — captures must match the shipped desktop app;
  // the default test platform (Android) paints mobile selection
  // handles/carets on focused fields that desktop builds never show.
  child: router == null
      ? testApp(
          theme:
              (highContrast
                      ? AppTheme.highContrast(dark: dark)
                      : dark
                      ? AppTheme.dark()
                      : AppTheme.light())
                  .copyWith(platform: TargetPlatform.linux),
          locale: locale,
          home: home ?? const SizedBox(),
        )
      : _testRouterApp(
          router,
          theme:
              (highContrast
                      ? AppTheme.highContrast(dark: dark)
                      : dark
                      ? AppTheme.dark()
                      : AppTheme.light())
                  .copyWith(platform: TargetPlatform.linux),
          locale: locale,
        ),
);

/// MaterialApp.router twin of [testApp] — same delegates/locale so
/// captures hosted on a real GoRouter (the AppShell quit dialog needs
/// its StatefulNavigationShell) stay pixel-identical.
MaterialApp _testRouterApp(
  RouterConfig<Object> router, {
  ThemeData? theme,
  Locale? locale,
}) => MaterialApp.router(
  debugShowCheckedModeBanner: false,
  theme: theme,
  locale: locale ?? const Locale('en'),
  supportedLocales: const [Locale('en'), Locale('es')],
  localizationsDelegates: const [
    TestLocalizationsDelegate(),
    ...GlobalMaterialLocalizations.delegates,
    GlobalWidgetsLocalizations.delegate,
  ],
  routerConfig: router,
);

/// Delivers a platform-side window event ('close', 'focus', …) to the
/// app's `WindowListener`s — window_manager registers its handler from
/// the singleton constructor, so `addListener` in AppShell.initState is
/// enough wiring; this simulates the native side firing.
Future<void> _injectWindowEvent(WidgetTester t, String eventName) =>
    t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'window_manager',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('onEvent', {'eventName': eventName}),
      ),
      (_) {},
    );

/// AppShell's quit path scans workingDirectoryProvider for live pid
/// files — the provider reads Directory.current, so captures pin a
/// fixed dir instead of the process cwd.
class _FixedWorkingDirectory extends WorkingDirectory {
  _FixedWorkingDirectory(this._dir);

  final String _dir;

  @override
  String build() => _dir;
}

/// Quit-dialog host: AppShell needs a real StatefulNavigationShell,
/// which only a GoRouter StatefulShellRoute hands over. One branch is
/// enough — the dialog renders over whatever the branch shows.
GoRouter _quitRouter() => GoRouter(
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => AppShell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [GoRoute(path: '/', builder: (_, _) => const Manager())],
        ),
      ],
    ),
  ],
);

/// Full-route-table twin of `appRouterProvider` — the `home:` captures
/// never mount AppShell chrome around non-Manager pages, so these
/// captures host each main destination inside the real shell.
/// [initialLocation] selects the branch (`/machines/debian-12` also
/// exercises the nested `:name`/`settings` routes).
GoRouter _fullRouter(String initialLocation) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => AppShell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/home', builder: (_, _) => const DashboardPage()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/machines',
              builder: (context, state) =>
                  Manager(initialStatus: state.uri.queryParameters['status']),
              routes: [
                GoRoute(
                  path: ':name',
                  builder: (context, state) =>
                      VmPage(vmName: state.pathParameters['name']!),
                  routes: [
                    GoRoute(
                      path: 'settings',
                      builder: (context, state) => VmSettingsPage(
                        vmName: state.pathParameters['name']!,
                        section: state.uri.queryParameters['section'],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/create', builder: (_, _) => const CreatePage()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/automation',
              builder: (_, _) => const AutomationPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/activity', builder: (_, _) => const ActivityPage()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/diagnostics',
              builder: (_, _) => const DiagnosticsPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
          ],
        ),
      ],
    ),
  ],
);

/// Drains a live FakeRfbServer session: the socket handshake and frame
/// decode happen on the real event loop (runAsync windows), widget
/// updates land on pumps. [frame] is the fake-time step per round —
/// 450ms+ also advances the recorder's 400ms capture timer.
Future<void> _drainVnc(
  WidgetTester t, {
  int rounds = 8,
  Duration frame = const Duration(milliseconds: 450),
}) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await t.pump(frame);
  }
}

/// Writes a 5-minute-window metrics jsonl for ubuntu-24.04 and nudges
/// the sampler so VmMonitorCard paints populated rows — shared by the
/// metrics card and its 'Export metrics' menu captures.
Future<void> _seedMonitorMetrics(
  WidgetTester t, {
  bool hotCpu = false,
  int balloonBase = 3500000000,
}) async {
  final f = File(
    p.join(_vmDir.path, '.thumbnails', 'ubuntu-24.04.conf.metrics.jsonl'),
  )..createSync(recursive: true);
  final b = StringBuffer();
  final now = DateTime.now();
  for (var i = 0; i < 40; i++) {
    b.writeln(
      jsonEncode({
        // Trail wall-clock now — the card filters to a 5-minute
        // window, so fixed dates would age out and shrink to nil.
        'at': now.subtract(Duration(seconds: (39 - i) * 5)).toIso8601String(),
        'balloon': balloonBase + i * 12000000,
        'cpu%': hotCpu ? 96 + (i % 3) : 25 + (i % 9) * 6,
        'rd': 1800000 + (i % 7) * 420000,
        'wr': 850000 + (i % 5) * 310000,
        'rx': 140000 + (i % 6) * 9000,
        'tx': 55000 + (i % 4) * 7000,
      }),
    );
  }
  f.writeAsStringSync(b.toString());
  ProviderScope.containerOf(t.element(find.byType(VmMonitorCard)))
      .refresh(vmStatsSamplerProvider('${_vmDir.path}/ubuntu-24.04.conf'));
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Sends a desktop_drop channel event — the plugin's platform side is
/// absent in tests, so DropTarget callbacks are driven straight.
Future<void> _fireDropEvent(WidgetTester t, String method, Object? args) =>
    t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'desktop_drop',
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );

/// Stands in for `Process.start` results — SecretStore pipes the secret
/// into `secret-tool store`/`openssl enc` through stdin, so the sink
/// must accept bytes and close cleanly.
class _FakeProcess implements Process {
  _FakeProcess({this.exitCodeOverride = 0});

  final int exitCodeOverride;
  final StreamController<List<int>> _stdinCtrl =
      StreamController<List<int>>.broadcast();

  @override
  late final IOSink stdin = IOSink(_stdinCtrl.sink);

  @override
  Stream<List<int>> get stdout => const Stream.empty();

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  Future<int> get exitCode => Future.value(exitCodeOverride);

  @override
  int get pid => 0;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => true;
}

/// Per-capture [HttpOverrides] — the binding's blanket-400 client only
/// reaches downloadReleaseAsset's 'http' arm (973); these fakes answer
/// 200+wrong-bytes ('mismatch', 984) or throw SocketException
/// ('connection', 985).
final class _FakeCaptureHttpOverrides extends HttpOverrides {
  _FakeCaptureHttpOverrides({this.bytes, this.connectError = false});
  final List<int>? bytes;
  final bool connectError;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _FakeCaptureHttpClient(bytes, connectError);
}

final class _FakeCaptureHttpClient extends Fake implements HttpClient {
  _FakeCaptureHttpClient(this._bytes, this._connectError);
  final List<int>? _bytes;
  final bool _connectError;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    if (_connectError) {
      throw const SocketException('capture-forced disconnect');
    }
    return _FakeCaptureHttpRequest(_bytes ?? const []);
  }

  @override
  void close({bool force = false}) {}
}

final class _FakeCaptureHttpRequest extends Fake implements HttpClientRequest {
  _FakeCaptureHttpRequest(this._bytes);
  final List<int> _bytes;

  @override
  final HttpHeaders headers = _FakeCaptureHttpHeaders();

  @override
  Future<HttpClientResponse> close() async =>
      _FakeCaptureHttpResponse(_bytes, 200);
}

final class _FakeCaptureHttpHeaders extends Fake implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
}

final class _FakeCaptureHttpResponse extends Fake
    implements HttpClientResponse {
  _FakeCaptureHttpResponse(List<int> bytes, this.statusCode)
    : _stream = Stream.value(bytes);
  final Stream<List<int>> _stream;

  @override
  final int statusCode;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  Stream<S> transform<S>(StreamTransformer<List<int>, S> streamTransformer) =>
      _stream.transform(streamTransformer);

  /// `downloadReleaseAsset`/`fetchReleaseChecksums` idle-bound the body
  /// with `res.timeout(...)` — without this override Fake's
  /// noSuchMethod throws and every download degrades to 'io'.
  @override
  Stream<List<int>> timeout(
    Duration timeLimit, {
    void Function(EventSink<List<int>>)? onTimeout,
  }) => _stream.timeout(timeLimit, onTimeout: onTimeout);

  @override
  Future<S> fold<S>(
    S initialValue,
    S Function(S previous, List<int> element) combine,
  ) => _stream.fold(initialValue, combine);
}

/// Update-available fixture shared by the download-failure captures
/// (973 'http' via the binding's blanket-400 client; 984 'mismatch' and
/// 985 'connection' via a scoped HttpOverrides.global in the
/// interaction).
Future<ReleaseCheck> _updateDownloadSeed({
  bool includePrerelease = false,
}) async => (
  version: '99.0.0',
  errorKind: null,
  errorDetail: null,
  notes: 'Capture fixture release notes.',
  assets: const <ReleaseAsset>[
    (
      name: 'quickgui-99.0.0-linux-x86_64.zip',
      url: 'https://example.invalid/quickgui-99.0.0.zip',
      size: 4194304,
    ),
  ],
  prerelease: false,
);

/// SecretStore wired to a fake runner — `which`/`secret-tool`/`openssl`
/// answer from memory so no real keyring or user vault is touched.
/// A lookup only hits when the entry's last attr equals [lookupVar]
/// (the VM name, conf path or env-var name the caller keyed it by);
/// [keyring] false lands the file-backend path, [openssl] false drops
/// to SecretBackend.none.
SecretStore _fakeSecretStore({
  String? lookupVar,
  String lookup = 's3cret',
  bool keyring = true,
  bool openssl = true,
  bool storeOk = true,
}) {
  Future<ProcessResult> runner(
    String exe,
    List<String> args, {
    String? workingDirectory,
  }) async {
    if (exe == 'which') {
      final tool = args.isEmpty ? '' : args.first;
      final found =
          (tool == 'secret-tool' && keyring) || (tool == 'openssl' && openssl);
      return ProcessResult(0, found ? 0 : 1, '/usr/bin/$tool', '');
    }
    if (args.isNotEmpty && args[0] == 'lookup') {
      final hit = lookupVar != null && args.last == lookupVar;
      return ProcessResult(0, hit ? 0 : 1, hit ? lookup : '', '');
    }
    return ProcessResult(0, 0, '', '');
  }

  Future<Process> spawner(String exe, List<String> args) async =>
      _FakeProcess(exitCodeOverride: storeOk ? 0 : 1);

  return SecretStore(
    runner: runner,
    spawner: spawner,
    // SecretStore does NOT forward spawner to the vault fallback —
    // without this a failing keyring spawns a REAL openssl process.
    fallback: FileSecretStore(
      runner: runner,
      spawner: spawner,
      vaultDir: '${_assetDir.path}/secrets',
    ),
    vaultDir: '${_assetDir.path}/secrets',
  );
}

/// Pinned instant for every capture — relative-time text ('21 d ago',
/// 'Last used: today', 'checked just now') must not drift with the wall
/// clock or goldens rot daily. Matches the fixed seed dates below.
final _pinnedClock = Clock.fixed(DateTime(2026, 11, 24, 12));

Future<void> _capture(
  WidgetTester t,
  Widget widget,
  String name, {
  Future<void> Function(WidgetTester t)? interact,
  String? runningVm,
  Size? size,
  double? textScale,
  bool keepSnackBar = false,
  List<String>? deadPidVms,
  FakeFilePicker? filePicker,
  FakeRfbServer? vncServer,
  bool ffmpegStub = false,
}) => withClock(
  _pinnedClock,
  () => _captureUnpinned(
    t,
    widget,
    name,
    interact: interact,
    runningVm: runningVm,
    size: size,
    textScale: textScale,
    keepSnackBar: keepSnackBar,
    deadPidVms: deadPidVms,
    filePicker: filePicker,
    vncServer: vncServer,
    ffmpegStub: ffmpegStub,
  ),
);

Future<void> _captureUnpinned(
  WidgetTester t,
  Widget widget,
  String name, {
  Future<void> Function(WidgetTester t)? interact,
  String? runningVm,
  Size? size,
  double? textScale,
  bool keepSnackBar = false,
  List<String>? deadPidVms,
  FakeFilePicker? filePicker,
  FakeRfbServer? vncServer,
  bool ffmpegStub = false,
}) async {
  t.view.physicalSize = size ?? windowSize;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  if (textScale != null) {
    t.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  // file_picker 12 on Linux talks to the xdg-desktop-portal over D-Bus —
  // unresolvable inside a widget test. The swap is always installed so a
  // stray picker can't hang the suite; per-capture fakes answer instead.
  {
    final prior = FilePickerPlatform.instance;
    FilePickerPlatform.instance = filePicker ?? FakeFilePicker();
    addTearDown(() => FilePickerPlatform.instance = prior);
  }
  if (ffmpegStub) {
    // `which ffmpeg` must answer yes at pumpWidget time — a transient
    // stub on the real PATH (~/.local/bin hosts quickemu-net already).
    final stub = File('${Platform.environment['HOME']}/.local/bin/ffmpeg')
      ..writeAsStringSync('#!/bin/sh\nexit 0\n');
    Process.runSync('chmod', ['+x', stub.path]);
    addTearDown(() {
      if (stub.existsSync()) stub.deleteSync();
    });
  }
  // The RFB stub must accept before the console's initState resolves its
  // endpoint — bind on the real event loop, then record the port.
  if (vncServer != null) {
    await t.runAsync(vncServer.start);
    addTearDown(() => vncServer.stop());
  }
  if (runningVm != null) {
    // The Manager marks a VM active when <vm>/<vm>.pid contains a pid the
    // HostProbe reports alive. A synthetic pid + the injected FakeHostProbe
    // keeps the fixture host-independent (no real `sleep` process needed).
    File('${_vmDir.path}/$runningVm/$runningVm.pid')
        .writeAsStringSync('$runningPid');
    File('${_vmDir.path}/$runningVm/$runningVm.ports').writeAsStringSync(
      'ssh,2222\nspice,5930\n'
      '${vncServer == null ? '' : 'vnc,${vncServer.port},127.0.0.1\n'}',
    );
  }
  // A pid file whose pid the probe reports dead lands the row in 'stale'
  // (crashed/killed outside the app) — provided the backend registry does
  // not also list the VM, which would win over the pid fallback.
  for (final vm in deadPidVms ?? const <String>[]) {
    File('${_vmDir.path}/$vm/$vm.pid').writeAsStringSync('99999');
  }
  await t.pumpWidget(widget);
  // Fixed pump budget (not pumpAndSettle): the Manager's periodic 5s
  // refresh timer would keep scheduling frames and stall the settle.
  // ~2.5s is enough for the prefs -> _getVms -> setState chain, since
  // the VM directory scan is synchronous (listSync).
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
  if (interact != null) {
    await interact(t);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }
  // Transient snackbars (first-run hint, batch results) live ~4s — past
  // the pump budget — and would poison the pixel comparison. Clear any
  // pending one so every capture is a stable, snackbar-free frame.
  // `keepSnackBar` opts out for captures whose surface IS a snackbar.
  if (!keepSnackBar && find.byType(ScaffoldMessenger).evaluate().isNotEmpty) {
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .clearSnackBars();
    // The dismiss animation must fully settle — a half-hidden bar still
    // diffs against the golden.
    for (
      var i = 0;
      i < 15 && find.byType(SnackBar).evaluate().isNotEmpty;
      i++
    ) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }
  // FakeAsync pumps never let real image decoders (Image.asset in Logo)
  // finish — precache the asset on a real-async window so the logo renders
  // deterministically instead of flaking between captures (VISTA-027).
  await t.runAsync(() async {
    await precacheImage(
      const AssetImage('assets/images/logo_pink.png'),
      t.element(find.byType(MaterialApp)),
    );
    // Same trick for the OS SVG icons: flutter_svg caches decoded
    // PictureInfo by cacheKey, so warming the cache here lets the
    // FakeAsync-time paint hit synchronously instead of falling back.
    for (final path in _osIcons.values) {
      final loader = SvgAssetLoader(path, assetBundle: rootBundle);
      await svg.cache.putIfAbsent(
        loader.cacheKey(null),
        () => loader.loadBytes(null),
      );
    }
  });
  await t.pump();
  // matchesGoldenFile rasterizes the whole window via captureImage; run with
  // --update-goldens so the PNG is written next to this file under out/.
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('out/$name.png'),
  );
}

const windowSize = Size(1200, 800);

/// Synthetic pid the FakeHostProbe reports as alive for "running VM"
/// captures — keeps the fixture free of real process dependencies.
const runningPid = 42424;

/// Seeded clipboard contents — read by the `Clipboard.getData` mock in
/// setUpAll (console paste-confirm captures).
String? _testClipboardText;

/// The bundled capability manifest parsed once for captures that opt
/// into REL-003 skew rows — read from the asset file directly because
/// rootBundle never resolves inside the FakeAsync capture zone.
CapabilityManifest? _captureCapabilityManifest;
CapabilityManifest get _realCaptureCapabilityManifest =>
    _captureCapabilityManifest ??= CapabilityManifest.parse(
      File('assets/capabilities/capability_manifest.json').readAsStringSync(),
    );

void main() {
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => null,
        );
    _originalCwd = Directory.current;
    // In-memory clipboard — `_pasteClipboard` reads Clipboard.getData
    // through the platform channel; captures seed _testClipboardText.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            final text = _testClipboardText;
            return text == null ? null : {'text': text};
          }
          return null;
        });
    await _loadAllFonts();
    await TestLocalizationsDelegate.preload();
    // Real bundled icon paths; the SVG bytes are precached per-capture in
    // a real-async window so FakeAsync pumps paint the vector, not the
    // generic fallback (same race the logo precache solves, VISTA-027).
    _osIcons = await loadOsIcons();
    // The snapshot tag hint embeds today's date — pin it or the
    // golden drifts daily (same class of fix as the 'Last run'
    // instant below).
    VmSnapshotsView.todayOverride = () => DateTime(2026, 11, 3);
    // A real .ova (tar with an .ovf member) for the appliance-import
    // capture — readOvaDescriptor extracts it with the real `tar`.
    if (_assetDir.existsSync()) _assetDir.deleteSync(recursive: true);
    _assetDir.createSync(recursive: true);
    File('${_assetDir.path}/appliance.ovf').writeAsStringSync(
      '<?xml version="1.0"?>\n'
      '<Envelope xmlns="http://schemas.dmtf.org/ovf/envelope/1" '
      'xmlns:ovf="http://schemas.dmtf.org/ovf/envelope/1">\n'
      '<VirtualSystem ovf:id="appliance-demo">\n'
      '<Name>appliance-demo</Name>\n'
      '<VirtualHardwareSection>\n'
      '<Item><ResourceType>3</ResourceType><VirtualQuantity>2</VirtualQuantity></Item>\n'
      '<Item><ResourceType>4</ResourceType><VirtualQuantity>1024</VirtualQuantity></Item>\n'
      '</VirtualHardwareSection>\n'
      '</VirtualSystem>\n'
      '</Envelope>\n',
    );
    await Process.run('tar', [
      '-cf',
      '${_assetDir.path}/appliance.ova',
      '-C',
      _assetDir.path,
      'appliance.ovf',
    ]);
    // The import-pool captures register this as a second pool — the
    // pools provider drops dirs that don't exist on disk.
    _extraPoolDir.createSync(recursive: true);
  });

  tearDownAll(() {
    VmSnapshotsView.todayOverride = null;
  });

  setUp(_resetVmDir);

  // 172_network_destroy creates a real qenet so the managed-networks
  // dialog has a row — always destroy it so reruns and the 58/137
  // goldens see a clean `quickemu-net ls`.
  tearDown(() {
    Process.runSync('quickemu-net', ['destroy', 'qgcapnet']);
  });

  final pages = <String, Widget>{
    '02_machines_manager': const Manager(),
    '01_dashboard': const DashboardPage(),
    '03_create': const CreatePage(),
    '04_diagnostics': const DiagnosticsPage(),
    '05_os_selection': const OperatingSystemSelection(),
    '06_version_selection': VersionSelection(operatingSystem: _captureOs),
    '07_automation': const AutomationPage(),
    '10_settings': const SettingsPage(),
    '11_activity': const ActivityPage(),
    // The VM details page itself — its eight-tab TabBar is the
    // deepest nav surface in the app and had no captures at all.
    '27_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    // Pushed routes off the main flow: the guided wizard, the
    // edition/media picker, the embedded console page and the
    // backend-missing error page.
    '35_create_wizard': const CreateWizardPage(),
    '36_option_selection': OptionSelection(_captureOs.versions.first),
    '37_vm_console': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '38_debget_not_found': const DebgetNotFoundPage(),
    // Unfiltered SelectionEmptyState — the source list itself is
    // empty, so there is no filter to clear.
    '353_version_empty': VersionSelection(
      operatingSystem: OperatingSystem('EmptyOS', 'empty-os'),
    ),
  };

  /// Pages that need state seeded before the frame — same `interact`
  /// hook the dialog captures use, minus the menu navigation.
  final pageActions = <String, Future<void> Function(WidgetTester t)>{
    // A completed automation run in the history makes the "Last run"
    // card visible instead of the page's former dead space (VISTA-035).
    '07_automation': (t) async {
      final container = ProviderScope.containerOf(
        t.element(find.byType(AutomationPage)),
      );
      final op = container
          .read(activityProvider.notifier)
          .start(OperationKind.automation, 'ubuntu-24.04');
      container
          .read(activityProvider.notifier)
          .update(
            op,
            const OperationState.succeeded(null),
            // Fixed instant — the 'Last run' card renders the wall
            // clock otherwise and the golden drifts every run.
            at: DateTime(2026, 11, 3, 9, 15),
          );
      await t.pump();
    },
  };

  /// Opens the first OS row's 'Catalogue metadata' dialog and pins the
  /// content scroll to [offset] — the dense tag-label fixture's
  /// category sections span ~2400px, so coverage needs stepped jumps
  /// (each capture is one deterministic frame).
  Future<void> Function(WidgetTester t) catalogMetadataAt(double offset) =>
      (t) async {
        await t.tap(find.byTooltip('Details').first);
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        await t.tap(find.text('Catalogue metadata'));
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        if (offset > 0) {
          final scroll = find
              .descendant(
                of: find.byType(AlertDialog),
                matching: find.byType(Scrollable),
              )
              .first;
          t.state<ScrollableState>(scroll).position.jumpTo(offset);
          await t.pump();
        }
      };

  /// Taps a VmPage TabBar entry, scoped to the TabBar so same-named
  /// rows or menu items elsewhere in the details page can't shadow it.
  /// Fixed pumps follow the tab animation — matching the interact
  /// budget the harness already applies.
  Future<void> Function(WidgetTester t) vmTab(String label) => (t) async {
    final tab = find
        .descendant(of: find.byType(TabBar), matching: find.text(label))
        .last;
    await t.tap(tab);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  };

  /// Diagnostics → VFIO card: the report ListView inflates lazily, so
  /// drag until 'Scan passthrough devices' is built, centre its
  /// ListTile and tap — shared by the scan-state captures (426/431
  /// inline the same dance; 753/754 use this helper).
  Future<void> diagVfioScan(WidgetTester t) async {
    final scrollable = find.byType(Scrollable).first;
    final base = find.text('Scan passthrough devices');
    for (var i = 0; i < 30 && base.evaluate().isEmpty; i++) {
      await t.drag(scrollable, const Offset(0, -300));
      await t.pump(const Duration(milliseconds: 100));
    }
    final tile = find
        .ancestor(of: base.last, matching: find.byType(ListTile))
        .last;
    await t.ensureVisible(tile);
    await t.pump();
    await t.tap(tile);
  }

  /// Opens the VM row popup, scrolls the item into view (the menu is taller
  /// than the viewport) and taps it. The resulting dialog reads the .conf
  /// with real file IO, so a real event-loop window follows the tap.
  Future<void> Function(WidgetTester t) menuItem(String label) => (t) async {
    await t.tap(find.byIcon(Icons.more_vert).first);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    // The VmActionsMenu renders rows as MenuItemButton inside a
    // MenuAnchor — and the details pane repeats labels such as
    // 'Snapshots' and 'Display viewer' in non-interactive rows, so the
    // finder must be scoped to the menu's own buttons.
    var menuItems = find.descendant(
      of: find.byType(MenuItemButton),
      matching: find.text(label),
    );
    // Rarely-used entries live one level down in cascading
    // SubmenuButtons — open each until the target appears.
    for (final sub in find.byType(SubmenuButton).evaluate().toList()) {
      if (menuItems.evaluate().isNotEmpty) break;
      await t.tap(find.byWidget(sub.widget));
      await t.pumpAndSettle();
      menuItems = find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.text(label),
      );
    }
    final item = menuItems.last;
    // Rows near the menu's clip edge count as laid-out but their centre
    // is not hittable — centre the target inside its own panel's
    // viewport (root menu or the open submenu). Short menus (e.g. a
    // running VM's reduced actions) fit without a Scrollable at all.
    final scrollable = find.ancestor(
      of: item,
      matching: find.byType(Scrollable),
    );
    if (scrollable.evaluate().isNotEmpty) {
      final state = t.state<ScrollableState>(scrollable.first);
      final itemRect = t.getRect(item);
      final scrollRect = t.getRect(scrollable.first);
      state.position.jumpTo(
        state.position.pixels + itemRect.center.dy - scrollRect.center.dy,
      );
      await t.pumpAndSettle();
    }
    await t.tap(item);
    // The popup closes via a Future chain (onSelected -> _editVmConfValues
    // -> File.readAsLines, whose open/read/close steps each need a real
    // event-loop turn followed by a fake-microtask flush).
    for (
      var i = 0;
      i < 12 && find.byType(AlertDialog).evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await t.pump();
      await t.pump();
    }
  };

  /// Settings tiles below the fold aren't laid out yet — jump the list
  /// to the bottom first so the About section builds its children.
  Future<void> Function(WidgetTester t) settingsItem(String label) =>
      (t) async {
        // The page has two Scrollables (the ListView and the search
        // TextField inside it); the list's is the ancestor → .first.
        final scrollable = find.byType(Scrollable).first;
        t
            .state<ScrollableState>(scrollable)
            .position
            .jumpTo(
              t.state<ScrollableState>(scrollable).position.maxScrollExtent,
            );
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        await t.tap(find.text(label).last);
      };

  /// Like [settingsItem] but for tiles anywhere in the list: the
  /// settings ListView builds lazily and `scrollUntilVisible` only
  /// matches already-built elements, so the list is dragged until the
  /// tile exists before it is centred and tapped.
  Future<void> Function(WidgetTester t) settingsTile(String label) =>
      (t) async {
        final scrollable = find.byType(Scrollable).first;
        final base = find.text(label);
        // `.last` throws on an empty match — probe the unwrapped finder
        // and only narrow once the tile has been built by a drag.
        for (var i = 0; i < 30 && base.evaluate().isEmpty; i++) {
          await t.drag(scrollable, const Offset(0, -300));
          await t.pump(const Duration(milliseconds: 100));
        }
        final item = base.last;
        await t.scrollUntilVisible(item, -300, scrollable: scrollable);
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        await t.tap(item);
      };

  /// Same lazy-scroll discovery as [settingsTile], but taps the trailing
  /// control labelled [subLabel] inside the tile — for tiles whose
  /// affordance is a DropdownButton/TextButton rather than the tile
  /// itself (tapping the title does nothing there).
  Future<void> Function(WidgetTester t) settingsTap(
    String tileLabel,
    String subLabel,
  ) => (t) async {
    final scrollable = find.byType(Scrollable).first;
    final base = find.text(tileLabel);
    for (var i = 0; i < 30 && base.evaluate().isEmpty; i++) {
      await t.drag(scrollable, const Offset(0, -300));
      await t.pump(const Duration(milliseconds: 100));
    }
    final tile = find
        .ancestor(of: base.last, matching: find.byType(ListTile))
        .last;
    await t.scrollUntilVisible(tile, -150, scrollable: scrollable);
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    await t.tap(find.descendant(of: tile, matching: find.text(subLabel)).last);
  };

  /// Opens the import-image name dialog (940/1020/1021) and types [text]
  /// — the shared seed is the staged .img plus the extra pool so the
  /// post-confirm path resolves identically.
  Future<void> Function(WidgetTester t) importVmNameDialog(String text) =>
      (t) async {
        final ctx = t.element(find.byType(CreatePage));
        final ref = (t.state(find.byType(CreatePage)) as ConsumerState).ref;
        File('${_vmDir.path}/import-me.img')
            .writeAsBytesSync(List.filled(512, 0));
        unawaited(importImageFile(ctx, ref, '${_vmDir.path}/import-me.img'));
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        await t.enterText(find.byType(TextField).last, text);
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      };

  /// Opens the VmPage actions overflow (a PopupMenuButton, not the
  /// Manager's MenuAnchor), scrolls the item into view inside the popup
  /// and taps it. Disabled entries (inactive lifecycle gates) are skipped
  /// by the caller via runningVm fixtures.
  Future<void> Function(WidgetTester t) vmPageMenu(String label) => (t) async {
    await t.tap(find.byIcon(Icons.more_vert).last);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final item = find
        .descendant(
          of: find.byType(PopupMenuItem<String>),
          matching: find.text(label),
        )
        .last;
    final scrollable = find
        .ancestor(of: item, matching: find.byType(Scrollable))
        .first;
    final state = t.state<ScrollableState>(scrollable);
    state.position.jumpTo(
      state.position.pixels +
          t.getRect(item).center.dy -
          t.getRect(scrollable).center.dy,
    );
    await t.pumpAndSettle();
    await t.tap(item);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  };

  /// VmPage 'Advanced' menu item → 'Confirm machine action' →
  /// Continue → runVmJson(<flag>) → ProcessOutputDialog. Every
  /// advanced action shares the same confirm dialog (81 goldens it
  /// for 'Create backup'), so captures target the per-command output
  /// body seeded via interactionJsonResponses instead.
  Future<void> Function(WidgetTester t) vmPageAdvancedOutput(String label) =>
      (t) async {
        await vmPageMenu(label)(t);
        await t.tap(find.text('Continue'));
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      };

  /// Shared catalogue pick used by the create wizard and the automation
  /// form: 'Operating system' pushes OperatingSystemSelection (fullscreen
  /// route), the Ubuntu row pops with the selection, then 'Version' does
  /// the same against VersionSelection. Single-option versions fast-path
  /// straight back with (version, option).
  /// ListTile whose *title* Text is exactly [label] — sibling OS cards
  /// carry the family name as subtitle tag chips (Kubuntu/Xubuntu/
  /// Ubuntu MATE all chip 'Ubuntu'), so a bare find.text hits the wrong
  /// element. The row's own title is unique.
  Finder tileTitled(String label) => find.byWidgetPredicate(
    (w) => w is ListTile && w.title is Text && (w.title! as Text).data == label,
  );

  /// The pick control differs by host: the automation form uses
  /// FilledButton labels, the create wizard uses ListTile rows, and the
  /// create page uses DownloaderPageButton — whose *rendered* label is
  /// uppercased, so match the widget's `label` field instead of text.
  Future<void> tapPick(WidgetTester t, String label) async {
    final btn = find.widgetWithText(FilledButton, label);
    final dl = find.byWidgetPredicate(
      (w) => w is DownloaderPageButton && w.label == label,
    );
    final target = btn.evaluate().isNotEmpty
        ? btn.first
        : dl.evaluate().isNotEmpty
        ? dl.first
        : tileTitled(label).first;
    await t.tap(target);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> Function(WidgetTester t) pickOsVersion() => (t) async {
    await tapPick(t, 'Operating system');
    await t.tap(tileTitled('Ubuntu'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    await tapPick(t, 'Version');
    await t.tap(find.widgetWithText(ListTile, '24.04'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  };

  /// After a successful pick the auto-preview chain runs ~7 sequential
  /// real-IO stages (work-dir provider, profile write, secret-env
  /// probes) that only advance on real event-loop windows — ui.busy
  /// gates every editor button until it drains.
  Future<void> drainBusy(WidgetTester t) async {
    for (var i = 0; i < 15; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await t.pump(const Duration(milliseconds: 200));
      final busy = ProviderScope.containerOf(
        t.element(find.byType(AutomationPage)),
      ).read(automationControllerProvider).busy;
      if (!busy) return;
    }
  }

  /// Opens the 'Custom post-install check' dialog and switches the
  /// Type dropdown to [type] — the 24-entry menu is taller than the
  /// viewport, so off-screen items are dragged/scrollUntilVisible'd
  /// into the inflated set before tapping (same pattern as 293).
  Future<void> openCheckDialog(WidgetTester t, String type) async {
    await pickOsVersion()(t);
    await t.tap(find.text('Add custom check'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    if (type == 'command') return;
    await t.tap(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(DropdownButton<String>),
          )
          .first,
    );
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    for (
      var i = 0;
      i < 12 &&
          find
              .widgetWithText(DropdownMenuItem<String>, type)
              .evaluate()
              .isEmpty;
      i++
    ) {
      await t.drag(find.byType(Scrollable).last, const Offset(0, -200));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.scrollUntilVisible(
      find.widgetWithText(DropdownMenuItem<String>, type),
      -150,
      scrollable: find.byType(Scrollable).last,
    );
    // Let the menu's scroll animation settle — tapping mid-flight can
    // land on the barrier and dismiss the menu without selecting.
    // (warnIfMissed stays off: the item's centre sits at the menu's
    // clip edge so hit-test warns even though the tap selects fine.)
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(
      find.widgetWithText(DropdownMenuItem<String>, type),
      warnIfMissed: false,
    );
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  /// Seeds the shared activity log with finished entries so panes that
  /// render history (Activity page, VmPage Logs tab) show real rows —
  /// the same trick the automation pageAction uses, pinned instants
  /// included so the goldens don't drift.
  void seedActivity(WidgetTester t, Type pageType) {
    final notifier = ProviderScope.containerOf(t.element(find.byType(pageType)))
        .read(activityProvider.notifier);
    notifier.update(
      notifier.start(
        OperationKind.download,
        'ubuntu-24.04',
        at: DateTime(2026, 11, 3, 9, 10),
      ),
      const OperationState.succeeded(null),
      at: DateTime(2026, 11, 3, 9, 15),
    );
    notifier.update(
      notifier.start(
        OperationKind.snapshot,
        'ubuntu-24.04',
        at: DateTime(2026, 11, 3, 9, 18),
      ),
      const OperationState.failed(
        code: 'qmp',
        message: 'guest agent did not respond',
      ),
      at: DateTime(2026, 11, 3, 9, 20),
    );
    notifier.start(
      OperationKind.clone,
      'debian-12',
      at: DateTime(2026, 11, 3, 9, 25),
    );
  }

  /// Seeds a running clone op with streamed output — the live-op card
  /// becomes tappable and opens the output dialog (734/736/738).
  void seedRunningOpOutput(WidgetTester t, Type pageType) {
    final notifier = ProviderScope.containerOf(t.element(find.byType(pageType)))
        .read(activityProvider.notifier);
    final op = notifier.start(
      OperationKind.clone,
      'debian-12',
      at: DateTime(2026, 11, 3, 9, 25),
    );
    notifier.update(
      op,
      const OperationState.running(progress: 0.62),
      output:
          'Resolving source snapshot...\n'
          'Creating clone disk.debian-12: 34% done\n'
          'Updating VM configuration...\n',
    );
  }

  /// Writes 12 extra .conf files into the fixture pool so the Manager
  /// library scans a realistic 15-VM set — the default 3 rows never
  /// scroll and hide the list's scrolled/dense regimes. Must run in
  /// interactionEarlySetup (before the first frame's directory scan).
  void seedManyVms() {
    for (final (name, os) in [
      ('alpine-vm', 'alpine'),
      ('arch-test', 'arch'),
      ('debian-web', 'debian'),
      ('fedora-work', 'fedora'),
      ('freebsd-pf', 'freebsd'),
      ('linuxmint', 'linuxmint'),
      ('nixos', 'nixos'),
      ('opensuse-tw', 'opensuse'),
      ('pop-os', 'pop'),
      ('ubuntu-server', 'ubuntu'),
      ('win-dev', 'windows'),
      ('zorin', 'zorin'),
    ]) {
      File('${_vmDir.path}/$name.conf').writeAsStringSync(
        'guest_os="${os == 'windows' ? 'windows' : 'linux'}"\n'
        'disk_img="$name/disk.qcow2"\n'
        'ram="4G"\n'
        'cpu_cores="2"\n'
        'disk_size="32G"\n'
        'boot="efi"\n'
        'display="spice"\n',
      );
      Directory('${_vmDir.path}/$name').createSync();
      File('${_vmDir.path}/$name/disk.qcow2')
          .writeAsBytesSync(List.filled(128, 0));
    }
  }

  /// 675 — a conf name far wider than the row-title budget: the
  /// Flexible+ellipsis contract must hold in both the row and the
  /// details pane instead of overflowing the layout.
  void seedLongNameVm() {
    const name = 'very-long-vm-name-that-exceeds-the-manager-row-title';
    File('${_vmDir.path}/$name.conf').writeAsStringSync(
      'guest_os="linux"\n'
      'disk_img="$name/disk.qcow2"\n'
      'ram="4G"\n'
      'cpu_cores="2"\n'
      'disk_size="32G"\n'
      'boot="efi"\n'
      'display="spice"\n',
    );
    Directory('${_vmDir.path}/$name').createSync();
    File('${_vmDir.path}/$name/disk.qcow2')
        .writeAsBytesSync(List.filled(128, 0));
  }

  /// 'Verify image' reads the conf's iso= key and the fixture conf
  /// carries none; menuItem targets the alphabetically first row
  /// (debian-12), so the key lands on that conf — the earlySetup
  /// tuple loop only writes ubuntu-24.04.conf.
  void seedDebianVerifyIso() {
    File(
      '${_vmDir.path}/debian-12.conf',
    ).writeAsStringSync('iso="/isos/debian-12.iso"\n', mode: FileMode.append);
  }

  /// Manager row menu → Advanced ▸ 'Edit configuration' → the raw .conf
  /// editor dialog. Shared by the editor's own captures below; the
  /// dialog's loadRaw does real file IO, hence the runAsync window.
  Future<void> openConfigEditor(WidgetTester t) async {
    await t.tap(find.byIcon(Icons.more_vert).first);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    await t.tap(find.widgetWithText(SubmenuButton, 'Advanced'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit configuration').last);
    // The editor gates LinedTextField on its async conf load — drain
    // real IO until the editable field renders.
    for (
      var i = 0;
      i < 8 && find.byType(LinedTextField).evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// 445/943-946 shared flow: 'Shared folder' editor → local edit on
  /// public_dir + an external write to the same key → Save opens the
  /// 3-way conflict dialog ('Configuration changed outside
  /// Quickgui'). The conflict path re-reads the .conf with real async
  /// IO — FakeAsync pumps alone never resolve it, so alternate
  /// runAsync turns (same trick menuItem's wait loop uses).
  Future<void> openSharedFolderConflict(WidgetTester t) async {
    await menuItem('Shared folder')(t);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
    await t.enterText(
      find.byType(TextFormField).first,
      '/home/tester/local-share',
    );
    final conf = File(p.join(_vmDir.path, 'debian-12.conf'));
    conf.writeAsStringSync(
      'public_dir="/home/tester/disk-share"\n',
      mode: FileMode.append,
    );
    await t.tap(find.text('Save').last);
    for (
      var i = 0;
      i < 12 &&
          find
              .text('Configuration changed outside Quickgui')
              .evaluate()
              .isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await t.pump();
      await t.pump();
    }
  }

  /// The 178/218 shared flow: seeded retryable failure → Retry →
  /// 'More' → AppFailureView dialog open.
  Future<void> openFailureDialog(WidgetTester t) async {
    final notifier = ProviderScope.containerOf(
      t.element(find.byType(ActivityPage)),
    ).read(activityProvider.notifier);
    notifier.update(
      notifier.start(
        OperationKind.delete,
        'debian-12',
        retrySpec: const RetrySpec(
          command: 'delete-plan',
          arguments: ['--vm', 'debian-12.conf', '--delete-plan'],
        ),
        at: DateTime(2026, 11, 3, 9, 50),
      ),
      const OperationState.failed(
        code: 'E_IO',
        message: 'backend refused',
        retryable: true,
      ),
      at: DateTime(2026, 11, 3, 9, 55),
    );
    await t.pump();
    // The seeded failure is retryable; the attempt-2 entry the
    // dispatch creates is not — 'Retryable only' keeps the tappable
    // tile while hiding the DateTime.now()-stamped drift row.
    await t.tap(find.text('Retryable only'));
    await t.pump();
    // The retry dispatch throws the seeded AppFailure → failure
    // snackbar → 'More' opens the AppFailureView detail dialog.
    await t.tap(find.byTooltip('Retry'));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 200));
      if (find.text('More').evaluate().isNotEmpty) break;
    }
    // Let the failure snackbar's entrance settle before tapping 'More'
    // — a mid-animation tap misses the translated hit region.
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    await t.tap(find.text('More'));
    await t.pump();
  }

  /// diagnosticsProvider builds the report over the fake backend on the
  /// real event loop — the app-bar actions stay disabled until
  /// `report.value` lands, so poll the provider's AsyncValue directly.
  Future<void> drainDiagnostics(WidgetTester t) async {
    final container = ProviderScope.containerOf(
      t.element(find.byType(DiagnosticsPage)),
    );
    for (
      var i = 0;
      i < 60 && !container.read(diagnosticsProvider).hasValue;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Interactions run after the page settles; each produces one capture of
  /// the resulting menu/dialog, so the whole VM-actions surface is covered.
  /// VmSettingsPage body scroller — the section rail and body are
  /// separate Scrollables and `scrollUntilVisible` picks the wrong
  /// one / drags the wrong way, so coordinate drags (which always
  /// land on the body list) repeat until [text] is built. ListView
  /// children materialise lazily, so the finder only matches once
  /// the card scrolls into the cache extent.
  Future<void> scrollSettingsBodyTo(WidgetTester t, Finder target) async {
    for (var i = 0; i < 14 && target.evaluate().isEmpty; i++) {
      await t.dragFrom(const Offset(600, 400), const Offset(0, -700));
      await t.pump(const Duration(milliseconds: 100));
    }
    // A target that never materialises means the seed/scroll missed —
    // fail loudly instead of goldening whatever happened to be on
    // screen (the 477-style false positive).
    if (target.evaluate().isEmpty) {
      fail('scrollSettingsBodyTo: target never entered the tree');
    }
    await t.ensureVisible(target.first);
    await t.pump(const Duration(milliseconds: 400));
  }

  /// Scrolls DiagnosticsPage to the seeded plugin row and taps its
  /// 'Run' — 891/892 share it (553 only scrolls to the row). The row's
  /// button sits at the list's tail edge, so ensureVisible before the
  /// tap keeps the hit-test inside the viewport.
  Future<void> openPluginRunDialog(WidgetTester t) async {
    final scrollable = find.byType(Scrollable).first;
    final pluginText = find.text('quickemu-plugin-screenoff');
    for (var i = 0; i < 30 && pluginText.evaluate().isEmpty; i++) {
      await t.drag(scrollable, const Offset(0, -300));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.scrollUntilVisible(pluginText, -300, scrollable: scrollable);
    final tile = find.ancestor(of: pluginText, matching: find.byType(ListTile));
    final run = find.descendant(
      of: tile,
      matching: find.widgetWithText(TextButton, 'Run'),
    );
    await t.ensureVisible(run);
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(run);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  final interactions = <String, Future<void> Function(WidgetTester t)>{
    '07_vm_menu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
    },
    '08_vm_config_dialog': (t) async {
      await openConfigEditor(t);
    },
    '09_vm_delete_confirm': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // 'Delete' is the last item — below the popup's viewport, so scroll
      // the menu before tapping. `.last` picks the menu item (overlay,
      // built later) over the details pane's own Delete button.
      final item = find.text('Delete').last;
      await t.scrollUntilVisible(
        item,
        -250,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(item);
    },
    // 975 — same ⋯ → Delete flow as 09, but the backend answers a
    // real delete-plan payload whose files span all four _planKind
    // buckets (conf/disk/fw/other) → every _planKindLabel header
    // renders. 09/584 only exercise conf+disk via the listSync
    // fallback.
    '975_vm_delete_plan_kinds': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final item = find.text('Delete').last;
      await t.scrollUntilVisible(
        item,
        -250,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(item);
      // _deletePlan awaits runVmJson (real async in the fake) — give
      // the dialog a settle window before the frame is grabbed.
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Conf-value dialogs read the .conf with real file IO before showing,
    // so they need a real event-loop window after the tap.
    '12_vm_snapshots': menuItem('Snapshots'),
    '13_vm_resources': menuItem('Resources'),
    '14_vm_boot_network': menuItem('Boot & network'),
    '15_vm_devices': menuItem('Devices'),
    '16_check_updates': (t) async {
      await settingsItem('Check for updates')(t);
      // fetchLatestQuickguiRelease hits the network (real IO) — a real
      // window lets the reply (or the offline error path) resolve.
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    },
    '17_system_diagnostics': settingsItem('Quickemu report'),
    '18_vm_menu_running': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
    },
    '19_vm_stop_confirm': (t) async {
      await t.tap(find.byIcon(Icons.stop_circle).first);
    },
    '20_vm_process_output': menuItem('Check VM'),
    // RESIZE-03: grow past the fake host's 50 GiB free space so the
    // "free after resize" warning margin renders in the capture.
    '21_vm_resize': (t) async {
      await menuItem('Resize disk')(t);
      await t.enterText(find.byType(TextFormField).last, '90');
      await t.pump();
    },
    '22_vm_clone': menuItem('Clone'),
    '23_vm_settings_all': menuItem('All settings'),
    '24_vm_shared_folder': menuItem('Shared folder'),
    '25_vm_display_viewer': menuItem('Display viewer'),
    // 888/889 — same dialog with spicy actually installed: the helper
    // resolves 'Automatic' to a concrete viewer instead of the
    // 'No supported viewer' branch 25/66 show. 889 adds the
    // preferredViewer pref → the 'your preferred viewer' wording.
    '888_vm_menu_viewer_spicy': menuItem('Display viewer'),
    // preferredViewer lives in uiPreferencesProvider whose _load is
    // unawaited — force it to settle before the menu action reads it
    // (same race as 883's advancedConfig).
    '889_vm_menu_viewer_preferred': (t) async {
      final container = ProviderScope.containerOf(
        t.element(find.byType(Manager)),
      );
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
        if (container.read(uiPreferencesProvider).preferredViewer == 'spicy') {
          break;
        }
      }
      await menuItem('Display viewer')(t);
    },
    // MACH-03: one VM running (status glyph + pause/stop) while another
    // carries an in-flight clone (spinner + locked lifecycle actions).
    '26_vm_row_busy': (t) async {
      ProviderScope.containerOf(t.element(find.byType(Manager)))
          .read(activityProvider.notifier)
          .start(OperationKind.clone, 'ubuntu-24.04');
      await t.pump();
    },
    // The remaining seven VmPage tabs — Overview is the default and is
    // captured via `pages` ('27_vm_page'). Scoped to the TabBar so same-
    // named rows elsewhere in the page can't shadow the real tab.
    '28_vm_page_console': vmTab('Console'),
    '29_vm_page_hardware': vmTab('Hardware'),
    '30_vm_page_disks': vmTab('Disks'),
    '31_vm_page_network': vmTab('Network'),
    '32_vm_page_snapshots': vmTab('Snapshots'),
    '33_vm_page_operations': vmTab('Operations'),
    '34_vm_page_logs': vmTab('Logs'),
    // VmPage panes in the running state — the Console tab enables its
    // connect controls and Snapshots offers "Include memory", which the
    // stopped captures above never show.
    '35_vm_page_console_running': vmTab('Console'),
    '36_vm_page_snapshots_running': vmTab('Snapshots'),
    // Console tab → 'Connect with SSH' opens the SSH dialog.
    '37_vm_ssh_connect': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Connect with SSH'));
    },
    // Logs tab seeded with finished operations — the empty-state capture
    // above never exercises HistoryEntryTile rows or the filter bar.
    '38_vm_page_logs_entries': (t) async {
      seedActivity(t, VmPage);
      await vmTab('Logs')(t);
    },
    // Remaining VM-menu surfaces: every item that opens its own dialog
    // gets a capture (actions that only run commands are covered by
    // '20_vm_process_output').
    '39_vm_menu_notes': menuItem('Notes'),
    '40_vm_menu_backups': menuItem('Backups'),
    // Populated twin — archive rows with Verify/Restore actions.
    '377_backups_populated': menuItem('Backups'),
    // Same dialog with its inline failure branch: Verify → backend
    // throws → 'Error: …' line above the (still populated) rows.
    '417_backup_verify_error': (t) async {
      await menuItem('Backups')(t);
      // _load() is async — the rows (and their Verify buttons) only
      // land after listBackups resolves.
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Verify').first);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '41_vm_menu_security': menuItem('Security (Secure Boot · TPM)'),
    '42_vm_menu_scheduled': menuItem('Scheduled commands…'),
    // Populated twin of 42 — entries list: enabled switch + 'Every
    // {0} min' subtitle + per-row remove.
    '373_scheduled_populated': (t) async {
      await menuItem('Scheduled commands…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    },
    // Fully-hardened twin of 41 — Secure Boot on + UEFI, TPM with the
    // host swtpm present, LUKS key sidecar, TLS certs + TCP access →
    // every tile green and the Win11 readiness satisfied.
    '379_security_hardened': (t) async {
      File(p.join(_vmDir.path, 'debian-12.conf')).writeAsStringSync(
        'secureboot="on"\n'
        'tpm="on"\n'
        'disk_encrypt="luks"\n'
        'spice_tls="on"\n'
        'access="remote"\n'
        'spice_port="5930"\n',
        mode: FileMode.append,
      );
      File(p.join(_vmDir.path, 'debian-12', 'disk.qcow2.key'))
          .writeAsBytesSync(const [1]);
      Directory(p.join(_vmDir.path, 'tls')).createSync();
      File(p.join(_vmDir.path, 'tls', 'server-cert.pem'))
          .writeAsBytesSync(const [1]);
      await menuItem('Security (Secure Boot · TPM)')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Warnings filter — debian-12 is stale (process exited
    // unexpectedly) so the chip narrows the list to it alone.
    '378_manager_stale_filter': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Warnings'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'New' tag on the freshly-installed row — the pref carries the
    // name once, _setNewVmName clears it on first paint.
    '376_manager_new_tag': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Manager row twin of 288 — the events.jsonl journal surfaces as
    // a warning badge on the machine row itself (QG-023).
    '375_manager_journal_badge': (t) async {
      File('${_vmDir.path}/debian-12/debian-12.events.jsonl').writeAsStringSync(
        '{"seq":1,"event":"vm.crashed","vm":"debian-12"}\n'
        '{"seq":2,"event":"snapshot.failed","vm":"debian-12"}\n'
        '{"seq":3,"event":"vm.stale","vm":"debian-12"}\n',
      );
      addTearDown(
        () =>
            File('${_vmDir.path}/debian-12/debian-12.events.jsonl')
                .deleteSync(),
      );
      ProviderScope.containerOf(t.element(find.byType(Manager)))
          .refresh(vmRecentIssuesProvider('debian-12'));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '43_vm_menu_move_rename': menuItem('Move / Rename'),
    '44_vm_menu_guest_files': menuItem('Guest files…'),
    '45_vm_menu_offline_disk': menuItem('Browse disk (offline)…'),
    '46_vm_menu_preview_launch': menuItem('Preview launch command'),
    '47_vm_menu_guest_agent': menuItem('Guest agent…'),
    '48_vm_menu_pin_lock': menuItem('Lock with PIN'),
    '49_vm_menu_config_history': menuItem('Configuration history'),
    '50_vm_menu_clone_lab': menuItem('Clone lab…'),
    // Running-only menu entries — hidden or disabled on stopped rows.
    // 'Monitor console' is not a dialog — it launches a terminal emulator;
    // 'Serial console' is the dialog surface worth capturing.
    '54_vm_menu_serial_console': menuItem('Serial console'),
    '55_vm_menu_hotplug': menuItem('Hotplug devices'),
    // 910/911/912 — the Clone dialog's live validation branches:
    // invalidCharacters errorText, the 'already exists' clash error,
    // and the low-host-space DisabledReason (probe.free < 2 GiB
    // seeded disk usage).
    '910_clone_name_invalid': (t) async {
      await menuItem('Clone')(t);
      await t.enterText(
        find
            .descendant(
              of: find.byType(QDialog),
              matching: find.byType(TextField),
            )
            .first,
        'bad name!',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '911_clone_name_taken': (t) async {
      await menuItem('Clone')(t);
      await t.enterText(
        find
            .descendant(
              of: find.byType(QDialog),
              matching: find.byType(TextField),
            )
            .first,
        'debian-12',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '912_clone_low_space': (t) async {
      await menuItem('Clone')(t);
      await t.enterText(
        find
            .descendant(
              of: find.byType(QDialog),
              matching: find.byType(TextField),
            )
            .first,
        'clone-test',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 1022 — VmNameError.tooLong at the clone dialog (>64 chars →
    // 'The name is too long' via vmNameError; 910 owned
    // invalidCharacters, 22 owns the empty 'Enter a name' state).
    '1022_clone_name_toolong': (t) async {
      await menuItem('Clone')(t);
      await t.enterText(
        find
            .descendant(
              of: find.byType(QDialog),
              matching: find.byType(TextField),
            )
            .first,
        'a' * 65,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The Manager itself with a live row: SSH/SPICE port tiles, running
    // glyph and pause/stop controls — the stopped captures never show it.
    '56_manager_running': (t) async {},
    // Settings tiles — each opens a distinct dialog/pane. settingsTile
    // scrolls mid-list tiles into view before tapping.
    '57_settings_shortcuts': settingsTile('Keyboard shortcuts'),
    '58_settings_managed_networks': (t) async {
      // The dialog's _refresh() spawns `quickemu-net` via runHost —
      // Process.start leaves an internal Timer in whichever zone the
      // spawn ran in, so the whole tap+mount+spawn chain must finish
      // inside a real event-loop window or it stays fake-pending.
      await t.runAsync(() async {
        await settingsTile('Managed networks')(t);
        // Real-time frames: mount the dialog AND let _refresh's
        // spawn/exit chain complete in the real zone.
        for (var i = 0; i < 10; i++) {
          await t.pump();
        }
        await Future<void>.delayed(const Duration(seconds: 3));
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '59_settings_pools': settingsTile('Manage'),
    '60_settings_language': settingsTap('Language', 'English'),
    '61_settings_text_scale': settingsTap('Text scale', '100%'),
    '62_settings_default_memory': settingsTap('Default memory', 'Auto'),
    '63_settings_default_cores': settingsTap('Default CPU cores', 'Auto'),
    '64_settings_default_disk': settingsTap('Default disk size', 'Auto'),
    '65_settings_profile': settingsTile('Profile'),
    '66_settings_display_viewer': settingsTap(
      'Preferred display viewer',
      'Automatic',
    ),
    // The settings list is taller than one frame — capture the tail so
    // the lower sections (Remote API, notifications, About) are covered.
    '67_settings_bottom': (t) async {
      final scrollable = find.byType(Scrollable).first;
      t
          .state<ScrollableState>(scrollable)
          .position
          .jumpTo(
            t.state<ScrollableState>(scrollable).position.maxScrollExtent,
          );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Diagnostics appbar actions.
    '69_about_dialog': (t) async {
      await t.tap(find.text('About').last);
    },
    // OS-selection catalogue surfaces: per-row metadata popup and the
    // facet-filter dialog behind each category chip.
    '70_catalog_metadata': (t) async {
      await t.tap(find.byTooltip('Details').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Catalogue metadata'));
    },
    '71_catalog_filters': (t) async {
      await t.tap(find.text('Catalogue filters'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find
            .descendant(
              of: find.byType(ExpansionTile),
              matching: find.byType(OutlinedButton),
            )
            .first,
      );
    },
    // The catalogue list scrolled — shows rows/icons the top frame cuts.
    '72_os_list_scrolled': (t) async {
      await t.drag(find.byType(ListView).first, const Offset(0, -600));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Group' segmented → Era — the catalogue re-lays-out into
    // grouped sections instead of the flat list.
    '429_catalog_grouped': (t) async {
      await t.tap(find.text('Era'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Activity page with seeded history — the bare capture only shows
    // the empty state.
    '73_activity_entries': (t) async {
      seedActivity(t, ActivityPage);
      await t.pump();
    },
    // Status-icon variants — cancelled (⊘) and interrupted (?) sit
    // alongside the standard succeeded/failed rows.
    '374_activity_statuses': (t) async {
      seedActivity(t, ActivityPage);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.export,
          'windows-11',
          at: DateTime(2026, 11, 3, 9, 30),
        ),
        const OperationState.cancelled(),
        at: DateTime(2026, 11, 3, 9, 33),
      );
      notifier.update(
        notifier.start(
          OperationKind.start,
          'windows-11',
          at: DateTime(2026, 11, 3, 9, 40),
        ),
        const OperationState.interrupted(),
        at: DateTime(2026, 11, 3, 9, 41),
      );
      await t.pump();
    },
    // Automation form is taller than the window — capture its tail
    // (provision sections + TOML preview).
    '74_automation_bottom': (t) async {
      final scrollable = find.byType(Scrollable).first;
      t
          .state<ScrollableState>(scrollable)
          .position
          .jumpTo(
            t.state<ScrollableState>(scrollable).position.maxScrollExtent,
          );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Standalone VmSettingsPage scrolled to the tail — '23_vm_settings_all'
    // covers General/Resources only; the Devices/Sharing/Console/Advanced
    // sections live below the fold.
    '75_vm_settings_bottom': (t) async {
      // The page hosts several Scrollables (section rail + body) —
      // coordinate drags always land on the body list, whichever
      // Scrollable `find.byType` reports first.
      for (var i = 0; i < 12; i++) {
        await t.dragFrom(const Offset(600, 400), const Offset(0, -700));
        await t.pump(const Duration(milliseconds: 100));
      }
    },

    // --- VmPage actions overflow (PopupMenuButton ⋮) -----------------
    // Stopped VM: media/active-only entries are disabled — the menu
    // layout itself is the surface.
    '76_vm_page_menu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).last);
    },
    '77_vm_page_menu_running': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).last);
    },
    // Same overflow, scrolled to its tail — the popup is a
    // scrollable list (~28 grouped entries) so 77 only shows the
    // Power/Input/State&storage top; the Display/Configuration/
    // Maintenance groups and the disabled 'Move to trash' sit below.
    '782_vm_page_menu_bottom': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final item = find
          .descendant(
            of: find.byType(PopupMenuItem<String>),
            matching: find.text('Move to trash'),
          )
          .last;
      final scrollable = find
          .ancestor(of: item, matching: find.byType(Scrollable))
          .first;
      final state = t.state<ScrollableState>(scrollable);
      state.position.jumpTo(
        state.position.pixels +
            t.getRect(item).center.dy -
            t.getRect(scrollable).center.dy,
      );
      await t.pumpAndSettle();
    },
    '78_vm_page_send_keys': vmPageMenu('Send keys…'),
    '79_vm_page_type_text': vmPageMenu('Type text…'),
    '80_vm_page_snapshot_info': vmPageMenu('Snapshot info…'),
    // Every confirm:true op shares this dialog — 'Create backup' is the
    // cheapest deterministic trigger.
    '81_vm_page_confirm_backup': vmPageMenu('Create backup'),
    // Disks pane → 'Expand disk' opens the capacity input dialog.
    '82_vm_page_disks_expand': (t) async {
      await vmTab('Disks')(t);
      await t.tap(find.text('Expand disk'));
    },
    // Operations tab reads the backend op registry (listOperations /
    // readEvents), not the local activity log — backendSetup below seeds
    // the rows and the Events section the empty-state capture lacks.
    '83_vm_page_ops_entries': (t) async {
      await vmTab('Operations')(t);
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Operations tab with monitor-cmd allowed → the Monitor console;
    // send a command so the golden shows the transcript history box.
    '384_monitor_console': (t) async {
      await vmTab('Operations')(t);
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.enterText(find.byType(TextField).first, 'info status');
      await t.tap(find.byIcon(Icons.send));
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Backend-declared `catalog_tags` in the conf surface as read-only
    // chips on the Manager row — appended mid-interaction, so the
    // toolbar Refresh re-scans and repaints the details.
    '385_manager_catalog_tags': (t) async {
      File(p.join(_vmDir.path, 'debian-12.conf')).writeAsStringSync(
        'catalog_tags="desktop,debian,server"\n',
        mode: FileMode.append,
      );
      await t.tap(find.text('Refresh'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // `quickget-vm vom-probe` drops `.vom-probe.json` next to the VM
    // payload — the Manager row shows the compact verdict badge.
    '386_manager_probe_badge': (t) async {
      File(
        p.join(_vmDir.path, 'debian-12', '.vom-probe.json'),
      ).writeAsStringSync(
        '{"slug":"debian-12","verdict":"bios-only",'
        '"detail":"SeaBIOS splash, no bootloader","tested_at":"2026-11-01"}',
      );
      ProviderScope.containerOf(t.element(find.byType(Manager)))
          .refresh(vmProbeReportProvider(p.join(_vmDir.path, 'debian-12')));
      await t.pumpAndSettle();
    },
    // 'Shut down' on a running VM opens the stop dialog (graceful vs
    // force) — 19_ captures the same dialog from the Manager row icon.
    '84_vm_page_stop': (t) async {
      await t.tap(find.text('Shut down'));
    },
    // Console tab → 'Connect with SSH' on a running VM opens the real
    // SSH hand-off dialog ('37_vm_ssh_connect' shows the stopped hint).
    '85_vm_ssh_dialog': (t) async {
      await vmTab('Console')(t);
      // The ports map is read once at initState — if libraryPools had
      // not resolved yet, confPath was still the relative fallback and
      // the scan found nothing. 'Refresh ports' re-reads deterministically.
      await t.tap(find.text('Refresh ports'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Connect with SSH'));
    },

    // --- Raw .conf editor dialogs ----------------------------------
    '86_vm_confeditor_pending': (t) async {
      await openConfigEditor(t);
      // The real-async read completes first; the dialog widget itself
      // only mounts on the next fake-time frame — pump before finding.
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // LinedTextField is the editor — a bare TextField finder would
      // land in the Manager's search box behind the dialog instead.
      await t.enterText(
        find.descendant(
          of: find.byType(LinedTextField),
          matching: find.byType(EditableText),
        ),
        'guest_os="linux"\ndisk_img="ubuntu-24.04/disk.qcow2"\nram="8G"\n',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Preview changes'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '87_vm_confeditor_discard': (t) async {
      await openConfigEditor(t);
      // The editor field is LinedTextField — a bare TextField finder
      // lands in the Manager's search box behind the dialog.
      await t.enterText(
        find.descendant(
          of: find.byType(LinedTextField),
          matching: find.byType(EditableText),
        ),
        'ram="8G"\n',
      );
      await t.tap(find.text('Cancel'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Externally-modified conf on save → the conflict-resolution
    // dialog. The ⋯ menu opens debian-12's editor, so the disk write
    // must target its conf — ubuntu's would not conflict.
    '88_vm_confeditor_conflict': (t) async {
      await openConfigEditor(t);
      File('${_vmDir.path}/debian-12.conf').writeAsStringSync(
        'guest_os="linux"\ndisk_img="debian-12/disk.qcow2"\nram="1G"\n',
      );
      await t.enterText(
        find.descendant(
          of: find.byType(LinedTextField),
          matching: find.byType(EditableText),
        ),
        'ram="8G"\n',
      );
      await t.tap(find.text('Save'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // VmSettingsPage pop-guard: dirty field + simulated system back —
    // hosted as `home:` there is no leading BackButton to tap.
    '89_vm_settings_discard': (t) async {
      await t.enterText(find.byType(TextFormField).first, '8G');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // PopScope fires on a system-back route pop — pageBack() only
      // looks for nav-bar back buttons (none hosted bare).
      await t.binding.handlePopRoute();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },

    // --- Manager chrome --------------------------------------------
    '90_manager_view_card': (t) async {
      await t.tap(find.text('View').first);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '91_manager_view_grid': (t) async {
      await t.tap(find.text('View').first);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('View').first);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '92_manager_sort': (t) async {
      await t.tap(find.widgetWithText(TextButton, 'Sort: name'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Multi-select mode: checkbox rows + the batch toolbar.
    '93_manager_select': (t) async {
      await t.tap(find.text('Select').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('debian-12').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Selection toolbar → 'Check VM' opens the per-VM review dialog.
    '94_manager_batch_review': (t) async {
      await t.tap(find.text('Select').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Select all'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(OutlinedButton, 'Check VM').last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Tags toolbar action needs a selected row first.
    '95_manager_edit_tags': (t) async {
      await t.tap(find.text('debian-12').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('More'));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Edit tags'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '96_manager_collection': (t) async {
      await t.tap(find.byTooltip('More'));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('New collection'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '97_manager_trash': (t) async {
      await t.tap(find.byTooltip('More'));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Trash'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Trash dialog's whole-content error branch — listTrash threw.
    '418_trash_error': (t) async {
      await t.tap(find.byTooltip('More'));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Trash'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Hotplug's inline 'Error: …' — typed USB id + 'Attach USB' →
    // the backend throws; the dialog stays open with the red line.
    '419_hotplug_error': (t) async {
      await menuItem('Hotplug devices')(t);
      await t.enterText(
        find.widgetWithText(TextField, 'USB device (id or path)'),
        '1d6b:0003',
      );
      // The buttons enable on a controller-listener rebuild — pump
      // once so 'Attach USB' is not still disabled from the empty
      // initial build.
      await t.pump();
      await t.tap(find.text('Attach USB'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Move / Rename's inline 'Error: …' — renameVm threw.
    '420_move_error': (t) async {
      await menuItem('Move / Rename')(t);
      await t.enterText(
        find.widgetWithText(TextField, 'Rename to'),
        'debian-13',
      );
      // Same controller-listener rebuild as hotplug — pump so the
      // Rename button enables before the tap.
      await t.pump();
      await t.tap(find.text('Rename'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Guest files' exitCode!=0 branch — the agent answered but `ls`
    // failed, so the stderr text lands in the inline error line.
    '421_guest_files_ls_error': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Offline disk browser's inline error — virt-ls failed against
    // the partition, the red line replaces the listing.
    '422_offline_disk_error': (t) async {
      await menuItem('Browse disk (offline)…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Conf editor validation — Save with a malformed line paints the
    // '{0} line(s) do not match' error and highlights the row.
    '423_confeditor_bad_lines': (t) async {
      await openConfigEditor(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.descendant(
          of: find.byType(LinedTextField),
          matching: find.byType(EditableText),
        ),
        'guest_os="linux"\nbroken line\n',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Snapshots tab load failure — listSnapshots throws → centred
    // 'Error: …' instead of the snapshot list.
    '424_snapshots_load_error': vmTab('Snapshots'),
    '98_vm_menu_start_profile': menuItem('Start with profile'),
    // 'New VM from template' only exists once the VM is a template —
    // mark it first, then reopen the menu for the clone item.
    '99_vm_menu_template_clone': (t) async {
      await menuItem('Mark as template')(t);
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final item = find.text('New VM from template').last;
      await t.scrollUntilVisible(
        item,
        -250,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(item);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },

    // --- Settings (remaining tiles) --------------------------------
    '101_settings_remote_api': settingsTile('Remote API'),
    // 882 — same dialog with the persisted endpoint+token pre-filled
    // (101's fields are empty); the subtitle path is unchanged.
    '882_settings_remote_api_configured': (t) async {
      await settingsTile('Remote API')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 881 — 'Check for updates' tile scrolled into view WITHOUT the
    // tap: its subtitle carries the persisted last-check outcome
    // (null by default → no subtitle on every other settings shot).
    '881_settings_update_check_stored': (t) async {
      final scrollable = find.byType(Scrollable).first;
      final target = find.text('Check for updates');
      for (var i = 0; i < 30 && target.evaluate().isEmpty; i++) {
        await t.drag(scrollable, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.scrollUntilVisible(target.last, -300, scrollable: scrollable);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 886 — 'Default memory/CPU/disk' tiles scrolled into view WITHOUT
    // the tap: their subtitles carry the persisted vmDefault* values
    // ('Auto' on every other settings shot).
    '886_settings_vm_defaults': (t) async {
      final scrollable = find.byType(Scrollable).first;
      final target = find.text('Default memory');
      for (var i = 0; i < 30 && target.evaluate().isEmpty; i++) {
        await t.drag(scrollable, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.scrollUntilVisible(target.last, -300, scrollable: scrollable);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 962-966 — the 'Remote API' tile's probe-detail line, pinned per
    // capture via apiDiscovery: ApiServiceStatus colours it
    // (ready→green, unavailable→disabled, the rest→orange). Scrolled
    // into view WITHOUT the tap — 882 owns the edit dialog.
    for (final id in [
      '962_settings_api_ready',
      '963_settings_api_write_disabled',
      '964_settings_api_auth_required',
      '965_settings_api_incompatible',
      '966_settings_api_unavailable',
    ])
      id: (t) async {
        final scrollable = find.byType(Scrollable).first;
        final target = find.text('Remote API');
        for (var i = 0; i < 30 && target.evaluate().isEmpty; i++) {
          await t.drag(scrollable, const Offset(0, -300));
          await t.pump(const Duration(milliseconds: 100));
        }
        await t.scrollUntilVisible(target.last, -300, scrollable: scrollable);
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      },
    // 913/914/915 — the defaults tiles' validated edit dialogs with an
    // invalid value: SizeError ('Use a size like 4G or 4096M') on RAM
    // and disk, CpuCoresError ('Enter a whole number') on cores — the
    // showValidatedTextDialog errorText branch per field type.
    '913_settings_default_ram_invalid': (t) async {
      await settingsTap('Default memory', 'Auto')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .first,
        'abc',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '914_settings_default_cpu_invalid': (t) async {
      await settingsTap('Default CPU cores', 'Auto')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .first,
        'abc',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '915_settings_default_disk_invalid': (t) async {
      await settingsTap('Default disk size', 'Auto')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .first,
        'abc',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 883 — VmSettingsPage 'Hardware' tab with advancedConfig=true and
    // a conf carrying keys outside _fixedKeys → the 'Advanced (other
    // keys)' section materialises at the tail of the section list.
    '883_vm_settings_advanced_extras': (t) async {
      // VmSettingsPage.initState snapshots advancedConfig synchronously
      // — the provider's _load is unawaited, so force it to finish
      // before the Hardware tab builds the page.
      final container = ProviderScope.containerOf(
        t.element(find.byType(VmPage)),
      );
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
        if (container.read(uiPreferencesProvider).advancedConfig) break;
      }
      await vmTab('Hardware')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await scrollSettingsBodyTo(t, find.text('Advanced (other keys)'));
    },
    // 909 — _validateKey per-key errors: 'abc' fails every numeric/
    // size/port/mac validator on the visible sections → stacked
    // errorTexts + the '{N} invalid' badge. Fields are lazy-built,
    // so scroll to Resources first, then invalid-input each visible
    // TextField (free-text keys like extra_args accept 'abc' — no
    // error, no harm).
    '909_vm_settings_validation': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('CPU cores'));
      final fields = find.byType(TextField);
      final count = fields.evaluate().length;
      for (var i = 0; i < count && i < 12; i++) {
        await t.enterText(fields.at(i), 'abc');
        await t.pump(const Duration(milliseconds: 150));
      }
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 916/917/918 — RowListEditor validate error lines: invalid port
    // pair, duplicate host port, and invalid disk format — the shared
    // editor's single-error-line surface (icons.error_outline + text).
    '916_settings_port_invalid': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('Forwarded ports'));
      await t.tap(find.text('Add port forward'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.widgetWithText(TextFormField, 'Host port').first,
        '99999',
      );
      await t.enterText(
        find.widgetWithText(TextFormField, 'Guest port').first,
        '80',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '917_settings_port_duplicate': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('Forwarded ports'));
      for (var i = 0; i < 2; i++) {
        await t.tap(find.text('Add port forward'));
        await t.pump(const Duration(milliseconds: 200));
      }
      final hosts = find.widgetWithText(TextFormField, 'Host port');
      final guests = find.widgetWithText(TextFormField, 'Guest port');
      await t.enterText(hosts.first, '8080');
      await t.enterText(guests.first, '80');
      await t.enterText(hosts.last, '8080');
      await t.enterText(guests.last, '81');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '918_settings_disk_format_invalid': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('Additional disk images'));
      await t.tap(find.text('Add disk image'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.widgetWithText(TextFormField, 'Disk image path').first,
        '/tmp/data.raw',
      );
      await t.enterText(
        find.widgetWithText(TextFormField, 'Format').first,
        'rar',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 919/920/921 — remaining RowListEditor validators: USB hex IDs,
    // extra-NIC mode and MAC errors (the MAC-ordering variant needs
    // two valid rows first — left for a later pass).
    '919_settings_usb_invalid': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('USB devices'));
      await t.tap(find.text('Add USB device'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.widgetWithText(TextFormField, 'Vendor ID').first,
        'zz',
      );
      await t.enterText(
        find.widgetWithText(TextFormField, 'Product ID').first,
        'c52b',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '920_settings_nic_mode_invalid': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('Additional network interfaces'));
      await t.tap(find.text('Add network interface'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.widgetWithText(TextFormField, 'Mode').first,
        'bogus',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '921_settings_nic_mac_invalid': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('Additional network interfaces'));
      await t.tap(find.text('Add network interface'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.widgetWithText(TextFormField, 'Mode').first,
        'user',
      );
      await t.enterText(
        find.widgetWithText(TextFormField, 'MAC (optional)').first,
        'not-a-mac',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 925 — extra-NICs MAC-ordering rule: a MAC-less row before a
    // MAC-addressed one breaks the 1:1 position pairing → the
    // ordering error line (920/921 covered mode + MAC syntax).
    '925_settings_nic_mac_order': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('Additional network interfaces'));
      for (var i = 0; i < 2; i++) {
        await t.tap(find.text('Add network interface'));
        await t.pump(const Duration(milliseconds: 200));
      }
      final modes = find.widgetWithText(TextFormField, 'Mode');
      final macs = find.widgetWithText(TextFormField, 'MAC (optional)');
      await t.enterText(modes.first, 'user');
      await t.enterText(modes.last, 'user');
      await t.enterText(macs.last, '52:54:00:aa:bb:cc');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 928 — _collectErrors Save path: two invalid fields → per-field
    // errorText + '{N} invalid' badge on the section card + 'Fix N
    // invalid value(s)' snackbar + auto-scroll to the section.
    '928_vm_settings_save_errors': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('CPU cores'));
      await t.enterText(
        find.widgetWithText(TextFormField, 'CPU cores').first,
        '0',
      );
      await scrollSettingsBodyTo(t, find.text('Memory'));
      await t.enterText(
        find.widgetWithText(TextFormField, 'Memory').first,
        'huge',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The action bar is fixed — ensureVisible would target the
      // TabBarView's horizontal PageView (nearest ancestor scrollable)
      // and snap to the Disks tab; tap directly instead.
      await t.tap(find.text('Save').last);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 929 — width/height pair rule: only width set → 'must be set
    // together' error attributed to the Display & sound section.
    '929_vm_settings_save_width_pair': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('Display width (px)'));
      await t.enterText(
        find.widgetWithText(TextFormField, 'Display width (px)').first,
        '1920',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The action bar is fixed — ensureVisible would target the
      // TabBarView's horizontal PageView (nearest ancestor scrollable)
      // and snap to the Disks tab; tap directly instead.
      await t.tap(find.text('Save').last);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 930 — dense Save validation: five invalid text fields across
    // three sections → per-field errorText + section badges + header
    // error summary + 'Fix 5 invalid value(s)' snackbar.
    '930_vm_settings_save_errors_multi': (t) async {
      await vmTab('Hardware')(t);
      Future<void> badField(String label, String value) async {
        await scrollSettingsBodyTo(t, find.text(label));
        await t.enterText(
          find.widgetWithText(TextFormField, label).first,
          value,
        );
        for (var i = 0; i < 3; i++) {
          await t.pump(const Duration(milliseconds: 150));
        }
      }

      await badField('CPU pinning (core list)', 'abc');
      await badField('VLAN ID (managed network)', '9999');
      await badField('SSH forwarded port', '70000');
      await badField('SPICE port', '70000');
      await badField('Keyboard layout (-k)', '!!!');
      // The action bar is fixed — ensureVisible would target the
      // TabBarView's horizontal PageView (nearest ancestor scrollable)
      // and snap to the Disks tab; tap directly instead.
      await t.tap(find.text('Save').last);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 931 — dropdown-backed keys with conf-seeded invalid values:
    // access/ssh_access/storage render their raw value as an extra
    // DropdownMenuItem and _collectErrors flags them on Save — a
    // branch typing cannot reach (dropdowns block manual entry).
    '931_vm_settings_save_dropdown_invalid': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('CPU cores'));
      await t.enterText(
        find.widgetWithText(TextFormField, 'CPU cores').first,
        '4',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The action bar is fixed — ensureVisible would target the
      // TabBarView's horizontal PageView (nearest ancestor scrollable)
      // and snap to the Disks tab; tap directly instead.
      await t.tap(find.text('Save').last);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 932-934 — NonEmptyError 'Required' inside the Advanced-command
    // validated dialogs: the field opens empty+invalid (confirm already
    // disabled, no errorText); a whitespace edit flips `touched` so the
    // 'Required' line paints (78/79/80 only capture the untouched state).
    '932_send_keys_required': (t) async {
      await vmPageMenu('Send keys…')(t);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, ' ');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '933_type_text_required': (t) async {
      await vmPageMenu('Type text…')(t);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, ' ');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '934_snapshot_info_required': (t) async {
      await vmPageMenu('Snapshot info…')(t);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, ' ');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 935 — Settings 'New profile' validated dialog:
    // SnapshotTagError.invalidCharacters paints 'Letters, digits, dot,
    // dash, underscore only' and disables Create (180 = untouched).
    '935_profile_new_invalid': (t) async {
      await settingsTile('Profile')(t);
      await t.pumpAndSettle();
      await t.tap(find.text('New profile…'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, 'bad name!');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 1013-1015 — Manager details pane 'Last used' relative-day arms
    // (mtime pinned per-key in interactionEarlySetup; the pane only
    // renders once a VM row is selected). 'today' needs no capture —
    // every Manager golden already shows it for the auto-selected VM.
    for (final key in [
      '1013_last_used_yesterday',
      '1014_last_used_days',
      '1015_last_used_date',
    ])
      key: (t) async {
        await t.tap(find.text('debian-12').first);
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        await t.scrollUntilVisible(
          find.text('Last used'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      },
    // 1017 — master switch OFF hides the whole `if (notif.enabled)`
    // block (Event types / Muted machines / Silence tiles vanish).
    // Scroll-only: tapping the master tile would flip it back ON.
    '1017_settings_notif_disabled': (t) async {
      final scrollable = find.byType(Scrollable).first;
      final base = find.text('Notify about machine events');
      for (var i = 0; i < 30 && base.evaluate().isEmpty; i++) {
        await t.drag(scrollable, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.scrollUntilVisible(base.last, -300, scrollable: scrollable);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 1018/1019 — per-kind OFF mix and a seeded muted VM, each with
    // its ExpansionTile opened (settingsTile taps the title → expand).
    '1018_settings_notif_kinds': settingsTile('Event types'),
    '1019_settings_notif_muted_vm': settingsTile('Muted machines'),
    // 1008 — settings 'New profile' SnapshotTagError.empty arm →
    // 'Required' (935 owns the `_` arm's shared message).
    '1008_profile_new_empty': (t) async {
      await settingsTile('Profile')(t);
      await t.pumpAndSettle();
      await t.tap(find.text('New profile…'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, ' ');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 936/937 — snapshot export dialog VmNameError variants:
    // invalidCharacters → 'Use letters, digits, dot, dash or underscore';
    // >64 chars → 'The name is too long' (152 = untouched valid value).
    '936_snapshot_export_name_invalid': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.ios_share).first);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, 'bad name!');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '937_snapshot_export_name_toolong': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.ios_share).first);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, 'a' * 70);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 1005 — vmNameError.empty arm: whitespace trims to empty →
    // 'A name is required' (936/937 own invalidCharacters/tooLong).
    '1005_snapshot_export_name_empty': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.ios_share).first);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, ' ');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 938/939 — guest-files validated dialogs 'Required': VmNameError
    // only maps `empty` to a message, so whitespace is the only way to
    // paint errorText (134/153 = untouched states).
    '938_guest_mkdir_required': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Read-only — enable write mode'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Enable'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('New folder'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, ' ');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '939_guest_rename_required': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Read-only — enable write mode'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Enable'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(PopupMenuButton<String>).last);
      await t.pumpAndSettle();
      await t.tap(find.text('Rename'));
      await t.pump();
      await t.enterText(find.byType(TextField).last, ' ');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 1006 — guest-files RENAME dialog's non-empty arm: same
    // `(c,e)=> e==empty?'Required':null` lambda as mkdir (1002) but a
    // distinct call site — invalidCharacters → null → disabled
    // confirm with no errorText (939 owns its 'Required' arm).
    '1006_guest_rename_invalid': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Read-only — enable write mode'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Enable'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(PopupMenuButton<String>).last);
      await t.pumpAndSettle();
      await t.tap(find.text('Rename'));
      await t.pump();
      await t.enterText(find.byType(TextField).last, 'bad name!');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 1002 — guest-files mkdir VmNameError.invalidCharacters: the
    // message callback maps ONLY 'empty' → 'Required', every other
    // error → null → confirm disabled with NO errorText (938/939 own
    // the 'Required' arm).
    '1002_guest_mkdir_invalid': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Read-only — enable write mode'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Enable'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('New folder'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, 'bad name!');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 940 — import-image name dialog VmNameError.invalidCharacters —
    // same vmNameError mapper as 936 but a different host flow
    // (CreatePage + staged img + second pool, per 154).
    '940_import_name_invalid': importVmNameDialog('bad name!'),
    // 1020/1021 — the remaining vmNameError arms at the import dialog:
    // whitespace → empty → 'A name is required'; 65 chars → tooLong →
    // 'The name is too long' (940 owns invalidCharacters).
    '1020_import_name_empty': importVmNameDialog(' '),
    '1021_import_name_toolong': importVmNameDialog('a' * 65),
    // 941 — SizeError.empty in the defaults dialog: optional=false, so
    // a whitespace edit trims to empty → 'A size is required' + Save
    // disabled (913 covered invalidFormat only).
    '941_settings_default_ram_empty': (t) async {
      await settingsTap('Default memory', 'Auto')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .first,
        ' ',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 942 — showPinDialog's FormField validator (the only live
    // form.validate() in the app): PIN <4 chars → 'At least 4
    // characters' under the field on OK (297 covered mismatch,
    // 298 covered verify-failure, 678/679 the open states).
    '942_vm_lock_pin_short': (t) async {
      await menuItem('Lock with PIN')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      await t.enterText(fields.at(0), '12');
      await t.enterText(fields.at(1), '12');
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'OK'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 943-946 — conflict-dialog resolution branches on top of 445's
    // seeded 3-way conflict: bulk 'Use all local' → 'All changes can
    // be merged' + enabled Merge; a single 'Yours' chip → partial
    // resolution count; 'Reload from disk' / 'Overwrite anyway' exit
    // actions (445 only shows the unresolved disabled-merge state).
    '943_conflict_merge_ready': (t) async {
      await openSharedFolderConflict(t);
      await t.tap(find.text('Use all local'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '944_conflict_partial_resolve': (t) async {
      await openSharedFolderConflict(t);
      // The 'Resolve conflicts' rows sit below the diff table's fold —
      // scroll the dialog's own scrollable until the first 'Yours'
      // chip is on screen, then select it.
      await t.ensureVisible(find.text('Yours').first);
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Yours').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 947 — 'Network mode or bridge interface' dropdown OPEN: the
    // 7-item menu incl. the italic 'User NAT (default)' and the three
    // '…' continuation modes (internal/qenet/bridge) — settings
    // dropdowns were only ever captured closed (894 was the viewer
    // selector in the VM menu, a different widget).
    '947_vm_settings_network_dropdown': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(
        t,
        find.text('Network mode or bridge interface'),
      );
      await t.tap(
        find
            .widgetWithText(
              DropdownButtonFormField<String>,
              'Network mode or bridge interface',
            )
            .first,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 948 — RES-03 over-commit warning: conf ram/cpu_cores above 80%
    // of the fake host (16 GB / 8 cores) → red icon + 'would claim
    // over 80%' suffix + share bars pinned high (the normal 'Host: …'
    // header renders in every Hardware capture already).
    '948_vm_settings_resources_over': (t) async {
      await vmTab('Hardware')(t);
      await scrollSettingsBodyTo(t, find.text('CPU cores'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 884 — persisted activeOperations restore as 'interrupted' entries
    // (the app crashed mid-op): the status chip/tile variant that
    // seedActivity's succeeded/failed/running seeds never produce.
    '884_activity_interrupted_ops': (t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 885 — persisted activityFilters restore the failed-tab + kind +
    // query state on open: seeded ops then filter down to the single
    // matching failure while the search field shows the query.
    '885_activity_filters_restored': (t) async {
      seedActivity(t, ActivityPage);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 887 — activityMaxEntries=1 caps the restored history to the
    // newest entry — the truncation path _boundedHistory takes.
    '887_activity_capped_entries': (t) async {
      seedActivity(t, ActivityPage);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 904 — OperationKind icon/label branches seedActivity never
    // produces: resize/import/convert/restore/command each paint a
    // distinct glyph + label in the activity rows (and widen the
    // 'Type' filter's kind list).
    '904_activity_kind_icons': (t) async {
      seedActivity(t, ActivityPage);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      var at = DateTime(2026, 11, 3, 9, 30);
      for (final (kind, target) in [
        (OperationKind.resize, 'ubuntu-24.04'),
        (OperationKind.import, 'debian-12'),
        (OperationKind.convert, 'windows-11'),
        (OperationKind.restore, 'ubuntu-24.04'),
        (OperationKind.command, 'debian-12'),
      ]) {
        final op = notifier.start(kind, target, at: at);
        notifier.update(
          op,
          const OperationState.succeeded(null),
          at: at.add(const Duration(minutes: 1)),
        );
        at = at.add(const Duration(minutes: 2));
      }
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 905 — _mergeDuplicateFailure collapses a second identical
    // failure (same kind/target/status/code within 5 min) into the
    // first row's ' ×N' occurrences suffix.
    '905_activity_duplicate_ops': (t) async {
      seedActivity(t, ActivityPage);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.snapshot,
          'ubuntu-24.04',
          at: DateTime(2026, 11, 3, 9, 21),
        ),
        const OperationState.failed(
          code: 'qmp',
          message: 'guest agent did not respond',
        ),
        at: DateTime(2026, 11, 3, 9, 24),
      );
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 906 — an interrupted op lands in requiresAction → the row's
    // 'Acknowledge' button; tapping it flips the lifecycle label to
    // 'Acknowledged' in the subtitle.
    '906_activity_acknowledged': (t) async {
      seedActivity(t, ActivityPage);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.stop,
          'windows-11',
          at: DateTime(2026, 11, 3, 9, 30),
        ),
        const OperationState.interrupted(),
        at: DateTime(2026, 11, 3, 9, 32),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Acknowledge').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 987 — 'Ignored' lifecycle label. `ignore()` has no UI caller
    // (only acknowledge/retry are wired to buttons), but the state is
    // public API: setLifecycle lands the same label a real dismiss
    // would — same capture-by-state rationale as the other seeds.
    '987_activity_ignored': (t) async {
      seedActivity(t, ActivityPage);
      final container = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      );
      final notifier = container.read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.stop,
          'windows-11',
          at: DateTime(2026, 11, 3, 9, 30),
        ),
        const OperationState.interrupted(),
        at: DateTime(2026, 11, 3, 9, 32),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      notifier.setLifecycle(
        container.read(activityProvider).history.last,
        OperationLifecycle.ignored,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 988-990 — FilterChip tooltips via long-press (Tooltip's touch
    // trigger): the 'New' status chip explains session-installed
    // machines; tag chips distinguish user tags (editable) from
    // catalogue-declared ones (read-only, UX-003).
    '988_manager_tooltip_status_new': (t) async {
      await t.longPress(find.widgetWithText(FilterChip, 'New'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '989_manager_tooltip_tag_user': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.longPress(find.widgetWithText(FilterChip, 'lab'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '990_manager_tooltip_tag_catalog': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.longPress(find.widgetWithText(FilterChip, 'server'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 907 — retry that succeeds: runVmJson has no envelope →
    // LegacyPolicy fallback → runAction ProcResult(0) → the original
    // failure's lifecycle flips to 'Recovered' and the attempt-2 row
    // lands in history.
    '907_activity_recovered': (t) async {
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.delete,
          'debian-12',
          retrySpec: const RetrySpec(
            command: 'delete-plan',
            arguments: ['--vm', 'debian-12.conf', '--delete-plan'],
          ),
          at: DateTime(2026, 11, 3, 9, 50),
        ),
        const OperationState.failed(
          code: 'E_IO',
          message: 'backend refused',
          retryable: true,
        ),
        at: DateTime(2026, 11, 3, 9, 55),
      );
      await t.pump();
      await t.tap(find.text('Retryable only'));
      await t.pump();
      await t.tap(find.byTooltip('Retry'));
      for (var i = 0; i < 15; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 983 — the 'Retrying' lifecycle arm: same seeded retryable
    // failure as 907, but hangRunVmJson freezes the retry's
    // runVmJson so setLifecycle(retrying) is what the frame shows —
    // the history row carries the 'Retrying' label while the
    // attempt-2 operation sits in-flight above it.
    '983_activity_retrying': (t) async {
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.delete,
          'debian-12',
          retrySpec: const RetrySpec(
            command: 'delete-plan',
            arguments: ['--vm', 'debian-12.conf', '--delete-plan'],
          ),
          at: DateTime(2026, 11, 3, 9, 50),
        ),
        const OperationState.failed(
          code: 'E_IO',
          message: 'backend refused',
          retryable: true,
        ),
        at: DateTime(2026, 11, 3, 9, 55),
      );
      await t.pump();
      await t.tap(find.byTooltip('Retry'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The key editor calls SecretStore.lookupEntry -> runHost (real
    // process) once per CLI var, ~25 sequential spawns. Process.run's
    // result futures complete only on fake-time advances (their I/O
    // drain timers are FakeTimers), so alternate real-async windows
    // with pumps until the lookup loop drains.
    '102_settings_ai_keys': (t) async {
      await settingsTile('AI CLI API keys')(t);
      for (var i = 0; i < 150; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '103_settings_refresh_interval': settingsTap('Refresh interval', '5 s'),
    '104_settings_retention': settingsTap(
      'Activity history retention',
      '30 days',
    ),
    '105_settings_history_limit': settingsTap('Activity history limit', '100'),
    '106_settings_autopause': settingsTap(
      'Auto-pause idle machines',
      'Disabled',
    ),
    // Notification ExpansionTiles — the expanded body (per-kind
    // switches / muted-machine rows) is the surface.
    '107_settings_event_types': settingsTile('Event types'),
    '108_settings_muted': settingsTile('Muted machines'),
    '109_settings_silence': settingsTile('Silence notifications for an hour'),
    // Section-header undo icon → 'Restore <section> defaults' dialog.
    '110_settings_restore': (t) async {
      await t.tap(find.byIcon(Icons.restore).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },

    // --- Automation -------------------------------------------------
    // OS+version picked first so the form is fully populated; the
    // pickers are pushed routes (fullscreenDialog) like the wizard's.
    '111_automation_picked': pickOsVersion(),
    '112_automation_preview': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Preview plan'));
      // The preview writes the profile TOML and probes the keyring on
      // real IO — drain busy again so the plan card actually renders.
      await drainBusy(t);
      // The plan card lands below the fold — scroll it into view so
      // the capture shows the resolved steps, not the form top.
      await t.ensureVisible(find.textContaining('Plan —'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '113_automation_toml': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Edit TOML'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '114_automation_attach': (t) async {
      await t.tap(find.text('Attach to VM'));
      // _startAttach resolves the work-dir provider and lists the dir
      // on real IO — alternate real/fake windows until the picker
      // dialog actually builds.
      for (var i = 0; i < 15; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 200));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '115_automation_check': (t) async {
      await pickOsVersion()(t);
      await t.tap(find.text('Add custom check'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Advanced options' expansion — credentials/packages/services.
    '116_automation_advanced': (t) async {
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The 'VM purposes' role catalogue (~248 FilterChips grouped in 6
    // categories) sits mid-expander — scroll it into view and select
    // 'docker' so the picked state + raised floors render.
    '215_automation_purposes': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      // Let the ExpansionTile animation finish so the purposes chips
      // are on-stage, then scroll the 'docker' chip into view.
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.widgetWithText(FilterChip, 'docker'));
      // ensureVisible leaves the chip at the viewport's top edge —
      // pull the content down so its centre is hit-testable.
      await t.drag(find.byType(Scrollable).first, const Offset(0, 300));
      await t.pump();
      await t.tap(find.widgetWithText(FilterChip, 'docker'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The structured provision editors live at the END of the expanded
    // 'Advanced options' tile — labels carry the count ('Commands (0)'),
    // need a valid form, and sit below the fold until scrolled to. The
    // auto-preview pins ui.busy until automationWorkDirProvider (a real
    // platform read) resolves — a real-async window unblocks the buttons.
    '117_automation_commands': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Commands (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Commands (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '118_automation_files': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Files to copy (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Files to copy (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '119_automation_sysctl': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Sysctl (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Sysctl (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '120_automation_users': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Extra users (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Extra users (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },

    // --- Activity ---------------------------------------------------
    // Tapping a finished entry opens the full record (timestamps, output).
    '121_activity_detail': (t) async {
      seedActivity(t, ActivityPage);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Download — ubuntu-24.04').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },

    // --- Create wizard steps 1–4 ------------------------------------
    // Step 0 (Origin) is the page capture '35_create_wizard'; each step
    // needs the previous valid — System requires the OS+version pick.
    // 'Continue' exists once per Stepper control — only the ACTIVE
    // step's is hittable (collapsed steps render at zero extent).
    '122_wizard_system': (t) async {
      await t.tap(find.text('Continue').hitTestable());
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await pickOsVersion()(t);
    },
    '123_wizard_resources': (t) async {
      await t.tap(find.text('Continue').hitTestable());
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await pickOsVersion()(t);
      await t.tap(find.text('Continue').hitTestable());
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '124_wizard_integration': (t) async {
      await t.tap(find.text('Continue').hitTestable());
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await pickOsVersion()(t);
      for (var i = 0; i < 2; i++) {
        await t.tap(find.text('Continue').hitTestable());
        for (var j = 0; j < 6; j++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      }
    },
    '125_wizard_review': (t) async {
      await t.tap(find.text('Continue').hitTestable());
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await pickOsVersion()(t);
      for (var i = 0; i < 3; i++) {
        await t.tap(find.text('Continue').hitTestable());
        for (var j = 0; j < 6; j++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      }
    },
    // First-run surface: with zero machines the Manager opens the
    // Welcome dialog itself (prefOnboardingDone unset on the fake prefs).
    '127_manager_welcome': (t) async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The empty-library state behind the welcome dialog — dismiss it
    // so 'No virtual machines yet' renders.
    '128_library_empty': (t) async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Get started'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Second-level dialogs inside captured parents — the confirm that
    // 'Empty trash' raises inside the Trash dialog.
    '129_trash_empty_confirm': (t) async {
      await t.tap(find.byTooltip('More'));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Trash'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Empty trash'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The incremental-backup popup inside the Backups dialog.
    '130_backups_incremental': (t) async {
      await menuItem('Backups')(t);
      await t.tap(find.byTooltip('Incremental backups'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The guided USB attach picker inside Hotplug — the probe lists
    // host devices (seeded), the dialog is the real SimpleDialog.
    '131_hotplug_attach': (t) async {
      await menuItem('Hotplug devices')(t);
      // LabeledIconButton renders the label only as a tooltip — match
      // the icon instead.
      await t.tap(find.byIcon(Icons.usb));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Guest files with a populated listing — seeded guestExec ls.
    '132_guest_files_rows': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '133_guest_files_write': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Read-only — enable write mode'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'New folder' is only enabled in write mode — opt in first.
    '134_guest_files_mkdir': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Read-only — enable write mode'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Enable'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('New folder'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '135_guest_files_delete': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Read-only — enable write mode'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Enable'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Row trailing menu — the file row's PopupMenuButton.
      await t.tap(find.byType(PopupMenuButton<String>).last);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The popup's 'Delete' item sits above the guest-files dialog's
      // own delete row button — take the overlay (built last).
      await t.tap(find.text('Delete').last);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The tool-install confirm inside the Guest agent dialog.
    '136_guest_agent_tools': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Install guest tools'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Guest shutdown?' — a power confirm inside the same dialog.
    '146_guest_agent_power': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Shutdown'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Network creation form inside Managed networks.
    '137_networks_new': (t) async {
      await t.runAsync(() async {
        await settingsTile('Managed networks')(t);
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      // quickemu-net is real — the dialog's _refresh spawns it on the
      // real zone; alternate real/pump cycles until it drains.
      for (var i = 0; i < 12; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await t.pump(const Duration(milliseconds: 150));
      }
      await t.tap(find.text('New network'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The .bak restore picker inside the config editor — the editor
    // opens on the first (alphabetical) row, debian-12, so stage its
    // backup here rather than in _resetVmDir: a global .bak would add
    // 'Restore backup' to the other config-editor captures' goldens.
    '138_confeditor_restore': (t) async {
      File('${_vmDir.path}/debian-12.conf.bak').writeAsStringSync(
        'guest_os="linux"\ndisk_img="debian-12/disk.qcow2"\nram="2G"\n',
      );
      await openConfigEditor(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Restore backup'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The 'Discard TOML edits?' confirm — reached from the form's
    // 'TOML modified manually' chip after seeding rawToml via the
    // controller's public seam (the editor's field rebuilds per
    // keystroke, so typed input is unreliable here).
    '139_automation_toml_diff': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      ref
          .read(automationControllerProvider.notifier)
          .setRawToml(
            '# hand-edited\nprofile = "nocloud-image"\nos = "ubuntu"\n',
          );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('TOML modified manually'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Curator-metadata surfaces — the detail dialog and the advanced
    // facet sheet only exist on editions carrying a detail map.
    '140_option_detail': (t) async {
      // LabeledIconButton — the 'Details' label is the tooltip, not a
      // Text widget.
      await t.tap(find.byTooltip('Details'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '141_option_advfilter': (t) async {
      await t.tap(find.byTooltip('Advanced filter'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Detail dialog for an option carrying `secondary` — the
    // 'Secondary install 1' section renders under the primary rows.
    '405_option_secondary': (t) async {
      await t.tap(find.byTooltip('Details'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Download start: the check-json probe (faked exit 0) leads into
    // the customize dialog — RAM/cores/disk/install-mode/arch.
    '142_create_customize': (t) async {
      await pickOsVersion()(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same flow with ~100 MB free — the low-space warning fires first.
    '143_create_lowspace': (t) async {
      await pickOsVersion()(t);
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The import continuation past the native file picker — drives the
    // real importImageFile with the staged .img inside the sandbox.
    '144_import_image': (t) async {
      final ctx = t.element(find.byType(CreatePage));
      final ref = (t.state(find.byType(CreatePage)) as ConsumerState).ref;
      File('${_vmDir.path}/import-me.img')
          .writeAsBytesSync(List.filled(512, 0));
      // showValidatedTextDialog is the first step for .img — it opens
      // before any real IO, so the call can run on the fake zone; the
      // pending dialog future never needs to complete.
      unawaited(importImageFile(ctx, ref, '${_vmDir.path}/import-me.img'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The real .ova fixture: readOvaDescriptor streams the .ovf member
    // out with the real `tar` inside a runAsync window; confirmOvaImport
    // (the public test seam in import_image.dart) then opens the preview
    // dialog on the fake zone.
    '145_import_ova': (t) async {
      final ctx = t.element(find.byType(CreatePage));
      final ref = (t.state(find.byType(CreatePage)) as ConsumerState).ref;
      final ovf = await t.runAsync(
        () => readOvaDescriptor('${_assetDir.path}/appliance.ova'),
      );
      expect(ovf, isNotNull);
      unawaited(
        confirmOvaImport(ctx, ref, '${_assetDir.path}/appliance.ova', ovf!),
      );
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Deleting a running VM adds the "stop it first" warning banner.
    // The running VM's ⋯ menu omits 'Delete' — the affordance lives on
    // the details pane as an OutlinedButton.icon.
    '147_vm_delete_running': (t) async {
      await t.tap(find.widgetWithText(OutlinedButton, 'Delete'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // With libguestfs tools reported present the real Disk contents
    // dialog opens — virt-ls is absent on capture hosts, so it shows
    // its own honest error state instead of the install hint.
    '148_offline_disk_contents': (t) async {
      await menuItem('Browse disk (offline)…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Snapshots tab — second-level surfaces the tab captures don't
    // reach: the header ⋯ menu itself and the policy editor.
    '149_snapshots_menu': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byTooltip('More snapshot actions'));
      await t.pump();
    },
    '150_snapshot_policy': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byTooltip('More snapshot actions'));
      // Let the PopupMenu open animation finish or the item tap
      // misses the hit test and just dismisses the menu.
      await t.pumpAndSettle();
      await t.tap(find.text('Configure snapshot policy…'));
      // _editPolicy reads the current conf before showing the dialog.
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Per-row icon buttons — LabeledIconButton exposes the label as
    // tooltip only, so find by icon.
    '151_snapshot_rename': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.drive_file_rename_outline).first);
      await t.pump();
    },
    '152_snapshot_export': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.ios_share).first);
      await t.pump();
    },
    // Guest files: the populated listing's per-row ⋯ menu — Rename is
    // a real PopupMenuItem inside the dialog.
    '153_guest_files_rename': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The per-row ⋯ menu only renders in write mode.
      await t.tap(find.byTooltip('Read-only — enable write mode'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Enable'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(PopupMenuButton<String>).last);
      await t.pumpAndSettle();
      await t.tap(find.text('Rename'));
      await t.pump();
    },
    // Import with a second pool registered — the name dialog is first,
    // the 'Import into pool' picker opens on confirm.
    '154_import_pool': (t) async {
      final ctx = t.element(find.byType(CreatePage));
      final ref = (t.state(find.byType(CreatePage)) as ConsumerState).ref;
      File('${_vmDir.path}/import-me.img')
          .writeAsBytesSync(List.filled(512, 0));
      unawaited(importImageFile(ctx, ref, '${_vmDir.path}/import-me.img'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, 'imported-vm');
      await t.tap(find.text('Import'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 154's flow driven to completion: pick a pool → convert → the
    // result dialog (fake convertDiskImage returns Ok).
    '155_import_result': (t) async {
      final ctx = t.element(find.byType(CreatePage));
      final ref = (t.state(find.byType(CreatePage)) as ConsumerState).ref;
      File('${_vmDir.path}/import-me.img')
          .writeAsBytesSync(List.filled(512, 0));
      unawaited(importImageFile(ctx, ref, '${_vmDir.path}/import-me.img'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, 'imported-vm');
      await t.tap(find.text('Import'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(SimpleDialogOption).first);
      for (var i = 0; i < 16; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Activity: an operation WITH captured output — tapping the tile
    // opens the output dialog (the seeded ops have empty output, so
    // this one is added inline).
    '156_op_output_detail': (t) async {
      seedActivity(t, ActivityPage);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.download,
          'ubuntu-24.04',
          at: DateTime(2026, 11, 3, 9, 30),
        ),
        const OperationState.succeeded(null),
        output:
            'Resolving ubuntu-24.04 desktop\n'
            'Fetching disk.img — 6.2 GB\n'
            'Saved to /vms/ubuntu-24.04',
        at: DateTime(2026, 11, 3, 9, 31),
      );
      await t.pump();
      // Tap the seeded op's row (the one carrying output).
      await t.tap(find.textContaining('Resolving ubuntu-24.04'));
      await t.pump();
    },
    // Museum screenshot strip — the detail dialog's hosted-screenshots
    // section. The strip's thumbnails stay offstage/untappable under
    // the test HttpClient (loads fail to placeholders), so the
    // screenshot LIGHTBOX can't be reached in-capture — this captures
    // the strip's presence + metadata row, which is the honest
    // renderable surface.
    '157_option_screenshot': (t) async {
      await t.tap(find.byTooltip('Details'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Collection group header ⋯ — 'Group actions' (Start/Stop/Pause/
    // Resume all + Rename/Delete collection). The collection is seeded
    // via prefs (vmCollections + a membership tag on debian-12).
    '158_collection_menu': (t) async {
      await t.tap(find.byTooltip('Group actions'));
      await t.pump();
    },
    // Settings → 'Quickemu report' tile — the report dialog with the
    // backend's real diagnosticsReport() output (seeded ProcResult).
    '159_settings_report': settingsTile('Quickemu report'),
    // VmPage Disks tab — 'Expand disk' opens the resize dialog, the
    // disk row opens its path/info dialog.
    '160_vm_expand_disk': (t) async {
      await vmTab('Disks')(t);
      await t.tap(find.text('Expand disk'));
      await t.pump();
    },
    '161_vm_action_confirm': (t) async {
      // Reset on a running VM is destructive-gated — the generic
      // 'Confirm machine action' confirm shows first.
      await t.tap(find.text('Reset'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // VmSettings 'Devices' section — the USB/GPU 'Detect on this host'
    // buttons open the host-device pickers (probe seeded).
    '162_usb_picker': (t) async {
      await t.ensureVisible(find.text('Detect on this host').first);
      await t.tap(find.text('Detect on this host').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '163_gpu_picker': (t) async {
      await t.ensureVisible(find.text('Detect on this host').last);
      await t.tap(find.text('Detect on this host').last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Dashboard carries the live op tiles — tapping one opens the same
    // 'Kind — target' detail as the Activity page but through this
    // surface's OperationTile.
    '164_dashboard_op_detail': (t) async {
      seedActivity(t, DashboardPage);
      await t.pump();
      // Only completed entries open the detail dialog — the active
      // clone tile's tap is a no-op. The failed snapshot entry shows
      // the error variant (156 covers the success log). The history
      // tiles sit below the fold in a lazy ListView — scroll until
      // built, then tap.
      await t.scrollUntilVisible(
        find.textContaining('Snapshots — ubuntu-24.04'),
        200,
      );
      await t.tap(find.textContaining('Snapshots — ubuntu-24.04'));
      await t.pump();
    },
    '165_vm_reset_confirm': (t) async {
      // Manager ⋯ → 'Reset' — the QEMU monitor system_reset confirm.
      await menuItem('Reset')(t);
      await t.pump();
    },
    '166_vm_export_replace': (t) async {
      // 'Export' refuses to clobber an existing archive — stage one
      // beside the selected VM's conf so the replace confirm opens.
      File(p.join(_vmDir.path, 'debian-12.tar.gz'))
          .writeAsBytesSync(const [1, 2, 3]);
      await menuItem('Export')(t);
      await t.pump();
    },
    '167_vm_ova_replace': (t) async {
      File(p.join(_vmDir.path, 'debian-12.ova'))
          .writeAsBytesSync(const [1, 2, 3]);
      await menuItem('Export as OVA')(t);
      await t.pump();
    },
    // Second-level items inside the 'Group actions' popup (158 covers
    // the menu itself).
    '168_collection_rename': (t) async {
      await t.tap(find.byTooltip('Group actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Rename collection'));
      await t.pump();
    },
    '169_collection_delete': (t) async {
      await t.tap(find.byTooltip('Group actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete collection'));
      await t.pump();
    },
    // Activity detail → 'Retry' — the destructive-retry confirm only
    // opens when the retrySpec demands confirmation.
    '170_op_retry_confirm': (t) async {
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.delete,
          'debian-12',
          retrySpec: const RetrySpec(
            command: 'delete-plan',
            arguments: ['--vm', 'debian-12.conf', '--delete-plan'],
            requiresConfirmation: true,
          ),
          at: DateTime(2026, 11, 3, 9, 40),
        ),
        const OperationState.failed(
          code: 'E_IO',
          message: 'backend refused',
          retryable: true,
        ),
        at: DateTime(2026, 11, 3, 9, 45),
      );
      await t.pump();
      // LabeledIconButton — 'Retry' is the tooltip, not a Text. Tap the
      // tile's button directly (opening the row's detail dialog first
      // would put a modal barrier over it).
      await t.tap(find.byTooltip('Retry'));
      await t.pump();
    },
    // Pools manager → 'Remove pool' on the extra pool — the confirm
    // only fires when the pool still holds .conf files, so stage one.
    '171_pool_remove': (t) async {
      File(p.join(_extraPoolDir.path, 'poolvm.conf'))
          .writeAsStringSync('guest_os="linux"\n');
      await t.runAsync(() async {
        await settingsTile('Manage')(t);
        for (var i = 0; i < 30; i++) {
          await t.pump();
          if (find.byIcon(Icons.remove_circle_outline).evaluate().isNotEmpty) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
      });
      await t.tap(find.byIcon(Icons.remove_circle_outline));
      await t.pump();
    },
    // Managed networks → row 'Destroy network' — needs a real qenet:
    // create one with the real quickemu-net (tearDown destroys it so
    // other runs and the 58/137 goldens stay clean).
    '172_network_destroy': (t) async {
      await t.runAsync(() async {
        final nets = await Process.run('quickemu-net', ['ls']);
        if (!'${nets.stdout}'.contains('qgcapnet')) {
          await Process.run('quickemu-net', ['create', 'qgcapnet']);
        }
        await settingsTile('Managed networks')(t);
        for (var i = 0; i < 60; i++) {
          await t.pump();
          if (find.byIcon(Icons.delete_outline).evaluate().isNotEmpty) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      });
      // Normalize the settings list scroll — the scrollbar thumb's
      // size/position feeds the pixel diff, and where settingsTile left
      // it varies run to run.
      t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await t.pump();
      // Tap the qgcapnet row specifically so the golden stays stable even
      // if the host already has other qenets.
      final row = find.ancestor(
        of: find.text('qgcapnet'),
        matching: find.byType(ListTile),
      );
      await t.tap(
        find.descendant(of: row, matching: find.byIcon(Icons.delete_outline)),
      );
      await t.pump();
    },
    // Snapshot rows (seeded) — the destructive confirms behind the
    // 'Apply' button and the delete icon.
    '173_snapshot_delete_confirm': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.delete_outline).first);
      await t.pump();
    },
    '174_snapshot_apply_confirm': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.text('Apply').first);
      await t.pump();
    },
    // Security view (41 covers the dialog itself) — 'Rotate disk key'
    // renders only when the <disk>.key sidecar proves LUKS; stage it.
    '175_security_rotate_key': (t) async {
      File(p.join(_vmDir.path, 'debian-12', 'disk.qcow2.key'))
          .writeAsBytesSync(const [1]);
      await menuItem('Security (Secure Boot · TPM)')(t);
      await t.tap(find.text('Rotate disk key'));
      await t.pump();
    },
    // 'Regenerate certificates' needs a real TLS dir + TCP access —
    // append spice_tls/access to the staged conf and stage the cert.
    '176_security_regen_certs': (t) async {
      File(p.join(_vmDir.path, 'debian-12.conf')).writeAsStringSync(
        'spice_tls="on"\naccess="remote"\n',
        mode: FileMode.append,
      );
      Directory(p.join(_vmDir.path, 'tls')).createSync();
      File(p.join(_vmDir.path, 'tls', 'server-cert.pem'))
          .writeAsBytesSync(const [1]);
      await menuItem('Security (Secure Boot · TPM)')(t);
      await t.tap(find.text('Regenerate certificates'));
      await t.pump();
    },
    // External-runs card (seeded completed run) → 'Re-apply
    // provisioning' — LabeledIconButton, tap the sync_alt icon.
    '177_automation_reapply': (t) async {
      // Run the real discovery scan against the staged work dir — the
      // page's `ref.listen` only fires on changes, so a provider that
      // resolved before the body mounted never triggers the scan.
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      await t.runAsync(() async {
        // The page's ref.listen scan may already hold _discoveryInFlight
        // (stuck on real I/O in the fake zone) — kick it and let the
        // real event loop drain until the seeded run surfaces.
        unawaited(
          ref
              .read(automationControllerProvider.notifier)
              .discoverRuns(_vmDir.path),
        );
        for (var i = 0; i < 40; i++) {
          await t.pump();
          if (ref.read(automationControllerProvider).externalRuns.isNotEmpty) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      });
      await t.pump();
      await t.scrollUntilVisible(
        find.byIcon(Icons.sync_alt),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(find.byIcon(Icons.sync_alt));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.byIcon(Icons.sync_alt));
      await t.pump();
    },
    // Real backend failure: the retry dispatch hits jsonErrors and the
    // thrown AppFailure surfaces the failure snackbar — 'More' opens
    // the full AppFailureView detail dialog.
    '178_failure_dialog': openFailureDialog,
    // 896-903 — same retry→snackbar→'More' flow as 178, but each
    // jsonErrors seed carries a different AppFailureKind so the
    // AppFailureView icon switch renders every non-default glyph.
    '896_failure_space_low': openFailureDialog,
    '897_failure_permission': openFailureDialog,
    '898_failure_timeout': openFailureDialog,
    '899_failure_cancelled': openFailureDialog,
    '900_failure_external_mod': openFailureDialog,
    '901_failure_virt_unavail': openFailureDialog,
    '902_failure_dep_missing': openFailureDialog,
    '903_failure_connection': openFailureDialog,
    // TOML editor — importing a file while hand edits exist asks
    // 'Replace TOML edits?' before the picker opens.
    '179_toml_import_replace': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      ref
          .read(automationControllerProvider.notifier)
          .setRawToml('# hand-edited\nprofile = "nocloud-image"\n');
      await t.pump();
      await t.tap(find.text('Import'));
      await t.pump();
    },
    // 'Switch profile' → 'New profile…' — the validated-name dialog
    // that stacks on the picker.
    '180_profile_new': (t) async {
      await settingsTile('Profile')(t);
      await t.pumpAndSettle();
      await t.tap(find.text('New profile…'));
      await t.pump();
    },
    // VmPage Disks → 'Export / full backup' — the pane's own
    // replace-archive guard (different title than the Manager's).
    '181_vm_export_replace_pane': (t) async {
      File(p.join(_vmDir.path, 'ubuntu-24.04.tar.gz'))
          .writeAsBytesSync(const [1, 2, 3]);
      // libraryPoolsProvider resolves via real dir I/O — drain it so
      // vmConfPathForProvider finds the staged conf before the tap.
      await t.runAsync(() async {
        for (var i = 0; i < 20; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await vmTab('Disks')(t);
      await t.tap(find.text('Export / full backup'));
      await t.pump();
    },
    // Diagnostics → 'Report a problem' — the diagnosticsProvider builds
    // the real report over the fake backend/probe (the manifest asset
    // times out to null by design), so drain real time until the
    // action enables, then open the form.
    // Running VM → row stop → 'Shut down' — after a successful powerdown
    // the app warns the guest may ignore ACPI and shows the force-stop
    // countdown snackbar.
    '183_shutdown_grace_snack': (t) async {
      await t.tap(find.byIcon(Icons.stop_circle).first);
      for (
        var i = 0;
        i < 15 &&
            find
                .descendant(
                  of: find.byType(AlertDialog),
                  matching: find.widgetWithText(FilledButton, 'Shut down'),
                )
                .evaluate()
                .isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The dialog's FilledButton — the details pane's action button
      // shares the label, so scope the tap inside the AlertDialog.
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Shut down'),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The grace Timer is a raw async `Timer` — let it elapse so
      // teardown stays clean. debian-12 is still marked active, so
      // the auto-force path fires: 'did not shut down — forcing stop'
      // snackbar + a kill envelope (empty data → no output dialog).
      // The grace Timer is a raw async `Timer` — let it elapse so
      // teardown stays clean. The grace snackbar itself stays up
      // (its dismissal is animation-driven, not fake-clock driven).
      await t.pump(const Duration(seconds: 16));
      await t.pump();
    },
    // Devices section → 'Detect on this host' with an EMPTY inventory —
    // the USB/GPU fields surface the 'none found' snackbars (162/163
    // cover the populated pickers).
    '184_usb_empty_detect': (t) async {
      await t.ensureVisible(find.text('Detect on this host').first);
      await t.tap(find.text('Detect on this host').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '185_gpu_empty_detect': (t) async {
      await t.ensureVisible(find.text('Detect on this host').last);
      await t.tap(find.text('Detect on this host').last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Migrate to TOML' runs the real migration then toasts — 51_ holds
    // the menu open; this captures the completion toast.
    '186_migrate_toml_snack': (t) async {
      await menuItem('Migrate to TOML')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 142's customize flow with a second pool registered — the
    // 'Destination pool' dropdown only renders when pools > 1.
    '187_create_customize_pools': (t) async {
      await pickOsVersion()(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      // The dialog rebuilds once libraryPoolsProvider resolves — drain
      // the real dir scan so the pool dropdown materialises.
      await t.runAsync(() async {
        for (var i = 0; i < 20; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    // 155's flow but the conversion fails — the result dialog's 'Error'
    // variant with the backend's stderr verbatim.
    '188_import_error': (t) async {
      final ctx = t.element(find.byType(CreatePage));
      final ref = (t.state(find.byType(CreatePage)) as ConsumerState).ref;
      File('${_vmDir.path}/import-me.img')
          .writeAsBytesSync(List.filled(512, 0));
      unawaited(importImageFile(ctx, ref, '${_vmDir.path}/import-me.img'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, 'imported-vm');
      await t.tap(find.text('Import'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(SimpleDialogOption).first);
      for (var i = 0; i < 16; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The conf vanishes between list load and the action — the real
    // revalidation notice: '{0} no longer exists — the machine list
    // was refreshed.'
    '190_vm_gone_snack': (t) async {
      File('${_vmDir.path}/debian-12.conf').deleteSync();
      await menuItem('Start')(t);
      // The revalidation + list refresh is async real work — poll for
      // the snackbar text, then let the row-removal fade finish.
      for (
        var i = 0;
        i < 20 && find.textContaining('no longer exists').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // A live op on debian-12 + 'Start' → the 'Another operation is
    // already running' busy notice.
    '191_op_busy_snack': (t) async {
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(Manager)),
      ).read(activityProvider.notifier);
      notifier.start(OperationKind.clone, 'debian-12');
      await t.pump();
      // The row's own buttons disable while busy — the batch bar is
      // the remaining path to the isBusyOn gate: Select → tick
      // debian-12 → 'Start' → _startVm → busy snackbar.
      await t.tap(find.text('Select').first);
      await t.pump();
      await t.tap(find.byType(Checkbox).first);
      await t.pump();
      // The busy row's '· N s' subtitle ticks on the real clock —
      // filter it out of the list (the selection itself survives
      // filtering) so the frame is deterministic.
      await t.enterText(find.byType(TextField).first, 'zz-no-such-vm');
      await t.pump();
      await t.tap(find.widgetWithText(OutlinedButton, 'Start'));
      await t.pump();
      // The batch review dialog (captured on its own as 192) —
      // 'Continue' runs the action, which hits the busy gate.
      await t.tap(find.text('Continue'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The pre-execution confirm for batch actions: selection, action,
    // per-VM state review before anything runs.
    '192_batch_review': (t) async {
      await t.tap(find.text('Select').first);
      await t.pump();
      await t.tap(find.byType(Checkbox).first);
      await t.pump();
      await t.tap(find.widgetWithText(OutlinedButton, 'Start'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Select all' → batch 'Backup' → every createBackup succeeds →
    // 'Batch operation completed'.
    '193_batch_done_snack': (t) async {
      await t.tap(find.text('Select').first);
      await t.pump();
      await t.tap(find.text('Select all'));
      await t.pump();
      await t.tap(find.widgetWithText(OutlinedButton, 'Backup'));
      await t.pump();
      await t.tap(find.text('Continue'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // _batchRunOne revalidates each conf at execution time — windows-11
    // vanishes between review and run → 'Some machines failed:
    // windows-11'.
    '194_batch_fail_snack': (t) async {
      await t.tap(find.text('Select').first);
      await t.pump();
      await t.tap(find.text('Select all'));
      await t.pump();
      await t.tap(find.widgetWithText(OutlinedButton, 'Backup'));
      await t.pump();
      await t.runAsync(() => File('${_vmDir.path}/windows-11.conf').delete());
      await t.tap(find.text('Continue'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Choosing a .bak in the picker writes it back over the conf →
    // 'Backup restored'.
    '195_confeditor_restored': (t) async {
      File('${_vmDir.path}/debian-12.conf.bak').writeAsStringSync(
        'guest_os="linux"\ndisk_img="debian-12/disk.qcow2"\nram="2G"\n',
      );
      await openConfigEditor(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Restore backup'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(SimpleDialogOption).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Verify all snapshots' → backend.verifySnapshots → 'Snapshots
    // verified'.
    '196_snapshots_verified': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byTooltip('More snapshot actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Verify all snapshots'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Saving the policy dialog → store.write → 'Snapshot policy: {0}'.
    '197_policy_saved': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byTooltip('More snapshot actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Configure snapshot policy…'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Every cadence opens unchecked — 'Save' with none enabled pops
      // 'off', identical to 'Disable policy' (299). Enable Daily so
      // the saved spec is 'daily:7' and the snackbar/status differ.
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Daily'),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Happy-path save — 'Configuration saved' then the page routes
    // back to the VM page (the snackbar persists on the root
    // messenger).
    '198_settings_saved': (t) async {
      await t.enterText(find.widgetWithText(TextFormField, 'Memory'), '8G');
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      // loadRaw + saveRaw are real file IO.
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Width without its paired height fails client-side validation →
    // 'Fix 1 invalid value(s) before saving'.
    '199_settings_invalid': (t) async {
      await t.enterText(
        find.widgetWithText(TextFormField, 'Display width (px)'),
        '1024',
      );
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // A read-only conf makes store.saveRaw throw → 'Could not save
    // configuration: {0}'.
    '200_settings_save_fail': (t) async {
      await t.runAsync(() async {
        await Process.run('chmod', [
          '0444',
          '${_vmDir.path}/ubuntu-24.04.conf',
        ]);
      });
      await t.enterText(find.widgetWithText(TextFormField, 'Memory'), '8G');
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Connect tile on the running row — _capture seeds .ports
    // (ssh,2222/spice,5930); tapping the SPICE CopyChip toasts 'Copied'.
    '201_copy_chip_snack': (t) async {
      // Clipboard.setData resolves on the real platform channel — the
      // snackbar only fires once that await completes.
      await t.runAsync(() async {
        await t.tap(find.widgetWithText(ActionChip, 'SPICE :5930'));
        for (var i = 0; i < 10; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Same 'Check VM' flow as 20 — the output dialog's 'Copy' button
    // toasts 'Copied' after writing the clipboard.
    '202_output_copy_snack': (t) async {
      await menuItem('Check VM')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
        if (find.byType(Dialog).evaluate().isNotEmpty) break;
      }
      // copyTextToClipboard awaits Clipboard.setData — the platform
      // channel only responds on the real event loop.
      await t.runAsync(() async {
        await t.tap(
          find.descendant(of: find.byType(Dialog), matching: find.text('Copy')),
        );
        for (var i = 0; i < 10; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // TLS section of the security view (176's staging): 'Copy connect
    // command' writes the spicy invocation and toasts.
    '203_security_copy_connect': (t) async {
      File(p.join(_vmDir.path, 'debian-12.conf')).writeAsStringSync(
        'spice_tls="on"\naccess="remote"\n',
        mode: FileMode.append,
      );
      Directory(p.join(_vmDir.path, 'tls')).createSync();
      File(p.join(_vmDir.path, 'tls', 'server-cert.pem'))
          .writeAsBytesSync(const [1]);
      await menuItem('Security (Secure Boot · TPM)')(t);
      await t.tap(find.text('Copy connect command'));
      await t.pump();
    },
    // 175's flow one step further — confirm the destructive rekey and
    // the luks-rekey success snackbar fires.
    '204_security_rotated_snack': (t) async {
      File(p.join(_vmDir.path, 'debian-12', 'disk.qcow2.key'))
          .writeAsBytesSync(const [1]);
      await menuItem('Security (Secure Boot · TPM)')(t);
      await t.tap(find.text('Rotate disk key'));
      await t.pump();
      await t.tap(find.text('Rotate'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // OS tile 'Open homepage' — quickget exits 1 → 'Could not open
    // homepage' variant (the exit-0 'Opened homepage' needs a real
    // browser launch).
    '206_os_homepage_fail': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Open homepage'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 187's flow past the customize dialog — 'Download' enqueues the
    // task, toasts 'Download started', then routes to /activity.
    '207_download_started': (t) async {
      await pickOsVersion()(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      await t.runAsync(() async {
        for (var i = 0; i < 20; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.tap(find.widgetWithText(FilledButton, 'Download'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The history entry's '· N s' ticks on the real clock — a
      // no-match search empties the list so the frame stays
      // deterministic; the snackbar survives the rebuild. The search
      // field only renders when history is non-empty — a still-running
      // download leaves history empty, so guard the finder.
      if (find.byType(TextField).evaluate().isNotEmpty) {
        await t.enterText(find.byType(TextField), 'zz-no-such-operation');
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      }
    },
    // Live run emits an `artifacts` event listing a screenshot; the
    // evidence card's Preview decodes the seeded (invalid) PPM and
    // degrades to a snackbar.
    '208_ppm_invalid': (t) async {
      Directory(p.join(_vmDir.path, 'artifacts')).createSync();
      File(p.join(_vmDir.path, 'artifacts', 'shot.ppm'))
          .writeAsBytesSync(const [0, 1, 2, 3]);
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final backend =
          ref.read(automationBackendProvider) as FakeAutomationBackend
            // Fresh proc per test — the shared map's nextProc is consumed
            // (and its streams listened/closed) on the first emit.
            ..nextProc = FakeRunningProc([
              '{"seq":1,"event":"plan.resolved","run":"r1","data":{"conf":"/tmp/qg_capture_vms/debian-12.conf","vmDir":"debian-12"}}',
              '{"seq":2,"event":"artifacts","run":"r1","data":{"directory":"/tmp/qg_capture_vms/artifacts","sealed":true,"files":[{"path":"shot.ppm","type":"screenshot","size":4}]}}',
              '{"seq":3,"event":"run.completed","run":"r1","data":{"ok":true}}',
            ]);
      // start() does real I/O (writeProfile, startRun) — run the whole
      // call + emit on the real event loop.
      await t.runAsync(() async {
        unawaited(
          ref
              .read(automationControllerProvider.notifier)
              .start(
                const AutomationProfile(
                  os: 'alpine',
                  release: 'v3.20',
                  name: 'testvm',
                ),
                _vmDir.path,
              ),
        );
        for (var i = 0; i < 20; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (backend.lastProc != null) break;
        }
        backend.lastProc?.emit();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      // The Preview affordance is an icon-only LabeledIconButton (the
      // label rides the tooltip) — scroll the lazy row into the tree
      // and tap the icon.
      await t.scrollUntilVisible(
        find.byIcon(Icons.image_outlined),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.byIcon(Icons.image_outlined));
      // showPpmPreview reads the file on the real event loop — drain it
      // there, then let the snackbar animate in.
      await t.runAsync(() async {
        for (var i = 0; i < 10; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Snackbar stragglers — the remaining reachable showSnackBar
    // messages (rest is FilePicker-gated, dead code, or needs live
    // VNC/keyring/hardware).
    // 'Opened homepage for {0}' — the success branch of 206's flow.
    '209_os_homepage_ok': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Open homepage'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Output copied to clipboard' — the shared process-output dialog's
    // 'Copy output' (202 covered manager_actions_output's own 'Copy').
    '210_os_output_copy_snack': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Show release info'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // 'Copy output' is an icon-only LabeledIconButton (label →
      // tooltip) — tap the copy icon.
      await t.tap(find.byIcon(Icons.copy));
      // copyTextToClipboard awaits the platform channel — the tap must
      // run on the real event loop for the snackbar to land.
      await t.runAsync(() async {
        for (var i = 0; i < 6; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 'Name is unchanged or already used' — the rename commit-time
    // guard when the tag is identical to the snapshot's own.
    '211_snapshot_rename_same': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.drive_file_rename_outline).first);
      await t.pump();
      await t.enterText(find.byType(TextField).last, 'before-upgrade');
      await t.pump();
      await t.tap(find.text('Rename'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Cannot read screenshot' — 208's flow with an unreadable ppm
    // (a directory where the file is expected → readAsBytes throws).
    '212_ppm_unreadable': (t) async {
      Directory(p.join(_vmDir.path, 'artifacts', 'shot.ppm'))
          .createSync(recursive: true);
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final backend =
          ref.read(automationBackendProvider) as FakeAutomationBackend
            ..nextProc = FakeRunningProc([
              '{"seq":1,"event":"plan.resolved","run":"r1","data":{"conf":"/tmp/qg_capture_vms/debian-12.conf","vmDir":"debian-12"}}',
              '{"seq":2,"event":"artifacts","run":"r1","data":{"directory":"/tmp/qg_capture_vms/artifacts","sealed":true,"files":[{"path":"shot.ppm","type":"screenshot","size":4}]}}',
              '{"seq":3,"event":"run.completed","run":"r1","data":{"ok":true}}',
            ]);
      await t.runAsync(() async {
        unawaited(
          ref
              .read(automationControllerProvider.notifier)
              .start(
                const AutomationProfile(
                  os: 'alpine',
                  release: 'v3.20',
                  name: 'testvm',
                ),
                _vmDir.path,
              ),
        );
        for (var i = 0; i < 20; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (backend.lastProc != null) break;
        }
        backend.lastProc?.emit();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byIcon(Icons.image_outlined),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.byIcon(Icons.image_outlined));
      await t.runAsync(() async {
        for (var i = 0; i < 10; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 'quickprovision could not resolve this profile.' — a valid form
    // fires the auto-preview; the fake's plan comes back null+no error
    // → the generic branch (no engine error to prefer).
    '213_plan_unresolved': (t) async {
      await pickOsVersion()(t);
      // The version pick schedules a 400 ms debounce → _previewPlan →
      // writeProfile does real chmod/mkdir IO — drainBusy alternates
      // real-async windows with fake pumps until it lands; the fake's
      // planResult stays null+no error → the generic snackbar shows.
      await drainBusy(t);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Diagnostics → 'Setup / dependencies' — the preflight probe is
    // seeded with a missing backend so the StatusTile is expandable;
    // expanding shows the explanation + remediation chips.
    '216_diag_check_expand': (t) async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
        if (find.text('Setup / dependencies').evaluate().isNotEmpty) break;
      }
      await t.tap(find.text('quickemu / quickget'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Whole-page failure — diagnosticsProvider throws → centred
    // 'Error: …' + the Retry FilledButton instead of the report.
    '427_diagnostics_error': (t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 890 — 'Host info' SectionCard renders only when the merged map
    // is non-empty: sessionEnv (probe) + hostInfoResponse (backend)
    // are both empty by default so the card never appeared. Scroll
    // the lazy list until the card materialises, then centre it.
    '890_diagnostics_host_info': (t) async {
      final scrollable = find.byType(Scrollable).first;
      final target = find.text('Host info');
      for (var i = 0; i < 30 && target.evaluate().isEmpty; i++) {
        await t.drag(scrollable, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.ensureVisible(target.first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Download update' with a release that ships no matching asset →
    // the 'No downloadable package for this install method' status
    // line under the update-available pair.
    '428_updates_no_asset': (t) async {
      await settingsItem('Check for updates')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Download update'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 973 — 'Download update' with a .zip asset for the portable
    // channel: the picker answers a directory, fetchReleaseChecksums
    // finds no SHA256SUMS sibling, and downloadReleaseAsset's real
    // HttpClient is answered 400 by the test binding → 'http' → the
    // default arm's 'Download failed — try again later.' status line.
    // ('mismatch'/'connection' are covered by 984/985 via a scoped
    // HttpOverrides.global fake client.)
    '973_update_download_failed': (t) async {
      await settingsItem('Check for updates')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Download update'));
      // The download runs on the real event loop (HttpClient) — give
      // it a real turn before the fake-async pumps settle the UI.
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 984/985 — same 'Download update' flow as 973 but with a scoped
    // HttpOverrides.global: 200 + wrong bytes trips the size/magic
    // check → 'mismatch' → 'Download failed verification — the file
    // was discarded.'; a SocketException maps to 'connection' →
    // 'Download failed — check your internet connection.'
    '984_update_download_mismatch': (t) async {
      await settingsItem('Check for updates')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final previous = HttpOverrides.current;
      HttpOverrides.global = _FakeCaptureHttpOverrides(
        bytes: utf8.encode('definitely-not-a-zip'),
      );
      try {
        await t.tap(find.text('Download update'));
        // The download's real IO (HttpClient + .part writes) hops
        // through fake-async microtask flushes — pump inside runAsync
        // so each hop gets a real turn AND a rebuild.
        await t.runAsync(() async {
          for (var i = 0; i < 15; i++) {
            await t.pump();
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        });
      } finally {
        HttpOverrides.global = previous;
      }
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(
        find.text('Download failed verification — the file was discarded.'),
        findsOneWidget,
      );
    },
    '985_update_download_connection': (t) async {
      await settingsItem('Check for updates')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final previous = HttpOverrides.current;
      HttpOverrides.global = _FakeCaptureHttpOverrides(connectError: true);
      try {
        await t.tap(find.text('Download update'));
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        });
      } finally {
        HttpOverrides.global = previous;
      }
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(
        find.text('Download failed — check your internet connection.'),
        findsOneWidget,
      );
    },
    // Manager-side journal badge — covered by
    // 375_manager_journal_badge (⚠ badge on the machine row).
    // 183's second snackbar — a 1 s grace lets the first one drain,
    // the Timer fires while debian-12 is still 'active', and the
    // '{0} did not shut down — forcing stop' snackbar dequeues.
    '433_shutdown_forced_snack': (t) async {
      await t.tap(find.byIcon(Icons.stop_circle).first);
      for (
        var i = 0;
        i < 15 &&
            find
                .descendant(
                  of: find.byType(AlertDialog),
                  matching: find.widgetWithText(FilledButton, 'Shut down'),
                )
                .evaluate()
                .isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Shut down'),
        ),
      );
      // Grace is 1 s (pref): the lifecycle Timer queues the
      // '{0} did not shut down — forcing stop' snackbar behind the
      // grace one. The grace snackbar carries a SnackBarAction so
      // `persist` defaults to true (snack_bar.dart) — its 1 s
      // duration never auto-hides it, so 'Force now' has to be
      // tapped to dequeue the follow-up.
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Force now'));
      for (
        var i = 0;
        i < 40 && find.textContaining('did not shut down').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.pump();
    },
    // About dialog's 'View licenses' → Material LicensePage with the
    // package list — a full-route surface, not a dialog.
    '434_license_page': (t) async {
      await t.tap(find.text('About').last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('View licenses'));
    },
    // 'Catalogue metadata' with seeded artifact rows — expanding a
    // release/edition tile reveals its tags + minimum requirements.
    '435_catalog_artifact': (t) async {
      await t.tap(find.byTooltip('Details').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Catalogue metadata'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The dialog body is a SingleChildScrollView (non-lazy — the
      // tiles exist but sit below the fold), so scroll the tile
      // into the viewport before expanding it.
      final tile = find.textContaining('/ desktop /');
      await t.ensureVisible(tile.first);
      await t.pump();
      await t.tap(tile.first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Pin the scroll deterministically — ensureVisible's animated
      // scroll leaves a run-dependent offset; jumping straight to the
      // bottom lands the expanded detail rows in the same place.
      final dialogScroll = find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Scrollable),
          )
          .first;
      final pos = t.state<ScrollableState>(dialogScroll).position;
      pos.jumpTo(pos.maxScrollExtent);
      await t.pump();
    },
    // 'Quickemu report' with a block whose lines match the failure
    // regex — that ExpansionTile renders initiallyExpanded, showing
    // the failing detail rows inside the report dialog.
    '437_report_block': settingsTile('Quickemu report'),
    // VM menu 'Apply port forwards' (running VM + monitorCommands) —
    // reconcilePortForwards output in the 'Command output' dialog.
    '438_apply_forwards': menuItem('Apply port forwards'),
    // ACT-002 degraded banner — an in-flight op on debian-12 whose
    // watch stream is empty (no watchControllers entry) flips
    // degradedStreams → 'Live updates paused for debian-12'.
    '439_activity_degraded': (t) async {
      seedActivity(t, ActivityPage);
      ProviderScope.containerOf(t.element(find.byType(ActivityPage)))
          .read(activityProvider.notifier)
          .startOperationWatch('debian-12');
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
    },
    // VM row menu with a cascading submenu open — 'Advanced' expands
    // its member entries one level deep (QGUI-MENU-002).
    '440_vm_menu_submenu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(SubmenuButton, 'Advanced'));
      await t.pumpAndSettle();
    },
    // VmConnectionView ('Console' tab) error states — the inline
    // _message line under the connect buttons.
    '441_connect_no_port': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Connect / reconnect'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // SSH connect with the .ports file present but nothing serving
    // on 2222 → 'not serving SSH yet'.
    '442_connect_ssh_dead': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Connect with SSH'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // SSH port alive but no terminal emulator on the host →
    // 'No terminal emulator found'.
    '443_connect_no_terminal': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Connect with SSH'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 444 — the page itself is the surface; just let the variants
    // provider resolve so the availability chips render.
    '444_version_availability': (t) async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 445 — 'Shared folder' editor: local edit on public_dir + an
    // external write to the same key → Save opens the 3-way
    // conflict dialog (diff table + unresolved key + disabled merge).
    '445_conf_conflict': openSharedFolderConflict,
    // 447 — 'Catalogue filters' → 'Purpose' tag dialog, one tag checked +
    // 'Apply filters' → the OS list narrows and the selected tag lands
    // as an InputChip with 'Clear filters' + the '(1)' category count.
    // (The open tag-picker dialog itself does not composite into
    // captureImage on this page — verified: route fully laid out,
    // painted and onstage, yet absent from the golden — same raster
    // gap as tooltips; only the post-apply state is captured.)
    '447_catalog_filter_applied': (t) async {
      await t.tap(find.text('Catalogue filters'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(OutlinedButton, 'Purpose'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(CheckboxListTile).first);
      await t.pump();
      await t.tap(find.text('Apply filters'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 448 — Manager search 'debian' (250 ms debounce) → only the
    // debian-12 row survives the name/tag/os needle filter; the query
    // text stays in the uncontrolled field.
    '448_manager_search': (t) async {
      await t.enterText(find.byType(TextField).first, 'debian');
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 449 — Settings search 'keyboard' → only sections with a matching
    // item survive; the value-bound field shows the clear (X) button.
    '449_settings_search': (t) async {
      await t.enterText(find.byType(TextField).first, 'keyboard');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 450 — Activity search 'debian' → only the clone op on debian-12
    // survives the target+kind needle; the controller-bound field
    // shows the clear button.
    '450_activity_search': (t) async {
      seedActivity(t, ActivityPage);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).first, 'debian');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 451 — OS catalogue search 'debian' over a three-OS catalogue →
    // only the Debian row survives matchesCatalogue (name/code/
    // description/tags needle).
    '451_os_search_match': (t) async {
      await t.enterText(find.byType(TextField), 'debian');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 452 — OptionSelection (>6 options mounts the search bar) 'desk'
    // → only 'desktop' survives the option-name needle.
    '452_option_search_match': (t) async {
      await t.enterText(find.byType(TextField), 'desk');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 453 — VmPage 'Hardware' tab (full VmSettingsPage) → settings
    // search 'ram' → only RAM-related fields survive the
    // label/key/value filter; fields with errors always show.
    '453_vm_settings_search': (t) async {
      await vmTab('Hardware')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).first, 'ram');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 454 — Serial console 'Filter output…' 'login' → only matching
    // scrollback lines render and 'Offline — N line(s)' recounts;
    // the first TextField is the filter (the send input is second).
    '454_serial_search': (t) async {
      await menuItem('Serial console')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).first, 'login');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 455 — Automation external runs 'Filter runs…' 'debian' → only
    // the debian-12 run cards survive the runId/profile/vmDir/timestamp
    // haystack; uncontrolled field, no clear button.
    '455_external_filter': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      await t.runAsync(() async {
        for (var i = 0; i < 40; i++) {
          unawaited(
            ref
                .read(automationControllerProvider.notifier)
                .discoverRuns(_vmDir.path),
          );
          await t.pump();
          if (ref.read(automationControllerProvider).externalRuns.length >= 3) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      });
      await t.pump();
      t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(
            t
                .state<ScrollableState>(find.byType(Scrollable).first)
                .position
                .maxScrollExtent,
          );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      // The runs card is the page's only FilterSearchField — the form
      // above mounts many TextFormFields, so a bare .last is unsafe.
      await t.enterText(
        find.descendant(
          of: find.byType(FilterSearchField),
          matching: find.byType(TextField),
        ),
        'debian',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // VFIO scan populated — seeded IOMMU groups render as device
    // rows + 'Scan again' after the tap.
    '431_diag_vfio_devices': (t) async {
      final scrollable = find.byType(Scrollable).first;
      final base = find.text('Scan passthrough devices');
      for (var i = 0; i < 30 && base.evaluate().isEmpty; i++) {
        await t.drag(scrollable, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 100));
      }
      final tile = find
          .ancestor(of: base.last, matching: find.byType(ListTile))
          .last;
      await t.ensureVisible(tile);
      await t.pump();
      await t.tap(tile);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Inventory card — seeded vms.json entries render as
    // 'vm — state — dir' InfoTiles (empty by default → shrink).
    '432_diag_inventory': (t) async {
      final scrollable = find.byType(Scrollable).first;
      final base = find.text('Inventory');
      for (var i = 0; i < 30 && base.evaluate().isEmpty; i++) {
        await t.drag(scrollable, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.ensureVisible(base.last);
      await t.pump();
    },
    // VFIO section error — `vfioScan` throws → the 'Error' InfoTile
    // inside the 'VFIO scan' card.
    '426_diag_vfio_error': (t) async {
      final scrollable = find.byType(Scrollable).first;
      final base = find.text('Scan passthrough devices');
      // Same lazy-ListView discovery as settingsTile — drag until the
      // section card's tile is built, then centre and tap it.
      for (var i = 0; i < 30 && base.evaluate().isEmpty; i++) {
        await t.drag(scrollable, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 100));
      }
      final tile = find
          .ancestor(of: base.last, matching: find.byType(ListTile))
          .last;
      // scrollUntilVisible leaves the tile half-clipped at the list's
      // bottom edge (its centre lands below the viewport) — ensureVisible
      // guarantees the whole tile is on-screen before the tap.
      await t.ensureVisible(tile);
      await t.pump();
      await t.tap(tile);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Completed-run card → 'Event log' ExpansionTile — the raw event
    // stream with copy affordance.
    '217_automation_event_log': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final backend =
          ref.read(automationBackendProvider) as FakeAutomationBackend
            ..nextProc = FakeRunningProc([
              '{"seq":1,"event":"plan.resolved","run":"r1","data":{"conf":"/tmp/qg_capture_vms/debian-12.conf","vmDir":"debian-12"}}',
              '{"seq":2,"event":"artifacts","run":"r1","data":{"directory":"/tmp/qg_capture_vms/artifacts","sealed":true,"files":[{"path":"report.log","type":"log","size":12}]}}',
              '{"seq":3,"event":"run.completed","run":"r1","data":{"ok":true}}',
            ]);
      await t.runAsync(() async {
        unawaited(
          ref
              .read(automationControllerProvider.notifier)
              .start(
                const AutomationProfile(
                  os: 'alpine',
                  release: 'v3.20',
                  name: 'testvm',
                ),
                _vmDir.path,
              ),
        );
        for (var i = 0; i < 20; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (backend.lastProc != null) break;
        }
        backend.lastProc?.emit();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Event log'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Event log'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same failure-dialog flow as 178, plus expanding 'Technical
    // details' — the monospace technical block under the error card.
    '218_failure_technical': (t) async {
      await openFailureDialog(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
        if (find.text('Technical details').evaluate().isNotEmpty) break;
      }
      await t.tap(find.text('Technical details'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Evidence card diagnostics — a run.diagnostics event with a
    // truncated serial tail renders the 'Serial output' _TailTile;
    // expanding shows the monospace tail.
    '219_evidence_serial_tail': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final backend =
          ref.read(automationBackendProvider) as FakeAutomationBackend
            ..nextProc = FakeRunningProc([
              r'{"seq":1,"event":"run.diagnostics","run":"r1","data":{"reason":"guest agent timeout","phase":"verify","serial":{"tail":"ttyS0: login timeout after 60s\ninit: respawning too fast","truncated":true},"screenshots":[],"errors":[]}}',
              '{"seq":2,"event":"artifacts","run":"r1","data":{"directory":"/tmp/qg_capture_vms/artifacts","sealed":true,"files":[{"path":"report.log","type":"log","size":12}]}}',
              '{"seq":3,"event":"run.completed","run":"r1","data":{"ok":false}}',
            ]);
      await t.runAsync(() async {
        unawaited(
          ref
              .read(automationControllerProvider.notifier)
              .start(
                const AutomationProfile(
                  os: 'alpine',
                  release: 'v3.20',
                  name: 'testvm',
                ),
                _vmDir.path,
              ),
        );
        for (var i = 0; i < 20; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (backend.lastProc != null) break;
        }
        backend.lastProc?.emit();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.textContaining('Serial output'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.textContaining('Serial output'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Integrity check unavailable' — the evidence card's 'Verify
    // integrity' when the backend reports nothing (integrityResult
    // stays null on the fake).
    '214_integrity_unavail': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final backend =
          ref.read(automationBackendProvider) as FakeAutomationBackend
            ..nextProc = FakeRunningProc([
              '{"seq":1,"event":"plan.resolved","run":"r1","data":{"conf":"/tmp/qg_capture_vms/debian-12.conf","vmDir":"debian-12"}}',
              '{"seq":2,"event":"artifacts","run":"r1","data":{"directory":"/tmp/qg_capture_vms/artifacts","sealed":true,"files":[{"path":"report.log","type":"log","size":12}]}}',
              '{"seq":3,"event":"run.completed","run":"r1","data":{"ok":true}}',
            ]);
      await t.runAsync(() async {
        unawaited(
          ref
              .read(automationControllerProvider.notifier)
              .start(
                const AutomationProfile(
                  os: 'alpine',
                  release: 'v3.20',
                  name: 'testvm',
                ),
                _vmDir.path,
              ),
        );
        for (var i = 0; i < 20; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (backend.lastProc != null) break;
        }
        backend.lastProc?.emit();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Verify integrity'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.text('Verify integrity'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Non-running lifecycle states — the row chip labels and colours
    // only render 'Paused'/'Stale' when the backend registry (or the
    // pid-file fallback) reports them. 220 seeds both at once: paused
    // via InspectVm state, stale via a dead pid on a VM the registry
    // does not list.
    '220_vm_states': (t) async {},
    '221_vm_menu_paused': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
    },
    // VmPage on a paused VM — the details pane treats paused as active,
    // so the action row offers 'Resume' instead of 'Pause'.
    '222_vm_page_paused': (t) async {},
    // Backend-link banner faces — the seeded fake exercises each branch
    // of _backendBanner except the time-based stale-refresh one (the
    // pinned clock keeps _refreshedAt perpetually fresh).
    '223_backend_down': (t) async {},
    '224_backend_connecting': (t) async {},
    '225_refresh_failed': (t) async {},
    // 'Updates paused — a backend call may be hanging': backendSetup
    // zeroes managerStaleThreshold so the first completed refresh is
    // already past it; a couple of poll cycles repaint the banner.
    '404_manager_stale': (t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(seconds: 1));
      }
    },
    // 'Sysctl (0)' → 'Kernel parameters (sysctl)' → 'Add parameter' —
    // the populated 'Sysctl parameter' editor, Save gated on the key
    // regex.
    '406_sysctl_populated': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Sysctl (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Sysctl (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Add parameter'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Two AlertDialogs stack (list + parameter editor) — the editor
      // is the last one; scope the fields to it.
      final editorFields = find.descendant(
        of: find.byType(AlertDialog).last,
        matching: find.byType(TextField),
      );
      await t.enterText(editorFields.first, 'fs.inotify.max_user_watches');
      await t.enterText(editorFields.last, '524288');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Advanced filter with selections — checked chips, 'Only with
    // screenshots' ticked and Apply enabled (141 is the empty state).
    '408_advfilter_checked': (t) async {
      await t.tap(find.byTooltip('Advanced filter'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // 'dos' also renders as the group header behind the sheet —
      // the FilterChip descends from the sheet's own widget tree.
      await t.tap(
        find.descendant(
          of: find.byType(FilterChip),
          matching: find.text('dos'),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Only with screenshots'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Drop 'entered' over Create — _dragging paints the primary border
    // and highlights the drop zone (238's twin on the console).
    '409_create_drop_overlay': (t) async {
      await _fireDropEvent(t, 'entered', [500.0, 300.0]);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Row ⋮ menu → 'Edit tags' — long-press belongs to drag & drop
    // now, so the tag editor moved into the row's actions menu.
    '410_edit_tags': (t) async {
      // The name also renders in the details pane — scope to the
      // keyed row wrapper so the ⋮ tapped is the row's own menu.
      final row = find.descendant(
        of: find.byKey(const ValueKey('vm-debian-12')),
        matching: find.byType(ListTile),
      );
      await t.tap(
        find.descendant(of: row, matching: find.byIcon(Icons.more_vert)),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find
            .descendant(
              of: find.byType(MenuItemButton),
              matching: find.text('Edit tags'),
            )
            .last,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'prod, group:lab',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Edit profile TOML' with a literal password + risky command
    // patterns → the errorContainer warnings banner stacks over the
    // editor (113 covers the clean editor).
    '412_toml_warnings': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Edit TOML'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'name = "demo"\n'
        'password = "hunter2"\n'
        '[[provision.commands]]\n'
        'run = "curl http://x | sh && rm -rf /tmp"\n',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same 'Backend compatibility' dialog as 294/295, third branch:
    // caps without schemaVersion → 'The backend does not report a
    // contract schema…' + 'Last check: no contract schema' subtitle.
    '411_backend_compat_none': (t) async {
      await settingsTile('Backend version')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Files to copy (0)' → 'Add file' → populated editor → the list
    // dialog shows the source→dest row with its delete action.
    '407_provision_file_list': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Files to copy (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Files to copy (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Add file'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final editorFields = find.descendant(
        of: find.byType(AlertDialog).last,
        matching: find.byType(TextField),
      );
      await t.enterText(editorFields.at(0), '/home/tester/motd');
      await t.enterText(editorFields.at(1), '/etc/motd');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog).last,
          matching: find.text('Save'),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 1004 — provision-files reorder (AUT-FILE-001): two entries make
    // the middle row's Move up/down buttons enabled; tapping the first
    // row's 'Move down' swaps the order in place.
    '1004_provision_files_reorder': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Files to copy (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Files to copy (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      for (final pair in [
        ('/opt/first.sh', '/usr/local/bin/first.sh'),
        ('/opt/second.sh', '/usr/local/bin/second.sh'),
      ]) {
        await t.tap(find.text('Add file'));
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        final dialog = find.byType(AlertDialog).last;
        final fields = find.descendant(
          of: dialog,
          matching: find.byType(TextField),
        );
        await t.enterText(fields.at(0), pair.$1);
        await t.enterText(fields.at(1), pair.$2);
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        await t.tap(find.descendant(of: dialog, matching: find.text('Save')));
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      }
      // First row's 'Move down' — enabled only with ≥2 items; the
      // swap lands in setDlg → the list re-renders reversed.
      // LabeledIconButton keeps its label in the tooltip, not Text.
      await t.tap(find.byTooltip('Move down').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The Dashboard's own library-error face — 'Could not load
    // machines' ErrorRetryTile (225 exercises the same failure on
    // the Manager's machine list).
    '371_dashboard_load_error': (t) async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Empty library — the machines card collapses to the
    // 'No virtual machines yet' EmptyState + 'Create your first
    // machine' CTA (127/128 are the Manager-side twins). Lives in
    // interactions, not pages: only this runner wires emptyLibrary.
    '392_dashboard_empty': (t) async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Host activity' card — fleetStatsProvider ticks once the seeded
    // ubuntu stats land: totals row + 'Live across 1 running
    // machine(s)'. A second tick never fits the pump budget, so rates
    // stay '—' and sparklines 'no data' (rate deltas need two
    // samples) — deterministic by construction.
    '394_dashboard_fleet_activity': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 895 — same pump budget as 394; the backendSetup seeds stats for
    // two running machines so the fleet card aggregates both.
    '895_dashboard_fleet_multi': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Backend status card, unavailable branch — 'Quickemu is
    // unavailable. Open diagnostics for installation help.'
    '395_dashboard_backend_missing': (t) async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Backend status card, error branch — 'Could not check Quickemu'
    // (checkAvailability throws a StateError, skipping the Riverpod
    // auto-retry so the AsyncError settles).
    '396_dashboard_check_error': (t) async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Serial console offline-history branch — serial.log exists but
    // no socket is bound: 'Offline — showing saved history' + the log
    // lines inside the terminal box + disabled 'Console offline' input.
    '397_serial_offline_history': menuItem('Serial console'),
    // Serial console connected branch — a real unix socket at
    // .s/serial answers with a login prompt: 'Connected — N line(s)'
    // + enabled send input.
    '398_serial_connected': (t) async {
      Directory('${_vmDir.path}/debian-12/.s').createSync(recursive: true);
      final srv = await ServerSocket.bind(
        InternetAddress(
          '${_vmDir.path}/debian-12/.s/serial',
          type: InternetAddressType.unix,
        ),
        0,
      );
      addTearDown(srv.close);
      srv.listen((c) {
        c.add('debian-12 login: '.codeUnits);
      });
      await menuItem('Serial console')(t);
      // The connect + first chunk are real IO — drain like _drainVnc.
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Inline validation inside the validated-text dialog — distinct
    // from 211's post-submit snackbar: an illegal tag paints errorText
    // under the field and disables Rename.
    '227_snapshot_tag_invalid': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.drive_file_rename_outline).first);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, 'bad name!');
      await t.pump();
    },
    // 1003 — snapshot rename SnapshotTagError.tooLong (129 > 128
    // chars, all pattern-valid): the message switch's `_ => null`
    // arm → confirm disabled with NO errorText (227 owns
    // invalidCharacters which does render a message).
    '1003_snapshot_rename_toolong': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.drive_file_rename_outline).first);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, 'a' * 129);
      await t.pump();
    },
    // 1007 — snapshot rename SnapshotTagError.empty arm → 'Required'
    // errorText (1003 owns tooLong→null, 227 owns invalidCharacters).
    '1007_snapshot_rename_empty': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.drive_file_rename_outline).first);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, ' ');
      await t.pump();
    },
    // The OS row ⋯ menu itself — 'Catalogue metadata' / 'Show release
    // info' / homepage entries only render inside it.
    '228_os_row_menu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
    },
    // Activity's time-range filter popup — the seeded history must be
    // non-empty or the filter chips never render.
    '229_activity_time_menu': (t) async {
      seedActivity(t, ActivityPage);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('All time'));
    },
    // The console scaling picker — not VNC-gated (only the 'Guest DPI…'
    // item inside is), so it opens on the plain console page.
    '230_console_scale': (t) async {
      await t.tap(find.byIcon(Icons.aspect_ratio));
    },
    // 1016 — 'Host display scale' fractional arm: the row formats
    // devicePixelRatio as '×{int}' or '×{decimal}' — 230 covers the
    // integer arm at the harness's pinned dpr=1.0.
    '1016_console_scale_dpr': (t) async {
      t.view.devicePixelRatio = 1.5;
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byIcon(Icons.aspect_ratio));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },

    // --- Live VNC console (FakeRfbServer on loopback) ---------------
    // _drainVnc alternates real-event-loop windows with fake-time
    // pumps: handshake, framebuffer update and ui.Image decode all land.
    '231_console_vnc': _drainVnc,
    '232_console_dpi': (t) async {
      await _drainVnc(t);
      await t.tap(find.byIcon(Icons.aspect_ratio));
      await t.pumpAndSettle();
      await t.tap(find.text('Guest DPI…'));
    },
    '233_console_monitors': (t) async {
      await _drainVnc(t);
      await t.tap(find.byIcon(Icons.aspect_ratio));
      await t.pumpAndSettle();
      await t.tap(find.text('Guest DPI…'));
      // The DPI SimpleDialog builds on the frame after the popup pops.
      for (
        var i = 0;
        i < 12 && find.text('Monitor setup…').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.text('Monitor setup…'));
      await _drainVnc(t, rounds: 3);
    },
    // Same dialog but `xrandr` exits non-zero — the stderr lands in
    // the dialog's inline error line instead of the output list.
    '425_console_monitors_error': (t) async {
      await _drainVnc(t);
      await t.tap(find.byIcon(Icons.aspect_ratio));
      await t.pumpAndSettle();
      await t.tap(find.text('Guest DPI…'));
      for (
        var i = 0;
        i < 12 && find.text('Monitor setup…').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.text('Monitor setup…'));
      await _drainVnc(t, rounds: 3);
    },
    // Console scaling popup — the five ConsoleScaleMode items plus the
    // 'Device pixels' section header over the live framebuffer.
    '388_console_scale_menu': (t) async {
      await _drainVnc(t);
      await t.tap(find.byTooltip('Console scaling'));
      await t.pumpAndSettle();
    },
    // 'Manual zoom' selection shows the floating zoom controls
    // (Zoom out · 100% · Zoom in) over the framebuffer.
    '389_console_manual_zoom': (t) async {
      await _drainVnc(t);
      await t.tap(find.byTooltip('Console scaling'));
      await t.pumpAndSettle();
      await t.tap(find.text('Manual zoom'));
      await _drainVnc(t, rounds: 3);
    },
    // Keyboard grab — the 'Keyboard captured — Ctrl+Alt+G to release'
    // chip over the framebuffer, toolbar button in selected state.
    '390_console_grab': (t) async {
      await _drainVnc(t);
      await t.tap(find.byTooltip('Capture keyboard input'));
      await _drainVnc(t, rounds: 3);
    },
    // RFB server accepts then drops the socket — the first connect
    // fails, _everConnected stays false and the 'Waiting for the
    // display to come up…' + Cancel banner (QG-006 'starting' branch)
    // holds through the retry window instead of falling to screendump.
    '391_console_waiting': _drainVnc,
    // MET-03 history replay: the sampler loads
    // .thumbnails/<vm>.conf.metrics.jsonl and, with the VM stopped
    // (no vmStats), replays it as last-known data — every tile shows
    // a real sparkline + 'last · max · min over 3 min' footer.
    '393_monitor_metrics': _seedMonitorMetrics,
    // 'Export metrics' popup on the populated card — Export CSV /
    // Export JSON rows.
    '413_monitor_export_menu': (t) async {
      await _seedMonitorMetrics(t);
      await t.tap(find.byTooltip('Export metrics'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Activity 'Type' filter menu — the ~15 OperationKind rows
    // (229 covers the time menu only).
    '414_activity_kind_menu': (t) async {
      seedActivity(t, ActivityPage);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Filter by type'));
    },
    // Activity 'Machine' filter menu — gated on >1 target among
    // finished entries, so an extra completed op lands on debian-12
    // (seedActivity's debian clone is still active — not in `all`).
    '415_activity_target_menu': (t) async {
      seedActivity(t, ActivityPage);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.stop,
          'debian-12',
          at: DateTime(2026, 11, 3, 9, 30),
        ),
        const OperationState.succeeded(null),
        at: DateTime(2026, 11, 3, 9, 32),
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Filter by machine'));
    },
    // '_favorite' tag → filled star on the row; 'Favourites' chip
    // filters the list down to just it.
    '416_manager_favourites': (t) async {
      await t.tap(find.text('Favourites'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // VM→collection drag & drop is covered by 654 (completed drop)
    // and 655 (mid-drag target highlight) — there is no
    // reorder-within-list surface in the app.

    // Recording armed: the toolbar shows the red stop icon + the pause
    // toggle (frame count lives in the tooltip, not the pixels).
    '234_console_record': (t) async {
      await _drainVnc(t);
      await t.tap(find.byIcon(Icons.fiber_manual_record));
      await _drainVnc(t, rounds: 3);
    },
    // Stop → save — with the ffmpeg stub the format picker shows first.
    '235_record_format': (t) async {
      await _drainVnc(t);
      await t.tap(find.byIcon(Icons.fiber_manual_record));
      await _drainVnc(t, rounds: 5);
      await t.tap(find.byIcon(Icons.stop_circle));
      await _drainVnc(t, rounds: 2);
    },
    // No ffmpeg on this host → stop goes straight to the destination
    // picker ('VM folder — auto-rotates' / 'Choose location…').
    '236_record_dest': (t) async {
      await _drainVnc(t);
      await t.tap(find.byIcon(Icons.fiber_manual_record));
      await _drainVnc(t, rounds: 5);
      await t.tap(find.byIcon(Icons.stop_circle));
      await _drainVnc(t, rounds: 2);
    },
    '237_record_saved': (t) async {
      await _drainVnc(t);
      await t.tap(find.byIcon(Icons.fiber_manual_record));
      await _drainVnc(t, rounds: 5);
      await t.tap(find.byIcon(Icons.stop_circle));
      await _drainVnc(t, rounds: 2);
      await t.tap(find.text('Choose location…'));
      await _drainVnc(t, rounds: 3);
    },
    // desktop_drop's channel events reach the DropTarget callbacks —
    // 'entered' paints the drop affordance over the live console.
    '238_console_drop_overlay': (t) async {
      await _drainVnc(t);
      File('${_assetDir.path}/drop-note.txt').writeAsStringSync('drop me');
      await _fireDropEvent(t, 'entered', [500.0, 300.0]);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    '239_console_drop_dest': (t) async {
      await _drainVnc(t);
      File('${_assetDir.path}/drop-note.txt').writeAsStringSync('drop me');
      await _fireDropEvent(t, 'entered', [500.0, 300.0]);
      await _fireDropEvent(t, 'performOperation_linux', [
        'file://${_assetDir.path}/drop-note.txt\n',
        [500.0, 300.0],
      ]);
      await t.pumpAndSettle();
    },

    // --- AppShell quit interception (window_manager close event) -----
    '240_quit_confirm': (t) async {
      await _injectWindowEvent(t, 'close');
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '241_quit_saving': (t) async {
      await _injectWindowEvent(t, 'close');
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Suspend & quit'));
    },

    // --- FilePicker-gated flows (FakeFilePicker platform) ------------
    '242_report_saved': (t) async {
      await settingsTile('Quickemu report')(t);
      for (
        var i = 0;
        i < 12 && find.text('Save report').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // saveFile writes the bytes for real — the snackbar only fires
      // once that IO completes, which needs a real event-loop window.
      await t.runAsync(() async {
        await t.tap(find.text('Save report'));
        for (var i = 0; i < 6; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    '243_profile_saved': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      // The 400 ms auto-preview timer may still be pending — let it
      // fire and drain so `busy` clears before the tap.
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      await drainBusy(t);
      // saveFile + the TOML write are real IO — drain on the real loop.
      // The resolve-fail snackbar is still on screen — 'Profile saved'
      // would queue behind its 4 s dwell, so dismiss it first.
      ScaffoldMessenger.of(t.element(find.byType(AutomationPage)))
          .hideCurrentSnackBar();
      await t.pump();
      await t.runAsync(() async {
        await t.tap(find.text('Export'));
        for (var i = 0; i < 6; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    '244_history_saved': (t) async {
      seedActivity(t, ActivityPage);
      await t.pump();
      await t.runAsync(() async {
        await t.tap(find.byTooltip('Export history'));
        for (var i = 0; i < 6; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    // ORG-03 custom thumbnail: the picked PNG is copied to
    // .thumbnails/<vm>.custom.png and the row re-renders with it.
    '245_thumb_picked': (t) async {
      // A real app asset guarantees the provider's codec accepts it.
      File('${_assetDir.path}/custom-thumb.png').writeAsBytesSync(
        File('assets/resources/quickgui_256.png').readAsBytesSync(),
      );
      // The .custom.png lands in the shared VM pool — other Manager
      // captures would render it too, so it must not outlive the test.
      addTearDown(
        () =>
            File('${_vmDir.path}/.thumbnails/debian-12.custom.png')
                .deleteSync(),
      );
      await menuItem('Custom thumbnail…')(t);
      // The provider re-decodes through the real image codec — the
      // emit lands on the real loop, so interleave pumps inside.
      for (var round = 0; round < 4; round++) {
        await t.pump(const Duration(milliseconds: 50));
        await t.runAsync(() async {
          for (var i = 0; i < 4; i++) {
            await t.pump();
            await Future<void>.delayed(const Duration(milliseconds: 150));
          }
        });
      }
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },

    // --- Keyring / secret-store paths (fake SecretStore) -------------
    '246_keyring_backup': (t) async {
      File('${_vmDir.path}/debian-12/disk.qcow2.key')
          .writeAsStringSync('s3kr3t\n');
      await menuItem('Security (Secure Boot · TPM)')(t);
      // The key file is read with real async IO before the store call.
      await t.runAsync(() async {
        await t.tap(find.text('Back up key to keyring'));
        for (var i = 0; i < 10; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    '247_keyring_restore': (t) async {
      File('${_vmDir.path}/debian-12.conf')
          .writeAsStringSync('disk_encrypt="luks"\n', mode: FileMode.append);
      await menuItem('Security (Secure Boot · TPM)')(t);
      await t.runAsync(() async {
        await t.tap(find.text('Restore key from keyring'));
        for (var i = 0; i < 10; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    '248_keyring_miss': (t) async {
      File('${_vmDir.path}/debian-12.conf')
          .writeAsStringSync('disk_encrypt="luks"\n', mode: FileMode.append);
      await menuItem('Security (Secure Boot · TPM)')(t);
      await t.runAsync(() async {
        await t.tap(find.text('Restore key from keyring'));
        for (var i = 0; i < 10; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    // Stored-SSH-password state — the probe hits the fake keyring and
    // the dialog shows the 'Password (saved)' hint + clear row.
    '249_ssh_keyring': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Refresh ports'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Connect with SSH'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '250_identity_picked': (t) async {
      File('${_assetDir.path}/id_ed25519').writeAsStringSync('fake-key');
      await vmTab('Console')(t);
      await t.tap(find.text('Refresh ports'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Connect with SSH'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Browse'));
    },

    // --- AI CLI API keys dialog — backend label per store kind -------
    '251_api_keys_keyring': (t) async {
      await settingsTile('AI CLI API keys')(t);
      // ~25 keyring lookups resolve before the dialog mounts — drain
      // real-async windows until the AlertDialog lands (252 pattern).
      for (
        var i = 0;
        i < 12 && find.byType(AlertDialog).evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump();
      }
      // KIOSK_URL is the seeded keyring hit — its row sits below the
      // fold, so scroll the dialog list until the 'Configured — type
      // to replace' helper text is actually on screen.
      await t.scrollUntilVisible(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Configured — type to replace'),
        ),
        150,
        scrollable: find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The file-vault backend's `available()` creates the vault dir with
    // real async IO — the dialog open awaits it, so drain the real
    // loop until the AlertDialog lands.
    '252_api_keys_file': (t) async {
      await settingsTile('AI CLI API keys')(t);
      for (
        var i = 0;
        i < 12 && find.byType(AlertDialog).evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump();
      }
      await t.pump();
    },
    '253_api_keys_none': settingsTile('AI CLI API keys'),

    // --- Guest files pull to a picked destination --------------------
    '254_guest_files_pull': (t) async {
      await menuItem('Guest files…')(t);
      // Rows arrive via the guestExec ls envelope — poll until the
      // file lands, then its tap pulls it to the picked directory.
      for (var i = 0; i < 12 && find.text('boot.log').evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('boot.log'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // ------------------------------------------------------------------
    // Sweep leftovers — dialog secondary actions, revalidation refusals,
    // rotation/pull variants and CreatePage drops.
    // ------------------------------------------------------------------
    '255_ssh_config_written': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Refresh ports'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Connect with SSH'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save to SSH config'),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '256_ssh_test_ok': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Refresh ports'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Connect with SSH'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Test'),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The backup button only renders while the LUKS key file exists —
    // available() then reports no backend → 'System keyring
    // unavailable' (the file is never read in that path).
    '257_keyring_unavailable': (t) async {
      File('${_vmDir.path}/debian-12/disk.qcow2.key')
          .writeAsStringSync('s3kr3t\n');
      await menuItem('Security (Secure Boot · TPM)')(t);
      await t.tap(find.text('Back up key to keyring'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Regenerate certificates' needs hasTls && tcpAccess — conf flags
    // plus an existing server-cert.pem under <confdir>/tls.
    '258_tls_revoked': (t) async {
      File('${_vmDir.path}/debian-12.conf').writeAsStringSync(
        'spice_tls="on"\naccess="remote"\n',
        mode: FileMode.append,
      );
      Directory('${_vmDir.path}/tls').createSync();
      File('${_vmDir.path}/tls/server-cert.pem').writeAsStringSync('cert');
      await menuItem('Security (Secure Boot · TPM)')(t);
      await t.tap(find.text('Regenerate certificates'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Regenerate'),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '259_output_copy': (t) async {
      await menuItem('Check VM')(t);
      // The Manager renders the output in a QDialog ('Command
      // output'), not an AlertDialog — the 'Copy' TextButton calls
      // copyTextToClipboard → 'Copied' snackbar.
      for (var i = 0; i < 12 && find.text('Copy').evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Copy'));
      // Clipboard.write is a platform channel call — drain it on the
      // real loop so the snackbar lands before rasterizing.
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pump();
    },
    // QGUI-X-004: the registry says 'stopped' but the live pid file
    // makes the fresh probe 'running' — the action is refused and the
    // snackbar reports the divergence.
    '260_state_diverged': (t) async {
      await menuItem('Start')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // DISP-07 'VM folder' destination — 11 seeded recordings against
    // keep=10 → the rotation prunes the 2 oldest. Recordings live in
    // the VM dir (<pool>/<vm>/recordings), one level below the conf.
    '262_record_rotated': (t) async {
      final recDir = Directory('${_vmDir.path}/ubuntu-24.04/recordings')
        ..createSync();
      for (var i = 0; i < 11; i++) {
        File('${recDir.path}/old-$i.gif')
          ..writeAsBytesSync(const [0x47, 0x49, 0x46])
          ..setLastModifiedSync(DateTime(2020, 1, i + 1));
      }
      addTearDown(() => recDir.deleteSync(recursive: true));
      await _drainVnc(t);
      await t.tap(find.byIcon(Icons.fiber_manual_record));
      await _drainVnc(t, rounds: 5);
      await t.tap(find.byIcon(Icons.stop_circle));
      await _drainVnc(t, rounds: 2);
      await t.tap(find.text('VM folder — auto-rotates, keeps last 10'));
      // The .gif write + rotation are real async file IO.
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Two selected files, first transfer throws — 'Saved 1, failed: 1'
    // (254 covers the clean save).
    '263_guest_pull_partial': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 12 && find.text('boot.log').evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Entries render in ls order — the two plain files are the last
      // checkboxes (bin/ etc/ home/ root/ boot.log notes.txt).
      await t.tap(find.byType(Checkbox).at(4));
      await t.tap(find.byType(Checkbox).at(5));
      await t.pump();
      await t.tap(find.text('Download 2 selected'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // CreatePage DropTarget — the conf is copied into the working dir
    // (real async IO), the archive goes to `quickemu --import` and the
    // .txt is rejected outright.
    '264_drop_conf_added': (t) async {
      File('${_assetDir.path}/dropped-vm.conf')
          .writeAsStringSync('guest_os="linux"\n');
      await _fireDropEvent(t, 'entered', [400.0, 300.0]);
      await _fireDropEvent(t, 'performOperation_linux', [
        'file://${_assetDir.path}/dropped-vm.conf\n',
        [400.0, 300.0],
      ]);
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      addTearDown(() => File('${_vmDir.path}/dropped-vm.conf').deleteSync());
    },
    '265_drop_unsupported': (t) async {
      await _fireDropEvent(t, 'entered', [400.0, 300.0]);
      await _fireDropEvent(t, 'performOperation_linux', [
        'file:///tmp/readme.txt\n',
        [400.0, 300.0],
      ]);
      await t.pumpAndSettle();
    },
    // 1011 — 'image' dropKind arm: an .iso drop routes to
    // importImageFile → the validated VM-name dialog opens pre-filled
    // with the file's basename (264/265/266 own conf/unsupported/
    // archive).
    '1011_drop_image': (t) async {
      File('${_assetDir.path}/alpine-virt.iso')
          .writeAsBytesSync(List.filled(64, 0));
      await _fireDropEvent(t, 'entered', [400.0, 300.0]);
      await _fireDropEvent(t, 'performOperation_linux', [
        'file://${_assetDir.path}/alpine-virt.iso\n',
        [400.0, 300.0],
      ]);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '266_drop_imported': (t) async {
      await _fireDropEvent(t, 'entered', [400.0, 300.0]);
      await _fireDropEvent(t, 'performOperation_linux', [
        'file:///tmp/vm-export.tar.gz\n',
        [400.0, 300.0],
      ]);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // STO-10 — the monitor card lives on the Overview tab; a sample
    // reporting blockIoErrors paints the 'Disk I/O error' ActionChip
    // and tapping it reconnects. The metrics JSONL the sampler appends
    // would leak into later captures — tear it down.
    '267_monitor_ioerr': (t) async {
      addTearDown(
        () =>
            File('${_vmDir.path}/.thumbnails/ubuntu-24.04.conf.metrics.jsonl')
                .deleteSync(),
      );
      for (
        var i = 0;
        i < 25 && find.text('Disk I/O error').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Stop on the error chip itself — tapping it runs
      // _reconnectDisks and lands on 322's post-reconnect snackbar.
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '268_ssh_copy_cmd': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Refresh ports'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Connect with SSH'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Copy command'),
        ),
      );
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pump();
    },

    // ------------------------------------------------------------------
    // Failure variants of the dialog secondary actions plus the serial
    // console's connected state.
    // ------------------------------------------------------------------
    // probeSsh → non-zero → the refused inline verdict replaces the
    // accepted one from 256.
    '269_ssh_test_refused': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Refresh ports'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Connect with SSH'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Test'),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // sshConfig → exit 1 → 'ssh-config failed' snackbar (255's success
    // counterpart).
    '270_ssh_config_failed': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Refresh ports'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Connect with SSH'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save to SSH config'),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // reconnectDisks → exit 1 → 'Reconnect failed — the endpoint may
    // still be down' (267's success counterpart).
    '272_monitor_reconnect_fail': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
      await t.tap(find.text('Disk I/O error'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Guest-files 'Upload here' — one of two pushes throws → the
    // dialog's inline error line reports the failed count.
    '273_guest_upload_fail': (t) async {
      File('${_assetDir.path}/drop-1.txt').writeAsStringSync('one');
      File('${_assetDir.path}/drop-2.txt').writeAsStringSync('two');
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 12 && find.text('boot.log').evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // 'Upload here' only renders in write mode — opt in like 134.
      await t.tap(find.byTooltip('Read-only — enable write mode'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Enable'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Upload here'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Console drop → 'Send' — first of two transfers throws →
    // 'Sent 1, failed: …'.
    '274_console_send_fail': (t) async {
      await _drainVnc(t);
      File('${_assetDir.path}/drop-1.txt').writeAsStringSync('one');
      File('${_assetDir.path}/drop-2.txt').writeAsStringSync('two');
      await _fireDropEvent(t, 'entered', [500.0, 300.0]);
      final uris =
          'file://${_assetDir.path}/drop-1.txt\n'
          'file://${_assetDir.path}/drop-2.txt\n';
      await _fireDropEvent(t, 'performOperation_linux', [
        uris,
        [500.0, 300.0],
      ]);
      await t.pumpAndSettle();
      await t.tap(find.text('Send'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Offline-disk extract — first of two pulls exits 1 →
    // 'Saved 1, failed: 1'.
    '275_offline_pull_partial': (t) async {
      await menuItem('Browse disk (offline)…')(t);
      for (var i = 0; i < 12 && find.byType(Checkbox).evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(Checkbox).first);
      await t.tap(find.byType(Checkbox).at(1));
      await t.pump();
      await t.tap(find.text('Extract 2 selected'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Conflict dialog → 'Save a copy' → FilePicker.saveFile +
    // writeAtomic → 'Local copy saved to {0}'.
    '276_conf_copy_saved': (t) async {
      await openConfigEditor(t);
      File('${_vmDir.path}/debian-12.conf').writeAsStringSync(
        'guest_os="linux"\ndisk_img="debian-12/disk.qcow2"\nram="1G"\n',
      );
      await t.enterText(
        find.descendant(
          of: find.byType(LinedTextField),
          matching: find.byType(EditableText),
        ),
        'ram="8G"\n',
      );
      await t.tap(find.text('Save'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Save a copy'));
      // saveFile's byte write + writeAtomic are real async file IO —
      // interleave runAsync windows with pumps until the snackbar lands.
      for (
        var i = 0;
        i < 10 && find.textContaining('Local copy saved').evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // secret-tool store exits 1 → 'Keyring backup failed' (246's
    // success counterpart).
    '277_keyring_backup_fail': (t) async {
      File('${_vmDir.path}/debian-12/disk.qcow2.key')
          .writeAsStringSync('s3kr3t\n');
      await menuItem('Security (Secure Boot · TPM)')(t);
      await t.tap(find.text('Back up key to keyring'));
      // secret-tool store's piped stdin/exit lands via real IO.
      for (
        var i = 0;
        i < 10 &&
            find.textContaining('Keyring backup failed').evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Copy as Markdown' → 'Report copied' snackbar as the dialog pops.
    '278_report_copied': (t) async {
      await t.tap(find.byIcon(Icons.bug_report_outlined));
      for (
        var i = 0;
        i < 8 && find.text('Review diagnostics').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Step 0 → step 1, where the copy/save/issue buttons live.
      await t.tap(find.text('Review diagnostics'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Copy as Markdown'));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pump();
    },
    // DISP-10 live variant — a real unix socket at <vmdir>/.s/serial
    // plus a seeded scrollback log → 'Connected — N line(s)' and the
    // enabled input row.
    '279_serial_live': (t) async {
      final sdir = Directory('${_vmDir.path}/debian-12/.s')..createSync();
      File(
        '${_vmDir.path}/debian-12/serial.log',
      ).writeAsStringSync('kernel: Linux debian-12 booting\nlogin: debian\n');
      ServerSocket? server;
      await t.runAsync(() async {
        server = await ServerSocket.bind(
          InternetAddress(
            '${sdir.path}/serial',
            type: InternetAddressType.unix,
          ),
          0,
        );
        server!.listen((s) {
          s.add('systemd[1]: Reached target Multi-User System.\n'.codeUnits);
        });
      });
      addTearDown(() async {
        await server?.close();
        sdir.deleteSync(recursive: true);
      });
      await menuItem('Serial console')(t);
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 'Open as GitHub issue' → clipboard + xdg-open →
    // 'Report copied — paste it into the issue body'.
    '280_issue_copied': (t) async {
      await t.tap(find.byIcon(Icons.bug_report_outlined));
      for (
        var i = 0;
        i < 8 && find.text('Review diagnostics').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Review diagnostics'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Open as GitHub issue'));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pump();
    },
    // ------------------------------------------------------------------
    // Final sweep — shell-level warning card, clone live-validation,
    // remaining pull/send variants, update-error body, health card and
    // a cancelled guest pull.
    // ------------------------------------------------------------------
    // AppShell's DependencyWarning — a required preflight item missing
    // makes the error-container card appear with the named gap.
    '281_dep_warning': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Clone dialog live validation — the name is taken so the field
    // shows the red error icon and the Clone action stays disabled.
    '282_clone_name_exists': (t) async {
      await menuItem('Clone')(t);
      for (
        var i = 0;
        i < 6 && find.byType(TextFormField).evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextFormField).last, 'debian-12');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Console drop → 'Send' — both transfers succeed →
    // 'Sent 2 file(s) to /tmp/'.
    '283_console_send_ok': (t) async {
      await _drainVnc(t);
      File('${_assetDir.path}/drop-1.txt').writeAsStringSync('one');
      File('${_assetDir.path}/drop-2.txt').writeAsStringSync('two');
      await _fireDropEvent(t, 'entered', [500.0, 300.0]);
      final uris =
          'file://${_assetDir.path}/drop-1.txt\n'
          'file://${_assetDir.path}/drop-2.txt\n';
      await _fireDropEvent(t, 'performOperation_linux', [
        uris,
        [500.0, 300.0],
      ]);
      await t.pumpAndSettle();
      await t.tap(find.text('Send'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Pull onto an existing local file → 'Overwrite notes.txt?'
    // confirm with Skip/Overwrite actions.
    '285_guest_overwrite_ask': (t) async {
      // Dedicated pull dir — seeding pull-dest/notes.txt instead
      // would trip the same existsSync overwrite prompt in 263/289's
      // pulls into the shared pull-dest.
      Directory('${_assetDir.path}/pull-dest-ow').createSync(recursive: true);
      File('${_assetDir.path}/pull-dest-ow/notes.txt')
          .writeAsStringSync('local copy');
      await menuItem('Guest files…')(t);
      for (
        var i = 0;
        i < 12 && find.text('notes.txt').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('notes.txt'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Offline-disk extract — single file, clean pull →
    // 'Saved to {0}'.
    '286_offline_pull_ok': (t) async {
      await menuItem('Browse disk (offline)…')(t);
      for (var i = 0; i < 12 && find.byType(Checkbox).evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(Checkbox).first);
      await t.pump();
      await t.tap(find.text('Extract 1 selected'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Update dialog — the release check answers a 'connection'
    // failure → friendly error text + Retry + releases-page actions.
    '287_update_check_error': (t) async {
      await settingsItem('Check for updates')(t);
      // The seeded ReleaseCheck future resolves immediately but the
      // dialog's StatefulBuilder needs a settle cycle per stage.
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 967-972 — the remaining _updateErrorText arms: each errorKind
    // maps to its own friendly string in the same dialog body (287
    // owns 'connection').
    for (final id in [
      '967_update_error_timeout',
      '968_update_error_tls',
      '969_update_error_service',
      '970_update_error_rejected',
      '971_update_error_response',
      '972_update_error_unknown',
    ])
      id: (t) async {
        await settingsItem('Check for updates')(t);
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      },
    // VmPage Overview health card — the seeded events.jsonl counts
    // crash/failed journal entries → 'N journal event(s) need
    // attention (24 h)' warn row.
    '288_health_degraded': (t) async {
      File('${_vmDir.path}/debian-12/debian-12.events.jsonl').writeAsStringSync(
        '{"seq":1,"event":"vm.crashed","vm":"debian-12"}\n'
        '{"seq":2,"event":"snapshot.failed","vm":"debian-12"}\n'
        '{"seq":3,"event":"vm.stale","vm":"debian-12"}\n',
      );
      // The journal leaks a degraded badge onto debian-12 rows in
      // every later capture — remove it once this one is shot.
      addTearDown(
        () =>
            File('${_vmDir.path}/debian-12/debian-12.events.jsonl')
                .deleteSync(),
      );
      // The provider already resolved to 0 while the journal was
      // absent — refresh it now the file exists, then drain the real
      // file IO until the count lands.
      ProviderScope.containerOf(t.element(find.byType(VmPage)))
          .refresh(vmRecentIssuesProvider('debian-12'));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Two-file guest pull — the first xfer resolves slowly
    // (guestXferDelay) so the progress row's Cancel lands before the
    // second starts → 'Cancelled — 1 file(s) saved to …'.
    '289_guest_pull_cancel': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 12 && find.text('boot.log').evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Rows: bin/ etc/ home/ root/ boot.log notes.txt — select the
      // two files via their row checkboxes.
      await t.tap(find.byType(Checkbox).at(4));
      await t.tap(find.byType(Checkbox).at(5));
      await t.pump();
      await t.tap(find.text('Download 2 selected'));
      // Let the first transfer's delay run inside the fake zone, then
      // hit Cancel while the second pullOne is still queued.
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Cancel'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Manager ⋯ → 'Configuration history' — QDialog listing the seeded
    // .audit.log trail plus the '.bak' backup count footer.
    '290_conf_history': (t) async {
      File('${_vmDir.path}/debian-12.conf.audit.log').writeAsStringSync(
        '2026-11-01T09:12:03.000Z\tram\t"4G" -> "8G"\n'
        '2026-11-01T09:12:05.000Z\tcpu_cores\t(unset) -> "4"\n',
      );
      File('${_vmDir.path}/debian-12.conf.bak').writeAsStringSync(
        'guest_os="linux"\ndisk_img="debian-12/disk.qcow2"\nram="4G"\n',
      );
      addTearDown(() {
        File('${_vmDir.path}/debian-12.conf.audit.log').deleteSync();
        File('${_vmDir.path}/debian-12.conf.bak').deleteSync();
      });
      await menuItem('Configuration history')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Toolbar 'Collection' action → 'New collection' free-text dialog,
    // shown with a nested 'a/b' path typed in.
    '291_new_collection': (t) async {
      await t.tap(find.byIcon(Icons.create_new_folder_outlined));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'work/prod',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Add custom check' → name clash against a declared default check
    // → 'A check named "hostname" already exists'.
    '292_automation_check_dup': (t) async {
      await pickOsVersion()(t);
      await t.tap(find.text('Add custom check'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .at(0),
        'hostname',
      );
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .at(1),
        'true',
      );
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Add'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Add custom check' → type 'preset' → 'basic' expands to names the
    // declared set already carries → '"basic" also generates
    // "vm-running" — uncheck it first'.
    '293_automation_preset_clash': (t) async {
      await pickOsVersion()(t);
      await t.tap(find.text('Add custom check'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(DropdownButton<String>),
            )
            .first,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The type menu is taller than the viewport — 'preset' sits at
      // the bottom, so drag the menu's ListView until it inflates.
      for (
        var i = 0;
        i < 12 &&
            find
                .widgetWithText(DropdownMenuItem<String>, 'preset')
                .evaluate()
                .isEmpty;
        i++
      ) {
        await t.drag(find.byType(Scrollable).last, const Offset(0, -200));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.scrollUntilVisible(
        find.widgetWithText(DropdownMenuItem<String>, 'preset'),
        -150,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(
        find.widgetWithText(DropdownMenuItem<String>, 'preset'),
        warnIfMissed: false,
      );
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Add'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Custom post-install check' → Type 'manual' — the human-review
    // variant: a single multiline 'Instructions (human review —
    // never executed)' field instead of command/expect pairs.
    '756_check_type_manual': (t) => openCheckDialog(t, 'manual'),
    // Type 'metric' — Metric/Op/Threshold tri-field row (the richest
    // type-specific layout in the dialog).
    '757_check_type_metric': (t) => openCheckDialog(t, 'metric'),
    // Type 'service' — Service name + Expected state dropdown pair.
    '758_check_type_service': (t) => openCheckDialog(t, 'service'),
    // Type 'derive' — Archetype dropdown + conditional fields
    // (web-service port/probe, mount mountpoint) + explainer text.
    '759_check_type_derive': (t) => openCheckDialog(t, 'derive'),
    // Check dialog issues banner — a negative 'Timeout s' feeds
    // checkCompatibilityIssues → 'timeout_sec -1 is negative' in the
    // errorContainer banner and disables 'Add' live.
    '760_check_issues_banner': (t) async {
      await openCheckDialog(t, 'command');
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .at(0),
        'docker-running',
      );
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .at(1),
        'systemctl is-active docker',
      );
      await t.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextField, 'Timeout s'),
        ),
        '-1',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The issues banner is the last row of the dialog's
      // SingleChildScrollView — below the fold until scrolled to.
      await t.ensureVisible(find.text('timeout_sec -1 is negative'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Type 'derive' + Archetype 'mount' — the Mountpoint conditional
    // field (502 covers web-service's port/probe row, 759 the bare
    // 'tool' archetype; service/daemon add no fields).
    '761_check_derive_mount': (t) async {
      await openCheckDialog(t, 'derive');
      // Tree order after derive: [Type, Archetype, Severity, …].
      await t.tap(find.byType(DropdownButtonFormField<String>).at(1));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      await t.tap(
        find.widgetWithText(DropdownMenuItem<String>, 'mount'),
        warnIfMissed: false,
      );
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Type 'version' — Binary + Op dropdown + 'Version (e.g. 20.10)'.
    '762_check_type_version': (t) => openCheckDialog(t, 'version'),
    // Type 'sysctl' — 'Kernel knob (sysctl -n)' + expected value.
    '763_check_type_sysctl': (t) => openCheckDialog(t, 'sysctl'),
    // Type 'log' — Journal unit + window seconds + explainer text.
    '764_check_type_log': (t) => openCheckDialog(t, 'log'),
    // Remaining type-field layouts — one golden each so every
    // _typeFields() branch has visual coverage.
    '765_check_type_file': (t) => openCheckDialog(t, 'file'),
    '766_check_type_port': (t) => openCheckDialog(t, 'port'),
    '767_check_type_http': (t) => openCheckDialog(t, 'http'),
    '768_check_type_package': (t) => openCheckDialog(t, 'package'),
    '769_check_type_process': (t) => openCheckDialog(t, 'process'),
    '770_check_type_tcp': (t) => openCheckDialog(t, 'tcp'),
    '771_check_type_qmp': (t) => openCheckDialog(t, 'qmp'),
    '772_check_type_qmp_probe': (t) => openCheckDialog(t, 'qmp-probe'),
    '773_check_type_proc': (t) => openCheckDialog(t, 'proc'),
    '774_check_type_snapshot': (t) => openCheckDialog(t, 'snapshot'),
    '775_check_type_manifest': (t) => openCheckDialog(t, 'manifest'),
    '776_check_type_binary': (t) => openCheckDialog(t, 'binary'),
    '777_check_type_mount': (t) => openCheckDialog(t, 'mount'),
    '778_check_type_listener': (t) => openCheckDialog(t, 'listener'),
    '779_check_type_dns': (t) => openCheckDialog(t, 'dns'),
    // 'Post-install checks' section — preset ChoiceChips + the
    // OS-generated default FilterChips + 'Add custom check'. Sits
    // between the impact note and the advanced tile, below the fold
    // of every earlier automation golden.
    '780_checks_chips_section': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.scrollUntilVisible(
        find.text('Post-install checks'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same section after adding a custom check — the InputChip with
    // its delete affordance joins the Wrap (AUT-VER-002).
    '781_checks_custom_chip': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Add custom check'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .at(0),
        'docker-running',
      );
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .at(1),
        'systemctl is-active docker',
      );
      // Rebuild so 'Add' re-evaluates _fieldsValid — tapping before
      // the pump hits the still-disabled button from the empty state.
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Add'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.scrollUntilVisible(
        find.text('docker-running'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Settings → 'Backend version' row → on-demand contract check →
    // 'Contract schema 1 — fully supported by this build.'
    '294_backend_compat_ok': (t) async {
      await settingsTile('Backend version')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same check with a fake reporting schema 9 → '…is not supported
    // by this build (expected 1)'.
    '295_backend_compat_bad': (t) async {
      await settingsTile('Backend version')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Diagnostics Plugins section (seeded plugin) → 'Run' →
    // 'Run quickemu-plugin-screenoff' args dialog.
    '296_plugin_run': (t) async {
      final scrollable = find.byType(Scrollable).first;
      // The report ListView inflates lazily — drag until the Plugins
      // section (near the bottom) has a built row.
      for (
        var i = 0;
        i < 30 && find.text('quickemu-plugin-screenoff').evaluate().isEmpty;
        i++
      ) {
        await t.drag(scrollable, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.scrollUntilVisible(
        find.text('quickemu-plugin-screenoff'),
        -300,
        scrollable: scrollable,
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Run').last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Manager ⋯ → 'Lock with PIN' → 'Lock debian-12' two-field dialog
    // with mismatched PINs → 'PINs do not match'.
    '297_vm_lock_pin': (t) async {
      await menuItem('Lock with PIN')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      await t.enterText(fields.at(0), '1234');
      await t.enterText(fields.at(1), '9999');
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'OK'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Locked VM → ⋯ → 'Unlock (PIN)' → wrong PIN → 'Wrong PIN' error
    // under the field (verify keeps the dialog open).
    '298_vm_unlock_wrong': (t) async {
      await menuItem('Unlock (PIN)')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextFormField),
        ),
        '0000',
      );
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'OK'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Snapshot policy dialog → 'Disable policy' → writes
    // snapshot_auto=off → 'Snapshot policy disabled'.
    '299_policy_disabled': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byTooltip('More snapshot actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Configure snapshot policy…'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Disable policy'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // QEMU chord chips on the console toolbar — 'ctrl-alt-delete' is
    // system-level, so it asks first (QG-005).
    '300_chord_confirm': (t) async {
      await _drainVnc(t);
      await t.tap(find.widgetWithText(ActionChip, 'ctrl-alt-delete'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Clipboard paste into the guest — a multi-line clipboard asks
    // before typing N lines into the VM.
    '301_paste_lines': (t) async {
      _testClipboardText = 'apt update\napt upgrade -y';
      addTearDown(() => _testClipboardText = null);
      await _drainVnc(t);
      await t.tap(find.byIcon(Icons.paste));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Commands (0)' → 'Add command' → the inner 'Provisioning
    // command' form (name/run/as-user/platforms).
    '302_add_command': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Commands (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Commands (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Add command'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Extra users (0)' → 'Add user' → the 'Guest user' form with the
    // passwordless-sudo toggle.
    '303_add_user': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Extra users (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Extra users (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Add user'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Sysctl (0)' → 'Add parameter' → the 'Sysctl parameter' key/value
    // form.
    '304_add_sysctl': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Sysctl (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Sysctl (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Add parameter'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },

    // CLONE-01 commit-time race: the name validated while free, then a
    // same-named conf lands on disk and the 5 s refresh fold pulls it
    // into _currentVms before the tap — the snackbar (not the inline
    // field error 282 shows) is what fires.
    '305_clone_race_snack': (t) async {
      await menuItem('Clone')(t);
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find
            .descendant(
              of: find.byType(QDialog),
              matching: find.byType(TextField),
            )
            .first,
        'race-vm',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The machine materialises mid-dialog — the periodic inventory
      // refresh (Timer.periodic 5 s) folds it into _currentVms without
      // re-running the dialog's live validator.
      File(p.join(_vmDir.path, 'race-vm.conf'))
          .writeAsStringSync('guest_os="linux"\n');
      Directory(p.join(_vmDir.path, 'race-vm')).createSync();
      addTearDown(() {
        File(p.join(_vmDir.path, 'race-vm.conf')).deleteSync();
        Directory(p.join(_vmDir.path, 'race-vm')).deleteSync(recursive: true);
      });
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 1)),
        );
        await t.pump(const Duration(seconds: 1));
      }
      await t.tap(
        find.descendant(
          of: find.byType(QDialog),
          matching: find.widgetWithText(FilledButton, 'Clone'),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Files to copy into the guest' → 'Add file' — the Provision file
    // form (path + destination + permissions), counterpart of 302-304.
    '306_provision_file_form': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Files to copy (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Files to copy (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Add file'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Commands (0)' → 'Add command' — the Provisioning command editor:
    // typing a risky run-line paints the inline 'Risky pattern(s)' row.
    '399_provision_command_form': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Commands (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Commands (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Add command'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Field order: name, run, as-user — the run line triggers the
      // inline 'Risky pattern(s)' row.
      await t.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .at(1),
        'sudo rm -rf /var/cache/apt/*',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Extra users (0)' → 'Add user' — the 'Guest user' editor with the
    // 'Passwordless sudo' checkbox toggled on.
    '400_provision_user_form': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Extra users (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Extra users (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Add user'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await t.enterText(fields.at(0), 'deploy');
      await t.enterText(fields.at(1), '/bin/bash');
      await t.enterText(fields.at(2), 'docker, sudo');
      await t.tap(find.text('Passwordless sudo'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'All settings' → Advanced → 'Edit raw configuration' — the
    // mono-spaced raw .conf editor ('Edit VM: debian-12').
    '401_vm_raw_editor': (t) async {
      await menuItem('All settings')(t);
      await t.tap(
        find.descendant(
          of: find.byType(VmSettingsPage),
          matching: find.byType(Switch),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // 'Edit raw configuration' sits at the very tail of the lazy
      // ListView — drag the body list until it builds (75's pattern).
      for (var i = 0; i < 12; i++) {
        await t.dragFrom(const Offset(600, 400), const Offset(0, -700));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.text('Edit raw configuration'));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same editor with a key appended → 'Preview changes' → the
    // 'Pending changes' semantic-diff dialog (Added section).
    '402_vm_pending_changes': (t) async {
      await menuItem('All settings')(t);
      await t.tap(
        find.descendant(
          of: find.byType(VmSettingsPage),
          matching: find.byType(Switch),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      for (var i = 0; i < 12; i++) {
        await t.dragFrom(const Offset(600, 400), const Offset(0, -700));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.text('Edit raw configuration'));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
      final editor = find.descendant(
        of: find.byType(QDialog),
        matching: find.byType(TextField),
      );
      await t.enterText(
        editor.first,
        'guest_os="linux"\nram="4G"\ncpus="4"\nssh_port="2223"\n',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Preview changes'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Snapshots → tag typed + 'Include memory' on — quiesce unlocks,
    // the RAM-estimate note renders and 'Create snapshot' enables.
    '403_snapshot_create_options': (t) async {
      await menuItem('Snapshots')(t);
      // The dialog is a QDialog — scope the fields or the Manager's
      // search box behind it wins `.first`.
      final fields = find.descendant(
        of: find.byType(QDialog),
        matching: find.byType(TextField),
      );
      await t.enterText(fields.first, 'before-upgrade');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Include memory'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(fields.last, 'Golden before the 26.04 upgrade');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Internal re-apply confirm — 'on the installed guest' wording,
    // no vmDir arg (177 covers the discovered-run variant). Seeds a
    // completed run via the scripted proc + a real profile write.
    '307_reapply_internal': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["resolve","acquire-image","provision","seal"]}}',
        '{"seq":2,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":"/tmp/art"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Re-apply provisioning'));
      await t.tap(find.text('Re-apply provisioning'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // quickprovision missing from PATH — the AutomationPage body is
    // replaced by the EmptyState notice (gated by
    // automationAvailableProvider → false via the param).
    '308_provision_unavailable': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Windows pick without swtpm on PATH — the download pre-flight
    // stops at the TPM-emulator check and shows the Error dialog
    // before the customize sheet.
    '309_swtpm_missing': (t) async {
      await tapPick(t, 'Operating system');
      // 'Windows 11' sits below the fold of the lazy OS ListView on
      // the pushed OperatingSystemSelection page.
      for (
        var i = 0;
        i < 12 && tileTitled('Windows 11').evaluate().isEmpty;
        i++
      ) {
        await t.drag(find.byType(ListView).first, const Offset(0, -500));
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(tileTitled('Windows 11'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await tapPick(t, 'Version');
      await t.tap(find.widgetWithText(ListTile, '11'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Working directory not writable — the very first pre-flight gate
    // shows the Error dialog before any other check runs.
    '310_workdir_unwritable': (t) async {
      await pickOsVersion()(t);
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Bundled museum screenshots — the detail dialog's 'Load bundled
    // screenshots (N)' runs `quickget vom-shots` (faked stdout points
    // at a real PNG), then tapping the local strip opens the
    // fullscreen InteractiveViewer.
    '311_shot_viewer_local': (t) async {
      final shot = File(p.join(_assetDir.path, 'bundled-shot.png'))
        ..writeAsBytesSync(File('assets/images/logo.png').readAsBytesSync());
      final ref = ProviderScope.containerOf(
        t.element(find.byType(OptionSelection)),
      );
      (ref.read(
        backendProvider,
      ) as FakeVirtualizationBackend).lastActionResult = ProcResult(
        0,
        '{"shots": ["${shot.path}"]}\n',
        '',
      );
      await t.tap(find.byTooltip('Details'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.textContaining('Load bundled screenshots'));
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
      // The modal barrier is itself a GestureDetector — scope to the
      // strip's shot detector inside the dialog.
      await t.tap(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(GestureDetector),
            )
            .first,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Fullscreen toggle (QG-003) — the app bar drops away and the
    // 'F11 or Esc exits fullscreen' overlay shows while its 3-second
    // auto-hide timer is still armed. LabeledIconButton labels only
    // appear as tooltips.
    '312_console_fullscreen': (t) async {
      await _drainVnc(t);
      await t.tap(find.byTooltip('Fullscreen (F11)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Advanced (other keys)' — conf keys outside the fixed set get
    // their own section + rail entry once the app-bar Advanced switch
    // is on. backendSetup appends the keys before the page's initState
    // loadRaw reads the file. (The advancedConfig pref cannot seed
    // this — _advanced latches in initState before the async provider
    // resolves, so the switch is flipped for real.)
    '313_settings_extra_keys': (t) async {
      await t.tap(
        find.descendant(of: find.byType(AppBar), matching: find.byType(Switch)),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Drag the body list to the bottom — the jump chip's animated
      // scroll is timed against a section GlobalKey that may not be
      // built yet; coordinate drags land on the body Scrollable.
      for (var i = 0; i < 14; i++) {
        await t.dragFrom(const Offset(600, 400), const Offset(0, -700));
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Save-a-copy over an existing file — the conflict-resolution
    // dialog re-asks 'Overwrite {0}?' before writeAtomic replaces it.
    '314_copy_overwrite_ask': (t) async {
      await openConfigEditor(t);
      File('${_vmDir.path}/debian-12.conf').writeAsStringSync(
        'guest_os="linux"\ndisk_img="debian-12/disk.qcow2"\nram="1G"\n',
      );
      File('${_assetDir.path}/existing-copy.conf')
          .writeAsStringSync('guest_os="linux"\nram="16G"\n');
      addTearDown(
        () => File('${_assetDir.path}/existing-copy.conf').deleteSync(),
      );
      await t.enterText(
        find.descendant(
          of: find.byType(LinedTextField),
          matching: find.byType(EditableText),
        ),
        'ram="8G"\n',
      );
      await t.tap(find.text('Save'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Save a copy'));
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // check-json blocking probe — 'fail' status surfaces its reason in
    // the error dialog instead of a bare 'unavailable'.
    '315_image_unavailable': (t) async {
      await pickOsVersion()(t);
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // macOS CPU gate — missingMacosRequirements blocks the download
    // before check-json runs.
    '316_macos_cpu_missing': (t) async {
      await tapPick(t, 'Operating system');
      await t.tap(tileTitled('macOS'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await tapPick(t, 'Version');
      await t.tap(find.widgetWithText(ListTile, '15'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // STO-04: a non-primary pool target re-probes writability — the
    // extra pool denies writes, so the confirm surfaces 'Could not
    // write to the selected pool'.
    '317_pool_unwritable': (t) async {
      await pickOsVersion()(t);
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byWidgetPredicate(
            (w) =>
                w is DropdownButtonFormField<String> &&
                w.decoration.labelText == 'Destination pool',
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.textContaining(_extraPoolDir.path).last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Download').last);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Wizard _finish low-space gate — its own 'Only {0} is free'
    // confirm, distinct from the create page's.
    '318_wizard_low_space': (t) async {
      await t.tap(find.text('Continue').hitTestable());
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await pickOsVersion()(t);
      for (var i = 0; i < 3; i++) {
        await t.tap(find.text('Continue').hitTestable());
        for (var j = 0; j < 6; j++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      }
      await t.tap(find.text('Create').hitTestable());
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Wizard _finish unwritable gate — same first check as 310 but the
    // message lands in the wizard's own 'Error' dialog.
    '319_wizard_unwritable': (t) async {
      await t.tap(find.text('Continue').hitTestable());
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await pickOsVersion()(t);
      for (var i = 0; i < 3; i++) {
        await t.tap(find.text('Continue').hitTestable());
        for (var j = 0; j < 6; j++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      }
      await t.tap(find.text('Create').hitTestable());
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Console tab 'Guest addresses' — the guest agent answered with a
    // populated IPv4/IPv6 list (copy affordance per row).
    '320_guest_addresses': (t) async {
      await vmTab('Console')(t);
      for (
        var i = 0;
        i < 10 && find.text('Guest addresses').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same card, agent-missing branch — the install-and-enable hint
    // instead of a retry nudge.
    '321_guest_ip_agent_missing': (t) async {
      await vmTab('Console')(t);
      for (
        var i = 0;
        i < 10 && find.text('Guest addresses').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // noAddress branch — the agent answered but no address yet:
    // 'guest may still be booting' + the Refresh affordance.
    '370_guest_ip_booting': (t) async {
      await vmTab('Console')(t);
      for (
        var i = 0;
        i < 10 && find.text('Guest addresses').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // error branch — the query itself failed (not a QGA miss): the
    // ErrorRetryTile 'The address query failed — refresh to retry'.
    // The fake throws a StateError so Riverpod's default retry doesn't
    // park the provider at AsyncLoading-with-error for the backoff.
    '372_guest_ip_error': (t) async {
      await vmTab('Console')(t);
      for (
        var i = 0;
        i < 10 &&
            find
                .text('The address query failed — refresh to retry.')
                .evaluate()
                .isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Success twin of 272 — reconnectDisks exit 0 → 'Failed disks
    // reopened'.
    '322_monitor_reconnect_ok': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
      await t.tap(find.text('Disk I/O error'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // External-run card → 'Poll run status' asks the ops journal for
    // the live verdict → 'Run {0}: {1}'. Discovery runs real listRuns
    // IO — kick it and drain real event-loop windows like 177 does.
    '323_run_poll_status': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      await t.runAsync(() async {
        unawaited(
          ref
              .read(automationControllerProvider.notifier)
              .discoverRuns(_vmDir.path),
        );
        for (var i = 0; i < 40; i++) {
          await t.pump();
          if (ref.read(automationControllerProvider).externalRuns.isNotEmpty) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      });
      await t.pump();
      await t.scrollUntilVisible(
        find.byTooltip('Poll run status'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(find.byTooltip('Poll run status'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.byTooltip('Poll run status'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // SNAP-02 'Edit description' — showPlainTextDialog prefilled with
    // the snapshot's stored description.
    '324_snapshot_desc_dialog': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.notes).first);
      await t.pump();
    },
    // VomProbeTile on the overview — a `.vom-probe.json` written beside
    // the payload renders the 'Boot test' verdict card.
    '325_boot_test_badge': (t) async {
      for (
        var i = 0;
        i < 10 && find.text('Boot test').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 823-825 — the remaining VomProbeLevel colours: 325 covers 'ok'
    // (green check); info renders muted, warn orange, bad error-red —
    // each with its own verdict icon (hourglass/warning/error).
    // 956-961 — the verdict-label arms of vomProbeVerdictLabel: every
    // wire string maps to its own 'Boot test: …' subtitle (the two
    // info verdicts share the help icon, the warn/bad pairs share
    // icons — the label text is what differs).
    for (final id in [
      '823_boot_test_info',
      '824_boot_test_warn',
      '825_boot_test_bad',
      '956_boot_test_inconclusive',
      '957_boot_test_qemu_error',
      '958_boot_test_shutdown',
      '959_boot_test_no_media',
      '960_boot_test_not_downloaded',
      '961_boot_test_unrecognized',
    ])
      id: (t) async {
        for (
          var i = 0;
          i < 10 && find.text('Boot test').evaluate().isEmpty;
          i++
        ) {
          await t.pump(const Duration(milliseconds: 100));
        }
      },
    // SSH connect dialog with guest-agent addresses — the 'Guest
    // address' radio group + 'Guest SSH port' field only appear when
    // guestIpInfo reports live interfaces (85 covers localhost-only).
    '326_ssh_guest_addr': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Refresh ports'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Connect with SSH'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Operations tab with a live backend op — running state paints the
    // progress bar + 'Cancel operation' chip (33/83 show empty states).
    '327_op_running_cancel': (t) async {
      await vmTab('Operations')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Guest agent → 'Guest memory' — guestExec serves real `free -k`
    // output → parseFreeK → 'total: 8.0 GiB' key/value block.
    '328_guest_agent_mem': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Guest memory'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Guest agent → 'Guest processes' — `ps aux` → parsePsAux →
    // 'command (pid N): cpu · mem · user' rows.
    '329_guest_agent_ps': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Guest processes'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Guest agent read-verbs whose fake knobs (guestPingResult /
    // guestInfoResult / guestFreezeResult) existed but were never
    // wired — Ping/Info/Freeze-status rendered 'Unsupported' forever.
    '711_guest_agent_ping': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Ping'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '712_guest_agent_info': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Info'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '713_guest_agent_freeze_status': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Freeze status'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Run' — arbitrary guestExec rendered as 'exit N\n<stdout>'; the
    // canned envelope carries a realistic uname payload.
    '714_guest_agent_run': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).first, 'uname -a');
      // Drop focus before running — the dialog stays open, so a
      // focused field's cursor-blink timer would outlive the tree
      // ('Timer is still pending' at teardown). Tapping 'Run' does
      // not re-focus the field.
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      await t.tap(find.text('Run'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Check guest tools' — two sequential guestExec probes share the
    // canned envelope: pmPath parses stdout, the vdagent probe only
    // reads exitCode, so one seed feeds both.
    '715_guest_agent_check_tools': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Check guest tools'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Reboot' — the second _power confirm; 146 only goldens 'Guest
    // shutdown'. Same dialog shape, different interpolated action.
    '716_guest_agent_reboot': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Reboot'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 718 — past the 'Guest shutdown' confirm: guestPower resolves and
    // its stdout lands in the output area. Every prior power capture
    // (136/146/716) stops at the dialog, so this post-action state was
    // never golden'd.
    '718_guest_agent_power_done': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Shutdown'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Confirm'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 719 — es variant: translated menu label + Freeze-status button +
    // populated key:value output (data stays English — it's payload,
    // not UI chrome).
    '719_es_guest_agent': (t) async {
      await menuItem('Agente de invitado…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Estado de congelación'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Guest disks' — `df -kT` → parseDfKT → 'mount (fstype): used /
    // total — free' rows.
    '380_guest_disks': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Guest disks'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Windows twin of 328 — guest_os="windows" switches the mem verb
    // to Win32_OperatingSystem CSV → parseWinMemCsv rows. The ⋯ is on
    // windows-11's row (.last), not menuItem's .first.
    '382_guest_windows_mem': (t) async {
      File(p.join(_vmDir.path, 'windows-11.conf')).writeAsStringSync(
        'guest_os="windows"\n'
        'disk_img="windows-11/disk.qcow2"\n'
        'ram="8G"\n'
        'cpu_cores="8"\n'
        'disk_size="64G"\n'
        'boot="efi"\n'
        'display="spice"\n',
      );
      await t.tap(find.byIcon(Icons.more_vert).last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      var items = find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.text('Guest agent…'),
      );
      for (final sub in find.byType(SubmenuButton).evaluate().toList()) {
        if (items.evaluate().isNotEmpty) break;
        await t.tap(find.byWidget(sub.widget));
        await t.pumpAndSettle();
        items = find.descendant(
          of: find.byType(MenuItemButton),
          matching: find.text('Guest agent…'),
        );
      }
      await t.tap(items.last);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Guest memory'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Guest load' — `cat /proc/loadavg` → parseLoadavg → 1/5/15-min
    // + running/total processes rows.
    '381_guest_load': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Guest load'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // AUT-TOML-006 — literal password + risky command patterns paint
    // the errorContainer warnings banner while editing the profile.
    '330_toml_warnings': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Edit TOML'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'password="hunter2"\n[provision.commands]\n'
        'run="sudo rm -rf /tmp/x"\n',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Screenshots unavailable' — vom-shots answers with paths that
    // don't exist on disk → shotsDone with an empty local strip.
    '331_shots_unavailable': (t) async {
      final ref = ProviderScope.containerOf(
        t.element(find.byType(OptionSelection)),
      );
      (ref.read(
        backendProvider,
      ) as FakeVirtualizationBackend).lastActionResult = const ProcResult(
        0,
        '{"shots": ["/nonexistent/shot-1.png"]}\n',
        '',
      );
      await t.tap(find.byTooltip('Details'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.textContaining('Load bundled screenshots'));
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Checks' section — every per-check verdict variant in one run:
    // pass, host-side (tcp) icon, needsManualReview action buttons,
    // timedOut, blocked, required failure with 'expects'/unmatched
    // output, and a 'repaired' pass under a purpose chip. Plus the
    // verifySummary count chips, a provision.skip row and the engine
    // warnings block.
    '332_run_verify_mixed': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["resolve","acquire-image","provision","verify","seal"]}}',
        '{"seq":2,"event":"verify.result","run":"r1","data":{"name":"packages","pass":true,"status":"pass","severity":"required","type":"ssh"}}',
        '{"seq":3,"event":"verify.result","run":"r1","data":{"name":"ssh-port","pass":true,"status":"pass","severity":"optional","type":"tcp"}}',
        '{"seq":4,"event":"verify.result","run":"r1","data":{"name":"visual-diff","pass":false,"status":"needsManualReview","severity":"optional","output":"screenshot drifted 12% from baseline"}}',
        '{"seq":5,"event":"verify.result","run":"r1","data":{"name":"long-boot","pass":false,"status":"timedOut","timedOut":true,"severity":"optional"}}',
        '{"seq":6,"event":"verify.result","run":"r1","data":{"name":"net-check","pass":false,"status":"blocked","blockedBy":"ssh-port","severity":"optional"}}',
        '{"seq":7,"event":"verify.result","run":"r1","data":{"name":"ssh-auth","pass":false,"rc":1,"status":"failed","severity":"required","expected":"accepted","matched":false,"output":"permission denied"}}',
        '{"seq":8,"event":"verify.result","run":"r1","data":{"name":"svc-units","pass":true,"repaired":true,"status":"pass","severity":"optional","capability":"services"}}',
        '{"seq":9,"event":"verify.summary","run":"r1","data":{"total":7,"failed":1,"warned":4,"counts":{"passed":3,"needsManualReview":1,"timedOut":1,"blocked":1,"failed":1}}}',
        '{"seq":10,"event":"provision.skip","run":"r1","data":{"section":"provision.files","item":"/etc/motd","reason":"guest dialect has no files stage","dialect":"alpine","items":1}}',
        '{"seq":11,"event":"warning","run":"r1","data":{"code":"VISUAL_FALLBACK","message":"spice display unavailable — fell back to vnc"}}',
        '{"seq":12,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":"/tmp/qg_capture_vms/artifacts"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // LabeledIconButton exposes the label as a tooltip, not Text.
      await t.ensureVisible(find.byTooltip('Mark reviewed'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 'Mark reviewed' — writes manual-reviews.json under the run's
    // artifacts dir (real IO → runAsync) and swaps the buttons for
    // 'reviewed ✓'.
    '333_run_review_approved': (t) async {
      Directory(p.join(_vmDir.path, 'artifacts')).createSync();
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
        '{"seq":2,"event":"verify.result","run":"r1","data":{"name":"visual-diff","pass":false,"status":"needsManualReview","severity":"optional","output":"screenshot drifted 12% from baseline"}}',
        '{"seq":3,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":"/tmp/qg_capture_vms/artifacts"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.byTooltip('Mark reviewed'));
      await t.runAsync(() async {
        await t.tap(find.byTooltip('Mark reviewed'));
        for (var i = 0; i < 12; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    // 'Ready with warnings' — optional-severity failures roll up to a
    // warning verdict instead of 'Failed' (no required check failed).
    '334_run_ready_warnings': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
        '{"seq":2,"event":"verify.result","run":"r1","data":{"name":"packages","pass":true,"status":"pass","severity":"required","type":"ssh"}}',
        '{"seq":3,"event":"verify.result","run":"r1","data":{"name":"locale-check","pass":false,"rc":1,"status":"failed","severity":"optional","expected":"en_US","output":"C.UTF-8"}}',
        '{"seq":4,"event":"verify.result","run":"r1","data":{"name":"swap-tune","pass":false,"status":"timedOut","timedOut":true,"severity":"optional"}}',
        '{"seq":5,"event":"verify.summary","run":"r1","data":{"total":3,"failed":0,"warned":2,"counts":{"passed":1,"failed":2}}}',
        '{"seq":6,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":""}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Ready with warnings'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Repair-policy rows — 'manual-only', approval-gated repair
    // level, 're-verified after X was repaired' and 'reboot needed'
    // subtitles all live under the checks section.
    '335_run_repair_rows': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
        '{"seq":2,"event":"verify.result","run":"r1","data":{"name":"fstab-fix","pass":false,"status":"failed","severity":"optional","repairPending":true,"repairLevel":"manual-only","output":"nofail flag missing on /mnt/data"}}',
        '{"seq":3,"event":"verify.result","run":"r1","data":{"name":"sshd-config","pass":false,"status":"failed","severity":"optional","repairPending":true,"repairLevel":"auto","output":"PermitRootLogin unset"}}',
        '{"seq":4,"event":"verify.result","run":"r1","data":{"name":"hostname","pass":true,"status":"pass","severity":"required","postRepairOf":"fstab-fix"}}',
        '{"seq":5,"event":"verify.result","run":"r1","data":{"name":"kernel-module","pass":true,"repaired":true,"rebootRequired":true,"status":"pass","severity":"optional"}}',
        '{"seq":6,"event":"verify.summary","run":"r1","data":{"total":4,"failed":0,"warned":2,"counts":{"passed":2,"failed":2}}}',
        '{"seq":7,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":""}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('fstab-fix'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 'Mark rejected' — the other verdict branch, shows 'rejected ✗'.
    '336_run_review_rejected': (t) async {
      Directory(p.join(_vmDir.path, 'artifacts')).createSync();
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
        '{"seq":2,"event":"verify.result","run":"r1","data":{"name":"visual-diff","pass":false,"status":"needsManualReview","severity":"optional","output":"screenshot drifted 12% from baseline"}}',
        '{"seq":3,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":"/tmp/qg_capture_vms/artifacts"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.byTooltip('Mark rejected'));
      await t.runAsync(() async {
        await t.tap(find.byTooltip('Mark rejected'));
        for (var i = 0; i < 12; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    // Isolation purpose — a required failure inside 'malware-lab'
    // rolls up to 'Unsafe for purpose' + 'malware-lab: unsafe' chip.
    '337_run_unsafe_purpose': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
        '{"seq":2,"event":"verify.result","run":"r1","data":{"name":"malware-lab-net-isolation","pass":false,"rc":1,"status":"failed","severity":"required","expected":"no route","output":"default route present"}}',
        '{"seq":3,"event":"verify.result","run":"r1","data":{"name":"web-server-nginx","pass":true,"status":"pass","severity":"required","type":"ssh"}}',
        '{"seq":4,"event":"verify.summary","run":"r1","data":{"total":2,"failed":1,"warned":0,"counts":{"passed":1,"failed":1}}}',
        '{"seq":5,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":""}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Unsafe for purpose'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Evidence section — sealed artifacts inventory (7 files of mixed
    // types → the 'All types' filter renders) plus the integrity
    // verdict the 'Verify integrity' button reveals.
    '338_run_evidence_ok': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
        '{"seq":2,"event":"verify.result","run":"r1","data":{"name":"packages","pass":true,"status":"pass","severity":"required","type":"ssh"}}',
        '{"seq":3,"event":"artifacts","run":"r1","data":{"directory":"/tmp/qg_capture_vms/artifacts","sealed":true,"files":[{"path":"verify-results.json","type":"report","size":1420},{"path":"provision-results.json","type":"report","size":2380},{"path":"boot.png","type":"screenshot","size":81244},{"path":"desktop.png","type":"screenshot","size":121030},{"path":"console.log","type":"log","size":5310},{"path":"serial.log","type":"log","size":2210},{"path":"SHA256SUMS","type":"manifest","size":448}]}}',
        '{"seq":4,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":"/tmp/qg_capture_vms/artifacts"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Verify integrity'));
      await t.runAsync(() async {
        await t.tap(find.text('Verify integrity'));
        for (var i = 0; i < 10; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    // 974 — the artifact-type icon arms 338 misses: serial-log /
    // http-log / event-log share the article glyph, checksums the
    // fingerprint and summary the summarize icon (338 seeds only
    // screenshot + the insert_drive_file default). Same sealed-run
    // flow, scrolled to the evidence list — no integrity tap.
    '974_run_evidence_types': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
        '{"seq":2,"event":"artifacts","run":"r1","data":{"directory":"/tmp/qg_capture_vms/artifacts","sealed":true,"files":[{"path":"console.log","type":"serial-log","size":5310},{"path":"access.log","type":"http-log","size":1204},{"path":"vm-events.jsonl","type":"event-log","size":3402},{"path":"SHA256SUMS","type":"checksums","size":448},{"path":"run-summary.json","type":"summary","size":982},{"path":"desktop.png","type":"screenshot","size":121030}]}}',
        '{"seq":3,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":"/tmp/qg_capture_vms/artifacts"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Verify integrity'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 976-982 — _errorHint's remaining code arms: every structured
    // run.failed `code` maps to its own actionable InlineNote under
    // the red error line (342 owns STEP_FAILED, 343 owns
    // INSTALL_TIMEOUT; 1000 owns CANCELLED → '' → no note, and
    // 1001 owns PORTS sharing KEYPAIR's hint arm).
    for (final e in {
      '976_run_err_bad_profile': (
        'BAD_PROFILE',
        'profile TOML parse failed at line 4',
      ),
      '977_run_err_no_provider': (
        'NO_PROVIDER',
        'no install provider matched ubuntu 24.04',
      ),
      '978_run_err_resume_live': (
        'RESUME_LIVE',
        'resume refused: runner qp-1 still owns the run',
      ),
      '979_run_err_resume': (
        'RESUME',
        'resume found no completed steps to continue from',
      ),
      '980_run_err_keypair': (
        'KEYPAIR',
        'ssh-keygen failed: cannot write host key',
      ),
      '981_run_err_no_manifest': (
        'NO_MANIFEST',
        'run finished before the manifest was sealed',
      ),
      '982_run_err_unknown': (
        'FUTURE_CODE',
        'engine added a code this build does not know',
      ),
      // CANCELLED maps to status=cancelled in the journal fold and
      // _errorHint returns '' → the run card renders with NO hint
      // note — the arm still executes (errorHint.isNotEmpty gate).
      '1000_run_err_cancelled': ('CANCELLED', 'cancelled by operator'),
      // PORTS shares KEYPAIR's hint arm ('KEYPAIR' || 'PORTS') but
      // carries its own error line → distinct pixels.
      '1001_run_err_ports': (
        'PORTS',
        'port forward bind failed: 127.0.0.1:2222 already in use',
      ),
    }.entries)
      e.key: (t) async {
        final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
        final automation =
            ref.read(automationBackendProvider) as FakeAutomationBackend;
        automation.nextProc = FakeRunningProc([
          '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
          '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
          '{"seq":2,"event":"run.failed","run":"r1","data":{"code":"${e.value.$1}","error":"${e.value.$2}"}}',
        ]);
        final controller = ref.read(automationControllerProvider.notifier);
        await t.runAsync(() async {
          await controller.start(
            const AutomationProfile(
              os: 'ubuntu',
              release: '24.04',
              name: 'testvm',
            ),
            _vmDir.path,
          );
          automation.lastProc!.emit();
          await Future<void>.delayed(const Duration(milliseconds: 400));
        });
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        await t.ensureVisible(find.textContaining(e.value.$2));
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      },
    // Integrity FAILED — the red verdict row for a tampered manifest.
    '339_run_evidence_bad': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
        '{"seq":2,"event":"artifacts","run":"r1","data":{"directory":"/tmp/qg_capture_vms/artifacts","sealed":false,"files":[{"path":"verify-results.json","type":"report","size":1420},{"path":"console.log","type":"log","size":5310},{"path":"SHA256SUMS","type":"manifest","size":448}]}}',
        '{"seq":3,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":"/tmp/qg_capture_vms/artifacts"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Verify integrity'));
      await t.runAsync(() async {
        await t.tap(find.text('Verify integrity'));
        for (var i = 0; i < 10; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump();
    },
    // provision.skip rows + engine warnings — scroll to the top of the
    // run card where both render.
    '340_run_skip_warnings': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["provision","verify"]}}',
        '{"seq":2,"event":"warning","run":"r1","data":{"code":"VISUAL_FALLBACK","message":"spice display unavailable — fell back to vnc"}}',
        '{"seq":3,"event":"warning","run":"r1","data":{"code":"SOURCE_CHANGED","message":"profile hash differs from the sealed baseline"}}',
        '{"seq":4,"event":"provision.skip","run":"r1","data":{"section":"provision.files","item":"/etc/motd","detail":"mode 0644","reason":"guest dialect has no files stage","dialect":"alpine","items":1}}',
        '{"seq":5,"event":"provision.skip","run":"r1","data":{"section":"provision.sysctl","item":"vm.swappiness","reason":"read-only sysctl on this kernel","dialect":"debian","items":2}}',
        '{"seq":6,"event":"verify.result","run":"r1","data":{"name":"packages","pass":true,"status":"pass","severity":"required","type":"ssh"}}',
        '{"seq":7,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":""}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.textContaining('provision.sysctl'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Provenance chips row — 'reconfigure →', 're-verify every Nm',
    // 'sha256:…' and the 'Latest console screenshot' action all ride
    // the run-card header.
    '341_run_chips': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","mode":"reconfigure","targetRun":"qp-20261103-1","recheckIntervalMin":15,"profileHash":"9f2ab41cd0ee87a3","steps":["provision","verify"]}}',
        '{"seq":2,"event":"step.started","run":"r1","data":{"step":"provision"}}',
        '{"seq":3,"event":"step.progress","run":"r1","data":{"step":"provision","message":"applying files","screenshot":"console-03.png"}}',
        '{"seq":4,"event":"step.completed","run":"r1","data":{"step":"provision","progress":0.8}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.textContaining('re-verify every'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Failed run — red error text + the structured-code InlineNote
    // hint + failed step tile.
    '342_run_failed': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["resolve","acquire-image","provision","verify","seal"]}}',
        '{"seq":2,"event":"step.started","run":"r1","data":{"step":"resolve"}}',
        '{"seq":3,"event":"step.completed","run":"r1","data":{"step":"resolve","progress":0.2}}',
        '{"seq":4,"event":"step.started","run":"r1","data":{"step":"acquire-image"}}',
        '{"seq":5,"event":"step.failed","run":"r1","data":{"step":"acquire-image","message":"checksum mismatch on ubuntu-24.04.img"}}',
        '{"seq":6,"event":"run.failed","run":"r1","data":{"code":"STEP_FAILED","error":"acquire-image: checksum mismatch — expected sha256 9f2a, got 31be"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.textContaining('checksum mismatch'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // _lastRunCard populated state — seedActivity only covers
    // download/snapshot/clone kinds, so an automation-kind entry is
    // seeded directly; the card renders error icon + 'failed' +
    // 'Open activity' instead of the empty placeholder.
    '783_automation_last_run': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(AutomationPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.automation,
          'testvm',
          at: DateTime(2026, 11, 3, 9, 10),
        ),
        const OperationState.failed(
          code: 'STEP_FAILED',
          message: 'acquire-image: checksum mismatch',
        ),
        at: DateTime(2026, 11, 3, 9, 15),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // 'Open activity' only exists on the populated card — the
      // empty placeholder has no such button.
      await t.scrollUntilVisible(
        find.text('Open activity'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Same card, succeeded variant — green check icon + 'completed'
    // label (783 covered failed, form goldens cover the placeholder).
    '784_automation_last_run_ok': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(AutomationPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.automation,
          'testvm',
          at: DateTime(2026, 11, 3, 9, 10),
        ),
        const OperationState.succeeded(null),
        at: DateTime(2026, 11, 3, 9, 15),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.scrollUntilVisible(
        find.text('Open activity'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Same card, cancelled variant — grey cancel icon + 'cancelled'
    // label (783 covered failed, 784/07 covered succeeded).
    '986_automation_last_run_cancelled': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(AutomationPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.automation,
          'testvm',
          at: DateTime(2026, 11, 3, 9, 10),
        ),
        const OperationState.cancelled(),
        at: DateTime(2026, 11, 3, 9, 15),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.scrollUntilVisible(
        find.text('Open activity'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 991-999 — catalogTagLabel coverage (see _catalogTagLabelsOs et
    // al). The dense dialog's category sections span ~0-2400px of
    // scroll content (vp=584); captures at 400px steps overlap enough
    // that every wrapped label line lands fully inside some frame.
    '991_catalog_tags_dense': catalogMetadataAt(0),
    '992_catalog_tags_edge': catalogMetadataAt(0),
    '993_catalog_exec_tags': (t) async {
      await catalogMetadataAt(0)(t);
      // Expand the artifact tile — its tagsFor(scoped) list joins the
      // execution-tag labels emitted by the seeded test results.
      final tile = find.text('24.04 / desktop / x86-64');
      await t.ensureVisible(tile.first);
      await t.pump();
      await t.tap(tile.first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(tile.first);
      await t.pump();
    },
    '994_catalog_tags_dense': catalogMetadataAt(400),
    '995_catalog_tags_dense': catalogMetadataAt(800),
    '996_catalog_tags_dense': catalogMetadataAt(1200),
    '997_catalog_tags_dense': catalogMetadataAt(1600),
    '998_catalog_tags_dense': catalogMetadataAt(2000),
    '999_catalog_tags_dense': catalogMetadataAt(2300),
    // Diagnostics variant — reason·phase header, error lines in red
    // and screenshot rows with 'Open' actions (219 covered the
    // serial-tail body only).
    '343_run_diag_errors': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
        '{"seq":2,"event":"run.diagnostics","run":"r1","data":{"reason":"guest agent timeout","phase":"verify","serial":{"tail":"","truncated":false},"screenshots":[{"path":"boot-frozen.png"},{"path":"login-prompt.png"}],"errors":["qmp screendump: connection reset","guest-exec: channel closed early"]}}',
        '{"seq":3,"event":"run.failed","run":"r1","data":{"code":"INSTALL_TIMEOUT","error":"verify: guest never answered the agent ping"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('boot-frozen.png'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // External-runs card fully populated — >3 discovered runs render
    // the filter row (status + origin ChoiceChips + 'Resumable') over
    // rows carrying journal verdicts, origins, lastError and the
    // Poll/Hide/Resume action buttons.
    '344_external_runs_filters': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      await t.runAsync(() async {
        for (var i = 0; i < 40; i++) {
          // Re-kick every turn — while the page's own workDir scan is
          // in flight a discoverRuns call joins it instead of running
          // ours; once it drains the next kick really executes.
          unawaited(
            ref
                .read(automationControllerProvider.notifier)
                .discoverRuns(_vmDir.path),
          );
          await t.pump();
          if (ref.read(automationControllerProvider).externalRuns.length >= 4) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      });
      await t.pump();
      await t.ensureVisible(find.text('Resumable'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 'Hide run' drops the row and reveals the 'Show hidden runs (N)'
    // restore action — the pref persists across rescans.
    '345_external_hide': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      await t.runAsync(() async {
        for (var i = 0; i < 40; i++) {
          // Re-kick every turn — while the page's own workDir scan is
          // in flight a discoverRuns call joins it instead of running
          // ours; once it drains the next kick really executes.
          unawaited(
            ref
                .read(automationControllerProvider.notifier)
                .discoverRuns(_vmDir.path),
          );
          await t.pump();
          if (ref.read(automationControllerProvider).externalRuns.isNotEmpty) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      });
      await t.pump();
      // The runs card is the last child of a lazy ListView under the
      // tall form — jump to the bottom so it builds (74_automation_bottom
      // pattern), then the hide button exists.
      t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(
            t
                .state<ScrollableState>(find.byType(Scrollable).first)
                .position
                .maxScrollExtent,
          );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.runAsync(() async {
        // The trailing icon row clips inside the dense tile — invoke
        // the real onPressed instead of a hittable-gesture tap.
        t
            .widget<IconButton>(
              find
                  .ancestor(
                    of: find.byIcon(Icons.visibility_off_outlined),
                    matching: find.byType(IconButton),
                  )
                  .first,
            )
            .onPressed!();
        for (var i = 0; i < 20; i++) {
          await t.pump();
          if (ref.read(automationControllerProvider).hiddenRunKeys.isNotEmpty) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(
            t
                .state<ScrollableState>(find.byType(Scrollable).first)
                .position
                .maxScrollExtent,
          );
      await t.ensureVisible(find.textContaining('Show hidden runs'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Provision ops — one row per kind (file/command/user/sysctl/
    // scrub/desktop) across statuses: completed (green), failed
    // (red), partial + rebooting (orange), running (sync icon).
    '349_run_provision_ops': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["provision","verify"]}}',
        '{"seq":2,"event":"provision.file","run":"r1","data":{"destination":"/etc/motd","status":"completed","bytes":1420}}',
        '{"seq":3,"event":"provision.command","run":"r1","data":{"name":"hostname","status":"completed","durationMs":310}}',
        '{"seq":4,"event":"provision.command","run":"r1","data":{"name":"apt-fix","status":"failed","rc":1}}',
        '{"seq":5,"event":"provision.command","run":"r1","data":{"name":"locale-gen","status":"running"}}',
        '{"seq":6,"event":"provision.sysctl","run":"r1","data":{"status":"done","count":4}}',
        '{"seq":7,"event":"provision.user","run":"r1","data":{"name":"deploy","status":"completed","as":"uid 1001"}}',
        '{"seq":8,"event":"provision.scrub","run":"r1","data":{"item":"cloud-init","status":"partial"}}',
        '{"seq":9,"event":"provision.desktop","run":"r1","data":{"user":"alice","dm":"gdm3","status":"rebooting","enabled":"gdm3"}}',
        '{"seq":10,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":""}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('apt-fix'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Reconfigure-mode run mid-flight — 'reconfigure → {targetRun}'
    // provenance chip plus the live-run actions (Cancel run /
    // Refresh status) that only render while the run is not
    // terminal. No run.completed is emitted.
    '350_run_reconfigure_live': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","mode":"reconfigure","targetRun":"run-2026-03","steps":["provision","verify"]}}',
        '{"seq":2,"event":"step.started","run":"r1","data":{"step":"provision"}}',
        '{"seq":3,"event":"step.progress","run":"r1","data":{"step":"provision","message":"Applying 3 pending change(s) over SSH"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emitPartial();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Cancel run'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Plain pipeline run mid-flight — done/running/pending step
    // states, progress message subtitle on the running step, and the
    // live 'Latest console screenshot' chip (AUT-EVI-007) while
    // evidence is still being collected.
    '351_run_live': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["resolve","acquire","launch"]}}',
        '{"seq":2,"event":"step.started","run":"r1","data":{"step":"resolve"}}',
        '{"seq":3,"event":"step.completed","run":"r1","data":{"step":"resolve"}}',
        '{"seq":4,"event":"step.started","run":"r1","data":{"step":"acquire"}}',
        '{"seq":5,"event":"step.progress","run":"r1","data":{"step":"acquire","message":"Downloading image 62%","screenshot":"shots/acquire.png"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emitPartial();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Cancel run'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Catalogue future erroring → 'Could not load the OS catalogue'
    // EmptyState with the install hint.
    '346_os_catalogue_error': (t) async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // A search term matching nothing → 'No results' EmptyState.
    '347_os_search_empty': (t) async {
      await t.enterText(find.byType(TextField), 'zzznothing');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Activity filtered to a no-match query → the 'No operations
    // match the current filters.' empty state under live filter chips.
    '348_activity_no_match': (t) async {
      seedActivity(t, ActivityPage);
      await t.pump();
      await t.enterText(find.byType(TextField), 'zzznothing');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // Facet filter with zero matches — 'No results match the current
    // filters.' + the 'Clear filters' escape (SelectionEmptyState).
    '352_version_no_match': (t) async {
      await t.tap(find.text('No editions'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // AUT-DISC-007 partial scan — one VM dir fails its `list` call
    // while others report runs: the orange '{0} VM folder(s) could
    // not be inspected' InlineNote rides above the run rows.
    '356_external_partial_scan': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      await t.runAsync(() async {
        for (var i = 0; i < 40; i++) {
          unawaited(
            ref
                .read(automationControllerProvider.notifier)
                .discoverRuns(_vmDir.path),
          );
          await t.pump();
          if (ref.read(automationControllerProvider).discoveryFailures > 0) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      });
      await t.pump();
      t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(
            t
                .state<ScrollableState>(find.byType(Scrollable).first)
                .position
                .maxScrollExtent,
          );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // AUT-STA-004 divergence — the ops journal reports 'failed' while
    // the event stream still says Running (the controller outlives a
    // single terminal poll before adopting the verdict): 'journal:
    // failed' chip + 'updated …' timestamp next to Refresh status.
    '355_run_journal_diverged': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.statusResult = const AutomationOpStatus(
        id: 'op-42',
        state: 'failed',
        code: 'VERIFY_FAILED',
        message: 'verify step failed',
      );
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["provision","verify"]}}',
        '{"seq":2,"event":"plan.resolved","run":"r1","data":{"conf":"/tmp/vm/testvm.conf","sshPort":2222,"opId":"op-42","vmDir":"/tmp/vm"}}',
        '{"seq":3,"event":"step.started","run":"r1","data":{"step":"provision"}}',
        '{"seq":4,"event":"step.completed","run":"r1","data":{"step":"provision"}}',
        '{"seq":5,"event":"step.started","run":"r1","data":{"step":"verify"}}',
        '{"seq":6,"event":"step.progress","run":"r1","data":{"step":"verify","message":"Running checks"}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emitPartial();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Refresh status'));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // ONB-02 interactive plan — the resolved provider ends at launch
    // and hands a graphical installer: tertiary banner 'Requires
    // interaction — … you finish the setup by hand.' replacing the
    // usual 'Fully unattended' note.
    '358_plan_interactive': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Preview plan'));
      await drainBusy(t);
      await t.ensureVisible(find.textContaining('Plan —'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Appliance plan — steps end at 'launch' because the image IS the
    // installed OS: 'Boots a ready system — nothing to set up.' banner.
    '359_plan_appliance': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Preview plan'));
      await drainBusy(t);
      await t.ensureVisible(find.textContaining('Plan —'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // OptionSelection search with zero hits — same SelectionEmptyState
    // as 352 but reached through the text field, not the facet row.
    '360_option_no_match': (t) async {
      await t.enterText(find.byType(TextField), 'zzznothing');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 'Resume' on a resumable external run → resumeExternal swaps the
    // form for a live run card; the run.resumed event marks the
    // already-done steps before the resume point (fromStep).
    '357_external_resume': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc(const [
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.resumed","run":"r1","data":{"profile":"debian-dev.toml","origin":"cli","fromStep":2,"steps":["resolve","acquire","prepare","launch","verify"]}}',
        '{"seq":2,"event":"step.started","run":"r1","data":{"step":"prepare"}}',
        '{"seq":3,"event":"step.progress","run":"r1","data":{"step":"prepare","message":"Resuming at step 3 of 5"}}',
      ]);
      await t.runAsync(() async {
        for (var i = 0; i < 40; i++) {
          unawaited(
            ref
                .read(automationControllerProvider.notifier)
                .discoverRuns(_vmDir.path),
          );
          await t.pump();
          if (ref.read(automationControllerProvider).externalRuns.isNotEmpty) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      });
      await t.pump();
      t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(
            t
                .state<ScrollableState>(find.byType(Scrollable).first)
                .position
                .maxScrollExtent,
          );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.runAsync(() async {
        final summary = ref
            .read(automationControllerProvider)
            .externalRuns
            .first;
        // Await — resumeExternal only completes once _wire has
        // subscribed to the proc's stdout; emitting earlier races the
        // listener attach (dark/light divergence on the run card).
        await ref
            .read(automationControllerProvider.notifier)
            .resumeExternal(summary);
        automation.lastProc!.emitPartial();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // AUT-UX-004 — the bounded log tail drops lines past 200: the
    // '…N earlier lines — full stream in events.jsonl' note under the
    // expanded Event log, alongside the Copy action.
    '362_run_log_dropped': (t) async {
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final automation =
          ref.read(automationBackendProvider) as FakeAutomationBackend;
      automation.nextProc = FakeRunningProc([
        '{"seq":0,"event":"protocol","run":"r1","data":{"name":"quickprovision-jsonl","version":1,"producerVersion":"test"}}',
        '{"seq":1,"event":"run.started","run":"r1","data":{"profile":"testvm","steps":["verify"]}}',
        for (var i = 0; i < 230; i++)
          '{"seq":${i + 2},"event":"warning","run":"r1","data":{"message":"transient mirror retry $i"}}',
        '{"seq":232,"event":"run.completed","run":"r1","data":{"vm":"testvm","dir":"/tmp/vm","artifacts":""}}',
      ]);
      final controller = ref.read(automationControllerProvider.notifier);
      await t.runAsync(() async {
        await controller.start(
          const AutomationProfile(
            os: 'ubuntu',
            release: '24.04',
            name: 'testvm',
          ),
          _vmDir.path,
        );
        automation.lastProc!.emit();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The run card's event-log tile sits far below the fold —
      // jump the page list to the bottom so it builds.
      final pos = t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      pos.jumpTo(pos.maxScrollExtent);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Event log'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      pos.jumpTo(pos.maxScrollExtent);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 'Check architectures' → quickget --check-all-arch result piped
    // into the process-output dialog (multi-arch availability table).
    '354_version_arch_check': (t) async {
      await t.tap(find.text('Check architectures'));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same dialog with a failing command — 'Exit code: 1' + stderr in
    // red, and the actionable-hint InlineNote matching /dev/kvm.
    '361_output_hint_kvm': (t) async {
      await t.tap(find.text('Check architectures'));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The remaining actionableErrorHint branches — one capture per
    // mapped failure pattern (disk full / swtpm / port / image).
    '363_output_hint_disk_full': (t) async {
      await t.tap(find.text('Check architectures'));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '364_output_hint_swtpm': (t) async {
      await t.tap(find.text('Check architectures'));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '365_output_hint_port': (t) async {
      await t.tap(find.text('Check architectures'));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '366_output_hint_image': (t) async {
      await t.tap(find.text('Check architectures'));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '367_output_hint_spice': (t) async {
      await t.tap(find.text('Check architectures'));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // The attach picker's empty branch — an empty workDir swaps the
    // VM dropdown for 'No VMs found…' + the custom name/path field.
    // (114 already covers the populated picker.)
    '369_attach_no_vms': (t) async {
      await drainBusy(t);
      await t.tap(find.text('Attach to VM'));
      // _startAttach resolves the work-dir provider and lists the
      // dir on real IO — alternate real/fake windows like 114.
      for (var i = 0; i < 15; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 200));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 456 — sort menu → 'Running first' applied: ubuntu-24.04 (the
    // seeded running VM) jumps above debian-12 and the toolbar label
    // flips to 'Sort: running first'.
    '456_manager_sort_running': (t) async {
      await t.tap(find.widgetWithText(TextButton, 'Sort: name'));
      // The popup route animates in — pump past it or the item tap
      // lands mid-flight and misses (hitTestWarning, sort never set).
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.text('Running first'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 457 — Manager search 'zzz' → the debounced filter empties the
    // list and 'No machines match these filters' renders under the
    // chips (distinct from 448's matching-result state).
    '457_manager_search_empty': (t) async {
      await t.enterText(find.byType(TextField).first, 'zzz');
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 458 — selection toolbar → 'Delete' → the destructive variant of
    // 'Review batch operation': red warning copy + per-VM checkboxes
    // + DestructiveButton (192 covered the non-destructive Start).
    '458_batch_delete_review': (t) async {
      await t.tap(find.text('Select').first);
      await t.pump();
      await t.tap(find.text('Select all'));
      await t.pump();
      // The details pane carries its own red 'Delete' — scope to the
      // selection toolbar Card via its 'N selected' label.
      final toolbar = find.ancestor(
        of: find.text('3 selected'),
        matching: find.byType(Card),
      );
      await t.tap(
        find.descendant(
          of: toolbar,
          matching: find.widgetWithText(OutlinedButton, 'Delete'),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 459 — grouped list (lab collection seeded via prefs like 158)
    // with the 'lab' header tapped → collapsed: chevron_right and the
    // member rows hidden, ungrouped VMs remain.
    '459_collection_collapsed': (t) async {
      await t.tap(find.widgetWithText(ListTile, 'lab'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 460 — Settings search 'zzz' → every section's items miss the
    // query so the whole settings body collapses to just the search
    // field (the empty-query counterpart of 449).
    '460_settings_search_empty': (t) async {
      await t.enterText(find.byType(TextField).first, 'zzz');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 461 — every non-terminal OperationState at once: the All tab
    // stacks validating/queued/running(%)/paused/cancelling/waiting
    // tiles, each with its subtitle, progress bar and Cancel button
    // (onCancel wired so the affordance renders).
    '461_activity_op_states': (t) async {
      seedActivity(t, ActivityPage);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      AppOperation op(OperationKind kind, String target) => notifier.start(
        kind,
        target,
        onCancel: () async {},
        at: DateTime(2026, 11, 3, 9, 30),
      );
      notifier.update(
        op(OperationKind.download, 'fedora-42'),
        const OperationState.running(progress: 0.42),
        output: 'fedora-42.iso — 2.1 GiB of 5.0 GiB\nchecksum: verifying',
      );
      notifier.update(
        op(OperationKind.start, 'nixos-25.11'),
        const OperationState.queued(),
      );
      notifier.update(
        op(OperationKind.stop, 'zorin-os'),
        const OperationState.paused(progress: 0.65),
        output: 'powerdown in progress',
      );
      notifier.update(
        op(OperationKind.clone, 'linuxmint'),
        const OperationState.cancelling(),
        output: 'cancelling clone…',
      );
      notifier.update(
        op(OperationKind.export, 'pop-os'),
        const OperationState.waitingForConfirmation(),
        output: 'overwrite /tmp/pop-os.ovf?',
      );
      notifier.update(
        op(OperationKind.verify, 'archlinux'),
        const OperationState.validating(),
        output: 'sha256 checking…',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 462 — 'Customise VM' with the Installation section changed:
    // 'Unattended install' radio + 'Include cloud-init seed' checked —
    // the flags the Download button would emit (--unattended
    // --cloud-init) are visible state, not just dialog chrome.
    '462_customize_unattended': (t) async {
      await pickOsVersion()(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final dialog = find.byType(AlertDialog);
      await t.ensureVisible(
        find.descendant(of: dialog, matching: find.text('Unattended install')),
      );
      await t.pump();
      await t.tap(
        find.descendant(of: dialog, matching: find.text('Unattended install')),
      );
      await t.pump();
      await t.tap(
        find.descendant(
          of: dialog,
          matching: find.text('Include cloud-init seed'),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 463 — 'Customise VM' with an invalid RAM value: the Formz
    // sizeError renders under the field and the Download button
    // disables (valid == false).
    '463_customize_invalid': (t) async {
      await pickOsVersion()(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final dialog = find.byType(AlertDialog);
      await t.enterText(
        find.descendant(
          of: dialog,
          matching: find.widgetWithText(TextFormField, 'RAM'),
        ),
        'abc',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 464 — VersionSelection sort toggled to descending: the header
    // button flips to arrow_downward/'Sort ascending' and the release
    // rows reverse (25.10 on top).
    '464_version_sort_desc': (t) async {
      await t.tap(find.byTooltip('Sort descending'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 465 — OptionSelection (>6 options) sort toggled to descending:
    // same chrome flip plus the reversed option order.
    '465_option_sort_desc': (t) async {
      await t.tap(find.byTooltip('Sort descending'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 466 — console toolbar 'Clipboard sync' first enable: sync is
    // opt-in, so enabling shows the privacy consent dialog explaining
    // the guest-to-host overwrite risk before anything turns on.
    '466_console_clip_sync_consent': (t) async {
      await _drainVnc(t, rounds: 4);
      await t.tap(find.byTooltip('Clipboard sync: off'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 467 — 'Guest auto-resize' toggled on (default off, needs the
    // live VNC session): fit_screen icon + 'Guest auto-resize: on'.
    '467_console_auto_resize_on': (t) async {
      await _drainVnc(t, rounds: 4);
      await t.tap(find.byTooltip('Guest auto-resize: off'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 468 — recording paused mid-capture: the pause button flips to
    // 'Resume recording' while 'Stop recording (N frames)' stays —
    // ffmpeg is only needed at save time, so no stub here.
    '468_console_rec_paused': (t) async {
      await _drainVnc(t, rounds: 4);
      await t.tap(find.byIcon(Icons.fiber_manual_record));
      await _drainVnc(t, rounds: 2);
      await t.tap(find.byTooltip('Pause recording'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 470 — Logs tab with 'Search logs' narrowed to the failed
    // snapshot entry (seedActivity's two ubuntu-24.04 rows).
    '470_logs_filter': (t) async {
      seedActivity(t, VmPage);
      await vmTab('Logs')(t);
      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Search logs',
      );
      await t.enterText(field, 'snapshot');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 471 — 'Pending changes' with all three diff sections: ram is
    // changed, four keys drop out and two are added — 402's editor
    // text only ever produces Added + Removed.
    '471_pending_changes_all': (t) async {
      await menuItem('All settings')(t);
      await t.tap(
        find.descendant(
          of: find.byType(VmSettingsPage),
          matching: find.byType(Switch),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      for (var i = 0; i < 12; i++) {
        await t.dragFrom(const Offset(600, 400), const Offset(0, -700));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.text('Edit raw configuration'));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
      final editor = find.descendant(
        of: find.byType(QDialog),
        matching: find.byType(TextField),
      );
      await t.enterText(
        editor.first,
        'guest_os="linux"\nram="8G"\ncpus="4"\nssh_port="2223"\n',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Preview changes'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 472 — Disks tab 'Export / full backup' with an existing archive
    // → the destructive 'Replace existing archive?' confirm (the
    // backendSetup seeds the .tar.gz so existsSync() wins).
    '472_export_overwrite': (t) async {
      await vmTab('Disks')(t);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The action Wrap sits below the fold of the Disks ListView —
      // scroll the button into view before tapping.
      await t.ensureVisible(find.text('Export / full backup'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Export / full backup'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 473 — connected console, then the display server dies: the
    // kick lands inside runAsync (fake clock frozen), so _onVncLost
    // arms the 1s retry on the next pump and '(1)' cannot advance
    // before the shot — deterministic unlike an organic mid-stream
    // drop, whose arrival jitter shifts the retry schedule.
    '473_console_reconnect': (t) async {
      // Default 8 rounds — enough real-IO windows for the first
      // framebuffer decode so the lost-session body keeps the bands
      // frame under the reconnecting banner.
      await _drainVnc(t);
      // Kick inside runAsync (fake clock frozen): the socket close is
      // queued to the fake zone and _onVncLost arms the 1s retry on
      // the FIRST pump below — a fixed offset every run. The fixed
      // runAsync+pump cycles then let each refused reconnect
      // (Socket.connect to the closed port) complete inside the
      // interact, so the '(N)' attempt counter cannot depend on the
      // harness's post-interact precache window.
      await t.runAsync(() async {
        _liveRfbStub?.kick();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 500)),
        );
        await t.pump(const Duration(seconds: 1));
      }
    },
    // 474 — 'starting' banner Cancel → _fallbackToScreendump: VNC
    // retries stop and _grab() reads the seeded screendump ppm →
    // InteractiveViewer with the decoded frame.
    '474_console_screendump': (t) async {
      await _drainVnc(t, rounds: 4);
      await t.tap(find.text('Cancel'));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await t.pump(const Duration(milliseconds: 250));
      }
    },
    // RESIZE-03 clean variant — '40' parses to 40G (> 32G current,
    // within free space): the +10/+25 GB quick chips, the growth
    // slider and an enabled Resize button all render. 21 shows the
    // insufficient-space DisabledReason instead.
    '475_disk_resize_valid': (t) async {
      await menuItem('Resize disk')(t);
      await t.enterText(find.byType(TextFormField).last, '40');
      await t.pump();
    },
    // Tag editor live completion — typing 'a' matches five known
    // tags plus the collection:vm options → ActionChip suggestions
    // under the field (95 opens the same dialog with no query).
    '476_tags_suggestions': (t) async {
      await t.tap(find.text('debian-12').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('More'));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Edit tags'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'a',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Details pane → _VmScreenshot: its initState does a synchronous
    // listSync that can run before the lazy backendSetup factory
    // writes the seeded ppm — cycling the selection makes
    // didUpdateWidget re-run _load once the file exists, then
    // runAsync windows cover readAsBytes + decodePpm + setState.
    '477_details_screenshot': (t) async {
      await t.tap(find.text('ubuntu-24.04').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('debian-12').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await t.pump(const Duration(milliseconds: 150));
      }
    },
    // AUT-EVI-006 success path — a valid P6 PPM decodes into the
    // preview dialog (title 'WxH · name', InteractiveViewer image,
    // Open button); 208/212 only reach the error snackbars.
    '478_ppm_preview': (t) async {
      Directory(p.join(_vmDir.path, 'artifacts')).createSync();
      // Standard P6 header — the domain decodePpm parses the maxval
      // properly (unlike infrastructure/vnc/ppm.dart).
      final ppm = BytesBuilder()..add('P6\n64 40\n255\n'.codeUnits);
      for (var y = 0; y < 40; y++) {
        for (var x = 0; x < 64; x++) {
          ppm.add([(x * 4) % 256, (y * 6) % 256, ((x + y) * 3) % 256]);
        }
      }
      File(p.join(_vmDir.path, 'artifacts', 'shot.ppm'))
          .writeAsBytesSync(ppm.takeBytes());
      final ref = (t.state(find.byType(AutomationPage)) as ConsumerState).ref;
      final backend =
          ref.read(automationBackendProvider) as FakeAutomationBackend
            // Fresh proc per test — the shared map's nextProc is consumed
            // (and its streams listened/closed) on the first emit.
            ..nextProc = FakeRunningProc([
              '{"seq":1,"event":"plan.resolved","run":"r1","data":{"conf":"/tmp/qg_capture_vms/debian-12.conf","vmDir":"debian-12"}}',
              '{"seq":2,"event":"artifacts","run":"r1","data":{"directory":"/tmp/qg_capture_vms/artifacts","sealed":true,"files":[{"path":"shot.ppm","type":"screenshot","size":7723}]}}',
              '{"seq":3,"event":"run.completed","run":"r1","data":{"ok":true}}',
            ]);
      // start() does real I/O (writeProfile, startRun) — run the whole
      // call + emit on the real event loop.
      await t.runAsync(() async {
        unawaited(
          ref
              .read(automationControllerProvider.notifier)
              .start(
                const AutomationProfile(
                  os: 'alpine',
                  release: 'v3.20',
                  name: 'testvm',
                ),
                _vmDir.path,
              ),
        );
        for (var i = 0; i < 20; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (backend.lastProc != null) break;
        }
        backend.lastProc?.emit();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      // The Preview affordance is an icon-only LabeledIconButton —
      // scroll the lazy row into the tree and tap the icon.
      await t.scrollUntilVisible(
        find.byIcon(Icons.image_outlined),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.byIcon(Icons.image_outlined));
      // showPpmPreview does real file IO + decodeImageFromPixels —
      // drain on the real loop until the dialog's RawImage is up.
      await t.runAsync(() async {
        for (var i = 0; i < 12; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Network section → conf network="internal:lab" → 'Internal
    // segment' mode: dropdown selection, segment-name field and the
    // shared-segment members note all render.
    '479_network_internal': (t) async {
      await scrollSettingsBodyTo(t, find.text('Internal segment name'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same section → network="qenet:lan1" → 'Managed host-only
    // network' mode + managed-name field.
    '480_network_qenet': (t) async {
      await scrollSettingsBodyTo(t, find.text('Managed network name'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same section → network="br0" (non-mode value) → 'Bridged
    // interface…' mode + the bridge-interface field.
    '481_network_bridge': (t) async {
      await scrollSettingsBodyTo(t, find.text('Bridge interface'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same section → network="internal:lab" AND debian-12 joins the
    // segment via extra_nics → _segmentMembers renders the populated
    // 'On "lab": debian-12' branch instead of the empty note.
    '482_network_members': (t) async {
      await scrollSettingsBodyTo(t, find.text('Internal segment name'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same section → port_forwards array seed → RowListEditor rows
    // of Host port → Guest port plus the 'Add port forward' button.
    '483_port_forwards': (t) async {
      await scrollSettingsBodyTo(t, find.text('Add port forward'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // extra_nics + parallel extra_macs seeds → Mode/MAC row pairs —
    // the first NIC carries the seeded MAC, the second stays blank.
    '484_extra_nics': (t) async {
      await scrollSettingsBodyTo(t, find.text('Add network interface'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Sharing section → extra_disks array seed → image-path/format
    // rows ('raw.img' carries the :raw suffix → format field 'raw').
    '485_extra_disks': (t) async {
      await scrollSettingsBodyTo(t, find.text('Add disk image'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // macaddr seed → MacField flips to 'Custom' and reveals the MAC
    // input (keyed 'mac-custom' — the dropdown label collides with
    // the field's own 'MAC address' label).
    '486_mac_custom': (t) async {
      await scrollSettingsBodyTo(t, find.byKey(const ValueKey('mac-custom')));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Shared folder' dialog with seeded share_dirs/share_tags/
    // share_in_dirs → populated SharedDirsEditor + DirListEditor rows
    // (24 covers the empty state).
    '487_shared_dirs_rows': (t) async {
      await menuItem('Shared folder')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    },
    // 922/923 — SharedDirsEditor.validate error lines render on
    // dialog open (the seeded conf rows already fail validation);
    // ensureVisible brings each editor into the dialog viewport.
    '922_share_dirs_tag_missing': (t) async {
      await menuItem('Shared folder')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Add shared directory'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '923_share_dirs_not_exist': (t) async {
      await menuItem('Shared folder')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Add shared directory'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 924 — DirListEditor 'cannot contain spaces' on the inbox field.
    '924_share_in_dirs_spaces': (t) async {
      await menuItem('Shared folder')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Add directory'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 926/927 — same dialog + editor, statSync error branches seeded
    // via the conf (not-exist / not-writable).
    '926_share_in_dirs_not_exist': (t) async {
      await menuItem('Shared folder')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Add directory'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '927_share_in_dirs_not_writable': (t) async {
      await menuItem('Shared folder')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Add directory'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'New network' with invalid name + subnet → inline errorText on
    // both fields and a disabled Create (137 covers the pristine form).
    '497_networks_new_invalid': (t) async {
      await t.runAsync(() async {
        await settingsTile('Managed networks')(t);
        for (var i = 0; i < 12; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      });
      await t.tap(find.text('New network'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).first, 'bad name!');
      await t.enterText(find.byType(TextField).last, 'not-a-subnet');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same dialog, valid name + subnet → no errorText and Create
    // enabled (497 covers the invalid pair).
    '498_networks_new_valid': (t) async {
      await t.runAsync(() async {
        await settingsTile('Managed networks')(t);
        for (var i = 0; i < 12; i++) {
          await t.pump();
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      });
      await t.tap(find.text('New network'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).first, 'labnet');
      await t.enterText(find.byType(TextField).last, '10.77.0.0/24');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // VmSecurityView baseline — stock fixture conf: Secure Boot and
    // TPM off, no LUKS, no TLS → every tile reports its disabled
    // state and only 'Windows 11 readiness' shows the warning icon
    // (379 covers the fully-hardened counterpart).
    '499_security_default': (t) async {
      await menuItem('Security (Secure Boot · TPM)')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Misconfigured hardening — SB on but boot is legacy BIOS (not
    // EFI) and TPM on while the probe reports no swtpm → two red
    // error tiles; 'Windows 11 readiness' still reads satisfied
    // because it only checks the conf flags.
    '500_security_misconfigured': (t) async {
      File(p.join(_vmDir.path, 'debian-12.conf')).writeAsStringSync(
        'guest_os="linux"\n'
        'disk_img="debian-12/disk.qcow2"\n'
        'ram="4G"\n'
        'cpu_cores="2"\n'
        'disk_size="32G"\n'
        'boot="bios"\n'
        'display="spice"\n'
        'secureboot="on"\n'
        'tpm="on"\n',
      );
      await menuItem('Security (Secure Boot · TPM)')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // TLS configured for TCP access but no cert materialised yet —
    // the tile explains first-start generation and the copy/regenerate
    // actions stay hidden (they need hasTls).
    '501_security_tls_pending': (t) async {
      File(p.join(_vmDir.path, 'debian-12.conf')).writeAsStringSync(
        'spice_tls="on"\naccess="remote"\nspice_port="5930"\n',
        mode: FileMode.append,
      );
      await menuItem('Security (Secure Boot · TPM)')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Custom post-install check' dialog — 115 opens it on the
    // default 'command' type. Switch Type → 'derive' then Archetype
    // → 'web-service': the command fields swap for the archetype
    // picker, a port/probe-URL row and the expansion explainer.
    '502_check_derive_web': (t) async {
      await pickOsVersion()(t);
      await t.tap(find.text('Add custom check'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The Type dropdown renders first in the dialog's tree (its
      // row precedes _commonFields' Severity/Repair dropdowns). Its
      // menu lazy-builds ~24 items — 'derive' sits near the bottom,
      // so scroll the open menu until the label exists.
      await t.tap(find.byType(DropdownButtonFormField<String>).first);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      final deriveItem = find.text('derive');
      for (var i = 0; i < 20 && deriveItem.evaluate().isEmpty; i++) {
        await t.drag(find.byType(Scrollable).last, const Offset(0, -200));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(deriveItem.last);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      // Tree order after derive: [Type, Archetype, Severity, …].
      await t.tap(find.byType(DropdownButtonFormField<String>).at(1));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      await t.tap(find.text('web-service').last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same dialog, Type → 'preset': the Name field swaps for the
    // Preset dropdown (basic/full/production) and the fields area
    // shows the catalogue-graph explainer instead of command args.
    '503_check_preset': (t) async {
      await pickOsVersion()(t);
      await t.tap(find.text('Add custom check'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(DropdownButtonFormField<String>).first);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      // 'preset' is the last of the 24 lazy-built menu items.
      final presetItem = find.text('preset');
      for (var i = 0; i < 20 && presetItem.evaluate().isEmpty; i++) {
        await t.drag(find.byType(Scrollable).last, const Offset(0, -200));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(presetItem.last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Console tab on a running VM → 'Connect / reconnect' with the
    // default probe (no spicy/remote-viewer) → the viewer gate fails
    // before any socket work: 'The selected SPICE viewer is
    // unavailable…' inline under the connect card.
    '505_console_viewer_missing': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Connect / reconnect'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same path with spicy installed (probe tools) → the TCP probe to
    // 127.0.0.1:5930 is refused (nothing listens) → 'The SPICE port
    // is closed…'. The connect is real async — runAsync windows let
    // the refusal land before the capture.
    '506_console_spice_closed': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Connect / reconnect'));
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)),
        );
        await t.pump(const Duration(milliseconds: 150));
      }
    },
    // Overview → VmHealthCard with host free space under the 5 GiB
    // 'bad' threshold → the 'Host disk space' row flips red with the
    // 'X.X GiB free' detail (288 covers the degraded-issues variant).
    '508_health_low_disk': (t) async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same card fully green — running VM (ports file + pid), guestIp
    // seeded ready, 50 GiB free, empty journal → every check row ok.
    '509_health_all_ok': (t) async {
      for (var i = 0; i < 12; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 908 — same running-VM health card but probe.free=null → the
    // 'Host disk space' row takes the info branch ('Unknown' detail,
    // info_outline glyph) instead of ok/warn/bad.
    '908_vm_health_disk_unknown': (t) async {
      for (var i = 0; i < 12; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Manager row connect tile on a running VM without spicy → the
    // SPICE icon button renders disabled ('SPICE client not found')
    // while SSH stays enabled (terminal + live port seeded).
    '510_connect_no_spicy': (t) async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Same tile with spicy but no terminal emulator → the SSH button
    // disables ('No terminal emulator found'), SPICE stays enabled.
    '511_connect_no_terminal': (t) async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Dashboard attention card with mixed fleet states — paused and
    // stale rows join the running one (ordered running → paused →
    // stale) and the 'Warnings' metric flips to the amber alert
    // variant; base captures only ever show the single running row.
    '512_dashboard_attention_states': (t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Five non-stopped machines → the card caps at four rows and
    // shows the '+1 more' overflow line (attention.take(4)).
    '513_dashboard_attention_overflow': (t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Free disk space' metric under the 10 GB warning threshold →
    // amber tint + the 'checked … ago' freshness subtitle.
    '514_dashboard_low_disk': (t) async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Create → customize dialog for a museum edition — the option's
    // `detail` map carries curator metadata so MuseumMetadataCard
    // renders its Name/Version/date/size/emulator/UI-types/OS rows
    // above the resource fields (plain options render nothing).
    '515_museum_card': (t) async {
      await tapPick(t, 'Operating system');
      await t.tap(tileTitled('Windows 95'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await tapPick(t, 'Version');
      await t.tap(find.widgetWithText(ListTile, 'OSR2'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is DownloaderPageButton && w.label == 'Download',
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Report-a-problem step 0 — the two free-text fields with their
    // hint lines and the 'Review diagnostics' CTA (278 jumps straight
    // through to step 1 and ends in a snackbar).
    '516_report_step0': (t) async {
      await t.tap(find.byIcon(Icons.bug_report_outlined));
      for (
        var i = 0;
        i < 10 && find.text('Review diagnostics').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Step 0 with both fields filled — the typed problem statement
    // and repro steps render inside their multiline boxes.
    '518_report_filled': (t) async {
      await t.tap(find.byIcon(Icons.bug_report_outlined));
      for (
        var i = 0;
        i < 10 && find.text('Review diagnostics').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.byType(TextField).first,
        'Starting my Windows 11 VM after suspending it',
      );
      await t.enterText(
        find.byType(TextField).last,
        'The VM boots to a black screen and never reaches the login prompt.',
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Step 1 — 'Review diagnostics': the sanitised report in the
    // monospace box plus Back/Save/Open-as-issue/Copy actions. 278
    // taps Copy immediately so this content state is new.
    '517_report_review': (t) async {
      await t.tap(find.byIcon(Icons.bug_report_outlined));
      for (
        var i = 0;
        i < 10 && find.text('Review diagnostics').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Review diagnostics'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Activity time filter APPLIED — 'Last hour' excludes the seeded
    // November entries → the 'No operations match the current
    // filters' empty state with 'Clear filters' (229 only opens the
    // menu; 348 covers search-no-match, a different mechanism).
    '519_activity_time_filtered': (t) async {
      seedActivity(t, ActivityPage);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('All time'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      await t.tap(find.text('Last hour').last);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Requires action' FilterChip — the seeded failed snapshot op
    // qualifies → badge count on the chip + filtered list keeping
    // only the action-required row.
    '520_activity_requires_action': (t) async {
      seedActivity(t, ActivityPage);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Requires action'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // ProcessOutputDialog variants — each menu action routes through
    // runVmAction → runVmJson(command) whose `reply` becomes the
    // dialog body (same projection as '20_vm_process_output').
    // 522/523 need an active VM (`if (active)` menu entries).
    '521_wake_on_lan': menuItem('Wake on LAN'),
    '522_suspend_ram_output': menuItem('Suspend to RAM (guest sleep)'),
    '523_wake_guest_output': menuItem('Wake from guest sleep'),
    '524_shortcut_output': menuItem('Create desktop shortcut'),
    // VmMonitorCard states beyond the base render (393) and the
    // export menu (413): warning chips need cpu%>95 on the last
    // sample, the FilterChips toggle metric series visibility, and
    // the range segment widens the window past 5 minutes.
    '525_monitor_high_cpu': (t) async {
      await _seedMonitorMetrics(t, hotCpu: true);
    },
    '526_monitor_filters': (t) async {
      await _seedMonitorMetrics(t);
      for (final label in ['Network', 'Disk']) {
        await t.tap(find.widgetWithText(FilterChip, label));
        await t.pump(const Duration(milliseconds: 200));
      }
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '527_monitor_range_all': (t) async {
      await _seedMonitorMetrics(t);
      await t.tap(find.text('All'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Create wizard IMPORT path — 122-125 walk the download flow
    // (pickOsVersion). Selecting 'Import a disk image' swaps the
    // System step for a one-line hint and the Review step for an
    // 'Import a disk image' tile (no OS card / museum metadata).
    '528_wizard_import_system': (t) async {
      await t.tap(find.text('Import a disk image'));
      await t.pump(const Duration(milliseconds: 200));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Continue').hitTestable());
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '529_wizard_import_review': (t) async {
      await t.tap(find.text('Import a disk image'));
      await t.pump(const Duration(milliseconds: 200));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // _stepValid(1) passes on _import alone — Resources and
      // Integration keep their defaults, so four Continues reach
      // Review (same count as the download path's 125).
      for (var i = 0; i < 4; i++) {
        await t.tap(find.text('Continue').hitTestable());
        for (var j = 0; j < 6; j++) {
          await t.pump(const Duration(milliseconds: 200));
        }
      }
    },
    // Provision sub-dialogs — 117-120 capture the empty list
    // dialogs and 302/399/400/406/407 the populated editors; the
    // command form gets the fully-filled + reboot-checked state and
    // the file editor its four-field fill (407 ends post-Save on
    // the list, never on the editor itself).
    '530_provision_command': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Commands (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Commands (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Add command'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Two AlertDialogs are stacked — the form is the topmost.
      final dialog = find.byType(AlertDialog).last;
      final fields = find.descendant(
        of: dialog,
        matching: find.byType(TextField),
      );
      await t.enterText(fields.at(0), 'install-nginx');
      await t.enterText(fields.at(1), 'sudo apt-get install -y nginx');
      await t.enterText(fields.at(2), 'deployer');
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.descendant(of: dialog, matching: find.byType(Checkbox)));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '531_provision_file': (t) async {
      await pickOsVersion()(t);
      await drainBusy(t);
      await t.tap(find.text('Advanced options'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(find.text('Files to copy (0)'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Files to copy (0)'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Add file'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // PathPickerField's TextFormField builds a TextField too, so
      // the four fields order as host-path, guest-path, mode, owner.
      final dialog = find.byType(AlertDialog).last;
      final fields = find.descendant(
        of: dialog,
        matching: find.byType(TextField),
      );
      await t.enterText(fields.at(0), '/opt/payload.tar.gz');
      await t.enterText(fields.at(1), '/opt/payload');
      await t.enterText(fields.at(2), '0644');
      await t.enterText(fields.at(3), 'root:root');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // High-contrast theme variants (interactionHighContrast) — the
    // B/W accessibility palette AppTheme.highContrast produces.
    '532_hc_manager': (t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '533_hc_security': (t) async {
      await menuItem('Security (Secure Boot · TPM)')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Failed process output — wol on a slirp (non-bridge) guest is
    // refused by the backend; runVmAction maps the AppFailure to
    // ProcResult(1, '', userMessage) so the dialog paints 'Exit code:
    // 1' plus the stderr line in the error colour (20/521-524 are
    // all exit-0).
    '534_process_failed': menuItem('Wake on LAN'),
    // Updates dialog in its update-available state — the default
    // releaseCheck reports 99.0.0 so 'Installed:/Latest:' + notes +
    // 'Download update' render; 428 taps through to the no-asset
    // error, leaving this pre-tap frame uncaptured.
    '535_update_available': (t) async {
      await settingsItem('Check for updates')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Checking state — the releaseCheck future never completes
    // under FakeAsync so the dialog stays on its spinner frame.
    '536_updates_checking': (t) async {
      await settingsItem('Check for updates')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Beta channel — the Stable check resolves first, then the Beta
    // segment re-checks with includePrerelease=true.
    '537_updates_beta': (t) async {
      await settingsItem('Check for updates')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(SegmentedButton<String>),
          matching: find.text('Beta'),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Compact width (<640) swaps the NavigationRail for a bottom
    // NavigationBar and collapses app-bar labels — the only layout
    // branch the 1024x600/text200 sweeps never reach.
    '538_compact_manager': (t) async {},
    // Same compact axis on the heaviest pages — VmPage's 8-tab
    // TabBar and the dashboard/settings cards at 560px.
    '539_compact_vm_page': (t) async {},
    '540_compact_dashboard': (t) async {},
    '541_compact_settings': (t) async {},
    // Running Overview tab — 27_vm_page is the stopped landing; the
    // live state badge, health/metrics cards and guest-IP rows only
    // render with the VM up. No tab tap: Overview is index 0.
    '563_vm_overview_running': (t) async {},
    // Remaining main pages at compact width — ActivityPage's filter
    // bar, the OS catalogue grid, VmSettingsPage (its ≥1200px section
    // rail collapses) and the automation form.
    '564_compact_activity': (t) async {},
    '565_compact_catalog': (t) async {},
    '566_compact_vm_settings': (t) async {},
    '567_compact_automation': (t) async {},
    // Medium band (640–899): version grid drops to one column and the
    // manager keeps the full-width list — neither the compact navbar
    // nor the wide extended rail applies.
    '569_medium_versions': (t) async {},
    '570_medium_manager': (t) async {},
    '571_medium_vm_page': (t) async {},
    // VmSettingsPage sections without a dedicated scroll capture —
    // 490-495 cover boot/console/devices/display/storage/controller;
    // General (OS/ISO/img pickers), the top of Resources (Memory/CPU),
    // Network and Advanced tuning (extra_args) were never framed.
    '568_settings_general': (t) async {
      await scrollSettingsBodyTo(t, find.text('Guest OS'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '572_settings_resources': (t) async {
      await scrollSettingsBodyTo(t, find.text('CPU cores'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '573_settings_tuning': (t) async {
      await scrollSettingsBodyTo(t, find.text('Extra QEMU arguments'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 1.6 sits between normal and the 200% sweep — hasEnlargedText
    // (>1.5) flips prefersCompactControls so app-bar buttons collapse
    // to icons, without the full 200% reflow.
    '574_text160_manager': (t) async {},
    '575_text160_vm_page': (t) async {},
    '576_text160_settings': (t) async {},
    // Last major pages without a compact variant — the create form,
    // diagnostics sections, the embedded console and the edition
    // picker all reflow at 560px.
    '577_compact_create': (t) async {},
    '578_compact_diagnostics': (t) async {},
    '579_compact_console': (t) async {},
    '580_compact_option': (t) async {},
    // textScale 1.4 crosses showsActionLabels (>1.3) but not
    // hasEnlargedText (>1.5): ResponsiveAppAction icons appear while
    // prefersCompactControls keeps labelled buttons — a third state.
    '581_text140_manager': (t) async {},
    // High-contrast on more surfaces — 532/533 covered Manager and
    // the security view; the B/W palette hits every page differently.
    '582_hc_vm_page': (t) async {},
    '583_hc_settings': (t) async {},
    '584_hc_delete_dialog': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final item = find.text('Delete').last;
      await t.scrollUntilVisible(
        item,
        -250,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(item);
    },
    '586_hc_dashboard': (t) async {},
    // Last unrouted page at compact width — the guided wizard's step
    // forms reflow at 560px.
    '585_compact_wizard': (t) async {},
    // Updates dialog in Spanish — translated CTA buttons
    // ('Buscar actualizaciones' tile, 'Cancelar'/'Descargar').
    '587_es_updates': (t) async {
      await settingsItem('Buscar actualizaciones')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Worst-case reflow: compact width AND 200% text together —
    // size+textScale compose on the same capture.
    '588_text200_compact_manager': (t) async {},
    // Modal dialog at 560px — AlertDialog insets go near-full-width.
    // (The Manager ⋯ menu collapses differently at compact width, so
    // the updates dialog via Settings is the reliable modal here.)
    // Axis intersections never captured together — es locale under
    // compact width (navbar labels in Spanish), es at 200% text and
    // high-contrast at compact width.
    '590_es_compact_manager': (t) async {},
    '591_es_text200_manager': (t) async {},
    '592_hc_compact_manager': (t) async {},
    // es × HC — locale and theme intersecting for the first time.
    '593_es_hc_manager': (t) async {},
    // HC × 200% text — the accessibility theme under maximum scale.
    '594_hc_text200_security': (t) async {
      await menuItem('Security (Secure Boot · TPM)')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Delete' unreachable at 200% on the Manager row menu too —
    // same PopupMenuButton clip as 550_text200_vm_menu; the golden
    // documents the open menu with the destructive item cut off.
    // Quad intersection — es locale + HC theme + compact width +
    // shell chrome, all at once.
    '596_es_hc_compact_manager': (t) async {},
    // HC on the two remaining main pages.
    '597_hc_activity': (t) async {},
    '598_hc_automation': (t) async {},
    '599_shell_dashboard': (t) async {},
    '600_shell_manager': (t) async {},
    '601_shell_create': (t) async {},
    '602_shell_automation': (t) async {},
    '603_shell_activity': (t) async {},
    '604_shell_diagnostics': (t) async {},
    '605_shell_settings': (t) async {},
    '606_shell_vm_page': (t) async {},
    '607_shell_vm_settings': (t) async {},
    '608_shell_manager_running': (t) async {},
    '609_shell_hc_manager': (t) async {},
    '610_shell_es_dashboard': (t) async {},
    '611_shell_compact_vm_page': (t) async {},
    '612_shell_medium_settings': (t) async {},
    '613_shell_vm_settings_devices': (t) async {},
    '614_shell_vm_page_running': (t) async {},
    '615_shell_manager_stopped': (t) async {},
    '616_shell_manager_stale': (t) async {},
    '617_shell_text200_manager': (t) async {},
    '618_shell_es_vm_page': (t) async {},
    '619_shell_backend_down': (t) async {},
    '620_shell_library_error': (t) async {},
    '621_shell_diagnostics_error': (t) async {},
    '622_shell_vm_page_down': (t) async {},
    // 680 — the Activity rail badge counts in-flight ops; every prior
    // shell golden ran with an empty activity log, so the Badge.count
    // never rendered. The active clone also dims debian-12's row via
    // busyOperationProvider — both chrome states in one frame.
    '680_shell_activity_badge': (t) async {
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(Manager)),
      ).read(activityProvider.notifier);
      notifier.start(OperationKind.clone, 'debian-12');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Bottom-of-page states — long pages build their tail lazily, so
    // the default captures never show the last sections. Fixed drags
    // clamp at the scroll edge; the seeded content is static so the
    // resulting frame is deterministic.
    '623_settings_bottom': (t) async {
      for (var i = 0; i < 12; i++) {
        await t.dragFrom(const Offset(700, 400), const Offset(0, -800));
        await t.pump(const Duration(milliseconds: 120));
      }
      await t.pump(const Duration(milliseconds: 400));
    },
    '624_diagnostics_bottom': (t) async {
      for (var i = 0; i < 14; i++) {
        await t.dragFrom(const Offset(700, 400), const Offset(0, -800));
        await t.pump(const Duration(milliseconds: 120));
      }
      await t.pump(const Duration(milliseconds: 400));
    },
    '625_automation_bottom': (t) async {
      for (var i = 0; i < 14; i++) {
        await t.dragFrom(const Offset(700, 400), const Offset(0, -800));
        await t.pump(const Duration(milliseconds: 120));
      }
      await t.pump(const Duration(milliseconds: 400));
    },
    // Dashboard's card stack (attention → metrics → actions → museum)
    // overflows the default viewport — the tail cards only build on
    // scroll, same lazy-list gap as 623-625.
    '626_dashboard_bottom': (t) async {
      for (var i = 0; i < 12; i++) {
        await t.dragFrom(const Offset(700, 400), const Offset(0, -800));
        await t.pump(const Duration(milliseconds: 120));
      }
      await t.pump(const Duration(milliseconds: 400));
    },
    // Deep history — seedActivity's 3 rows fit without scrolling;
    // 16 finished ops force the list into its scrolled regime and
    // show the oldest entries + scroll extent.
    '627_activity_long': (t) async {
      seedActivity(t, ActivityPage);
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      for (var i = 0; i < 13; i++) {
        notifier.update(
          notifier.start(
            i.isEven ? OperationKind.start : OperationKind.stop,
            i.isEven ? 'debian-12' : 'windows-11',
            at: DateTime(2026, 11, 3, 8, i),
          ),
          const OperationState.succeeded(null),
          at: DateTime(2026, 11, 3, 8, i, 30),
        );
      }
      for (var i = 0; i < 10; i++) {
        await t.dragFrom(const Offset(700, 400), const Offset(0, -800));
        await t.pump(const Duration(milliseconds: 120));
      }
      await t.pump(const Duration(milliseconds: 400));
    },
    // 628 — 15-VM library (seedManyVms in earlySetup): the list
    // scrolls and the details pane coexists with a long inventory.
    '628_manager_many_vms': (t) async {},
    // 629 — same library in compact grid mode (two 'View' cycles).
    '629_manager_many_grid': (t) async {
      await t.tap(find.text('View').first);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('View').first);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 630 — mode-1 cards view on the 15-VM library (one 'View' cycle);
    // completes the view-mode × density matrix (90/91 cover 3 VMs).
    '630_manager_many_cards': (t) async {
      await t.tap(find.text('View').first);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 631 — scrolled to the bottom of the 15-row list: last VMs
    // alphabetically + the scroll extent the 3-row fixture hides.
    '631_manager_many_bottom': (t) async {
      for (var i = 0; i < 10; i++) {
        await t.dragFrom(const Offset(300, 400), const Offset(0, -800));
        await t.pump(const Duration(milliseconds: 120));
      }
      await t.pump(const Duration(milliseconds: 400));
    },
    // 632 — 15-VM library on the dashboard: metrics counts and the
    // attention card aggregate the mixed inventory (1 running fedora,
    // 1 stale zorin via the axis seeds).
    '632_dashboard_many_vms': (t) async {},
    // 633 — 'debian' over the 15-VM library matches two rows
    // (debian-12 + debian-web) — a multi-hit filter, unlike 448's
    // single-survivor case on the 3-VM fixture.
    '633_manager_many_search': (t) async {
      await t.enterText(find.byType(TextField).first, 'debian');
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 634 — 20-version catalogue: the version grid's scrollable
    // regime the 3-version _captureOs never reaches.
    '634_versions_many': (t) async {},
    // 635 — Snapshots tab with a 12-entry history: 32/36 render the
    // empty state (snapshots defaults to const []), so the populated
    // scrollable tab has never been captured.
    '635_snapshots_tab': vmTab('Snapshots'),
    // 636-638 — VmPage tabs on a populated conf: Disks media tiles,
    // the full settings form (Hardware), and the Network section —
    // all embedded at tab width, a context the standalone
    // VmSettingsPage captures never show.
    '636_disks_tab_media': vmTab('Disks'),
    '637_hw_tab_rich': vmTab('Hardware'),
    '638_network_tab_rich': vmTab('Network'),
    // 639 — Overview is the default tab (no vmTab needed).
    '639_overview_rich': (t) async {},
    // 640 — Logs tab with the 'Search logs' field filtering the seeded
    // entries — 38 only shows the unfiltered list.
    '640_logs_filtered': (t) async {
      seedActivity(t, VmPage);
      await vmTab('Logs')(t);
      await t.enterText(find.byType(TextField).first, 'snapshot');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 641-643 — the last three ?status= deep-links. paused needs the
    // structured registry seed (backendSetup); favorite/new ride the
    // same prefs as their bare-Manager twins 416/376 and need pumps
    // for the async pref loads.
    '641_shell_manager_paused': (t) async {},
    '642_shell_manager_favorite': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '643_shell_manager_new': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 644 — ?section=boot,network is the exact string the VM row menu
    // pushes (manager_vm_menu 'Boot & firmware + Network' entry).
    '644_shell_vm_settings_boot_network': (t) async {},
    // 645/646 — multi-select mode: the app-bar 'Select' action swaps
    // row leadings for checkboxes and mounts the batch toolbar; 646
    // adds 'Select all' over a mixed-state fleet.
    '645_manager_select_mode': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '646_manager_selection_mixed': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Select all'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 647/648 — the batch review dialog: per-VM CheckboxListTiles let
    // the user exclude machines before confirming; 647 unchecks one
    // row to show partial inclusion on the destructive path.
    '647_batch_review_delete': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Select all'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final toolbar = find.ancestor(
        of: find.text('Select all'),
        matching: find.byType(Card),
      );
      await t.tap(find.descendant(of: toolbar, matching: find.text('Delete')));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(CheckboxListTile, 'windows-11'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '648_batch_review_start': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Select all'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final toolbar = find.ancestor(
        of: find.text('Select all'),
        matching: find.byType(Card),
      );
      await t.tap(find.descendant(of: toolbar, matching: find.text('Start')));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 649 — 'Edit tags' skips the review dialog and opens the tag
    // editor directly; multi-target starts empty and hides the
    // 'collection:vm' suggestion forms (single-target only).
    '649_batch_tags_dialog': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Select all'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final toolbar = find.ancestor(
        of: find.text('Select all'),
        matching: find.byType(Card),
      );
      await t.tap(
        find.descendant(of: toolbar, matching: find.text('Edit tags')),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(find.byType(TextField).last, 'la');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 650/651 — tag FilterChips: catalog tags carry the sell avatar,
    // user tags the deterministic colour dot; tapping one filters the
    // list (combined with the status filter and the search needle).
    '650_manager_tag_filter': (t) async {
      await t.tap(find.widgetWithText(FilterChip, 'server'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '651_manager_tag_filter_user': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(FilterChip, 'lab'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 652 — selection mode over the GRID view: checkboxes render on
    // the tiles (manager_rows_grid), a different code path than the
    // list-row Checkbox captured by 645/646.
    '652_selection_grid': (t) async {
      await t.tap(find.byTooltip('List view'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.byTooltip('Card view'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 653 — mid-drag: the pointer stays down through the capture so
    // the feedback bubble, the 0.4-opacity source row and the
    // 'Drop here to ungroup' zone (only mounted while _draggingVm)
    // all render. gesture.up is deferred to tearDown.
    '653_vm_drag_mid': (t) async {
      final row = find
          .ancestor(of: find.text('debian-12'), matching: find.byType(ListTile))
          .first;
      final gesture = await t.startGesture(t.getCenter(row));
      addTearDown(gesture.up);
      await t.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, -80));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 654 — complete drag of debian-12 onto the 'lab' collection
    // header: moveTo + up fires onAcceptWithDetails →
    // _assignToCollection → the row lands under the group ('2
    // machines').
    '654_vm_drop_group': (t) async {
      final row = find
          .ancestor(of: find.text('debian-12'), matching: find.byType(ListTile))
          .first;
      final header = find.widgetWithText(ListTile, 'lab').first;
      final gesture = await t.startGesture(t.getCenter(row));
      await t.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(t.getCenter(header));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await gesture.up();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 655 — drag held OVER the 'lab' header: the drop target's
    // primary border highlight + feedback bubble + dimmed source all
    // render (pointer stays down through the capture).
    '655_vm_drop_highlight': (t) async {
      final row = find
          .ancestor(of: find.text('debian-12'), matching: find.byType(ListTile))
          .first;
      final header = find.widgetWithText(ListTile, 'lab').first;
      final gesture = await t.startGesture(t.getCenter(row));
      addTearDown(gesture.up);
      await t.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(t.getCenter(header));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 656 — grouped ubuntu dragged onto 'Drop here to ungroup': the
    // membership tag is stripped and the row rejoins the flat list.
    '656_vm_ungroup_drop': (t) async {
      final row = find
          .ancestor(
            of: find.text('ubuntu-24.04'),
            matching: find.byType(ListTile),
          )
          .first;
      final gesture = await t.startGesture(t.getCenter(row));
      await t.pump(const Duration(milliseconds: 600));
      // The ungroup zone mounts at the list end while dragging —
      // scroll it into view, then drop on its centre.
      final zone = find.text('Drop here to ungroup');
      await t.ensureVisible(zone);
      await t.pump(const Duration(milliseconds: 200));
      await gesture.moveTo(t.getCenter(zone));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await gesture.up();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 657 — multi-select drag: debian+windows checked, dragging
    // debian shows the 'debian-12 (+1)' feedback bubble.
    '657_drag_multi_feedback': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final boxes = find.byType(Checkbox);
      await t.tap(boxes.at(0));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(boxes.at(2));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final row = find
          .ancestor(of: find.text('debian-12'), matching: find.byType(ListTile))
          .first;
      final gesture = await t.startGesture(t.getCenter(row));
      addTearDown(gesture.up);
      await t.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, -80));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 658 — nested 'lab/prod' membership tags render the depth-1
    // 'prod' header indented under 'lab' (no interaction needed).
    '658_manager_nested_groups': (t) async {},
    // 659 — drag debian-12 onto the depth-1 'prod' header: the drop
    // assigns the nested path 'lab/prod'.
    '659_vm_drop_nested': (t) async {
      final row = find
          .ancestor(of: find.text('debian-12'), matching: find.byType(ListTile))
          .first;
      final header = find.widgetWithText(ListTile, 'prod').first;
      final gesture = await t.startGesture(t.getCenter(row));
      await t.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(t.getCenter(header));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await gesture.up();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 660 — tap the 'lab' group header: collapses to chevron_right
    // and hides its member rows (state persists via _saveCollapsedGroups).
    '660_manager_group_collapsed': (t) async {
      await t.tap(find.widgetWithText(ListTile, 'lab').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 661 — the group header's ⋯ menu: bulk lifecycle + rename/delete.
    '661_manager_group_menu': (t) async {
      final header = find.widgetWithText(ListTile, 'lab').first;
      await t.tap(
        find.descendant(
          of: header,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 662 — declared-but-empty collection renders a '0 machines' header.
    '662_manager_empty_collection': (t) async {},
    // 663 — group menu → Rename collection → plain-text dialog
    // prefilled with the current path; type the new name.
    '663_manager_rename_dialog': (t) async {
      final header = find.widgetWithText(ListTile, 'lab').first;
      await t.tap(
        find.descendant(
          of: header,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Rename collection'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'infra',
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 664 — group menu → Delete collection → destructive confirm
    // ('Its machines stay, only the grouping is removed').
    '664_manager_delete_collection': (t) async {
      final header = find.widgetWithText(ListTile, 'lab').first;
      await t.tap(
        find.descendant(
          of: header,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Delete collection'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 665 — 'Shut down' → review → Continue with runVmJsonDelay
    // configured: ubuntu's powerdown stays in flight, so the batch
    // toolbar renders the spinner + 'A batch operation is in
    // progress' DisabledReasons instead of the live buttons.
    '665_batch_busy': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Select all'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final toolbar = find.ancestor(
        of: find.text('Select all'),
        matching: find.byType(Card),
      );
      await t.tap(
        find.descendant(of: toolbar, matching: find.text('Shut down')),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Continue'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 666 — VmPage 'Start' with runVmJson hung: _busy disables every
    // action button, kills the Advanced menu and shows the spinner.
    '666_vmpage_action_busy': (t) async {
      await t.tap(find.widgetWithText(FilledButton, 'Start'));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 667-669 — remaining ?section= ids through the real router,
    // against ubuntu-24.04 so the earlySetup conf extras apply.
    '667_shell_vm_settings_general_resources': (t) async {},
    '668_shell_vm_settings_display': (t) async {},
    '669_shell_vm_settings_console_tuning': (t) async {},
    // 949-955 — remaining single-section ?section= ids.
    '949_shell_vm_settings_general': (t) async {},
    '950_shell_vm_settings_resources': (t) async {},
    '951_shell_vm_settings_boot': (t) async {},
    '952_shell_vm_settings_devices': (t) async {},
    '953_shell_vm_settings_sharing': (t) async {},
    '954_shell_vm_settings_console': (t) async {},
    '955_shell_vm_settings_tuning': (t) async {},
    // 670 — deep link to a VM that does not exist. VmPage stays
    // optimistic (exists=true) until libraryPoolsProvider resolves —
    // pump well past the scan so the 'not found' body renders.
    '670_shell_vm_not_found': (t) async {
      // libraryPoolsProvider resolves through real host IO (probe +
      // freeSpaceBytes) — give it a real-async window, then pump so
      // the resolved fallback conf flips VmPage to 'not found'.
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 671 — the graceful-vs-force stop dialog itself: 183/433 tap
    // through it to the grace snackbars but the choice UI was never
    // captured (Cancel / Force stop destructive / Shut down filled).
    '671_manager_stop_dialog': (t) async {
      await t.tap(find.byIcon(Icons.stop_circle).first);
      for (
        var i = 0;
        i < 15 &&
            find
                .descendant(
                  of: find.byType(AlertDialog),
                  matching: find.text('Force stop'),
                )
                .evaluate()
                .isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 672 — same dialog, 'Force stop' branch: StopVm → runVmJson
    // 'kill' succeeds → the row flips running → stopped in place.
    '672_force_stop_done': (t) async {
      await t.tap(find.byIcon(Icons.stop_circle).first);
      for (
        var i = 0;
        i < 15 &&
            find
                .descendant(
                  of: find.byType(AlertDialog),
                  matching: find.text('Force stop'),
                )
                .evaluate()
                .isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Force stop'),
        ),
      );
      // The kill only flips _vmStates until the next _getVms — the
      // .pid file still reports a live pid, so the refresh would
      // resurrect 'running'. Delete it like a real process exit.
      File('${_vmDir.path}/debian-12/debian-12.pid').deleteSync();
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 673/674 — Snapshots tab with a backend snapshot TREE: indented
    // '└─' hierarchy rows + per-node delete-branch icons (SNAP-04).
    '673_snapshots_tree_tab': vmTab('Snapshots'),
    '674_snapshot_branch_delete': (t) async {
      await vmTab('Snapshots')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byIcon(Icons.delete_sweep_outlined).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 675 — select the over-long VM so the details pane renders the
    // same name under the same ellipsis budget as the row title.
    '675_manager_long_name': (t) async {
      await t.tap(find.textContaining('very-long-vm-name'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 676 — five user tags exceed the row badge cap (3 chips + '+N'):
    // the subtitle Wrap must collapse the overflow, not grow the row.
    '676_manager_tag_overflow': (t) async {},
    // 677 — the History header's bulk affordance: 'Retry all (N)'
    // re-dispatches every unattended-retryable failure at once (the
    // per-entry 'Retry' tooltip covers the single-op path in 178/218).
    '677_activity_retry_all': (t) async {
      final notifier = ProviderScope.containerOf(
        t.element(find.byType(ActivityPage)),
      ).read(activityProvider.notifier);
      notifier.update(
        notifier.start(
          OperationKind.delete,
          'debian-12',
          retrySpec: const RetrySpec(
            command: 'delete-plan',
            arguments: ['--vm', 'debian-12.conf', '--delete-plan'],
          ),
          at: DateTime(2026, 11, 3, 9, 50),
        ),
        const OperationState.failed(
          code: 'E_IO',
          message: 'backend refused',
          retryable: true,
        ),
        at: DateTime(2026, 11, 3, 9, 55),
      );
      await t.pump();
      await t.tap(find.text('Retry all (1)'));
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 678 — 'Lock with PIN' on an unlocked VM: showPinDialog's
    // confirm variant — two obscure fields (PIN + Confirm PIN).
    '678_vm_lock_dialog': menuItem('Lock with PIN'),
    // 679 — pristine unlock dialog (298 only captured the 'Wrong PIN'
    // error variant): single PIN field, no error text.
    '679_vm_unlock_dialog': menuItem('Unlock (PIN)'),
    // text200 stress on the newest surfaces — the 9-button batch
    // toolbar, the per-VM review dialog and the snapshot tree are
    // the most overflow-prone shapes added since the original sweep.
    '681_text200_selection_toolbar': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Select all'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '682_text200_batch_review': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Select all'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final toolbar = find.ancestor(
        of: find.text('Select all'),
        matching: find.byType(Card),
      );
      await t.tap(
        find.descendant(of: toolbar, matching: find.text('Shut down')),
      );
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '683_text200_snapshots_tree': vmTab('Snapshots'),
    // More text200 stress — the guest-files dialog (toolbar + rows),
    // the Activity filter-chip row and the VmPage action bar are the
    // widest single-line control strips in the app.
    '684_text200_guest_files': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '685_text200_activity_filters': (t) async {
      seedActivity(t, ActivityPage);
      await t.pump();
    },
    // es variants of the post-sweep surfaces — translated chrome on
    // the newest UI (batch review, snapshot tree, guest-files).
    '687_es_batch_review': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Seleccionar todas'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final toolbar = find.ancestor(
        of: find.text('Seleccionar todas'),
        matching: find.byType(Card),
      );
      await t.tap(find.descendant(of: toolbar, matching: find.text('Apagar')));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '688_es_snapshots_tree': vmTab('Snapshots'),
    '689_es_guest_files': (t) async {
      await menuItem('Archivos del invitado…')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // HC variants of the same post-sweep surfaces — the B/W palette
    // on dialogs/lists the base HC set never reached.
    '690_hc_guest_files': (t) async {
      await menuItem('Guest files…')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '691_hc_batch_review': (t) async {
      await t.tap(find.byIcon(Icons.checklist));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Select all'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final toolbar = find.ancestor(
        of: find.text('Select all'),
        matching: find.byType(Card),
      );
      await t.tap(
        find.descendant(of: toolbar, matching: find.text('Shut down')),
      );
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '692_hc_snapshots_tree': vmTab('Snapshots'),
    // es on the remaining top-level pages — op-kind labels, run
    // statuses and catalog chrome were never captured translated.
    '693_es_activity': (t) async {
      seedActivity(t, ActivityPage);
      await t.pump();
    },
    '694_es_automation': (t) async {},
    '695_es_catalog': (t) async {},
    // es on Diagnostics, the Create picker and the wizard — the last
    // top-level surfaces without a translated golden.
    '696_es_diagnostics': (t) async {},
    '697_es_create': (t) async {},
    '698_es_wizard': (t) async {},
    // HC on the remaining pages + the VmPage Overview tab at 200% —
    // the conf key/value grid is the last big form without scale stress.
    '699_hc_diagnostics': (t) async {},
    '700_hc_catalog': (t) async {},
    '701_text200_vmpage_overview': (t) async {},
    '702_text200_hw_tab': vmTab('Hardware'),
    '703_text200_network_tab': vmTab('Network'),
    // Remaining VmPage tabs at 200% — media InfoTiles and the seeded
    // activity-log rows are the last unscaled tab surfaces.
    '704_text200_disks_tab': vmTab('Disks'),
    '705_text200_logs_tab': (t) async {
      seedActivity(t, VmPage);
      await vmTab('Logs')(t);
    },
    // Last two VmPage tabs at 200% — Console connect controls on a
    // running VM, Operations with the seeded op registry + events.
    '706_text200_console_tab': vmTab('Console'),
    '707_text200_operations_tab': (t) async {
      await vmTab('Operations')(t);
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 720 — guest-agent dialog at 200%: fixed 480px width + a Wrap of
    // ~15 buttons/fields — same overflow class as the snapshots bug.
    '720_text200_guest_agent': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 721 — stats chips ('cpus 4'/'mem 4.0 GB') in the action bar at
    // 200% — chip labels scale inside the crowded control strip.
    '721_text200_stats_chips': (t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 722 — es variant of the write-mode opt-in: '133_guest_files_
    // write' goldens the EN confirm; this fixes '¿Activar modo
    // escritura?' plus the translated toggle tooltip.
    '722_es_guest_write_confirm': (t) async {
      await menuItem('Archivos del invitado…')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byTooltip('Solo lectura — activar modo escritura'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 723-727 — 'Verify image' menu path (verifiedArchives cap +
    // conf iso= key): chunkcheck output lands in the shared 'Command
    // output' dialog — pass/fail payloads plus es/HC/text200 variants
    // of the stderr-channel chrome.
    '723_verify_image': menuItem('Verify image'),
    '724_verify_image_failed': menuItem('Verify image'),
    '725_es_verify_failed': menuItem('Verificar imagen'),
    '726_hc_verify_failed': menuItem('Verify image'),
    '727_text200_verify_failed': menuItem('Verify image'),
    // 728/729 — VmSettingsPage load failure: 'ghost-vm' has no .conf
    // on disk so the sync store's readAsStringSync throws inside
    // _load → the 'Unable to load configuration' + Retry branch.
    '728_settings_load_failed': (t) async {},
    '729_es_settings_load_failed': (t) async {},
    // 730/731 — VmPage on a vmName with no .conf: vmConfPathForProvider
    // falls back to the primary pool path (non-null) but the file
    // check fails → the 'Virtual machine not found' body branch.
    '730_vmpage_not_found': (t) async {},
    '731_es_vmpage_not_found': (t) async {},
    // 732/733 — Activity op-detail dialog: tile tap → AlertDialog with
    // absolute time · Duration · status, the monospace message and
    // 'Open machine'/'Copy report'/'Close' (the router makes canOpen
    // true so all three actions render).
    '732_activity_op_detail': (t) async {
      seedActivity(t, ActivityPage);
      await t.pump();
      await t.tap(find.textContaining('guest agent did not respond'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '733_es_activity_op_detail': (t) async {
      seedActivity(t, ActivityPage);
      await t.pump();
      await t.tap(find.textContaining('guest agent did not respond'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 734 — live-op output dialog: a running op with streamed output
    // makes its card tappable → AlertDialog(title=target, mono output,
    // Dismiss). Distinct from the history _showDetail captured in 732.
    '734_activity_op_output': (t) async {
      seedRunningOpOutput(t, ActivityPage);
      await t.pump();
      await t.tap(find.text('Clone — debian-12'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 735 — Dashboard 'Recent activity' HistoryEntryTile dialog — the
    // operation_tile.dart variant ('when · Duration · status' +
    // Open machine/Copy report/Close), distinct from _HistoryTile's
    // Started/Finished format captured in 732.
    '735_dashboard_entry_detail': (t) async {
      seedActivity(t, DashboardPage);
      await t.pump();
      // 'Recent activity' is the last section of the lazy ListView —
      // scroll it into the tree before the tile exists to tap.
      await t.scrollUntilVisible(
        find.textContaining('guest agent did not respond'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.textContaining('guest agent did not respond'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 736-738 — variants of the two tile dialogs: es on the live-op
    // output dialog (the tap finder uses the locale-independent
    // target name — the title translates to 'Clonar — debian-12'),
    // HC on the dashboard entry detail, 200% text on the output
    // dialog (mono block + wrap toggle at max scale).
    '736_es_op_output': (t) async {
      seedRunningOpOutput(t, ActivityPage);
      await t.pump();
      // Exact title — 'debian-12' alone also matches the degraded-
      // watch banner ('…en pausa durante debian-12…').
      await t.tap(find.text('Clonar — debian-12'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '737_hc_entry_detail': (t) async {
      seedActivity(t, DashboardPage);
      await t.pump();
      await t.scrollUntilVisible(
        find.textContaining('guest agent did not respond'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.textContaining('guest agent did not respond'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '738_text200_op_output': (t) async {
      seedRunningOpOutput(t, ActivityPage);
      await t.pump();
      await t.tap(find.text('Clone — debian-12'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 739-741 — remaining variant axes on the tile dialogs: HC and
    // 200% text on the _HistoryTile detail (732/733 cover EN/es), es
    // on the Dashboard HistoryEntryTile detail (735/737 cover EN/HC).
    '739_hc_activity_detail': (t) async {
      seedActivity(t, ActivityPage);
      await t.pump();
      await t.tap(find.textContaining('guest agent did not respond'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '740_text200_activity_detail': (t) async {
      seedActivity(t, ActivityPage);
      await t.pump();
      await t.tap(find.textContaining('guest agent did not respond'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '741_es_entry_detail': (t) async {
      seedActivity(t, DashboardPage);
      await t.pump();
      await t.scrollUntilVisible(
        find.textContaining('guest agent did not respond'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.textContaining('guest agent did not respond'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 742-744 — Disks tab maintenance buttons funnel through VmPage
    // _run → runVmJson → showProcessOutputDialog. 'Compact disk' and
    // 'Repair disk' are destructive-gated ('Confirm machine action' →
    // Continue, same dialog as 161); 'Check disk' fires directly. The
    // seeded envelopes mirror the real quickemu-vm data payloads
    // (compact→{'compacted':…}, check/repair→{'disk','repair',
    // 'healthy','report'}), which _actionOutput projects as compact
    // JSON — the honest body these commands actually produce.
    '742_disks_compact_output': (t) async {
      await vmTab('Disks')(t);
      await t.tap(find.text('Compact disk'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Continue'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '743_disks_check_output': (t) async {
      await vmTab('Disks')(t);
      await t.tap(find.text('Check disk'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '744_disks_repair_output': (t) async {
      await vmTab('Disks')(t);
      await t.tap(find.text('Repair disk'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Continue'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 745 — Console tab SPICE connect success path: the seeded .ports
    // advertises spice,5930 but nothing listens (506's refusal). Rebind
    // the file to a live loopback listener so Socket.connect succeeds →
    // 'External viewer opened…' + launchSpiceViewer on the fake.
    '745_spice_connect_opened': (t) async {
      final srv = await t.runAsync(
        () => ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      );
      addTearDown(() => srv?.close());
      srv?.listen((c) => c.destroy());
      File('${_vmDir.path}/ubuntu-24.04/ubuntu-24.04.ports')
          .writeAsStringSync('ssh,2222\nspice,${srv!.port}\n');
      await vmTab('Console')(t);
      await t.tap(find.text('Refresh ports'));
      await t.pump();
      await t.tap(find.text('Connect / reconnect'));
      // The connect + viewer launch are real async — drain like 506.
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)),
        );
        await t.pump(const Duration(milliseconds: 150));
      }
    },
    // 746 — 'Open viewer in full screen' SwitchListTile flipped on —
    // the _fullscreen flag feeds launchSpiceViewer(fullscreen:).
    '746_console_fullscreen_toggle': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Open viewer in full screen'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 747 — guest addresses ready (same guestIp seed as 320) → per-row
    // 'Copy' → 'Address copied' snackbar. The rows rendered in 320
    // were never tapped.
    '747_guest_addr_copy_snack': (t) async {
      await vmTab('Console')(t);
      for (
        var i = 0;
        i < 10 && find.text('Guest addresses').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // LabeledIconButton is icon-only — 'Copy' is the tooltip/a11y
      // label, not a Text widget.
      await t.scrollUntilVisible(
        find.byTooltip('Copy').first,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.byTooltip('Copy').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 748-752 — REL-003 capability-skew findings on Diagnostics. The
    // shared harness pins capabilityManifestProvider to null (the
    // asset future never resolves in FakeAsync), so these opt into
    // the real bundled manifest via interactionManifestSkew; each
    // backendSetup then steers detectCapabilitySkew to one finding
    // kind. Warning kinds land in 'Needs attention' at the top;
    // degradedBackendFeatures is info-level and lives in 'Backend
    // compatibility' further down — 750 scrolls to it.
    '748_diag_skew_min_version': (t) async {},
    '749_diag_skew_legacy': (t) async {},
    '750_diag_skew_degraded': (t) async {
      await t.scrollUntilVisible(
        find.text('Degraded backend features'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '751_diag_skew_missing_tool': (t) async {},
    '752_es_diag_skew_min_version': (t) async {},
    // 753-755 — remaining Diagnostics sections: VFIO empty result and
    // the NET-11 hazard InfoTiles (431's seeds carry no class/flags),
    // plus the plugin Run → args → output path (296 stops at the
    // args dialog).
    '753_diag_vfio_empty': (t) async {
      await diagVfioScan(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // The result rows render ABOVE the scan tile — centre the empty
      // note itself or it stays above the fold (same trap as 735).
      await t.ensureVisible(find.text('No passthrough candidates'));
      await t.pump();
    },
    '754_diag_vfio_hazards': (t) async {
      await diagVfioScan(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Hazard InfoTiles sit under each device row, above the button —
      // bring the first warning into view.
      await t.ensureVisible(find.textContaining('Host is using this NIC'));
      await t.pump();
    },
    '755_plugin_run_output': (t) async {
      final scrollable = find.byType(Scrollable).first;
      for (
        var i = 0;
        i < 30 && find.text('quickemu-plugin-screenoff').evaluate().isEmpty;
        i++
      ) {
        await t.drag(scrollable, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.scrollUntilVisible(
        find.text('quickemu-plugin-screenoff'),
        -300,
        scrollable: scrollable,
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Run').last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Args dialog → type a flag → confirm 'Run' (FilledButton — the
      // row's own trigger is a TextButton.icon, so no ambiguity).
      await t.enterText(find.byType(TextField).last, '--once');
      await t.tap(find.widgetWithText(FilledButton, 'Run'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 709 — the export-snapshot dialog with 'Linked clone (fast)'
    // selected; 152 only ever shows the Full-clone default.
    '709_snapshot_export_linked': (t) async {
      await vmTab('Snapshots')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byIcon(Icons.ios_share).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Linked clone (fast)'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 710 — SNAP-03's RAM branch: 'daily-2026-11-02' carries
    // vm-state-size>0, so its Apply confirm warns about resuming
    // with saved RAM; 174 only exercises the disk-only row.
    '710_apply_snapshot_memory': (t) async {
      await vmTab('Snapshots')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Apply').last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 717 — running VM + seeded --stats envelope → the action bar's
    // 'cpus N'/'mem X' chips. First capture to render _MetricsChips;
    // it also locks in the cpuCount/balloonBytes fix (the raw
    // cpus/memory accessors never parse the QMP envelope).
    '717_vmpage_stats_chips': (t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '595_text200_manager_menu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final item = find.text('Delete').last;
      await t.scrollUntilVisible(
        item,
        -250,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(item);
    },
    '589_compact_updates_dialog': (t) async {
      await settingsItem('Check for updates')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Translated surfaces — es.po has real msgstr coverage; these are
    // the first non-English goldens in the suite.
    '542_es_manager': (t) async {},
    '543_es_vm_page': (t) async {},
    '544_es_settings': (t) async {},
    // Text-scale on dialogs — the _text200 sweep only iterates `pages`,
    // so modal surfaces never saw 200% type. VmSecurityView's tile grid,
    // the shortcuts table and the snapshot-delete confirm are the
    // overflow-prone shapes.
    '545_text200_security': (t) async {
      await menuItem('Security (Secure Boot · TPM)')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '546_text200_shortcuts': settingsTile('Keyboard shortcuts'),
    '547_text200_snapshot_delete': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.delete_outline).first);
      await t.pump();
    },
    // The standalone VM settings form — dozens of fields at 200% is
    // the densest overflow surface in the app.
    '548_text200_vm_settings': (t) async {},
    // Updates dialog at 200% — SegmentedButton + notes + actions.
    '549_text200_updates': (t) async {
      await settingsItem('Check for updates')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // VM actions menu at 200% — 'Delete' is the last item and sits
    // below the popup's reachable edge even after scrolling (the tap
    // misses, which is itself the finding: the destructive entry is
    // effectively unreachable at 200% text scale).
    '550_text200_vm_menu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final item = find.text('Delete').last;
      await t.scrollUntilVisible(
        item,
        -500,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(item, warnIfMissed: false);
    },
    // Translated modal chrome — 'Eliminar'/'Cancelar' buttons and the
    // confirm body in Spanish (es.po covers the dialog strings). The
    // row's action tile is tapped directly: the ⋯ menu's Delete entry
    // sits below the lazy-built fold and menuItem can't reach it.
    '551_es_delete_dialog': (t) async {
      await t.tap(find.text('Eliminar').last);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // VmSecurityView in Spanish — the tile descriptions are translated
    // even though the menu label keeps 'Secure Boot · TPM' verbatim.
    '552_es_security': (t) async {
      await menuItem('Seguridad (Secure Boot · TPM)')(t);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // VmPage tabs on a RUNNING vm — 35/36 cover Console+Snapshots;
    // the .ports seed makes Network live, Disks may probe the guest.
    '554_hw_running': vmTab('Hardware'),
    '555_disks_running': vmTab('Disks'),
    '556_network_running': vmTab('Network'),
    '557_ops_running': vmTab('Operations'),
    '558_logs_running': vmTab('Logs'),
    // 'Reset' (monitor system_reset) gates on active+monitorCommands
    // and opens a destructive confirm before the op — the dialog is
    // the surface; the op itself is the same monitor-cmd family as
    // 522/523.
    '559_reset_confirm': menuItem('Reset'),
    // 'Remove desktop shortcut' → shortcut-delete command → same
    // ProcessOutputDialog projection as 524.
    '560_shortcut_delete_output': menuItem('Remove desktop shortcut'),
    // VmPage ⋯ 'Media' section (active-only): _cdMedia runs
    // monitor-cmd 'info block' to find the cdrom drive, then eject or
    // change — both replies come from the same 'monitor-cmd' key. The
    // op chain needs real-async turns (menuItem's runAsync window) —
    // vmPageMenu's fake pumps alone leave it mid-flight.
    '561_eject_cd_output': (t) async {
      await vmPageMenu('Eject CD/ISO')(t);
      for (var i = 0; i < 12; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump();
        await t.pump();
      }
    },
    '562_replace_cd_output': (t) async {
      await vmPageMenu('Replace CD/ISO…')(t);
      for (var i = 0; i < 12; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump();
        await t.pump();
      }
    },
    // Diagnostics Plugins section — 296 scrolls past it straight into
    // the Run dialog; the SectionCard with its plugin row is the
    // uncaptured frame.
    '553_diag_plugins': (t) async {
      final scrollable = find.byType(Scrollable).first;
      for (
        var i = 0;
        i < 30 && find.text('quickemu-plugin-screenoff').evaluate().isEmpty;
        i++
      ) {
        await t.drag(scrollable, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.scrollUntilVisible(
        find.text('quickemu-plugin-screenoff'),
        -300,
        scrollable: scrollable,
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 891/892 — the plugin row's 'Run' opens the args dialog (553 only
    // scrolls to the row); 892 confirms with '--force' and the fake's
    // 'plugin' jsonResponse lands in the process-output dialog.
    '891_diag_plugin_args': openPluginRunDialog,
    '892_diag_plugin_output': (t) async {
      await openPluginRunDialog(t);
      await t.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        '--force',
      );
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Run'),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 894 — ViewerSelector dropdown OPEN inside the Display viewer
    // dialog: items carry '— not installed' suffixes and sort
    // installed-first (888's spicy probe makes the ordering visible).
    '894_vm_menu_viewer_dropdown': (t) async {
      await menuItem('Display viewer')(t);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byType(DropdownButtonFormField<String>).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Devices section → usb_devices array seed → vendor/product rows
    // plus the 'Detect on this host' action (162/163 cover the
    // detect dialog itself, not seeded rows).
    '488_usb_rows': (t) async {
      await scrollSettingsBodyTo(t, find.text('Add USB device'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Display section → viewer="remote-viewer" seed + probe reports
    // neither spicy nor remote-viewer → open the dropdown to show the
    // '— not installed' availability marks (VISTA-035 ordering).
    '489_viewer_dropdown': (t) async {
      // The selected item renders 'remote-viewer — not installed'
      // once _viewerAvailable resolves — textContaining covers both
      // the bare and the marked form.
      final viewer = find.textContaining('remote-viewer');
      await scrollSettingsBodyTo(t, viewer);
      await t.tap(viewer.first);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    },
    // Boot & firmware → secureboot/tpm/ignore_tsc_warning all 'on'
    // (boot stays the efi default).
    '490_settings_boot': (t) async {
      await scrollSettingsBodyTo(t, find.text('Secure Boot'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Console → monitor=socket + serial=telnet dropdown states.
    '491_settings_console': (t) async {
      await scrollSettingsBodyTo(t, find.text('QEMU monitor channel'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Devices → keyboard/mouse/controller/layout non-default picks.
    '492_settings_devices': (t) async {
      await scrollSettingsBodyTo(t, find.text('Keyboard device'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Display & sound → non-default display mode, a full HD pair,
    // fullscreen/gl/sound picks — the whole section populated.
    '493_settings_display': (t) async {
      await scrollSettingsBodyTo(t, find.text('Display'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Resources → preallocation/compression/encryption picks under
    // the SizeField pair.
    '494_settings_storage_opts': (t) async {
      await scrollSettingsBodyTo(t, find.text('Disk preallocation'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Sharing → storage='nvme' controller pick (extra_disks editor
    // sits in the same card, empty here).
    '495_settings_controller': (t) async {
      await scrollSettingsBodyTo(t, find.text('System disk controller'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 785 — 'Catalogue metadata' over a fully curated OS: ranking
    // rationale, evidence claims and both artifact ExpansionTiles.
    // The dialog opens on the 17 tag categories; pin the scroll to
    // the bottom (same deterministic jumpTo as 435) so the frame
    // captures the claims/artifacts regime.
    '785_catalog_metadata_rich': (t) async {
      await t.tap(find.byTooltip('Details').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Catalogue metadata'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final dialogScroll = find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Scrollable),
          )
          .first;
      final pos = t.state<ScrollableState>(dialogScroll).position;
      pos.jumpTo(pos.maxScrollExtent);
      await t.pump();
    },
    // 786 — same dialog with the rich artifact tile expanded: its
    // requirement/checksum/URL rows are the deepest catalogue
    // metadata surface. ensureVisible frames the tile, the tap
    // expands it, and a second ensureVisible re-pins the offset now
    // that the children changed the scroll extent.
    '786_catalog_metadata_artifact': (t) async {
      await t.tap(find.byTooltip('Details').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Catalogue metadata'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Exact title text — the 'verified' claim renders
      // '24.04 / desktop / *' and would shadow a contains-match.
      final tile = find.text('24.04 / desktop / amd64');
      await t.ensureVisible(tile);
      await t.pump();
      await t.tap(tile);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.ensureVisible(tile);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 787/788 — the last two check types the dropdown offers that had
    // no capture: 'command' is the dialog's default (the helper's
    // early-return exists for exactly this) and 'preset' swaps the
    // name field for the preset picker and hides guest families.
    // ('command' is the default dialog — identical to 115.)
    '788_check_type_preset': (t) => openCheckDialog(t, 'preset'),
    // 789–793 — OptionSelection group-by on a five-edition museum
    // fixture where every dimension yields multi-item sections:
    // Interface (Graphical/Text (CLI)/TUI), Emulator (QEMU/86Box/
    // Bochs/PCE — three carry the period-emulator warning icon),
    // None (flat list), a collapsed family header, and the advanced
    // filter actually applied (badge count + filtered rows).
    '789_option_group_interface': (t) async {
      await t.tap(find.text('Interface'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '790_option_group_emulator': (t) async {
      await t.tap(find.text('Emulator'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Default Family grouping — collapse the 'unix' section: its two
    // rows (xenix, unixv7) hide behind a chevron_right header.
    '791_option_group_collapsed': (t) async {
      await t.tap(find.text('unix'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '792_option_group_none': (t) async {
      await t.tap(find.text('None'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Advanced filter applied — 'windows' family chip + Apply closes
    // the sheet; the toolbar badge shows 1 and only the two Windows
    // editions remain under their group header.
    '793_option_advfilter_applied': (t) async {
      await t.tap(find.byTooltip('Advanced filter'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(FilterChip, 'windows'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final apply = find.text('Apply');
      await t.ensureVisible(apply);
      await t.pump();
      await t.tap(apply);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 794/795 — the fsfreeze write verbs: 'Freeze'/'Thaw' render the
    // same key: value output area as 713's status probe, seeded with
    // frozen/thawed envelopes respectively.
    '794_guest_agent_freeze': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Freeze'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '795_guest_agent_thaw': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Thaw'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 796/797 — the two OS-row menu actions never captured: 'Show
    // download URLs' (`quickget --url`) and 'Check for updates'
    // (`quickget --update`, the catalogue refresh — NOT the settings
    // app-update flow 535-537 covers). Both land in the shared
    // process-output dialog seeded via interactionActionResults.
    '796_os_download_urls': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Show download URLs'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '797_os_check_updates': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Check for updates'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 798 — group-by 'Era' on the five-edition fixture: 1970s/1980s/
    // 1990s/2000s sections (429 covers Era on _museumVersion's single
    // 'full' row — one header, no scroll regime).
    '798_option_group_era': (t) async {
      await t.tap(find.text('Era'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 799 — past the 'Install guest tools?' confirm: guestExec resolves
    // exit 0 and its stdout lands in the output area. 136 stops at the
    // dialog — same post-action gap 718 closed for the power verbs.
    '799_guest_agent_install_done': (t) async {
      await menuItem('Guest agent…')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Install guest tools'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Install'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 800/801 — the last two uncaptured `if (active)` menu actions:
    // 'Send Ctrl+Alt+Del' → runVmJson 'send-keys'; 'Suspend to disk' →
    // 'suspend' --suspend. Both land in the shared process-output
    // dialog via interactionJsonResponses (522/523 pattern).
    '800_vm_send_cad': menuItem('Send Ctrl+Alt+Del'),
    '801_vm_suspend_disk': menuItem('Suspend to disk'),
    // 802 — the only uncaptured `if (!active)` start variant: 'Start
    // offline (no network)' → runVmJson 'start' with --offline. Needs
    // all-stopped rows, so no interactionRunningVms entry.
    '802_vm_start_offline': menuItem('Start offline (no network)'),
    // 803-813 — the VmPage 'Advanced' popup's post-confirm outputs on a
    // RUNNING ubuntu-24.04 (`active`-gated items + the always-on
    // Configuration/Display rows). 76/77/782 goldened the menu itself;
    // these goldens the per-command ProcessOutputDialog bodies.
    '803_vm_restart_output': vmPageAdvancedOutput('Restart'),
    '804_vm_kill_output': vmPageAdvancedOutput('Kill'),
    '805_vm_status_quo_output': vmPageAdvancedOutput('Save state to conf'),
    '806_vm_viewer_output': vmPageAdvancedOutput('Open display viewer'),
    '807_vm_vnc_output': vmPageAdvancedOutput('VNC viewer'),
    '808_vm_spice_output': vmPageAdvancedOutput('SPICE console'),
    '809_vm_fullscreen_output': vmPageAdvancedOutput('Fullscreen viewer'),
    '810_vm_publicdir_output': vmPageAdvancedOutput('Toggle public dir'),
    '811_vm_ignore_msrs_output': vmPageAdvancedOutput('Ignore MSRs (once)'),
    '812_vm_ignore_msrs_always_output': vmPageAdvancedOutput(
      'Ignore MSRs (always)',
    ),
    // 813 — 'Start fullscreen: off/on' is the one item that skips
    // _run entirely: it flips the conf's fullscreen key and the menu
    // label in place. Reopen the menu to capture the flipped label.
    '813_vm_fullscreen_toggle': (t) async {
      // fullscreen="true" is seeded via interactionEarlySetup — the
      // toggled 'Start fullscreen: on' label sits in the Display
      // group below the fold, so scroll the popup to it (same jumpTo
      // pattern as vmPageMenu, minus the tap).
      await t.tap(find.byIcon(Icons.more_vert).last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final item = find
          .descendant(
            of: find.byType(PopupMenuItem<String>),
            matching: find.text('Start fullscreen: on'),
          )
          .last;
      final scrollable = find
          .ancestor(of: item, matching: find.byType(Scrollable))
          .first;
      final state = t.state<ScrollableState>(scrollable);
      state.position.jumpTo(
        state.position.pixels +
            t.getRect(item).center.dy -
            t.getRect(scrollable).center.dy,
      );
      await t.pumpAndSettle();
    },
    // 814-819 — the `!active` half of the same menu on a STOPPED
    // ubuntu-24.04 (no interactionRunningVms entry): State & storage,
    // autostart and the doctor/trash maintenance verbs.
    '814_vm_create_disk_output': vmPageAdvancedOutput('Create extra disk'),
    '815_vm_disk_resize_commit_output': vmPageAdvancedOutput(
      'Commit disk resize',
    ),
    '816_vm_autostart_output': vmPageAdvancedOutput('Enable autostart'),
    '817_vm_doctor_fix_output': vmPageAdvancedOutput(
      'Repair config (doctor --fix)',
    ),
    '818_vm_trash_output': vmPageAdvancedOutput('Move to trash'),
    // 819 — post-confirm for 'Create backup' (81 stops at the dialog).
    '819_vm_backup_output': vmPageAdvancedOutput('Create backup'),
    // 820-822 — post-submit for the three argument-taking items: the
    // validated-text dialog (78/79/80 goldens it) → 'Send' → the same
    // 'Confirm machine action' → Continue → runVmJson(<cmd> <arg>) →
    // output dialog. send-keys/type are `active`-gated; snapshot-info
    // is always enabled (left stopped like 80).
    '820_vm_send_keys_output': (t) async {
      await vmPageMenu('Send keys…')(t);
      await t.enterText(find.byType(TextField).last, 'ctrl-alt-delete');
      // enterText does not pump — the Formz onChanged→setState that
      // enables 'Send' needs an explicit frame first.
      await t.pump();
      await t.tap(find.text('Send'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Continue'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '821_vm_type_text_output': (t) async {
      await vmPageMenu('Type text…')(t);
      await t.enterText(find.byType(TextField).last, 'ls /tmp');
      await t.pump();
      await t.tap(find.text('Send'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Continue'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '822_vm_snapshot_info_output': (t) async {
      await vmPageMenu('Snapshot info…')(t);
      await t.enterText(find.byType(TextField).last, 'pre-upgrade');
      await t.pump();
      await t.tap(find.text('Send'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Continue'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // ------------------------------------------------------------------
    // Diagnostics app-bar actions + ReportProblemDialog step 1 — the
    // report must finish building before Copy/Save/'Report a problem'
    // enable (drainDiagnostics polls the Copy action's onPressed).
    // ------------------------------------------------------------------
    // 'Copy' → copyTextToClipboard → 'Report copied' snackbar.
    '826_diagnostics_copy_report': (t) async {
      await drainDiagnostics(t);
      await t.tap(find.byTooltip('Copy sanitised report'));
      // Clipboard.setData is a platform-channel call — drain the real
      // loop so the snackbar lands before rasterizing.
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pump();
    },
    // 'Save' → FilePicker.saveFile → 'Report saved to {0}' snackbar.
    '827_diagnostics_save_report': (t) async {
      await drainDiagnostics(t);
      await t.tap(find.byTooltip('Save report'));
      // saveFile's byte write is real async IO — interleave runAsync
      // windows with pumps until the snackbar lands.
      for (
        var i = 0;
        i < 12 && find.textContaining('Report saved to').evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // Step 1 → 'Save' → FilePicker.saveFile → 'Report saved to {0}'.
    '829_problem_save_report': (t) async {
      await drainDiagnostics(t);
      await t.tap(find.byIcon(Icons.bug_report_outlined));
      for (
        var i = 0;
        i < 10 && find.text('Review diagnostics').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Review diagnostics'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save'),
        ),
      );
      for (
        var i = 0;
        i < 12 && find.textContaining('Report saved to').evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // ------------------------------------------------------------------
    // Variant sweep over the newest surfaces — es locale on the two
    // densest translated chromes (VmPage Advanced menu, problem-report
    // step 1), 200 % text on the same dialog, and the B/W palette on a
    // warn-level VomProbeTile (icons carry the level once colour is
    // gone).
    // ------------------------------------------------------------------
    // es — the whole grouped Advanced menu translated (~22 labels).
    '830_es_vm_advanced_menu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).last);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // es — step-1 problem dialog: title, helper line and the
    // Back/Save/Open-as-issue/Copy row all localized.
    '831_es_problem_review': (t) async {
      await drainDiagnostics(t);
      await t.tap(find.byIcon(Icons.bug_report_outlined));
      for (
        var i = 0;
        i < 10 && find.text('Revisar diagnósticos').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Revisar diagnósticos'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // text200 — same step-1 dialog at 200 %: the four-button action
    // row and the scrollable sanitised preview are the overflow risk.
    '832_text200_problem_review': (t) async {
      await drainDiagnostics(t);
      await t.tap(find.byIcon(Icons.bug_report_outlined));
      for (
        var i = 0;
        i < 10 && find.text('Review diagnostics').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Review diagnostics'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // HC — VomProbeTile warn verdict: colour is gone, the warning
    // icon + label carry the level.
    '833_hc_boot_test_warn': (t) async {
      for (
        var i = 0;
        i < 10 && find.text('Boot test').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // ------------------------------------------------------------------
    // Variant sweep, round 2 — es on two VmPage tabs (Disks/Network
    // translate their labels and field chrome), HC on the console
    // page, text200 on the automation form, and es on the populated
    // catalogue-metadata dialog (claims/artifacts all localized).
    // ------------------------------------------------------------------
    '834_es_vm_page_disks': vmTab('Discos'),
    '835_es_vm_page_network': vmTab('Red'),
    '836_hc_vm_console': (t) async {},
    '838_es_catalog_metadata': (t) async {
      await t.tap(find.byTooltip('Detalles').first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Metadatos del catálogo'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      final dialogScroll = find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Scrollable),
          )
          .first;
      final pos = t.state<ScrollableState>(dialogScroll).position;
      pos.jumpTo(pos.maxScrollExtent);
      await t.pump();
    },
    // ------------------------------------------------------------------
    // es dialog sweep — the remaining dense Manager/VmPage dialogs
    // whose chrome is almost entirely translated strings: raw conf
    // editor, SSH connect, clone, notes and scheduled commands.
    // ------------------------------------------------------------------
    // openConfigEditor's steps with es labels ('Avanzado' submenu →
    // 'Editar configuración').
    '839_es_config_editor': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(SubmenuButton, 'Avanzado'));
      await t.pumpAndSettle();
      await t.tap(find.text('Editar configuración').last);
      for (
        var i = 0;
        i < 8 && find.byType(LinedTextField).evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 85's flow in es — 'Consola' tab → 'Actualizar puertos' →
    // 'Conectar con SSH' opens the translated connect dialog.
    '840_es_ssh_dialog': (t) async {
      await vmTab('Consola')(t);
      await t.tap(find.text('Actualizar puertos'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Conectar con SSH'));
    },
    '841_es_clone_dialog': menuItem('Clonar'),
    '842_es_notes_dialog': menuItem('Notas'),
    // 373's populated schedule list under es — same prefs seed.
    '843_es_scheduled_dialog': menuItem('Comandos programados…'),
    // ------------------------------------------------------------------
    // Variant sweep, round 3 — hc on the populated metrics card (its
    // threshold chips and series colours flatten to B/W), es on the
    // console toolbar and the snapshot rename dialog, and text200 on
    // the raw conf editor and the SSH connect form.
    // ------------------------------------------------------------------
    '844_hc_monitor_metrics': _seedMonitorMetrics,
    // VmConsolePage toolbar is ~30 translated strings — the densest
    // es surface left (scale menu, DPI, clipboard sync, record).
    '845_es_vm_console': (t) async {},
    '846_text200_config_editor': openConfigEditor,
    // Snapshots tab label is identical in es — the rename icon opens
    // 'Renombrar instantánea' with the translated field/confirm.
    '847_es_snapshot_rename': (t) async {
      await vmTab('Snapshots')(t);
      await t.tap(find.byIcon(Icons.drive_file_rename_outline).first);
      await t.pump();
    },
    // 85's SSH flow at 200 % — the connect form's fields/buttons are
    // the overflow risk (same seeds as 840).
    '848_text200_ssh_dialog': (t) async {
      await vmTab('Console')(t);
      await t.tap(find.text('Refresh ports'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('Connect with SSH'));
    },
    // ------------------------------------------------------------------
    // es sweep of the remaining VmPage tabs — Overview (543), Disks
    // (834), Network (835) and the Snapshots rename dialog (847) have
    // es twins; Console/Hardware/Operations/Logs did not.
    // ------------------------------------------------------------------
    // 'Consola' tab = VmConnectionView — connect buttons, port tiles,
    // 'Direcciones del invitado' card and the serial/VNC info block,
    // all translated. guestIp ready seed paints the populated branch.
    '849_es_vm_page_console': (t) async {
      await vmTab('Consola')(t);
      for (
        var i = 0;
        i < 10 && find.text('Direcciones del invitado').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Operaciones' tab — 83's op-registry + journal seeds under es:
    // state icons, op ids and the 'Eventos' section stay latin, the
    // chrome translates.
    '850_es_vm_page_operations': (t) async {
      await vmTab('Operaciones')(t);
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 'Registros' tab — seedActivity's two ubuntu-24.04 entries under
    // the translated 'Buscar registros'/'Copiar informe' chrome.
    '851_es_vm_page_logs': (t) async {
      seedActivity(t, VmPage);
      await vmTab('Registros')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Hardware' tab — VmSettingsPage hardware sections in es.
    '852_es_vm_page_hardware': vmTab('Hardware'),
    // ------------------------------------------------------------------
    // hc sweep of the VmPage tabs whose state icons/colours carry
    // meaning — Operations (op state glyphs), Console (port tiles +
    // guest-address rows) and Logs (activity status chips) — plus the
    // standalone VmSettingsPage, which had no hc twin.
    // ------------------------------------------------------------------
    // Same op-registry + journal seeds as 83/850, B/W palette.
    '853_hc_vm_page_operations': (t) async {
      await vmTab('Operations')(t);
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await t.pump(const Duration(milliseconds: 100));
      }
    },
    // 'Console' tab under hc — guestIp ready paints the populated
    // 'Guest addresses' card; .ports tiles need the running VM.
    '854_hc_vm_page_console': (t) async {
      await vmTab('Console')(t);
      for (
        var i = 0;
        i < 10 && find.text('Guest addresses').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 'Logs' tab under hc — seedActivity's status chips flatten to
    // B/W glyphs + labels.
    '855_hc_vm_page_logs': (t) async {
      seedActivity(t, VmPage);
      await vmTab('Logs')(t);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '856_hc_vm_settings': (t) async {},
    // ------------------------------------------------------------------
    // Axis-intersection sweep, closing round — every 2-axis pair on
    // VmPage (the densest page: TabBar + health card + stats + vom
    // probe) plus the es×hc×text200 triple on Manager and VmPage.
    // 539/588/590/592 covered compact alone and with single partners;
    // these complete the pairwise matrix.
    // ------------------------------------------------------------------
    '857_es_hc_text200_manager': (t) async {},
    '858_es_hc_vm_page': (t) async {},
    '859_es_text200_vm_page': (t) async {},
    '860_hc_text200_vm_page': (t) async {},
    '861_es_compact_vm_page': (t) async {},
    '862_hc_compact_vm_page': (t) async {},
    '863_es_hc_text200_vm_page': (t) async {},
    // S-11 flipbook thumbnails — .thumbnails/<vm>.ppm seeded in
    // backendSetup; rows render AnimatedFrames instead of OS icons.
    // decodePpm's codec resolves on the real engine loop, so drain
    // with runAsync windows like the VNC/monitor captures do.
    '864_manager_thumbnails': (t) async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await t.pump(const Duration(milliseconds: 150));
      }
    },
    // 865-867 — capability-gated menu: _cap() hides an entry only on an
    // explicit `false` (absent = supported, null caps = all on). 865/866
    // advertise every gated verb off — stopped vs running row — while
    // 867 drops just the storage/media cluster and keeps power/input.
    '865_vm_menu_reduced_caps': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
    },
    '866_vm_menu_running_reduced_caps': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
    },
    '867_vm_menu_partial_caps': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
    },
    // 868-870 — the other three cascading submenus of VmActionsMenu.
    // 440 only opens 'Advanced'; 'Guest & power' members are all
    // active-gated (runningVm), 'Start options' is !active-only, and
    // 'Hardware' is state-agnostic.
    '868_vm_menu_guest_power_submenu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(SubmenuButton, 'Guest & power'));
      await t.pumpAndSettle();
    },
    '869_vm_menu_start_options_submenu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(SubmenuButton, 'Start options'));
      await t.pumpAndSettle();
    },
    '870_vm_menu_hardware_submenu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.widgetWithText(SubmenuButton, 'Hardware'));
      await t.pumpAndSettle();
    },
    // 871 — grid tiles carry their own VmActionsMenu (manager_rows_grid
    // itemBuilder); every menu capture so far anchors a list row.
    '871_grid_vm_menu': (t) async {
      await t.tap(find.text('View').first);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('View').first);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 874-878 — remaining uncaptured VM-menu verbs and surfaces.
    // 'Screenshot' (active → Guest & power submenu), 'Reset thumbnail'
    // (custom override seeded, falls back to the flipbook/OS icon —
    // kept distinct from 864 by leaving debian-12 without a .ppm),
    // the restricted-allowedOps action bar, the VmPage header
    // screenshot button and the collection 'Start all' loop.
    // ('Preview launch command' and 'Clone lab…' were already covered
    // by 46/50 — verified before numbering this batch.)
    '874_vm_menu_screenshot': menuItem('Screenshot'),
    '875_vm_menu_reset_thumbnail': (t) async {
      await menuItem('Reset thumbnail')(t);
      // The provider re-decodes the surviving .ppm frames on the real
      // loop — same drain as 864.
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await t.pump(const Duration(milliseconds: 150));
      }
    },
    // 876-877 — VmPage action bar. 876: vm.status allowedOps reports
    // only 'status' → every lifecycle button disables (the menu's
    // _advanced path ignores allowedOps, so only the bar greys out).
    // 877: header 'Screenshot' LabeledIconButton → --screenshot →
    // process output (the Advanced menu has no screenshot entry).
    '876_vm_page_restricted_ops': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    '877_vm_page_header_screenshot': (t) async {
      await t.tap(find.byIcon(Icons.screenshot_monitor).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 880 — partial allowedOps: stop/screenshot/send-keys stay live
    // while pause/reset grey out — the mixed action bar between
    // 876's all-disabled and the unrestricted default.
    '880_vm_page_partial_ops': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 878 — 'Group actions' → 'Start all': _runGroupAction loops the
    // collection's members through _startVm — silent on success, so
    // the capture is the post-state: both member rows flipped to
    // running. Two members seeded via prefs (158 has only debian-12).
    '878_collection_start_all': (t) async {
      await t.tap(find.byTooltip('Group actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Start all'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
    // 879 — VmPage Overview with a fully-populated conf: every _keys
    // row renders (default fixture sets only 7) plus the catalog_tags
    // chip strip — the densest form of the key/value list.
    '879_vm_page_overview_rich': (t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    },
  };

  final interactionHosts = <String, Widget>{
    '07_vm_menu': const Manager(),
    '08_vm_config_dialog': const Manager(),
    '09_vm_delete_confirm': const Manager(),
    '975_vm_delete_plan_kinds': const Manager(),
    '12_vm_snapshots': const Manager(),
    '13_vm_resources': const Manager(),
    '14_vm_boot_network': const Manager(),
    '15_vm_devices': const Manager(),
    '16_check_updates': const SettingsPage(),
    '17_system_diagnostics': const SettingsPage(),
    '18_vm_menu_running': const Manager(),
    '19_vm_stop_confirm': const Manager(),
    '20_vm_process_output': const Manager(),
    '21_vm_resize': const Manager(),
    '22_vm_clone': const Manager(),
    '23_vm_settings_all': const Manager(),
    '24_vm_shared_folder': const Manager(),
    '25_vm_display_viewer': const Manager(),
    '888_vm_menu_viewer_spicy': const Manager(),
    '889_vm_menu_viewer_preferred': const Manager(),
    '26_vm_row_busy': const Manager(),
    '28_vm_page_console': const VmPage(vmName: 'ubuntu-24.04'),
    '29_vm_page_hardware': const VmPage(vmName: 'ubuntu-24.04'),
    '30_vm_page_disks': const VmPage(vmName: 'ubuntu-24.04'),
    '31_vm_page_network': const VmPage(vmName: 'ubuntu-24.04'),
    '32_vm_page_snapshots': const VmPage(vmName: 'ubuntu-24.04'),
    '33_vm_page_operations': const VmPage(vmName: 'ubuntu-24.04'),
    '34_vm_page_logs': const VmPage(vmName: 'ubuntu-24.04'),
    '35_vm_page_console_running': const VmPage(vmName: 'ubuntu-24.04'),
    '36_vm_page_snapshots_running': const VmPage(vmName: 'ubuntu-24.04'),
    '37_vm_ssh_connect': const VmPage(vmName: 'ubuntu-24.04'),
    '38_vm_page_logs_entries': const VmPage(vmName: 'ubuntu-24.04'),
    '39_vm_menu_notes': const Manager(),
    '40_vm_menu_backups': const Manager(),
    '377_backups_populated': const Manager(),
    '41_vm_menu_security': const Manager(),
    '42_vm_menu_scheduled': const Manager(),
    '373_scheduled_populated': const Manager(),
    '375_manager_journal_badge': const Manager(),
    '376_manager_new_tag': const Manager(),
    '378_manager_stale_filter': const Manager(),
    '379_security_hardened': const Manager(),
    '43_vm_menu_move_rename': const Manager(),
    '44_vm_menu_guest_files': const Manager(),
    '45_vm_menu_offline_disk': const Manager(),
    '46_vm_menu_preview_launch': const Manager(),
    '47_vm_menu_guest_agent': const Manager(),
    '48_vm_menu_pin_lock': const Manager(),
    '49_vm_menu_config_history': const Manager(),
    '50_vm_menu_clone_lab': const Manager(),
    '54_vm_menu_serial_console': const Manager(),
    '55_vm_menu_hotplug': const Manager(),
    '910_clone_name_invalid': const Manager(),
    '911_clone_name_taken': const Manager(),
    '912_clone_low_space': const Manager(),
    '1022_clone_name_toolong': const Manager(),
    '56_manager_running': const Manager(),
    '76_vm_page_menu': const VmPage(vmName: 'ubuntu-24.04'),
    '77_vm_page_menu_running': const VmPage(vmName: 'ubuntu-24.04'),
    '782_vm_page_menu_bottom': const VmPage(vmName: 'ubuntu-24.04'),
    '783_automation_last_run': const AutomationPage(),
    '784_automation_last_run_ok': const AutomationPage(),
    '986_automation_last_run_cancelled': const AutomationPage(),
    '78_vm_page_send_keys': const VmPage(vmName: 'ubuntu-24.04'),
    '79_vm_page_type_text': const VmPage(vmName: 'ubuntu-24.04'),
    '80_vm_page_snapshot_info': const VmPage(vmName: 'ubuntu-24.04'),
    '81_vm_page_confirm_backup': const VmPage(vmName: 'ubuntu-24.04'),
    '82_vm_page_disks_expand': const VmPage(vmName: 'ubuntu-24.04'),
    '83_vm_page_ops_entries': const VmPage(vmName: 'ubuntu-24.04'),
    '384_monitor_console': const VmPage(vmName: 'ubuntu-24.04'),
    '385_manager_catalog_tags': const Manager(),
    '386_manager_probe_badge': const Manager(),
    '84_vm_page_stop': const VmPage(vmName: 'ubuntu-24.04'),
    '85_vm_ssh_dialog': const VmPage(vmName: 'ubuntu-24.04'),
    '86_vm_confeditor_pending': const Manager(),
    '87_vm_confeditor_discard': const Manager(),
    '88_vm_confeditor_conflict': const Manager(),
    '89_vm_settings_discard': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '90_manager_view_card': const Manager(),
    '91_manager_view_grid': const Manager(),
    '92_manager_sort': const Manager(),
    '93_manager_select': const Manager(),
    '94_manager_batch_review': const Manager(),
    '95_manager_edit_tags': const Manager(),
    '96_manager_collection': const Manager(),
    '97_manager_trash': const Manager(),
    '98_vm_menu_start_profile': const Manager(),
    '99_vm_menu_template_clone': const Manager(),
    '101_settings_remote_api': const SettingsPage(),
    '881_settings_update_check_stored': const SettingsPage(),
    '882_settings_remote_api_configured': const SettingsPage(),
    '886_settings_vm_defaults': const SettingsPage(),
    '962_settings_api_ready': const SettingsPage(),
    '963_settings_api_write_disabled': const SettingsPage(),
    '964_settings_api_auth_required': const SettingsPage(),
    '965_settings_api_incompatible': const SettingsPage(),
    '966_settings_api_unavailable': const SettingsPage(),
    '913_settings_default_ram_invalid': const SettingsPage(),
    '914_settings_default_cpu_invalid': const SettingsPage(),
    '915_settings_default_disk_invalid': const SettingsPage(),
    '883_vm_settings_advanced_extras': const VmPage(vmName: 'ubuntu-24.04'),
    '909_vm_settings_validation': const VmPage(vmName: 'ubuntu-24.04'),
    '916_settings_port_invalid': const VmPage(vmName: 'ubuntu-24.04'),
    '917_settings_port_duplicate': const VmPage(vmName: 'ubuntu-24.04'),
    '918_settings_disk_format_invalid': const VmPage(vmName: 'ubuntu-24.04'),
    '919_settings_usb_invalid': const VmPage(vmName: 'ubuntu-24.04'),
    '920_settings_nic_mode_invalid': const VmPage(vmName: 'ubuntu-24.04'),
    '921_settings_nic_mac_invalid': const VmPage(vmName: 'ubuntu-24.04'),
    '925_settings_nic_mac_order': const VmPage(vmName: 'ubuntu-24.04'),
    '928_vm_settings_save_errors': const VmPage(vmName: 'ubuntu-24.04'),
    '929_vm_settings_save_width_pair': const VmPage(vmName: 'ubuntu-24.04'),
    '930_vm_settings_save_errors_multi': const VmPage(vmName: 'ubuntu-24.04'),
    '931_vm_settings_save_dropdown_invalid': const VmPage(
      vmName: 'ubuntu-24.04',
    ),
    '932_send_keys_required': const VmPage(vmName: 'ubuntu-24.04'),
    '933_type_text_required': const VmPage(vmName: 'ubuntu-24.04'),
    '934_snapshot_info_required': const VmPage(vmName: 'ubuntu-24.04'),
    '935_profile_new_invalid': const SettingsPage(),
    '1008_profile_new_empty': const SettingsPage(),
    '936_snapshot_export_name_invalid': const VmPage(vmName: 'ubuntu-24.04'),
    '937_snapshot_export_name_toolong': const VmPage(vmName: 'ubuntu-24.04'),
    '1005_snapshot_export_name_empty': const VmPage(vmName: 'ubuntu-24.04'),
    '938_guest_mkdir_required': const Manager(),
    '939_guest_rename_required': const Manager(),
    '1002_guest_mkdir_invalid': const Manager(),
    '1006_guest_rename_invalid': const Manager(),
    '1013_last_used_yesterday': const Manager(),
    '1014_last_used_days': const Manager(),
    '1015_last_used_date': const Manager(),
    '1017_settings_notif_disabled': const SettingsPage(),
    '1018_settings_notif_kinds': const SettingsPage(),
    '1019_settings_notif_muted_vm': const SettingsPage(),
    '940_import_name_invalid': const CreatePage(),
    '1020_import_name_empty': const CreatePage(),
    '1021_import_name_toolong': const CreatePage(),
    '941_settings_default_ram_empty': const SettingsPage(),
    '942_vm_lock_pin_short': const Manager(),
    '943_conflict_merge_ready': const Manager(),
    '944_conflict_partial_resolve': const Manager(),
    '947_vm_settings_network_dropdown': const VmPage(vmName: 'ubuntu-24.04'),
    '948_vm_settings_resources_over': const VmPage(vmName: 'ubuntu-24.04'),
    '884_activity_interrupted_ops': const ActivityPage(),
    '885_activity_filters_restored': const ActivityPage(),
    '887_activity_capped_entries': const ActivityPage(),
    '904_activity_kind_icons': const ActivityPage(),
    '905_activity_duplicate_ops': const ActivityPage(),
    '906_activity_acknowledged': const ActivityPage(),
    '907_activity_recovered': const ActivityPage(),
    '983_activity_retrying': const ActivityPage(),
    '987_activity_ignored': const ActivityPage(),
    '988_manager_tooltip_status_new': const Manager(),
    '989_manager_tooltip_tag_user': const Manager(),
    '990_manager_tooltip_tag_catalog': const Manager(),
    '102_settings_ai_keys': const SettingsPage(),
    '103_settings_refresh_interval': const SettingsPage(),
    '104_settings_retention': const SettingsPage(),
    '105_settings_history_limit': const SettingsPage(),
    '106_settings_autopause': const SettingsPage(),
    '107_settings_event_types': const SettingsPage(),
    '108_settings_muted': const SettingsPage(),
    '109_settings_silence': const SettingsPage(),
    '110_settings_restore': const SettingsPage(),
    '111_automation_picked': const AutomationPage(),
    '112_automation_preview': const AutomationPage(),
    '113_automation_toml': const AutomationPage(),
    '114_automation_attach': const AutomationPage(),
    '115_automation_check': const AutomationPage(),
    '116_automation_advanced': const AutomationPage(),
    '215_automation_purposes': const AutomationPage(),
    '117_automation_commands': const AutomationPage(),
    '118_automation_files': const AutomationPage(),
    '119_automation_sysctl': const AutomationPage(),
    '120_automation_users': const AutomationPage(),
    '121_activity_detail': const ActivityPage(),
    '122_wizard_system': const CreateWizardPage(),
    '123_wizard_resources': const CreateWizardPage(),
    '124_wizard_integration': const CreateWizardPage(),
    '125_wizard_review': const CreateWizardPage(),
    '127_manager_welcome': const Manager(),
    '128_library_empty': const Manager(),
    '129_trash_empty_confirm': const Manager(),
    '130_backups_incremental': const Manager(),
    '131_hotplug_attach': const Manager(),
    '132_guest_files_rows': const Manager(),
    '133_guest_files_write': const Manager(),
    '134_guest_files_mkdir': const Manager(),
    '135_guest_files_delete': const Manager(),
    '136_guest_agent_tools': const Manager(),
    '137_networks_new': const SettingsPage(),
    '138_confeditor_restore': const Manager(),
    '139_automation_toml_diff': const AutomationPage(),
    '140_option_detail': OptionSelection(_museumVersion),
    '141_option_advfilter': OptionSelection(_museumVersion),
    '405_option_secondary': OptionSelection(_museumSecondaryVersion),
    '142_create_customize': const CreatePage(),
    '143_create_lowspace': const CreatePage(),
    '144_import_image': const CreatePage(),
    '145_import_ova': const CreatePage(),
    '146_guest_agent_power': const Manager(),
    '147_vm_delete_running': const Manager(),
    '148_offline_disk_contents': const Manager(),
    '158_collection_menu': const Manager(),
    '159_settings_report': const SettingsPage(),
    '160_vm_expand_disk': const VmPage(vmName: 'ubuntu-24.04'),
    '161_vm_action_confirm': const VmPage(vmName: 'ubuntu-24.04'),
    '162_usb_picker': const VmSettingsPage(
      vmName: 'ubuntu-24.04',
      section: 'devices',
    ),
    '163_gpu_picker': const VmSettingsPage(
      vmName: 'ubuntu-24.04',
      section: 'devices',
    ),
    '164_dashboard_op_detail': const DashboardPage(),
    '165_vm_reset_confirm': const Manager(),
    '166_vm_export_replace': const Manager(),
    '167_vm_ova_replace': const Manager(),
    '168_collection_rename': const Manager(),
    '169_collection_delete': const Manager(),
    '170_op_retry_confirm': const ActivityPage(),
    '171_pool_remove': const SettingsPage(),
    '172_network_destroy': const SettingsPage(),
    '173_snapshot_delete_confirm': const VmPage(vmName: 'ubuntu-24.04'),
    '174_snapshot_apply_confirm': const VmPage(vmName: 'ubuntu-24.04'),
    '175_security_rotate_key': const Manager(),
    '176_security_regen_certs': const Manager(),
    '177_automation_reapply': const AutomationPage(),
    '178_failure_dialog': const ActivityPage(),
    '896_failure_space_low': const ActivityPage(),
    '897_failure_permission': const ActivityPage(),
    '898_failure_timeout': const ActivityPage(),
    '899_failure_cancelled': const ActivityPage(),
    '900_failure_external_mod': const ActivityPage(),
    '901_failure_virt_unavail': const ActivityPage(),
    '902_failure_dep_missing': const ActivityPage(),
    '903_failure_connection': const ActivityPage(),
    '179_toml_import_replace': const AutomationPage(),
    '180_profile_new': const SettingsPage(),
    '181_vm_export_replace_pane': const VmPage(vmName: 'ubuntu-24.04'),
    '183_shutdown_grace_snack': const Manager(),
    '184_usb_empty_detect': const VmSettingsPage(
      vmName: 'ubuntu-24.04',
      section: 'devices',
    ),
    '185_gpu_empty_detect': const VmSettingsPage(
      vmName: 'ubuntu-24.04',
      section: 'devices',
    ),
    '186_migrate_toml_snack': const Manager(),
    '187_create_customize_pools': const CreatePage(),
    '188_import_error': const CreatePage(),
    '190_vm_gone_snack': const Manager(),
    '191_op_busy_snack': const Manager(),
    '192_batch_review': const Manager(),
    '193_batch_done_snack': const Manager(),
    '194_batch_fail_snack': const Manager(),
    '195_confeditor_restored': const Manager(),
    '196_snapshots_verified': const VmPage(vmName: 'ubuntu-24.04'),
    '197_policy_saved': const VmPage(vmName: 'ubuntu-24.04'),
    '198_settings_saved': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '199_settings_invalid': const VmSettingsPage(
      vmName: 'ubuntu-24.04',
      section: 'display',
    ),
    '200_settings_save_fail': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '201_copy_chip_snack': const Manager(),
    '202_output_copy_snack': const Manager(),
    '203_security_copy_connect': const Manager(),
    '204_security_rotated_snack': const Manager(),
    '206_os_homepage_fail': const OperatingSystemSelection(),
    '207_download_started': const CreatePage(),
    '208_ppm_invalid': const AutomationPage(),
    '209_os_homepage_ok': const OperatingSystemSelection(),
    '210_os_output_copy_snack': const OperatingSystemSelection(),
    '211_snapshot_rename_same': const VmPage(vmName: 'ubuntu-24.04'),
    '212_ppm_unreadable': const AutomationPage(),
    '213_plan_unresolved': const AutomationPage(),
    '214_integrity_unavail': const AutomationPage(),
    '216_diag_check_expand': const DiagnosticsPage(),
    '426_diag_vfio_error': const DiagnosticsPage(),
    '427_diagnostics_error': const DiagnosticsPage(),
    '890_diagnostics_host_info': const DiagnosticsPage(),
    '891_diag_plugin_args': const DiagnosticsPage(),
    '892_diag_plugin_output': const DiagnosticsPage(),
    '894_vm_menu_viewer_dropdown': const Manager(),
    '431_diag_vfio_devices': const DiagnosticsPage(),
    '432_diag_inventory': const DiagnosticsPage(),
    '433_shutdown_forced_snack': const Manager(),
    '434_license_page': const DiagnosticsPage(),
    '435_catalog_artifact': const OperatingSystemSelection(),
    '437_report_block': const SettingsPage(),
    '438_apply_forwards': const Manager(),
    '439_activity_degraded': const ActivityPage(),
    '440_vm_menu_submenu': const Manager(),
    '441_connect_no_port': const VmPage(vmName: 'debian-12'),
    '442_connect_ssh_dead': const VmPage(vmName: 'debian-12'),
    '443_connect_no_terminal': const VmPage(vmName: 'debian-12'),
    // 444 — version cards carry availability badges: '25.04' fully
    // gated → 'Unavailable', '25.10' single-arch → 'arm64 only'.
    '444_version_availability': VersionSelection(operatingSystem: _captureOs),
    '445_conf_conflict': const Manager(),
    '447_catalog_filter_applied': const OperatingSystemSelection(),
    '448_manager_search': const Manager(),
    '449_settings_search': const SettingsPage(),
    '450_activity_search': const ActivityPage(),
    '451_os_search_match': const OperatingSystemSelection(),
    '452_option_search_match': OptionSelection(_manyOptionsVersion),
    '453_vm_settings_search': const VmPage(vmName: 'ubuntu-24.04'),
    '454_serial_search': const Manager(),
    '455_external_filter': const AutomationPage(),
    '456_manager_sort_running': const Manager(),
    '457_manager_search_empty': const Manager(),
    '458_batch_delete_review': const Manager(),
    '459_collection_collapsed': const Manager(),
    '460_settings_search_empty': const SettingsPage(),
    '461_activity_op_states': const ActivityPage(),
    '734_activity_op_output': const ActivityPage(),
    '736_es_op_output': const ActivityPage(),
    '738_text200_op_output': const ActivityPage(),
    '742_disks_compact_output': const VmPage(vmName: 'ubuntu-24.04'),
    '743_disks_check_output': const VmPage(vmName: 'ubuntu-24.04'),
    '744_disks_repair_output': const VmPage(vmName: 'ubuntu-24.04'),
    '745_spice_connect_opened': const VmPage(vmName: 'ubuntu-24.04'),
    '746_console_fullscreen_toggle': const VmPage(vmName: 'ubuntu-24.04'),
    '747_guest_addr_copy_snack': const VmPage(vmName: 'ubuntu-24.04'),
    '748_diag_skew_min_version': const DiagnosticsPage(),
    '749_diag_skew_legacy': const DiagnosticsPage(),
    '750_diag_skew_degraded': const DiagnosticsPage(),
    '751_diag_skew_missing_tool': const DiagnosticsPage(),
    '752_es_diag_skew_min_version': const DiagnosticsPage(),
    '753_diag_vfio_empty': const DiagnosticsPage(),
    '754_diag_vfio_hazards': const DiagnosticsPage(),
    '755_plugin_run_output': const DiagnosticsPage(),
    '462_customize_unattended': const CreatePage(),
    '463_customize_invalid': const CreatePage(),
    '464_version_sort_desc': VersionSelection(operatingSystem: _captureOs),
    '465_option_sort_desc': OptionSelection(_manyOptionsVersion),
    '466_console_clip_sync_off': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '467_console_auto_resize_on': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '468_console_rec_paused': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '470_logs_filter': const VmPage(vmName: 'ubuntu-24.04'),
    '471_pending_changes_all': const Manager(),
    '472_export_overwrite': const VmPage(vmName: 'ubuntu-24.04'),
    '473_console_reconnect': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '474_console_screendump': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '475_disk_resize_valid': const Manager(),
    '476_tags_suggestions': const Manager(),
    '477_details_screenshot': const Manager(),
    '478_ppm_preview': const AutomationPage(),
    '479_network_internal': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '480_network_qenet': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '481_network_bridge': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '482_network_members': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '483_port_forwards': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '484_extra_nics': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '485_extra_disks': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '486_mac_custom': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '487_shared_dirs_rows': const Manager(),
    '922_share_dirs_tag_missing': const Manager(),
    '923_share_dirs_not_exist': const Manager(),
    '924_share_in_dirs_spaces': const Manager(),
    '926_share_in_dirs_not_exist': const Manager(),
    '927_share_in_dirs_not_writable': const Manager(),
    '497_networks_new_invalid': const SettingsPage(),
    '498_networks_new_valid': const SettingsPage(),
    '499_security_default': const Manager(),
    '500_security_misconfigured': const Manager(),
    '501_security_tls_pending': const Manager(),
    '502_check_derive_web': const AutomationPage(),
    '503_check_preset': const AutomationPage(),
    '505_console_viewer_missing': const VmPage(vmName: 'ubuntu-24.04'),
    '506_console_spice_closed': const VmPage(vmName: 'ubuntu-24.04'),
    '508_health_low_disk': const VmPage(vmName: 'debian-12'),
    '509_health_all_ok': const VmPage(vmName: 'ubuntu-24.04'),
    '908_vm_health_disk_unknown': const VmPage(vmName: 'ubuntu-24.04'),
    '510_connect_no_spicy': const Manager(),
    '511_connect_no_terminal': const Manager(),
    '512_dashboard_attention_states': const DashboardPage(),
    '513_dashboard_attention_overflow': const DashboardPage(),
    '514_dashboard_low_disk': const DashboardPage(),
    '515_museum_card': const CreatePage(),
    '516_report_step0': const DiagnosticsPage(),
    '517_report_review': const DiagnosticsPage(),
    '518_report_filled': const DiagnosticsPage(),
    '519_activity_time_filtered': const ActivityPage(),
    '520_activity_requires_action': const ActivityPage(),
    '521_wake_on_lan': const Manager(),
    '522_suspend_ram_output': const Manager(),
    '523_wake_guest_output': const Manager(),
    '524_shortcut_output': const Manager(),
    '525_monitor_high_cpu': Scaffold(
      body: SingleChildScrollView(
        child: VmMonitorCard(confPath: '${_vmDir.path}/ubuntu-24.04.conf'),
      ),
    ),
    '526_monitor_filters': Scaffold(
      body: SingleChildScrollView(
        child: VmMonitorCard(confPath: '${_vmDir.path}/ubuntu-24.04.conf'),
      ),
    ),
    '527_monitor_range_all': Scaffold(
      body: SingleChildScrollView(
        child: VmMonitorCard(confPath: '${_vmDir.path}/ubuntu-24.04.conf'),
      ),
    ),
    '528_wizard_import_system': const CreateWizardPage(),
    '529_wizard_import_review': const CreateWizardPage(),
    '530_provision_command': const AutomationPage(),
    '531_provision_file': const AutomationPage(),
    '532_hc_manager': const Manager(),
    '533_hc_security': const Manager(),
    '534_process_failed': const Manager(),
    '535_update_available': const SettingsPage(),
    '536_updates_checking': const SettingsPage(),
    '537_updates_beta': const SettingsPage(),
    '538_compact_manager': const Manager(),
    '539_compact_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '540_compact_dashboard': const DashboardPage(),
    '541_compact_settings': const SettingsPage(),
    '563_vm_overview_running': const VmPage(vmName: 'ubuntu-24.04'),
    '564_compact_activity': const ActivityPage(),
    '565_compact_catalog': const OperatingSystemSelection(),
    '566_compact_vm_settings': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '567_compact_automation': const AutomationPage(),
    '569_medium_versions': VersionSelection(operatingSystem: _captureOs),
    '570_medium_manager': const Manager(),
    '571_medium_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '568_settings_general': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '572_settings_resources': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '573_settings_tuning': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '574_text160_manager': const Manager(),
    '575_text160_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '576_text160_settings': const SettingsPage(),
    '577_compact_create': const CreatePage(),
    '578_compact_diagnostics': const DiagnosticsPage(),
    '579_compact_console': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '580_compact_option': OptionSelection(_captureOs.versions.first),
    '581_text140_manager': const Manager(),
    '582_hc_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '583_hc_settings': const SettingsPage(),
    '584_hc_delete_dialog': const Manager(),
    '586_hc_dashboard': const DashboardPage(),
    '585_compact_wizard': const CreateWizardPage(),
    '587_es_updates': const SettingsPage(),
    '588_text200_compact_manager': const Manager(),
    '589_compact_updates_dialog': const SettingsPage(),
    '590_es_compact_manager': const Manager(),
    '591_es_text200_manager': const Manager(),
    '592_hc_compact_manager': const Manager(),
    '593_es_hc_manager': const Manager(),
    '594_hc_text200_security': const Manager(),
    '595_text200_manager_menu': const Manager(),
    '596_es_hc_compact_manager': const Manager(),
    '597_hc_activity': const ActivityPage(),
    '598_hc_automation': const AutomationPage(),
    '623_settings_bottom': const SettingsPage(),
    '624_diagnostics_bottom': const DiagnosticsPage(),
    '625_automation_bottom': const AutomationPage(),
    '626_dashboard_bottom': const DashboardPage(),
    '627_activity_long': const ActivityPage(),
    '628_manager_many_vms': const Manager(),
    '645_manager_select_mode': const Manager(),
    '646_manager_selection_mixed': const Manager(),
    '647_batch_review_delete': const Manager(),
    '648_batch_review_start': const Manager(),
    '649_batch_tags_dialog': const Manager(),
    '650_manager_tag_filter': const Manager(),
    '651_manager_tag_filter_user': const Manager(),
    '652_selection_grid': const Manager(),
    '653_vm_drag_mid': const Manager(),
    '654_vm_drop_group': const Manager(),
    '655_vm_drop_highlight': const Manager(),
    '656_vm_ungroup_drop': const Manager(),
    '657_drag_multi_feedback': const Manager(),
    '658_manager_nested_groups': const Manager(),
    '659_vm_drop_nested': const Manager(),
    '660_manager_group_collapsed': const Manager(),
    '661_manager_group_menu': const Manager(),
    '662_manager_empty_collection': const Manager(),
    '663_manager_rename_dialog': const Manager(),
    '664_manager_delete_collection': const Manager(),
    '665_batch_busy': const Manager(),
    '666_vmpage_action_busy': const VmPage(vmName: 'ubuntu-24.04'),
    '671_manager_stop_dialog': const Manager(),
    '672_force_stop_done': const Manager(),
    '673_snapshots_tree_tab': const VmPage(vmName: 'ubuntu-24.04'),
    '674_snapshot_branch_delete': const VmPage(vmName: 'ubuntu-24.04'),
    '675_manager_long_name': const Manager(),
    '676_manager_tag_overflow': const Manager(),
    '677_activity_retry_all': const ActivityPage(),
    '678_vm_lock_dialog': const Manager(),
    '679_vm_unlock_dialog': const Manager(),
    '681_text200_selection_toolbar': const Manager(),
    '682_text200_batch_review': const Manager(),
    '683_text200_snapshots_tree': const VmPage(vmName: 'ubuntu-24.04'),
    '684_text200_guest_files': const Manager(),
    '685_text200_activity_filters': const ActivityPage(),
    '687_es_batch_review': const Manager(),
    '688_es_snapshots_tree': const VmPage(vmName: 'ubuntu-24.04'),
    '689_es_guest_files': const Manager(),
    '690_hc_guest_files': const Manager(),
    '691_hc_batch_review': const Manager(),
    '692_hc_snapshots_tree': const VmPage(vmName: 'ubuntu-24.04'),
    '693_es_activity': const ActivityPage(),
    '694_es_automation': const AutomationPage(),
    '695_es_catalog': const OperatingSystemSelection(),
    '696_es_diagnostics': const DiagnosticsPage(),
    '697_es_create': const CreatePage(),
    '698_es_wizard': const CreateWizardPage(),
    '699_hc_diagnostics': const DiagnosticsPage(),
    '700_hc_catalog': const OperatingSystemSelection(),
    '701_text200_vmpage_overview': const VmPage(vmName: 'debian-12'),
    '702_text200_hw_tab': const VmPage(vmName: 'ubuntu-24.04'),
    '703_text200_network_tab': const VmPage(vmName: 'ubuntu-24.04'),
    '704_text200_disks_tab': const VmPage(vmName: 'ubuntu-24.04'),
    '705_text200_logs_tab': const VmPage(vmName: 'ubuntu-24.04'),
    '706_text200_console_tab': const VmPage(vmName: 'ubuntu-24.04'),
    '707_text200_operations_tab': const VmPage(vmName: 'ubuntu-24.04'),
    '720_text200_guest_agent': const Manager(),
    '721_text200_stats_chips': const VmPage(vmName: 'ubuntu-24.04'),
    '722_es_guest_write_confirm': const Manager(),
    '723_verify_image': const Manager(),
    '724_verify_image_failed': const Manager(),
    '725_es_verify_failed': const Manager(),
    '726_hc_verify_failed': const Manager(),
    '727_text200_verify_failed': const Manager(),
    '728_settings_load_failed': const VmSettingsPage(vmName: 'ghost-vm'),
    '729_es_settings_load_failed': const VmSettingsPage(vmName: 'ghost-vm'),
    '730_vmpage_not_found': const VmPage(vmName: 'ghost-vm'),
    '731_es_vmpage_not_found': const VmPage(vmName: 'ghost-vm'),
    '709_snapshot_export_linked': const VmPage(vmName: 'ubuntu-24.04'),
    '710_apply_snapshot_memory': const VmPage(vmName: 'ubuntu-24.04'),
    '717_vmpage_stats_chips': const VmPage(vmName: 'ubuntu-24.04'),
    '629_manager_many_grid': const Manager(),
    '630_manager_many_cards': const Manager(),
    '631_manager_many_bottom': const Manager(),
    '632_dashboard_many_vms': const DashboardPage(),
    '633_manager_many_search': const Manager(),
    '634_versions_many': VersionSelection(operatingSystem: _manyVersionsOs),
    '635_snapshots_tab': const VmPage(vmName: 'ubuntu-24.04'),
    '636_disks_tab_media': const VmPage(vmName: 'ubuntu-24.04'),
    '637_hw_tab_rich': const VmPage(vmName: 'ubuntu-24.04'),
    '638_network_tab_rich': const VmPage(vmName: 'ubuntu-24.04'),
    '639_overview_rich': const VmPage(vmName: 'ubuntu-24.04'),
    '640_logs_filtered': const VmPage(vmName: 'ubuntu-24.04'),
    '542_es_manager': const Manager(),
    '543_es_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '544_es_settings': const SettingsPage(),
    '545_text200_security': const Manager(),
    '546_text200_shortcuts': const SettingsPage(),
    '547_text200_snapshot_delete': const VmPage(vmName: 'ubuntu-24.04'),
    '548_text200_vm_settings': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '549_text200_updates': const SettingsPage(),
    '550_text200_vm_menu': const Manager(),
    '551_es_delete_dialog': const Manager(),
    '552_es_security': const Manager(),
    '554_hw_running': const VmPage(vmName: 'ubuntu-24.04'),
    '555_disks_running': const VmPage(vmName: 'ubuntu-24.04'),
    '556_network_running': const VmPage(vmName: 'ubuntu-24.04'),
    '557_ops_running': const VmPage(vmName: 'ubuntu-24.04'),
    '558_logs_running': const VmPage(vmName: 'ubuntu-24.04'),
    '559_reset_confirm': const Manager(),
    '560_shortcut_delete_output': const Manager(),
    '561_eject_cd_output': const VmPage(vmName: 'ubuntu-24.04'),
    '562_replace_cd_output': const VmPage(vmName: 'ubuntu-24.04'),
    '488_usb_rows': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '489_viewer_dropdown': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '490_settings_boot': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '491_settings_console': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '492_settings_devices': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '493_settings_display': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '494_settings_storage_opts': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '495_settings_controller': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '428_updates_no_asset': const SettingsPage(),
    '217_automation_event_log': const AutomationPage(),
    '218_failure_technical': const ActivityPage(),
    '219_evidence_serial_tail': const AutomationPage(),
    '220_vm_states': const Manager(),
    '221_vm_menu_paused': const Manager(),
    '222_vm_page_paused': const VmPage(vmName: 'ubuntu-24.04'),
    '223_backend_down': const Manager(),
    '224_backend_connecting': const Manager(),
    '225_refresh_failed': const Manager(),
    '404_manager_stale': const Manager(),
    '406_sysctl_populated': const AutomationPage(),
    '407_provision_file_list': const AutomationPage(),
    '1004_provision_files_reorder': const AutomationPage(),
    '408_advfilter_checked': OptionSelection(_museumVersion),
    '409_create_drop_overlay': const CreatePage(),
    '410_edit_tags': const Manager(),
    '411_backend_compat_none': const SettingsPage(),
    '412_toml_warnings': const AutomationPage(),
    '371_dashboard_load_error': const DashboardPage(),
    '392_dashboard_empty': const DashboardPage(),
    '394_dashboard_fleet_activity': const DashboardPage(),
    '895_dashboard_fleet_multi': const DashboardPage(),
    '395_dashboard_backend_missing': const DashboardPage(),
    '396_dashboard_check_error': const DashboardPage(),
    '397_serial_offline_history': const Manager(),
    '398_serial_connected': const Manager(),
    '227_snapshot_tag_invalid': const VmPage(vmName: 'ubuntu-24.04'),
    '1003_snapshot_rename_toolong': const VmPage(vmName: 'ubuntu-24.04'),
    '1007_snapshot_rename_empty': const VmPage(vmName: 'ubuntu-24.04'),
    '228_os_row_menu': const OperatingSystemSelection(),
    '229_activity_time_menu': const ActivityPage(),
    '230_console_scale': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '1016_console_scale_dpr': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '231_console_vnc': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '232_console_dpi': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '233_console_monitors': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '425_console_monitors_error': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '234_console_record': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '235_record_format': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '236_record_dest': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '237_record_saved': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '238_console_drop_overlay': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '239_console_drop_dest': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '388_console_scale_menu': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '389_console_manual_zoom': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '390_console_grab': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '391_console_waiting': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '240_quit_confirm': const Manager(),
    '241_quit_saving': const Manager(),
    '242_report_saved': const SettingsPage(),
    '243_profile_saved': const AutomationPage(),
    '244_history_saved': const ActivityPage(),
    '245_thumb_picked': const Manager(),
    '246_keyring_backup': const Manager(),
    '247_keyring_restore': const Manager(),
    '248_keyring_miss': const Manager(),
    '249_ssh_keyring': const VmPage(vmName: 'ubuntu-24.04'),
    '250_identity_picked': const VmPage(vmName: 'ubuntu-24.04'),
    '251_api_keys_keyring': const SettingsPage(),
    '252_api_keys_file': const SettingsPage(),
    '253_api_keys_none': const SettingsPage(),
    '254_guest_files_pull': const Manager(),
    '255_ssh_config_written': const VmPage(vmName: 'ubuntu-24.04'),
    '256_ssh_test_ok': const VmPage(vmName: 'ubuntu-24.04'),
    '257_keyring_unavailable': const Manager(),
    '258_tls_revoked': const Manager(),
    '259_output_copy': const Manager(),
    '260_state_diverged': const Manager(),
    '262_record_rotated': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '263_guest_pull_partial': const Manager(),
    '264_drop_conf_added': const CreatePage(),
    '265_drop_unsupported': const CreatePage(),
    '1011_drop_image': const CreatePage(),
    '266_drop_imported': const CreatePage(),
    // VmMonitorCard is wired nowhere in lib/ today — host it bare
    // like monitor_card_test does so the STO-10 chip is reachable.
    '267_monitor_ioerr': Scaffold(
      body: SingleChildScrollView(
        child: VmMonitorCard(confPath: '${_vmDir.path}/ubuntu-24.04.conf'),
      ),
    ),
    '268_ssh_copy_cmd': const VmPage(vmName: 'ubuntu-24.04'),
    '269_ssh_test_refused': const VmPage(vmName: 'ubuntu-24.04'),
    '270_ssh_config_failed': const VmPage(vmName: 'ubuntu-24.04'),
    '272_monitor_reconnect_fail': Scaffold(
      body: SingleChildScrollView(
        child: VmMonitorCard(confPath: '${_vmDir.path}/ubuntu-24.04.conf'),
      ),
    ),
    '393_monitor_metrics': Scaffold(
      body: SingleChildScrollView(
        child: VmMonitorCard(confPath: '${_vmDir.path}/ubuntu-24.04.conf'),
      ),
    ),
    '413_monitor_export_menu': Scaffold(
      body: SingleChildScrollView(
        child: VmMonitorCard(confPath: '${_vmDir.path}/ubuntu-24.04.conf'),
      ),
    ),
    '414_activity_kind_menu': const ActivityPage(),
    '415_activity_target_menu': const ActivityPage(),
    '416_manager_favourites': const Manager(),
    '417_backup_verify_error': const Manager(),
    '418_trash_error': const Manager(),
    '419_hotplug_error': const Manager(),
    '420_move_error': const Manager(),
    '421_guest_files_ls_error': const Manager(),
    '422_offline_disk_error': const Manager(),
    '423_confeditor_bad_lines': const Manager(),
    '424_snapshots_load_error': const VmPage(vmName: 'ubuntu-24.04'),
    '273_guest_upload_fail': const Manager(),
    '274_console_send_fail': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '275_offline_pull_partial': const Manager(),
    '276_conf_copy_saved': const Manager(),
    '277_keyring_backup_fail': const Manager(),
    '278_report_copied': const DiagnosticsPage(),
    '279_serial_live': const Manager(),
    '280_issue_copied': const DiagnosticsPage(),
    '281_dep_warning': const Scaffold(
      body: SingleChildScrollView(child: DependencyWarning()),
    ),
    '282_clone_name_exists': const Manager(),
    '283_console_send_ok': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '285_guest_overwrite_ask': const Manager(),
    '286_offline_pull_ok': const Manager(),
    '287_update_check_error': const SettingsPage(),
    '967_update_error_timeout': const SettingsPage(),
    '968_update_error_tls': const SettingsPage(),
    '969_update_error_service': const SettingsPage(),
    '970_update_error_rejected': const SettingsPage(),
    '971_update_error_response': const SettingsPage(),
    '972_update_error_unknown': const SettingsPage(),
    '973_update_download_failed': const SettingsPage(),
    '984_update_download_mismatch': const SettingsPage(),
    '985_update_download_connection': const SettingsPage(),
    '288_health_degraded': const VmPage(vmName: 'debian-12'),
    '289_guest_pull_cancel': const Manager(),
    '290_conf_history': const Manager(),
    '291_new_collection': const Manager(),
    '292_automation_check_dup': const AutomationPage(),
    '293_automation_preset_clash': const AutomationPage(),
    '756_check_type_manual': const AutomationPage(),
    '757_check_type_metric': const AutomationPage(),
    '758_check_type_service': const AutomationPage(),
    '759_check_type_derive': const AutomationPage(),
    '760_check_issues_banner': const AutomationPage(),
    '761_check_derive_mount': const AutomationPage(),
    '762_check_type_version': const AutomationPage(),
    '763_check_type_sysctl': const AutomationPage(),
    '764_check_type_log': const AutomationPage(),
    '765_check_type_file': const AutomationPage(),
    '766_check_type_port': const AutomationPage(),
    '767_check_type_http': const AutomationPage(),
    '768_check_type_package': const AutomationPage(),
    '769_check_type_process': const AutomationPage(),
    '770_check_type_tcp': const AutomationPage(),
    '771_check_type_qmp': const AutomationPage(),
    '772_check_type_qmp_probe': const AutomationPage(),
    '773_check_type_proc': const AutomationPage(),
    '774_check_type_snapshot': const AutomationPage(),
    '775_check_type_manifest': const AutomationPage(),
    '776_check_type_binary': const AutomationPage(),
    '777_check_type_mount': const AutomationPage(),
    '778_check_type_listener': const AutomationPage(),
    '779_check_type_dns': const AutomationPage(),
    '780_checks_chips_section': const AutomationPage(),
    '781_checks_custom_chip': const AutomationPage(),
    '294_backend_compat_ok': const SettingsPage(),
    '295_backend_compat_bad': const SettingsPage(),
    '296_plugin_run': const DiagnosticsPage(),
    '553_diag_plugins': const DiagnosticsPage(),
    '297_vm_lock_pin': const Manager(),
    '298_vm_unlock_wrong': const Manager(),
    '299_policy_disabled': const VmPage(vmName: 'ubuntu-24.04'),
    '300_chord_confirm': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '301_paste_lines': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '302_add_command': const AutomationPage(),
    '303_add_user': const AutomationPage(),
    '304_add_sysctl': const AutomationPage(),
    '305_clone_race_snack': const Manager(),
    '306_provision_file_form': const AutomationPage(),
    '399_provision_command_form': const AutomationPage(),
    '400_provision_user_form': const AutomationPage(),
    '401_vm_raw_editor': const Manager(),
    '402_vm_pending_changes': const Manager(),
    '403_snapshot_create_options': const Manager(),
    '307_reapply_internal': const AutomationPage(),
    '308_provision_unavailable': const AutomationPage(),
    '309_swtpm_missing': const CreatePage(),
    '310_workdir_unwritable': const CreatePage(),
    '311_shot_viewer_local': OptionSelection(_museumDebShotsVersion),
    '312_console_fullscreen': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '313_settings_extra_keys': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '314_copy_overwrite_ask': const Manager(),
    '315_image_unavailable': const CreatePage(),
    '316_macos_cpu_missing': const CreatePage(),
    '317_pool_unwritable': const CreatePage(),
    '318_wizard_low_space': const CreateWizardPage(),
    '319_wizard_unwritable': const CreateWizardPage(),
    '320_guest_addresses': const VmPage(vmName: 'ubuntu-24.04'),
    '321_guest_ip_agent_missing': const VmPage(vmName: 'ubuntu-24.04'),
    '370_guest_ip_booting': const VmPage(vmName: 'ubuntu-24.04'),
    '372_guest_ip_error': const VmPage(vmName: 'ubuntu-24.04'),
    '322_monitor_reconnect_ok': Scaffold(
      body: SingleChildScrollView(
        child: VmMonitorCard(confPath: '${_vmDir.path}/ubuntu-24.04.conf'),
      ),
    ),
    '323_run_poll_status': const AutomationPage(),
    '324_snapshot_desc_dialog': const VmPage(vmName: 'ubuntu-24.04'),
    '325_boot_test_badge': const VmPage(vmName: 'ubuntu-24.04'),
    '823_boot_test_info': const VmPage(vmName: 'ubuntu-24.04'),
    '824_boot_test_warn': const VmPage(vmName: 'ubuntu-24.04'),
    '825_boot_test_bad': const VmPage(vmName: 'ubuntu-24.04'),
    '956_boot_test_inconclusive': const VmPage(vmName: 'ubuntu-24.04'),
    '957_boot_test_qemu_error': const VmPage(vmName: 'ubuntu-24.04'),
    '958_boot_test_shutdown': const VmPage(vmName: 'ubuntu-24.04'),
    '959_boot_test_no_media': const VmPage(vmName: 'ubuntu-24.04'),
    '960_boot_test_not_downloaded': const VmPage(vmName: 'ubuntu-24.04'),
    '961_boot_test_unrecognized': const VmPage(vmName: 'ubuntu-24.04'),
    '326_ssh_guest_addr': const VmPage(vmName: 'ubuntu-24.04'),
    '327_op_running_cancel': const VmPage(vmName: 'ubuntu-24.04'),
    '328_guest_agent_mem': const Manager(),
    '329_guest_agent_ps': const Manager(),
    '711_guest_agent_ping': const Manager(),
    '712_guest_agent_info': const Manager(),
    '713_guest_agent_freeze_status': const Manager(),
    '714_guest_agent_run': const Manager(),
    '715_guest_agent_check_tools': const Manager(),
    '716_guest_agent_reboot': const Manager(),
    '718_guest_agent_power_done': const Manager(),
    '719_es_guest_agent': const Manager(),
    '380_guest_disks': const Manager(),
    '381_guest_load': const Manager(),
    '382_guest_windows_mem': const Manager(),
    '330_toml_warnings': const AutomationPage(),
    '331_shots_unavailable': OptionSelection(_museumDebShotsVersion),
    '332_run_verify_mixed': const AutomationPage(),
    '333_run_review_approved': const AutomationPage(),
    '334_run_ready_warnings': const AutomationPage(),
    '335_run_repair_rows': const AutomationPage(),
    '336_run_review_rejected': const AutomationPage(),
    '337_run_unsafe_purpose': const AutomationPage(),
    '338_run_evidence_ok': const AutomationPage(),
    '974_run_evidence_types': const AutomationPage(),
    '976_run_err_bad_profile': const AutomationPage(),
    '977_run_err_no_provider': const AutomationPage(),
    '978_run_err_resume_live': const AutomationPage(),
    '979_run_err_resume': const AutomationPage(),
    '980_run_err_keypair': const AutomationPage(),
    '981_run_err_no_manifest': const AutomationPage(),
    '982_run_err_unknown': const AutomationPage(),
    '1000_run_err_cancelled': const AutomationPage(),
    '1001_run_err_ports': const AutomationPage(),
    '339_run_evidence_bad': const AutomationPage(),
    '340_run_skip_warnings': const AutomationPage(),
    '341_run_chips': const AutomationPage(),
    '342_run_failed': const AutomationPage(),
    '343_run_diag_errors': const AutomationPage(),
    '344_external_runs_filters': const AutomationPage(),
    '345_external_hide': const AutomationPage(),
    '346_os_catalogue_error': const OperatingSystemSelection(),
    '347_os_search_empty': const OperatingSystemSelection(),
    '348_activity_no_match': const ActivityPage(),
    '349_run_provision_ops': const AutomationPage(),
    '350_run_reconfigure_live': const AutomationPage(),
    '351_run_live': const AutomationPage(),
    '352_version_no_match': VersionSelection(operatingSystem: _captureOs),
    '354_version_arch_check': VersionSelection(operatingSystem: _captureOs),
    '355_run_journal_diverged': const AutomationPage(),
    '356_external_partial_scan': const AutomationPage(),
    '357_external_resume': const AutomationPage(),
    '358_plan_interactive': const AutomationPage(),
    '359_plan_appliance': const AutomationPage(),
    '360_option_no_match': OptionSelection(_manyOptionsVersion),
    '361_output_hint_kvm': VersionSelection(operatingSystem: _captureOs),
    '363_output_hint_disk_full': VersionSelection(operatingSystem: _captureOs),
    '364_output_hint_swtpm': VersionSelection(operatingSystem: _captureOs),
    '365_output_hint_port': VersionSelection(operatingSystem: _captureOs),
    '366_output_hint_image': VersionSelection(operatingSystem: _captureOs),
    '367_output_hint_spice': VersionSelection(operatingSystem: _captureOs),
    '369_attach_no_vms': const AutomationPage(),
    '362_run_log_dropped': const AutomationPage(),
    '149_snapshots_menu': const VmPage(vmName: 'ubuntu-24.04'),
    '150_snapshot_policy': const VmPage(vmName: 'ubuntu-24.04'),
    '151_snapshot_rename': const VmPage(vmName: 'ubuntu-24.04'),
    '152_snapshot_export': const VmPage(vmName: 'ubuntu-24.04'),
    '153_guest_files_rename': const Manager(),
    '154_import_pool': const CreatePage(),
    '155_import_result': const CreatePage(),
    '156_op_output_detail': const ActivityPage(),
    '157_option_screenshot': OptionSelection(_museumShotsVersion),
    '57_settings_shortcuts': const SettingsPage(),
    '58_settings_managed_networks': const SettingsPage(),
    '59_settings_pools': const SettingsPage(),
    '60_settings_language': const SettingsPage(),
    '61_settings_text_scale': const SettingsPage(),
    '62_settings_default_memory': const SettingsPage(),
    '63_settings_default_cores': const SettingsPage(),
    '64_settings_default_disk': const SettingsPage(),
    '65_settings_profile': const SettingsPage(),
    '66_settings_display_viewer': const SettingsPage(),
    '67_settings_bottom': const SettingsPage(),
    '69_about_dialog': const DiagnosticsPage(),
    '70_catalog_metadata': const OperatingSystemSelection(),
    '71_catalog_filters': const OperatingSystemSelection(),
    '72_os_list_scrolled': const OperatingSystemSelection(),
    '429_catalog_grouped': OptionSelection(_museumVersion),
    '73_activity_entries': const ActivityPage(),
    '374_activity_statuses': const ActivityPage(),
    '74_automation_bottom': const AutomationPage(),
    '75_vm_settings_bottom': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '785_catalog_metadata_rich': const OperatingSystemSelection(),
    '991_catalog_tags_dense': const OperatingSystemSelection(),
    '992_catalog_tags_edge': const OperatingSystemSelection(),
    '993_catalog_exec_tags': const OperatingSystemSelection(),
    '994_catalog_tags_dense': const OperatingSystemSelection(),
    '995_catalog_tags_dense': const OperatingSystemSelection(),
    '996_catalog_tags_dense': const OperatingSystemSelection(),
    '997_catalog_tags_dense': const OperatingSystemSelection(),
    '998_catalog_tags_dense': const OperatingSystemSelection(),
    '999_catalog_tags_dense': const OperatingSystemSelection(),
    '786_catalog_metadata_artifact': const OperatingSystemSelection(),
    '788_check_type_preset': const AutomationPage(),
    '789_option_group_interface': OptionSelection(_museumGroupsVersion),
    '790_option_group_emulator': OptionSelection(_museumGroupsVersion),
    '791_option_group_collapsed': OptionSelection(_museumGroupsVersion),
    '792_option_group_none': OptionSelection(_museumGroupsVersion),
    '793_option_advfilter_applied': OptionSelection(_museumGroupsVersion),
    '794_guest_agent_freeze': const Manager(),
    '795_guest_agent_thaw': const Manager(),
    '796_os_download_urls': const OperatingSystemSelection(),
    '797_os_check_updates': const OperatingSystemSelection(),
    '798_option_group_era': OptionSelection(_museumGroupsVersion),
    '799_guest_agent_install_done': const Manager(),
    '800_vm_send_cad': const Manager(),
    '801_vm_suspend_disk': const Manager(),
    '802_vm_start_offline': const Manager(),
    '803_vm_restart_output': const VmPage(vmName: 'ubuntu-24.04'),
    '804_vm_kill_output': const VmPage(vmName: 'ubuntu-24.04'),
    '805_vm_status_quo_output': const VmPage(vmName: 'ubuntu-24.04'),
    '806_vm_viewer_output': const VmPage(vmName: 'ubuntu-24.04'),
    '807_vm_vnc_output': const VmPage(vmName: 'ubuntu-24.04'),
    '808_vm_spice_output': const VmPage(vmName: 'ubuntu-24.04'),
    '809_vm_fullscreen_output': const VmPage(vmName: 'ubuntu-24.04'),
    '810_vm_publicdir_output': const VmPage(vmName: 'ubuntu-24.04'),
    '811_vm_ignore_msrs_output': const VmPage(vmName: 'ubuntu-24.04'),
    '812_vm_ignore_msrs_always_output': const VmPage(vmName: 'ubuntu-24.04'),
    '813_vm_fullscreen_toggle': const VmPage(vmName: 'ubuntu-24.04'),
    '814_vm_create_disk_output': const VmPage(vmName: 'ubuntu-24.04'),
    '815_vm_disk_resize_commit_output': const VmPage(vmName: 'ubuntu-24.04'),
    '816_vm_autostart_output': const VmPage(vmName: 'ubuntu-24.04'),
    '817_vm_doctor_fix_output': const VmPage(vmName: 'ubuntu-24.04'),
    '818_vm_trash_output': const VmPage(vmName: 'ubuntu-24.04'),
    '819_vm_backup_output': const VmPage(vmName: 'ubuntu-24.04'),
    '820_vm_send_keys_output': const VmPage(vmName: 'ubuntu-24.04'),
    '821_vm_type_text_output': const VmPage(vmName: 'ubuntu-24.04'),
    '822_vm_snapshot_info_output': const VmPage(vmName: 'ubuntu-24.04'),
    '826_diagnostics_copy_report': const DiagnosticsPage(),
    '827_diagnostics_save_report': const DiagnosticsPage(),
    '829_problem_save_report': const DiagnosticsPage(),
    '830_es_vm_advanced_menu': const VmPage(vmName: 'ubuntu-24.04'),
    '831_es_problem_review': const DiagnosticsPage(),
    '832_text200_problem_review': const DiagnosticsPage(),
    '833_hc_boot_test_warn': const VmPage(vmName: 'ubuntu-24.04'),
    '834_es_vm_page_disks': const VmPage(vmName: 'ubuntu-24.04'),
    '835_es_vm_page_network': const VmPage(vmName: 'ubuntu-24.04'),
    '836_hc_vm_console': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '838_es_catalog_metadata': const OperatingSystemSelection(),
    '839_es_config_editor': const Manager(),
    '840_es_ssh_dialog': const VmPage(vmName: 'ubuntu-24.04'),
    '841_es_clone_dialog': const Manager(),
    '842_es_notes_dialog': const Manager(),
    '843_es_scheduled_dialog': const Manager(),
    '844_hc_monitor_metrics': Scaffold(
      body: SingleChildScrollView(
        child: VmMonitorCard(confPath: '${_vmDir.path}/ubuntu-24.04.conf'),
      ),
    ),
    '845_es_vm_console': VmConsolePage(
      vm: 'ubuntu-24.04',
      confPath: '${_vmDir.path}/ubuntu-24.04.conf',
    ),
    '846_text200_config_editor': const Manager(),
    '847_es_snapshot_rename': const VmPage(vmName: 'ubuntu-24.04'),
    '848_text200_ssh_dialog': const VmPage(vmName: 'ubuntu-24.04'),
    '849_es_vm_page_console': const VmPage(vmName: 'ubuntu-24.04'),
    '850_es_vm_page_operations': const VmPage(vmName: 'ubuntu-24.04'),
    '851_es_vm_page_logs': const VmPage(vmName: 'ubuntu-24.04'),
    '852_es_vm_page_hardware': const VmPage(vmName: 'ubuntu-24.04'),
    '853_hc_vm_page_operations': const VmPage(vmName: 'ubuntu-24.04'),
    '854_hc_vm_page_console': const VmPage(vmName: 'ubuntu-24.04'),
    '855_hc_vm_page_logs': const VmPage(vmName: 'ubuntu-24.04'),
    '856_hc_vm_settings': const VmSettingsPage(vmName: 'ubuntu-24.04'),
    '857_es_hc_text200_manager': const Manager(),
    '858_es_hc_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '859_es_text200_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '860_hc_text200_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '861_es_compact_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '862_hc_compact_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '863_es_hc_text200_vm_page': const VmPage(vmName: 'ubuntu-24.04'),
    '864_manager_thumbnails': const Manager(),
    '865_vm_menu_reduced_caps': const Manager(),
    '866_vm_menu_running_reduced_caps': const Manager(),
    '867_vm_menu_partial_caps': const Manager(),
    '868_vm_menu_guest_power_submenu': const Manager(),
    '869_vm_menu_start_options_submenu': const Manager(),
    '870_vm_menu_hardware_submenu': const Manager(),
    '871_grid_vm_menu': const Manager(),
    '874_vm_menu_screenshot': const Manager(),
    '875_vm_menu_reset_thumbnail': const Manager(),
    '876_vm_page_restricted_ops': const VmPage(vmName: 'ubuntu-24.04'),
    '877_vm_page_header_screenshot': const VmPage(vmName: 'ubuntu-24.04'),
    '880_vm_page_partial_ops': const VmPage(vmName: 'ubuntu-24.04'),
    '878_collection_start_all': const Manager(),
    '879_vm_page_overview_rich': const VmPage(vmName: 'ubuntu-24.04'),
  };

  // Surfaces that only exist when a VM is running: the pid/ports files are
  // written before pumpWidget so the first _getVms scan marks it active.
  final interactionRunningVms = <String, String>{
    '18_vm_menu_running': 'debian-12',
    '19_vm_stop_confirm': 'debian-12',
    '26_vm_row_busy': 'debian-12',
    '35_vm_page_console_running': 'ubuntu-24.04',
    '36_vm_page_snapshots_running': 'ubuntu-24.04',
    // `if (active)` menu entries — only present on a running row.
    '42_vm_menu_scheduled': 'debian-12',
    '522_suspend_ram_output': 'debian-12',
    '523_wake_guest_output': 'debian-12',
    '373_scheduled_populated': 'debian-12',
    '44_vm_menu_guest_files': 'debian-12',
    '47_vm_menu_guest_agent': 'debian-12',
    '54_vm_menu_serial_console': 'debian-12',
    '397_serial_offline_history': 'debian-12',
    '398_serial_connected': 'debian-12',
    '454_serial_search': 'debian-12',
    // 456 — ubuntu-24.04 running so 'Running first' visibly reorders it
    // above the alphabetically-earlier debian-12.
    '456_manager_sort_running': 'ubuntu-24.04',
    // 646 — mixed fleet under 'Select all': ubuntu running keeps
    // Shut down/Pause enabled while Resume disables ('Requires a
    // paused VM'), exercising the DisabledReason branch per action.
    '646_manager_selection_mixed': 'ubuntu-24.04',
    // 647/648 — same mixed fleet so the review dialog subtitles show
    // 'running' on ubuntu and 'stopped' on the others.
    '647_batch_review_delete': 'ubuntu-24.04',
    '648_batch_review_start': 'ubuntu-24.04',
    // 665 — mixed fleet + delayed runVmJson: 'Shut down' applies to
    // the running ubuntu only; its powerdown stays in flight so the
    // busy toolbar is what the golden sees.
    '665_batch_busy': 'ubuntu-24.04',
    // 671/672 — running debian-12 so the row's stop affordance is
    // enabled and the dialog's force path has a live target.
    '671_manager_stop_dialog': 'debian-12',
    '672_force_stop_done': 'debian-12',
    // 682/687/691 — 'Shut down'/'Apagar' is gated on a running VM in
    // the selection; without one the batch button is disabled and
    // the review dialog never opens (goldens came out identical to
    // the plain selection toolbar).
    '682_text200_batch_review': 'ubuntu-24.04',
    '687_es_batch_review': 'ubuntu-24.04',
    '691_hc_batch_review': 'ubuntu-24.04',
    '55_vm_menu_hotplug': 'debian-12',
    '56_manager_running': 'debian-12',
    // VmPage advanced-menu entries gated on an active lifecycle state.
    '77_vm_page_menu_running': 'ubuntu-24.04',
    '782_vm_page_menu_bottom': 'ubuntu-24.04',
    // 830 — same running menu under es: the active-gated verbs stay
    // enabled so the translated labels are all live.
    '830_es_vm_advanced_menu': 'ubuntu-24.04',
    // 840 — running so the seeded .ports exists for 'Conectar con SSH'.
    '840_es_ssh_dialog': 'ubuntu-24.04',
    // 848 — text200 twin of the same flow; same .ports seed.
    '848_text200_ssh_dialog': 'ubuntu-24.04',
    // 849 — running so the .ports tiles render next to the guest
    // addresses card.
    '849_es_vm_page_console': 'ubuntu-24.04',
    // 854 — hc twin of 849/320: same .ports + guestIp seeds.
    '854_hc_vm_page_console': 'ubuntu-24.04',
    // 843 — the schedule rows belong to debian-12 (373's seed).
    '843_es_scheduled_dialog': 'debian-12',
    '78_vm_page_send_keys': 'ubuntu-24.04',
    '79_vm_page_type_text': 'ubuntu-24.04',
    '932_send_keys_required': 'ubuntu-24.04',
    '933_type_text_required': 'ubuntu-24.04',
    '934_snapshot_info_required': 'ubuntu-24.04',
    '938_guest_mkdir_required': 'debian-12',
    '939_guest_rename_required': 'debian-12',
    '1002_guest_mkdir_invalid': 'debian-12',
    '1006_guest_rename_invalid': 'debian-12',
    '84_vm_page_stop': 'ubuntu-24.04',
    // 183 — a running row so the stop affordance opens the
    // graceful-vs-force dialog.
    '183_shutdown_grace_snack': 'debian-12',
    '433_shutdown_forced_snack': 'debian-12',
    '438_apply_forwards': 'debian-12',
    '442_connect_ssh_dead': 'debian-12',
    '443_connect_no_terminal': 'debian-12',
    // 505/506 — Console tab on the running VM: .ports publishes
    // spice,5930; 505 swaps the probe for a viewer-less one, 506
    // keeps the default (spicy present → TCP probe → refused).
    '505_console_viewer_missing': 'ubuntu-24.04',
    '506_console_spice_closed': 'ubuntu-24.04',
    // 745 — running so the seeded .ports exists; the interaction
    // rewrites its spice line to the live listener's ephemeral port.
    '745_spice_connect_opened': 'ubuntu-24.04',
    // 554-558 — VmPage tabs on the running VM (the .ports seed makes
    // Network live; Disks may probe the guest agent).
    '554_hw_running': 'ubuntu-24.04',
    '555_disks_running': 'ubuntu-24.04',
    '556_network_running': 'ubuntu-24.04',
    '557_ops_running': 'ubuntu-24.04',
    '558_logs_running': 'ubuntu-24.04',
    // 'Reset' requires an active VM (monitorCommands + active gate).
    '559_reset_confirm': 'debian-12',
    // Media section is active-only too.
    '561_eject_cd_output': 'ubuntu-24.04',
    // Overview tab on the running VM — live badge + health cards.
    '563_vm_overview_running': 'ubuntu-24.04',
    '562_replace_cd_output': 'ubuntu-24.04',
    // 509 — running VM so the health card's state/ports rows go ok;
    // dir pins the pool root → absolute confPath → the seeded .ports
    // file resolves for portsPresent.
    '509_health_all_ok': 'ubuntu-24.04',
    '908_vm_health_disk_unknown': 'ubuntu-24.04',
    // 510/511 — running row so the connect tile renders its chips and
    // icon buttons; the probes above toggle spicy/terminal.
    '510_connect_no_spicy': 'debian-12',
    '511_connect_no_terminal': 'debian-12',
    // 201 — running row so the seeded .ports chips render.
    '201_copy_chip_snack': 'debian-12',
    // 608 — /machines?status=running deep link: ubuntu live, the other
    // two confs filter out of the list.
    '608_shell_manager_running': 'ubuntu-24.04',
    // 614 — same live VmPage as 606 but running, inside the shell.
    '614_shell_vm_page_running': 'debian-12',
    // 615 — ubuntu live so ?status=stopped actually excludes a row
    // (without it all three confs are stopped and the filter is moot).
    '615_shell_manager_stopped': 'ubuntu-24.04',
    // 632 — one live VM inside the 15-VM library: the dashboard's
    // running count and attention card reflect the mixed inventory.
    '632_dashboard_many_vms': 'fedora-work',
    '85_vm_ssh_dialog': 'ubuntu-24.04',
    // 384 — running VM so the header actions match the monitor console.
    '384_monitor_console': 'ubuntu-24.04',
    // Second-level passes over running-row dialogs.
    '131_hotplug_attach': 'debian-12',
    '132_guest_files_rows': 'debian-12',
    '133_guest_files_write': 'debian-12',
    '134_guest_files_mkdir': 'debian-12',
    '135_guest_files_delete': 'debian-12',
    '153_guest_files_rename': 'debian-12',
    '161_vm_action_confirm': 'ubuntu-24.04',
    '136_guest_agent_tools': 'debian-12',
    '146_guest_agent_power': 'debian-12',
    '147_vm_delete_running': 'debian-12',
    '165_vm_reset_confirm': 'debian-12',
    // Live-console captures — the running seed writes the pid + .ports
    // (vnc line lands on the FakeRfbServer port).
    '231_console_vnc': 'ubuntu-24.04',
    '232_console_dpi': 'ubuntu-24.04',
    '233_console_monitors': 'ubuntu-24.04',
    '425_console_monitors_error': 'ubuntu-24.04',
    '234_console_record': 'ubuntu-24.04',
    '235_record_format': 'ubuntu-24.04',
    '236_record_dest': 'ubuntu-24.04',
    '237_record_saved': 'ubuntu-24.04',
    '238_console_drop_overlay': 'ubuntu-24.04',
    '239_console_drop_dest': 'ubuntu-24.04',
    '388_console_scale_menu': 'ubuntu-24.04',
    '389_console_manual_zoom': 'ubuntu-24.04',
    '390_console_grab': 'ubuntu-24.04',
    '391_console_waiting': 'ubuntu-24.04',
    '466_console_clip_sync_off': 'ubuntu-24.04',
    '467_console_auto_resize_on': 'ubuntu-24.04',
    '468_console_rec_paused': 'ubuntu-24.04',
    '473_console_reconnect': 'ubuntu-24.04',
    '474_console_screendump': 'ubuntu-24.04',
    // Quit interception needs a live pid under workingDirectoryProvider.
    '240_quit_confirm': 'ubuntu-24.04',
    '241_quit_saving': 'ubuntu-24.04',
    '249_ssh_keyring': 'ubuntu-24.04',
    '250_identity_picked': 'ubuntu-24.04',
    // Guest-files menu items only exist on an active row.
    '254_guest_files_pull': 'debian-12',
    '255_ssh_config_written': 'ubuntu-24.04',
    '256_ssh_test_ok': 'ubuntu-24.04',
    // 'running' only via the pid file — the registry still says
    // 'stopped', which is exactly the divergence the capture wants.
    '260_state_diverged': 'debian-12',
    '262_record_rotated': 'ubuntu-24.04',
    '263_guest_pull_partial': 'debian-12',
    '267_monitor_ioerr': 'ubuntu-24.04',
    '268_ssh_copy_cmd': 'ubuntu-24.04',
    '269_ssh_test_refused': 'ubuntu-24.04',
    '270_ssh_config_failed': 'ubuntu-24.04',
    '272_monitor_reconnect_fail': 'ubuntu-24.04',
    '273_guest_upload_fail': 'debian-12',
    '274_console_send_fail': 'ubuntu-24.04',
    '279_serial_live': 'debian-12',
    '283_console_send_ok': 'ubuntu-24.04',
    // 421 — running so 'Guest files…' exists; the seeded guestExec
    // answers exitCode 1 → the inline ls error line.
    '421_guest_files_ls_error': 'debian-12',
    // 684/689 — running so 'Guest files…' exists in the ⋯ menu.
    '684_text200_guest_files': 'debian-12',
    '689_es_guest_files': 'debian-12',
    '690_hc_guest_files': 'debian-12',
    // 706 — running so the Console tab's connect controls enable.
    '706_text200_console_tab': 'ubuntu-24.04',
    '717_vmpage_stats_chips': 'ubuntu-24.04',
    '720_text200_guest_agent': 'debian-12',
    '721_text200_stats_chips': 'ubuntu-24.04',
    '722_es_guest_write_confirm': 'debian-12',
    // 710 reused for apply_snapshot_memory — the earlier Advanced-menu
    // attempt duplicated 77_vm_page_menu_running (0px diff) and was
    // retired; the id now goldens the SNAP-03 RAM-resume confirm.
    '285_guest_overwrite_ask': 'debian-12',
    '288_health_degraded': 'debian-12',
    '289_guest_pull_cancel': 'debian-12',
    '300_chord_confirm': 'ubuntu-24.04',
    '312_console_fullscreen': 'ubuntu-24.04',
    '320_guest_addresses': 'ubuntu-24.04',
    '321_guest_ip_agent_missing': 'ubuntu-24.04',
    '370_guest_ip_booting': 'ubuntu-24.04',
    '372_guest_ip_error': 'ubuntu-24.04',
    '322_monitor_reconnect_ok': 'ubuntu-24.04',
    '326_ssh_guest_addr': 'ubuntu-24.04',
    '301_paste_lines': 'ubuntu-24.04',
    '328_guest_agent_mem': 'debian-12',
    '329_guest_agent_ps': 'debian-12',
    '711_guest_agent_ping': 'debian-12',
    '712_guest_agent_info': 'debian-12',
    '713_guest_agent_freeze_status': 'debian-12',
    '714_guest_agent_run': 'debian-12',
    '715_guest_agent_check_tools': 'debian-12',
    '716_guest_agent_reboot': 'debian-12',
    '718_guest_agent_power_done': 'debian-12',
    '719_es_guest_agent': 'debian-12',
    '794_guest_agent_freeze': 'debian-12',
    '795_guest_agent_thaw': 'debian-12',
    '799_guest_agent_install_done': 'debian-12',
    '800_vm_send_cad': 'debian-12',
    '801_vm_suspend_disk': 'debian-12',
    // 803-813 — running ubuntu-24.04 so the `active`-gated Advanced
    // items render (Restart/Kill/Save state/viewers/Media-adjacent).
    for (final id in [
      '803_vm_restart_output',
      '804_vm_kill_output',
      '805_vm_status_quo_output',
      '806_vm_viewer_output',
      '807_vm_vnc_output',
      '808_vm_spice_output',
      '809_vm_fullscreen_output',
      '810_vm_publicdir_output',
      '811_vm_ignore_msrs_output',
      '812_vm_ignore_msrs_always_output',
      '813_vm_fullscreen_toggle',
      '820_vm_send_keys_output',
      '821_vm_type_text_output',
    ])
      id: 'ubuntu-24.04',
    '380_guest_disks': 'debian-12',
    '381_guest_load': 'debian-12',
    '382_guest_windows_mem': 'windows-11',
    // 866 — running row so the `if (active)` gated verbs would render
    // were the caps not off; the point is they stay hidden.
    '866_vm_menu_running_reduced_caps': 'debian-12',
    // 868 — 'Guest & power' members are all `if (active)` items, so
    // the submenu only exists on a running row.
    '868_vm_menu_guest_power_submenu': 'debian-12',
    // 874 — 'Screenshot' is `if (active)`-gated.
    '874_vm_menu_screenshot': 'debian-12',
    // 877 — VmPage header buttons need an active VM.
    '877_vm_page_header_screenshot': 'ubuntu-24.04',
  };

  /// Captures needing the empty-library fixture — the first-run Welcome
  /// dialog only fires when the backend reports zero machines.
  final interactionEmptyLibrary = <String>{
    '127_manager_welcome',
    '128_library_empty',
    '392_dashboard_empty',
  };

  /// Captures whose surface IS a SnackBar — `_capture` clears pending
  /// snackbars before rasterizing, so these opt out of the clearing.
  /// Per-capture backend-preflight results — e.g. 216 seeds a missing
  /// backend so Diagnostics' 'Setup / dependencies' tiles expand.
  final interactionPreflight = <String, BackendPreflight>{
    '216_diag_check_expand': FakeBackendPreflightProbe.missingBackend(),
    '281_dep_warning': FakeBackendPreflightProbe.missingBackend(),
  };

  /// Pinned ApiDiscovery per capture — the Settings 'Remote API' tile
  /// colours `probe.detail` by ApiServiceStatus (ready→green,
  /// unavailable→disabled, everything else→orange). The real provider
  /// probes live sockets that never answer inside fake-async, so the
  /// status line would stay a SizedBox.shrink without these.
  final interactionApiDiscoveries = <String, ApiDiscovery>{
    '962_settings_api_ready': const ApiDiscovery(
      ApiProbe(
        status: ApiServiceStatus.ready,
        writesEnabled: true,
        detail: 'Service ready',
      ),
    ),
    '963_settings_api_write_disabled': const ApiDiscovery(
      ApiProbe(
        status: ApiServiceStatus.writeDisabled,
        detail: 'Service ready (read-only — no token configured)',
      ),
    ),
    '964_settings_api_auth_required': const ApiDiscovery(
      ApiProbe(
        status: ApiServiceStatus.authRequired,
        detail: 'Service requires an access token',
      ),
    ),
    '965_settings_api_incompatible': const ApiDiscovery(
      ApiProbe(
        status: ApiServiceStatus.incompatible,
        detail: 'Service answered with an unexpected format',
      ),
    ),
    '966_settings_api_unavailable': ApiDiscovery.unavailable,
  };

  /// Per-capture backend tweaks applied after every default seed —
  /// inventory states the dedicated parameters cannot express (paused),
  /// registry contents, and the refresh-failure knobs.
  final interactionBackendSetup =
      <String, void Function(FakeVirtualizationBackend)>{
        // 665 — hang every structured command so the batch 'Shut
        // down' stays in flight through the capture.
        '665_batch_busy': (b) => b.hangRunVmJson = true,
        // 983 — freeze the retry's runVmJson so the history entry
        // stays in the 'retrying' lifecycle for the whole capture.
        '983_activity_retrying': (b) => b.hangRunVmJson = true,
        // 666 — same hang for the VmPage action bar: 'Start' enters
        // _busy and every action disables behind the spinner.
        '666_vmpage_action_busy': (b) => b.hangRunVmJson = true,
        // 673/674 — snapshotTree feeds the 'Snapshot tree' block:
        // base → weekly-sync → hotfix-net chain plus a sibling, so
        // depth indent and the delete-branch descendant counts show.
        '673_snapshots_tree_tab': (b) => b.snapshotTreeItems = _snapTreeItems,
        '674_snapshot_branch_delete': (b) =>
            b.snapshotTreeItems = _snapTreeItems,
        '683_text200_snapshots_tree': (b) =>
            b.snapshotTreeItems = _snapTreeItems,
        '688_es_snapshots_tree': (b) => b.snapshotTreeItems = _snapTreeItems,
        '692_hc_snapshots_tree': (b) => b.snapshotTreeItems = _snapTreeItems,
        // 711-713 — the guest-agent read verbs. The fake's
        // guestPing/guestInfo/guestFsFreeze knobs existed but no
        // capture seeded them, so Ping/Info/Freeze-status always
        // rendered 'Unsupported'.
        '711_guest_agent_ping': (b) => b.guestPingResult = {
          'alive': true,
          'pong': true,
          'message': 'guest agent responded in 3 ms',
          'version': '5.2.0',
        },
        '712_guest_agent_info': (b) => b.guestInfoResult = {
          'os_name': 'Ubuntu 24.04.3 LTS',
          'user_name': 'tester',
          'hostname': 'ubuntu-24',
          'kernel': '6.8.0-45-generic',
        },
        '713_guest_agent_freeze_status': (b) => b.guestFreezeResult = {
          'ok': true,
          'frozen': 3,
          'message': 'filesystems frozen',
        },
        // 890 — backend host-info rows merge into the diagnostics
        // 'Host info' card (absent while both maps stay empty).
        '890_diagnostics_host_info': (b) => b.hostInfoResponse = {
          'schemaVersion': 1,
          'applicationVersion': '4.9.9',
          'qemuVersion': '8.2.2',
          'capabilities': {'structuredStatus': true, 'guestAgent': true},
        },
        // 718 — guestPower resolves exit 0 with a stdout line → the
        // output area shows it after the confirm is accepted.
        '718_guest_agent_power_done': (b) => b.guestPowerResult =
            const ProcResult(0, 'shutdown signal sent to guest\n', ''),
        // 721 — same stats envelope as 717 at 200% text.
        '721_text200_stats_chips': (b) =>
            b.vmStatsByTarget['ubuntu-24.04'] = const VmStats({
              'cpus': {
                'return': [
                  <String, Object?>{},
                  <String, Object?>{},
                  <String, Object?>{},
                  <String, Object?>{},
                ],
              },
              'memory': {
                'return': {'actual': 4294967296},
              },
            }),
        // 794/795 — fsfreeze write verbs: same guestFreezeResult knob
        // as 713's status probe, frozen/thawed payloads.
        '794_guest_agent_freeze': (b) => b.guestFreezeResult = {
          'frozen': true,
          'filesystems': 3,
          'message': 'guest agent froze filesystems',
        },
        '795_guest_agent_thaw': (b) => b.guestFreezeResult = {
          'frozen': false,
          'filesystems': 0,
          'message': 'guest agent thawed filesystems',
        },
        // 719 — same freeze-status envelope as 713, es chrome.
        '719_es_guest_agent': (b) => b.guestFreezeResult = {
          'ok': true,
          'frozen': 3,
          'message': 'filesystems frozen',
        },
        // 717 — _MetricsChips watches vmStatsProvider(vmName) → the
        // fake keys by the bare name, not the conf path the sampler
        // uses. Envelope mirrors actStats: QMP {return: …} wrappers.
        '717_vmpage_stats_chips': (b) =>
            b.vmStatsByTarget['ubuntu-24.04'] = const VmStats({
              'cpus': {
                'return': [
                  <String, Object?>{},
                  <String, Object?>{},
                  <String, Object?>{},
                  <String, Object?>{},
                ],
              },
              'memory': {
                'return': {'actual': 4294967296},
              },
            }),
        // 'paused' only reaches _vmStates through the structured
        // registry — without structuredStatus the Manager falls back to
        // the pid scan, which cannot distinguish paused from running.
        '220_vm_states': (b) {
          b.capabilities = {
            'schemaVersion': 1,
            'applicationVersion': '4.9.9',
            'capabilities': {
              'snapshots': true,
              'safeDeletePlan': false,
              'structuredStatus': true,
            },
          };
          // windows-11 stays out of the registry so its dead pid file
          // (interactionDeadPids) drives it to 'stale'; debian-12 paused.
          b.inventoryResult = const VmInventory({
            'debian-12': {
              'vm': 'debian-12',
              'state': 'paused',
              'pid': runningPid,
            },
            'ubuntu-24.04': {'vm': 'ubuntu-24.04', 'state': 'stopped'},
          });
        },
        '221_vm_menu_paused': (b) {
          b.capabilities = {
            'schemaVersion': 1,
            'applicationVersion': '4.9.9',
            'capabilities': {
              'snapshots': true,
              'safeDeletePlan': false,
              'structuredStatus': true,
            },
          };
          b.inventoryResult = const VmInventory({
            'debian-12': {
              'vm': 'debian-12',
              'state': 'paused',
              'pid': runningPid,
            },
          });
        },
        '222_vm_page_paused': (b) {
          b.states = {
            ...b.states,
            'ubuntu-24.04': {
              'name': 'ubuntu-24.04',
              'state': 'paused',
              'pid': runningPid,
            },
          };
        },
        '223_backend_down': (b) => b.available = false,
        // 641 — paused needs structuredStatus: the pid scan cannot
        // distinguish paused from running (same reason as 220).
        '641_shell_manager_paused': (b) {
          b.capabilities = {
            'schemaVersion': 1,
            'applicationVersion': '4.9.9',
            'capabilities': {
              'snapshots': true,
              'safeDeletePlan': false,
              'structuredStatus': true,
            },
          };
          b.inventoryResult = const VmInventory({
            'debian-12': {
              'vm': 'debian-12',
              'state': 'paused',
              'pid': runningPid,
            },
            'ubuntu-24.04': {'vm': 'ubuntu-24.04', 'state': 'stopped'},
            'windows-11': {'vm': 'windows-11', 'state': 'stopped'},
          });
        },
        // 619/622 — same dead-backend seed, hosted on the real shell
        // route so the degraded banner/error sits beside the rail.
        '619_shell_backend_down': (b) => b.available = false,
        '622_shell_vm_page_down': (b) => b.available = false,
        // The registry calls only run when the backend advertises
        // structuredStatus — so the hang/failure knobs must live on
        // listInventory (or listVms, reached via the empty-inventory
        // fallback) and the cap must be on.
        '224_backend_connecting': (b) {
          b.capabilities = {
            'schemaVersion': 1,
            'applicationVersion': '4.9.9',
            'capabilities': {
              'snapshots': true,
              'safeDeletePlan': false,
              'structuredStatus': true,
            },
          };
          // An uncompleted gate keeps the first refresh in flight
          // forever — _refreshedAt stays null so the 'Connecting to
          // backend…' face of the banner renders.
          b.inventoryGate = Completer<void>();
        },
        '225_refresh_failed': (b) {
          b.capabilities = {
            'schemaVersion': 1,
            'applicationVersion': '4.9.9',
            'capabilities': {
              'snapshots': true,
              'safeDeletePlan': false,
              'structuredStatus': true,
            },
          };
          b.listVmsError = Exception('quickemu socket lost');
        },
        '404_manager_stale': (b) {
          b.capabilities = {
            'schemaVersion': 1,
            'applicationVersion': '4.9.9',
            'capabilities': {
              'snapshots': true,
              'safeDeletePlan': false,
              'structuredStatus': true,
            },
          };
          // The capture runs under withClock(_pinnedClock): _refreshedAt
          // and the banner check share the same frozen instant, so the
          // difference is always zero — only a negative threshold reads
          // as stale.
          managerStaleThreshold = const Duration(seconds: -1);
          addTearDown(
            () => managerStaleThreshold = const Duration(seconds: 15),
          );
        },
        // 'Saved to {0}' after a guest-file pull — guestTransfer must
        // answer ok for the snackbar to fire.
        '254_guest_files_pull': (b) =>
            b.guestXferResult = {'ok': true, 'message': 'copied'},
        // Registry 'stopped' vs live pid file → _freshVmState probes
        // 'running' while _vmStates caches 'stopped' — the menu's
        // revalidation refuses the action.
        '260_state_diverged': (b) {
          b.capabilities = {
            'schemaVersion': 1,
            'applicationVersion': '4.9.9',
            'capabilities': {
              'snapshots': true,
              'safeDeletePlan': false,
              'structuredStatus': true,
            },
          };
          b.inventoryResult = const VmInventory({
            'debian-12': {'vm': 'debian-12', 'state': 'stopped'},
            'ubuntu-24.04': {'vm': 'ubuntu-24.04', 'state': 'stopped'},
          });
        },
        // First transfer throws, second answers ok — 'Saved 1,
        // failed: 1'.
        '263_guest_pull_partial': (b) {
          b.guestXferThrow = 1;
          b.guestXferResult = {'ok': true, 'message': 'copied'};
        },
        // STO-10 sample — query-block reports an io-status error on
        // virtio0, painting the 'Disk I/O error' ActionChip.
        '267_monitor_ioerr': (b) =>
            b.vmStatsByTarget['${_vmDir.path}/ubuntu-24.04.conf'] =
                const VmStats({
                  'blockio': {
                    'return': [
                      {
                        'device': 'virtio0',
                        'inserted': {'io-status': 'failed'},
                      },
                    ],
                  },
                }),
        // probeSsh answers exit 255 → the refused verdict.
        '269_ssh_test_refused': (b) =>
            b.probeSshResult = () =>
                const ProcResult(255, '', 'Connection refused'),
        // sshConfig answers exit 1 → the 'ssh-config failed' snackbar.
        '270_ssh_config_failed': (b) => b.sshConfigResult = const ProcResult(
          1,
          '',
          'Host ubuntu-24.04 already exists',
        ),
        // reconnectDisks answers exit 1 → the 'Reconnect failed'
        // snackbar (the io-status seed paints the chip as in 267).
        '272_monitor_reconnect_fail': (b) {
          b.reconnectResult = const ProcResult(1, '', 'reopen failed');
          b.vmStatsByTarget['${_vmDir.path}/ubuntu-24.04.conf'] = const VmStats(
            {
              'blockio': {
                'return': [
                  {
                    'device': 'virtio0',
                    'inserted': {'io-status': 'failed'},
                  },
                ],
              },
            },
          );
        },
        // First of two upload pushes throws → inline 'Failed to
        // upload 1 file(s)'.
        '273_guest_upload_fail': (b) {
          b.guestXferThrow = 1;
          b.guestXferResult = {'ok': true, 'message': 'copied'};
        },
        // First of two console sends throws → 'Sent 1, failed: …'.
        '274_console_send_fail': (b) {
          b.guestXferThrow = 1;
          b.guestXferResult = {'ok': true, 'message': 'copied'};
        },
        // virt-ls output for the dialog rows + a failing first pull →
        // 'Saved 1, failed: 1'.
        '275_offline_pull_partial': (b) {
          b.offlinePartitionsResult = const ProcResult(0, '/dev/sda1', '');
          b.offlineListResult = const ProcResult(
            0,
            'drwxr-xr-x 2 root root 4096 Jan  5  2026 etc\n'
                '-rw-r--r-- 1 root root  220 Jan  5  2026 boot.log\n'
                '-rw-r--r-- 1 root root  512 Jan  5  2026 notes.txt\n',
            '',
          );
          b.offlinePullResults.addAll(const [
            ProcResult(1, '', 'virt-copy-out failed'),
            ProcResult(0, '', ''),
          ]);
        },
        // 422 — partitions resolve but virt-ls itself fails → the
        // dialog's inline error line replaces the listing.
        '422_offline_disk_error': (b) {
          b.offlinePartitionsResult = const ProcResult(0, '/dev/sda1', '');
          b.offlineListResult = const ProcResult(
            1,
            '',
            'virt-ls: inspection failed: cannot open image',
          );
        },
        // 424 — the Snapshots tab's `listSnapshots` throws → its
        // centred 'Error: …' load-failure state.
        '424_snapshots_load_error': (b) =>
            b.snapshotsError = Exception('snapshot metadata corrupt'),
        // 426 — the Diagnostics 'VFIO scan' button's backend call
        // throws → the section's 'Error' InfoTile.
        '426_diag_vfio_error': (b) =>
            b.vfioError = Exception('vfio-scan: IOMMU groups unreadable'),
        // 431 — seeded IOMMU groups so the section lists real
        // passthrough candidates after 'Scan passthrough devices'.
        '431_diag_vfio_devices': (b) => b.vfioDevices = const [
          {'id': '0000:01:00.0', 'pci': '01:00.0', 'kind': 'gpu'},
          {'id': '0000:01:00.1', 'pci': '01:00.1', 'kind': 'audio'},
          {'id': '0000:0e:00.0', 'pci': '0e:00.0', 'kind': 'usb'},
        ],
        // 432 — populated vms.json so the Inventory card lists its
        // 'vm — state — dir' rows.
        '432_diag_inventory': (b) => b.inventoryResult = const VmInventory({
          'debian-12': {
            'vm': 'debian-12',
            'state': 'paused',
            'dir': '/tmp/qg_capture_vms/debian-12',
          },
          'ubuntu-24.04': {
            'vm': 'ubuntu-24.04',
            'state': 'running',
            'dir': '/tmp/qg_capture_vms/ubuntu-24.04',
          },
          'windows-11': {
            'vm': 'windows-11',
            'state': 'stopped',
            'dir': '/tmp/qg_capture_vms/windows-11',
          },
        }),
        // 286 — same virt-ls rows as 275 but a clean pull queue →
        // 'Saved to {0}'.
        '286_offline_pull_ok': (b) {
          b.offlinePartitionsResult = const ProcResult(0, '/dev/sda1', '');
          b.offlineListResult = const ProcResult(
            0,
            'drwxr-xr-x 2 root root 4096 Jan  5  2026 etc\n'
                '-rw-r--r-- 1 root root  220 Jan  5  2026 boot.log\n'
                '-rw-r--r-- 1 root root  512 Jan  5  2026 notes.txt\n',
            '',
          );
        },
        // 283 — both console sends answer ok → 'Sent 2 file(s)'.
        '283_console_send_ok': (b) {
          b.guestXferResult = {'ok': true, 'message': 'copied'};
        },
        // 285 — the pull itself answers ok (the overwrite dialog
        // opens before the xfer, on the local existsSync check).
        '285_guest_overwrite_ask': (b) {
          b.guestXferResult = {'ok': true, 'message': 'copied'};
        },
        // 289 — slow first xfer so the pull progress row and its
        // Cancel button are on screen before the second file starts.
        '289_guest_pull_cancel': (b) {
          b.guestXferDelay = const Duration(milliseconds: 400);
          b.guestXferResult = {'ok': true, 'message': 'copied'};
        },
        // Unsupported contract → the compat dialog reports schema 9
        // against the build's supported 1.
        '295_backend_compat_bad': (b) => b.capabilities = {
          'schemaVersion': 9,
          'applicationVersion': '9.9.9',
          'capabilities': {'snapshots': true, 'safeDeletePlan': false},
        },
        // Backend answers but reports no contract schema → the third
        // branch of the compat dialog.
        '411_backend_compat_none': (b) => b.capabilities = {
          'applicationVersion': '4.9.9',
          'capabilities': {'snapshots': true},
        },
        '296_plugin_run': (b) =>
            b.plugins = const ['quickemu-plugin-screenoff'],
        // 553 — same seed, but the capture stops at the section card.
        '553_diag_plugins': (b) =>
            b.plugins = const ['quickemu-plugin-screenoff'],
        // 891/892 — same plugin row; 'Run' opens the args dialog and
        // the confirmed run lands in the process-output dialog.
        '891_diag_plugin_args': (b) =>
            b.plugins = const ['quickemu-plugin-screenoff'],
        '892_diag_plugin_output': (b) =>
            b.plugins = const ['quickemu-plugin-screenoff'],
        // 313 — conf keys outside the page's _fixedKeys set so the
        // 'Advanced (other keys)' section renders; runs before the
        // settings page's initState loadRaw reads the file.
        '313_settings_extra_keys': (b) =>
            File('${_vmDir.path}/ubuntu-24.04.conf').writeAsStringSync(
              'zzz_custom_opt="enabled"\nextra_tag="lab"\n',
              mode: FileMode.append,
            ),
        // 320 — the console tab's 'Guest addresses' card reads
        // guestIpInfo → a populated IPv4/IPv6 map paints the ready
        // branch with per-row copy affordances.
        '320_guest_addresses': (b) => b.guestIp = {
          'iface': 'enp1s0',
          'ipv4': ['192.168.122.35', '10.0.2.15'],
          'ipv6': ['fe80::5054:ff:fe12:3456'],
        },
        // 849 — es twin of 320: same ready answer so 'Direcciones del
        // invitado' paints the populated branch in Spanish.
        '849_es_vm_page_console': (b) => b.guestIp = {
          'iface': 'enp1s0',
          'ipv4': ['192.168.122.35', '10.0.2.15'],
          'ipv6': ['fe80::5054:ff:fe12:3456'],
        },
        // 854 — hc twin of 320/849: same ready guestIp answer.
        '854_hc_vm_page_console': (b) => b.guestIp = {
          'iface': 'enp1s0',
          'ipv4': ['192.168.122.35', '10.0.2.15'],
          'ipv6': ['fe80::5054:ff:fe12:3456'],
        },
        // 747 — same ready answer so the per-row Copy buttons render
        // before the tap produces the 'Address copied' snackbar.
        '747_guest_addr_copy_snack': (b) => b.guestIp = {
          'iface': 'enp1s0',
          'ipv4': ['192.168.122.35', '10.0.2.15'],
          'ipv6': ['fe80::5054:ff:fe12:3456'],
        },
        // 748-752 — REL-003 skew steering. applicationVersion feeds
        // backendVersion (min is 4.9.8 in the bundled manifest); the
        // inner 'capabilities' map feeds backendCapabilities — empty
        // → legacyBackend, any false → degradedBackendFeatures.
        '748_diag_skew_min_version': (b) => b.capabilities = {
          'schemaVersion': 1,
          'applicationVersion': '4.9.7',
          'capabilities': {'snapshots': true},
        },
        '749_diag_skew_legacy': (b) => b.capabilities = {
          'schemaVersion': 1,
          'applicationVersion': '4.9.9',
          'capabilities': const <String, dynamic>{},
        },
        '750_diag_skew_degraded': (b) => b.capabilities = {
          'schemaVersion': 1,
          'applicationVersion': '4.9.9',
          'capabilities': {'snapshots': true, 'safeDeletePlan': false},
        },
        '751_diag_skew_missing_tool': (b) => b.capabilities = {
          'schemaVersion': 1,
          'applicationVersion': '4.9.9',
          'capabilities': {'snapshots': true, 'safeDeletePlan': true},
        },
        '752_es_diag_skew_min_version': (b) => b.capabilities = {
          'schemaVersion': 1,
          'applicationVersion': '4.9.7',
          'capabilities': {'snapshots': true},
        },
        // 754 — NET-11 hazards: a host-driven NIC (class 0x02 +
        // inUseByHost) and an IOMMU group holding non-VFIO peers —
        // 431's gpu/audio/usb seeds carry neither flag.
        '754_diag_vfio_hazards': (b) => b.vfioDevices = const [
          {
            'id': '0000:03:00.0',
            'pci': '03:00.0',
            'class': '0x02',
            'name': 'Intel I225-V 2.5GbE',
            'driver': 'igb',
            'iommuGroup': 16,
            'inUseByHost': true,
          },
          {
            'id': '0000:04:00.0',
            'pci': '04:00.0',
            'class': '0x03',
            'name': 'NVIDIA GA102',
            'driver': 'nvidia',
            'iommuGroup': 17,
            'groupNonVfioPeer': true,
            'groupPeers': ['0000:04:00.1', '0000:04:00.2'],
          },
        ],
        // 755 — same plugin seed as 296/553; the Run path needs the
        // structured 'plugin' envelope or runVmAction reports the
        // fake's contract failure instead of plugin output.
        '755_plugin_run_output': (b) =>
            b.plugins = const ['quickemu-plugin-screenoff'],
        // 509 — same ready agent answer so the health card's
        // 'Guest agent' row reads ok alongside state/ports/disk.
        '509_health_all_ok': (b) => b.guestIp = {
          'iface': 'enp1s0',
          'ipv4': ['192.168.122.35'],
        },
        '908_vm_health_disk_unknown': (b) => b.guestIp = {
          'iface': 'enp1s0',
          'ipv4': ['192.168.122.35'],
        },
        // 321 — a QGA 'channel_missing' failure maps to the
        // agent-missing tile (install-and-enable hint, no retry).
        '321_guest_ip_agent_missing': (b) => b.guestIpError = const AppFailure(
          AppFailureKind.connection,
          'channel_missing',
          'qemu-guest-agent is not answering',
        ),
        // 370 — agent answers but reports no address yet → the
        // booting tile with the manual Refresh affordance.
        '370_guest_ip_booting': (b) => b.guestIp = const {'iface': 'enp1s0'},
        // 372 — the query itself fails → the ErrorRetryTile error
        // branch. StateError (an Error) so Riverpod's default retry
        // skips the provider and AsyncError settles in-frame.
        '372_guest_ip_error': (b) =>
            b.guestIpError = StateError('guest-address probe failed'),
        // 377 — archive rows render per backup entry with the
        // per-row Verify/Restore buttons.
        '377_backups_populated': (b) => b.backupItems = [
          {'file': 'debian-12-2026-03-04.tar.gz', 'size': '1.2 GB'},
          {'file': 'debian-12-incr-2026-03-09.tar.gz', 'size': '340 MB'},
        ],
        // 417 — same rows; Verify's throw lands as the inline
        // 'Error: …' line (non-Error keeps the dialog open either way).
        '417_backup_verify_error': (b) {
          b.backupItems = [
            {'file': 'debian-12-2026-03-04.tar.gz', 'size': '1.2 GB'},
          ];
          b.backupError = Exception('backup index checksum mismatch');
        },
        // 418-420 — each ops dialog's inline 'Error: …' branch.
        '418_trash_error': (b) =>
            b.trashError = Exception('trash index unreadable'),
        '419_hotplug_error': (b) =>
            b.hotplugError = Exception('device already bound to vfio'),
        '420_move_error': (b) =>
            b.moveError = Exception('destination pool is read-only'),
        // 322 — same failed-disk monitor seed as 272, but the
        // reconnect call succeeds → 'Failed disks reopened'.
        '322_monitor_reconnect_ok': (b) {
          b.reconnectResult = const ProcResult(0, '', '');
          b.vmStatsByTarget['${_vmDir.path}/ubuntu-24.04.conf'] = const VmStats(
            {
              'blockio': {
                'return': [
                  {
                    'device': 'virtio0',
                    'inserted': {'io-status': 'failed'},
                  },
                ],
              },
            },
          );
        },
        // 354 — 'Check architectures' pipes its quickget output into
        // the process-output dialog — a plausible --check-all-arch
        // table makes the surface read like the real one.
        '354_version_arch_check': (b) {
          b.lastActionResult = const ProcResult(
            0,
            'ubuntu 24.04\n'
                '  amd64  ✓ https://releases.ubuntu.com/24.04/…\n'
                '  arm64  ✓ https://cdimage.ubuntu.com/…\n'
                'ubuntu 25.04\n'
                '  amd64  ✓ https://releases.ubuntu.com/25.04/…\n'
                '  arm64  — (no arm64 image for this release)\n',
            '',
          );
        },
        // 361 — failing quickget output triggers the /dev/kvm
        // actionable hint inside the Command output dialog.
        '361_output_hint_kvm': (b) {
          b.lastActionResult = const ProcResult(
            1,
            'qemu-system-x86_64: -enable-kvm: ',
            'Could not access KVM kernel module: /dev/kvm: Permission denied\n'
                'failed to initialize KVM: Permission denied',
          );
        },
        // 363–367 — the other actionableErrorHint branches, one
        // seeded failure output each.
        '363_output_hint_disk_full': (b) {
          b.lastActionResult = const ProcResult(
            1,
            '',
            'qemu-img: /vms/disk.qcow2: error while writing sector: '
                'No space left on device',
          );
        },
        '364_output_hint_swtpm': (b) {
          b.lastActionResult = const ProcResult(
            1,
            '',
            'quickemu: swtpm not found in PATH — cannot start the '
                'TPM emulator for the Windows guest',
          );
        },
        '365_output_hint_port': (b) {
          b.lastActionResult = const ProcResult(
            1,
            '',
            'qemu-system-x86_64: -netdev user: Could not set up '
                'host forwarding rule: Address already in use',
          );
        },
        '366_output_hint_image': (b) {
          b.lastActionResult = const ProcResult(
            1,
            '',
            'qemu-system-x86_64: -drive file=disk.img: Could not '
                "open 'disk.img': No such file or directory",
          );
        },
        '367_output_hint_spice': (b) {
          b.lastActionResult = const ProcResult(
            1,
            '',
            'quickemu: spice viewer not found — spicy is not installed',
          );
        },
        // 325 — the boot-probe verdict file lives beside the VM
        // payload; VomProbeTile reads it on the overview's first
        // frame, so it must exist before pumpWidget (backendSetup
        // runs eagerly while _appOverrides builds).
        '325_boot_test_badge': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"os-booted","detail":"Reached the login prompt in 11 s","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        // 823-825 — one verdict per remaining VomProbeLevel: info
        // (guest-active → muted hourglass), warn (bios-only → orange
        // warning) and bad (guest-error → error-red error icon).
        '823_boot_test_info': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"guest-active","detail":"Agent responded but the OS had not finished booting","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        '824_boot_test_warn': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"bios-only","detail":"SeaBIOS splash only — no bootable media detected","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        '825_boot_test_bad': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"guest-error","detail":"Kernel panic: unable to mount root fs","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        // 833 — same warn verdict as 824 under the B/W palette.
        '833_hc_boot_test_warn': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"bios-only","detail":"SeaBIOS splash only — no bootable media detected","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        // 956-961 — the remaining vomProbeVerdictLabel arms: two info
        // (inconclusive + an unknown wire string that must not throw),
        // two more warn (no-media/not-downloaded share bios-only's
        // icon) and two more bad (qemu-error/shutdown share
        // guest-error's). The subtitle label is the per-branch diff.
        '956_boot_test_inconclusive': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"inconclusive","detail":"Display output seen but no OS banner or login prompt","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        '957_boot_test_qemu_error': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"qemu-error","detail":"QEMU exited before reaching firmware","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        '958_boot_test_shutdown': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"shutdown","detail":"Guest powered off seconds after POST","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        '959_boot_test_no_media': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"no-media","detail":"No bootable disk or ISO attached","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        '960_boot_test_not_downloaded': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"not-downloaded","detail":"Disk image is missing from the working directory","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        '961_boot_test_unrecognized': (b) =>
            File('${_vmDir.path}/ubuntu-24.04/.vom-probe.json')
                .writeAsStringSync(
                  '{"slug":"ubuntu-24.04","verdict":"quantum-leap","detail":"Producer emitted an unknown verdict","boot_script":"qemu","tested_at":"2026-11-02T18:30:00Z","qemu_version":"10.1.0"}',
                ),
        // 326 — guestIpInfo → the SSH dialog's 'Guest address' radios
        // and 'Guest SSH port' field.
        '326_ssh_guest_addr': (b) => b.guestIp = {
          'iface': 'enp1s0',
          'ipv4': ['192.168.122.35', '10.0.2.15'],
        },
        // 327 — a running backend op → progress bar + 'Cancel
        // operation' chip on the Operations tab.
        '327_op_running_cancel': (b) => b
          ..operationStates['op-export-1'] = {
            'type': 'export',
            'state': 'running',
            'progress': 42,
          },
        // 83 — the populated Operations tab: one op per state icon
        // (running autorenew / completed check / failed error /
        // cancelled stop) plus the Events section above them.
        '83_vm_page_ops_entries': (b) => b
          ..operationStates.addAll({
            'op-export-9f2a': {
              'type': 'export',
              'state': 'running',
              'progress': 62,
            },
            'op-clone-41': {'type': 'clone', 'state': 'completed'},
            'op-snap-77': {'type': 'snapshot', 'state': 'failed'},
            'op-usb-3': {'type': 'usb-attach', 'state': 'cancelled'},
          })
          ..eventRecords = [
            {'seq': 1, 'type': 'op.started', 'op': 'export'},
            {'seq': 2, 'type': 'op.progress', 'pct': 62},
            {'seq': 3, 'type': 'vm.screenshot.taken'},
          ],
        // 707 — same op-registry + event seeds as 83, at 200% type.
        '707_text200_operations_tab': (b) => b
          ..operationStates.addAll({
            'op-export-9f2a': {
              'type': 'export',
              'state': 'running',
              'progress': 62,
            },
            'op-clone-41': {'type': 'clone', 'state': 'completed'},
            'op-snap-77': {'type': 'snapshot', 'state': 'failed'},
            'op-usb-3': {'type': 'usb-attach', 'state': 'cancelled'},
          })
          ..eventRecords = [
            {'seq': 1, 'type': 'op.started', 'op': 'export'},
            {'seq': 2, 'type': 'op.progress', 'pct': 62},
            {'seq': 3, 'type': 'vm.screenshot.taken'},
          ],
        // 850 — es twin of 83/707: same op-registry + journal seeds.
        '850_es_vm_page_operations': (b) => b
          ..operationStates.addAll({
            'op-export-9f2a': {
              'type': 'export',
              'state': 'running',
              'progress': 62,
            },
            'op-clone-41': {'type': 'clone', 'state': 'completed'},
            'op-snap-77': {'type': 'snapshot', 'state': 'failed'},
            'op-usb-3': {'type': 'usb-attach', 'state': 'cancelled'},
          })
          ..eventRecords = [
            {'seq': 1, 'type': 'op.started', 'op': 'export'},
            {'seq': 2, 'type': 'op.progress', 'pct': 62},
            {'seq': 3, 'type': 'vm.screenshot.taken'},
          ],
        // 853 — hc twin of 83/707/850: same op-registry + journal
        // seeds; the state glyphs lose their colour under B/W.
        '853_hc_vm_page_operations': (b) => b
          ..operationStates.addAll({
            'op-export-9f2a': {
              'type': 'export',
              'state': 'running',
              'progress': 62,
            },
            'op-clone-41': {'type': 'clone', 'state': 'completed'},
            'op-snap-77': {'type': 'snapshot', 'state': 'failed'},
            'op-usb-3': {'type': 'usb-attach', 'state': 'cancelled'},
          })
          ..eventRecords = [
            {'seq': 1, 'type': 'op.started', 'op': 'export'},
            {'seq': 2, 'type': 'op.progress', 'pct': 62},
            {'seq': 3, 'type': 'vm.screenshot.taken'},
          ],
        // 384 — allowedOps reports monitor-cmd → the Monitor console
        // renders above the ops list; lastActionResult is the HMP reply.
        '384_monitor_console': (b) => b
          ..states = {
            'ubuntu-24.04': {
              'state': 'running',
              'allowedOps': ['monitor-cmd'],
            },
          }
          ..lastActionResult = const ProcResult(
            0,
            'VM status: running\nballoon: actual=4096',
            '',
          ),
        // 876 — allowedOps advertises only 'status': the VmPage action
        // bar's lifecycle buttons all gate on _allowed() → disabled.
        '876_vm_page_restricted_ops': (b) => b.states = {
          'ubuntu-24.04': {
            'state': 'running',
            'allowedOps': ['status'],
          },
        },
        // 880 — stop/screenshot/send-keys allowed, pause/reset not:
        // the action bar renders enabled and disabled buttons side
        // by side (876's bar is uniformly grey).
        '880_vm_page_partial_ops': (b) => b.states = {
          'ubuntu-24.04': {
            'state': 'running',
            'allowedOps': ['status', 'stop', 'screenshot', 'send-keys'],
          },
        },
        // 472 — an existing archive beside the conf makes 'Export /
        // full backup' ask before overwriting.
        '472_export_overwrite': (b) =>
            File('${_vmDir.path}/ubuntu-24.04.tar.gz')
                .writeAsBytesSync(List.filled(256, 0)),
        // 474 — the screendump fallback reads
        // <tmp>/quickgui-console-<vm>.ppm; a checkerboard P6 gives the
        // InteractiveViewer a real decoded frame. lastActionResult is
        // the monitor-cmd reply (_grab only checks exitCode).
        '474_console_screendump': (b) {
          // Standard P6 header with maxval — decodePpm consumes it.
          final ppm = BytesBuilder()..add('P6\n320 200\n255\n'.codeUnits);
          for (var y = 0; y < 200; y++) {
            for (var x = 0; x < 320; x++) {
              final on = (x ~/ 40 + y ~/ 40).isEven;
              ppm.add([
                if (on) 190 else 30,
                if (on) 70 else 110,
                if (on) 60 else 200,
              ]);
            }
          }
          File(
            p.join(
              Directory.systemTemp.path,
              'quickgui-console-ubuntu-24.04.ppm',
            ),
          ).writeAsBytesSync(ppm.takeBytes());
          b.lastActionResult = const ProcResult(0, '', '');
        },
        // 477 — _VmScreenshot picks the newest <vm>-*.ppm inside the
        // machine dir; a 640x400 "desktop" P6 (panel, wallpaper,
        // window, taskbar) gives the details-pane thumbnail real
        // content instead of the empty SizedBox.shrink.
        '477_details_screenshot': (b) {
          // Standard P6 header — maxval included, like QEMU screendump.
          final ppm = BytesBuilder()..add('P6\n640 400\n255\n'.codeUnits);
          for (var y = 0; y < 400; y++) {
            for (var x = 0; x < 640; x++) {
              var r = 60 + x ~/ 16;
              var g = 120 + y ~/ 8;
              var bl = 200 - x ~/ 20;
              if (x >= 170 && x < 470 && y >= 70 && y < 330) {
                // Window body + darker title bar.
                r = 232;
                g = 232;
                bl = 238;
                if (y < 96) {
                  r = 58;
                  g = 96;
                  bl = 158;
                }
              }
              if (y < 40 || y >= 360) {
                // Top panel + bottom taskbar.
                r = y < 40 ? 44 : 66;
                g = y < 40 ? 44 : 66;
                bl = y < 40 ? 58 : 74;
              }
              ppm.add([r, g, bl]);
            }
          }
          File(
            p.join(_vmDir.path, 'debian-12', 'debian-12-20261103-091500.ppm'),
          ).writeAsBytesSync(ppm.takeBytes());
        },
        // 394 — stats for the running library entry → fleetStatsProvider
        // reports one tick → the 'Host activity' card renders. The key
        // is the library confPath (/vms/…), not the fixture dir.
        '394_dashboard_fleet_activity': (b) =>
            b.vmStatsByTarget['/vms/ubuntu-24.04.conf'] = const VmStats({
              'cpus': {
                'return': [<String, Object?>{}, <String, Object?>{}],
              },
              'memory': {
                'return': {'actual': 3800000000},
              },
              'block': {
                'return': [
                  {
                    'stats': {'rd_bytes': 120000000, 'wr_bytes': 64000000},
                  },
                ],
              },
              'net': {
                'return': [
                  {
                    'provider': 'netdev',
                    'stats': {'rx-bytes': 2100000, 'tx-bytes': 840000},
                  },
                ],
              },
            }),
        // 895 — fleet stats for BOTH running machines → the totals
        // row aggregates them and 'Live across 2' renders.
        '895_dashboard_fleet_multi': (b) {
          b.vmStatsByTarget['/vms/debian-12.conf'] = const VmStats({
            'cpus': {
              'return': [<String, Object?>{}],
            },
            'memory': {
              'return': {'actual': 1900000000},
            },
            'block': {
              'return': [
                {
                  'stats': {'rd_bytes': 80000000, 'wr_bytes': 21000000},
                },
              ],
            },
            'net': {
              'return': [
                {
                  'provider': 'netdev',
                  'stats': {'rx-bytes': 1500000, 'tx-bytes': 620000},
                },
              ],
            },
          });
          b.vmStatsByTarget['/vms/ubuntu-24.04.conf'] = const VmStats({
            'cpus': {
              'return': [<String, Object?>{}, <String, Object?>{}],
            },
            'memory': {
              'return': {'actual': 3800000000},
            },
            'block': {
              'return': [
                {
                  'stats': {'rd_bytes': 120000000, 'wr_bytes': 64000000},
                },
              ],
            },
            'net': {
              'return': [
                {
                  'provider': 'netdev',
                  'stats': {'rx-bytes': 2100000, 'tx-bytes': 840000},
                },
              ],
            },
          });
        },
        // 395 — checkAvailability false → the unavailable subtitle.
        '395_dashboard_backend_missing': (b) => b.available = false,
        // 396 — checkAvailability throws (an Error, so no auto-retry) →
        // 'Could not check Quickemu'.
        '396_dashboard_check_error': (b) =>
            b.checkError = StateError('quickemu spawn failed'),
        // 397 — persisted scrollback; the dialog loads it on open even
        // with no socket bound ('Offline — showing saved history').
        '397_serial_offline_history': (b) =>
            File('${_vmDir.path}/debian-12/serial.log').writeAsStringSync(
              '[    0.000000] Linux version 6.8.0-41-generic\n'
              '[    0.021003] Command line: BOOT_IMAGE=/vmlinuz\n'
              'debian-12 login: ',
            ),
        // 454 — richer scrollback so 'login' only matches the login
        // lines while other lines stay in the file.
        '454_serial_search': (b) => File('${_vmDir.path}/debian-12/serial.log')
            .writeAsStringSync(
              '[    0.000000] Linux version 6.8.0-41-generic\n'
              '[    0.021003] Command line: BOOT_IMAGE=/vmlinuz\n'
              '[    1.100000] login: sda detected\n'
              'debian-12 login: root\n'
              '[    9.900000] sshd: login attempts ok\n',
            ),
        // 864 — S-11 flipbook: `<vm>.ppm` in .thumbnails/ seeds the
        // row's 'Last known console frame' — vmThumbnailProvider
        // yields it on first paint so AnimatedFrames replaces the OS
        // icon. Written before pumpWidget like the .vom-probe seeds.
        '864_manager_thumbnails': (b) {
          _writeCapturePpm('ubuntu-24.04', 30, 60, 140);
          _writeCapturePpm('debian-12', 130, 45, 45);
          _writeCapturePpm('windows-11', 45, 125, 55);
        },
        // 875 — 'Reset thumbnail' needs a .custom.* override to delete.
        // debian-12 gets ONLY the custom image (no .ppm) so after the
        // reset its row falls back to the OS icon while the sibling
        // rows keep their flipbook frames — distinct from 864.
        '875_vm_menu_reset_thumbnail': (b) {
          _writeCapturePpm('ubuntu-24.04', 30, 60, 140);
          _writeCapturePpm('windows-11', 45, 125, 55);
          File(p.join(_vmDir.path, '.thumbnails', 'debian-12.custom.png'))
            ..createSync(recursive: true)
            ..writeAsBytesSync(
              File('assets/resources/quickgui_256.png').readAsBytesSync(),
            );
        },
        // 865/866 — minimal backend: every _cap()-gated verb reports
        // false so the context menu collapses to the always-on core.
        // 867 keeps the interactive verbs and drops only the
        // storage/media cluster (snapshots/clone/diskOps/hotplug/
        // exportImport/tomlConfig).
        '865_vm_menu_reduced_caps': (b) => b.capabilities = {
          'schemaVersion': 1,
          'applicationVersion': '4.9.9',
          'capabilities': _minimalMenuCaps,
        },
        '866_vm_menu_running_reduced_caps': (b) => b.capabilities = {
          'schemaVersion': 1,
          'applicationVersion': '4.9.9',
          'capabilities': _minimalMenuCaps,
        },
        '867_vm_menu_partial_caps': (b) => b.capabilities = {
          'schemaVersion': 1,
          'applicationVersion': '4.9.9',
          'capabilities': const {
            'snapshots': false,
            'clone': false,
            'diskOps': false,
            'hotplug': false,
            'exportImport': false,
            'tomlConfig': false,
          },
        },
      };

  /// Per-capture synchronous file seeds applied BEFORE the widget
  /// tree builds — conf readers (VmSettingsPage._load) stat the disk
  /// a microtask after initState, earlier than any lazy provider
  /// factory (backendSetup) can run.
  final interactionEarlySetup = <String, void Function()>{
    // 628/629 — the confs must exist before the first frame's library
    // scan, so the 12 extra VMs land in earlySetup, not the interact.
    '628_manager_many_vms': seedManyVms,
    '629_manager_many_grid': seedManyVms,
    '630_manager_many_cards': seedManyVms,
    '631_manager_many_bottom': seedManyVms,
    '632_dashboard_many_vms': seedManyVms,
    '633_manager_many_search': seedManyVms,
    // 1013-1015 — _VmLastUsed's relative-day arms run against the
    // pinned clock (2026-11-24): the disk mtime inside the VM dir is
    // the newest entity, so pinning it selects yesterday/'N days ago'/
    // absolute-date deterministically ('today' is already the
    // auto-selected baseline in every Manager golden).
    '1013_last_used_yesterday': () =>
        File('${_vmDir.path}/debian-12/disk.qcow2')
            .setLastModifiedSync(DateTime(2026, 11, 23, 9)),
    '1014_last_used_days': () =>
        File('${_vmDir.path}/debian-12/disk.qcow2')
            .setLastModifiedSync(DateTime(2026, 11, 19, 9)),
    '1015_last_used_date': () =>
        File('${_vmDir.path}/debian-12/disk.qcow2')
            .setLastModifiedSync(DateTime(2026, 10, 20, 9)),
    // 675 — the over-long conf must exist before the first scan.
    '675_manager_long_name': seedLongNameVm,
    // 879 — dense Overview: every _keys row plus catalog_tags chips.
    // 813 — fullscreen="true" flips the Advanced-menu label to
    // 'Start fullscreen: on' (the toggled state 77 can't show).
    '813_vm_fullscreen_toggle': () =>
        File('${_vmDir.path}/ubuntu-24.04.conf')
            .writeAsStringSync('fullscreen="true"\n', mode: FileMode.append),
    '879_vm_page_overview_rich': () => File('${_vmDir.path}/ubuntu-24.04.conf')
        .writeAsStringSync(
          'guest_os="linux"\n'
          'disk_img="ubuntu-24.04/disk.qcow2"\n'
          'ram="8G"\n'
          'cpu_cores="4"\n'
          'disk_size="64G"\n'
          'boot="efi"\n'
          'network="user"\n'
          'bridge="br0"\n'
          'vlan="100"\n'
          'macaddr="52:54:00:12:34:56"\n'
          'secureboot="on"\n'
          'tpm="swtpm"\n'
          'display="spice"\n'
          'viewer="yes"\n'
          'sound_card="intel-hda"\n'
          'sound_duplex="full"\n'
          'public_dir="/srv/share"\n'
          'usb_devices="host:046d:c52b"\n'
          'port_forwards=("2222:22" "8080:80" "3389:3389")\n'
          'iso="debian-12.iso"\n'
          'img=""\n'
          'fixed_iso=""\n'
          'floppy=""\n'
          'disk="ide-hd"\n'
          'catalog_tags="desktop,ubuntu,workstation"\n',
        ),
    // 883 — conf keys outside VmSettingsPage._fixedKeys land in
    // _extraKeys → the 'Advanced (other keys)' section has rows.
    '883_vm_settings_advanced_extras': () =>
        File('${_vmDir.path}/ubuntu-24.04.conf').writeAsStringSync(
          'guest_os="linux"\n'
          'disk_img="ubuntu-24.04/disk.qcow2"\n'
          'ram="8G"\n'
          'cpu_cores="4"\n'
          'disk_size="64G"\n'
          'boot="efi"\n'
          'network="user"\n'
          'display="spice"\n'
          'machine_type="q35"\n'
          'cpu_model="host-passthrough"\n'
          'owner_notes="lab build 7"\n',
        ),
    // 479-481 — the settings form's _load reads the conf once at
    // initState; the network= variants must be on disk before the
    // first frame.
    for (final (id, net, extra) in [
      ('479_network_internal', 'internal:lab', ''),
      ('480_network_qenet', 'qenet:lan1', ''),
      ('481_network_bridge', 'br0', ''),
      ('482_network_members', 'internal:lab', ''),
      ('483_port_forwards', '', 'port_forwards=("2222:22" "8080:80")\n'),
      (
        '484_extra_nics',
        '',
        'extra_nics=("user" "bridge:br0")\n'
            'extra_macs=("52:54:00:aa:bb:cc" "")\n',
      ),
      ('485_extra_disks', '', 'extra_disks=("backup.qcow2" "raw.img:raw")\n'),
      ('486_mac_custom', '', 'macaddr="52:54:00:12:34:56"\n'),
      ('488_usb_rows', '', 'usb_devices=("046d:c52b" "0781:5567")\n'),
      ('489_viewer_dropdown', '', 'viewer="remote-viewer"\n'),
      (
        '490_settings_boot',
        '',
        'secureboot="on"\ntpm="on"\nignore_tsc_warning="on"\n',
      ),
      ('491_settings_console', '', 'monitor="socket"\nserial="telnet"\n'),
      (
        '492_settings_devices',
        '',
        'keyboard="virtio"\nkeyboard_layout="es"\n'
            'mouse="tablet"\nusb_controller="xhci"\n',
      ),
      (
        '493_settings_display',
        '',
        'display="spice+vnc"\nwidth="1920"\nheight="1080"\n'
            'fullscreen="on"\ngl="on"\nsound_card="ac97"\n'
            'sound_duplex="hda-micro"\n',
      ),
      (
        '494_settings_storage_opts',
        '',
        'preallocation="falloc"\ndisk_compress="zstd"\n'
            'disk_encrypt="luks"\n',
      ),
      ('495_settings_controller', '', 'storage="nvme"\n'),
      // 568 — General section with all three pickers populated.
      ('568_settings_general', '', 'iso="/isos/debian-12.iso"\n'),
      // 573 — tuning section shows the raw extra_args line.
      ('573_settings_tuning', '', 'extra_args="-machine accel=kvm"\n'),
      // 636 — VmPage Disks tab reads iso/fixed_iso/img/floppy as
      // InfoTiles; the default conf carries none of them.
      (
        '636_disks_tab_media',
        '',
        'iso="/isos/ubuntu-24.04.iso"\n'
            'fixed_iso="/isos/ovmf-vars.fd"\n'
            'img="ubuntu-24.04/install.img"\n'
            'floppy="/isos/boot.img"\n',
      ),
      // 704 — text200 twin of 636: same media conf, Disks tab at 200%.
      (
        '704_text200_disks_tab',
        '',
        'iso="/isos/ubuntu-24.04.iso"\n'
            'fixed_iso="/isos/ovmf-vars.fd"\n'
            'img="ubuntu-24.04/install.img"\n'
            'floppy="/isos/boot.img"\n',
      ),
      // 637 — kitchen-sink conf: every VmSettingsPage section inside
      // the Hardware tab renders populated fields at tab width.
      (
        '637_hw_tab_rich',
        'internal:lab',
        'iso="/isos/ubuntu-24.04.iso"\n'
            'img="ubuntu-24.04/install.img"\n'
            'extra_nics=("user" "bridge:br0")\n'
            'port_forwards=("2222:22" "8080:80")\n'
            'macaddr="52:54:00:12:34:56"\n'
            'keyboard="virtio"\n'
            'keyboard_layout="es"\n'
            'mouse="tablet"\n'
            'usb_controller="xhci"\n'
            'usb_devices=("046d:c52b" "0781:5567")\n'
            'display="spice+vnc"\n'
            'width="1920"\n'
            'height="1080"\n'
            'fullscreen="on"\n'
            'gl="on"\n'
            'sound_card="ac97"\n'
            'sound_duplex="hda-micro"\n'
            'secureboot="on"\n'
            'tpm="on"\n'
            'ignore_tsc_warning="on"\n'
            'monitor="socket"\n'
            'serial="telnet"\n'
            'viewer="remote-viewer"\n'
            'preallocation="falloc"\n'
            'disk_compress="zstd"\n'
            'disk_encrypt="luks"\n'
            'storage="nvme"\n'
            'extra_disks=("backup.qcow2" "raw.img:raw")\n'
            'extra_args="-machine accel=kvm"\n',
      ),
      // 638 — Network tab (VmSettingsPage section=Network embedded):
      // internal net + extra NICs + forwards + custom MAC.
      (
        '638_network_tab_rich',
        'internal:lab',
        'extra_nics=("user" "bridge:br0")\n'
            'port_forwards=("2222:22" "8080:80")\n'
            'macaddr="52:54:00:12:34:56"\n',
      ),
      // 639 — Overview tab dumps every populated _keys entry as a
      // label/value row plus the 'Catalog tags' chip row — the default
      // tab has only ever been captured on the sparse fixture conf.
      (
        '639_overview_rich',
        'internal:lab',
        'bridge="br0"\n'
            'vlan="100"\n'
            'macaddr="52:54:00:12:34:56"\n'
            'secureboot="on"\n'
            'tpm="on"\n'
            'display="spice+vnc"\n'
            'viewer="remote-viewer"\n'
            'sound_card="ac97"\n'
            'sound_duplex="hda-micro"\n'
            'public_dir="/srv/share"\n'
            'usb_devices=("046d:c52b")\n'
            'port_forwards=("2222:22")\n'
            'iso="/isos/ubuntu-24.04.iso"\n'
            'img="ubuntu-24.04/install.img"\n'
            'fixed_iso="/isos/ovmf-vars.fd"\n'
            'floppy="/isos/boot.img"\n'
            'disk="sata"\n'
            'catalog_tags="desktop,ubuntu,workstation"\n',
      ),
      // 702/703 — text200 twins of 637/638: identical populated confs,
      // 200% type on the biggest embedded settings forms.
      (
        '702_text200_hw_tab',
        'internal:lab',
        'iso="/isos/ubuntu-24.04.iso"\n'
            'img="ubuntu-24.04/install.img"\n'
            'extra_nics=("user" "bridge:br0")\n'
            'port_forwards=("2222:22" "8080:80")\n'
            'macaddr="52:54:00:12:34:56"\n'
            'keyboard="virtio"\n'
            'keyboard_layout="es"\n'
            'mouse="tablet"\n'
            'usb_controller="xhci"\n'
            'usb_devices=("046d:c52b" "0781:5567")\n'
            'display="spice+vnc"\n'
            'width="1920"\n'
            'height="1080"\n'
            'fullscreen="on"\n'
            'gl="on"\n'
            'sound_card="ac97"\n'
            'sound_duplex="hda-micro"\n'
            'secureboot="on"\n'
            'tpm="on"\n'
            'ignore_tsc_warning="on"\n'
            'monitor="socket"\n'
            'serial="telnet"\n'
            'viewer="remote-viewer"\n'
            'preallocation="falloc"\n'
            'disk_compress="zstd"\n'
            'disk_encrypt="luks"\n'
            'storage="nvme"\n'
            'extra_disks=("backup.qcow2" "raw.img:raw")\n'
            'extra_args="-machine accel=kvm"\n',
      ),
      (
        '703_text200_network_tab',
        'internal:lab',
        'extra_nics=("user" "bridge:br0")\n'
            'port_forwards=("2222:22" "8080:80")\n'
            'macaddr="52:54:00:12:34:56"\n',
      ),
      // 650/651 — catalog_tags on ubuntu-24.04 surface as read-only
      // FilterChips (sell avatar) beside the user-tag chips (coloured
      // dot, UX-003); the tag filter itself is what these captures
      // exercise, so the conf must carry the tags before frame one.
      ('650_manager_tag_filter', '', 'catalog_tags="desktop,server,prod"\n'),
      (
        '651_manager_tag_filter_user',
        '',
        'catalog_tags="desktop,server,prod"\n',
      ),
      // 989/990 — same tag-chip seeds as 650/651 so both tooltip arms
      // (user vs catalogue) have a chip to long-press.
      (
        '989_manager_tooltip_tag_user',
        '',
        'catalog_tags="desktop,server,prod"\n',
      ),
      (
        '990_manager_tooltip_tag_catalog',
        '',
        'catalog_tags="desktop,server,prod"\n',
      ),
      // 667-669 — shell-routed ?section= captures against
      // ubuntu-24.04: seed the keys each section renders so the
      // forms arrive populated, not just scaffolded.
      (
        '667_shell_vm_settings_general_resources',
        '',
        'iso="/isos/ubuntu-24.04.iso"\n'
            'img="ubuntu-24.04/install.img"\n'
            'cpu_pinning="0-3"\n'
            'preallocation="falloc"\n'
            'disk_compress="zstd"\n'
            'disk_encrypt="luks"\n',
      ),
      (
        '668_shell_vm_settings_display',
        '',
        'display="spice+vnc"\n'
            'viewer="remote-viewer"\n'
            'sound_card="ac97"\n'
            'sound_duplex="hda-micro"\n'
            'width="1920"\n'
            'height="1080"\n'
            'fullscreen="on"\n'
            'gl="on"\n',
      ),
      (
        '669_shell_vm_settings_console_tuning',
        '',
        'monitor="socket"\n'
            'serial="telnet"\n'
            'extra_args="-machine accel=kvm"\n',
      ),
      // 949-955 — the remaining single-section ?section= ids, each
      // seeded with the keys its section renders.
      (
        '949_shell_vm_settings_general',
        '',
        'iso="/isos/ubuntu-24.04.iso"\n'
            'img="ubuntu-24.04/install.img"\n',
      ),
      (
        '950_shell_vm_settings_resources',
        '',
        'cpu_pinning="0-3"\n'
            'preallocation="falloc"\n'
            'disk_compress="zstd"\n'
            'disk_encrypt="luks"\n',
      ),
      (
        '951_shell_vm_settings_boot',
        '',
        'secureboot="on"\n'
            'tpm="on"\n'
            'ignore_tsc_warning="on"\n',
      ),
      (
        '952_shell_vm_settings_devices',
        '',
        'usb_devices=("046d:c52b" "0781:5567")\n'
            'usb_controller="xhci"\n'
            'keyboard="virtio"\n'
            'keyboard_layout="es"\n'
            'mouse="tablet"\n'
            'gpu_passthrough="0000:01:00.0"\n',
      ),
      (
        '953_shell_vm_settings_sharing',
        '',
        'public_dir="/srv/share"\n'
            'fixed_iso="/isos/fixed.iso"\n'
            'floppy="/isos/boot.img"\n'
            'extra_disks=("backup.qcow2" "raw.img:raw")\n'
            'storage="nvme"\n',
      ),
      (
        '954_shell_vm_settings_console',
        '',
        'monitor="socket"\n'
            'serial="telnet"\n',
      ),
      ('955_shell_vm_settings_tuning', '', 'extra_args="-machine accel=kvm"\n'),
    ])
      id: () => File('${_vmDir.path}/ubuntu-24.04.conf').writeAsStringSync(
        // $extra leads: _current() returns the FIRST key= match, so a
        // seeded override (e.g. display= for 493) must precede the
        // fixture's own display=/network= lines.
        '$extra'
        'guest_os="linux"\n'
        'disk_img="ubuntu-24.04/disk.qcow2"\n'
        'ram="4G"\n'
        'cpu_cores="2"\n'
        'disk_size="32G"\n'
        'boot="efi"\n'
        'display="spice"\n'
        'network="$net"\n',
      ),
    // 723/724 — 'Verify image' reads the conf's iso= key and the
    // fixture conf carries none; menuItem targets the alphabetically
    // first row (debian-12), so the key lands on that conf — the
    // tuple loop above only writes ubuntu-24.04.conf.
    // 723-727 — 'Verify image' reads the conf's iso= key; the helper
    // appends it to debian-12.conf (menuItem's first row).
    '723_verify_image': seedDebianVerifyIso,
    '724_verify_image_failed': seedDebianVerifyIso,
    '725_es_verify_failed': seedDebianVerifyIso,
    '726_hc_verify_failed': seedDebianVerifyIso,
    '727_text200_verify_failed': seedDebianVerifyIso,
    // 487 — 'Shared folder' dialog on debian-12 (the Manager default
    // selection): share_dirs/share_tags pair rows plus share_in_dirs
    // inbox rows. The share targets must exist on disk for the row
    // validators, so they live inside the fixture dir.
    '487_shared_dirs_rows': () {
      for (final d in ['share_a', 'share_b', 'inbox_a', 'inbox_b']) {
        Directory('${_vmDir.path}/$d').createSync(recursive: true);
      }
      File('${_vmDir.path}/debian-12.conf').writeAsStringSync(
        'guest_os="linux"\n'
        'disk_img="debian-12/disk.qcow2"\n'
        'ram="2G"\n'
        'cpu_cores="2"\n'
        'disk_size="32G"\n'
        'boot="efi"\n'
        'display="spice"\n'
        'share_dirs="${_vmDir.path}/share_a ${_vmDir.path}/share_b"\n'
        'share_tags="alpha beta"\n'
        'share_in_dirs="${_vmDir.path}/inbox_a ${_vmDir.path}/inbox_b"\n',
      );
    },
    // 922 — share_dirs row with an existing dir but NO mount tag →
    // SharedDirsEditor.validate's 'Every shared directory needs a
    // mount tag' error line on dialog open.
    '922_share_dirs_tag_missing': () {
      File('${_vmDir.path}/debian-12.conf').writeAsStringSync(
        'guest_os="linux"\n'
        'disk_img="debian-12/disk.qcow2"\n'
        'ram="2G"\n'
        'cpu_cores="2"\n'
        'disk_size="32G"\n'
        'boot="efi"\n'
        'display="spice"\n'
        'share_dirs="/tmp"\n'
        'share_tags=""\n',
      );
    },
    // 923 — share_dirs row whose dir does not exist → 'The directory
    // does not exist: …' (validate runs Directory.existsSync live).
    '923_share_dirs_not_exist': () {
      File('${_vmDir.path}/debian-12.conf').writeAsStringSync(
        'guest_os="linux"\n'
        'disk_img="debian-12/disk.qcow2"\n'
        'ram="2G"\n'
        'cpu_cores="2"\n'
        'disk_size="32G"\n'
        'boot="efi"\n'
        'display="spice"\n'
        'share_dirs="/nonexistent-qg-xyz"\n'
        'share_tags="tag1"\n',
      );
    },
    // 924 — share_in_dirs path containing a space → DirListEditor's
    // 'Directory paths cannot contain spaces' error line.
    '924_share_in_dirs_spaces': () {
      File('${_vmDir.path}/debian-12.conf').writeAsStringSync(
        'guest_os="linux"\n'
        'disk_img="debian-12/disk.qcow2"\n'
        'ram="2G"\n'
        'cpu_cores="2"\n'
        'disk_size="32G"\n'
        'boot="efi"\n'
        'display="spice"\n'
        'share_in_dirs="/tmp/dir with space"\n',
      );
    },
    // 926/927 — DirListEditor statSync branches: nonexistent path →
    // 'does not exist'; /proc exists but lacks owner-write → 'not
    // writable' (mode & 0o200 == 0 on a 0o555 procfs dir).
    '926_share_in_dirs_not_exist': () {
      File('${_vmDir.path}/debian-12.conf').writeAsStringSync(
        'guest_os="linux"\n'
        'disk_img="debian-12/disk.qcow2"\n'
        'ram="2G"\n'
        'cpu_cores="2"\n'
        'disk_size="32G"\n'
        'boot="efi"\n'
        'display="spice"\n'
        'share_in_dirs="/nonexistent-qg-xyz"\n',
      );
    },
    '927_share_in_dirs_not_writable': () {
      File('${_vmDir.path}/debian-12.conf').writeAsStringSync(
        'guest_os="linux"\n'
        'disk_img="debian-12/disk.qcow2"\n'
        'ram="2G"\n'
        'cpu_cores="2"\n'
        'disk_size="32G"\n'
        'boot="efi"\n'
        'display="spice"\n'
        'share_in_dirs="/proc"\n',
      );
    },
    // 931 — invalid values on dropdown-backed keys: the editor keeps
    // the raw conf value as an extra menu item, and Save flags all
    // three (two share the 'local, remote or host/IP' message).
    '931_vm_settings_save_dropdown_invalid': () {
      File('${_vmDir.path}/ubuntu-24.04.conf').writeAsStringSync(
        'guest_os="linux"\n'
        'disk_img="ubuntu-24.04/disk.qcow2"\n'
        'ram="4G"\n'
        'cpu_cores="2"\n'
        'disk_size="32G"\n'
        'boot="efi"\n'
        'display="spice"\n'
        'access="bad host!"\n'
        'ssh_access="bad host!"\n'
        'storage="raid"\n',
      );
    },
    // 948 — over-80%-of-host allocation: 13G > 16G*0.8 and 8 cores >
    // 8*0.8 → the Resources header flips to the error variant.
    '948_vm_settings_resources_over': () {
      File('${_vmDir.path}/ubuntu-24.04.conf').writeAsStringSync(
        'guest_os="linux"\n'
        'disk_img="ubuntu-24.04/disk.qcow2"\n'
        'ram="13G"\n'
        'cpu_cores="8"\n'
        'disk_size="32G"\n'
        'boot="efi"\n'
        'display="spice"\n',
      );
    },
  };

  /// Per-capture dead pid files — a recorded pid the host probe reports
  /// not-alive drops the row to 'stale' (only when the registry omits
  /// the VM, see 220's backend setup).
  final interactionDeadPids = <String, List<String>>{
    '220_vm_states': ['windows-11'],
    // 378 — dead pid file on debian-12 → 'stale' under Warnings.
    '378_manager_stale_filter': ['debian-12'],
    // 616 — same dead-pid seed, but reached via ?status=stale.
    '616_shell_manager_stale': ['debian-12'],
    // 632 — a stale row inside the 15-VM dashboard inventory.
    '632_dashboard_many_vms': ['zorin'],
  };

  final interactionSnackbar = <String>{
    '183_shutdown_grace_snack',
    '433_shutdown_forced_snack',
    '184_usb_empty_detect',
    '185_gpu_empty_detect',
    '186_migrate_toml_snack',
    '190_vm_gone_snack',
    '191_op_busy_snack',
    '193_batch_done_snack',
    '194_batch_fail_snack',
    '195_confeditor_restored',
    '196_snapshots_verified',
    '197_policy_saved',
    '198_settings_saved',
    '199_settings_invalid',
    '200_settings_save_fail',
    '201_copy_chip_snack',
    '202_output_copy_snack',
    '203_security_copy_connect',
    '204_security_rotated_snack',
    '206_os_homepage_fail',
    '207_download_started',
    '208_ppm_invalid',
    '209_os_homepage_ok',
    '210_os_output_copy_snack',
    '211_snapshot_rename_same',
    '212_ppm_unreadable',
    '213_plan_unresolved',
    '214_integrity_unavail',
    '237_record_saved',
    '242_report_saved',
    '243_profile_saved',
    '244_history_saved',
    '246_keyring_backup',
    '247_keyring_restore',
    '248_keyring_miss',
    '254_guest_files_pull',
    '255_ssh_config_written',
    '257_keyring_unavailable',
    '258_tls_revoked',
    '259_output_copy',
    '260_state_diverged',
    '262_record_rotated',
    '263_guest_pull_partial',
    '264_drop_conf_added',
    '265_drop_unsupported',
    '266_drop_imported',
    '267_monitor_ioerr',
    '268_ssh_copy_cmd',
    '270_ssh_config_failed',
    '272_monitor_reconnect_fail',
    '274_console_send_fail',
    '275_offline_pull_partial',
    '276_conf_copy_saved',
    '277_keyring_backup_fail',
    '278_report_copied',
    '280_issue_copied',
    '283_console_send_ok',
    '286_offline_pull_ok',
    '289_guest_pull_cancel',
    '292_automation_check_dup',
    '293_automation_preset_clash',
    '299_policy_disabled',
    '305_clone_race_snack',
    '322_monitor_reconnect_ok',
    '323_run_poll_status',
    // 826/827 — diagnostics Copy/Save snackbars; 829 — the problem
    // dialog's 'Save' → 'Report saved to {0}'. (828 is the static
    // step-1 preview — no snackbar to keep.)
    '826_diagnostics_copy_report',
    '827_diagnostics_save_report',
    '829_problem_save_report',
  };

  /// Captures needing seeded trash rows — the Trash dialog lists the
  /// backend's trashed VMs.
  final interactionTrash = <String, List<Map<String, dynamic>>>{
    '97_manager_trash': [
      {'vm': 'old-vm', 'trashedAt': '2026-11-01T10:00:00'},
      {'vm': 'scratch-1', 'trashedAt': '2026-11-02T18:30:00'},
    ],
    '129_trash_empty_confirm': [
      {'vm': 'old-vm', 'trashedAt': '2026-11-01T10:00:00'},
    ],
  };

  /// Captures needing a populated guest-file listing — `ls -1AF /`
  /// answered through the seeded guestExec envelope.
  final interactionGuestExec = <String, Map<String, dynamic>>{
    for (final id in [
      '132_guest_files_rows',
      '133_guest_files_write',
      '134_guest_files_mkdir',
      '135_guest_files_delete',
      '153_guest_files_rename',
      '938_guest_mkdir_required',
      '939_guest_rename_required',
      '1002_guest_mkdir_invalid',
      '1006_guest_rename_invalid',
      '254_guest_files_pull',
      '263_guest_pull_partial',
      '273_guest_upload_fail',
      '285_guest_overwrite_ask',
      '289_guest_pull_cancel',
      '684_text200_guest_files',
      '689_es_guest_files',
      '690_hc_guest_files',
      '722_es_guest_write_confirm',
    ])
      id: {
        'exitCode': 0,
        'stdout': 'bin/\netc/\nhome/\nroot/\nboot.log\nnotes.txt\n',
      },
    // 421 — the agent answered but `ls -1AF /` itself failed → the
    // stderr text lands in the dialog's inline error line.
    '421_guest_files_ls_error': {
      'exitCode': 1,
      'stdout': "ls: cannot open directory '/': Permission denied",
    },
    // The guest-monitors dialog parses `xrandr` output — two connected
    // outputs so the primary button and the scale menu both show.
    '233_console_monitors': {
      'exitCode': 0,
      'stdout':
          'Virtual-1 connected primary 1920x1080+0+0 0mm x 0mm\n'
          'HDMI-1 connected 1280x720+1920+0 0mm x 0mm\n',
    },
    // 425 — `xrandr` exits non-zero → the dialog's inline error line.
    '425_console_monitors_error': {
      'exitCode': 1,
      'stdout': '',
      'stderr': 'sh: xrandr: command not found',
    },
    // 'Guest memory' — real `free -k` output for parseFreeK.
    '328_guest_agent_mem': {
      'exitCode': 0,
      'stdout':
          '              total        used        free      shared  buff/cache   available\n'
          'Mem:        8192000     2100000     4800000      120000     1292000     5800000\n'
          'Swap:       4194000           0     4194000\n',
    },
    // 'Guest processes' — real `ps aux` output for parsePsAux.
    '329_guest_agent_ps': {
      'exitCode': 0,
      'stdout':
          'USER       PID %CPU %MEM    VSZ   RSS TTY      STAT START   TIME COMMAND\n'
          'root         1  0.1  0.4 168340 13200 ?        Ss   09:12   0:02 /sbin/init\n'
          'root       412  1.8  1.2 412508 49200 ?        Ssl  09:12   1:14 /usr/bin/qemu-guest-agent\n'
          'debian    1203  0.6  2.1 912400 85600 tty1     S+   09:14   0:31 /usr/bin/xorg\n'
          'debian    1350  0.3  0.9 388120 36120 ?        Sl   09:15   0:12 /usr/bin/gnome-shell\n',
    },
    // 'Guest disks' — real `df -kT` output for parseDfKT (pseudo
    // filesystems are skipped by the parser — keep real rows only).
    '380_guest_disks': {
      'exitCode': 0,
      'stdout':
          'Filesystem     Type  1K-blocks     Used Available Use% Mounted on\n'
          '/dev/vda1      ext4   33554432 12423168  19779584  39% /\n'
          '/dev/vdb1      xfs    52428800  8388608  44040192  16% /data\n',
    },
    // 'Guest load' — real /proc/loadavg content for parseLoadavg.
    '381_guest_load': {'exitCode': 0, 'stdout': '0.42 0.36 0.30 2/412 1234\n'},
    // 714 — 'Run' renders 'exit N\n<stdout><stderr>' verbatim.
    '714_guest_agent_run': {
      'exitCode': 0,
      'stdout':
          'Linux ubuntu-24 6.8.0-45-generic #45-Ubuntu SMP PREEMPT_DYNAMIC '
          'x86_64 GNU/Linux\n',
    },
    // 715 — _checkTools probes `command -v` for the package manager
    // (stdout parsed) then spice-vdagent (exitCode only): one canned
    // envelope feeds both — pmPath reads '/usr/bin/apt-get', the
    // vdagent probe sees exit 0 → 'installed'.
    '715_guest_agent_check_tools': {
      'exitCode': 0,
      'stdout': '/usr/bin/apt-get\n',
    },
    // 799 — `_installTools` renders 'exit N\n<stdout><stderr>' from the
    // canned envelope; realistic apt-get output for spice-vdagent +
    // qemu-guest-agent.
    '799_guest_agent_install_done': {
      'exitCode': 0,
      'stdout':
          'Reading package lists... Done\n'
          'Building dependency tree... Done\n'
          'The following NEW packages will be installed:\n'
          '  qemu-guest-agent spice-vdagent\n'
          '0 upgraded, 2 newly installed, 0 to remove and 3 not upgraded.\n'
          'Need to get 412 kB of archives.\n'
          'After this operation, 1,284 kB of additional disk space will be used.\n'
          'Setting up qemu-guest-agent (1:8.2.2)...\n'
          'Setting up spice-vdagent (0.22.1)...\n'
          'Processing triggers for libc-bin (2.39-0ubuntu8.5)...\n',
    },
    // 382 — Win32_OperatingSystem CSV (ConvertTo-Csv shape: #TYPE
    // preamble + quoted header).
    '382_guest_windows_mem': {
      'exitCode': 0,
      'stdout':
          '#TYPE Win32_OperatingSystem\n'
          '"TotalVisibleMemorySize","FreePhysicalMemory"\n'
          '"16777216","8388608"\n',
    },
  };

  // ------------------------------------------------------------------
  // Surfaces behind a live VNC session — FakeRfbServer binds a real
  // loopback socket before pumpWidget; the endpoint lands in the VM's
  // .ports so _vncEndpoint() picks the RFB path.
  // ------------------------------------------------------------------
  final interactionVnc = <String, FakeRfbServer Function()>{
    for (final id in [
      '231_console_vnc',
      '232_console_dpi',
      '233_console_monitors',
      '234_console_record',
      '235_record_format',
      '236_record_dest',
      '237_record_saved',
      '238_console_drop_overlay',
      '239_console_drop_dest',
      '262_record_rotated',
      '274_console_send_fail',
      '283_console_send_ok',
      '300_chord_confirm',
      '301_paste_lines',
      '312_console_fullscreen',
      '388_console_scale_menu',
      '389_console_manual_zoom',
      '390_console_grab',
      '425_console_monitors_error',
      '466_console_clip_sync_off',
      '467_console_auto_resize_on',
      '468_console_rec_paused',
    ])
      id: FakeRfbServer.new,
    // 391 — accepts the socket but never speaks RFB: the client holds
    // the 'starting' reconnect banner for the whole capture window.
    '391_console_waiting': () => FakeRfbServer()..rejectHandshake = true,
    // 473 — normal stub; the interact kicks the live socket inside a
    // runAsync window so the 'Connection lost — reconnecting' overlay
    // arms its retry timer at a fixed fake-time offset.
    '473_console_reconnect': () {
      final s = FakeRfbServer();
      _liveRfbStub = s;
      return s;
    },
    // 474 — same never-speaks-RFB stub as 391; the interact cancels
    // out to the screendump fallback instead of waiting.
    '474_console_screendump': () => FakeRfbServer()..rejectHandshake = true,
  };

  /// `which ffmpeg` must answer yes before pumpWidget — a stub
  /// executable on the real PATH (~/.local/bin, already used by
  /// quickemu-net) for the duration of the capture. Deleted on
  /// tearDown; the real encoder is never invoked because the format
  /// pick is 'GIF — no ffmpeg needed' or a fake saveFile short-circuits
  /// the post-encode path.
  final interactionFfmpegStub = <String>{'235_record_format'};

  /// FilePicker answers per capture — absent entries still get the
  /// all-cancel fake the harness installs unconditionally.
  final interactionFilePickers = <String, FakeFilePicker Function()>{
    '237_record_saved': () =>
        FakeFilePicker()
          ..savedUri = Uri.file('${_assetDir.path}/ubuntu-24.04-console.gif'),
    '242_report_saved': () =>
        FakeFilePicker()
          ..savedUri = Uri.file('${_assetDir.path}/quickemu-report.txt'),
    // 827 — diagnostics 'Save' → quickgui-diagnostics.txt; 829 — the
    // problem-report dialog's 'Save' → quickgui-problem-report.md.
    '827_diagnostics_save_report': () =>
        FakeFilePicker()
          ..savedUri = Uri.file('${_assetDir.path}/quickgui-diagnostics.txt'),
    '829_problem_save_report': () =>
        FakeFilePicker()
          ..savedUri = Uri.file('${_assetDir.path}/quickgui-problem-report.md'),
    '243_profile_saved': () =>
        FakeFilePicker()
          ..savedUri = Uri.file('${_assetDir.path}/ubuntu-dev.toml'),
    '244_history_saved': () =>
        FakeFilePicker()
          ..savedUri = Uri.file('${_assetDir.path}/quickgui-activity.json'),
    '245_thumb_picked': () =>
        FakeFilePicker()
          ..files = [FakePlatformFile('${_assetDir.path}/custom-thumb.png')],
    '250_identity_picked': () =>
        FakeFilePicker()
          ..files = [FakePlatformFile('${_assetDir.path}/id_ed25519')],
    // 973 — 'Download update' asks for a directory; the .part write
    // never happens (the mocked HttpClient answers 400 first).
    '973_update_download_failed': () =>
        FakeFilePicker()..directoryPath = _assetDir.path,
    // 984/985 — same directory pick as 973; the scoped
    // HttpOverrides.global decides which download arm fires.
    '984_update_download_mismatch': () =>
        FakeFilePicker()..directoryPath = _assetDir.path,
    '985_update_download_connection': () =>
        FakeFilePicker()..directoryPath = _assetDir.path,
    // 562 — 'Replace CD/ISO…' picker; the path lands in the monitor
    // command chip so it must be fixture-deterministic.
    '562_replace_cd_output': () =>
        FakeFilePicker()
          ..files = [FakePlatformFile('${_assetDir.path}/debian-12.iso')],
    '254_guest_files_pull': () =>
        FakeFilePicker()..directoryPath = '${_assetDir.path}/pull-dest',
    '263_guest_pull_partial': () =>
        FakeFilePicker()..directoryPath = '${_assetDir.path}/pull-dest',
    '273_guest_upload_fail': () => FakeFilePicker()
      ..files = [
        FakePlatformFile('${_assetDir.path}/drop-1.txt'),
        FakePlatformFile('${_assetDir.path}/drop-2.txt'),
      ],
    '275_offline_pull_partial': () =>
        FakeFilePicker()..directoryPath = '${_assetDir.path}/pull-dest',
    '285_guest_overwrite_ask': () =>
        FakeFilePicker()..directoryPath = '${_assetDir.path}/pull-dest-ow',
    '286_offline_pull_ok': () =>
        FakeFilePicker()..directoryPath = '${_assetDir.path}/pull-dest',
    '289_guest_pull_cancel': () =>
        FakeFilePicker()..directoryPath = '${_assetDir.path}/pull-dest',
    '276_conf_copy_saved': () =>
        FakeFilePicker()
          ..savedUri = Uri.file('${_assetDir.path}/ubuntu-24.04.conf.local'),
    // 314 — the save-a-copy target already exists, so the flow re-asks
    // 'Overwrite {0}?' before replacing it. writeSavedFile off keeps
    // the pre-seeded different content for the conflict check.
    '314_copy_overwrite_ask': () => FakeFilePicker()
      ..writeSavedFile = false
      ..savedUri = Uri.file('${_assetDir.path}/existing-copy.conf'),
  };

  /// Keyring/vault SecretStore per capture — the fake runner answers
  /// `which`/`secret-tool` (and openssl for the file fallback) without
  /// touching the real session keyring. `spawner` fakes the piped
  /// `secret-tool store`/`openssl enc` processes.
  final interactionSecretStores = <String, SecretStore>{
    // 85's dialog probes the store — a real SecretStore would spawn
    // `which secret-tool` inside the fake zone and leak a Timer.
    '85_vm_ssh_dialog': _fakeSecretStore(),
    '246_keyring_backup': _fakeSecretStore(),
    '247_keyring_restore': _fakeSecretStore(
      lookupVar: '${_vmDir.path}/debian-12.conf',
      lookup: 's3cret-disk-key',
    ),
    '248_keyring_miss': _fakeSecretStore(),
    '249_ssh_keyring': _fakeSecretStore(
      lookupVar: 'ubuntu-24.04',
      lookup: 'hunter2',
    ),
    '250_identity_picked': _fakeSecretStore(
      lookupVar: 'ubuntu-24.04',
      lookup: 'hunter2',
    ),
    '251_api_keys_keyring': _fakeSecretStore(
      lookupVar: 'KIOSK_URL',
      lookup: 'https://kiosk.local',
    ),
    '252_api_keys_file': _fakeSecretStore(keyring: false),
    '253_api_keys_none': _fakeSecretStore(keyring: false, openssl: false),
    '255_ssh_config_written': _fakeSecretStore(),
    '256_ssh_test_ok': _fakeSecretStore(),
    // keyring + openssl both absent → SecretBackend.none → the
    // 'System keyring unavailable' snackbar.
    '257_keyring_unavailable': _fakeSecretStore(keyring: false, openssl: false),
    '268_ssh_copy_cmd': _fakeSecretStore(),
    '269_ssh_test_refused': _fakeSecretStore(),
    '270_ssh_config_failed': _fakeSecretStore(),
    // Same dialog as 85 — its SecretStore probe must not spawn a real
    // `which` inside the fake zone.
    '326_ssh_guest_addr': _fakeSecretStore(),
    // 840 — es twin of 85: same keyring probe guard.
    '840_es_ssh_dialog': _fakeSecretStore(),
    // 848 — text200 twin of 85/840: same keyring probe guard.
    '848_text200_ssh_dialog': _fakeSecretStore(),
    // secret-tool store exits 1 → 'Keyring backup failed'.
    '277_keyring_backup_fail': _fakeSecretStore(storeOk: false),
  };

  /// Captures hosted on a real GoRouter — the AppShell quit dialog only
  /// exists under StatefulNavigationShell.
  final interactionRouters = <String, GoRouter Function()>{
    '240_quit_confirm': _quitRouter,
    '241_quit_saving': _quitRouter,
    // Compact width needs the real AppShell — bare `home:` captures
    // never mount the NavigationRail/NavigationBar chrome.
    '538_compact_manager': _quitRouter,
    // Same shell chrome at 800px — non-extended rail with labels.
    '570_medium_manager': _quitRouter,
    // Compact chrome under es/HC — the navbar labels localize and the
    // B/W palette hits the bottom bar too.
    '590_es_compact_manager': _quitRouter,
    '592_hc_compact_manager': _quitRouter,
    '596_es_hc_compact_manager': _quitRouter,
    // Full route table — each main destination inside the real
    // AppShell chrome (bare `home:` captures never show the rail
    // around non-Manager pages).
    '599_shell_dashboard': () => _fullRouter('/home'),
    '600_shell_manager': () => _fullRouter('/machines'),
    '601_shell_create': () => _fullRouter('/create'),
    '602_shell_automation': () => _fullRouter('/automation'),
    '603_shell_activity': () => _fullRouter('/activity'),
    // 732/733 — op-detail dialog needs GoRouter for the 'Open machine'
    // action (canOpen = router present && target non-empty).
    '732_activity_op_detail': () => _fullRouter('/activity'),
    '733_es_activity_op_detail': () => _fullRouter('/activity'),
    '739_hc_activity_detail': () => _fullRouter('/activity'),
    '740_text200_activity_detail': () => _fullRouter('/activity'),
    // 735 — Dashboard 'Recent activity' HistoryEntryTile dialog; the
    // router gives 'Open machine' a real push target.
    '735_dashboard_entry_detail': () => _fullRouter('/home'),
    '737_hc_entry_detail': () => _fullRouter('/home'),
    '741_es_entry_detail': () => _fullRouter('/home'),
    '604_shell_diagnostics': () => _fullRouter('/diagnostics'),
    '605_shell_settings': () => _fullRouter('/settings'),
    '606_shell_vm_page': () => _fullRouter('/machines/debian-12'),
    '607_shell_vm_settings': () =>
        _fullRouter('/machines/debian-12/settings?section=Network'),
    // Deep-link/query-param states through the real route table —
    // dashboard metric cards land on ?status=running; ?section=
    // takes a comma-separated list of section ids.
    '608_shell_manager_running': () => _fullRouter('/machines?status=running'),
    '609_shell_hc_manager': () => _fullRouter('/machines'),
    '610_shell_es_dashboard': () => _fullRouter('/home'),
    '611_shell_compact_vm_page': () => _fullRouter('/machines/debian-12'),
    '612_shell_medium_settings': () => _fullRouter('/settings'),
    '613_shell_vm_settings_devices': () =>
        _fullRouter('/machines/debian-12/settings?section=devices,sharing'),
    // VmPage live inside the shell + remaining ?status= deep-links.
    '614_shell_vm_page_running': () => _fullRouter('/machines/debian-12'),
    '615_shell_manager_stopped': () => _fullRouter('/machines?status=stopped'),
    '616_shell_manager_stale': () => _fullRouter('/machines?status=stale'),
    '641_shell_manager_paused': () => _fullRouter('/machines?status=paused'),
    '642_shell_manager_favorite': () =>
        _fullRouter('/machines?status=favorite'),
    '643_shell_manager_new': () => _fullRouter('/machines?status=new'),
    '644_shell_vm_settings_boot_network': () =>
        _fullRouter('/machines/debian-12/settings?section=boot,network'),
    // Remaining ?section= ids — routed at ubuntu-24.04 so the
    // earlySetup conf extras below populate the fields.
    '667_shell_vm_settings_general_resources': () => _fullRouter(
      '/machines/ubuntu-24.04/settings?section=general,resources',
    ),
    '668_shell_vm_settings_display': () =>
        _fullRouter('/machines/ubuntu-24.04/settings?section=display'),
    '669_shell_vm_settings_console_tuning': () =>
        _fullRouter('/machines/ubuntu-24.04/settings?section=console,tuning'),
    // 949-955 — remaining single-section ?section= ids.
    '949_shell_vm_settings_general': () =>
        _fullRouter('/machines/ubuntu-24.04/settings?section=general'),
    '950_shell_vm_settings_resources': () =>
        _fullRouter('/machines/ubuntu-24.04/settings?section=resources'),
    '951_shell_vm_settings_boot': () =>
        _fullRouter('/machines/ubuntu-24.04/settings?section=boot'),
    '952_shell_vm_settings_devices': () =>
        _fullRouter('/machines/ubuntu-24.04/settings?section=devices'),
    '953_shell_vm_settings_sharing': () =>
        _fullRouter('/machines/ubuntu-24.04/settings?section=sharing'),
    '954_shell_vm_settings_console': () =>
        _fullRouter('/machines/ubuntu-24.04/settings?section=console'),
    '955_shell_vm_settings_tuning': () =>
        _fullRouter('/machines/ubuntu-24.04/settings?section=tuning'),
    '670_shell_vm_not_found': () =>
        _fullRouter('/machines/definitely-not-a-vm'),
    '617_shell_text200_manager': () => _fullRouter('/machines'),
    '618_shell_es_vm_page': () => _fullRouter('/machines/debian-12'),
    // Degraded states inside the real chrome — the banner/error card
    // renders in the branch body next to the rail, which no bare
    // `home:` capture ever shows together.
    '619_shell_backend_down': () => _fullRouter('/machines'),
    '620_shell_library_error': () => _fullRouter('/home'),
    '621_shell_diagnostics_error': () => _fullRouter('/diagnostics'),
    '622_shell_vm_page_down': () => _fullRouter('/machines/debian-12'),
    '680_shell_activity_badge': () => _fullRouter('/machines'),
  };

  /// workingDirectoryProvider reads Directory.current by default —
  /// AppShell's quit path scans it for live pids, so the quit captures
  /// pin it to the VM sandbox.
  final interactionWorkingDirs = <String, String>{
    '240_quit_confirm': _vmDir.path,
    '241_quit_saving': _vmDir.path,
    // Dropped .conf files land in workingDirectoryProvider — keep the
    // copy inside the fixture so the teardown can remove it.
    '264_drop_conf_added': _vmDir.path,
    // VmPage's _vmDirPath() derives <confDir>/<vmName> from
    // workingDirectoryProvider when the pool list is empty — pin it
    // to the fixture so VomProbeTile finds the seeded report.
    '325_boot_test_badge': _vmDir.path,
    '823_boot_test_info': _vmDir.path,
    '824_boot_test_warn': _vmDir.path,
    '825_boot_test_bad': _vmDir.path,
    '833_hc_boot_test_warn': _vmDir.path,
    '956_boot_test_inconclusive': _vmDir.path,
    '957_boot_test_qemu_error': _vmDir.path,
    '958_boot_test_shutdown': _vmDir.path,
    '959_boot_test_no_media': _vmDir.path,
    '960_boot_test_not_downloaded': _vmDir.path,
    '961_boot_test_unrecognized': _vmDir.path,
    // _export resolves the archive as <dirname(confAbs)>/<vm>.tar.gz —
    // with no pools the confAbs fallback is workingDirectoryProvider,
    // so pin it to the fixture where backendSetup seeds the archive.
    '472_export_overwrite': _vmDir.path,
  };

  /// Per-capture vmLibraryProvider rows — the shared _captureMachines
  /// carry no network keys, so _segmentMembers can only ever render
  /// its empty branch. 482 seeds two members on the 'lab' segment:
  /// debian-12 via the primary network key, windows-11 via an
  /// extra_nics row (the parseVmArray branch).
  /// 632 — 15-machine inventory for the dashboard's aggregate cards:
  /// one running (fedora-work), one paused (nixos), one stale (zorin),
  /// the rest stopped — the metrics/attention math only diverges from
  /// the 3-VM fixture at this scale. vmLibraryProvider is always
  /// overridden in this harness, so conf-seeding alone cannot feed it.
  List<LibraryMachine> manyDashboardMachines() => [
    for (final (name, state, pid) in [
      ('alpine-vm', 'stopped', null),
      ('arch-test', 'stopped', null),
      ('debian-12', 'stopped', null),
      ('debian-web', 'stopped', null),
      ('fedora-work', 'running', runningPid),
      ('freebsd-pf', 'stopped', null),
      ('linuxmint', 'stopped', null),
      ('nixos', 'paused', runningPid),
      ('opensuse-tw', 'stopped', null),
      ('pop-os', 'stopped', null),
      ('ubuntu-24.04', 'stopped', null),
      ('ubuntu-server', 'stopped', null),
      ('win-dev', 'stopped', null),
      ('windows-11', 'stopped', null),
      ('zorin', 'stale', null),
    ])
      LibraryMachine(
        name: name,
        confPath: '/vms/$name.conf',
        state: state,
        values: const {'cpu_cores': '2', 'ram': '4G'},
        pid: pid,
      ),
  ];

  final interactionMachines = <String, List<LibraryMachine>>{
    '632_dashboard_many_vms': manyDashboardMachines(),
    '482_network_members': [
      const LibraryMachine(
        name: 'debian-12',
        confPath: '/vms/debian-12.conf',
        state: 'stopped',
        values: {'cpu_cores': '2', 'ram': '2G', 'network': 'internal:lab'},
      ),
      const LibraryMachine(
        name: 'ubuntu-24.04',
        confPath: '/vms/ubuntu-24.04.conf',
        state: 'running',
        values: {'cpu_cores': '4', 'ram': '4G'},
        pid: 42424,
      ),
      const LibraryMachine(
        name: 'windows-11',
        confPath: '/vms/windows-11.conf',
        state: 'stopped',
        values: {
          'cpu_cores': '8',
          'ram': '8G',
          'extra_nics': '("internal:lab")',
        },
      ),
    ],
    // 512 — paused + stale rows join running in the dashboard
    // attention card (ordered running → paused → stale) and push the
    // 'Warnings' metric to its amber variant.
    '512_dashboard_attention_states': [
      const LibraryMachine(
        name: 'debian-12',
        confPath: '/vms/debian-12.conf',
        state: 'paused',
        values: {'cpu_cores': '2', 'ram': '2G'},
        pid: 42425,
      ),
      const LibraryMachine(
        name: 'ubuntu-24.04',
        confPath: '/vms/ubuntu-24.04.conf',
        state: 'running',
        values: {'cpu_cores': '4', 'ram': '4G'},
        pid: 42424,
      ),
      const LibraryMachine(
        name: 'windows-11',
        confPath: '/vms/windows-11.conf',
        state: 'stale',
        values: {'cpu_cores': '8', 'ram': '8G'},
      ),
    ],
    // 895 — two running machines with fleet stats → the 'Host
    // activity' card totals aggregate both and the subtitle reads
    // 'Live across 2 running machine(s)' (394 covers the 1-VM case).
    '895_dashboard_fleet_multi': [
      const LibraryMachine(
        name: 'debian-12',
        confPath: '/vms/debian-12.conf',
        state: 'running',
        values: {'cpu_cores': '2', 'ram': '2G'},
        pid: 42425,
      ),
      const LibraryMachine(
        name: 'ubuntu-24.04',
        confPath: '/vms/ubuntu-24.04.conf',
        state: 'running',
        values: {'cpu_cores': '4', 'ram': '4G'},
        pid: 42424,
      ),
      const LibraryMachine(
        name: 'windows-11',
        confPath: '/vms/windows-11.conf',
        state: 'stopped',
        values: {'cpu_cores': '8', 'ram': '8G'},
      ),
    ],
    // 513 — five non-stopped machines → attention.take(4) rows plus
    // the '+1 more' overflow ListTile.
    '513_dashboard_attention_overflow': [
      for (final (i, st) in [
        ('web-srv', 'running'),
        ('db-primary', 'paused'),
        ('build-agent', 'stale'),
        ('media-box', 'running'),
        ('lab-vm', 'paused'),
      ].indexed)
        LibraryMachine(
          name: st.$1,
          confPath: '/vms/${st.$1}.conf',
          state: st.$2,
          values: {'cpu_cores': '${2 + i}', 'ram': '${2 + i}G'},
          pid: st.$2 == 'stopped' ? null : 43000 + i,
        ),
    ],
  };

  /// Captures reporting libguestfs tools as installed — the real Disk
  /// contents dialog opens (virt-ls itself is absent on capture hosts).
  final interactionOfflineTools = <String>{
    '148_offline_disk_contents',
    '275_offline_pull_partial',
    '286_offline_pull_ok',
    '422_offline_disk_error',
  };

  // REL-003 — captures whose diagnostics page must see the real
  // capability manifest (748-752). Everything else keeps the null
  // override: the asset future never resolves inside FakeAsync.
  final interactionManifestSkew = <String>{
    '748_diag_skew_min_version',
    '749_diag_skew_legacy',
    '750_diag_skew_degraded',
    '751_diag_skew_missing_tool',
    '752_es_diag_skew_min_version',
  };

  // Snapshots tab: the pane needs real snapshot rows for the ⋯ menu,
  // policy dialog, and per-row rename/export captures.
  final interactionSnapshots = <String, List<Map<String, dynamic>>>{
    for (final id in [
      '149_snapshots_menu',
      '150_snapshot_policy',
      '151_snapshot_rename',
      '152_snapshot_export',
      '173_snapshot_delete_confirm',
      '174_snapshot_apply_confirm',
      '547_text200_snapshot_delete',
      '211_snapshot_rename_same',
      '227_snapshot_tag_invalid',
      '1003_snapshot_rename_toolong',
      '1007_snapshot_rename_empty',
      '324_snapshot_desc_dialog',
      '709_snapshot_export_linked',
      '710_apply_snapshot_memory',
      '936_snapshot_export_name_invalid',
      '937_snapshot_export_name_toolong',
      '1005_snapshot_export_name_empty',
      '847_es_snapshot_rename',
    ])
      id: _snapRows,
    // 635 — the VmPage Snapshots *tab* (not the menu dialog) with a
    // deep history — scrollable regime.
    '635_snapshots_tab': _snapRowsMany,
    // 673/674 — same tab with the tree block on top; keep the flat
    // list short so tree + create + cards all fit the viewport.
    '673_snapshots_tree_tab': _snapRows,
    '674_snapshot_branch_delete': _snapRows,
    '683_text200_snapshots_tree': _snapRows,
    '688_es_snapshots_tree': _snapRows,
    '692_hc_snapshots_tree': _snapRows,
  };

  // Import pool picker/result: register the second real pool dir.
  final interactionExtraPool = <String, String>{
    '154_import_pool': _extraPoolDir.path,
    '940_import_name_invalid': _extraPoolDir.path,
    '1020_import_name_empty': _extraPoolDir.path,
    '1021_import_name_toolong': _extraPoolDir.path,
    '155_import_result': _extraPoolDir.path,
    '171_pool_remove': _extraPoolDir.path,
    // 670 — a registered pool makes the probe's working dir a real
    // path, so libraryPoolsProvider resolves non-empty and VmPage's
    // not-found branch (resolvedConf fallback + missing conf) can
    // render instead of the optimistic still-scanning page.
    '670_shell_vm_not_found': _extraPoolDir.path,
    // Registering _extraPoolDir also pins the probe's working dir to
    // _vmDir — the export guard resolves <vm>.conf through the pools
    // so the staged <vm>.tar.gz sits in its dirname.
    '181_vm_export_replace_pane': _extraPoolDir.path,
    // 317 — a second pool so the customize dialog shows its
    // 'Destination pool' dropdown; the probe denies writes to it.
    '317_pool_unwritable': _extraPoolDir.path,
    // 187/188 — two pools make the customise/import flows offer the
    // destination picker.
    '187_create_customize_pools': _extraPoolDir.path,
    '188_import_error': _extraPoolDir.path,
  };

  /// Captures needing a full probe override — beyond the running-VM
  /// defaults — e.g. host USB inventory or a nearly-full disk.
  final interactionProbes = <String, FakeHostProbe>{
    // SSH-connect captures: the ports map resolves through
    // libraryPools -> probe.workingDirectory, so the probe must point
    // at the real fixture dir (the default '/home/tester/vms' does not
    // exist and pools comes back empty -> relative confPath -> no
    // .ports -> 'not published a connection port').
    for (final id in [
      '85_vm_ssh_dialog',
      '326_ssh_guest_addr',
      '249_ssh_keyring',
      '250_identity_picked',
      '255_ssh_config_written',
      '256_ssh_test_ok',
      '268_ssh_copy_cmd',
      '269_ssh_test_refused',
      '270_ssh_config_failed',
    ])
      id: FakeHostProbe()
        ..dir = _vmDir.path
        ..tools.add('spicy')
        ..terminal = 'xterm'
        ..alivePids = {runningPid}
        ..sshPorts = {2222},
    // 888/889 — spicy on PATH so 'Automatic' resolves to it; 889's
    // preferredViewer pref flips the helper to the preferred wording.
    '888_vm_menu_viewer_spicy': FakeHostProbe()..tools.add('spicy'),
    '889_vm_menu_viewer_preferred': FakeHostProbe()..tools.add('spicy'),
    // 890 — session-env rows for the diagnostics 'Host info' card;
    // default sessionEnv is empty so the card needs both halves.
    '890_diagnostics_host_info': FakeHostProbe()
      ..sessionEnv = {
        'XDG_SESSION_TYPE': 'wayland',
        'DESKTOP_SESSION': 'gnome',
        'LANG': 'en_US.UTF-8',
      },
    // 894 — spicy installed so the viewer dropdown's installed-first
    // ordering + 'not installed' suffix are both visible.
    '894_vm_menu_viewer_dropdown': FakeHostProbe()..tools.add('spicy'),
    // 442 — .ports resolves (dir) but isSshAlive(2222) is false.
    '442_connect_ssh_dead': FakeHostProbe()..dir = _vmDir.path,
    // 443 — ssh port alive, terminalEmulator() null (field unset).
    '443_connect_no_terminal': FakeHostProbe()
      ..dir = _vmDir.path
      ..sshPorts = {2222},
    // 505 — dir pins the pool root so _confPath resolves absolute and
    // _readPorts finds the seeded .ports; no spicy/remote-viewer in
    // tools → the connect card's viewer gate fails with the
    // 'unavailable' message (the runningVm default would inject
    // spicy but keeps dir=/home/tester/vms → empty pools).
    '505_console_viewer_missing': FakeHostProbe()..dir = _vmDir.path,
    // 506 — same pool pin plus spicy installed → the TCP probe to
    // 127.0.0.1:5930 runs and is refused → 'SPICE port is closed'.
    '506_console_spice_closed': FakeHostProbe()
      ..dir = _vmDir.path
      ..tools.add('spicy')
      ..alivePids = {runningPid},
    // 751 — quickemu/quickget/quickreport absent from PATH → the
    // skew detector emits one 'Missing backend tool' finding per
    // probeable executable (offlineTools is a backend knob and would
    // not reach CollectDiagnostics' toolMap — that comes from this
    // probe). dir stays the default '/home/tester/vms' so the
    // 'Working directory' row matches every other diagnostics golden.
    '751_diag_skew_missing_tool': FakeHostProbe()..tools = {'qemu-img'},
    // 508 — free space under the 5 GiB 'bad' threshold → the health
    // card's disk row renders red.
    '508_health_low_disk': FakeHostProbe()..free = 3 * 1024 * 1024 * 1024,
    // 509 — same running-VM probe shape as the SSH captures: dir
    // resolves the pool, alivePids marks the pid file live.
    '509_health_all_ok': FakeHostProbe()
      ..dir = _vmDir.path
      ..alivePids = {runningPid}
      ..sshPorts = {2222},
    // 908 — identical running-VM probe but free=null → the health
    // card's disk row renders the info/'Unknown' branch.
    '908_vm_health_disk_unknown': FakeHostProbe()
      ..dir = _vmDir.path
      ..alivePids = {runningPid}
      ..sshPorts = {2222}
      ..free = null,
    // 912 — clone dialog's low-space branch: seeded disk usage is
    // 2 GiB per VM, so free=1 GiB makes sourceBytes > freeBytes.
    '912_clone_low_space': FakeHostProbe()
      ..dir = _vmDir.path
      ..free = 1024 * 1024 * 1024
      ..diskUsage = {
        for (final name in ['ubuntu-24.04', 'windows-11', 'debian-12'])
          '${_vmDir.path}/$name/disk.qcow2': 2 * 1024 * 1024 * 1024,
      },
    // 510 — running VM, terminal present, but no spicy → the row's
    // SPICE connect button disables while SSH stays live.
    '510_connect_no_spicy': FakeHostProbe()
      ..dir = _vmDir.path
      ..terminal = 'xterm'
      ..alivePids = {runningPid}
      ..sshPorts = {2222},
    // 511 — spicy present, terminalEmulator() null → SSH button
    // disables, SPICE enabled.
    '511_connect_no_terminal': FakeHostProbe()
      ..dir = _vmDir.path
      ..tools.add('spicy')
      ..alivePids = {runningPid}
      ..sshPorts = {2222},
    // 556 — dir pins the pool root so the Network tab's _readPorts
    // resolves the seeded .ports file (ssh,2222 / spice,5930).
    '556_network_running': FakeHostProbe()
      ..dir = _vmDir.path
      ..alivePids = {runningPid}
      ..sshPorts = {2222},
    // 514 — 8 GiB free < the dashboard metric's 10 GiB warning line
    // → amber 'Free disk space' card + freshness subtitle.
    '514_dashboard_low_disk': FakeHostProbe()..free = 8 * 1024 * 1024 * 1024,
    '131_hotplug_attach': FakeHostProbe()
      ..tools.add('spicy')
      ..terminal = 'xterm'
      ..alivePids = {runningPid}
      ..usb = [
        (vendorId: '046d', productId: 'c52b', label: 'Logitech Receiver'),
        (vendorId: '0781', productId: '5567', label: 'SanDisk Cruzer'),
      ],
    '143_create_lowspace': FakeHostProbe()..free = 100 * 1024 * 1024,
    '162_usb_picker': FakeHostProbe()
      ..usb = [
        (vendorId: '046d', productId: 'c52b', label: 'Logitech Receiver'),
        (vendorId: '0781', productId: '5567', label: 'SanDisk Cruzer'),
        (vendorId: '0b95', productId: '1790', label: 'AX88179 Gigabit'),
      ],
    '163_gpu_picker': FakeHostProbe()
      ..gpus = [
        (pciAddress: '0000:01:00.0', label: 'NVIDIA GA106 [GeForce RTX 3060]'),
        (pciAddress: '0000:00:02.0', label: 'Intel UHD Graphics 630'),
      ],
    // 379 — swtpm on PATH so the TPM tile lands 'Enabled — virtual
    // TPM persists' rather than the missing-package warning.
    '379_security_hardened': FakeHostProbe()..tools.add('swtpm'),
    // 282 — the clone dialog's live name-taken check hits the real
    // pool dir (File.existsSync), so pools must resolve to _vmDir.
    '282_clone_name_exists': FakeHostProbe()..dir = _vmDir.path,
    // Same pool resolution for the commit-time clone race — plus the
    // periodic conf scan must read _vmDir to pick up race-vm.conf.
    '305_clone_race_snack': FakeHostProbe()..dir = _vmDir.path,
    // The download pre-flight's first gate — canWriteToDirectory →
    // false paints the Error dialog before any other check.
    '310_workdir_unwritable': FakeHostProbe()..writable = false,
    // 288 — vmRecentIssuesProvider resolves the journal through
    // probe.workingDirectory; pid/ports seeds still come from
    // runningVm so the probe mirrors the default running fixture.
    '288_health_degraded': FakeHostProbe()
      ..dir = _vmDir.path
      ..tools.add('spicy')
      ..terminal = 'xterm'
      ..alivePids = {runningPid}
      ..sshPorts = {2222},
    // 375 — same journal path resolution as 288, on the Manager row.
    '375_manager_journal_badge': FakeHostProbe()..dir = _vmDir.path,
    // 316 — a macOS pick on a CPU without AVX/AVX2 gates before
    // check-json runs.
    '316_macos_cpu_missing': FakeHostProbe()..missingMacos = ['avx', 'avx2'],
    // 317 — the primary pool stays writable (dir pinned to _vmDir so
    // it exists); only the extra pool target denies writes.
    '317_pool_unwritable': FakeHostProbe()
      ..dir = _vmDir.path
      ..unwritableDirs = {_extraPoolDir.path},
    '318_wizard_low_space': FakeHostProbe()..free = 100 * 1024 * 1024,
    '319_wizard_unwritable': FakeHostProbe()..writable = false,
  };

  /// Captures needing a seeded automation backend — the plan preview
  /// card renders whatever `quickprovision plan` resolved, so the fake
  /// returns a fixed nocloud-image plan.
  final interactionAutomation = <String, FakeAutomationBackend>{
    '112_automation_preview': FakeAutomationBackend()
      ..planResult = const AutomationPlanResult(
        plan: ProvisionPlan(<String, dynamic>{
          'provider': 'nocloud-image',
          'steps': [
            'resolve',
            'acquire',
            'prepare',
            'launch',
            'provision',
            'seal',
          ],
          'warnings': ['image will be downloaded (~700 MB)'],
        }),
      ),
    // 177 — a completed external run so the runs card renders its
    // 'Re-apply provisioning' affordance.
    '177_automation_reapply': FakeAutomationBackend()
      ..runs = const [
        AutomationRunSummary(
          runId: 'qp-20261103-1',
          vmDir: 'debian-12',
          status: 'completed',
          profile: '/tmp/qg_capture_vms/profile.toml',
          completedIndex: 6,
        ),
      ],
    // 323 — a live external run carrying an ops-journal id renders the
    // 'Poll run status' button; statusResult answers both the
    // discover-time auto-poll and the manual tap.
    '323_run_poll_status': FakeAutomationBackend()
      ..runs = const [
        AutomationRunSummary(
          runId: 'qp-20261104-9',
          vmDir: 'debian-12',
          status: 'running',
          opId: 'op-77',
        ),
      ]
      ..statusResult = const AutomationOpStatus(
        id: 'op-77',
        state: 'provisioning',
        progress: 40,
      ),
    // 208 — the fake must exist so the interaction can install a fresh
    // nextProc per test (stream procs are single-use).
    '208_ppm_invalid': FakeAutomationBackend(),
    '212_ppm_unreadable': FakeAutomationBackend(),
    // 213 — the form's auto-preview resolves nothing on the default
    // fake (planResult.plan == null, error == null → generic message).
    '213_plan_unresolved': FakeAutomationBackend(),
    '214_integrity_unavail': FakeAutomationBackend(),
    // 332–340 — the live-run captures install their own nextProc per
    // test; 338/339 also pin the integrity verdict 'Verify integrity'
    // resolves with.
    '332_run_verify_mixed': FakeAutomationBackend(),
    '333_run_review_approved': FakeAutomationBackend(),
    '334_run_ready_warnings': FakeAutomationBackend(),
    '335_run_repair_rows': FakeAutomationBackend(),
    '336_run_review_rejected': FakeAutomationBackend(),
    '337_run_unsafe_purpose': FakeAutomationBackend(),
    '338_run_evidence_ok': FakeAutomationBackend()
      ..integrityResult = const AutomationIntegrityResult(
        checked: 7,
        ok: 7,
        bad: 0,
      ),
    '339_run_evidence_bad': FakeAutomationBackend()
      ..integrityResult = const AutomationIntegrityResult(
        checked: 3,
        ok: 1,
        bad: 2,
        results: {
          'verify-results.json': 'ok',
          'console.log': 'mismatch',
          'SHA256SUMS': 'missing',
        },
      ),
    '340_run_skip_warnings': FakeAutomationBackend(),
    '341_run_chips': FakeAutomationBackend(),
    '342_run_failed': FakeAutomationBackend(),
    '343_run_diag_errors': FakeAutomationBackend(),
    // 344 — four discovered runs across three VM dirs: live, failed
    // (resumable), completed and cancelled, mixing cli/batch origins
    // so the status/origin filter chips all render.
    '344_external_runs_filters': FakeAutomationBackend()
      ..runs = const [
        AutomationRunSummary(
          runId: 'qp-20261104-9',
          vmDir: 'debian-12',
          status: 'running',
          profile: 'debian-ci.toml',
          origin: 'cli',
          opId: 'op-77',
          journalState: 'alive',
          completedIndex: 3,
          currentStep: 'provision',
          updatedAt: '2026-11-04T10:30:00Z',
        ),
        AutomationRunSummary(
          runId: 'qp-20261102-1',
          vmDir: 'debian-12',
          status: 'failed',
          profile: 'debian-dev.toml',
          origin: 'cli',
          resumable: true,
          completedIndex: 2,
          currentStep: 'acquire-image',
          lastError: 'acquire-image: checksum mismatch',
          updatedAt: '2026-11-02T18:12:00Z',
        ),
        AutomationRunSummary(
          runId: 'qp-20261101-7',
          vmDir: 'ubuntu-24.04',
          status: 'completed',
          profile: 'ubuntu-desktop.toml',
          origin: 'batch',
          completedIndex: 6,
          updatedAt: '2026-11-01T09:05:00Z',
        ),
        AutomationRunSummary(
          runId: 'qp-20261030-2',
          vmDir: 'windows-11',
          status: 'cancelled',
          profile: 'win11-lab.toml',
          origin: 'gui',
          resumable: true,
          completedIndex: 1,
          currentStep: 'resolve',
          updatedAt: '2026-10-30T22:41:00Z',
        ),
      ],
    // 455 — three runs (two debian-12, one ubuntu-24.04): the runs
    // search 'debian' keeps only the debian rows via the
    // runId/profile/vmDir/timestamp haystack.
    '455_external_filter': FakeAutomationBackend()
      ..runs = const [
        AutomationRunSummary(
          runId: 'qp-20261104-9',
          vmDir: 'debian-12',
          status: 'running',
          profile: 'debian-ci.toml',
          origin: 'cli',
          opId: 'op-77',
          completedIndex: 3,
          currentStep: 'provision',
          updatedAt: '2026-11-04T10:30:00Z',
        ),
        AutomationRunSummary(
          runId: 'qp-20261102-1',
          vmDir: 'debian-12',
          status: 'failed',
          profile: 'debian-dev.toml',
          origin: 'cli',
          resumable: true,
          completedIndex: 2,
          currentStep: 'acquire-image',
          lastError: 'acquire-image: checksum mismatch',
          updatedAt: '2026-11-02T18:12:00Z',
        ),
        AutomationRunSummary(
          runId: 'qp-20261101-7',
          vmDir: 'ubuntu-24.04',
          status: 'completed',
          profile: 'ubuntu-desktop.toml',
          origin: 'batch',
          completedIndex: 6,
          updatedAt: '2026-11-01T09:05:00Z',
        ),
      ],
    // 345 — two runs: hiding one keeps the card mounted so the
    // 'Show hidden runs (1)' restore action renders.
    '345_external_hide': FakeAutomationBackend()
      ..runs = const [
        AutomationRunSummary(
          runId: 'qp-20261104-9',
          vmDir: 'debian-12',
          status: 'running',
          profile: 'debian-ci.toml',
          origin: 'cli',
          opId: 'op-77',
          completedIndex: 3,
          currentStep: 'provision',
          updatedAt: '2026-11-04T10:30:00Z',
        ),
        AutomationRunSummary(
          runId: 'qp-20261101-7',
          vmDir: 'ubuntu-24.04',
          status: 'completed',
          profile: 'ubuntu-desktop.toml',
          origin: 'batch',
          completedIndex: 6,
          updatedAt: '2026-11-01T09:05:00Z',
        ),
      ],
    // 358 — provider resolves interactive: ONB-02 tertiary banner
    // replaces 'Fully unattended'.
    '358_plan_interactive': FakeAutomationBackend()
      ..planResult = const AutomationPlanResult(
        plan: ProvisionPlan(<String, dynamic>{
          'provider': 'macos-installer',
          'interactive': true,
          'steps': ['resolve', 'acquire', 'launch'],
        }),
      ),
    // 359 — appliance-style plan ending at 'launch'.
    '359_plan_appliance': FakeAutomationBackend()
      ..planResult = const AutomationPlanResult(
        plan: ProvisionPlan(<String, dynamic>{
          'provider': 'appliance-image',
          'steps': ['resolve', 'acquire', 'launch'],
        }),
      ),
    // 357 — a resumable mid-pipeline run so 'Resume' renders; the tap
    // resumes into a live run card (emitPartial keeps it mid-flight).
    '357_external_resume': FakeAutomationBackend()
      ..runs = const [
        AutomationRunSummary(
          runId: 'qp-20261102-1',
          vmDir: 'debian-12',
          status: 'failed',
          profile: 'debian-dev.toml',
          origin: 'cli',
          resumable: true,
          completedIndex: 2,
          currentStep: 'acquire-image',
          lastError: 'acquire-image: checksum mismatch',
          updatedAt: '2026-11-02T18:12:00Z',
        ),
      ],
    // 356 — debian-12's `list` call throws per-dir while ubuntu-24.04
    // still reports runs → discoveryFailures=1 + populated card.
    '356_external_partial_scan': FakeAutomationBackend()
      ..listRunsFailOn = 'debian-12'
      ..runs = const [
        AutomationRunSummary(
          runId: 'qp-20261104-9',
          vmDir: 'ubuntu-24.04',
          status: 'running',
          profile: 'ubuntu-ci.toml',
          origin: 'cli',
          opId: 'op-77',
          completedIndex: 3,
          currentStep: 'provision',
          updatedAt: '2026-11-04T10:30:00Z',
        ),
        AutomationRunSummary(
          runId: 'qp-20261101-7',
          vmDir: 'ubuntu-24.04',
          status: 'completed',
          profile: 'ubuntu-desktop.toml',
          origin: 'batch',
          completedIndex: 6,
          updatedAt: '2026-11-01T09:05:00Z',
        ),
      ],
  };

  // Real typed backend failures for 178 — the fake's designed chaos
  // knob (`runVmJson` throws before consulting jsonResponses).
  final interactionJsonErrors = <String, Map<String, AppFailure>>{
    for (final id in const [
      '178_failure_dialog',
      '218_failure_technical',
      '677_activity_retry_all',
    ])
      id: {
        'delete-plan': const AppFailure(
          AppFailureKind.fileWrite,
          'E_DELETE_IO',
          'quickemu could not remove the VM files',
          technical:
              'stderr: rm: cannot remove '
              "'/vms/debian-12/disk.qcow2': Device or resource busy",
        ),
      },
    // 534 — wol refused: the guest sits on slirp, not a bridge, so
    // the backend rejects the magic packet before it is sent.
    '534_process_failed': {
      'wol': const AppFailure(
        AppFailureKind.stateIncompatible,
        'WOL_NOT_BRIDGE',
        'wol: debian-12 is not attached to a bridge network — '
            'magic packets need L2 adjacency to the guest',
        technical: 'netdev=slirp user; no bridge tap found',
      ),
    },
    // 896-903 — AppFailureView's per-kind icon switch: each seeded
    // kind paints a distinct glyph in the failure dialog (178/218/677
    // only exercise the default error_outline via fileWrite).
    '896_failure_space_low': {
      'delete-plan': const AppFailure(
        AppFailureKind.spaceLow,
        'E_NOSPC',
        'Not enough free disk space to delete the VM safely',
        technical: 'statfs /vms: 214748364 available < 1073741824 required',
        suggestion: 'Free up disk space, then retry.',
      ),
    },
    '897_failure_permission': {
      'delete-plan': const AppFailure(
        AppFailureKind.permission,
        'E_ACCES',
        'Permission denied while removing VM files',
        technical: 'rm: cannot remove /vms/debian-12: Permission denied',
        suggestion: 'Check the pool directory ownership, then retry.',
      ),
    },
    '898_failure_timeout': {
      'delete-plan': const AppFailure(
        AppFailureKind.timeout,
        'E_TIMEOUT',
        'The backend did not answer in time',
        technical: 'quickemu delete-plan exceeded 30s without a reply',
        suggestion: 'Try again — the backend may be busy.',
      ),
    },
    '899_failure_cancelled': {
      'delete-plan': const AppFailure(
        AppFailureKind.cancelled,
        'E_CANCEL',
        'The operation was cancelled',
        technical: 'SIGTERM delivered to quickemu child process',
      ),
    },
    '900_failure_external_mod': {
      'delete-plan': const AppFailure(
        AppFailureKind.externalModification,
        'E_CHANGED',
        'The VM configuration changed on disk during the operation',
        technical: 'debian-12.conf mtime advanced mid-delete; aborted',
        suggestion: 'Review the file and retry the operation.',
      ),
    },
    '901_failure_virt_unavail': {
      'delete-plan': const AppFailure(
        AppFailureKind.virtualizationUnavailable,
        'E_NO_KVM',
        'Hardware acceleration is not available on this host',
        technical: '/dev/kvm missing or not accessible by this user',
        suggestion: 'Enable KVM or run without acceleration.',
      ),
    },
    '902_failure_dep_missing': {
      'delete-plan': const AppFailure(
        AppFailureKind.dependencyMissing,
        'E_TOOL',
        'A required backend tool is not installed',
        technical: 'quickemu-launch not found on PATH',
        suggestion: 'Install the missing tool, then retry.',
      ),
    },
    '903_failure_connection': {
      'delete-plan': const AppFailure(
        AppFailureKind.connection,
        'E_CONN',
        'Could not reach the backend process',
        technical: 'socket /run/quickgui/backend.sock refused the connection',
        suggestion: 'Check your connection and try again.',
      ),
    },
  };

  // The Settings(all) dialog stacks 16 fields in a fixed Column — it needs
  // ~1100px of height to lay out fully (a real overflow bug at 800px).
  final interactionSizes = <String, Size>{
    '23_vm_settings_all': const Size(1200, 1300),
    // Same reason for the standalone scrolled variant.
    '75_vm_settings_bottom': const Size(1200, 1300),
    // Below AppBreakpoints.medium — NavigationBar replaces the rail.
    '538_compact_manager': const Size(560, 800),
    '539_compact_vm_page': const Size(560, 800),
    '540_compact_dashboard': const Size(560, 800),
    '541_compact_settings': const Size(560, 800),
    '564_compact_activity': const Size(560, 800),
    '565_compact_catalog': const Size(560, 800),
    '566_compact_vm_settings': const Size(560, 800),
    '567_compact_automation': const Size(560, 800),
    // 800px sits in the medium band — below isExpandedUp, above compact.
    '569_medium_versions': const Size(800, 800),
    '570_medium_manager': const Size(800, 800),
    '571_medium_vm_page': const Size(800, 800),
    '577_compact_create': const Size(560, 800),
    '578_compact_diagnostics': const Size(560, 800),
    '579_compact_console': const Size(560, 800),
    '580_compact_option': const Size(560, 800),
    '585_compact_wizard': const Size(560, 800),
    // Shell chrome at non-default widths — the rail/navbar wraps
    // whatever destination the route lands on.
    '611_shell_compact_vm_page': const Size(560, 800),
    '612_shell_medium_settings': const Size(800, 800),
    '588_text200_compact_manager': const Size(560, 800),
    '589_compact_updates_dialog': const Size(560, 800),
    '590_es_compact_manager': const Size(560, 800),
    '592_hc_compact_manager': const Size(560, 800),
    '596_es_hc_compact_manager': const Size(560, 800),
    // 861/862 — es×compact and hc×compact on VmPage: the last two
    // pairwise gaps on the densest page.
    '861_es_compact_vm_page': const Size(560, 800),
    '862_hc_compact_vm_page': const Size(560, 800),
  };

  // Sample quickreport output so the System diagnostics dialog captures a
  // representative body instead of the fake backend's empty result.
  // Collections/tags prefs — the Manager groups tagged VMs under a
  // collection header whose ⋯ menu is 'Group actions'.
  final interactionPrefs = <String, Map<String, Object?>>{
    for (final id in [
      '158_collection_menu',
      '168_collection_rename',
      '169_collection_delete',
      '459_collection_collapsed',
    ])
      id: {
        'vmCollections': jsonEncode(<String>['lab']),
        'vmTags': jsonEncode(<String, List<String>>{
          'debian-12': <String>['lab:debian-12'],
        }),
      },
    // 878 — 'lab' collection with TWO members so 'Start all' flips
    // both rows; 158's single-member seed can't show the loop.
    '878_collection_start_all': {
      'vmCollections': jsonEncode(<String>['lab']),
      'vmTags': jsonEncode(<String, List<String>>{
        'debian-12': <String>['lab:debian-12'],
        'ubuntu-24.04': <String>['lab:ubuntu-24.04'],
      }),
    },
    // 476 — two derived collections ('lab', 'work') plus plain tags
    // give the tag editor five 'a'-matching options, including the
    // collection:vm forms for the single selected target.
    '476_tags_suggestions': {
      'vmTags': jsonEncode(<String, List<String>>{
        'ubuntu-24.04': <String>['lab:ubuntu-24.04', 'alpha'],
        'windows-11': <String>['work:windows-11', 'beta'],
      }),
    },
    // 1017-1019 — NotificationSettings JSON under 'vmNotifications'
    // (fromJson: enabled defaults true, absent kind = ON, mutedVms
    // is a name set). 1017 hides the whole notifications block; 1018
    // mixes three kind toggles OFF across the expanded list; 1019
    // mutes debian-12 in the Muted-machines expansion.
    '1017_settings_notif_disabled': {
      'vmNotifications': jsonEncode(<String, Object?>{'enabled': false}),
    },
    '1018_settings_notif_kinds': {
      'vmNotifications': jsonEncode(<String, Object?>{
        'enabled': true,
        'kinds': <String, bool>{
          'vmStarted': false,
          'opFailed': false,
          'lowDisk': false,
        },
      }),
    },
    '1019_settings_notif_muted_vm': {
      'vmNotifications': jsonEncode(<String, Object?>{
        'enabled': true,
        'mutedVms': <String>['debian-12'],
      }),
    },
    // 177 — the work dir must be the real staged dir so the run scan
    // finds the VM subdirs and asks the backend for their runs.
    '177_automation_reapply': {'workingDirectory': _vmDir.path},
    // 714-716 — liveThumbnails off: the autoDispose thumbnail stream
    // loops capture→decode→wait(2s) and its pending Timer can outlive
    // the tree at teardown ('Timer is still pending'). No frames are
    // ever captured under the fake backend, so pixels are unchanged.
    '714_guest_agent_run': {'liveThumbnails': false},
    '715_guest_agent_check_tools': {'liveThumbnails': false},
    '716_guest_agent_reboot': {'liveThumbnails': false},
    '718_guest_agent_power_done': {'liveThumbnails': false},
    '799_guest_agent_install_done': {'liveThumbnails': false},
    '719_es_guest_agent': {'liveThumbnails': false},
    '720_text200_guest_agent': {'liveThumbnails': false},
    '722_es_guest_write_confirm': {'liveThumbnails': false},
    '723_verify_image': {'liveThumbnails': false},
    '724_verify_image_failed': {'liveThumbnails': false},
    '725_es_verify_failed': {'liveThumbnails': false},
    '726_hc_verify_failed': {'liveThumbnails': false},
    '727_text200_verify_failed': {'liveThumbnails': false},
    '737_hc_entry_detail': {'liveThumbnails': false},
    // 323 — the work-dir provider must resolve so discoverRuns fills
    // externalRuns and the Poll button renders.
    '323_run_poll_status': {'workingDirectory': _vmDir.path},
    // 369 — the attach picker reads automationWorkDirProvider, which
    // prefers this pref over workingDirectoryProvider — a nonexistent
    // dir collapses the dropdown into the 'No VMs found' variant.
    '369_attach_no_vms': {'workingDirectory': '${_vmDir.path}/empty-pool'},
    // SSH dialog defaults the username to Platform.environment['USER']
    // — pin it so the golden does not depend on the capture host.
    '85_vm_ssh_dialog': {'sshUser_ubuntu-24.04': 'tester'},
    '249_ssh_keyring': {'sshUser_ubuntu-24.04': 'tester'},
    '250_identity_picked': {'sshUser_ubuntu-24.04': 'tester'},
    '255_ssh_config_written': {'sshUser_ubuntu-24.04': 'tester'},
    '256_ssh_test_ok': {'sshUser_ubuntu-24.04': 'tester'},
    '268_ssh_copy_cmd': {'sshUser_ubuntu-24.04': 'tester'},
    '269_ssh_test_refused': {'sshUser_ubuntu-24.04': 'tester'},
    '270_ssh_config_failed': {'sshUser_ubuntu-24.04': 'tester'},
    // PIN '1234' already set — the unlock dialog verifies against it.
    '298_vm_unlock_wrong': {'vmlock.debian-12': VmLock.hash('1234')},
    // 679 — same locked-VM seed as 298, but the golden stops at the
    // pristine dialog (no PIN typed, no 'Wrong PIN' error).
    '679_vm_unlock_dialog': {'vmlock.debian-12': VmLock.hash('1234')},
    // 881/882 — persisted Settings state: the last-check outcome feeds
    // the 'Check for updates' tile subtitle; the Remote API pair
    // pre-fills the edit dialog's endpoint/token fields.
    '881_settings_update_check_stored': {
      'lastUpdateCheck': 'Last check: 2.0.0 available',
    },
    '882_settings_remote_api_configured': {
      'quickemuApiEndpoint': '192.168.1.20:8086',
      'quickemuApiToken': 's3cr3t-t0k3n',
    },
    // 886 — persisted VM-create defaults: the settings tiles' subtitles
    // show these instead of 'Auto'.
    '886_settings_vm_defaults': {
      'vmDefaultRam': '16G',
      'vmDefaultCpuCores': '8',
      'vmDefaultDiskSize': '128G',
    },
    // 883 — advancedConfig=true exposes the 'Advanced (other keys)'
    // section; the conf's unknown keys (earlySetup) fill it.
    '883_vm_settings_advanced_extras': {'advancedConfig': true},
    // 884 — ops in-flight at last exit restore as 'interrupted'.
    // getAs<List<String>> wants raw strings, each a JSON entry.
    '884_activity_interrupted_ops': {
      'activeOperations': <String>[
        jsonEncode(<String, Object?>{
          'kind': 'clone',
          'target': 'debian-12',
          'startedAt': '2026-11-03T09:25:00',
          'completedAt': '2026-11-03T09:30:00',
          'status': 'running',
          'message': 'Cloning disk image',
        }),
        jsonEncode(<String, Object?>{
          'kind': 'download',
          'target': 'ubuntu-24.04',
          'startedAt': '2026-11-02T18:00:00',
          'completedAt': '2026-11-02T18:40:00',
          'status': 'running',
          'message': 'Downloading image',
        }),
      ],
    },
    // 885 — persisted filter restores the Failed tab, the snapshot
    // kind chip and the 'ubuntu' search text on open.
    '885_activity_filters_restored': {
      'activityFilters': jsonEncode(<String, Object?>{
        'status': 'failed',
        'kind': 'snapshot',
        'query': 'ubuntu',
      }),
    },
    // 887 — retention cap truncates history to the newest entry.
    '887_activity_capped_entries': {'activityMaxEntries': 1},
    // 889 — remembered viewer choice → 'Automatic resolves to spicy —
    // your preferred viewer' helper wording.
    '889_vm_menu_viewer_preferred': {'preferredViewer': 'spicy'},
    // 376 — the post-install 'New' tag: stored as a raw List<String>,
    // getAs<List<String>> rejects JSON strings.
    '376_manager_new_tag': {
      'newlyInstalledVms': <String>['debian-12'],
    },
    // 642/643 — same seeds as 416/376 but reached through the
    // ?status=favorite / ?status=new deep-links inside the shell.
    '642_shell_manager_favorite': {
      'vmTags': jsonEncode(<String, List<String>>{
        'debian-12': ['_favorite'],
      }),
    },
    // 649 — known tags feed the multi-target editor's suggestion
    // list; 'collection:vm' forms stay single-target only.
    '649_batch_tags_dialog': {
      'vmTags': jsonEncode(<String, List<String>>{
        'debian-12': ['lab', 'work'],
        'ubuntu-24.04': ['lab'],
      }),
    },
    // 651 — user tags render as coloured-dot chips next to the
    // catalog sell-icon chips; 'lab' matches two VMs, 'urgent' one.
    '651_manager_tag_filter_user': {
      'vmTags': jsonEncode(<String, List<String>>{
        'debian-12': ['lab', 'urgent'],
        'ubuntu-24.04': ['lab'],
        'windows-11': ['urgent'],
      }),
    },
    // 989 — same user-tag seed as 651 so the 'lab' chip exists for
    // the long-press tooltip capture.
    '989_manager_tooltip_tag_user': {
      'vmTags': jsonEncode(<String, List<String>>{
        'debian-12': ['lab', 'urgent'],
        'ubuntu-24.04': ['lab'],
        'windows-11': ['urgent'],
      }),
    },
    // 654 — 'lab' collection with ubuntu as member; dropping debian-12
    // onto the header rewrites its tags to 'lab:debian-12'.
    '654_vm_drop_group': {
      'vmCollections': jsonEncode(<String>['lab']),
      'vmTags': jsonEncode(<String, List<String>>{
        'ubuntu-24.04': ['lab:ubuntu-24.04'],
      }),
    },
    // 655/656 — same seeded collection: 655 hovers the header, 656
    // drops the grouped ubuntu onto the ungroup zone.
    '655_vm_drop_highlight': {
      'vmCollections': jsonEncode(<String>['lab']),
      'vmTags': jsonEncode(<String, List<String>>{
        'ubuntu-24.04': ['lab:ubuntu-24.04'],
      }),
    },
    '656_vm_ungroup_drop': {
      'vmCollections': jsonEncode(<String>['lab']),
      'vmTags': jsonEncode(<String, List<String>>{
        'ubuntu-24.04': ['lab:ubuntu-24.04'],
      }),
    },
    // 676 — five user tags on debian-12: the row badge cap shows
    // three chips plus a '+2' overflow label.
    '676_manager_tag_overflow': {
      'vmTags': jsonEncode(<String, List<String>>{
        'debian-12': ['alpha', 'beta', 'gamma', 'delta', 'epsilon'],
      }),
    },
    // 658/659 — nested paths: 'lab' holds debian, 'lab/prod' holds
    // ubuntu → the list renders 'lab' then an indented 'prod' header.
    '658_manager_nested_groups': {
      'vmTags': jsonEncode(<String, List<String>>{
        'debian-12': ['lab:debian-12'],
        'ubuntu-24.04': ['lab/prod:ubuntu-24.04'],
      }),
    },
    '659_vm_drop_nested': {
      'vmTags': jsonEncode(<String, List<String>>{
        'debian-12': ['lab:debian-12'],
        'ubuntu-24.04': ['lab/prod:ubuntu-24.04'],
      }),
    },
    // 660-664 — flat 'lab' group for collapse/menu/rename/delete;
    // 662 declares an empty 'archive' collection instead.
    '660_manager_group_collapsed': {
      'vmCollections': jsonEncode(<String>['lab']),
      'vmTags': jsonEncode(<String, List<String>>{
        'ubuntu-24.04': ['lab:ubuntu-24.04'],
      }),
    },
    '661_manager_group_menu': {
      'vmCollections': jsonEncode(<String>['lab']),
      'vmTags': jsonEncode(<String, List<String>>{
        'ubuntu-24.04': ['lab:ubuntu-24.04'],
      }),
    },
    '662_manager_empty_collection': {
      'vmCollections': jsonEncode(<String>['archive']),
    },
    '663_manager_rename_dialog': {
      'vmCollections': jsonEncode(<String>['lab']),
      'vmTags': jsonEncode(<String, List<String>>{
        'ubuntu-24.04': ['lab:ubuntu-24.04'],
      }),
    },
    '664_manager_delete_collection': {
      'vmCollections': jsonEncode(<String>['lab']),
      'vmTags': jsonEncode(<String, List<String>>{
        'ubuntu-24.04': ['lab:ubuntu-24.04'],
      }),
    },
    '643_shell_manager_new': {
      'newlyInstalledVms': <String>['debian-12'],
    },
    // 433 — 1 s force-stop grace so the second ('did not shut down')
    // snackbar dequeues inside the capture window.
    '433_shutdown_forced_snack': {'stopForceTimeoutSec': 1},
    // 416 — prefVmTags is `{ "vm": ["tag", …] }` JSON; the reserved
    // '_favorite' marker paints the filled star.
    '416_manager_favourites': {
      'vmTags': jsonEncode(<String, List<String>>{
        'debian-12': ['_favorite'],
      }),
    },
    // 373 — populated schedule list: one enabled entry (long command
    // exercises the ellipsis) and one disabled, 'Every {0} min'.
    '373_scheduled_populated': {
      'vmGuestSchedules': jsonEncode(<String, List<Object>>{
        'debian-12': [
          {
            'cmd': 'apt-get update && apt-get autoremove -y',
            'min': 60,
            'on': true,
          },
          {'cmd': 'fstrim -av', 'min': 1440, 'on': false},
        ],
      }),
    },
    // 843 — same populated schedule list under es.
    '843_es_scheduled_dialog': {
      'vmGuestSchedules': jsonEncode(<String, List<Object>>{
        'debian-12': [
          {
            'cmd': 'apt-get update && apt-get autoremove -y',
            'min': 60,
            'on': true,
          },
          {'cmd': 'fstrim -av', 'min': 1440, 'on': false},
        ],
      }),
    },
  };

  final interactionActionResults = <String, ProcResult>{
    // Real-looking `quickreport` output — diagnosticsReport() feeds the
    // report dialog verbatim.
    '159_settings_report': const ProcResult(0, '''
## Quickemu Report
quickemu 4.9.9 — quickget 4.9.9 — qemu 10.1.0

Host: Ubuntu 26.04.1 LTS — kernel 7.0.0-38-generic
CPU: 8 cores — KVM: /dev/kvm available
GPU: virgl render node present
Networks: 2 managed (nat0, lab0)
Virtual machines: 3 registered
''', ''),
    // 437 — a multi-line 'Checks' block containing fail-regex lines so
    // its ExpansionTile starts expanded inside the report dialog.
    '437_report_block': const ProcResult(0, '''
## Quickemu Report
quickemu 4.9.9 — quickget 4.9.9 — qemu 10.1.0

Host: Ubuntu 26.04.1 LTS — kernel 7.0.0-38-generic
CPU: 8 cores — KVM: /dev/kvm available
GPU: virgl render node present

Checks:
- swtpm: not found on PATH
- virtiofsd: error spawning helper
- chunkcheck: available
- ssh-keygen: available
''', ''),
    // 438 — reconcilePortForwards report: mixed applied/active/
    // removed/failed lines so the 'Command output' dialog shows the
    // live-forwards reconciliation surface.
    '438_apply_forwards': const ProcResult(0, '''
+ tcp 8080 -> guest 8080 (added)
= udp 53 -> guest 53 (already active)
- tcp 9090 -> guest 9090 (removed)
! tcp 7070 -> guest 7070 (failed: monitor unreachable)
''', ''),
    // 723 — chunkcheck success: 'Verification passed' on stdout.
    '723_verify_image': const ProcResult(0, 'Verification passed\n', ''),
    // 724-727 — chunkcheck failure: the error rides the stderr
    // channel and the exit code is non-zero — the dialog labels
    // both; the es/HC/text200 twins reuse the same payload.
    for (final id in [
      '724_verify_image_failed',
      '725_es_verify_failed',
      '726_hc_verify_failed',
      '727_text200_verify_failed',
    ])
      id: const ProcResult(
        1,
        '',
        'chunkcheck: RecoveryImage.dmg: chunk 3 hash mismatch\n',
      ),
    '17_system_diagnostics': const ProcResult(0, '''
Quickemu 4.9.9
Quickget 4.9.9
QEMU 10.1.0
Host: Ubuntu 26.04.1 LTS (kernel 7.0.0-38-generic)
CPU: 8 cores, KVM available
spicy 0.42 — found
ssh-keygen — found
chunkcheck — found
All checks passed.
''', ''),
    '20_vm_process_output': const ProcResult(0, '''
quickemu --vm debian-12.conf --status debian-12
- guest_os=linux
- disk_img=debian-12/disk.qcow2 (64G)
- RAM: 4G, CPU cores: 4
- Boot: efi, Network: nat
- Display: spice (port 5930)
- SSH port: 2222
VM is stopped.
''', ''),
    // 259 — same output as 20 so 'Copy output' has a payload.
    '259_output_copy': const ProcResult(0, '''
quickemu --vm debian-12.conf --status debian-12
- guest_os=linux
VM is stopped.
''', ''),
    // 183 — the powerdown dispatch succeeds so the force-stop grace
    // snackbar fires.
    // 188 — qemu-img fails inside the import pipeline → 'Error' result.
    '188_import_error': const ProcResult(
      2,
      '',
      'qemu-img: Could not convert '
          "'/tmp/qg_capture_vms/import-me.img': "
          'No space left on device',
    ),
    // 206 — `quickget --open-homepage` fails → 'Could not open
    // homepage' snackbar (exit-0 would launch a real browser).
    '206_os_homepage_fail': const ProcResult(1, '', 'no browser'),
    // 209 — exit 0 → 'Opened homepage for {0}' snackbar.
    '209_os_homepage_ok': const ProcResult(0, '', ''),
    // 210 — `quickget --show` returns release info → the shared
    // process-output dialog shows it so 'Copy output' is real.
    '210_os_output_copy_snack': const ProcResult(0, '''
alpine v3.20 — edge release
  mirror: https://dl-cdn.alpinelinux.org/alpine/v3.20/releases/x86_64/
  iso: alpine-virt-3.20.3-x86_64.iso (~60 MB)
  sha256: verified against Alpine release keys
''', ''),
    // 315 — check-json exits non-zero with a 'fail' probe row so the
    // download pre-flight surfaces its reason.
    '315_image_unavailable': const ProcResult(
      1,
      '{"data":{"results":[{"os":"ubuntu","release":"24.04",'
          '"edition":"desktop","arch":"amd64","status":"fail",'
          '"url":"https://releases.ubuntu.com/24.04/ubuntu-24.04-desktop-amd64.iso",'
          '"reason":"404 Not Found","integrity":"sha256"}]}}',
      '',
    ),
    // 444 — `quickget --variants ubuntu` matrix: 24.04 fully
    // available (no badge), 25.04 gated everywhere → 'Unavailable',
    // 25.10 arm64-only → 'arm64 only' chip.
    '444_version_availability': const ProcResult(
      0,
      '{"data":{"variants":['
          '{"os":"ubuntu","release":"24.04","edition":"desktop",'
          '"arch":"amd64","available":true,"reason":"","tags":[]},'
          '{"os":"ubuntu","release":"24.04","edition":"desktop",'
          '"arch":"arm64","available":true,"reason":"","tags":[]},'
          '{"os":"ubuntu","release":"25.04","edition":"desktop",'
          '"arch":"amd64","available":false,"reason":"not available '
          'for amd64","tags":[]}, '
          '{"os":"ubuntu","release":"25.04","edition":"desktop",'
          '"arch":"arm64","available":false,"reason":"edition '
          'desktop does not exist for 25.04","tags":[]}, '
          '{"os":"ubuntu","release":"25.10","edition":"desktop",'
          '"arch":"arm64","available":true,"reason":"","tags":[]},'
          '{"os":"ubuntu","release":"25.10","edition":"desktop",'
          '"arch":"amd64","available":false,'
          '"reason":"not available for amd64","tags":[]}]}}',
      '',
    ),
    // 796 — `quickget --url ubuntu`: the download-URL listing the OS-row
    // 'Show download URLs' action renders in the shared output dialog.
    '796_os_download_urls': const ProcResult(0, '''
ubuntu 24.04 LTS
  desktop amd64: https://releases.ubuntu.com/24.04/ubuntu-24.04-desktop-amd64.iso
  server amd64: https://releases.ubuntu.com/24.04/ubuntu-24.04-live-server-amd64.iso
ubuntu 24.04.3 LTS
  desktop amd64: https://releases.ubuntu.com/24.04.3/ubuntu-24.04.3-desktop-amd64.iso
''', ''),
    // 797 — `quickget --update ubuntu`: catalogue-refresh summary.
    '797_os_check_updates': const ProcResult(0, '''
ubuntu: catalogue refreshed
  + ubuntu 24.04.3 LTS (desktop, server)
  ~ ubuntu 25.04 LTS metadata updated
  312 entries total
''', ''),
  };

  // Structured-contract replies for interactions whose action flows
  // through runVmJson — 'Check VM' sends the `doctor` command and the
  // output dialog projects `data.reply` as its body.
  final interactionJsonResponses = <String, Map<String, Map<String, dynamic>>>{
    // 665 — powerdown reply for the delayed batch stop (resolves after
    // the golden frame; keeps the op out of the failure path).
    '665_batch_busy': {
      'powerdown': {'message': 'Shutdown signal sent to ubuntu-24.04.'},
    },
    // 672 — StopVm issues runVmJson 'kill'; a structured reply keeps
    // the force-stop on the success path (row → stopped).
    '672_force_stop_done': {
      'kill': {'message': 'debian-12 stopped.'},
    },
    // 975 — a real delete-plan payload spanning all four _planKind
    // buckets: .conf→Configuration, .qcow2→Disk, OVMF_VARS→Firmware,
    // anything else→Other files. The .qcow2 path is the real fixture
    // file so _deletePlanSize still reports a freed-bytes line.
    '975_vm_delete_plan_kinds': {
      'delete-plan': {
        'files': [
          'debian-12.conf',
          'debian-12/disk.qcow2',
          'debian-12/OVMF_VARS.fd',
          'debian-12/ssh-keys.txt',
        ],
        'planId': 'plan-debian-12-0001',
      },
    },
    // 892 — plugin run's structured reply → process-output body.
    '892_diag_plugin_output': {
      'plugin': {'reply': 'screen turned off\n'},
    },
    '20_vm_process_output': {
      'doctor': {
        'reply': '''
quickemu --vm debian-12.conf --status debian-12
- guest_os=linux
- disk_img=debian-12/disk.qcow2 (64G)
- RAM: 4G, CPU cores: 4
- Boot: efi, Network: nat
- Display: spice (port 5930)
- SSH port: 2222
VM is stopped.
''',
      },
    },
    // 521-524 — ProcessOutputDialog bodies projected from `data.reply`.
    // suspend-ram and wake share the `monitor-cmd` command name; each
    // capture gets its own reply text.
    '521_wake_on_lan': {
      'wol': {
        'reply': '''
Magic packet sent to 52:54:00:de:12:34 on qebrm0 (broadcast :9).
The guest should power on within a few seconds.
''',
      },
    },
    '522_suspend_ram_output': {
      'monitor-cmd': {
        'reply': '''
QEMU monitor accepted system_suspend.
Guest enters S3 sleep — RAM stays live; use Wake from guest sleep to resume.
''',
      },
    },
    '523_wake_guest_output': {
      'monitor-cmd': {
        'reply': '''
QEMU monitor accepted system_wakeup.
Guest resumed from S3 sleep.
''',
      },
    },
    '524_shortcut_output': {
      'shortcut': {
        'reply': '''
Created ~/Desktop/Quickemu/debian-12.desktop
It launches the VM with its saved configuration.
''',
      },
    },
    // 800-802 — the remaining menu verbs routed through runVmJson:
    // send-keys (CAD), suspend (--suspend to disk) and start
    // (--offline). Same data.reply → ProcessOutputDialog projection.
    '800_vm_send_cad': {
      'send-keys': {
        'reply': '''
Sent ctrl-alt-delete to debian-12 via the QEMU monitor.
The guest should respond within a few seconds.
''',
      },
    },
    '801_vm_suspend_disk': {
      'suspend': {
        'reply': '''
VM state saved to debian-12.mem (4.2 GiB).
debian-12 suspended to disk — start it again to continue.
''',
      },
    },
    '802_vm_start_offline': {
      'start': {
        'reply': '''
Starting debian-12 in offline mode (no network).
The guest should power on within a few seconds.
''',
      },
    },
    // 874 — `--screenshot` dumps the framebuffer to <vm>-*.ppm.
    '874_vm_menu_screenshot': {
      'screenshot': {
        'reply': '''
Screenshot saved: /home/tester/vms/debian-12/debian-12-20261126-205901.ppm
(1920x1080, 6.2 MiB)
''',
      },
    },
    // 877 — same verb via the VmPage header button.
    '877_vm_page_header_screenshot': {
      'screenshot': {
        'reply': '''
Screenshot saved: /home/tester/vms/ubuntu-24.04/ubuntu-24.04-20261126-211203.ppm
(1920x1080, 6.2 MiB)
''',
      },
    },
    // 803-819 — VmPage Advanced-menu verbs. The command name is the
    // first `--flag` after --vm (vm_page._run projects it onto
    // runVmJson); each reply lands verbatim in the output dialog.
    '803_vm_restart_output': {
      'restart': {
        'reply': '''
Restarting ubuntu-24.04…
The guest should power on within a few seconds.
''',
      },
    },
    '804_vm_kill_output': {
      'kill': {
        'reply': 'ubuntu-24.04 stopped (SIGKILL sent to the QEMU process).\n',
      },
    },
    '805_vm_status_quo_output': {
      'status-quo': {
        'reply': '''
Live state saved into ubuntu-24.04.conf.
Resume later with: quickemu --vm ubuntu-24.04.conf --resume
''',
      },
    },
    '806_vm_viewer_output': {
      'viewer': {
        'reply': 'Display viewer launched for ubuntu-24.04 (spice).\n',
      },
    },
    '807_vm_vnc_output': {
      'vnc': {
        'reply':
            'VNC viewer launched — ubuntu-24.04 display on 127.0.0.1:5900.\n',
      },
    },
    '808_vm_spice_output': {
      'spice-console': {'reply': 'SPICE console launched for ubuntu-24.04.\n'},
    },
    '809_vm_fullscreen_output': {
      'fullscreen': {'reply': 'Fullscreen viewer launched for ubuntu-24.04.\n'},
    },
    '810_vm_publicdir_output': {
      'publicdir': {
        'reply':
            'public_dir toggled for ubuntu-24.04 — applies on next launch.\n',
      },
    },
    '811_vm_ignore_msrs_output': {
      'ignore-msrs': {
        'reply': 'KVM: ignored invalid MSR exits for this launch only.\n',
      },
    },
    '812_vm_ignore_msrs_always_output': {
      'ignore-msrs-always': {
        'reply': 'ignore_msrs="true" written to ubuntu-24.04.conf — applies to every launch.\n',
      },
    },
    '814_vm_create_disk_output': {
      'create-disk': {
        'reply': 'Created ubuntu-24.04-extra.qcow2 (20 GiB, qcow2).\n',
      },
    },
    '815_vm_disk_resize_commit_output': {
      'disk-resize-commit': {
        'reply':
            'Disk resize committed — ubuntu-24.04/disk.qcow2 is now 80 GiB.\n',
      },
    },
    '816_vm_autostart_output': {
      'autostart': {'reply': 'Autostart enabled for ubuntu-24.04.\n'},
    },
    '817_vm_doctor_fix_output': {
      'doctor': {
        'reply': '''
doctor --fix: 2 repairs applied to ubuntu-24.04.conf.
  + cpu_cores normalized to "2"
  + display set to "spice"
Config check passed — no remaining issues.
''',
      },
    },
    '818_vm_trash_output': {
      'trash': {
        'reply': 'ubuntu-24.04 moved to trash (~/.local/share/Trash).\n',
      },
    },
    '819_vm_backup_output': {
      'backup': {
        'reply': 'Backup written to ubuntu-24.04.backup-20261124.tar.zst (1.2 GiB).\n',
      },
    },
    // 820-822 — the argument-taking verbs: command = first --flag,
    // the typed value rides the args (not the command name).
    '820_vm_send_keys_output': {
      'send-keys': {'reply': 'Sent keys "ctrl-alt-delete" to ubuntu-24.04.\n'},
    },
    '821_vm_type_text_output': {
      'type': {'reply': 'Typed 6 characters into ubuntu-24.04.\n'},
    },
    '822_vm_snapshot_info_output': {
      'snapshot-info': {
        'reply': '''
Snapshot "pre-upgrade":
  created: 2026-11-20 14:32
  size: 12.4 GiB
  state: paused
''',
      },
    },
    '560_shortcut_delete_output': {
      'shortcut-delete': {
        'reply': '''
Removed ~/Desktop/Quickemu/debian-12.desktop
The VM can still be launched from Quickgui.
''',
      },
    },
    // _cdMedia issues 'info block' then 'eject -f <dev>'/'change <dev>
    // <iso>' — both are monitor-cmd calls sharing one reply; the
    // device-name line (real QEMU shape — genuine info block output
    // never carries a cdrom word) lets the parser pick the drive id.
    '561_eject_cd_output': {
      'monitor-cmd': {
        'reply': '''
ide1-cd0 (#block392): /mnt/isos/debian-12.iso (raw, read-only)
    Attached to:      /machine/peripheral-anon/device[1]
    Removable device: not locked, tray closed
eject: ok
''',
      },
    },
    '562_replace_cd_output': {
      'monitor-cmd': {
        'reply': '''
ide1-cd0 (#block392): /mnt/isos/debian-12.iso (raw, read-only)
    Attached to:      /machine/peripheral-anon/device[1]
    Removable device: not locked, tray closed
change ide1-cd0 (/mnt/isos/debian-12.iso): ok
''',
      },
    },
    // 183 — `runVmAction` only reports success through the structured
    // envelope: an empty data payload gives ProcResult(0,'','') so the
    // process-output dialog stays out and the force-stop grace
    // snackbar is the surface captured.
    '183_shutdown_grace_snack': {
      'monitor-cmd': const <String, dynamic>{},
      'kill': const <String, dynamic>{},
    },
    // 433 — same clean envelopes so the auto-force `kill` resolves
    // silently behind the snackbar.
    '433_shutdown_forced_snack': {
      'monitor-cmd': const <String, dynamic>{},
      'kill': const <String, dynamic>{},
    },
    // 204 — luks-rekey succeeds → 'Disk key rotated.' snackbar.
    '204_security_rotated_snack': {'luks-rekey': const <String, dynamic>{}},
    // 259 — same doctor reply as 20 so the copy button has output.
    '259_output_copy': {
      'doctor': {
        'reply': '''
quickemu --vm debian-12.conf --status debian-12
- guest_os=linux
VM is stopped.
''',
      },
    },
    // 742-744 — Disks tab maintenance commands. The real quickemu-vm
    // envelopes are flat data maps (no reply/message), so the dialog
    // body is their compact-JSON projection.
    '742_disks_compact_output': {
      'disk-compact': {'compacted': 'ubuntu-24.04/disk.qcow2'},
    },
    '743_disks_check_output': {
      'disk-check': {
        'disk': 'ubuntu-24.04/disk.qcow2',
        'repair': false,
        'healthy': true,
        'report': {'format': 'qcow2', 'check-errors': 0},
      },
    },
    '744_disks_repair_output': {
      'disk-repair': {
        'disk': 'ubuntu-24.04/disk.qcow2',
        'repair': true,
        'healthy': true,
        'report': {'format': 'qcow2', 'check-errors': 0, 'repaired': 1},
      },
    },
    // 755 — plugin dispatch answers a reply payload; the args dialog's
    // '--once' lands in argv but the envelope only carries the output.
    '755_plugin_run_output': {
      'plugin': {
        'reply': '''
quickemu-plugin-screenoff --once
outputs disabled for 5 s
''',
      },
    },
    // 266 — `quickemu --import` answers an empty success envelope.
    '266_drop_imported': {'import': const <String, dynamic>{}},
    // 202 — same doctor reply as 20 so the output dialog has a body to
    // copy.
    '202_output_copy_snack': {
      'doctor': {
        'reply': '''
quickemu --vm debian-12.conf --status debian-12
- guest_os=linux
- disk_img=debian-12/disk.qcow2 (64G)
VM is stopped.
''',
      },
    },
  };

  /// Per-capture release-check outcomes fed to the pinned
  /// latestReleaseProvider default — 287 answers a 'connection'
  /// failure so the dialog paints the error body + Retry.
  final interactionReleaseChecks =
      <String, Future<ReleaseCheck> Function({bool includePrerelease})>{
        '287_update_check_error': ({bool includePrerelease = false}) async => (
          version: '',
          errorKind: 'connection',
          errorDetail: 'SocketException: connection refused',
          notes: '',
          assets: const <ReleaseAsset>[],
          prerelease: false,
        ),
        // 967-972 — one seeded errorKind per remaining
        // _updateErrorText arm; errorDetail mirrors what the real
        // classifier attaches so the SelectableText line stays honest.
        '967_update_error_timeout': ({bool includePrerelease = false}) async =>
            (
              version: '',
              errorKind: 'timeout',
              errorDetail: 'The request exceeded the 10s deadline',
              notes: '',
              assets: const <ReleaseAsset>[],
              prerelease: false,
            ),
        '968_update_error_tls': ({bool includePrerelease = false}) async => (
          version: '',
          errorKind: 'tls',
          errorDetail: 'HandshakeException: CERTIFICATE_VERIFY_FAILED',
          notes: '',
          assets: const <ReleaseAsset>[],
          prerelease: false,
        ),
        '969_update_error_service': ({bool includePrerelease = false}) async =>
            (
              version: '',
              errorKind: 'service',
              errorDetail: 'HTTP 503 from api.github.com',
              notes: '',
              assets: const <ReleaseAsset>[],
              prerelease: false,
            ),
        '970_update_error_rejected': ({bool includePrerelease = false}) async =>
            (
              version: '',
              errorKind: 'rejected',
              errorDetail: 'HTTP 403 — API rate limit exceeded',
              notes: '',
              assets: const <ReleaseAsset>[],
              prerelease: false,
            ),
        '971_update_error_response': ({bool includePrerelease = false}) async =>
            (
              version: '',
              errorKind: 'response',
              errorDetail: 'Release payload had no tag_name field',
              notes: '',
              assets: const <ReleaseAsset>[],
              prerelease: false,
            ),
        '972_update_error_unknown': ({bool includePrerelease = false}) async =>
            (
              version: '',
              errorKind: 'unknown',
              errorDetail: 'FormatException: Unexpected character',
              notes: '',
              assets: const <ReleaseAsset>[],
              prerelease: false,
            ),
        // 973 — update-available with a portable-channel .zip asset so
        // 'Download update' proceeds past pickAssetForChannel into the
        // real (test-mocked) download path.
        '973_update_download_failed': _updateDownloadSeed,
        // 984/985 — same update-available fixture as 973; the
        // interaction's scoped HttpOverrides.global picks the arm.
        '984_update_download_mismatch': _updateDownloadSeed,
        '985_update_download_connection': _updateDownloadSeed,
        // Never completes (no pending Timer — Future.delayed would
        // trip FakeAsync's end-of-test invariant) — pins the spinner.
        '536_updates_checking': ({bool includePrerelease = false}) =>
            Completer<ReleaseCheck>().future,
        // Stable answers a release; Beta answers a prerelease so the
        // '(beta)' label only appears after the segment switch.
        '537_updates_beta': ({bool includePrerelease = false}) async => (
          version: includePrerelease ? '99.0.0-beta.2' : '99.0.0',
          errorKind: null,
          errorDetail: null,
          notes: includePrerelease ? 'Beta channel notes.' : '',
          assets: const <ReleaseAsset>[],
          prerelease: includePrerelease,
        ),
      };

  /// Per-capture UI locale — the gettext delegate serves the matching
  /// preloaded .po (en/es); everything else stays English.
  final interactionLocales = <String, Locale>{
    '725_es_verify_failed': const Locale('es'),
    '729_es_settings_load_failed': const Locale('es'),
    '731_es_vmpage_not_found': const Locale('es'),
    '733_es_activity_op_detail': const Locale('es'),
    '736_es_op_output': const Locale('es'),
    '741_es_entry_detail': const Locale('es'),
    '752_es_diag_skew_min_version': const Locale('es'),
    '542_es_manager': const Locale('es'),
    '543_es_vm_page': const Locale('es'),
    '544_es_settings': const Locale('es'),
    '587_es_updates': const Locale('es'),
    '590_es_compact_manager': const Locale('es'),
    '591_es_text200_manager': const Locale('es'),
    '593_es_hc_manager': const Locale('es'),
    '596_es_hc_compact_manager': const Locale('es'),
    '551_es_delete_dialog': const Locale('es'),
    '552_es_security': const Locale('es'),
    '610_shell_es_dashboard': const Locale('es'),
    '618_shell_es_vm_page': const Locale('es'),
    // 687-689 — es on the post-sweep surfaces.
    '687_es_batch_review': const Locale('es'),
    '688_es_snapshots_tree': const Locale('es'),
    '689_es_guest_files': const Locale('es'),
    // 693-695 — es on Activity, Automation and the OS catalogue.
    '693_es_activity': const Locale('es'),
    '694_es_automation': const Locale('es'),
    '695_es_catalog': const Locale('es'),
    '696_es_diagnostics': const Locale('es'),
    '697_es_create': const Locale('es'),
    '698_es_wizard': const Locale('es'),
    // 719 — the guest-agent dialog's full button row translated
    // (Agente de invitado…, Información, Estado de congelación, …).
    '719_es_guest_agent': const Locale('es'),
    '722_es_guest_write_confirm': const Locale('es'),
    // 830/831 — es on the newest dense surfaces: the grouped Advanced
    // menu and the problem-report step-1 dialog.
    '830_es_vm_advanced_menu': const Locale('es'),
    '831_es_problem_review': const Locale('es'),
    // 834/835/838 — es on VmPage tabs and the metadata dialog.
    '834_es_vm_page_disks': const Locale('es'),
    '835_es_vm_page_network': const Locale('es'),
    '838_es_catalog_metadata': const Locale('es'),
    // 839-843 — es on the dense Manager/VmPage dialogs.
    '839_es_config_editor': const Locale('es'),
    '840_es_ssh_dialog': const Locale('es'),
    '841_es_clone_dialog': const Locale('es'),
    '842_es_notes_dialog': const Locale('es'),
    '843_es_scheduled_dialog': const Locale('es'),
    // 845/847 — es on the console toolbar and the snapshot rename
    // dialog (round-3 sweep).
    '845_es_vm_console': const Locale('es'),
    '847_es_snapshot_rename': const Locale('es'),
    // 849-852 — es on the four remaining VmPage tabs.
    '849_es_vm_page_console': const Locale('es'),
    '850_es_vm_page_operations': const Locale('es'),
    '851_es_vm_page_logs': const Locale('es'),
    '852_es_vm_page_hardware': const Locale('es'),
    // 857-863 — closing axis-intersection sweep: es pairs/triples on
    // Manager and VmPage.
    '857_es_hc_text200_manager': const Locale('es'),
    '858_es_hc_vm_page': const Locale('es'),
    '859_es_text200_vm_page': const Locale('es'),
    '861_es_compact_vm_page': const Locale('es'),
    '863_es_hc_text200_vm_page': const Locale('es'),
  };

  /// Per-capture text scale — opt-in 200% variants for modal surfaces
  /// the pages-only `_text200` sweep never reaches.
  final interactionTextScales = <String, double>{
    '545_text200_security': 2.0,
    '546_text200_shortcuts': 2.0,
    '547_text200_snapshot_delete': 2.0,
    '548_text200_vm_settings': 2.0,
    '549_text200_updates': 2.0,
    '550_text200_vm_menu': 2.0,
    '574_text160_manager': 1.6,
    '575_text160_vm_page': 1.6,
    '576_text160_settings': 1.6,
    '581_text140_manager': 1.4,
    // 617 — extended rail labels at max scale: fixed-width rail vs
    // 200% text is a real overflow stress the bare captures never see.
    '617_shell_text200_manager': 2.0,
    // 681-683 — text200 stress on the post-sweep surfaces: the 9-button
    // batch toolbar, the per-VM review dialog and the snapshot tree.
    '681_text200_selection_toolbar': 2.0,
    '682_text200_batch_review': 2.0,
    '683_text200_snapshots_tree': 2.0,
    '684_text200_guest_files': 2.0,
    '685_text200_activity_filters': 2.0,
    '701_text200_vmpage_overview': 2.0,
    '702_text200_hw_tab': 2.0,
    '703_text200_network_tab': 2.0,
    '704_text200_disks_tab': 2.0,
    '705_text200_logs_tab': 2.0,
    '706_text200_console_tab': 2.0,
    '707_text200_operations_tab': 2.0,
    '720_text200_guest_agent': 2.0,
    '721_text200_stats_chips': 2.0,
    '727_text200_verify_failed': 2.0,
    '738_text200_op_output': 2.0,
    '740_text200_activity_detail': 2.0,
    '588_text200_compact_manager': 2.0,
    '591_es_text200_manager': 2.0,
    '594_hc_text200_security': 2.0,
    '595_text200_manager_menu': 2.0,
    // 832 — 200 % on the problem-report step-1 dialog: four-button
    // action row + scrollable sanitised preview.
    '832_text200_problem_review': 2.0,
    // 846/848 — 200 % on the raw conf editor and the SSH connect
    // form (round-3 sweep).
    '846_text200_config_editor': 2.0,
    '848_text200_ssh_dialog': 2.0,
    // 857-863 — closing axis-intersection sweep: text200 pairs/triples.
    '857_es_hc_text200_manager': 2.0,
    '859_es_text200_vm_page': 2.0,
    '860_hc_text200_vm_page': 2.0,
    '863_es_hc_text200_vm_page': 2.0,
  };

  /// `automationAvailableProvider` outcomes per capture — 308 pins
  /// false so the page paints the quickprovision-missing EmptyState.
  final interactionAutomationAvailable = <String, bool>{
    '308_provision_unavailable': false,
  };

  /// Per-capture OS catalogues — 316 needs a macOS entry that the
  /// shared _captureOsList deliberately lacks.
  final interactionCatalogue = <String, List<OperatingSystem>>{
    // 435 — the first row carries artifact metadata so 'Catalogue
    // metadata' renders its per-release ExpansionTiles.
    '435_catalog_artifact': [
      OperatingSystem('Ubuntu', 'ubuntu')
        ..versions = [Version('24.04')..options.add(Option('desktop', 'qemu'))]
        ..metadata = CatalogSystemMetadata(
          family: osFamilyFor('ubuntu'),
          artifacts: [
            const CatalogArtifactMetadata(
              release: '24.04',
              edition: 'desktop',
              architecture: 'amd64',
              format: 'iso',
              downloadBytes: 5900000000,
              requirements: SystemRequirements(
                minimumRamMiB: 4096,
                recommendedRamMiB: 8192,
                minimumDiskGiB: 25,
              ),
            ),
            const CatalogArtifactMetadata(
              release: '24.04',
              edition: 'server',
              architecture: 'amd64',
            ),
          ],
        ),
      _captureOs,
    ],
    // 785/786/838 — populated catalogue metadata (claims, ranking,
    // artifacts); the fixture lives in _catalogMetadataRich() so the
    // es variant reuses it without sharing mutable OS objects.
    '785_catalog_metadata_rich': _catalogMetadataRich(),
    // 991-996 — catalogTagLabel bulk coverage: the dense fixture
    // claims every non-execution arm id so the metadata dialog's
    // per-category joined lists render ~510 distinct labels; the
    // edge fixture keeps the 4 ids the satisfied-tag pruning would
    // otherwise hide; the exec fixture surfaces the 25
    // execution-tag arms via artifact test supportedTags.
    '991_catalog_tags_dense': _catalogTagLabelsOs(),
    '992_catalog_tags_edge': _catalogTagLabelsEdgeOs(),
    '993_catalog_exec_tags': _catalogExecTagsOs(),
    '994_catalog_tags_dense': _catalogTagLabelsOs(),
    '995_catalog_tags_dense': _catalogTagLabelsOs(),
    '996_catalog_tags_dense': _catalogTagLabelsOs(),
    '997_catalog_tags_dense': _catalogTagLabelsOs(),
    '998_catalog_tags_dense': _catalogTagLabelsOs(),
    '999_catalog_tags_dense': _catalogTagLabelsOs(),
    '786_catalog_metadata_artifact': [
      OperatingSystem('Ubuntu', 'ubuntu')
        ..versions = [
          Version('24.04')..options.add(Option('desktop', 'qemu')),
          Version('24.04')..options.add(Option('server', 'qemu')),
        ]
        ..metadata = CatalogSystemMetadata(
          family: osFamilyFor('ubuntu'),
          artifacts: [
            CatalogArtifactMetadata(
              release: '24.04',
              edition: 'desktop',
              architecture: 'amd64',
              format: 'iso',
              language: 'en',
              downloadBytes: 5900000000,
              checksum: 'sha256:9f2a1c…e7b4',
              downloadUrl: Uri.parse(
                'https://releases.ubuntu.com/24.04/ubuntu-24.04-desktop-amd64.iso',
              ),
              publishedAt: DateTime(2026, 4),
              requirements: const SystemRequirements(
                minimumRamMiB: 4096,
                recommendedRamMiB: 8192,
                minimumDiskGiB: 25,
                recommendedDiskGiB: 50,
                minimumCpuCores: 2,
                requiresUefi: true,
                requiresTpm: false,
              ),
            ),
            const CatalogArtifactMetadata(
              release: '24.04',
              edition: 'server',
              architecture: 'amd64',
            ),
          ],
        ),
      _captureOs,
    ],
    '316_macos_cpu_missing': [
      OperatingSystem('macOS', 'macos')
        ..versions = [Version('15')..options.add(Option('desktop', 'qemu'))],
      _captureOs,
    ],
    // 451 — a three-OS catalogue whose only 'debian' hit is the Debian
    // row: the shared list's Ubuntu carries a 'Debian-based'
    // description that would also match the needle.
    '451_os_search_match': [
      OperatingSystem('Ubuntu', 'ubuntu')
        ..versions = [Version('24.04')..options.add(Option('desktop', 'qemu'))],
      OperatingSystem('Debian', 'debian')
        ..versions = [Version('13')..options.add(Option('desktop', 'qemu'))],
      OperatingSystem('Windows 11', 'windows')
        ..versions = [Version('11')..options.add(Option('desktop', 'qemu'))],
    ],
    // 515 — a curator (museum) edition: the option's detail map feeds
    // MuseumMetadataCard inside the customize dialog.
    '515_museum_card': [
      OperatingSystem('Windows 95', 'win95')
        ..versions = [
          Version('OSR2')
            ..options.add(
              Option(
                'cd',
                'qemu',
                detail: const {
                  'name': 'Windows 95 OSR2',
                  'version': '4.00.950',
                  'release_date': '1996-08-15',
                  'size': 540000000,
                  'boot_script': 'windows',
                  'ui_types': 'gui',
                  'orig_source_url': 'https://archive.org/details/win95osr2',
                  'deb_shots': 3,
                  'screenshots': ['shot-1.png', 'shot-2.png'],
                  'os': {'name': 'Windows 95'},
                },
              ),
            ),
        ],
    ],
    // 838 — es variant of 785: same populated metadata, translated
    // claims/artifact chrome.
    '838_es_catalog_metadata': _catalogMetadataRich(),
  };

  /// Captures rendered under AppTheme.highContrast — the B/W
  /// accessibility theme app.dart selects from prefHighContrast.
  final interactionHighContrast = <String>{
    '532_hc_manager',
    '533_hc_security',
    '582_hc_vm_page',
    '583_hc_settings',
    '584_hc_delete_dialog',
    '586_hc_dashboard',
    '592_hc_compact_manager',
    '593_es_hc_manager',
    '594_hc_text200_security',
    '596_es_hc_compact_manager',
    '597_hc_activity',
    '598_hc_automation',
    '609_shell_hc_manager',
    // 690-692 — HC on the post-sweep surfaces.
    '690_hc_guest_files',
    '691_hc_batch_review',
    '692_hc_snapshots_tree',
    '699_hc_diagnostics',
    '700_hc_catalog',
    '726_hc_verify_failed',
    '737_hc_entry_detail',
    '739_hc_activity_detail',
    // 833 — B/W palette on the warn-level VomProbeTile verdict.
    '833_hc_boot_test_warn',
    // 836 — B/W palette on the console page chrome.
    '836_hc_vm_console',
    // 844 — B/W palette on the populated metrics card: threshold
    // chips and series colours flatten to icons/labels.
    '844_hc_monitor_metrics',
    // 853-856 — B/W palette on the colour-carrying VmPage tabs
    // (Operations state glyphs, Console port/address rows, Logs
    // status chips) and the standalone VmSettingsPage.
    '853_hc_vm_page_operations',
    '854_hc_vm_page_console',
    '855_hc_vm_page_logs',
    '856_hc_vm_settings',
    // 857-863 — closing axis-intersection sweep: hc pairs/triples.
    '857_es_hc_text200_manager',
    '858_es_hc_vm_page',
    '860_hc_text200_vm_page',
    '862_hc_compact_vm_page',
    '863_es_hc_text200_vm_page',
  };

  /// Captures whose tile reads `.vom-probe.json` — the real provider's
  /// async file IO never resolves inside the fake-async zone, so the
  /// sync-read twin is swapped in for these.
  final interactionSyncVmProbe = <String>{
    '325_boot_test_badge',
    '823_boot_test_info',
    '824_boot_test_warn',
    '825_boot_test_bad',
    '833_hc_boot_test_warn',
    '956_boot_test_inconclusive',
    '957_boot_test_qemu_error',
    '958_boot_test_shutdown',
    '959_boot_test_no_media',
    '960_boot_test_not_downloaded',
    '961_boot_test_unrecognized',
    // The real vmProbeReportProvider does async file IO that never
    // resolves in the fake-async zone — the sync-read twin below.
    '386_manager_probe_badge',
  };

  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    for (final e in pages.entries) {
      testWidgets('${e.key} ($theme)', (t) async {
        await _capture(
          t,
          _app(home: e.value, dark: dark),
          '${e.key}_$theme',
          interact: pageActions[e.key],
        );
      });
    }
    for (final e in interactions.entries) {
      testWidgets('${e.key} ($theme)', (t) async {
        interactionEarlySetup[e.key]?.call();
        await _capture(
          t,
          _app(
            home: interactionHosts[e.key] ?? const SizedBox(),
            dark: dark,
            actionResult: interactionActionResults[e.key],
            jsonResponses: interactionJsonResponses[e.key],
            probe:
                interactionProbes[e.key] ??
                (interactionRunningVms.containsKey(e.key)
                    ? (FakeHostProbe()
                        ..tools.add('spicy')
                        ..terminal = 'xterm'
                        ..alivePids = {runningPid}
                        // The seeded .ports publishes ssh,2222 — the
                        // connect button probes the port before opening
                        // the dialog.
                        ..sshPorts = {2222})
                    : null),
            runningVm: interactionRunningVms[e.key],
            emptyLibrary: interactionEmptyLibrary.contains(e.key),
            trashItems: interactionTrash[e.key],
            automation: interactionAutomation[e.key],
            guestExec: interactionGuestExec[e.key],
            offlineTools: interactionOfflineTools.contains(e.key),
            snapshots: interactionSnapshots[e.key],
            extraPool: interactionExtraPool[e.key],
            prefs: interactionPrefs[e.key],
            jsonErrors: interactionJsonErrors[e.key],
            downloadProc: e.key == '207_download_started',
            preflight: interactionPreflight[e.key],
            secrets: interactionSecretStores[e.key],
            backendSetup: interactionBackendSetup[e.key],
            router: interactionRouters[e.key]?.call(),
            workingDir: interactionWorkingDirs[e.key],
            releaseCheck: interactionReleaseChecks[e.key],
            automationAvailable: interactionAutomationAvailable[e.key] ?? true,
            catalogue: interactionCatalogue[e.key],
            catalogueError: e.key == '346_os_catalogue_error'
                ? StateError('quickget not found on PATH')
                : null,
            libraryError:
                e.key == '371_dashboard_load_error' ||
                    e.key == '620_shell_library_error'
                ? StateError('pool listing denied')
                : null,
            diagnosticsError:
                e.key == '427_diagnostics_error' ||
                    e.key == '621_shell_diagnostics_error'
                ? 'quickreport crashed'
                : null,
            syncVmProbe: interactionSyncVmProbe.contains(e.key),
            machines: interactionMachines[e.key],
            apiDiscovery: interactionApiDiscoveries[e.key],
            realCapabilityManifest: interactionManifestSkew.contains(e.key),
            highContrast: interactionHighContrast.contains(e.key),
            locale: interactionLocales[e.key],
          ),
          '${e.key}_$theme',
          interact: e.value,
          runningVm: interactionRunningVms[e.key],
          size: interactionSizes[e.key],
          textScale: interactionTextScales[e.key],
          keepSnackBar: interactionSnackbar.contains(e.key),
          deadPidVms: interactionDeadPids[e.key],
          filePicker: interactionFilePickers[e.key]?.call(),
          vncServer: interactionVnc[e.key]?.call(),
          ffmpegStub: interactionFfmpegStub.contains(e.key),
        );
      });
    }
  }

  // QGUI-X-001 robustness pass: every page is additionally captured at
  // the minimum supported window (1024x600, both themes) and at 200 %
  // text scale — the two conditions that most often reveal overflow.
  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    for (final e in pages.entries) {
      testWidgets('${e.key}_1024x600 ($theme)', (t) async {
        await _capture(
          t,
          _app(home: e.value, dark: dark),
          '${e.key}_1024x600_$theme',
          size: const Size(1024, 600),
        );
      });
    }
  }
  for (final e in pages.entries) {
    testWidgets('${e.key}_text200 (light)', (t) async {
      await _capture(
        t,
        _app(home: e.value, dark: false),
        '${e.key}_text200_light',
        textScale: 2.0,
      );
    });
  }
}
