# Working-tree integration manifest (QG-REL-001)

Generated: 2026-12-02 — branch `main`, HEAD `e6fcc9e`.

Scope note: the tree carries ~36k added / ~15k deleted tracked lines plus
114 new files — this is a multi-feature body of work (automation profiles,
shared UI kit, VNC console features, catalog grouping, activity split, i18n)
in which the 58 bug-hunt fixes are embedded. Per-bug commits are only
separable where a fix touches already-committed code; the rest is
integrated by coherent area so every commit compiles.

## test — 120 files

- `modified` `test/architecture/arch_test.dart`
- `modified` `test/capabilities/drift_detection_test.dart`
- `modified` `test/capture/interface_capture_test.dart`
- `modified` `test/fixtures/dev_purposes.json`
- `modified` `test/golden/goldens/ci/interfaces_dark.png`
- `modified` `test/golden/goldens/ci/interfaces_light.png`
- `modified` `test/golden/goldens/ci/vm_states_dark.png`
- `modified` `test/golden/goldens/ci/vm_states_light.png`
- `modified` `test/golden/vm_states_golden_test.dart`
- `new` `test/i18n/i18n_catalog_test.dart`
- `modified` `test/integration/quickprovision_contract_test.dart`
- `new` `test/property/external_input_fuzz_test.dart`
- `modified` `test/support/fakes/fake_automation_backend.dart`
- `new` `test/support/fakes/fake_file_picker.dart`
- `modified` `test/support/fakes/fake_host_probe.dart`
- `modified` `test/support/fakes/fake_preferences_repository.dart`
- `new` `test/support/fakes/fake_rfb_server.dart`
- `modified` `test/support/fakes/fake_virtualization_backend.dart`
- `modified` `test/support/harness/test_app.dart`
- `new` `test/unit/app/running_vms_test.dart`
- `modified` `test/unit/backlog_iteration_test.dart`
- `new` `test/unit/domain/backend_envelopes_test.dart`
- `modified` `test/unit/domain/guest_df_test.dart`
- `modified` `test/unit/domain/guest_free_test.dart`
- `new` `test/unit/domain/guest_loadavg_test.dart`
- `modified` `test/unit/domain/guest_windows_test.dart`
- `modified` `test/unit/domain/library_pool_test.dart`
- `new` `test/unit/domain/vom_probe_test.dart`
- `modified` `test/unit/features/activity/activity_controller_test.dart`
- `modified` `test/unit/features/automation/automation_discovery_test.dart`
- `modified` `test/unit/features/automation/automation_profile_test.dart`
- `new` `test/unit/features/automation/automation_secret_lifecycle_test.dart`
- `new` `test/unit/features/automation/automation_spawn_failure_test.dart`
- `new` `test/unit/features/automation/automation_status_poll_test.dart`
- `modified` `test/unit/features/automation/profile_validation_fixture_test.dart`
- `new` `test/unit/features/automation/quickprovision_backend_test.dart`
- `new` `test/unit/features/automation/toml_import_decode_test.dart`
- `new` `test/unit/features/automation/toml_secret_mask_test.dart`
- `modified` `test/unit/features/catalog/catalog_curation_evidence_test.dart`
- `new` `test/unit/features/catalog/catalog_grouping_test.dart`
- `modified` `test/unit/features/catalog_metadata_test.dart`
- `modified` `test/unit/features/catalog_test.dart`
- `modified` `test/unit/features/create/os_detect_test.dart`
- `new` `test/unit/features/create/ovf_descriptor_test.dart`
- `modified` `test/unit/features/diagnostics/capability_skew_test.dart`
- `modified` `test/unit/features/diagnostics/system_host_probe_test.dart`
- `modified` `test/unit/features/downloads/download_tasks_test.dart`
- `modified` `test/unit/features/machines/api_routing_backend_test.dart`
- `modified` `test/unit/features/machines/application/structured_or_legacy_test.dart`
- `modified` `test/unit/features/machines/application/vm_actions_test.dart`
- `modified` `test/unit/features/machines/vm_grouping_test.dart`
- `new` `test/unit/features/machines/vnc_endpoint_test.dart`
- `modified` `test/unit/features/notifications/vm_event_notification_test.dart`
- `new` `test/unit/features/tag_color_contrast_test.dart`
- `modified` `test/unit/infrastructure/conf_document_test.dart`
- `new` `test/unit/infrastructure/framebuffer_composite_test.dart`
- `modified` `test/unit/infrastructure/host_process_test.dart`
- `modified` `test/unit/infrastructure/keymap_test.dart`
- `modified` `test/unit/infrastructure/minisign_verify_test.dart`
- `modified` `test/unit/infrastructure/misc_infra_test.dart`
- `modified` `test/unit/infrastructure/parser_fuzz_test.dart`
- `new` `test/unit/infrastructure/process_fingerprint_test.dart`
- `new` `test/unit/infrastructure/quickemu/malformed_items_test.dart`
- `modified` `test/unit/infrastructure/quickemu/quickemu_backend_test.dart`
- `new` `test/unit/infrastructure/quickemu/watch_operations_test.dart`
- `modified` `test/unit/infrastructure/quickemu_api_client_test.dart`
- `modified` `test/unit/infrastructure/rfb_client_test.dart`
- `modified` `test/unit/infrastructure/secret_store_test.dart`
- `modified` `test/unit/infrastructure/update_install_test.dart`
- `modified` `test/unit/infrastructure/vm_config_atomic_test.dart`
- `modified` `test/unit/infrastructure/vm_config_file_store_test.dart`
- `modified` `test/unit/infrastructure/vm_event_log_test.dart`
- `modified` `test/unit/infrastructure/vnc_console_test.dart`
- `modified` `test/unit/po_integrity_test.dart`
- `new` `test/unit/providers/fleet_stats_restart_test.dart`
- `new` `test/unit/providers/fleet_stats_test.dart`
- `new` `test/unit/providers/guest_scheduler_test.dart`
- `new` `test/unit/providers/notification_settings_race_test.dart`
- `modified` `test/unit/providers/providers_unit_test.dart`
- `new` `test/unit/providers/thumbnail_provider_test.dart`
- `new` `test/unit/providers/vm_events_provider_test.dart`
- `new` `test/unit/providers/vm_idle_watcher_restart_test.dart`
- `new` `test/unit/providers/vm_stats_history_test.dart`
- `new` `test/unit/providers/vm_stats_pid_recycle_test.dart`
- `new` `test/unit/providers/vm_stats_pid_restart_test.dart`
- `new` `test/unit/providers/vm_stats_probe_failure_test.dart`
- `modified` `test/unit/providers/vm_stats_reconnect_test.dart`
- `modified` `test/unit/shared/forms/extra_lists_test.dart`
- `new` `test/unit/shared/forms/port_forward_editor_test.dart`
- `modified` `test/unit/shared_format_test.dart`
- `new` `test/widget/animated_frames_test.dart`
- `modified` `test/widget/automation_external_runs_test.dart`
- `modified` `test/widget/automation_page_test.dart`
- `modified` `test/widget/coverage_boost_test.dart`
- `new` `test/widget/create_page_test.dart`
- `new` `test/widget/dispose_on_unmount_test.dart`
- `new` `test/widget/filter_search_field_test.dart`
- `modified` `test/widget/guest_ip_card_test.dart`
- `modified` `test/widget/home_workflows_test.dart`
- `new` `test/widget/manager_stale_nudge_test.dart`
- `modified` `test/widget/manager_workflows_test.dart`
- `modified` `test/widget/monitor_card_test.dart`
- `new` `test/widget/monitor_command_quoting_test.dart`
- `new` `test/widget/museum_metadata_card_test.dart`
- `modified` `test/widget/new_gaps_test.dart`
- `new` `test/widget/option_grouping_test.dart`
- `new` `test/widget/ova_import_test.dart`
- `new` `test/widget/pool_manager_dialog_test.dart`
- `new` `test/widget/post_dispose_guards_test.dart`
- `new` `test/widget/rebuild_future_memoization_test.dart`
- `modified` `test/widget/row_editors_test.dart`
- `modified` `test/widget/selection_facets_test.dart`
- `new` `test/widget/ssh_connect_dialog_race_test.dart`
- `modified` `test/widget/stale_state_test.dart`
- `new` `test/widget/vm_console_autoresize_test.dart`
- `new` `test/widget/vm_console_input_test.dart`
- `new` `test/widget/vm_console_recording_test.dart`
- `modified` `test/widget/vm_security_view_test.dart`
- `new` `test/widget/vm_serial_console_race_test.dart`
- `modified` `test/widget/vm_settings_page_test.dart`

