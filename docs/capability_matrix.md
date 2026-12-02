# Capability coverage matrix

Generated from `assets/capabilities/capability_manifest.json` by `tool/generate_capability_matrix.dart`. Do not edit by hand.

| Capability | Domain | Backend | Quickgui | Tests | Status |
|---|---|---|---|---|---|
| `vm.lifecycle.start` | lifecycle | `--vm, --start` | vm_list.context_menu.start, vm_details.primary_action | 1 | Sí |
| `vm.lifecycle.status` | lifecycle | `--status` | vm_list.state_badge, vm_details.state | 2 | Sí |
| `vm.lifecycle.shutdown` | lifecycle | `--shutdown` | vm_list.context_menu.stop, vm_details.stop | 1 | Sí |
| `vm.lifecycle.kill` | lifecycle | `--kill, --stop` | vm_menu.force_stop, vm_menu.stop_confirm.force | 1 | Sí |
| `vm.lifecycle.reset` | lifecycle | `--reset` | vm_menu.lifecycle.reset | 1 | Sí |
| `vm.lifecycle.pause` | lifecycle | `--pause` | vm_menu.lifecycle.pause | 1 | Sí |
| `vm.lifecycle.resume` | lifecycle | `--resume` | vm_menu.lifecycle.resume | 1 | Sí |
| `vm.lifecycle.fullscreen` | lifecycle | `--fullscreen, --full-screen` | vm_menu.display_viewer.fullscreen, settings.preferred_viewer, vm_settings.fullscreen_key | 1 | Sí |
| `vm.lifecycle.statusQuo` | lifecycle | `--status-quo` | vm_menu.maintenance.check_vm | 1 | Sí |
| `vm.lifecycle.offline` | lifecycle | `--offline` | vm_settings.network_key, vm_menu.start_offline | 1 | Sí |
| `vm.lifecycle.restart` | lifecycle | `--restart` | vm_page.advanced.restart | 1 | Sí |
| `vm.library.list` | library | `--list-vms` | machines.list, dashboard.vm_cards | 2 | Sí |
| `vm.library.inspectConf` | library | `--inspect-conf` | vm_settings.all_dialog, vm_page.configuration | 1 | Sí |
| `vm.library.doctor` | library | `--doctor` | diagnostics.host_checks, vm_page.doctor_action, vm_menu.maintenance.check_vm | 1 | Sí |
| `vm.library.doctorFix` | library | `--fix` | vm_page.advanced.doctor_fix | 1 | Sí |
| `vm.snapshot.create` | snapshots | `--snapshot` | vm_menu.snapshots.create | 2 | Sí |
| `vm.snapshot.apply` | snapshots | `--snapshot apply` | vm_menu.snapshots.apply | 1 | Sí |
| `vm.snapshot.delete` | snapshots | `--snapshot delete` | vm_menu.snapshots.delete | 1 | Sí |
| `vm.snapshot.info` | snapshots | `--snapshot info` | vm_menu.snapshots.info | 1 | Sí |
| `vm.snapshot.tree` | snapshots | `--snapshot-tree` | vm_menu.snapshots.tree | 1 | Sí |
| `vm.snapshot.verify` | snapshots | `--snapshot-verify` | vm_page.snapshots.verify | 1 | Sí |
| `vm.delete.plan` | deletion | `--delete-plan` | vm_menu.delete.plan_dialog | 2 | Sí |
| `vm.delete.vm` | deletion | `--delete-vm, --plan-id, --trash` | vm_menu.delete.confirm | 1 | Sí |
| `vm.delete.disk` | deletion | `--delete-disk` | vm_menu.delete.disk_option | 1 | Sí |
| `vm.trash.list` | deletion | `--trash-list` | vm_menu.maintenance.trash | 2 | Sí |
| `vm.trash.restore` | deletion | `--trash-restore` | vm_menu.maintenance.trash_restore | 1 | Sí |
| `vm.trash.empty` | deletion | `--trash-empty` | machines.trash_dialog.empty | 2 | Sí |
| `desktop.shortcut` | desktop | `--shortcut, --delete-shortcut` | vm_menu.maintenance.shortcut, vm_menu.maintenance.remove_shortcut | 1 | Sí |
| `vm.backup.create` | backup | `--backup` | vm_menu.maintenance.backups.create | 1 | Sí |
| `vm.backup.list` | backup | `--backup-list` | vm_menu.maintenance.backups.list | 2 | Sí |
| `vm.backup.restore` | backup | `--backup-restore` | vm_menu.maintenance.backups.restore | 1 | Sí |
| `vm.backup.prune` | backup | `--backup-prune` | vm_menu.maintenance.backups.prune | 1 | Sí |
| `vm.backup.verify` | backup | `--backup-verify` | machines.backups_dialog.verify | 1 | Sí |
| `vm.clone` | migration | `--clone, --full` | vm_menu.clone | 1 | Sí |
| `vm.linkedClone` | migration | `--linked-clone` | vm_menu.clone.linked | 1 | Sí |
| `vm.rename` | migration | `--rename` | vm_menu.rename | 1 | Sí |
| `vm.move` | migration | `--move` | vm_menu.move | 1 | Sí |
| `vm.export` | migration | `--export` | vm_menu.export, vm_list.batch.export | 1 | Sí |
| `vm.import` | migration | `--import` | create.import.drop, create.import.picker | 1 | Sí |
| `vm.disk.resize` | disks | `--disk-resize` | vm_menu.resize | 1 | Sí |
| `vm.disk.compact` | disks | `--disk-compact` | vm_menu.maintenance.disk_compact | 1 | Sí |
| `vm.disk.create` | disks | `--create-disk` | vm_page.advanced.create_disk | 1 | Sí |
| `vm.disk.resizeCommit` | disks | `--resize-commit` | vm_page.advanced.disk_resize_commit | 1 | Sí |
| `vm.image.verify` | disks | `--chunkcheck` | vm_menu.maintenance.verify_image | 1 | Sí |
| `vm.monitor.cmd` | monitor | `--monitor-cmd` | vm_menu.maintenance.monitor_cmd | 1 | Sí |
| `vm.input.sendKeys` | monitor | `--send-keys` | vm_menu.maintenance.send_keys | 1 | Sí |
| `vm.input.type` | monitor | `--type` | vm_menu.maintenance.type_text | 1 | Sí |
| `vm.monitor.screenshot` | monitor | `--screenshot` | vm_menu.maintenance.screenshot | 1 | Sí |
| `vm.hotplug.usb` | hotplug | `--hotplug-usb` | vm_menu.devices.hotplug_usb | 1 | Sí |
| `vm.hotplug.disk` | hotplug | `--hotplug-disk` | vm_menu.devices.hotplug_disk | 1 | Sí |
| `vm.hotplug.unplug` | hotplug | `--hotunplug` | machines.hotplug_dialog.detach | 1 | Sí |
| `vm.hotplug.persist` | hotplug | `--persist` | machines.hotplug_dialog.persist | 1 | Sí |
| `ops.events` | operations | `--events` | activity.events_feed | 1 | Sí |
| `ops.status` | operations | `--op-status` | activity.operation_tile | 1 | Sí |
| `ops.list` | operations | `--op-list` | activity.list | 2 | Sí |
| `ops.watch` | operations | `--op-watch` | activity.live_updates | 1 | Sí |
| `ops.cancel` | operations | `--op-cancel` | activity.operation_tile.cancel | 1 | Sí |
| `ops.aliasLong` | operations | `--operation-status, --operation-list, --operation-cancel, --operation-watch` | — | 0 | Justificada |
| `backend.inventory` | registry | `--inventory` | diagnostics.inventory, machines.library_sync | 1 | Sí |
| `backend.plugins.list` | plugins | `--plugins` | diagnostics.plugins | 1 | Sí |
| `backend.plugins.dispatch` | plugins | `--plugin` | diagnostics.plugins.run | 1 | Sí |
| `vm.stats` | monitor | `--stats` | vm_details.stats | 2 | Sí |
| `vm.profile` | config | `--profile` | create_wizard.hardware_profiles, vm_menu.start_profile | 3 | Sí |
| `vm.config.migrateToml` | config | `--migrate-conf` | vm_menu.migrate_toml | 1 | Sí |
| `backend.hostInfo` | diagnostics | `--host-info` | diagnostics.host_section | 1 | Sí |
| `backend.capabilities` | diagnostics | `--capabilities` | diagnostics.capabilities_section, app.feature_gating | 1 | Sí |
| `backend.vfioScan` | diagnostics | `--vfio-scan` | diagnostics.vfio_scan | 1 | Sí |
| `backend.version` | diagnostics | `--version` | diagnostics.version_line, settings.about | 1 | Sí |
| `backend.report` | diagnostics | `quickreport` | diagnostics.copy_report, settings.quickemu_report | 1 | Sí |
| `backend.contract.json` | internal | `--format` | — | 0 | Justificada |
| `backend.dryRun` | internal | `--dry-run, --echo` | vm_menu.launch_plan | 1 | Sí |
| `backend.external` | internal | `--external` | — | 0 | Justificada |
| `backend.param.vm` | internal | `--vm` | — | 0 | Justificada |
| `backend.param.planId` | internal | `--plan-id` | — | 0 | Justificada |
| `backend.alias` | internal | `--list, --vms, --conf, --plan, --scan, --keys, --cmd, --disk, --watch, --cancel, --restore, --verify, --quo, --msrs, --msrs-always, --apply, --info, --create, --delete, --resize, --console, --vnc, --spice-console, --publicdir, --snapshot-list, --snapshot-apply, --snapshot-create, --snapshot-delete, --snapshot-info, --ignore-msrs, --disk-resize-commit` | — | 0 | Justificada |
| `cli.help` | internal | `--help` | — | 0 | Justificada |
| `launch.display` | launch | `--display` | vm_settings.display_key, settings.preferred_viewer | 1 | Sí |
| `launch.viewer` | launch | `--viewer` | settings.preferred_viewer, vm_settings.viewer_key | 1 | Sí |
| `launch.publicDir` | launch | `--public-dir` | vm_settings.public_dir_key | 1 | Sí |
| `launch.usbPassthrough` | launch | `--usb-passthrough` | vm_settings.usb_devices_key | 1 | Sí |
| `launch.soundCard` | launch | `--sound-card, --sound-duplex` | vm_settings.display_sound | 1 | Sí |
| `launch.geometry` | launch | `--width, --height` | vm_settings.display_extra_keys | 1 | Sí |
| `launch.netTuning` | launch | `--ssh-port, --spice-port, --ssh-access, --access` | vm_settings.network_extra_keys | 1 | Sí |
| `launch.hwTuning` | launch | `--monitor, --monitor-telnet-host, --monitor-telnet-port, --serial, --serial-telnet-host, --serial-telnet-port, --keyboard, --keyboard_layout, --mouse, --usb-controller, --keyboard-layout` | vm_settings.console_input_keys | 1 | Sí |
| `launch.quirks` | launch | `--cpu-pinning, --braille, --ignore-msrs-always, --ignore-tsc-warning, --extra-args` | vm_settings.tuning_keys | 1 | Sí |
| `launch.extraArgs` | launch | `--extra_args, --cli.extra-args` | vm_settings.tuning_keys | 1 | Sí |
| `vm.autostart` | desktop | `--autostart` | vm_page.advanced.autostart | 1 | Sí |
| `catalog.list` | catalog | `--list-json, --list, --list-csv` | create.catalog, home.quick_create | 2 | Sí |
| `catalog.variants` | catalog | `--variants` | create.version_selector, create.edition_selector | 1 | Sí |
| `catalog.show` | catalog | `--show` | catalog.os_details.show | 1 | Sí |
| `download.image` | downloads | `--download` | create.download, download_tasks | 1 | Sí |
| `download.check` | downloads | `--check, --check-json` | create.download.preflight, download_controls.check | 1 | Sí |
| `download.checkAllArch` | downloads | `--check-all-arch` | catalog.version.check_all_arch | 1 | Sí |
| `download.checkArtifact` | downloads | `--check-artifact, --check-artifact-json` | — | 0 | Justificada |
| `download.createConfig` | downloads | `--create-config` | create.import.flow | 1 | Sí |
| `download.arch` | downloads | `--arch` | create.customize.architecture | 1 | Sí |
| `download.unattended` | downloads | `--unattended, --disable-unattended` | create.customize.unattended, create.customize.disable_unattended | 2 | Sí |
| `download.cloudInit` | downloads | `--cloud-init` | create.customize.cloud_init | 2 | Sí |
| `download.update` | downloads | `--update` | catalog.os_details.update | 1 | Sí |
| `download.openHomepage` | downloads | `--open-homepage` | catalog.os_details.homepage | 1 | Sí |
| `download.urlOverride` | downloads | `--url` | catalog.os_menu.download_urls | 1 | Sí |
| `download.insecure` | security | `--insecure` | — | 0 | No |
| `download.cache` | downloads | `--cache` | — | 0 | No |
| `download.overlay` | downloads | `--overlay` | — | 0 | No |
| `quickget.version` | diagnostics | `--version` | diagnostics.version_line | 1 | Sí |
| `config.document.edit` | config | `VmConfigFileStore` | vm_settings.all_dialog | 2 | Sí |
| `library.state.refresh` | library | `VmLibraryProvider` | machines.list.state_badges | 1 | Sí |
| `activity.auditTrail` | operations | `ActivityProvider` | activity.list, activity.operation_tile | 1 | Sí |
| `app.downloadNotifications` | operations | `AppShell` | system.desktop_notification | 1 | Sí |
| `vm.guest.agent` | guest | `guest ping, guest info, guest exec, guest push, guest pull, guest shutdown, guest reboot, guest halt, guest fsfreeze, --shell, --force` | vm_menu.guest_agent | 2 | Sí |
| `vm.lifecycle.suspend` | lifecycle | `--suspend` | vm_menu.suspend | 2 | Sí |
| `vm.console.serial` | console | `--serial-console` | vm_menu.serial_console | 1 | Sí |
| `vm.console.monitor` | console | `--monitor-console` | vm_menu.monitor_console | 1 | Sí |
| `vm.backup.incremental` | backup | `--backup-incr, --backup-incr-list` | vm_menu.maintenance.backups.incremental | 1 | Sí |
| `vm.snapshot.policy` | snapshots | `--snapshot-policy, --dry` | vm_snapshots.policy | 1 | Sí |
| `vm.ssh.config` | network | `ssh-config` | vm_connect.ssh.save_config | 2 | Sí |
| `vm.ssh.sftp` | network | `sftp` | vm_connect.ssh.sftp | 2 | Sí |
| `vm.snapshot.live_options` | snapshots | `--memory, --quiesce, --snapshot-desc` | vm_snapshots.create_options | 1 | Sí |
| `vm.ssh.client` | network | `ssh, scp, ssh-forget` | vm_connect.ssh | 1 | Sí |
| `download.minimumTrust` | downloads | `--minimum-trust` | create.customize.minimum_trust | 1 | Sí |
| `download.macosSupport` | download | `macos-support` | — | 0 | Justificada |
| `vm.power.powerdown` | lifecycle | `--powerdown` | vm_list.batch.stop, vm_details.stop_dialog.powerdown | 2 | Sí |
| `vm.power.wakeOnLan` | lifecycle | `--wol` | vm_menu.wol | 1 | Sí |
| `vm.disk.healthCheck` | disks | `--disk-check` | vm_details.disk_health.check | 1 | Sí |
| `vm.disk.healthRepair` | disks | `--disk-repair` | vm_details.disk_health.repair | 1 | Sí |
| `vm.security.luksRekey` | security | `--luks-rekey` | vm_details.security.luks_rekey | 1 | Sí |
| `vm.disk.reconnectDisks` | disks | `--reconnect-disks` | vm_details.monitor.disk_io_reconnect, vm_stats.auto_reconnect | 2 | Sí |
| `vm.media.ovaExport` | migration | `--ova-export` | vm_menu.ova_export | 1 | Sí |
| `vm.media.ovaImport` | migration | `--ova-import, --into` | create.import.ova | 1 | Sí |
| `vm.guest.execModifiers` | guest | `--env, --hold, --iface, --ipv4, --ipv6, --max-output, --max-size, --no-wait, --restricted, --timeout, --unsafe` | — | 0 | No |
| `vm.ssh.clientModifiers` | network | `--ansible, --host, --jump, --port, --user, --verbose` | — | 0 | No |
| `vm.config.toolOptions` | config | `--file, --history` | — | 0 | No |
| `vm.migration.live` | migration | `--migrate, --migrate-status, --migrate-blk, --incoming` | — | 0 | No |

## Metrics

| Metric | Value |
|---|---|
| Capabilities | 133 |
| implemented | 117 |
| unsupported | 7 |
| notApplicable | 9 |
| Weighted coverage score | 97.9% |

