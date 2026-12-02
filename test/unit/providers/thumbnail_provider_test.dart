import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_thumbnail_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../support/fakes/fake_preferences_repository.dart';
import '../../support/fakes/fake_virtualization_backend.dart';

/// Smallest valid binary PPM: 2×2 red pixels.
final _ppm = Uint8List.fromList([
  ...'P6 2 2 255 '.codeUnits,
  255,
  0,
  0,
  255,
  0,
  0,
  255,
  0,
  0,
  255,
  0,
  0,
]);

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('qg_thumb');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  ProviderContainer container() => ProviderContainer(
    overrides: [
      backendProvider.overrideWithValue(FakeVirtualizationBackend()),
      preferencesRepositoryProvider.overrideWithValue(
        FakePreferencesRepository(),
      ),
    ],
  );

  test('stopped VM yields the persisted frame as a single image', () async {
    final thumbs = Directory('${tmp.path}/.thumbnails')
      ..createSync(recursive: true);
    File('${thumbs.path}/vm.ppm').writeAsBytesSync(_ppm);
    final conf = '${tmp.path}/vm.conf';
    File(conf).writeAsStringSync('guest_os="linux"\n');

    final c = container();
    addTearDown(c.dispose);
    final emissions = <List<dynamic>>[];
    final sub = c.listen(
      vmThumbnailProvider((vm: 'vm', conf: conf, running: false)),
      (_, next) {
        final v = next.value;
        if (v != null) emissions.add(v);
      },
    );
    addTearDown(sub.close);

    for (var i = 0; i < 100 && emissions.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(emissions, hasLength(1));
    expect(emissions.single, hasLength(1));
    // Stream ended — a stopped VM never enters the capture loop.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(emissions, hasLength(1));
  });

  test('missing screendump yields no frames (icon fallback)', () async {
    final conf = '${tmp.path}/vm.conf';
    File(conf).writeAsStringSync('guest_os="linux"\n');
    final c = container();
    addTearDown(c.dispose);
    var emitted = false;
    final sub = c.listen(
      vmThumbnailProvider((vm: 'vm', conf: conf, running: false)),
      (_, next) {
        if (next.value != null) emitted = true;
      },
    );
    addTearDown(sub.close);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(emitted, isFalse);
  });
}
