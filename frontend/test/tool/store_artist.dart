import 'dart:math';
import 'dart:ui';

import 'package:frontend/game/rules/models.dart';
import 'package:frontend/mockup/bot_artist.dart';
import 'package:frontend/theme/palette.dart';

const _ink = AppPalette.ink;
const _red = AppPalette.brushRed;
const _orange = AppPalette.brushOrange;
const _yellow = AppPalette.brushYellow;
const _green = AppPalette.brushGreen;
const _blue = AppPalette.brushBlue;
const _purple = AppPalette.brushPurple;
const _pink = AppPalette.brushPink;
const _brown = AppPalette.brushBrown;

/// Draws the friends' characters for the store's pictures: by hand, with the
/// game's own brushes and bucket, but more of a costume than the mockup's
/// stick figures.
class StoreArtist extends BotArtist {
  StoreArtist(super.seed) : _random = Random(seed);

  final Random _random;
  int _drawn = 0;

  @override
  Sketch doodle(String prompt, {String? title}) {
    final d = _Drawing(_random);
    final costume = _costumes[title];
    if (costume != null) {
      costume(d);
    } else {
      final generic = _byPrompt[prompt.toLowerCase().split(' ').first] ?? _byPrompt['basic']!;
      generic[_drawn++ % generic.length](d);
    }
    return Sketch(d.marks);
  }

  static final Map<String?, void Function(_Drawing)> _costumes = {
    'Druid of the Delayed 7:42': (d) => d
      ..person(shirt: _green, hair: _Hair.long, hairColor: _brown, mouth: _Mouth.flat)
      ..leaves()
      ..staff(_brown)
      ..clock(const Offset(0.8, 0.4)),
    'Lord of the Top Sauna Bench': (d) => d
      ..person(shirt: null, trousers: _blue, face: _orange, hair: _Hair.bald, mouth: _Mouth.smile)
      ..steam(const Offset(0.16, 0.34))
      ..steam(const Offset(0.86, 0.3))
      ..bucket(const Offset(0.8, 0.72)),
    'Brain-Freeze Champion': (d) => d
      ..person(shirt: _pink, face: _blue, hair: _Hair.spiky, hairColor: _blue, mouth: _Mouth.open)
      ..iceCream(const Offset(0.8, 0.42)),
    'Explorer of the Sticky Floor': (d) => d
      ..puddle(_pink)
      ..person(shirt: _yellow, trousers: _brown, hair: _Hair.none, mouth: _Mouth.open)
      ..hat(_brown)
      ..magnifier(const Offset(0.8, 0.45)),
    'The Nap Emperor': (d) => d
      ..person(shirt: _purple, asleep: true, hair: _Hair.curly, hairColor: _orange)
      ..crown()
      ..zs()
      ..pillow(const Offset(0.2, 0.55)),
    'Towel Warlord of Sunbed Row': (d) => d
      ..cape(_red)
      ..person(shirt: _yellow, trousers: _red, hair: _Hair.short, hairColor: _ink)
      ..shades()
      ..flag(_blue),
    'Smoke Alarm Summoner': (d) => d
      ..person(shirt: _blue, hair: _Hair.long, hairColor: _ink, mouth: _Mouth.open)
      ..wizardHat(_blue)
      ..alarm(const Offset(0.82, 0.3))
      ..steam(const Offset(0.16, 0.36)),
    'Navigator of the Showroom Maze': (d) => d
      ..person(shirt: _blue, hair: _Hair.curly, hairColor: _brown, mouth: _Mouth.flat)
      ..captainHat()
      ..map(const Offset(0.5, 0.62)),
    'Baron of the Brunch Table': (d) => d
      ..person(shirt: _ink, trousers: _brown, hair: _Hair.none, mouth: _Mouth.none)
      ..topHat()
      ..moustache()
      ..friedEgg(const Offset(0.81, 0.5)),
    'Ranger of the Dog Park': (d) => d
      ..person(shirt: _green, trousers: _brown, hair: _Hair.long, hairColor: _orange)
      ..dog(const Offset(0.8, 0.82)),
    'Windshield Scraper Knight': (d) => d
      ..person(shirt: _blue, trousers: _ink, hair: _Hair.none, mouth: _Mouth.none)
      ..helmet(_red)
      ..scraper()
      ..shield(_yellow),
    'Astronaut of the Endless Spin': (d) => d
      ..person(shirt: _orange, trousers: _orange, hair: _Hair.short, hairColor: _brown)
      ..bubble()
      ..star(const Offset(0.15, 0.2), _yellow)
      ..star(const Offset(0.86, 0.32), _yellow)
      ..planet(const Offset(0.83, 0.12)),
  };