## feature:machines-ui — 62 files

- `new` `lib/features/machines/domain/vm_event.dart`
- `modified` `lib/features/machines/domain/vm_grouping.dart`
- `new` `lib/features/machines/presentation/details/vm_config_diff_dialog.dart`
- `modified` `lib/features/machines/presentation/details/vm_config_editor.dart`
- `modified` `lib/features/machines/presentation/details/vm_connection_view.dart`
- `modified` `lib/features/machines/presentation/details/vm_details_pane.dart`
- `modified` `lib/features/machines/presentation/details/vm_monitor_card.dart`
- `modified` `lib/features/machines/presentation/details/vm_page.dart`
- `new` `lib/features/machines/presentation/details/vm_page_actions.dart`
- `modified` `lib/features/machines/presentation/details/vm_page_ops.dart`
- `modified` `lib/features/machines/presentation/details/vm_page_panes.dart`
- `modified` `lib/features/machines/presentation/details/vm_page_widgets.dart`
- `modified` `lib/features/machines/presentation/details/vm_settings_fields.dart`
- `modified` `lib/features/machines/presentation/details/vm_settings_form.dart`
- `modified` `lib/features/machines/presentation/details/vm_settings_nav.dart`
- `new` `lib/features/machines/presentation/details/vm_settings_network_fields.dart`
- `modified` `lib/features/machines/presentation/details/vm_settings_page.dart`
- `modified` `lib/features/machines/presentation/list/manager.dart`
- `modified` `lib/features/machines/presentation/list/manager_actions.dart`
- `new` `lib/features/machines/presentation/list/manager_actions_conf.dart`
- `new` `lib/features/machines/presentation/list/manager_actions_output.dart`
- `modified` `lib/features/machines/presentation/list/manager_chrome.dart`
- `modified` `lib/features/machines/presentation/list/manager_clone.dart`
- `modified` `lib/features/machines/presentation/list/manager_clone_dialog.dart`
- `modified` `lib/features/machines/presentation/list/manager_dialogs.dart`
- `modified` `lib/features/machines/presentation/list/manager_dialogs_guest.dart`
- `modified` `lib/features/machines/presentation/list/manager_dialogs_ops.dart`
- `modified` `lib/features/machines/presentation/list/manager_disk.dart`
- `modified` `lib/features/machines/presentation/list/manager_disk_dialog.dart`
- `modified` `lib/features/machines/presentation/list/manager_guest_files_dialog.dart`
- `new` `lib/features/machines/presentation/list/manager_guest_reports.dart`
- `modified` `lib/features/machines/presentation/list/manager_lifecycle.dart`
- `modified` `lib/features/machines/presentation/list/manager_list.dart`
- `modified` `lib/features/machines/presentation/list/manager_lock.dart`
- `modified` `lib/features/machines/presentation/list/manager_multi.dart`
- `new` `lib/features/machines/presentation/list/manager_multi_dialogs.dart`
- `modified` `lib/features/machines/presentation/list/manager_offline_disk_dialog.dart`
- `modified` `lib/features/machines/presentation/list/manager_rows.dart`
- `new` `lib/features/machines/presentation/list/manager_rows_connect.dart`
- `new` `lib/features/machines/presentation/list/manager_rows_grid.dart`
- `modified` `lib/features/machines/presentation/list/manager_vm_menu.dart`
- `modified` `lib/features/machines/presentation/list/manager_vm_menu_actions.dart`
- `modified` `lib/features/machines/presentation/list/manager_vm_menu_extras.dart`
- `new` `lib/features/machines/presentation/list/manager_vm_menu_items.dart`
- `modified` `lib/features/machines/presentation/shared/delete_vm_dialog.dart`
- `modified` `lib/features/machines/presentation/shared/pool_manager_dialog.dart`
- `modified` `lib/features/machines/presentation/shared/stop_vm_dialog.dart`
- `modified` `lib/features/machines/presentation/shared/vm_actions_menu.dart`
- `new` `lib/features/machines/presentation/shared/vm_security_tiles.dart`
- `modified` `lib/features/machines/presentation/shared/vm_security_view.dart`
- `new` `lib/features/machines/presentation/shared/vm_snapshots_ops.dart`
- `new` `lib/features/machines/presentation/shared/vm_snapshots_sections.dart`
- `modified` `lib/features/machines/presentation/shared/vm_snapshots_view.dart`
- `modified` `lib/features/machines/providers/vm_idle_watcher.dart`
- `modified` `lib/features/machines/providers/vm_library_providers.dart`
- `modified` `lib/features/machines/providers/vm_stats_sampler.dart`
- `modified` `lib/features/machines/providers/vm_tags_providers.dart`
- `modified` `lib/features/machines/providers/vm_thumbnail_providers.dart`
- `modified` `lib/features/notifications/domain/vm_event_notification.dart`
- `modified` `lib/infrastructure/quickemu/vm_event_log.dart`
- `modified` `lib/infrastructure/storage/vm_config.dart`
- `new` `lib/shared/widgets/vm_state_label.dart`

