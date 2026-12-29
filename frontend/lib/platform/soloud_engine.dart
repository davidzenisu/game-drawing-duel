import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';

import 'sound_device.dart';

/// [SoundEngine] on SoLoud, a sound engine for games: it plays at once,
/// mixes, and loops without a gap.
class SoLoudEngine implements SoundEngine {
  final _soloud = SoLoud.instance;
  Future<void>? _started;

  /// Samples mixed at once: at 44.1 kHz, 23 ms, so an effect starts at most
  /// that late.
  static const _bufferSize = 1024;

  Future<void> _start() async {
    try {
      await (_started ??= _soloud.init(bufferSize: _bufferSize));
    } catch (_) {
      _started = null; // The next sound tries again.
      rethrow;
    }
  }

  @override
  Future<Object> load(String name, Uint8List bytes) async {
    await _start();
    return _soloud.loadMem(name, bytes);
  }

  @override
  Object play(Object sound, {required double volume, bool loop = false, bool paused = false}) {
    final voice = _soloud.play(sound as AudioSource, volume: volume, looping: loop, paused: paused);
    // With too many sounds at once, the music isn't the one to go.
    if (loop) _soloud.setProtectVoice(voice, true);
    return voice as Object;
  }

  @override
  void fade(Object voice, double volume, Duration time) =>
      _soloud.fadeVolume(voice as SoundHandle, volume, time);

  @override
  void setPaused(Object voice, bool paused) => _soloud.setPause(voice as SoundHandle, paused);

  @override
  void stop(Object voice) => _soloud.stop(voice as SoundHandle).ignore();
}
