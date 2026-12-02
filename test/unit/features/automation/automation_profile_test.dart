import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';

void main() {
  group('AutomationProfile.toToml', () {
    test('emits required sections and defaults', () {
      const p = AutomationProfile(
        os: 'debian-cloud',
        release: '12',
        name: 'debian-dev',
        hostname: 'debian-dev',
        packages: ['git', 'curl'],
        services: ['qemu-guest-agent'],
        checks: [
          AutomationCheck(name: 'ssh-alive', run: 'true'),
          AutomationCheck(
            name: 'hostname',
            run: 'hostname',
            expect: 'debian-dev',
          ),
        ],
      );
      final toml = p.toToml();
      expect(toml, contains('[profile]'));
      expect(toml, contains('os = "debian-cloud"'));
      expect(toml, contains('release = "12"'));
      expect(toml, contains('arch = "amd64"'));
      expect(toml, contains('cpus = 2'));
      expect(toml, contains('ram = "4G"'));
      expect(toml, contains('hostname = "debian-dev"'));
      expect(toml, contains('allow_pw_auth = false'));
      expect(toml, contains('ssh_timeout_min = 30'));
      expect(toml, contains('packages = ["git", "curl"]'));
      expect(toml, contains('services = ["qemu-guest-agent"]'));
      expect(toml, contains('[[verify]]'));
      expect(toml, contains('expect = "debian-dev"'));
      expect(toml, contains('shutdown = true'));
      expect(toml, contains('snapshot = "prepared"'));
      // No provider pinned → [automation] omits the key so the
      // engine's inference runs.
      expect(toml, isNot(contains('provider =')));
    });

    test('AUT-FILE-001/AUT-CMD-001: emits provision files and commands', () {
      const p = AutomationProfile(
        os: 'debian-cloud',
        release: '12',
        packages: ['git'],
        files: [
          ProvisionFile(
            source: '/home/u/notes.txt',
            destination: '/etc/motd',
            mode: '0644',
            owner: 'root',
          ),
        ],
        commands: [
          ProvisionCommand(
            name: 'enable-ufw',
            run: 'ufw enable',
            asUser: 'root',
          ),
          ProvisionCommand(name: 'whoami', run: 'whoami'),
        ],
      );
      final toml = p.toToml();
      expect(toml, contains('[[provision.files]]'));
      expect(toml, contains('source = "/home/u/notes.txt"'));
      expect(toml, contains('destination = "/etc/motd"'));
      expect(toml, contains('mode = "0644"'));
      expect(toml, contains('owner = "root"'));
      expect(toml, contains('[[provision.commands]]'));
      expect(toml, contains('name = "enable-ufw"'));
      expect(toml, contains('run = "ufw enable"'));
      expect(toml, contains('as = "root"'));
      // asUser empty → key omitted (engine default applies).
      expect(toml, isNot(contains('as = ""')));
      // Files/commands alone still emit [provision].
      const p2 = AutomationProfile(
        os: 'x',
        release: '1',
        files: [ProvisionFile(source: 'a', destination: '/b')],
      );
      expect(p2.toToml(), contains('[provision]'));
      // Empty mode/owner omitted.
      expect(p2.toToml(), isNot(contains('mode =')));
    });

    test('omits empty optionals and escapes strings', () {
      const p = AutomationProfile(
        os: 'alpine-cloud',
        release: 'v3.22',
        name: 'we"ird',
        description: 'line1\nline2',
      );
      final toml = p.toToml();
      expect(toml, isNot(contains('edition =')));
      expect(toml, isNot(contains('[provision]')));
      expect(toml, isNot(contains('[locale]')));
      expect(toml, contains(r'name = "we\"ird"'));
      expect(toml, contains(r'description = "line1\nline2"'));
    });

    test('never emits non-finite metric values into the TOML', () {
      // double.tryParse accepts 'nan'/'inf' — a NaN or Infinity
      // metricValue would serialize as `value = NaN`/`Infinity`,
      // which is not valid TOML and the engine rejects the profile.
      for (final v in [double.nan, double.infinity, double.negativeInfinity]) {
        final withCheck = AutomationProfile(
          os: 'debian-cloud',
          release: '12',
          checks: [
            AutomationCheck(
              name: 'mem-ok',
              type: 'metric',
              metric: 'mem-avail-mb',
              op: '>',
              metricValue: v,
            ),
          ],
        );
        final toml = withCheck.toToml();
        expect(toml, isNot(contains('NaN')));
        expect(toml, isNot(contains('Infinity')));
      }
    });

    test('emits credentials and flips allow_pw_auth with a password', () {
      const p = AutomationProfile(
        os: 'debian-cloud',
        release: '12',
        password: 's3cret',
        sshAuthorizedKeys: ['ssh-ed25519 AAAA dev@host'],
        sshKeyFile: '/home/u/.ssh/id_ed25519',
      );
      final toml = p.toToml();
      // GUEST-06: the TOML names the env var — never the secret.
      expect(toml, contains('password_env = "QUICKGUI_AUTOMATION_PASSWORD"'));
      expect(toml, isNot(contains('s3cret')));
      expect(toml, contains('allow_pw_auth = true'));
      expect(
        toml,
        contains('ssh_authorized_keys = ["ssh-ed25519 AAAA dev@host"]'),
      );
      expect(toml, contains('ssh_key_file = "/home/u/.ssh/id_ed25519"'));
    });

    test('AUT-FRM-003: allowPwAuth=false keeps key-only auth', () {
      const p = AutomationProfile(
        os: 'debian-cloud',
        release: '12',
        password: 's3cret',
        allowPwAuth: false,
      );
      final toml = p.toToml();
      expect(toml, contains('allow_pw_auth = false'));
      // password_env still resolves the user password for console
      // automation — only SSH password auth is disabled.
      expect(toml, contains('password_env = "QUICKGUI_AUTOMATION_PASSWORD"'));
    });

    test('omits credential keys when unset', () {
      const p = AutomationProfile(os: 'debian-cloud', release: '12');
      final toml = p.toToml();
      expect(toml, isNot(contains('password')));
      expect(toml, isNot(contains('ssh_authorized_keys')));
      expect(toml, isNot(contains('ssh_key_file')));
      expect(toml, contains('allow_pw_auth = false'));
    });

    test('AUT-FRM-007: autologin=true serializes under [identity]', () {
      const p = AutomationProfile(
        os: 'debian-cloud',
        release: '12',
        autologin: true,
      );
      final toml = p.toToml();
      expect(toml, contains('autologin = true'));
      // Identity block, not a stray top-level key.
      final identityIdx = toml.indexOf('[identity]');
      expect(identityIdx, isNonNegative);
      expect(toml.indexOf('autologin = true'), greaterThan(identityIdx));
      // Off by default — the key never appears unless asked for.
      const off = AutomationProfile(os: 'debian-cloud', release: '12');
      expect(off.toToml(), isNot(contains('autologin')));
    });

    test('emits provider and non-default install timeout when set', () {
      const p = AutomationProfile(
        os: 'ubuntu',
        release: '24.04',
        provider: 'nocloud-image',
        installTimeoutMin: 90,
      );
      final toml = p.toToml();
      expect(toml, contains('provider = "nocloud-image"'));
      expect(toml, contains('install_timeout_min = 90'));
    });

    test('emits boot, ssh_port, keyboard and visual fallback (AUT-FRM)', () {
      const p = AutomationProfile(
        os: 'mageia',
        release: '9',
        boot: 'legacy',
        sshPort: 2222,
        keyboard: 'es',
        allowVisualInstall: true,
      );
      final toml = p.toToml();
      expect(toml, contains('boot = "legacy"'));
      expect(toml, contains('ssh_port = 2222'));
      expect(toml, contains('keyboard = "es"'));
      expect(toml, contains('allow_visual_install = true'));
    });

    test('omits machine/locale/automation optionals when unset', () {
      const p = AutomationProfile(os: 'x', release: '1');
      final toml = p.toToml();
      expect(toml, isNot(contains('boot =')));
      expect(toml, isNot(contains('ssh_port =')));
      expect(toml, isNot(contains('keyboard =')));
      expect(toml, isNot(contains('allow_visual_install')));
    });
  });

  group('AutomationProfile.slug', () {
    test('sanitises to a DNS-safe filename stem', () {
      const p = AutomationProfile(os: 'x', release: '1', name: 'My Dev_VM.2 ');
      expect(p.slug, 'my-dev-vm-2');
    });

    test('falls back to os-release when name is empty', () {
      const p = AutomationProfile(os: 'debian-cloud', release: '12');
      expect(p.slug, 'debian-cloud-12');
    });

    // An all-symbol name sanitises to '' — every such profile would
    // share the same `.toml` path and the same keyring slot, so
    // distinct profiles would overwrite each other and cross-read
    // passwords on resume.
    test('all-symbol names still yield distinct non-empty slugs', () {
      const a = AutomationProfile(os: 'x', release: '1', name: '!!!');
      const b = AutomationProfile(os: 'x', release: '1', name: '???');
      expect(a.slug, isNotEmpty);
      expect(b.slug, isNotEmpty);
      expect(a.slug, isNot(b.slug));
      // The slug round-trips through slugify (resume derives the
      // keyring key from the profile filename, which IS the slug).
      expect(AutomationProfile.slugify(a.slug), a.slug);
    });

    // The all-symbol fallback hex-encodes only the first 16 runes and
    // truncates at 48 chars — two names sharing a long symbol prefix
    // but differing later collapse to the SAME slug, re-sharing the
    // .toml path and keyring slot the fallback exists to separate.
    test('all-symbol names with a shared long prefix stay distinct', () {
      final bang = '!' * 24;
      final a = AutomationProfile(os: 'x', release: '1', name: '$bang~');
      final b = AutomationProfile(os: 'x', release: '1', name: '$bang^');
      expect(a.slug, isNotEmpty);
      expect(b.slug, isNotEmpty);
      expect(a.slug, isNot(b.slug));
    });
  });

  group('defaultChecks', () {
    test('includes ssh, hostname and dns; tools only with packages', () {
      final noTools = defaultChecks(hostname: 'h', os: 'ubuntu-server');
      expect(
        noTools.map((c) => c.name),
        containsAll(['ssh-alive', 'hostname', 'network-dns']),
      );
      expect(noTools.any((c) => c.name == 'tools-present'), isFalse);
      final withTools = defaultChecks(
        hostname: 'h',
        os: 'debian',
        packages: ['git'],
      );
      final tools = withTools.firstWhere((c) => c.name == 'tools-present');
      expect(tools.run, 'command -v git');
      final multi = defaultChecks(
        hostname: 'h',
        os: 'debian',
        packages: ['git', 'curl'],
      );
      expect(
        multi.firstWhere((c) => c.name == 'tools-present').run,
        'command -v git && command -v curl',
      );
    });

    test('windows guests get PowerShell-safe checks', () {
      final checks = defaultChecks(hostname: 'h', os: 'windows');
      expect(
        checks.map((c) => c.name),
        containsAll(['ssh-alive', 'hostname', 'network-dns']),
      );
      expect(checks.firstWhere((c) => c.name == 'ssh-alive').run, r'$true');
      expect(
        checks.firstWhere((c) => c.name == 'network-dns').run,
        contains('Resolve-DnsName'),
      );
      expect(checks.any((c) => c.run.contains('command -v')), isFalse);
    });

    test('macos gets POSIX-portable checks, never linux-only ones', () {
      final checks = defaultChecks(hostname: 'h', os: 'macos');
      final names = checks.map((c) => c.name).toSet();
      // Host probes + POSIX commands all macOS guests can run.
      for (final n in [
        'vm-running',
        'ssh-port-open',
        'ssh-alive',
        'hostname',
        'network-dns',
        'root-filesystem-writable',
        'disk-space',
      ]) {
        expect(names, contains(n), reason: 'missing $n');
      }
      // Linux-only machinery must never reach a macOS profile —
      // getent/systemctl/timedatectl do not exist there and would be
      // guaranteed required failures.
      for (final n in ['machine-id', 'clock-synchronized', 'failed-services']) {
        expect(names, isNot(contains(n)), reason: '$n is linux-only');
      }
      final dns = checks.firstWhere((c) => c.name == 'network-dns');
      expect(dns.run, contains('dscacheutil'));
      expect(dns.run, isNot(contains('getent')));
    });

    test(
      'windows-family codes without a windows- prefix get windows checks',
      () {
        // 'hirens' is WinPE — guestPlatformFor maps it to 'windows',
        // so the stock menu must emit PowerShell checks, not the Linux
        // fallthrough (getent/systemctl would be guaranteed failures).
        final checks = defaultChecks(hostname: 'h', os: 'hirens');
        expect(
          checks.firstWhere((c) => c.name == 'network-dns').run,
          contains('Resolve-DnsName'),
        );
        expect(checks.any((c) => c.run.contains('getent')), isFalse);
        expect(checks.any((c) => c.run.contains('systemctl')), isFalse);
        expect(checks.any((c) => c.path == '/etc/machine-id'), isFalse);
        // windows-server keeps working through the same mapping.
        final srv = defaultChecks(hostname: 'h', os: 'windows-server');
        expect(srv.firstWhere((c) => c.name == 'ssh-alive').run, r'$true');
      },
    );

    test('posix stock checks carry platform gates for non-linux guests', () {
      // On a FreeBSD profile the linux-only stock checks must resolve
      // to notApplicable (platforms gate), not execute getent /
      // systemctl / /etc/machine-id and fail the run.
      final checks = defaultChecks(hostname: 'h', os: 'freebsd');
      final byName = {for (final c in checks) c.name: c};
      for (final n in [
        'network-dns',
        'machine-id',
        'clock-synchronized',
        'failed-services',
      ]) {
        expect(
          byName[n]!.platforms,
          isNot(contains('freebsd')),
          reason: '$n must not apply to freebsd',
        );
      }
      // POSIX-portable checks stay applicable on the BSDs.
      for (final n in [
        'ssh-alive',
        'hostname',
        'root-filesystem-writable',
        'disk-space',
      ]) {
        expect(
          byName[n]!.platforms,
          containsAll(['linux', 'freebsd']),
          reason: '$n should apply to linux and freebsd',
        );
      }
    });

    test('typed check fields serialize to TOML only when non-default', () {
      const p = AutomationProfile(
        os: 'debian-cloud',
        release: '12',
        name: 't',
        hostname: 't',
        checks: [
          AutomationCheck(name: 'ssh-alive', run: 'true'),
          AutomationCheck(
            name: 'disk-space',
            run: 'df -P /',
            severity: 'warning',
            timeoutSec: 30,
            retries: 2,
            needs: ['ssh-alive'],
          ),
        ],
      );
      final toml = p.toToml();
      expect(toml, contains('severity = "warning"'));
      expect(toml, contains('timeout_sec = 30'));
      expect(toml, contains('retries = 2'));
      expect(toml, contains('needs = ["ssh-alive"]'));
      // Defaults stay implicit — profiles stay minimal.
      expect(toml, isNot(contains('severity = "required"')));
    });

    test('linux defaults root the graph on host-side probes', () {
      final checks = defaultChecks(hostname: 'h', os: 'debian');
      // Host-side probes (proc/tcp/qmp) run without SSH — they must
      // NOT need ssh-alive, the whole point is measuring what SSH
      // depends on.
      const hostSide = {'proc', 'tcp', 'qmp'};
      final vmRunning = checks.firstWhere((c) => c.name == 'vm-running');
      expect(vmRunning.type, 'proc');
      expect(vmRunning.needs, isEmpty);
      expect(
        checks.firstWhere((c) => c.name == 'ssh-port-open').needs,
        contains('vm-running'),
      );
      expect(
        checks.firstWhere((c) => c.name == 'ssh-alive').needs,
        contains('ssh-port-open'),
      );
      for (final c in checks.where(
        (c) => !hostSide.contains(c.type) && c.name != 'ssh-alive',
      )) {
        expect(
          c.needs,
          contains('ssh-alive'),
          reason: '${c.name} must be blocked by ssh-alive',
        );
      }
      // Host-side probes still anchor to vm-running for honest
      // blocked reporting when QEMU is dead.
      for (final c in checks.where(
        (c) => hostSide.contains(c.type) && c.name != 'vm-running',
      )) {
        expect(
          c.needs,
          contains('vm-running'),
          reason: '${c.name} must be blocked by vm-running',
        );
      }
      // The stock menu carries warning-severity checks that report
      // but never fail the run.
      expect(
        checks.firstWhere((c) => c.name == 'failed-services').severity,
        'warning',
      );
    });
  });

  group('post-install additions', () {
    test('env, users, sysctl, reboot and scrub serialize to TOML', () {
      const p = AutomationProfile(
        os: 'debian',
        release: '12',
        name: 't',
        hostname: 't',
        env: ['GEMINI_API_KEY', 'DEVIN_API_KEY'],
        users: [
          ProvisionUser(
            name: 'agent',
            shell: '/bin/bash',
            groups: ['docker'],
            sudo: true,
            key: 'ssh-ed25519 AAAA test',
          ),
        ],
        sysctl: {'fs.inotify.max_user_watches': '524288'},
        commands: [
          ProvisionCommand(name: 'kmod', run: 'modprobe x', reboot: true),
        ],
        scrub: true,
      );
      final toml = p.toToml();
      expect(toml, contains('env = ["GEMINI_API_KEY", "DEVIN_API_KEY"]'));
      expect(toml, contains('[[provision.users]]'));
      expect(toml, contains('name = "agent"'));
      expect(toml, contains('shell = "/bin/bash"'));
      expect(toml, contains('groups = ["docker"]'));
      expect(toml, contains('sudo = true'));
      expect(toml, contains('[provision.sysctl]'));
      expect(toml, contains('"fs.inotify.max_user_watches" = "524288"'));
      expect(toml, contains('reboot = true'));
      expect(toml, contains('scrub = true'));
    });

    test('package/process/host-side check types serialize their fields', () {
      const p = AutomationProfile(
        os: 'debian',
        release: '12',
        name: 't',
        hostname: 't',
        checks: [
          AutomationCheck(
            name: 'qga-pkg',
            type: 'package',
            package: 'qemu-guest-agent',
          ),
          AutomationCheck(name: 'sshd-up', type: 'process', process: 'sshd'),
          AutomationCheck(name: 'port-open', type: 'tcp'),
          AutomationCheck(name: 'ga', type: 'qmp'),
          AutomationCheck(name: 'vm', type: 'proc'),
        ],
      );
      final toml = p.toToml();
      expect(toml, contains('package = "qemu-guest-agent"'));
      expect(toml, contains('process = "sshd"'));
      expect(toml, contains('type = "tcp"'));
      expect(toml, contains('type = "qmp"'));
      expect(toml, contains('type = "proc"'));
      // port = 0 means "the run's SSH forward" — never emitted.
      expect(toml, isNot(contains('port = 0')));
    });

    test('preset markers emit name+type only', () {
      const p = AutomationProfile(
        os: 'debian',
        release: '12',
        name: 't',
        hostname: 't',
        checks: [
          AutomationCheck(
            name: 'basic',
            type: 'preset',
            // Stray fields must NOT leak into a preset marker.
            run: 'true',
            expect: 'x',
            severity: 'warning',
          ),
        ],
      );
      final toml = p.toToml();
      expect(toml, contains('name = "basic"'));
      expect(toml, contains('type = "preset"'));
      final section = toml.substring(toml.indexOf('[[verify]]'));
      expect(section, isNot(contains('run =')));
      expect(section, isNot(contains('expect =')));
      expect(section, isNot(contains('severity')));
    });

    test('sysctl keys serialize sorted for deterministic profiles', () {
      const p = AutomationProfile(
        os: 'debian',
        release: '12',
        name: 't',
        hostname: 't',
        sysctl: {
          'vm.swappiness': '10',
          'fs.inotify.max_user_watches': '524288',
        },
      );
      final toml = p.toToml();
      expect(
        toml.indexOf('fs.inotify'),
        lessThan(toml.indexOf('vm.swappiness')),
      );
    });

    test('control characters are escaped in TOML strings', () {
      // TOML basic strings forbid raw U+0000–U+001F (except tab) and
      // U+007F — emitting them verbatim makes the engine's parser
      // reject the whole profile.
      const p = AutomationProfile(
        os: 'debian-cloud',
        release: '12',
        name: 't',
        hostname: 't',
        description: 'a\rb\x07c\x1fd\x7fe',
      );
      final toml = p.toToml();
      expect(toml.contains('\r'), isFalse);
      expect(toml.contains('\x07'), isFalse);
      expect(toml.contains('\x1f'), isFalse);
      expect(toml.contains('\x7f'), isFalse);
      expect(toml, contains(r'\r'));
      expect(toml, contains(r'\u0007'));
      expect(toml, contains(r'\u001f'));
      expect(toml, contains(r'\u007f'));
    });
  });
}