## feature:automation — 30 files

- `modified` `lib/features/automation/application/ports/automation_backend.dart`
- `modified` `lib/features/automation/domain/automation_event.dart`
- `modified` `lib/features/automation/domain/automation_profile.dart`
- `new` `lib/features/automation/domain/automation_profile_checks.dart`
- `new` `lib/features/automation/domain/automation_profile_provision.dart`
- `modified` `lib/features/automation/domain/automation_run.dart`
- `modified` `lib/features/automation/domain/dev_purposes.dart`
- `modified` `lib/features/automation/domain/profile_validation.dart`
- `modified` `lib/features/automation/infrastructure/quickprovision_backend.dart`
- `modified` `lib/features/automation/presentation/automation_cards.dart`
- `new` `lib/features/automation/presentation/automation_cards_evidence.dart`
- `new` `lib/features/automation/presentation/automation_cards_external.dart`
- `new` `lib/features/automation/presentation/automation_cards_run.dart`
- `new` `lib/features/automation/presentation/automation_cards_run_sections.dart`
- `modified` `lib/features/automation/presentation/automation_form_advanced.dart`
- `modified` `lib/features/automation/presentation/automation_form_checks.dart`
- `new` `lib/features/automation/presentation/automation_form_checks_dialog.dart`
- `new` `lib/features/automation/presentation/automation_form_checks_dialog_fields.dart`
- `new` `lib/features/automation/presentation/automation_form_checks_fields.dart`
- `modified` `lib/features/automation/presentation/automation_form_provision.dart`
- `new` `lib/features/automation/presentation/automation_form_provision_commands.dart`
- `new` `lib/features/automation/presentation/automation_form_provision_files.dart`
- `new` `lib/features/automation/presentation/automation_form_provision_sysctl.dart`
- `new` `lib/features/automation/presentation/automation_form_provision_users.dart`
- `new` `lib/features/automation/presentation/automation_form_toml.dart`
- `modified` `lib/features/automation/presentation/automation_page.dart`
- `modified` `lib/features/automation/presentation/automation_ppm_preview.dart`
- `new` `lib/features/automation/providers/automation_controller.dart`
- `new` `lib/features/automation/providers/automation_controller_env.dart`
- `modified` `lib/features/automation/providers/automation_providers.dart`

