import 'package:quickgui/features/catalog/domain/option.dart';

class Version {
  Version(this.version) : options = [];

  final String version;
  final List<Option> options;

  /// Whether the release name itself declares long-term support
  /// (`24.03-LTS`, `noble-lts`, `lts`…). Only surfaces data quickget
  /// already emits in the version string — never inferred from numbers.
  bool get declaresLts => RegExp(
    r'(?:^|[-_\s])lts(?:$|[-_\s\d])',
    caseSensitive: false,
  ).hasMatch(version);
}