  /// By the first word of a prompt.
  static final Map<String, List<void Function(_Drawing)>> _byPrompt = {
    'challenger': [_costumes['Baron of the Brunch Table']!, _costumes['Ranger of the Dog Park']!],
    'knight': [
      (d) => d
        ..cape(_red)
        ..person(shirt: _blue, hair: _Hair.none, mouth: _Mouth.none)
        ..helmet(_red)
        ..sword()
        ..shield(_blue),
      (d) => d
        ..person(shirt: _green, trousers: _ink, hair: _Hair.none, mouth: _Mouth.none)
        ..helmet(_yellow)
        ..sword()
        ..shield(_red),
    ],
    'mage': [
      (d) => d
        ..person(shirt: _purple, trousers: _purple, hair: _Hair.long, hairColor: _orange)
        ..wizardHat(_purple)
        ..wand(),
      (d) => d
        ..person(shirt: _green, trousers: _green, hair: _Hair.curly, hairColor: _brown)
        ..wizardHat(_green)
        ..wand(),
    ],
    'rogue': [
      (d) => d
        ..cape(_ink)
        ..person(shirt: _brown, trousers: _ink, hair: _Hair.spiky, hairColor: _ink)
        ..mask()
        ..iceCream(const Offset(0.8, 0.45)),
      (d) => d
        ..person(shirt: _ink, trousers: _ink, hair: _Hair.long, hairColor: _red)
        ..mask()
        ..bucket(const Offset(0.8, 0.72)),
    ],
    'legend': [
      (d) => d
        ..cape(_purple)
        ..person(shirt: _yellow, hair: _Hair.long, hairColor: _brown)
        ..crown()
        ..staff(_yellow)
        ..star(const Offset(0.85, 0.2), _yellow),
      (d) => d
        ..cape(_blue)
        ..person(shirt: _red, hair: _Hair.curly, hairColor: _ink)
        ..crown()
        ..sword(),
    ],
    'hero': [
      (d) => d
        ..cape(_red)
        ..person(shirt: _blue, trousers: _blue, hair: _Hair.short, hairColor: _brown)
        ..star(const Offset(0.5, 0.57), _yellow),
      (d) => d
        ..cape(_green)
        ..person(shirt: _orange, hair: _Hair.long, hairColor: _yellow)
        ..star(const Offset(0.5, 0.57), _red),
    ],
    'basic': [
      (d) => d.person(shirt: _red, hair: _Hair.short, hairColor: _brown),
      (d) => d.person(shirt: _green, hair: _Hair.long, hairColor: _orange),
      (d) => d.person(shirt: _yellow, hair: _Hair.curly, hairColor: _ink),
      (d) => d.person(shirt: _purple, hair: _Hair.spiky, hairColor: _brown),
    ],
    'alter': [
      (d) => d
        ..person(shirt: _pink, hair: _Hair.curly, hairColor: _brown)
        ..shades(),
      (d) => d
        ..person(shirt: _ink, hair: _Hair.spiky, hairColor: _purple, mouth: _Mouth.flat)
        ..shades(),
    ],
  };
}

enum _Hair { none, bald, short, long, curly, spiky }

enum _Mouth { none, smile, open, flat }

const _head = Offset(0.5, 0.31);
const _headR = 0.135;
const _leftHand = Offset(0.24, 0.6);
const _rightHand = Offset(0.76, 0.6);

/// What's on one canvas. Areas are filled first and outlined after, as with
/// the bucket: the canvas keeps the lines above them.
class _Drawing {
  _Drawing(this._random);

  final Random _random;
  final marks = <SketchMark>[];

  double _jitter(double by) => (_random.nextDouble() * 2 - 1) * by;

  void _line(List<Offset> points, {Color color = _ink, double width = 0.012}) => marks.add(
    Stroke(
      color: color,
      width: width,
      points: [for (final p in _dense(points)) p + Offset(_jitter(0.0022), _jitter(0.0022))],
    ),
  );

  /// More points along the way, so the hand can shake.
  static List<Offset> _dense(List<Offset> points) => [
    for (var i = 0; i < points.length - 1; i++)
      for (var t = 0, n = max(1, ((points[i + 1] - points[i]).distance / 0.03).ceil()); t < n; t++)
        Offset.lerp(points[i], points[i + 1], t / n)!,
    points.last,
  ];

