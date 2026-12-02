// Update check + result dialog. Same library, extension on
// _SettingsPageState.
// ignore_for_file: invalid_use_of_protected_member
part of 'settings_page.dart';

extension on _SettingsPageState {
  /// QGUI-UPD-001/002/101: the result dialog keeps its own state — a
  /// failed check offers Retry without leaving the dialog, errors are
  /// classified (connection vs service vs unexpected response) and the
  /// last check timestamp stays visible.
  Future<void> _checkUpdates() async {
    var checking = true;
    var latest = '';
    String? error;
    String? errorDetail;
    DateTime? checkedAt;
    var notes = '';
    var assets = const <ReleaseAsset>[];
    var updating = false;
    double? downloadProgress;
    String? updateStatus;
    var isPrerelease = false;
    final current = ref.read(hostProbeProvider).appVersion;
    final channel = ref.read(installChannelProvider);
    // PLAT-04: release channel — stable hits /latest (GitHub skips
    // prereleases there); beta scans the newest non-draft entry.
    var updateChannel =
        await ref
            .read(preferencesRepositoryProvider)
            .getAs<String>(prefUpdateChannel) ??
        'stable';
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          Future<void> check() async {
            setState(() => checking = true);
            final r = await ref.read(latestReleaseProvider)(
              includePrerelease: updateChannel == 'beta',
            );
            if (context.mounted) {
              setState(() {
                latest = r.version;
                error = r.errorKind;
                errorDetail = r.errorDetail;
                notes = r.notes;
                assets = r.assets;
                isPrerelease = r.prerelease;
                checkedAt = clock.now();
                checking = false;
              });
            }
          }

          /// Downloads the channel-matching artifact with size+magic
          /// verification, or delegates to `flatpak update` — never
          /// touches the running install (PLAT-04).
          Future<void> startUpdate() async {
            if (channel == InstallChannel.flatpak) {
              setState(() {
                updating = true;
                updateStatus = null;
              });
              final res = await runHost('flatpak', [
                'update',
                '-y',
                'io.github.quickemu_project.Quickgui',
              ]);
              if (!context.mounted) return;
              setState(() {
                updating = false;
                updateStatus = res.exitCode == 0
                    ? context.t(
                        'Update installed — restart the app to run the new version.',
                      )
                    : context.t(
                        'Update failed (exit {0}): {1}',
                        args: [
                          '${res.exitCode}',
                          '${res.stderr}${res.stdout}'.trim(),
                        ],
                      );
              });
              return;
            }
            final asset = pickAssetForChannel(assets, channel);
            if (asset == null) {
              setState(() {
                updateStatus = context.t(
                  'No downloadable package for this install method — use the releases page.',
                );
              });
              return;
            }
            final dir = await FilePicker.getDirectoryPath(
              dialogTitle: context.t('Choose download folder'),
            );
            // The dialog can be dismissed while the native picker is
            // still open — bail before touching the dead setState.
            if (dir == null || dir.isEmpty || !context.mounted) return;
            final path = p.join(dir, asset.name);
            setState(() {
              updating = true;
              downloadProgress = 0;
              updateStatus = null;
            });
            // Signed-by-release checksums when upstream publishes them:
            // the SHA256SUMS manifest pins the artifact digest; absent
            // or unreachable it degrades to size+magic (stated as-is).
            final checksums = await fetchReleaseChecksums(assets);
            final failure = await downloadReleaseAsset(
              asset,
              path,
              channel,
              expectedSha256: checksums.sums[asset.name],
              onProgress: (received, total) {
                // received can exceed the announced total (stale
                // metadata, replaced asset) — the indicator asserts
                // value <= 1.0.
                if (context.mounted && total > 0) {
                  setState(
                    () => downloadProgress = (received / total).clamp(0.0, 1.0),
                  );
                }
              },
            );
            if (!context.mounted) return;
            if (failure != null) {
              setState(() {
                updating = false;
                downloadProgress = null;
                updateStatus = switch (failure) {
                  'mismatch' => context.t(
                    'Download failed verification — the file was discarded.',
                  ),
                  'connection' => context.t(
                    'Download failed — check your internet connection.',
                  ),
                  _ => context.t('Download failed — try again later.'),
                };
              });
              return;
            }
            if (channel == InstallChannel.appimage) {
              await runHost('chmod', ['+x', path]);
            }
            // Hand the verified artifact to the OS: .deb/.rpm open in
            // the system installer, archives and AppImages land in a
            // file-manager window.
            final openTarget =
                (channel == InstallChannel.deb || channel == InstallChannel.rpm)
                ? path
                : p.dirname(path);
            await runHost('xdg-open', [openTarget]);
            if (!context.mounted) return;
            setState(() {
              updating = false;
              downloadProgress = null;
              updateStatus = checksums.signed
                  ? context.t(
                      'Saved and verified (signed manifest) — the installer or folder has been opened.',
                    )
                  : context.t(
                      'Saved and verified — the installer or folder has been opened.',
                    );
            });
          }

          if (checking && latest.isEmpty && error == null) {
            // First frame — kick the initial request.
            Future.microtask(check);
          }
          final errorText = _updateErrorText(context, error);
          final updateAvailable = latest.isNotEmpty && latest != current;
          return QDialog(
            title: context.t('Check for updates'),
            width: 420,
            actions: [
              if (!checking && error != null && !updating)
                TextButton.icon(
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(context.t('Retry')),
                  onPressed: check,
                ),
              // Any failure (or a successful-but-old check) can still
              // be resolved by hand on the public releases page.
              if (!checking && (error != null || latest.isNotEmpty))
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse(
                      'https://github.com/quickemu-project/quickgui/releases',
                    ),
                  ),
                  child: Text(context.t('Open releases page')),
                ),
              if (!checking && updateAvailable && !updating)
                TextButton.icon(
                  icon: const Icon(Icons.system_update_alt, size: 18),
                  label: Text(
                    channel == InstallChannel.flatpak
                        ? context.t('Update via Flatpak')
                        : context.t('Download update'),
                  ),
                  onPressed: startUpdate,
                ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t('Dismiss')),
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'stable',
                      label: Text(context.t('Stable')),
                    ),
                    ButtonSegment(
                      value: 'beta',
                      label: Text(context.t('Beta')),
                    ),
                  ],
                  selected: {updateChannel},
                  onSelectionChanged: updating
                      ? null
                      : (sel) {
                          setState(() => updateChannel = sel.first);
                          unawaited(
                            ref
                                .read(preferencesRepositoryProvider)
                                .set(prefUpdateChannel, sel.first)
                                .catchError((_) {}),
                          );
                          check();
                        },
                ),
                const SizedBox(height: 8),
                if (checking)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                  _updateResultBody(
                    context,
                    errorText,
                    errorDetail,
                    checkedAt,
                    current,
                    latest,
                    notes,
                    updateAvailable,
                    updating,
                    downloadProgress,
                    updateStatus,
                    isPrerelease,
                  ),
              ],
            ),
          );
        },
      ),
    );
    // Persist the outcome on the tile itself so reopening Settings
    // shows what the last check found without re-running it (VISTA-036).
    if (!mounted) return;
    if (checkedAt != null) {
      setState(() {
        _lastUpdateCheck = switch ((error, latest)) {
          (final String e, _) => context.t(
            'Last check failed — {0}',
            args: [e],
          ),
          (_, final String v) when v.isNotEmpty && v != current => context.t(
            'Last check: {0} available',
            args: [v],
          ),
          _ => context.t('Last check: up to date'),
        };
      });
      // Persisted across launches so a failed/out-of-date check is still
      // reported on the tile after relaunch (VISTA-037).
      unawaited(
        ref
            .read(preferencesRepositoryProvider)
            .set(prefLastUpdateCheck, _lastUpdateCheck)
            .catchError((_) {}),
      );
    }
  }

  /// Localised explanation for each update-check failure kind.
  String _updateErrorText(BuildContext context, String? error) {
    return switch (error) {
      'connection' => context.t(
        'Could not reach the update service — check your internet connection.',
      ),
      'timeout' => context.t(
        'The update service did not respond in time — try again later.',
      ),
      'tls' => context.t(
        'The update service failed the security check — do not retry on an untrusted network.',
      ),
      'service' => context.t(
        'The update service is temporarily unavailable (HTTP error).',
      ),
      'rejected' => context.t(
        'The update service rejected the request — retrying later may not help; check the releases page.',
      ),
      'response' => context.t(
        'The update service returned an unexpected response.',
      ),
      'unknown' => context.t('The update check failed unexpectedly.'),
      _ => '',
    };
  }

  /// Post-check result body — error text or installed/latest pair,
  /// the raw error detail, and the relative last-checked label (an
  /// absolute timestamp would make capture tests non-deterministic).
  Widget _updateResultBody(
    BuildContext context,
    String errorText,
    String? errorDetail,
    DateTime? checkedAt,
    String current,
    String latest,
    String notes,
    bool updateAvailable,
    bool updating,
    double? downloadProgress,
    String? updateStatus,
    bool prerelease,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          errorText.isNotEmpty
              ? errorText
              : prerelease
              ? context.t(
                  'Installed: {0}\nLatest: {1} (beta)',
                  args: [current, latest],
                )
              : context.t(
                  'Installed: {0}\nLatest: {1}',
                  args: [current, latest],
                ),
        ),
        if (errorDetail != null && errorDetail.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SelectableText(
              errorDetail,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (updateAvailable && notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 140),
              child: SingleChildScrollView(
                child: SelectableText(
                  notes,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          ),
        if (updating)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(value: downloadProgress),
          ),
        if (updateStatus != null && updateStatus.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              updateStatus,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (checkedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context.t(
                'Last checked: {0}',
                args: [formatOperationAgo(context, checkedAt)],
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}
