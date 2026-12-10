import 'dart:math';

import 'package:flutter/material.dart';

import '../rules/daily_loop.dart';
import '../rules/models.dart';
import '../rules/themes.dart';
import 'card_art.dart';
import 'sketch_canvas.dart';
import 'themed_background.dart';

/// Wraps a standee, e.g. to animate it or add an HP bar.
typedef StandeeWrapper = Widget Function(BuildContext context, Widget standee);

/// The fight layout from `docs/images`: the challenger stands large at the
/// top next to its nameplate, up to four smaller fighters line up below. In
/// a campaign fight ([challengerStars]), the challengers stand side by side
/// at the top instead, each with its nameplate below it.
class FightStage extends StatelessWidget {
  const FightStage({
    super.key,
    required this.theme,
    required this.challenger,
    required this.fighters,
    this.showEmptySlots = false,
    this.onSlotTap,
    this.wrapChallenger,
    this.wrapFighter,
    this.wrapNameplate,
    this.starChanges,
    this.companions = const [],
    this.challengerStars,
  });

  final DailyTheme theme;
  final CharacterCard challenger;
  final List<FighterEntry> fighters;

  /// Fills the row up to four with empty, tappable slots.
  final bool showEmptySlots;
  final ValueChanged<int>? onSlotTap;
  final StandeeWrapper? wrapChallenger;
  final Widget Function(BuildContext context, int index, Widget standee)? wrapFighter;

  /// Wraps a nameplate, e.g. to animate it: the challenger's at
  /// [FightBeat.challenger], else the fighter's at that index.
  final Widget Function(BuildContext context, int index, Widget plate)? wrapNameplate;

  /// The win rate star change each fighter brings, by index: positive when
  /// it gets extra stars, negative when the challenger gets them against it.
  /// Shown as a badge on its standee unless zero.
  final List<int>? starChanges;

  /// Challengers fighting beside [challenger] in a campaign fight.
  final List<CharacterCard> companions;

  /// In a campaign fight, every challenger's stars, [challenger] first, then
  /// the [companions]: they stand side by side, each with its nameplate
  /// below it, its stars in red on it. Null in the daily fights.
  final List<int>? challengerStars;

  /// The stage's height on a [FightPage] that scrolls, enough for the
  /// standees and nameplates to keep their size.
  static const minHeight = 480.0;

  /// Height of a standee relative to its width (card plus base).
  static const _standeeHeight = 1 / cardAspectRatio + 0.62 * 0.32;

