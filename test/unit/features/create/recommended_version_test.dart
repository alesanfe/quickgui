import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/recommended_version.dart';
import 'package:quickgui/features/catalog/domain/version.dart';

List<Version> v(Iterable<String> names, [List<String> options = const []]) => [
  for (final n in names)
    Version(n)..options.addAll([for (final o in options) Option(o, '')]),
];

void main() {
  // Mirrors catalog/data/catalog.json ordering on purpose — the bug
  // these tests pin was trusting `.first` against these exact lists.
  test('ubuntu offers the newest LTS point release, not 14.04', () {
    final versions = v([
      '14.04',
      '16.04',
      '18.04',
      '20.04',
      '20.04.6',
      '22.04',
      '22.04.5',
      '24.04',
      '24.04.5.1',
      '24.04.5',
      '24.04.4',
      '24.04.3',
      '24.04.2',
      '26.04',
      '26.04.1',
      '25.10',
      '26.10',
      'daily-live',
    ]);
    expect(recommendedVersionFor('ubuntu', versions).version, '26.04.1');
  });

  test('fedora skips the beta and picks the newest stable', () {
    final versions = v(['45_Beta', '44', '43', '42']);
    expect(recommendedVersionFor('fedora', versions).version, '44');
  });

  test('macos takes the newest codename (chronological list)', () {
    final versions = v(['lion', 'ventura', 'sonoma', 'sequoia', 'tahoe']);
    expect(recommendedVersionFor('macos', versions).version, 'tahoe');
  });

  test('windows picks 11 over EOL 10', () {
    expect(recommendedVersionFor('windows', v(['11', '10'])).version, '11');
  });

  test('debian picks the newest stable point release', () {
    expect(
      recommendedVersionFor(
        'debian',
        v(['13.7.0', '12.15.0', '11.11.0']),
      ).version,
      '13.7.0',
    );
  });

  test('all-unstable lists still return something', () {
    expect(
      recommendedVersionFor('someos', v(['daily-live'])).version,
      'daily-live',
    );
  });

  test('fedora defaults to Workstation, not the first spin', () {
    final options = [Option('Budgie', ''), Option('Workstation', '')];
    expect(recommendedOptionFor('fedora', options)?.option, 'Workstation');
  });

  test('debian defaults to a desktop image, not console standard', () {
    final options = [Option('standard', ''), Option('gnome', '')];
    expect(recommendedOptionFor('debian', options)?.option, 'gnome');
  });

  test('unlisted OS keeps catalogue option order', () {
    final options = [Option('first', ''), Option('second', '')];
    expect(recommendedOptionFor('archlinux', options)?.option, 'first');
  });

  test('no options resolves to null', () {
    expect(recommendedOptionFor('ubuntu', const []), isNull);
  });

  test('empty versions fail loudly, not via reduce() on an empty pool', () {
    // Zero-version catalogue entries are real data — in release builds
    // assert() compiles away and the failure used to surface as an
    // opaque StateError. The contract is an ArgumentError naming the
    // argument.
    expect(
      () => recommendedVersionFor('ubuntu', const []),
      throwsArgumentError,
    );
  });
}
