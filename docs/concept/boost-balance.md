---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: boost-balance
category: concept
---
Each week, the boost stars every player gives a day change with how the fights of the week before went, so challengers and heroes stay about even.

This works the following way:
- In the first week, every player gives **3** boost stars a day.
- The balance starts with the week of Monday, 23 November 2026, so servers running when it came in switched between two weeks, not in the middle of one: the weeks before kept 3 boost stars a day, and their first week with it started from 3, changed by the week before's fights.
- A week's boost stars are the ones its challengers are boosted with. A challenger is boosted the day before it's fought, and it counts for the week it's fought in, so a week's stars start on the **Sunday before** it and end on its Saturday: Sunday's boosts already give next week's stars, and every challenger of a week ranking was boosted with the same stars.
- Each following week starts from the week before's boost stars and changes them by the heroes' share of the week before's fights from **Monday to Saturday** (every decided fight counts, also the ones chance picked the fighters for). Sunday's fights are left out: they aren't over yet when Sunday's boosts start. The change is set once Saturday is over.

| Heroes won | Boost stars |
|---|---|
| 90–100% | +2 ★ |
| 70–90% | +1 ★ |
| 50–70% | ±0 ★ |
| 30–50% | −1 ★ |
| 0–30% | −2 ★ |

- A share exactly on an edge counts towards the band above it: 90% gives +2, 70% +1, 50% nothing and 30% −1.
- These bands apply from the week of Monday, 14 December 2026, so from that week's stars on, set by the fights of 7–12 December. The weeks before keep the first bands, and their stars never change, even when computed afresh:

| Heroes won (first bands) | Boost stars |
|---|---|
| 0–20% | −2 ★ |
| 20–40% | −1 ★ |
| 40–60% | ±0 ★ |
| 60–80% | +1 ★ |
| 80–100% | +2 ★ |

- Under the first bands, a share exactly on an edge counted towards the smaller change: 40% and 60% changed nothing, 20% and 80% changed by one.
- It takes at least **6** fights from Monday to Saturday (one a day); with fewer, the stars stay as they were.
- The stars stack week over week, but never go below **3** or above **6** a day.
- One challenger takes all of a player's stars at most, so a player can still put all of them on one.
- Chance spreads the stars a player didn't give the same way: all of the week's stars count.
- Speed mode has no weeks, so it always has 3 boost stars a day.

Where to see it:
- **Boost challengers**: the star tray shows the stars to give ("2 of 4 left"), without more on the balance. With many stars, they shrink to fit a phone. On Sunday, it says below that they're next week's: "Next week's balance: 4 ★, as these challengers are fought on Monday."
- **Week ranking**: this week's **Challengers** start with a short **Boost balance** card, the stars this week's challengers are boosted with: "Boost balance 4 ★ a day", and below "Up from 3 ★ from last week (hero win rate 75%)" ("Down from …", "Same as last week", or "only 5 fights" instead of the win rate when there were too few). The first week has none. On Sunday, as that day's boosts already give next week's stars, the card shows next week's instead: "Next week's boost balance 5 ★ a day", and below "Up from 4 ★ from this week (hero win rate 60%)" ("Down from … from this week", "Same as this week"). So on the first week's Sunday it already shows the second week's.
- **Tutorial**: the boost tutorial's last page, "A balance every week", explains the bands, the fights it takes (Monday to Saturday), the limits and that the new stars start on Sunday.
