import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:test/test.dart';

/// `parseVmPortForwards` is the single implementation every consumer
/// shares — it exists because the live-apply menu once split the raw
/// array payload on whitespace, corrupting `("h:g" "h:g")` into tokens
/// the backend regex dropped: the reconcile silently applied nothing
/// and, with an empty wanted-set, removed every active forward pair as
/// "stale". These tests pin both input spellings and the corruption
/// shape that must never reach the monitor again.
void main() {
  group('parseVmPortForwards', () {
    test('array form splits into clean host:guest tokens', () {
      expect(parseVmPortForwards('("2222:22" "8080:80" "3389:3389")'), [
        '2222:22',
        '8080:80',
        '3389:3389',
      ]);
    });

    test('array form never leaks parens or quotes into tokens', () {
      final rules = parseVmPortForwards('("2222:22" "8080:80")');
      for (final rule in rules) {
        expect(rule.contains('('), isFalse);
        expect(rule.contains(')'), isFalse);
        expect(rule.contains('"'), isFalse);
        expect(RegExp(r'^\d+:\d+$').hasMatch(rule), isTrue);
      }
    });

    test('legacy scalar form splits on whitespace', () {
      expect(parseVmPortForwards('2222:22 8080:80'), ['2222:22', '8080:80']);
    });

    test('legacy scalar form splits on commas', () {
      expect(parseVmPortForwards('2222:22,8080:80'), ['2222:22', '8080:80']);
    });

    test('mixed separators collapse', () {
      expect(parseVmPortForwards('2222:22, 8080:80\t3389:3389'), [
        '2222:22',
        '8080:80',
        '3389:3389',
      ]);
    });

    test('empty and blank input yields no rules', () {
      expect(parseVmPortForwards(''), isEmpty);
      expect(parseVmPortForwards('   '), isEmpty);
    });

    test('single-element array form', () {
      expect(parseVmPortForwards('("2222:22")'), ['2222:22']);
    });
  });
}
