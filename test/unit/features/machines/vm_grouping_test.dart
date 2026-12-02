// Covers the collection-grouping rules (QG-032): the `group:name`
// tag convention, exclusion of internal tags, alphabetical ordering
// and the ungrouped-always-last invariant.
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/vm_grouping.dart';

void main() {
  group('vmCollection', () {
    test('group:name tag names the collection before the colon', () {
      expect(vmCollection({'web:prod'}), 'web');
      expect(vmCollection({'lab:test', 'other'}), 'lab');
    });

    test('plain tags and _internal tags never name a collection', () {
      expect(vmCollection({'linux', 'x86'}), isNull);
      expect(vmCollection({'_favorite'}), isNull);
      expect(vmCollection({'_hidden:secret'}), isNull);
    });

    test('a tag ending at the colon is ignored', () {
      expect(vmCollection({'web:'}), isNull);
    });

    test('first matching tag wins (deterministic, sorted order)', () {
      expect(vmCollection({'z:last', 'a:first'}), 'a');
    });
  });

  group('groupMachines', () {
    final tags = {
      'a': ['web:prod'],
      'b': <String>[],
      'c': ['db:prod'],
      'd': ['web:dev'],
    };

    test('groups by collection, ungrouped last, collections sorted', () {
      final grouped = groupMachines(['a', 'b', 'c', 'd'], tags);
      expect(grouped.keys.toList(), ['db', 'web', null]);
      expect(grouped['web'], ['a', 'd']);
      expect(grouped['db'], ['c']);
      expect(grouped[null], ['b']);
    });

    test('no collections -> single null group', () {
      final grouped = groupMachines(['x', 'y'], {'x': [], 'y': []});
      expect(grouped.keys.toList(), [null]);
      expect(grouped[null], ['x', 'y']);
    });

    test('input order preserved inside each group', () {
      final grouped = groupMachines(['d', 'a'], tags);
      expect(grouped['web'], ['d', 'a']);
    });

    test('VMs missing from the tag map are ungrouped', () {
      final grouped = groupMachines(['zz'], tags);
      expect(grouped[null], ['zz']);
    });

    test('declared empty collections render, sorted with the rest', () {
      final grouped = groupMachines(['a', 'b'], tags, declared: {'aaa', 'zzz'});
      expect(grouped.keys.toList(), ['aaa', 'web', 'zzz', null]);
      expect(grouped['aaa'], isEmpty);
      expect(grouped['zzz'], isEmpty);
    });
  });

  group('isCollectionTag / collectionTagPath', () {
    test('membership shape is prefix:label, never underscore tags', () {
      expect(isCollectionTag('web:prod'), isTrue);
      expect(collectionTagPath('a/b:x'), 'a/b');
      expect(isCollectionTag('_fav:x'), isFalse);
      expect(isCollectionTag('plain'), isFalse);
      expect(isCollectionTag('web:'), isFalse);
      expect(collectionTagPath('plain'), isNull);
    });
  });

  group('isValidCollectionPath', () {
    test('accepts plain and nested paths', () {
      expect(isValidCollectionPath('web'), isTrue);
      expect(isValidCollectionPath('a/b/c'), isTrue);
      expect(isValidCollectionPath('my pool'), isTrue);
    });

    test('rejects names that cannot round-trip through path:label', () {
      // A colon would end the path early (`a:b:x` parses as `a`), a
      // leading underscore makes isCollectionTag ignore the tag, and
      // empty `/` segments corrupt descendant matching.
      expect(isValidCollectionPath(''), isFalse);
      expect(isValidCollectionPath('_ops'), isFalse);
      expect(isValidCollectionPath('a:b'), isFalse);
      expect(isValidCollectionPath('/a'), isFalse);
      expect(isValidCollectionPath('a/'), isFalse);
      expect(isValidCollectionPath('a//b'), isFalse);
    });
  });

  group('tagsForCollectionMove', () {
    test('replaces all membership tags with collection:vmName', () {
      final next = tagsForCollectionMove(
        {'web:prod', 'old:x', 'linux'},
        'db',
        'vm1',
      );
      expect(next, containsAllInOrder(<String>['linux', 'db:vm1']));
      expect(next.where(isCollectionTag).length, 1);
    });

    test('preserves the label when the VM already has that collection', () {
      final next = tagsForCollectionMove({'web:prod'}, 'web', 'vm1');
      expect(next, ['web:prod']);
    });

    test('null collection strips membership only', () {
      final next = tagsForCollectionMove({'web:prod', 'linux'}, null, 'vm1');
      expect(next, ['linux']);
    });
  });

  group('tagsForCollectionRename', () {
    test('renames the path keeping labels and descendants', () {
      final next = tagsForCollectionRename(
        {'web:prod', 'web/sub:x', 'db:y', 'linux'},
        'web',
        'srv',
      );
      expect(next.toSet(), {'srv:prod', 'srv/sub:x', 'db:y', 'linux'});
    });

    test('does not rename a merely-prefixed sibling', () {
      final next = tagsForCollectionRename({'webx:p'}, 'web', 'srv');
      expect(next, ['webx:p']);
    });
  });

  group('tagsForCollectionDelete', () {
    test('strips the path and descendants, keeps other tags', () {
      final next = tagsForCollectionDelete({
        'web:prod',
        'web/sub:x',
        'db:y',
        'linux',
        '_favorite',
      }, 'web');
      expect(next.toSet(), {'db:y', 'linux', '_favorite'});
    });
  });
}
