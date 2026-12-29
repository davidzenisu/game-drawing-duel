@TestOn('vm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/platform/sound_device.dart';

/// Writes down what it's asked to play.
class _FakeEngine implements SoundEngine {
  final log = <String>[];
  final loads = <String>[];

  /// Holds every load back until completed.
  Completer<void>? hold;
  bool broken = false;

  @override
  Future<Object> load(String name, Uint8List bytes) async {
    loads.add(name);
    expect(bytes, isNotEmpty);
    await hold?.future;
    if (broken) throw StateError('No audio device');
    return name;
  }

  @override
  Object play(Object sound, {required double volume, bool loop = false, bool paused = false}) {
    log.add('${loop ? 'loop' : 'play'} $sound $volume${paused ? ' paused' : ''}');
    return sound;
  }

  @override
  void fade(Object voice, double volume, Duration time) => log.add('fade $voice $volume');

  @override
  void setPaused(Object voice, bool paused) => log.add('${paused ? 'pause' : 'resume'} $voice');

  @override
  void stop(Object voice) => log.add('stop $voice');
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeEngine engine;
  late SoundOutput output;

  setUp(() {
    SoundOutput.engine = engine = _FakeEngine();
    output = SoundOutput();
  });
  tearDown(() => SoundOutput.engine = null);

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));

  void hide() {
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
  }

  void show() {
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  test('a preloaded effect plays, loaded once', () async {
    output.preload(['ui_tap.mp3']);
    await settle();
    output
      ..play('ui_tap.mp3', volume: 0.6)
      ..play('ui_tap.mp3');
    await settle();
    expect(engine.log, ['play ui_tap.mp3 0.6', 'play ui_tap.mp3 1.0']);
    expect(engine.loads, ['ui_tap.mp3']);
  });

  test("an effect that isn't ready in time is skipped, music starts late", () async {
    engine.hold = Completer();
    output.play('ui_tap.mp3');
    final music = output.loop('music.wav', volume: 0.3)..volume = 0.1;
    addTearDown(music.stop);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    engine.hold!.complete();
    await settle();
    expect(engine.log, ['loop music.wav 0.1']);
  });

  test('music fades, and stops, also before it was ready', () async {
    final music = output.loop('music.wav', volume: 0.35);
    await settle();
    music
      ..volume = 0.08
      ..stop()
      ..stop()
      ..volume = 1;
    output.loop('recap_music.wav').stop();
    await settle();
    expect(engine.log, ['loop music.wav 0.35', 'fade music.wav 0.08', 'stop music.wav']);
  });

  test('in the background, music waits and effects are skipped', () async {
    final music = output.loop('music.wav');
    await settle();
    hide();
    output.play('ui_tap.mp3');
    addTearDown(output.loop('recap_music.wav').stop);
    await settle();
    music.stop();
    show();
    expect(engine.log, [
      'loop music.wav 1.0',
      'pause music.wav',
      'loop recap_music.wav 1.0 paused',
      'stop music.wav',
      'resume recap_music.wav',
    ]);
  });

  test('without an audio device, nothing plays, and the next sound tries again', () async {
    engine.broken = true;
    output.play('ui_tap.mp3');
    await settle();
    expect(engine.log, isEmpty);
    engine.broken = false;
    output.play('ui_tap.mp3');
    await settle();
    expect(engine.log, ['play ui_tap.mp3 1.0']);
  });
}