  /// An area in [color] with its outline.
  void _shape(List<Offset> outline, Color? color) {
    if (color != null) marks.add(Fill(color: color, contours: [outline]));
    _line([...outline, outline.first]);
  }

  List<Offset> _oval(Offset center, double rx, double ry, {double from = 0, double to = 2 * pi}) {
    const steps = 28;
    return [
      for (var i = 0; i <= steps; i++)
        center +
            Offset(
              cos(from + (to - from) * i / steps) * rx,
              sin(from + (to - from) * i / steps) * ry,
            ),
    ];
  }

  void _dot(Offset at, double r, [Color color = _ink]) =>
      _line(_oval(at, r / 2, r / 2), color: color, width: r);

  void person({
    Color? shirt = _red,
    Color? trousers = _blue,
    Color? face,
    _Hair hair = _Hair.short,
    Color hairColor = _brown,
    _Mouth mouth = _Mouth.smile,
    bool asleep = false,
  }) {
    // Legs and shoes.
    for (final side in [-1.0, 1.0]) {
      _shape([
        Offset(0.5 + side * 0.01, 0.72),
        Offset(0.5 + side * 0.12, 0.72),
        Offset(0.5 + side * 0.13, 0.91),
        Offset(0.5 + side * 0.05, 0.91),
      ], trousers);
      _shape(_oval(Offset(0.5 + side * 0.11, 0.925), 0.065, 0.025), _ink);
    }
    // Arms, then the shirt over them.
    for (final (hand, side) in [(_leftHand, -1.0), (_rightHand, 1.0)]) {
      final shoulder = Offset(0.5 + side * 0.1, 0.5);
      _line([shoulder, Offset(0.5 + side * 0.2, 0.59), hand], width: 0.018);
      _dot(hand, 0.024);
    }
    _shape(const [
      Offset(0.42, 0.455),
      Offset(0.58, 0.455),
      Offset(0.64, 0.52),
      Offset(0.625, 0.74),
      Offset(0.375, 0.74),
      Offset(0.36, 0.52),
    ], shirt);
    // Long hair falls behind the face.
    if (hair == _Hair.long) {
      _shape([
        ..._oval(_head, _headR + 0.03, _headR + 0.035, from: pi, to: 2 * pi),
        _head + const Offset(0.18, 0.17),
        _head + const Offset(-0.18, 0.17),
      ], hairColor);
    }
    marks.add(Fill(color: AppPalette.cardboard, contours: [_oval(_head, _headR, _headR * 1.05)]));
    _shape(_oval(_head, _headR, _headR * 1.05), face);
    _face(mouth, asleep: asleep);
    switch (hair) {
      case _Hair.none:
        break;
      case _Hair.bald:
        for (final side in [-1, 1]) {
          _line(_oval(_head + Offset(side * _headR, 0), 0.02, 0.035));
        }
      case _Hair.short:
        _shape([
          ..._oval(_head, _headR + 0.012, _headR + 0.03, from: pi * 1.02, to: pi * 1.98),
          _head + const Offset(0.05, -0.075),
          _head + const Offset(-0.03, -0.05),
        ], hairColor);
      case _Hair.long:
        _shape([
          ..._oval(_head, _headR + 0.005, _headR + 0.015, from: pi * 1.08, to: pi * 1.92),
          _head + const Offset(0, -0.075),
        ], hairColor);
      case _Hair.curly:
        for (var i = 0; i < 7; i++) {
          final at = _head + Offset.fromDirection(pi * (1.02 + 0.96 * i / 6), _headR + 0.01);
          _shape(_oval(at, 0.04, 0.04), hairColor);
        }
      case _Hair.spiky:
        _shape([
          for (var i = 0; i <= 10; i++)
            _head +
                Offset.fromDirection(
                  pi * (1.08 + 0.84 * i / 10),
                  i.isEven ? _headR * 0.93 : _headR + 0.085,
                ),
        ], hairColor);
    }
  }

