// Quick-start and popular-picks sections of the download controls.
// Same library, extension on _DownloadControlsState.
// ignore_for_file: invalid_use_of_protected_member
part of 'download_controls.dart';

extension on _DownloadControlsState {
  /// One-tap "quick start" cards for the most common guests — OS +
  /// latest version + recommended resources in a single tap. The
  /// customise dialog and pre-flight checks still run, so nothing is
  /// committed before the user confirms. Also fills the viewport that
  /// used to sit empty below the three-step row. This is the single
  /// fast-pick surface — the former "Popular:" chip row offered the
  /// same OSes a second way (VISTA dedup).
  Widget _quickStart(BuildContext context) {
    const codes = popularOsCodes;
    final catalogue = ref.watch(osCatalogueProvider);
    if (catalogue == null) return const SizedBox.shrink();
    return FutureBuilder<List<OperatingSystem>>(
      future: catalogue,
      builder: (context, snapshot) {
        final list = snapshot.data;
        if (list == null) return const SizedBox.shrink();
        final picks = [
          for (final code in codes)
            ...list.where((os) => os.code == code && os.versions.isNotEmpty),
        ];
        if (picks.isEmpty) return const SizedBox.shrink();
        final icons = ref.watch(osIconsProvider);
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.t('Quick start'),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final os in picks) _quickStartCard(context, os, icons),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _quickStartCard(
    BuildContext context,
    OperatingSystem os,
    Map<String, String> icons,
  ) {
    final version = recommendedVersionFor(os.code, os.versions);
    final profile = recommendedProfileFor(os.code, release: version.version);
    final resources = [
      if (profile.ram.isNotEmpty) profile.ram,
      if (profile.cpuCores.isNotEmpty)
        context.t('{0} CPU', args: [profile.cpuCores]),
      if (profile.diskSize.isNotEmpty) profile.diskSize,
    ].join(' · ');
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () {
          setState(() {
            _selectedOperatingSystem = os;
            _selectedVersion = version;
            _selectedOption = recommendedOptionFor(os.code, version.options);
          });
          _startDownload(context);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: OsIcon(code: os.code, icons: icons, size: 26),
              ),
              Text(
                // "Windows 11" already carries the version in its name —
                // appending "11" again would read "Windows 11 11".
                os.name.endsWith(version.version)
                    ? os.name
                    : '${os.name} ${version.version}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (resources.isNotEmpty)
                Text(resources, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }

  void _selectOs(OperatingSystem selection) {
    setState(() {
      _selectedOperatingSystem = selection;
      if (selection.versions.length == 1 &&
          selection.versions.firstOrNull?.options.length == 1) {
        _selectedVersion = selection.versions.first;
        _selectedOption = selection.versions.first.options.first;
      } else {
        _selectedVersion = null;
        _selectedOption = null;
      }
    });
  }

  /// Pre-flight checks, then the customisation dialog, then the
  /// download task page.
}