## core:shared — 23 files

- `modified` `lib/core/constants/preference_keys.dart`
- `modified` `lib/core/telemetry/legacy_policy.dart`
- `modified` `lib/features/diagnostics/providers/diagnostics_providers.dart`
- `modified` `lib/features/machines/providers/api_routing_backend_provider.dart`
- `modified` `lib/features/machines/providers/guest_scheduler.dart`
- `modified` `lib/features/machines/providers/tracked_backend_provider.dart`
- `modified` `lib/features/notifications/providers/notification_providers.dart`
- `modified` `lib/shared/dialogs/confirm_dialog.dart`
- `modified` `lib/shared/dialogs/pin_dialog.dart`
- `modified` `lib/shared/dialogs/plain_text_dialog.dart`
- `modified` `lib/shared/dialogs/validated_text_dialog.dart`
- `modified` `lib/shared/forms/extra_disks_editor.dart`
- `modified` `lib/shared/forms/extra_nics_editor.dart`
- `modified` `lib/shared/forms/path_picker_field.dart`
- `modified` `lib/shared/forms/port_forward_editor.dart`
- `modified` `lib/shared/forms/row_list_editor.dart`
- `modified` `lib/shared/forms/shared_dirs_editor.dart`
- `modified` `lib/shared/forms/size_field.dart`
- `modified` `lib/shared/forms/usb_device_editor.dart`
- `new` `lib/shared/providers/secret_store_provider.dart`
- `new` `lib/shared/widgets/dispose_on_unmount.dart`
- `deleted` `lib/shared/widgets/responsive_action.dart`
- `new` `lib/shared/widgets/sparkline.dart`

