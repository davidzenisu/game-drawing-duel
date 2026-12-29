import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'device_files.dart';

/// What plays the sounds in the app: `SoLoudEngine`, or a fake in tests.
abstract interface class SoundEngine {
  /// Gets the sound file [bytes] ready to play, as [name].
  Future<Object> load(String name, Uint8List bytes);

  /// Plays a loaded [sound] right away and returns its voice.
  Object play(Object sound, {required double volume, bool loop = false, bool paused = false});

  void fade(Object voice, double volume, Duration time);

  void setPaused(Object voice, bool paused);

  void stop(Object voice);
}

/// Sound in the app, through its [engine]. While the app is in the
/// background, it's silent: the music waits and goes on afterwards.
class SoundOutput {
  /// Set as the app starts. Without one, e.g. in tests, nothing plays.
  static SoundEngine? engine;

  /// Apart from `LocalCache`, so signing out keeps the settings.
  static const _settings = DeviceFiles('sound');

  /// A sound that isn't ready this long after it was asked for is skipped:
  /// late, it would no longer match what it goes with.
  static const _maxLate = Duration(milliseconds: 150);

  /// The settings while the app runs, also where they can't be kept.
  final _saved = <String, bool>{};

  final _sounds = <String, Future<Object?>>{};
  final _loops = <SoundLoop>{};
  AppLifecycleListener? _lifecycle;
  bool _hidden = false;

  /// Whether the setting [key] (e.g. music) was turned on on this device.
  bool savedOn(String key) => _saved[key] ??= _settings.readSync(key) == 'on';

  /// Remembers whether the setting [key] is [on].
  void save(String key, bool on) {
    _saved[key] = on;
    try {
      _settings.writeSync(key, on ? 'on' : 'off');
    } catch (_) {
      // Not kept: as before on the next start.
    }
  }

  /// Lets sound play from now on (called on a tap). An app always may.
  void wake() {}

  /// Reads and decodes [files] of `assets/sounds/` ahead of time.
  void preload(Iterable<String> files) {
    for (final file in files) {
      _load(file);
    }
  }

  Future<Object?> _load(String file) async {
    final engine = SoundOutput.engine;
    if (engine == null) return null;
    _watchLifecycle();
    try {
      return await (_sounds[file] ??= () async {
        final data = await rootBundle.load('assets/sounds/$file');
        return engine.load(file, Uint8List.sublistView(data));
      }());
    } catch (_) {
      _sounds.remove(file); // The next time tries again.
      return null;
    }
  }

  void _watchLifecycle() {
    if (_lifecycle != null) return;
    _hidden = switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached => true,
      _ => false,
    };
    _lifecycle = AppLifecycleListener(onHide: () => _hide(true), onShow: () => _hide(false));
  }

  void _hide(bool hidden) {
    _hidden = hidden;
    for (final loop in _loops) {
      loop._setPaused(hidden);
    }
  }

  /// Plays [file] of `assets/sounds/` once.
  void play(String file, {double volume = 1}) async {
    final asked = DateTime.now();
    final sound = await _load(file);
    if (sound == null || _hidden || DateTime.now().difference(asked) > _maxLate) return;
    try {
      engine?.play(sound, volume: volume);
    } catch (_) {
      // Not played.
    }
  }

  /// Plays [file] of `assets/sounds/` over and over until stopped.
  SoundLoop loop(String file, {double volume = 1}) {
    final loop = SoundLoop._(this, volume);
    _start(loop, file);
    return loop;
  }

  Future<void> _start(SoundLoop loop, String file) async {
    final sound = await _load(file);
    if (sound == null || loop._stopped) return;
    try {
      loop._voice = engine?.play(sound, volume: loop._volume, loop: true, paused: _hidden);
      _loops.add(loop);
    } catch (_) {
      // Not played.
    }
  }
}

/// A sound playing over and over.
class SoundLoop {
  SoundLoop._(this._output, this._volume);

  static const _fade = Duration(milliseconds: 200);

  final SoundOutput _output;
  double _volume;
  bool _stopped = false;
  Object? _voice;

  /// Fades to [value], from 0 (silent) to 1.
  set volume(double value) {
    _volume = value;
    _tell((engine, voice) => engine.fade(voice, value, _fade));
  }

  void _setPaused(bool paused) => _tell((engine, voice) => engine.setPaused(voice, paused));

  void stop() {
    _stopped = true;
    _output._loops.remove(this);
    _tell((engine, voice) => engine.stop(voice));
    _voice = null;
  }

  void _tell(void Function(SoundEngine engine, Object voice) what) {
    if ((SoundOutput.engine, _voice) case (final engine?, final voice?)) {
      try {
        what(engine, voice);
      } catch (_) {
        // Already over.
      }
    }
  }
}
