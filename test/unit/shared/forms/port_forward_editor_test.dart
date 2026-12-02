import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/forms/port_forward_editor.dart';

void main() {
  group('PortForwardEditor serialise/parse', () {
    test('serialise emits the comma form the array-key save expands', () {
      // The settings save splits this text on ',' and re-emits it as
      // the conf's ("a" "b") array syntax — commas are the required
      // in-memory separator, not a backend format.
      expect(
        PortForwardEditor.serialise([('2222', '22'), ('8080', '80')]),
        '2222:22, 8080:80',
      );
    });

    test('parse reads the canonical space format', () {
      expect(PortForwardEditor.parse('2222:22 8080:80'), [
        ('2222', '22'),
        ('8080', '80'),
      ]);
    });

    test('parse still reads legacy comma-separated confs', () {
      // Confs written by older quickgui versions used `, ` — commas are
      // never valid inside a pair, so treating them as separators
      // migrates old files transparently.
      expect(PortForwardEditor.parse('2222:22, 8080:80'), [
        ('2222', '22'),
        ('8080', '80'),
      ]);
    });

    test('parse keeps unrecognised fragments verbatim', () {
      expect(PortForwardEditor.parse('2222:22 bogus'), [
        ('2222', '22'),
        ('bogus', ''),
      ]);
    });

    test('serialise/parse round-trip is stable for malformed fragments', () {
      // A hand-edited conf can hold '1:2:3' — parse keeps it verbatim
      // in the host slot. serialise must not append ':' to it, or
      // every edit cycle grows the fragment ('1:2:3:' → '1:2:3::'…).
      final rows = PortForwardEditor.parse('1:2:3');
      final once = PortForwardEditor.serialise(rows);
      final twice = PortForwardEditor.serialise(PortForwardEditor.parse(once));
      expect(twice, once);
      expect(PortForwardEditor.parse(twice), rows);
    });
  });
}
