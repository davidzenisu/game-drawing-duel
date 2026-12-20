import 'dart:math';

import 'package:flutter/material.dart';

import '../rules/daily_loop.dart';
import '../rules/models.dart';
import '../rules/themes.dart';
import 'animated_fight.dart';
import 'card_art.dart';
import 'sketch_canvas.dart';
import 'themed_background.dart';

/// A call to arms' fight: the [hero] stands large at the top next to its
/// nameplate, the army in [rows] below it (each a list of its fighters'
/// cards, in fighting order: the boss's row, the wanted cards', the
/// others'), on [theme]'s scenery. No stars: only their life.
class ArmyStage extends StatelessWidget {
  const ArmyStage({
    super.key,
    required this.theme,
    required this.hero,
    required this.rows,
    required this.wrap,
  });

  final DailyTheme theme;
  final CharacterCard hero;
  final List<List<CharacterCard>> rows;
  final FightWrappers wrap;

  /// Height of a standee relative to its width (card plus base).
  static const _standeeHeight = 1 / cardAspectRatio + 0.62 * 0.32;

  /// Room above a fighter for its life bar, and below it.
  static const _fighterRoom = 32.0;

  @override
  Widget build(BuildContext context) {
    return ThemedBackground(
      theme: theme,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final topHeight = height * 0.4;
          final bottomHeight = height - topHeight;
          // Room above and below the hero, for its life bar and a margin.
          const heroRoom = 56.0;
          final heroWidth = min(width * 0.36, (topHeight - heroRoom) / _standeeHeight);
          final widest = rows.fold(1, (most, row) => max(most, row.length));
          final rowHeight = (bottomHeight - 8) / max(1, rows.length);
          final fighterWidth = min(
            min((width - 16) / widest * 0.8, width * 0.2),
            (rowHeight - _fighterRoom) / _standeeHeight,
          );
          final large = width > 360;
          final plate = Nameplate(
            name: hero.subject,
            title: hero.title,
            rarity: hero.rarity,
            nameFirst: true,
            large: large,
            titleLines: Nameplate.titleLinesToFit(context, maxHeight: topHeight - 24, large: large),
          );
          var index = 0;
          return Column(
            children: [
              SizedBox(
                height: topHeight,
                child: Row(
                  children: [
                    Expanded(
                      flex: 12,
                      child: Center(
                        child: wrap.challenger(context, Standee(card: hero, width: heroWidth)),
                      ),
                    ),
                    Expanded(
                      flex: 8,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 16),
                        child: Align(
                          alignment: const Alignment(0, -0.35),
                          child: SizedBox(
                            width: double.infinity,
                            child: wrap.nameplate(context, FightBeat.challenger, plate),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              for (final row in rows)
                SizedBox(
                  height: rowHeight,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final card in row)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: wrap.fighter(
                            context,
                            index++,
                            Standee(card: card, width: fighterWidth),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
