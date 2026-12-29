@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/platform/device_files.dart';
import 'package:frontend/platform/local_cache.dart';
import 'package:frontend/platform/sketch_store.dart';
import 'package:frontend/platform/sound.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('drawing-duel');
    DeviceFiles.root = root;
  });

  tearDown(() {
    DeviceFiles.root = null;
    root.deleteSync(recursive: true);
  });

  test('answers stay across starts until removed or cleared', () {
    expect(LocalCache().read('ranking:123456'), isNull);
    LocalCache()
      ..write('ranking:123456', '{"day":6}')
      ..write('ranking:123456', '{"day":7}')
      ..write('../votes/1', 'é');
    expect(LocalCache().read('ranking:123456'), '{"day":7}');
    expect(LocalCache().read('../votes/1'), 'é');

    LocalCache().remove('ranking:123456');
    expect(LocalCache().read('ranking:123456'), isNull);
    expect(LocalCache().read('../votes/1'), 'é');
    LocalCache().clear();
    expect(LocalCache().read('../votes/1'), isNull);
  });

  test('drawings stay across starts until cleared', () async {
    expect(await SketchStore().read('a'), isNull);
    await Future.wait([
      for (final id in ['a', 'b', 'a']) SketchStore().write(id, '{"id":"$id"}'),
    ]);
    expect(await SketchStore().read('a'), '{"id":"a"}');
    expect(await SketchStore().read('b'), '{"id":"b"}');
    await SketchStore().clear();
    expect(await SketchStore().read('a'), isNull);
    await SketchStore().clear();
  });

  test('signing out, which clears both, keeps the sound settings', () async {
    expect(SoundOutput().savedOn('music'), isFalse);
    SoundOutput()
      ..save('music', true)
      ..save('effects', true)
      ..save('effects', false);
    LocalCache().write('a', 'b');
    LocalCache().clear();
    await SketchStore().clear();
    expect(SoundOutput().savedOn('music'), isTrue);
    expect(SoundOutput().savedOn('effects'), isFalse);
  });

  test('without storage, nothing is kept and nothing fails', () async {
    DeviceFiles.root = null;
    LocalCache()
      ..write('a', 'b')
      ..remove('a')
      ..clear();
    await SketchStore().write('a', 'b');
    await SketchStore().clear();
    expect(LocalCache().read('a'), isNull);
    expect(await SketchStore().read('a'), isNull);
    final sound = SoundOutput()..save('music', true);
    expect(sound.savedOn('music'), isTrue, reason: 'while the app runs');
    expect(SoundOutput().savedOn('music'), isFalse);
  });
}
