// Form section builders for the automation page (OS pickers, fields,
// checks, actions). Same library, extension on _AutomationPageState.
// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _AutomationPageState {
  /// OS/version picker buttons — version stays disabled until an OS
  /// is picked.

  /// Preview/start buttons — the blocked primary action explains what
  /// is missing via DisabledReason (UX-002), and the same reason
  /// appears as on-page text because tooltips are easy to miss.
  Widget _actionRow(AutomationUiState ui) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.preview),
          label: Text(context.t('Preview plan')),
          onPressed: _formValid && !ui.busy ? _previewPlan : null,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.code),
          label: Text(context.t('Edit TOML')),
          onPressed: _formValid && !ui.busy ? _editToml : null,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.upload_file),
          label: Text(context.t('Import')),
          onPressed: ui.busy ? null : _importToml,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.save_alt),
          label: Text(context.t('Export')),
          onPressed: _formValid && !ui.busy ? _exportToml : null,
        ),
        // Attach binds to a VM that is already installed — unlike the
        // pipeline run it needs no OS pick, so it stays enabled with
        // an incomplete form.
        OutlinedButton.icon(
          icon: const Icon(Icons.cable),
          label: Text(context.t('Attach to VM')),
          onPressed: ui.busy ? null : _startAttach,
        ),
        if (ui.rawTomlModified)
          ActionChip(
            avatar: const Icon(Icons.edit_note, size: 16),
            label: Text(context.t('TOML modified manually')),
            // AUT-TOML-002: regenerating discards hand edits — confirm
            // rather than silently reverting the source of truth.
            onPressed: _confirmRegenerateToml,
          ),
        if (_formValid && !ui.busy)
          FilledButton.icon(
            icon: Icon(
              ui.plan?.interactive == true
                  ? Icons.touch_app_outlined
                  : Icons.play_arrow,
            ),
            label: Text(
              ui.plan?.interactive == true
                  ? context.t('Download & launch installer')
                  : context.t('Start automation run'),
            ),
            onPressed: _startRun,
          )
        else
          DisabledReason(
            reason: ui.busy
                ? context.t('An operation is in progress')
                : context.t('Pick an operating system, a version and a name'),
            child: FilledButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: Text(context.t('Start automation run')),
              onPressed: null,
            ),
          ),
        if (ui.busy)
          const Padding(
            padding: EdgeInsets.all(8),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        if (!_formValid && !ui.busy)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              context.t('Pick an operating system and a version to continue'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  /// Latest automation entry from the Activity history, linked so the
  /// user can reopen the full record instead of re-running blindly.
  Widget _lastRunCard(BuildContext context) {
    final history = ref
        .watch(activityProvider)
        .history
        .where((e) => e.kind == OperationKind.automation)
        .toList();
    // Placeholder when there is no history yet — hiding the card leaves
    // a dead area at the bottom of the page.
    if (history.isEmpty) {
      return Card(
        margin: const EdgeInsets.only(top: 16),
        // A border-only card reads as a placeholder, distinct from a
        // card holding real run data (VISTA-037).
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        elevation: 0,
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        child: ListTile(
          leading: Icon(
            Icons.history,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          title: Text(context.t('Last run')),
          subtitle: Text(
            context.t('No automation runs yet — results will appear here.'),
          ),
        ),
      );
    }
    final last = history.last;
    final (icon, color, label) = switch (last.status) {
      OperationStatus.succeeded => (
        Icons.check_circle,
        Colors.green,
        context.t('completed'),
      ),
      OperationStatus.cancelled => (
        Icons.cancel,
        Theme.of(context).colorScheme.onSurfaceVariant,
        context.t('cancelled'),
      ),
      _ => (
        Icons.error,
        Theme.of(context).colorScheme.error,
        context.t('failed'),
      ),
    };
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(
          context.t('Last run: {0}', args: [last.target]),
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${context.t('Automation run')} · $label — '
          '${last.completedAt.toLocal().toString().substring(0, 16)}'
          '${last.message.isEmpty ? '' : '\n${last.message}'}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: TextButton(
          child: Text(context.t('Open activity')),
          onPressed: () => GoRouter.maybeOf(context)?.go('/activity'),
        ),
      ),
    );
  }

  Widget _dlgField(
    TextEditingController c,
    String label, {
    int maxLines = 1,
    ValueChanged<String>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: c,
      maxLines: maxLines,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  Widget _field(
    TextEditingController c,
    String label, {
    double width = 200,
    bool obscure = false,
    int maxLines = 1,
  }) {
    // VISTA-027 V-200-2: the input label lives inside the border — at
    // large text scales a fixed 110px field truncates it ("CPU …").
    // Scale the field width with the text scaler (capped) so the label
    // always fits.
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return SizedBox(
      width: width * scale,
      child: TextField(
        controller: c,
        obscureText: obscure,
        maxLines: obscure ? 1 : maxLines,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
  }
}