## infra:backend — 23 files

- `modified` `lib/features/diagnostics/infrastructure/system_host_probe.dart`
- `modified` `lib/features/machines/presentation/shared/process_output_dialog.dart`
- `modified` `lib/infrastructure/media/recording_rotation.dart`
- `modified` `lib/infrastructure/media/video_encoder.dart`
- `modified` `lib/infrastructure/networking/minisign_verify.dart`
- `modified` `lib/infrastructure/networking/quickgui_releases.dart`
- `modified` `lib/infrastructure/networking/update_install.dart`
- `deleted` `lib/infrastructure/persistence/preferences_repository.dart`
- `deleted` `lib/infrastructure/platform/host_platform.dart`
- `modified` `lib/infrastructure/process/host_process.dart`
- `new` `lib/infrastructure/process/process_fingerprint.dart`
- `modified` `lib/infrastructure/process/system_process_runner.dart`
- `modified` `lib/infrastructure/quickemu/api/quickemu_api_client.dart`
- `modified` `lib/infrastructure/quickemu/quickemu_backend.dart`
- `modified` `lib/infrastructure/quickemu/quickemu_backend_data.dart`
- `modified` `lib/infrastructure/quickemu/quickemu_backend_guest.dart`
- `modified` `lib/infrastructure/quickemu/quickemu_backend_launch.dart`
- `modified` `lib/infrastructure/quickemu/quickemu_backend_ops.dart`
- `modified` `lib/infrastructure/quickemu/quickemu_backend_vmops.dart`
- `modified` `lib/infrastructure/quickemu/quickemu_parser.dart`
- `modified` `lib/infrastructure/secrets/file_secret_store.dart`
- `modified` `lib/infrastructure/secrets/secret_store.dart`
- `modified` `lib/infrastructure/storage/conf_document.dart`

## lib:other — 20 files