  void _face(_Mouth mouth, {bool asleep = false}) {
    for (final side in [-1, 1]) {
      final eye = _head + Offset(side * 0.05, 0.005);
      if (asleep) {
        _line(_oval(eye, 0.024, 0.014, from: 0, to: pi));
      } else {
        _dot(eye, 0.02);
      }
    }
    final at = _head + const Offset(0, 0.06);
    switch (mouth) {
      case _Mouth.none:
        break;
      case _Mouth.smile:
        _line(_oval(at - const Offset(0, 0.012), 0.05, 0.03, from: 0.1 * pi, to: 0.9 * pi));
      case _Mouth.open:
        _shape(_oval(at + const Offset(0, 0.008), 0.03, 0.026), _red);
      case _Mouth.flat:
        _line([at + const Offset(-0.035, 0.008), at + const Offset(0.035, -0.002)]);
    }
  }

  void cape(Color color) => _shape(const [
    Offset(0.41, 0.46),
    Offset(0.59, 0.46),
    Offset(0.77, 0.86),
    Offset(0.64, 0.82),
    Offset(0.5, 0.87),
    Offset(0.36, 0.82),
    Offset(0.23, 0.86),
  ], color);

  void crown() => _shape(const [
    Offset(0.385, 0.2),
    Offset(0.37, 0.07),
    Offset(0.44, 0.13),
    Offset(0.5, 0.045),
    Offset(0.56, 0.13),
    Offset(0.63, 0.07),
    Offset(0.615, 0.2),
  ], _yellow);

  void wizardHat(Color color) {
    _shape(const [
      Offset(0.38, 0.2),
      Offset(0.47, 0.1),
      Offset(0.58, 0.02),
      Offset(0.62, 0.2),
    ], color);
    _shape(_oval(const Offset(0.5, 0.205), 0.19, 0.028), color);
    star(const Offset(0.52, 0.135), _yellow, size: 0.028);
  }

  void topHat() {
    _shape(const [
      Offset(0.4, 0.195),
      Offset(0.39, 0.03),
      Offset(0.61, 0.03),
      Offset(0.6, 0.195),
    ], _purple);
    _shape(_oval(const Offset(0.5, 0.2), 0.17, 0.024), _purple);
  }

  void hat(Color color) {
    _shape(_oval(const Offset(0.5, 0.2), 0.12, 0.11, from: pi, to: 2 * pi), color);
    _shape(_oval(const Offset(0.5, 0.205), 0.21, 0.027), color);
  }

  void captainHat() {
    _shape(const [
      Offset(0.37, 0.19),
      Offset(0.33, 0.09),
      Offset(0.5, 0.05),
      Offset(0.67, 0.09),
      Offset(0.63, 0.19),
    ], AppPalette.cardboard);
    _shape(const [
      Offset(0.37, 0.18),
      Offset(0.63, 0.18),
      Offset(0.65, 0.22),
      Offset(0.35, 0.22),
    ], _ink);
    star(const Offset(0.5, 0.125), _yellow, size: 0.03);
  }

  void helmet(Color plume) {
    _shape([
      const Offset(0.5, 0.17),
      const Offset(0.54, 0.03),
      const Offset(0.68, 0.05),
      const Offset(0.72, 0.15),
      const Offset(0.6, 0.12),
    ], plume);
    _shape([
      ..._oval(const Offset(0.5, 0.31), 0.155, 0.165, from: pi, to: 2 * pi),
      const Offset(0.64, 0.45),
      const Offset(0.36, 0.45),
    ], AppPalette.rarityBasic);
    _shape(const [
      Offset(0.39, 0.27),
      Offset(0.61, 0.27),
      Offset(0.61, 0.33),
      Offset(0.39, 0.33),
    ], _ink);
    for (final x in [0.45, 0.5, 0.55]) {
      _line([Offset(x, 0.37), Offset(x, 0.42)]);
    }
  }

  void mask() {
    _shape(const [
      Offset(0.365, 0.28),
      Offset(0.635, 0.28),
      Offset(0.63, 0.345),
      Offset(0.37, 0.345),
    ], _purple);
    for (final x in [0.45, 0.55]) {
      _dot(Offset(x, 0.315), 0.022);
    }
  }

  void shades() {
    for (final x in [0.445, 0.555]) {
      _shape(_oval(Offset(x, 0.31), 0.046, 0.034), _ink);
    }
    _line(const [Offset(0.365, 0.29), Offset(0.635, 0.29)]);
  }

  void moustache() {
    for (final side in [-1, 1]) {
      _shape([
        const Offset(0.5, 0.355),
        Offset(0.5 + side * 0.05, 0.345),
        Offset(0.5 + side * 0.11, 0.325),
        Offset(0.5 + side * 0.07, 0.385),
      ], _brown);
    }
    _line(_oval(const Offset(0.55, 0.315), 0.035, 0.035));
  }