  @override
  Widget build(BuildContext context) {
    return ThemedBackground(
      theme: theme,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final topHeight = height * 0.58;
          final bottomHeight = height - topHeight;
          // Room above and below the challenger, for its HP bar and a margin.
          const challengerRoom = 64.0;
          final challengerWidth = min(width * 0.42, (topHeight - challengerRoom) / _standeeHeight);
          final slots = showEmptySlots ? FightSetup.maxFighters : fighters.length;
          final slotSpace = (width - 16) / FightSetup.maxFighters;
          const plateHeight = 76.0;
          final fighterWidth = min(slotSpace * 0.78, (bottomHeight - plateHeight - 24) / _standeeHeight);

          final challengerStandee = Standee(card: challenger, width: challengerWidth);
          return Column(
            children: [
              if (challengerStars case final stars?)
                SizedBox(height: topHeight, child: _lineup(context, width, stars))
              else
                SizedBox(
                  height: topHeight,
                  child: Row(
                    children: [
                      Expanded(
                        flex: 12,
                        child: Center(child: wrapChallenger?.call(context, challengerStandee) ?? challengerStandee),
                      ),
                      Expanded(
                        flex: 8,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 16),
                          child: Align(
                            alignment: const Alignment(0, -0.35),
                            child: SizedBox(width: double.infinity, child: _nameplate(context, width, topHeight)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              SizedBox(
                height: bottomHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < slots; i++)
                        SizedBox(
                          width: slotSpace,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: i < fighters.length
                                ? _fighter(context, i, fighterWidth)
                                : _EmptySlot(
                                    width: fighterWidth,
                                    onTap: onSlotTap == null ? null : () => onSlotTap!(i),
                                  ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The challengers side by side, each with its nameplate and stars
  /// below it; the first one is [challenger], wrapped like it.
  Widget _lineup(BuildContext context, double width, List<int> stars) {
    final all = [challenger, ...companions];
    final columnWidth = (width - 16) / all.length;
    final compact = all.length > 1;
    return Padding(
      // Room above for the HP bar.
      padding: const EdgeInsets.fromLTRB(8, 28, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, card) in all.indexed)
            SizedBox(
              width: columnWidth,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: () {
                          final standee = Standee(card: card, width: min(columnWidth * 0.85, width * 0.42));
                          return i == 0 ? wrapChallenger?.call(context, standee) ?? standee : standee;
                        }(),
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      // A lone challenger's nameplate keeps to a card's width.
                      width: compact ? double.infinity : min(columnWidth, 300),
                      child: () {
                        final plate = Nameplate(
                          name: card.subject,
                          title: card.title,
                          nameFirst: true,
                          compact: compact,
                          enemyStars: i < stars.length ? stars[i] : null,
                        );
                        return i == 0 ? wrapNameplate?.call(context, FightBeat.challenger, plate) ?? plate : plate;
                      }(),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The challenger's nameplate beside it: a long title takes as many
  /// lines as fit the [height] of the challenger's row.
  Widget _nameplate(BuildContext context, double width, double height) {
    final large = width > 360;
    final plate = Nameplate(
      name: challenger.subject,
      title: challenger.title,
      rarity: challenger.rarity,
      nameFirst: true,
      large: large,
      // A margin above and below.
      titleLines: Nameplate.titleLinesToFit(context, maxHeight: height - 24, large: large),
    );
    return wrapNameplate?.call(context, FightBeat.challenger, plate) ?? plate;
  }

  Widget _fighter(BuildContext context, int index, double width) {
    final fighter = fighters[index];
    final standee = Standee(card: fighter.card, width: width, effects: fighter.effects, element: fighter.element);
    var wrapped = wrapFighter?.call(context, index, standee) ?? standee;
    final change = starChanges != null && index < starChanges!.length ? starChanges![index] : 0;
    if (change != 0) {
      wrapped = Stack(
        clipBehavior: Clip.none,
        children: [
          wrapped,
          Positioned(top: -6, right: -6, child: StarChangeBadge(change: change)),
        ],
      );
    }
    final plate = Nameplate(name: fighter.card.subject, title: fighter.card.title, compact: true);
    return GestureDetector(
      onTap: onSlotTap == null ? null : () => onSlotTap!(index),
      child: Column(
        children: [
          wrapped,
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64, minWidth: double.infinity),
            child: wrapNameplate?.call(context, index, plate) ?? plate,
          ),
        ],
      ),
    );
  }
}

/// A page with a [FightStage] above what goes [below] it (text and
/// buttons): the stage takes the room [below] leaves. On a page less than
/// [scrollBelow] high, as on a phone held sideways, that would squeeze the
/// stage, so the stage is [FightStage.minHeight] high instead and the whole
/// page scrolls.
class FightPage extends StatelessWidget {
  const FightPage({super.key, required this.stage, required this.below});

  final Widget stage;
  final Widget below;

  /// The page height below which the page scrolls: well under a small phone
  /// held upright, so its buttons stay in view.
  static const scrollBelow = 520.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxHeight < scrollBelow
          ? SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: FightStage.minHeight, child: stage),
                  below,
                ],
              ),
            )
          : Column(
              children: [
                Expanded(child: stage),
                below,
              ],
            ),
    );
  }
}

class _EmptySlot extends StatelessWidget {
  const _EmptySlot({required this.width, this.onTap});

  final double width;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        GestureDetector(
          onTap: onTap,
          child: Container(
            width: width,
            height: width / cardAspectRatio,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: const Icon(Icons.add_rounded, color: Colors.white, size: 32),
          ),
        ),
        StandeeBase(width: width * 0.62),
        const SizedBox(height: 6),
        Text(
          'Add fighter',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: Colors.white,
            shadows: const [Shadow(blurRadius: 3, color: Colors.black54)],
          ),
        ),
      ],
    );
  }
}

/// A win rate star change: "+2 ★" in green when it's yours, "−1 ★" in red
/// when the challenger gets it.
class StarChangeBadge extends StatelessWidget {
  const StarChangeBadge({super.key, required this.change});

  final int change;

  @override
  Widget build(BuildContext context) {
    final yours = change > 0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: yours ? Colors.green.shade700 : Colors.red.shade700,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 3)],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          '${yours ? '+' : '−'}${change.abs()} ★',
          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}
