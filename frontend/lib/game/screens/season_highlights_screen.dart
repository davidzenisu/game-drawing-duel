import 'package:flutter/material.dart';

import '../game_session.dart';
import '../tutorials.dart';
import '../unavailable.dart';
import '../widgets/hub_tile.dart';
import '../widgets/notification_board.dart';
import '../widgets/session_builder.dart';
import '../widgets/ticket_chip.dart';
import '../widgets/tutorial_dialog.dart';
import 'season_recap_screen.dart';

/// The season highlights, off the heroes menu: the season going on first,
/// greyed out until its recap opens (server admins can preview it, with its
/// numbers so far), then a tile per finished season opening
/// its recap ([SeasonRecapScreen]), newest first, marked until you've seen it.
class SeasonHighlightsScreen extends StatelessWidget {
  const SeasonHighlightsScreen({super.key, required this.controller});

  final GameSession controller;

  @override
  Widget build(BuildContext context) {
    return SessionBuilder(
      listenable: controller,
      builder: (context) {
        final c = controller;
        final current = c.seasonOf(c.day);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Season highlights'),
            actions: [
              NotificationBoardButton(session: c),
              TicketChip(tickets: c.tickets, stars: c.stars),
              const SizedBox(width: 12),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: HubGrid(
                    tiles: [
                      // Server admins can preview it, with its numbers so far.
                      if (c.canManageServers)
                        HubTile(
                          icon: Icons.preview_rounded,
                          title: 'Season $current preview',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  SeasonRecapScreen(controller: c, season: current, preview: true),
                            ),
                          ),
                        )
                      else
                        HubTile(
                          icon: Icons.hourglass_top_rounded,
                          title: 'Season $current recap',
                          unavailable: Unavailable.seasonRecapOf(c, current),
                        ),
                      for (final season in c.recapSeasons.reversed)
                        HubTile(
                          icon: Icons.auto_awesome_rounded,
                          title: 'Season $season recap',
                          badge: c.unseenRecaps.contains(season) ? 1 : 0,
                          onTap: () async {
                            await showTutorialOnce(context, c, Tutorial.seasonRecap);
                            if (!context.mounted) return;
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => SeasonRecapScreen(controller: c, season: season),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