  void leaves() {
    for (var i = 0; i < 6; i++) {
      final angle = pi * (1.1 + 0.8 * i / 5);
      final at = _head + Offset.fromDirection(angle, _headR + 0.045);
      final along = Offset.fromDirection(angle, 0.045);
      final across = Offset.fromDirection(angle + pi / 2, 0.022);
      _shape([at - along, at + across, at + along, at - across], _green);
    }
  }

  void bubble() => _line(_oval(_head, 0.2, 0.2), color: _blue, width: 0.014);

  void sword() {
    _shape(const [
      Offset(0.745, 0.55),
      Offset(0.79, 0.2),
      Offset(0.815, 0.16),
      Offset(0.83, 0.2),
      Offset(0.785, 0.555),
    ], AppPalette.rarityBasic);
    _shape(const [
      Offset(0.7, 0.545),
      Offset(0.84, 0.565),
      Offset(0.835, 0.59),
      Offset(0.695, 0.57),
    ], _yellow);
  }

  void scraper() {
    _line(const [Offset(0.75, 0.66), Offset(0.81, 0.3)], width: 0.024, color: _red);
    _shape(const [
      Offset(0.74, 0.29),
      Offset(0.89, 0.31),
      Offset(0.9, 0.21),
      Offset(0.75, 0.19),
    ], _blue);
  }

  void shield(Color color) {
    _shape(const [
      Offset(0.12, 0.5),
      Offset(0.34, 0.5),
      Offset(0.33, 0.66),
      Offset(0.23, 0.76),
      Offset(0.13, 0.66),
    ], color);
    _line(const [Offset(0.23, 0.51), Offset(0.23, 0.74)]);
    _line(const [Offset(0.13, 0.6), Offset(0.33, 0.6)]);
  }

  void staff(Color color) {
    _line(const [Offset(0.25, 0.92), Offset(0.22, 0.24)], color: _brown, width: 0.026);
    _shape(_oval(const Offset(0.22, 0.2), 0.05, 0.05), color == _yellow ? _red : _green);
  }

  void wand() {
    _line(const [Offset(0.75, 0.62), Offset(0.83, 0.38)], color: _brown, width: 0.022);
    star(const Offset(0.845, 0.32), _yellow, size: 0.065);
    for (final at in const [Offset(0.93, 0.24), Offset(0.75, 0.25), Offset(0.94, 0.4)]) {
      _dot(at, 0.014, _orange);
    }
  }

  void star(Offset at, Color color, {double size = 0.055}) => _shape([
    for (var i = 0; i < 10; i++)
      at + Offset.fromDirection(-pi / 2 + i * pi / 5, i.isEven ? size : size * 0.45),
  ], color);

  void planet(Offset at) {
    _shape(_oval(at, 0.06, 0.06), _purple);
    _line(_oval(at, 0.1, 0.022), color: _orange);
  }

  void clock(Offset at) {
    _shape(_oval(at, 0.1, 0.1), AppPalette.cardboard);
    // 7:42.
    _line([at, at + Offset.fromDirection(-pi / 2 + 2 * pi * 7.7 / 12, 0.05)], width: 0.016);
    _line([at, at + Offset.fromDirection(-pi / 2 + 2 * pi * 42 / 60, 0.078)], color: _red);
  }

  void alarm(Offset at) {
    _shape(_oval(at, 0.085, 0.06), AppPalette.cardboard);
    _dot(at, 0.022, _red);
    for (final (i, angle) in [-0.5, -0.25, 0.25, 0.5].indexed) {
      final way = Offset.fromDirection(pi / 2 + angle * pi / (i.isEven ? 1.6 : 1.4));
      _line([at + way * 0.11, at + way * 0.15], color: _red);
    }
  }

  void steam(Offset at) {
    for (final dx in [-0.05, 0.0, 0.05]) {
      _line(
        [for (var i = 0; i <= 14; i++) at + Offset(dx + sin(i * 0.9) * 0.014, -i * 0.013)],
        color: AppPalette.rarityBasic,
        width: 0.014,
      );
    }
  }

  void bucket(Offset at) {
    _line(_oval(at + const Offset(0, -0.07), 0.07, 0.08, from: pi, to: 2 * pi));
    _shape([
      at + const Offset(-0.08, -0.07),
      at + const Offset(0.08, -0.07),
      at + const Offset(0.06, 0.07),
      at + const Offset(-0.06, 0.07),
    ], _brown);
  }

