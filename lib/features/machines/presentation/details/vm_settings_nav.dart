// Navigation/search UI: section rail, body layout and action bar.
// Same library, extension on _VmSettingsPageState.
// ignore_for_file: invalid_use_of_protected_member
part of 'vm_settings_page.dart';

extension on _VmSettingsPageState {
  void _scrollToSection(String? title) {
    final key = _sectionKeys[title];
    if (key?.currentContext != null) {
      Scrollable.ensureVisible(
        key!.currentContext!,
        duration: const Duration(milliseconds: 300),
        alignment: 0.1,
      );
    }
  }

  /// Whether a field passes the search filter — fields with errors
  /// always stay visible so a filter can never hide an active problem.
  bool _matchesSearch(String key, String label) {
    if (_search.isEmpty || _errors.containsKey(key)) return true;
    final q = _search.toLowerCase();
    return key.toLowerCase().contains(q) ||
        label.toLowerCase().contains(q) ||
        (_controllers[key]?.text.toLowerCase().contains(q) ?? false);
  }

  /// Advanced toggle + config-docs link shown in the app bar.
  List<Widget> _appBarActions() {
    return [
      Tooltip(
        message: context.t(
          'Show all options, including ones not covered by the basic editor',
        ),
        child: Row(
          children: [
            Text(context.t('Advanced')),
            Switch(
              value: _advanced,
              onChanged: (v) => setState(() => _advanced = v),
            ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      IconButton(
        tooltip: context.t('Open config documentation'),
        icon: Icon(
          Icons.help_outline,
          semanticLabel: context.t('Open config documentation'),
        ),
        onPressed: () => launchUrl(
          Uri.parse(
            'https://github.com/quickemu-project/quickemu/blob/master/docs/quickemu_conf.5.md',
          ),
          mode: LaunchMode.externalApplication,
        ),
      ),
    ];
  }

  /// Page body — loading spinner, load-failure retry, or the form
  /// with its section list and (on wide layouts) the jump rail
  /// (VISTA-036).
  Widget _body(List<_Section> sections, List<String>? filter) {
    return _loading
        ? const Center(child: CircularProgressIndicator())
        : _loadFailed
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.t('Unable to load configuration')),
                const SizedBox(height: 8),
                FilledButton(onPressed: _load, child: Text(context.t('Retry'))),
              ],
            ),
          )
        : Form(
            key: _form,
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Wide layouts get a persistent section rail —
                // nine stacked cards need a page-length scroll
                // and the jump chips disappear once scrolled
                // past (VISTA-036).
                final list = ListView(
                  padding: const EdgeInsets.all(16),
                  children: _listChildren(sections, filter),
                );
                final wide =
                    AppBreakpoints.isWide(constraints.maxWidth) &&
                    filter == null;
                if (!wide) return list;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionRail(sections),
                    const VerticalDivider(width: 1),
                    Expanded(child: list),
                  ],
                );
              },
            ),
          );
  }

  /// Scrollable section list — info card, search, jump chips, the
  /// section cards and the raw-config link (ALLSET-004).
  List<Widget> _listChildren(List<_Section> sections, List<String>? filter) {
    return [
      Card(
        child: ListTile(
          leading: const Icon(Icons.info_outline),
          title: Text(context.t('Changes take effect at the next start')),
          subtitle: Text(
            context.t(
              'Stop the machine before changing disks, firmware or network configuration.',
            ),
          ),
        ),
      ),
      // Section jump bar + settings search (ALLSET-004):
      // chips scroll to their card, the field filters by
      // label, key or current value without hiding errors.
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: TextField(
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search),
            hintText: context.t('Search settings'),
            border: const OutlineInputBorder(),
            suffixIcon: _search.isEmpty
                ? null
                : IconButton(
                    tooltip: context.t('Clear search'),
                    icon: Icon(
                      Icons.clear,
                      semanticLabel: context.t('Clear search'),
                    ),
                    onPressed: () => setState(() => _search = ''),
                  ),
          ),
          onChanged: (v) => setState(() => _search = v),
        ),
      ),
      if (filter == null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final s in sections)
                ActionChip(
                  label: Text(s.title),
                  onPressed: () => _scrollToSection(s.title),
                ),
              if (_advanced && _extraKeys.isNotEmpty)
                ActionChip(
                  label: Text(context.t('Advanced (other keys)')),
                  onPressed: () =>
                      _scrollToSection(context.t('Advanced (other keys)')),
                ),
            ],
          ),
        ),
      for (final section in sections)
        _SectionCard(
          key: _sectionKeys[section.title],
          title: section.title,
          header: section.id == 'resources' ? _resourcesHeader(context) : null,
          errorCount: section.fields
              .where((k) => _errors.containsKey(k))
              .length,
          fields: [
            for (final key in section.fields)
              if (_matchesSearch(key, _labelFor(context, key)))
                (key, _controllerFor(key)),
          ],
          state: this,
        ),
      if (_advanced && _extraKeys.isNotEmpty)
        _SectionCard(
          key: _sectionKeys[context.t('Advanced (other keys)')],
          title: context.t('Advanced (other keys)'),
          errorCount: _extraKeys.where((k) => _errors.containsKey(k)).length,
          fields: [
            for (final key in _extraKeys)
              if (_matchesSearch(key, key)) (key, _controllerFor(key)),
          ],
          state: this,
        ),
      const SizedBox(height: 24),

      if (_advanced)
        TextButton.icon(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (context) => VmConfigEditorDialog(
              vmName: widget.vmName,
              confPath: _confPath,
            ),
          ),
          icon: const Icon(Icons.code),
          label: Text(context.t('Edit raw configuration')),
        ),
    ];
  }

  /// Persistent section rail for wide layouts — section names plus
  /// error badges, tapping scrolls to the card.
  Widget _sectionRail(List<_Section> sections) {
    return SizedBox(
      width: 200,
      child: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          Text(
            context.t('Sections'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 4),
          for (final s in sections)
            Builder(
              builder: (context) {
                final errs = s.fields
                    .where((k) => _errors.containsKey(k))
                    .length;
                return ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  title: Text(s.title),
                  // Invalid fields surface in
                  // the rail too — scrolling to
                  // a section with errors is a
                  // fix path, not just a jump.
                  trailing: errs == 0
                      ? null
                      : Badge(
                          label: Text('$errs'),
                          backgroundColor: Theme.of(context).colorScheme.error,
                        ),
                  onTap: () => _scrollToSection(s.title),
                );
              },
            ),
          if (_advanced && _extraKeys.isNotEmpty)
            ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              title: Text(context.t('Advanced (other keys)')),
              onTap: () => _scrollToSection(context.t('Advanced (other keys)')),
            ),
        ],
      ),
    );
  }

  /// Fixed action bar (ALLSET-002): cancel/save always visible,
  /// unsaved-changes indicator and an error summary next to Save.
  Widget _actionBar() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            if (_errors.isNotEmpty)
              InputChip(
                avatar: Icon(
                  Icons.error_outline,
                  size: 18,
                  color: Theme.of(context).colorScheme.error,
                ),
                label: Text(
                  context.t('{0} invalid', args: ['${_errors.length}']),
                ),
                onPressed: () =>
                    _scrollToSection(_sectionOf(_errors.keys.first)),
              )
            else
              InputChip(
                avatar: Icon(
                  _isDirty ? Icons.edit : Icons.check_circle_outline,
                  size: 18,
                ),
                label: Text(
                  _isDirty
                      ? context.t('Unsaved changes')
                      : context.t('No changes'),
                ),
              ),
            const Spacer(),
            TextButton(
              onPressed: _onPopAttempt,
              child: Text(context.t('Cancel')),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              icon: const Icon(Icons.save),
              label: Text(context.t('Save')),
              onPressed: _saving || !_isDirty ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
