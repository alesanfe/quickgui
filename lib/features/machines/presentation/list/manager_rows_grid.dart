// Grid-tile rendering for the VM manager — thumbnail,
// Same library (`part of` manager), extension on _ManagerState.
// Extension members on _ManagerState are part of the same
// library, but `setState` is @protected on State and the analyzer
// does not treat extension code as State instance members.
// ignore_for_file: invalid_use_of_protected_member
part of 'manager.dart';

extension on _ManagerState {
  /// ORG-06: compact grid tile — thumbnail/icon, name, state, specs
  /// and the same action menu as list rows. Fixed width so Wrap can
  /// lay out however many fit; selection mode swaps the leading
  /// affordance for a checkbox like the list rows do.
  Widget _gridTile(String currentVm, Color buttonColor) {
    final active = _activeVms.containsKey(currentVm);
    final busyOp = ref.watch(busyOperationProvider(currentVm));
    final vmInfo = active ? _activeVms[currentVm]! : VmInfo();
    final connectInfo = active
        ? [
            if (vmInfo.spicePort != null)
              '${context.t('SPICE port')}: ${vmInfo.spicePort!}',
            if (vmInfo.sshPort != null)
              '${context.t('SSH port')}: ${vmInfo.sshPort!}',
            ...vmInfo.other,
          ].join(' ')
        : '';
    final osIcon = OsIcon(code: currentVm, icons: ref.read(osIconsProvider));
    final selected = currentVm == _selectedVm;
    return SizedBox(
      width: 220,
      child: Card(
        elevation: selected ? 2 : 0,
        color: selected
            ? Theme.of(context).colorScheme.secondaryContainer
            : null,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if (!context.isExpandedUp && GoRouter.maybeOf(context) != null) {
              context.push('/machines/${Uri.encodeComponent(currentVm)}');
            } else {
              setState(() => _selectedVm = currentVm);
            }
          },
          child: Opacity(
            opacity: busyOp != null ? 0.45 : 1,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (_selectionMode)
                        Checkbox(
                          value: _selection.contains(currentVm),
                          onChanged: (value) => setState(() {
                            if (value == true) {
                              _selection.add(currentVm);
                            } else {
                              _selection.remove(currentVm);
                            }
                          }),
                        )
                      else
                        _rowLeading(currentVm, osIcon),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              currentVm,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            _gridStateLabel(currentVm),
                          ],
                        ),
                      ),
                      _journalBadge(currentVm),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_vmDetails[currentVm]?['cpu_cores'] ?? '—'} CPU · ${_vmDetails[currentVm]?['ram'] ?? '—'} RAM',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  _userTagBadges(currentVm),
                  _catalogTagBadges(currentVm),
                  if (busyOp != null)
                    Text(
                      operationKindLabel(context, busyOp.kind),
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (!active)
                        reasonedIconButton(
                          context: context,
                          icon: Icons.play_arrow_outlined,
                          color: buttonColor,
                          tooltip: context.t('Start the virtual machine'),
                          semanticLabel: context.t('Start the virtual machine'),
                          disabledReason: context.t(
                            'An operation is in progress',
                          ),
                          onPressed: busyOp != null
                              ? null
                              : () => _startVm(currentVm),
                        )
                      else
                        reasonedIconButton(
                          context: context,
                          icon: Icons.stop_circle,
                          color: Colors.red,
                          tooltip: context.t(
                            'Shut down gracefully (ACPI) or force-stop',
                          ),
                          semanticLabel: 'Stop',
                          disabledReason: context.t(
                            'An operation is in progress',
                          ),
                          onPressed: busyOp != null
                              ? null
                              : () => _stopVm(currentVm),
                        ),
                      VmActionsMenu(
                        icon: Icon(
                          Icons.more_vert,
                          semanticLabel: context.t('More actions'),
                        ),
                        tooltip: context.t('More actions'),
                        constraints: const BoxConstraints(maxHeight: 560),
                        onSelected: (choice) =>
                            _vmMenuAction(currentVm, choice),
                        itemBuilder: (context) => _vmMenuItems(
                          context,
                          currentVm,
                          active: active,
                          vmInfo: vmInfo,
                          connectInfo: connectInfo,
                          sshy: _sshVms.contains(currentVm),
                          buttonColor: buttonColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _gridStateLabel(String vm) {
    return Semantics(
      liveRegion: true,
      child: Text(
        vmStateLabel(context, _vmStates[vm] ?? 'stopped'),
        style: TextStyle(
          fontSize: 12,
          color: vmStateColor(context, _vmStates[vm]),
        ),
      ),
    );
  }
}
