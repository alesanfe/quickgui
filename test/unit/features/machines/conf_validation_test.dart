import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/conf_validation.dart';

void main() {
  List<String> codes(
    Map<String, String> entries, {
    ConfValidationFacts facts = const ConfValidationFacts(),
  }) => validateConfEntries(entries, facts: facts).map((i) => i.code).toList();

  group('cpu_cores', () {
    test('absent is fine — the backend defaults', () {
      expect(
        codes({'guest_os': 'linux'}),
        isNot(contains('cpu_cores.invalid')),
      );
    });

    test('garbage is an error', () {
      expect(codes({'cpu_cores': 'lots'}), contains('cpu_cores.invalid'));
    });

    test('zero is an error', () {
      expect(codes({'cpu_cores': '0'}), contains('cpu_cores.invalid'));
    });

    test('overcommit past the host count warns', () {
      expect(
        codes({
          'cpu_cores': '32',
        }, facts: const ConfValidationFacts(hostCores: 8)),
        contains('cpu_cores.overcommit'),
      );
    });

    test('within the host count is silent', () {
      expect(
        codes({
          'cpu_cores': '4',
          'disk_img': 'd.qcow2',
        }, facts: const ConfValidationFacts(hostCores: 8)),
        isNot(contains('cpu_cores.overcommit')),
      );
    });
  });

  group('ram', () {
    test('garbage is an error', () {
      expect(codes({'ram': 'plenty'}), contains('ram.invalid'));
    });

    test('parseable sizes are silent', () {
      final found = codes({'ram': '4G', 'disk_img': 'd.qcow2'});
      expect(found, isNot(contains('ram.invalid')));
    });

    test('overcommit past host ram warns', () {
      expect(
        codes({
          'ram': '64G',
        }, facts: const ConfValidationFacts(hostRamMb: 16384)),
        contains('ram.overcommit'),
      );
    });

    test('absurdly low ram warns but does not error', () {
      final issues = validateConfEntries({'ram': '64M', 'disk_img': 'd'});
      final low = issues.where((i) => i.code == 'ram.too_low');
      expect(low, hasLength(1));
      expect(low.single.severity, ConfIssueSeverity.warning);
    });
  });

  group('bootable media', () {
    test('no disk, iso or img warns — templates and kernel boots exist', () {
      final issues = validateConfEntries({'guest_os': 'linux'});
      final noMedia = issues.where((i) => i.code == 'boot.no_media');
      expect(noMedia, hasLength(1));
      expect(noMedia.single.severity, ConfIssueSeverity.warning);
    });

    test('kernel direct boot counts as media', () {
      expect(codes({'kernel': 'vmlinuz'}), isNot(contains('boot.no_media')));
    });

    test('disk_size alone is not media — it is a creation template', () {
      expect(codes({'disk_size': '32G'}), contains('boot.no_media'));
    });

    test('any one of disk/iso/img satisfies it', () {
      expect(codes({'disk_img': 'd.qcow2'}), isNot(contains('boot.no_media')));
      expect(codes({'iso': 'i.iso'}), isNot(contains('boot.no_media')));
      expect(codes({'img': 'i.img'}), isNot(contains('boot.no_media')));
    });
  });

  group('paths', () {
    test(
      'missing disk_img file warns — the probe cannot see unmounted media',
      () {
        final issues = validateConfEntries({
          'disk_img': 'gone.qcow2',
        }, facts: ConfValidationFacts(pathExists: (_) => false));
        final missing = issues.where((i) => i.code == 'path.missing');
        expect(missing, hasLength(1));
        expect(missing.single.severity, ConfIssueSeverity.warning);
      },
    );

    test('existing paths are silent', () {
      final found = codes({
        'disk_img': 'here.qcow2',
      }, facts: ConfValidationFacts(pathExists: (_) => true));
      expect(found, isNot(contains('path.missing')));
    });

    test('no probe means no path checks — never fails closed', () {
      final found = codes({'disk_img': 'anything.qcow2'});
      expect(found, isNot(contains('path.missing')));
    });
  });

  group('firmware', () {
    test('secureboot without efi is an error', () {
      expect(
        codes({'secureboot': 'on', 'efi': 'off', 'disk_img': 'd'}),
        contains('firmware.secureboot_needs_efi'),
      );
    });

    test('secureboot with efi is coherent', () {
      final found = codes({'secureboot': 'on', 'efi': 'on', 'disk_img': 'd'});
      expect(found, isNot(contains('firmware.secureboot_needs_efi')));
    });
  });

  group('arch / display / boot vocabulary', () {
    test('unknown arch warns', () {
      expect(
        codes({'arch': 'riscv', 'disk_img': 'd'}),
        contains('arch.unknown'),
      );
    });

    test('known arches are silent', () {
      expect(
        codes({'arch': 'aarch64', 'disk_img': 'd'}),
        isNot(contains('arch.unknown')),
      );
    });

    test('unknown display warns', () {
      expect(
        codes({'display': 'hdmi', 'disk_img': 'd'}),
        contains('display.unknown'),
      );
    });

    test('unknown boot-order entries warn', () {
      expect(
        codes({'boot_order': 'disk,magic', 'disk_img': 'd'}),
        contains('boot_order.unknown'),
      );
    });
  });

  group('ports', () {
    test('non-numeric port is an error', () {
      expect(
        codes({'ssh_port': 'ssh', 'disk_img': 'd'}),
        contains('port.invalid'),
      );
    });

    test('privileged port is an error', () {
      expect(
        codes({'ssh_port': '22', 'disk_img': 'd'}),
        contains('port.invalid'),
      );
    });

    test('duplicate port across keys is the duplicate-devices error', () {
      final issues = validateConfEntries({
        'ssh_port': '5922',
        'spice_port': '5922',
        'disk_img': 'd',
      });
      final dup = issues.where((i) => i.code == 'port.duplicate');
      expect(dup, hasLength(1));
      expect(dup.single.params, contains('spice_port'));
    });

    test('distinct valid ports are silent', () {
      final found = codes({
        'ssh_port': '2222',
        'spice_port': '5930',
        'disk_img': 'd',
      });
      expect(found, isNot(contains('port.invalid')));
      expect(found, isNot(contains('port.duplicate')));
    });
  });

  group('mac / dimensions / booleans / quoting', () {
    test('malformed mac is an error, both spellings', () {
      expect(
        codes({'macaddr': 'zz', 'disk_img': 'd'}),
        contains('mac.invalid'),
      );
      expect(
        codes({'mac_addr': 'aa:bb', 'disk_img': 'd'}),
        contains('mac.invalid'),
      );
    });

    test('valid mac is silent', () {
      final found = codes({'macaddr': '52:54:00:ab:cd:ef', 'disk_img': 'd'});
      expect(found, isNot(contains('mac.invalid')));
    });

    test('non-positive width is an error', () {
      expect(
        codes({'width': '0', 'disk_img': 'd'}),
        contains('dimension.invalid'),
      );
    });

    test('boolean-ish keys warn on free text', () {
      expect(
        codes({'efi': 'perhaps', 'disk_img': 'd'}),
        contains('bool.spelling'),
      );
    });

    test('embedded unquoted quotes warn — the round-trip would break', () {
      expect(
        codes({'extra_args': '-name "x', 'disk_img': 'd'}),
        contains('quoting.embedded_quote'),
      );
    });
  });

  group('extra_args host-reach hazards (QGUI-P0-039)', () {
    test('host filesystem mounts warn', () {
      expect(
        codes({
          'extra_args': '-virtfs local,path=/home,mount_tag=host',
          'disk_img': 'd',
        }),
        contains('extra_args.host_mount'),
      );
    });

    test('usb/pci passthrough warns', () {
      expect(
        codes({
          'extra_args': '-device usb-host,vendorid=0x1234',
          'disk_img': 'd',
        }),
        contains('extra_args.host_device'),
      );
    });

    test('chardev file output warns', () {
      expect(
        codes({
          'extra_args': '-chardev file,id=log,path=/tmp/guest.log',
          'disk_img': 'd',
        }),
        contains('extra_args.host_write'),
      );
    });

    test('raw /dev disk access warns', () {
      expect(
        codes({
          'extra_args': '-drive format=raw,file=/dev/sda',
          'disk_img': 'd',
        }),
        contains('extra_args.host_disk'),
      );
    });

    test('tap networking warns', () {
      expect(
        codes({'extra_args': '-netdev tap,id=n0,ifname=tap0', 'disk_img': 'd'}),
        contains('extra_args.host_net'),
      );
    });

    test('benign tuning flags produce no hazard warning', () {
      final hazardCodes = validateConfEntries({
        'extra_args': '-cpu host -smp 4 -machine type=q35',
        'disk_img': 'd',
      }).map((i) => i.code).where((c) => c.startsWith('extra_args.')).toList();
      expect(
        hazardCodes,
        isEmpty,
        reason:
            'untrusted-input warnings must not cry wolf on the '
            'tuning flags the field exists for',
      );
    });

    test(
      'hazards are warnings, not errors — intentional use must stay possible',
      () {
        final issues = validateConfEntries({
          'extra_args': '-virtfs local,path=/home,mount_tag=h',
          'disk_img': 'd',
        }).where((i) => i.code.startsWith('extra_args.'));
        for (final i in issues) {
          expect(i.severity, ConfIssueSeverity.warning);
        }
      },
    );
  });

  group('share paths (QGUI-P1-046)', () {
    const homeFacts = ConfValidationFacts(homeDirectory: '/home/tester');

    test('sharing the whole home directory warns', () {
      expect(
        codes({'public_dir': '/home/tester'}, facts: homeFacts),
        contains('share.home_root'),
      );
    });

    test('trailing slashes and backslashes still match the home root', () {
      expect(
        codes({'public_dir': '/home/tester/'}, facts: homeFacts),
        contains('share.home_root'),
      );
    });

    test('a narrower folder inside home is silent', () {
      expect(
        codes({'public_dir': '/home/tester/shared'}, facts: homeFacts),
        isNot(contains('share.home_root')),
      );
    });

    test('system roots warn — unix and windows spellings', () {
      for (final root in ['/etc', '/', '/usr', '/home']) {
        expect(
          codes({'public_dir': root}, facts: homeFacts),
          contains('share.system_root'),
          reason: root,
        );
      }
      expect(
        codes({'public_dir': r'C:\'}, facts: homeFacts),
        contains('share.system_root'),
      );
      expect(
        codes({'public_dir': r'C:\Windows'}, facts: homeFacts),
        contains('share.system_root'),
      );
    });

    test('credential directories warn', () {
      for (final dir in ['.ssh', '.gnupg', '.aws', '.kube']) {
        expect(
          codes({'public_dir': '/home/tester/$dir'}, facts: homeFacts),
          contains('share.credentials'),
          reason: dir,
        );
      }
    });

    test('a missing share folder warns — the share would do nothing', () {
      expect(
        codes({
          'public_dir': '/unmounted/drive',
        }, facts: ConfValidationFacts(pathExists: (_) => false)),
        contains('share.missing'),
      );
    });

    test('an existing share folder does not warn about missing', () {
      expect(
        codes({
          'public_dir': '/mnt/data',
        }, facts: ConfValidationFacts(pathExists: (_) => true)),
        isNot(contains('share.missing')),
      );
    });

    test('a symlinked share warns — resolution may surprise', () {
      expect(
        codes(
          {'public_dir': '/mnt/link'},
          facts: ConfValidationFacts(
            pathExists: (_) => true,
            pathIsSymlink: (path) => path == '/mnt/link',
          ),
        ),
        contains('share.symlink'),
      );
    });

    test('every entry of share_dirs / share_in_dirs is scrutinised', () {
      final found = codes({
        'share_dirs': '/srv/data /home/tester',
        'share_in_dirs': '/etc',
      }, facts: homeFacts);
      expect(found, contains('share.home_root'));
      expect(found, contains('share.system_root'));
    });

    test('share findings are warnings — deliberate use stays possible', () {
      final issues = validateConfEntries({
        'public_dir': '/etc',
      }, facts: homeFacts).where((i) => i.code.startsWith('share.'));
      expect(issues, isNotEmpty);
      for (final i in issues) {
        expect(i.severity, ConfIssueSeverity.warning);
      }
    });

    test('a benign share is silent', () {
      final found = codes(
        {'public_dir': '/home/tester/vm-shared'},
        facts: ConfValidationFacts(
          homeDirectory: '/home/tester',
          pathExists: (_) => true,
          pathIsSymlink: (_) => false,
        ),
      ).where((c) => c.startsWith('share.'));
      expect(found, isEmpty);
    });
  });

  group('ordering', () {
    test('errors sort before warnings', () {
      final issues = validateConfEntries({
        'ram': 'garbage',
        'arch': 'riscv',
        'disk_img': 'd',
      });
      final err = issues.indexWhere(
        (i) => i.severity == ConfIssueSeverity.error,
      );
      final warn = issues.indexWhere(
        (i) => i.severity == ConfIssueSeverity.warning,
      );
      expect(err, greaterThanOrEqualTo(0));
      expect(warn, greaterThan(err));
    });
  });
}