- `modified` `bin/quickgui_cli.dart`
- `modified` `lib/features/diagnostics/domain/capability_skew.dart`
- `modified` `lib/features/diagnostics/presentation/report_problem_dialog.dart`
- `modified` `lib/features/home/presentation/dashboard_page.dart`
- `new` `lib/features/machines/application/conf_sync.dart`
- `modified` `lib/features/machines/application/delete_vm.dart`
- `modified` `lib/features/machines/application/ports/forwarding_backend.dart`
- `modified` `lib/features/machines/application/ports/virtualization_backend.dart`
- `modified` `lib/features/machines/application/structured_action.dart`
- `modified` `lib/features/machines/application/structured_or_legacy.dart`
- `modified` `lib/features/machines/domain/backend_envelopes.dart`
- `modified` `lib/features/machines/domain/guest_df.dart`
- `modified` `lib/features/machines/domain/guest_free.dart`
- `modified` `lib/features/machines/domain/guest_loadavg.dart`
- `modified` `lib/features/machines/domain/guest_windows.dart`
- `modified` `lib/features/machines/domain/library_pool.dart`
- `new` `lib/features/machines/domain/vom_probe.dart`
- `modified` `lib/features/machines/presentation/shared/conf_edit_dialog.dart`
- `modified` `lib/features/machines/presentation/shared/ssh_connect_dialog.dart`
- `new` `lib/features/machines/presentation/shared/vom_probe_badge.dart`

## feature:catalog — 13 files

- `modified` `assets/catalog/tag-vocabulary.json`
- `modified` `lib/features/catalog/application/load_catalog.dart`
- `modified` `lib/features/catalog/domain/catalog_curation.dart`
- `new` `lib/features/catalog/domain/catalog_grouping.dart`
- `modified` `lib/features/catalog/domain/catalog_metadata.dart`
- `modified` `lib/features/catalog/domain/option.dart`
- `modified` `lib/features/catalog/domain/os_family.dart`
- `modified` `lib/features/catalog/presentation/catalog_filters.dart`
- `new` `lib/features/catalog/presentation/catalog_metadata_dialog.dart`
- `modified` `lib/features/catalog/presentation/operating_system_selection.dart`
- `modified` `lib/features/catalog/presentation/option_selection.dart`
- `new` `lib/features/catalog/presentation/option_selection_media.dart`
- `modified` `lib/features/catalog/presentation/version_selection.dart`

## feature:settings-shell — 13 files

- `modified` `lib/app/bootstrap/app_bootstrap.dart`
- `renamed` `lib/app/bootstrap/perf_reporter.dart` (from `lib/core/telemetry/perf_reporter.dart`)
- `modified` `lib/app/shell/app_shell.dart`
- `modified` `lib/features/settings/application/ports/preferences_repository.dart`
- `modified` `lib/features/settings/domain/ui_preferences.dart`
- `modified` `lib/features/settings/presentation/managed_networks_dialog.dart`
- `modified` `lib/features/settings/presentation/settings_page.dart`
- `modified` `lib/features/settings/presentation/settings_panels.dart`
- `new` `lib/features/settings/presentation/settings_sections.dart`
- `modified` `lib/features/settings/presentation/settings_updates.dart`
- `modified` `lib/features/settings/providers/ui_preferences_providers.dart`
- `modified` `lib/infrastructure/settings/json_preferences_repository.dart`
- `modified` `lib/infrastructure/settings/shared_preferences_repository.dart`

## feature:vnc-console — 13 files

- `modified` `lib/features/machines/presentation/details/vm_console_input.dart`
- `new` `lib/features/machines/presentation/details/vm_console_monitors.dart`
- `modified` `lib/features/machines/presentation/details/vm_console_page.dart`
- `new` `lib/features/machines/presentation/details/vm_console_recording.dart`
- `modified` `lib/features/machines/presentation/details/vm_console_ui.dart`
- `modified` `lib/features/machines/presentation/details/vm_serial_console.dart`
- `modified` `lib/infrastructure/vnc/console_scale.dart`
- `new` `lib/infrastructure/vnc/framebuffer_composite.dart`
- `modified` `lib/infrastructure/vnc/keymap.dart`
- `modified` `lib/infrastructure/vnc/ppm.dart`
- `modified` `lib/infrastructure/vnc/reconnect_policy.dart`
- `modified` `lib/infrastructure/vnc/rfb_client.dart`
- `modified` `lib/infrastructure/vnc/sendkey_names.dart`

