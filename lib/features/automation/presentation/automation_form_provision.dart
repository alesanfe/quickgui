// Structured provision editors (files/commands/users/sysctl) for the automation page.
// Same library (`part of` automation_page), extension on
// _AutomationPageState — split out of automation_form.dart.
part of 'automation_page.dart';

extension on _AutomationPageState {
  /// AUT-FILE-001: structured editor for `[[provision.files]]` —
  /// host→guest file staging. Rows edit in a small dialog; the list
  /// lands in the generated TOML verbatim.
}
