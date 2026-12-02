// Check/preset section builders for the automation page (OS pickers, basic fields, check chips, custom check).
// Same library (`part of` automation_page), extension on
// _AutomationPageState — split out of automation_form.dart.
// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _AutomationPageState {
  /// AUT-VER-002: custom check dialog — opens [_CustomCheckDialog],
  /// then rejects name clashes against declared checks, generated
  /// preset/derive names and the default set before adding.
  Future<void> _addCustomCheck() async {
    final check = await showDialog<AutomationCheck>(
      context: context,
      builder: (_) => const _CustomCheckDialog(),
    );
    if (check == null || !mounted) return;
    // For presets the effective check name IS the preset name —
    // two "basic" markers would collide engine-side.
    final n = check.name;
    final type = check.type;
    final declared = <String>{
      ..._checks,
      for (final c in _customChecks) c.name,
    };
    var clash = declared.contains(n);
    String? clashWith;
    if (!clash && (type == 'preset' || type == 'derive')) {
      // A marker also fails engine-side when any declared check
      // carries a name the expansion generates — surface WHICH one
      // so the user knows what to uncheck.
      final generated = type == 'preset'
          ? enginePresetChecks[n] ?? const <String>[]
          : deriveCheckNames(n, check.derive);
      for (final gen in generated) {
        if (declared.contains(gen)) {
          clash = true;
          clashWith = gen;
          break;
        }
      }
    }
    if (!clash) {
      clash = defaultChecks(
        hostname: _hostname.text.trim(),
        os: _os?.code ?? '',
        packages: _csv(_packages),
      ).any((c) => c.name == n && type != 'preset');
    }
    if (clash) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            clashWith != null
                ? context.t(
                    '"{0}" also generates "{1}" — uncheck it first',
                    args: [n, clashWith],
                  )
                : context.t('A check named "{0}" already exists', args: [n]),
          ),
        ),
      );
      return;
    }
    setState(() => _customChecks.add(check));
  }
}