  void iceCream(Offset at) {
    _shape([
      at + const Offset(-0.06, 0.02),
      at + const Offset(0.06, 0.02),
      at + const Offset(-0.01, 0.2),
    ], _orange);
    _shape(_oval(at + const Offset(0, -0.02), 0.07, 0.055), _pink);
    _shape(_oval(at + const Offset(0.005, -0.1), 0.055, 0.05), _green);
    _dot(at + const Offset(0.01, -0.165), 0.026, _red);
  }

  void magnifier(Offset at) {
    _line(
      [at + const Offset(-0.045, 0.06), _rightHand + const Offset(-0.02, 0.03)],
      color: _brown,
      width: 0.028,
    );
    _shape(_oval(at, 0.075, 0.075), _blue);
  }

  void puddle(Color color) => _shape(_oval(const Offset(0.5, 0.94), 0.36, 0.035), color);

  void zs() {
    for (final (at, size) in const [(Offset(0.7, 0.2), 0.04), (Offset(0.79, 0.11), 0.055)]) {
      _line(
        [at, at + Offset(size, 0), at + Offset(0, size * 1.2), at + Offset(size, size * 1.2)],
        color: _blue,
        width: 0.014,
      );
    }
  }

  void pillow(Offset at) => _shape([
    at + const Offset(-0.12, -0.08),
    at + const Offset(0, -0.06),
    at + const Offset(0.12, -0.08),
    at + const Offset(0.1, 0),
    at + const Offset(0.12, 0.08),
    at + const Offset(0, 0.065),
    at + const Offset(-0.12, 0.08),
    at + const Offset(-0.1, 0),
  ], _pink);

  void flag(Color color) {
    _line(const [Offset(0.76, 0.9), Offset(0.79, 0.14)], color: _brown, width: 0.02);
    _shape(const [
      Offset(0.79, 0.15),
      Offset(0.96, 0.17),
      Offset(0.95, 0.4),
      Offset(0.78, 0.37),
    ], color);
    _line(
      const [Offset(0.79, 0.22), Offset(0.955, 0.245)],
      color: AppPalette.cardboard,
      width: 0.022,
    );
    _line(
      const [Offset(0.785, 0.3), Offset(0.95, 0.325)],
      color: AppPalette.cardboard,
      width: 0.022,
    );
  }

  void map(Offset at) {
    _shape([
      at + const Offset(-0.24, -0.07),
      at + const Offset(-0.08, -0.1),
      at + const Offset(0.08, -0.07),
      at + const Offset(0.24, -0.1),
      at + const Offset(0.24, 0.07),
      at + const Offset(0.08, 0.1),
      at + const Offset(-0.08, 0.07),
      at + const Offset(-0.24, 0.1),
    ], _yellow);
    _line([
      at + const Offset(-0.18, 0.04),
      at + const Offset(-0.08, -0.03),
      at + const Offset(0.03, 0.04),
      at + const Offset(0.12, -0.02),
    ], color: _red);
    for (final way in const [Offset(0.025, 0.025), Offset(0.025, -0.025)]) {
      _line([
        at + const Offset(0.17, -0.02) - way,
        at + const Offset(0.17, -0.02) + way,
      ], color: _red);
    }
  }

  void friedEgg(Offset at) {
    _line([_rightHand, at + const Offset(0, 0.05)], color: AppPalette.rarityBasic, width: 0.02);
    _shape(_oval(at + const Offset(0, 0.03), 0.13, 0.03), AppPalette.rarityBasic);
    _shape(_oval(at, 0.09, 0.045), AppPalette.cardboard);
    _shape(_oval(at + const Offset(0.01, -0.008), 0.035, 0.024), _yellow);
  }

  void dog(Offset at) {
    _line([_rightHand, at + const Offset(-0.04, -0.06)], color: _red);
    for (final dx in [-0.06, -0.02, 0.05, 0.09]) {
      _line([at + Offset(dx, 0.05), at + Offset(dx, 0.12)], width: 0.02);
    }
    _shape(_oval(at + const Offset(0.02, 0.03), 0.1, 0.045), _brown);
    _shape(_oval(at + const Offset(-0.07, -0.04), 0.055, 0.05), _brown);
    _line([at + const Offset(0.11, 0.02), at + const Offset(0.15, -0.05)], width: 0.018);
    _dot(at + const Offset(-0.085, -0.05), 0.014);
    _dot(at + const Offset(-0.125, -0.03), 0.018);
  }
}
