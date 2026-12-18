import 'dart:ui';

import '../../theme/palette.dart';
import 'themes.dart';

/// Rarity tiers of the gacha, which also define how long a drawing may take.
enum Rarity {
  basic(
    stars: 1,
    label: 'Basic',
    drawTime: Duration(seconds: 30),
    restDays: 1,
    color: AppPalette.rarityBasic,
  ),
  adventurer(
    stars: 2,
    label: 'Adventurer',
    drawTime: Duration(minutes: 1),
    restDays: 2,
    color: AppPalette.rarityAdventurer,
  ),
  hero(
    stars: 3,
    label: 'Hero',
    drawTime: Duration(minutes: 2),
    restDays: 3,
    color: AppPalette.rarityHero,
  ),
  legend(stars: 4, label: 'Legend', drawTime: null, restDays: 4, color: AppPalette.rarityLegend);

  const Rarity({
    required this.stars,
    required this.label,
    required this.drawTime,
    required this.restDays,
    required this.color,
  });

  final int stars;
  final String label;

  /// How many days a character of this tier rests after a fight before it
  /// can fight again: with 1, one that fought on Monday rests on Tuesday and
  /// is back on Wednesday. Checked against `shared/rules.json`.
  final int restDays;

  /// Time limit for drawing a character of this tier; `null` means unlimited.
  final Duration? drawTime;
  final Color color;
}

class Player {
  const Player({required this.id, required this.name, this.isYou = false});

  final String id;
  final String name;
  final bool isYou;

  Player copyWith({String? name, bool? isYou}) =>
      Player(id: id, name: name ?? this.name, isYou: isYou ?? this.isYou);
}

/// Something drawn on the canvas: a [Stroke] or a [Fill]. Points are
/// normalised to the canvas (0..1 on both axes) so a sketch can be rendered
/// at any size.
sealed class SketchMark {
  const SketchMark({required this.color});

  final Color color;

  /// Whether the mark is painted behind the thin strokes: fills and strokes of
  /// the biggest brush size, so they colour areas in without covering their
  /// outlines. Among themselves, and among the thin strokes, marks keep the
  /// order they were drawn in.
  bool get isBackground;
}

/// A single pen stroke.
class Stroke extends SketchMark {
  /// Strokes at least this wide (relative to the canvas width) are painted
  /// behind the thinner ones: the biggest brush size.
  static const backgroundWidth = 0.05;

  const Stroke({required super.color, required this.width, required this.points});

  /// Width relative to the canvas width.
  final double width;
  final List<Offset> points;

  @override
  bool get isBackground => width >= backgroundWidth;
}

/// An area filled with the bucket: its outline and the outlines of its holes,
/// filled with the even-odd rule.
class Fill extends SketchMark {
  const Fill({required super.color, required this.contours});

  /// Closed outlines, each at least three points.
  final List<List<Offset>> contours;

  @override
  bool get isBackground => true;
}

class Sketch {
  const Sketch(this.marks);

  static const empty = Sketch([]);

  /// Everything drawn, in the order it was drawn.
  final List<SketchMark> marks;

  /// The strokes of [marks], without the fills.
  List<Stroke> get strokes => [...marks.whereType<Stroke>()];

  /// [marks] in the order they're painted: the background ones first, then
  /// the thin strokes on top, each in the order they were drawn.
  Iterable<SketchMark> get layered => layer(marks);

  bool get isEmpty => marks.isEmpty;

  /// [marks] in the order they're painted, see [layered].
  static Iterable<SketchMark> layer(List<SketchMark> marks) sync* {
    for (final mark in marks) {
      if (mark.isBackground) yield mark;
    }
    for (final mark in marks) {
      if (!mark.isBackground) yield mark;
    }
  }
}

/// A drawn character that is part of the server's gacha pool.
class CharacterCard {
  /// The longest title a character can have.
  static const maxTitleLength = 60;

  const CharacterCard({
    required this.id,
    required this.subject,
    required this.title,
    required this.rarity,
    required this.prompt,
    required this.artist,
    required this.sketch,
    this.day = 0,
    this.theme,
    this.promptAuthor,
    this.premadePrompt = false,
  });

  final String id;

  /// The player the drawing depicts.
  final String subject;
  final String title;
  final Rarity rarity;
  final String prompt;

  /// The player who drew it.
  final String artist;
  final Sketch sketch;

  /// The day the card was added to the pool (0 = initial setup).
  final int day;

  /// The theme of the prompt a challenger was drawn from.
  final DailyTheme? theme;

  /// The player who wrote the prompt a challenger was drawn from, where the
  /// game says; [premadePrompt] if nobody did, so a premade title stood in.
  final String? promptAuthor;
  final bool premadePrompt;

  /// Scenery to show the character in.
  DailyTheme get scenery => theme ?? DailyTheme.forest;
}