## feature:shared-ui-kit — 13 files

- `new` `lib/shared/components/atoms/destructive_button.dart`
- `new` `lib/shared/components/atoms/dialog_cancel_button.dart`
- `new` `lib/shared/components/atoms/labeled_icon_button.dart`
- `new` `lib/shared/components/molecules/animated_frames.dart`
- `new` `lib/shared/components/molecules/autocomplete_search_bar.dart`
- `modified` `lib/shared/components/molecules/copy_chip.dart`
- `new` `lib/shared/components/molecules/dense_checkbox_tile.dart`
- `new` `lib/shared/components/molecules/dense_menu_item.dart`
- `modified` `lib/shared/components/molecules/empty_state.dart`
- `new` `lib/shared/components/molecules/error_retry_tile.dart`
- `new` `lib/shared/components/molecules/filter_search_field.dart`
- `new` `lib/shared/components/molecules/inline_note.dart`
- `new` `lib/shared/components/molecules/notice_banner.dart`

## feature:create-downloads — 11 files

- `deleted` `lib/features/create/application/import_image.dart`
- `modified` `lib/features/create/domain/os_detect.dart`
- `modified` `lib/features/create/domain/ovf_descriptor.dart`
- `modified` `lib/features/create/presentation/create_page.dart`
- `modified` `lib/features/create/presentation/create_wizard_page.dart`
- `new` `lib/features/create/presentation/create_wizard_steps.dart`
- `modified` `lib/features/create/presentation/download_controls.dart`
- `modified` `lib/features/create/presentation/download_flow.dart`
- `new` `lib/features/create/presentation/import_image.dart`
- `new` `lib/features/create/presentation/museum_metadata_card.dart`
- `modified` `lib/features/downloads/providers/download_tasks_provider.dart`

## other — 7 files

- `modified` `AGENTS.md`
- `modified` `CONTRIBUTING.md`
- `modified` `analysis_options.yaml`
- `modified` `assets/capabilities/capability_manifest.json`
- `modified` `linux/CMakeLists.txt`
- `modified` `pubspec.lock`
- `modified` `pubspec.yaml`

## docs — 7 files

- `modified` `docs/adr/0002-windows-support.md`
- `modified` `docs/architecture/overview.md`
- `modified` `docs/backend-integration/quickemu.md`
- `new` `docs/backlog-quickgui.md`
- `modified` `docs/capability_matrix.md`
- `new` `docs/features/`
- `modified` `docs/quickgui-evaluation.md`

## feature:activity — 6 files

- `modified` `lib/features/activity/presentation/activity_page.dart`
- `modified` `lib/features/activity/presentation/activity_tiles.dart`
- `modified` `lib/features/activity/presentation/operation_tile.dart`
- `modified` `lib/features/activity/providers/activity_providers.dart`
- `new` `lib/features/activity/providers/activity_providers_history.dart`
- `new` `lib/features/activity/providers/activity_providers_watch.dart`

## golden-artifact — 4 files

- `deleted` `test/golden/failures/interfaces_light_isolatedDiff.png`
- `deleted` `test/golden/failures/interfaces_light_maskedDiff.png`
- `deleted` `test/golden/failures/interfaces_light_masterImage.png`
- `deleted` `test/golden/failures/interfaces_light_testImage.png`

## i18n — 3 files

- `modified` `assets/translations/en.po`
- `modified` `assets/translations/es.po`
- `modified` `assets/translations/quickgui.pot`

## tooling — 2 files

- `modified` `tool/i18n_catalog.dart`
- `modified` `tool/update_localizations.dart`

## generated — 1 files

- `modified` `lib/features/catalog/domain/tag_vocabulary.g.dart`

TOTAL: 371 entries
