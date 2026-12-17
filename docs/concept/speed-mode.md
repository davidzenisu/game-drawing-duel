---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: speed-mode
category: concept
---

Speed mode is a "one-off" server session of about 17 minutes. It replaces the old test sessions. It follows the same rules as any "generic" server (see [Initial Setup](./initial-setup.md)): 5 to 10 players, and everyone has to join before the admin starts. It then goes through the following phases back-to-back, each on a timer:

- Setup: 5 min
- Day 1: Title (1 min)
- Day 2: Title + Drawing (2 min)
- Day 3: Title + Drawing + Boost (3 min)
- Day 4: Drawing + Boost + Fighters (3 min)
- Day 5: Boost + Fighters (2 min)
- Day 6: Fighters (1 min)
- End: Final ranking

A day ends early once every player has done everything there is to do that day, or has ended their day. The admin can also skip to the next day.

The hub keeps up on its own: every 5 seconds it checks today (who ended their day, whether a new day started), and reloads the pool, the collection, summons, challengers, gifts and achievements only once a new day starts. It only checks while the hub is on screen, not under another screen or in a hidden tab, and catches up as soon as you're back.

### Setup
- Only two drawings per player, spread out across the different rarities:
	- For 5 players: 5☆, 1☆☆, 2☆☆☆, 2☆☆☆☆
	- For 6 players: 6☆, 2☆☆, 2☆☆☆, 2☆☆☆☆
	- For 7 players: 7☆, 2☆☆, 3☆☆☆, 2☆☆☆☆
	- For 8 players: 8☆, 3☆☆, 3☆☆☆, 2☆☆☆☆
	- For 9 players: 9☆, 3☆☆, 3☆☆☆, 3☆☆☆☆
	- For 10 players: 10☆, 4☆☆, 3☆☆☆, 3☆☆☆☆
- Every player draws the 1☆ (basic) drawing of the next player, and one higher ☆ drawing of the player after that. So everyone is drawn twice.
- Only the 1☆ setup drawing is gained by the player who drew it, not the higher ☆ one. The higher ☆ drawings only go into the gacha pool.
- The setup ends once everyone is done, or after 5 minutes with whatever was drawn by then.

### Days
- Challenger titles are only written on days 1 to 3, so the last days finish the loop: drawing on days 2 to 4, boosting on days 3 to 5, fighting on days 4 to 6.
- A player who didn't draw on a day can't boost on the next (drawings on days 2 to 4, so boosts on days 3 to 5), and chance doesn't spread their stars either: only the players who drew boost, so a few missed drawings in a short session don't pile everyone's boosts onto the challengers that are left (see [Skipped Days](./skipped-days.md)). With nothing to boost, that player's day can still end early once they've done the rest.
- For each win: get one pull for each star that the challenger has (speed mode only), plus the fight's victory stars, the difference between both sides' stars at most 5, like outside speed mode (see [Premise](./premise.md)).
- There is no weekly finale, no week ranking, no trophies, no win rates, no extra star for choosing a player picked least this week, no giving up a fight and no **One more** after a win: a win's pulls and stars are paid right away.
- Rewards hide the levels of wins, streaks and close calls above 3, as there are at most three fights of your own (see [Premise](./premise.md)).
- Hurries can be sent on days 1 to 3: a hurry hits the target's drawing the next day, and the last drawings are on day 4.
- The daily hub greys out the steps a day has nothing for (e.g. choosing a challenger after day 3); tapping one tells why.

Total drawings: 5 per player (25-50 drawings)

### End
After day 6, all of the session's challengers are ranked by their stars. The winner is presented first with its amount of stars. Then every other challenger scrolls by automatically in a smaller display, also showing its amount of stars.

Old speed mode sessions (older than 1 day) are deleted by an admin-only cleanup API.

### Balancing notes
Average player battlers in speed mode:
- enough 1 ☆
- Realistically no more than 1-2x 4 ☆☆☆☆
- 2-3x ☆☆
- 3-4x ☆☆☆

Average stars in a fight: ~8☆ per fight (average of ☆☆ per fighter)
Min stars per fight: 4☆
Max stars per fight: 14☆ (but very unlikely, more around 12 on average)

### Open ideas
- The stronger your opponents are, the stronger the challenger becomes? > Yes, reward better drawings!
- Rather than only a ranking at the end, a massive battle > lowest ranking challenger who won starts?
