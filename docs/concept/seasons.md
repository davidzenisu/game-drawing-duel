---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: seasons
category: concept
---
*A concept: only the seasons' numbering (the hub's header and the album, see [premise](./premise.md)), their themes and the season recap are built. The foil week is planned in [issue #650](https://github.com/davidzenisu/game-drawing-duel/issues/650), the Hall of Giants and the Final Boss in [issue #522](https://github.com/davidzenisu/game-drawing-duel/issues/522).*

The game runs on three time dimensions, each picking its best drawings in its own way:

| Dimension | What happens | What it picks |
|---|---|---|
| **Day** | Prompt, Draw, Boost, Fight, Vote (in the Arena) | the day's challengers |
| **Week** | the finale and the Arena crown the week's best, the campaign gives the others their roles | 1 **weekly hero** (the most boosted), 3 **Arena winners** (the top 3 of the Arena: a legend, a hero and an adventurer), 7 **bosses** (one per day's theme: its top-rated uncrowned challenger in the Arena); the others become enemies or duds |
| **Season** (6 weeks) | players foil their favourite cards, which meet in the Hall of Giants | the season's **Final Boss** |

# A season's drawings

A **season** is 6 weeks, back to back. A server's first week is **week 0**, usually not a full one, and season 1 has it on top: season 1 is weeks 0 to 6, season 2 weeks 7 to 12 and so on. Its **drawings** are the challengers that count for its weeks, by the day of their fight, as in the week ranking and the album: a challenger drawn on the Friday of a season's week 6 is fought on the Monday after, so it's the next season's.

Every season has its own seven **daily themes**, one per weekday (see [Themes](./themes.md)): season 1 runs from the Enchanted Forest to the Royal Castle, season 2 from the Sunken City to the Candy Kingdom. They switch on the Monday of the season's first week, so a season's drawings are the challengers of its own themes.

A week's drawings go through four phases (see [Trading Post](./trading-post.md)): the daily loop in their own week, the Arena the week after, the campaign the week after that, and the Trading Post a week later. So a season's last week reaches the Trading Post in the next season's week 3, and by then every drawing of the season is crowned or a card, in the daily packs.

# The finale

A season's **finale** fills the **next season's weeks 4 to 6**, on the season's drawings alone:

| Season week | Finale of the previous season |
|---|---|
| 4 | **Foil week**: each player foils one card of the previous season that they own and another player drew |
| 5 | **Hall of Giants**: only the foiled cards enter; players vote for them, and the lowest-voted drop out every day until two remain |
| 6 | **Final Boss**: the giant voted for most, one boss for the whole server to beat together |

Season 1 has no other finale than its recap (see [The recap](#the-recap)): season 2's weeks 4 to 6 hold the rest of it. The finale keeps the seasons apart: a season's drawings only ever compete with each other, and each season finishes off the one before.

```
week:      0  1  2  3  4  5  6 | 7  8  9  10    11    12   | 13 14 15  16    17    18
season:    ---- season 1 ----- | ------- season 2 -------- | ------- season 3 --------
finale:    (none)              |          Foil  Hall  Boss |            Foil  Hall  Boss
                               |          (of season 1)    |            (of season 2)
```

# Season by season

Season 1 builds up week by week, as the first week's drawings reach each phase:

| Week | Open |
|---|---|
| 0 | Daily loop |
| 1 | Daily loop, Arena |
| 2 | Daily loop, Arena, Campaign |
| 3 to 6 | Daily loop, Arena, Campaign, Trading Post (calls to arms) |

Every later season has everything open all along, and its weeks 4 to 6 add the previous season's finale:

| Week | Open |
|---|---|
| 1 to 3 (weeks 7 to 9 in season 2) | Daily loop, Arena, Campaign, Trading Post |
| 4 (week 10) | the same, plus the foil week |
| 5 (week 11) | the same, plus the Hall of Giants |
| 6 (week 12) | the same, plus the Final Boss |

# The recap

Every season gets a **recap** on the first day of the next season (the Monday of week 7 for season 1), open for good: a **Season recap** button on the daily hub, below the Trading Post, and in the heroes menu, greyed out before then ("Season 1's recap opens when season 2 starts, on Monday, 15 February."). A short intro shows the first time it's opened. Nothing to play and nothing to win: just a look back, the same for every player.

- **Highlights**: the season's **most boosted** challenger (the most boost stars of the challengers fought in its weeks) and the hero that **won the most fights** in it.
- **Season champions**: every player's season totals of the week's player stats (Giant Slayer, Grand Artist, Addict, Hurry Crew, Prompt Engineer; Addict counts their longest streak within the season), the trophies of each they won over the season's weeks, and each stat's champions: its first places, ties included, if anyone scored.
- **Week by week**: each week's weekly hero, its Arena winners (1st to 3rd) and its world's name and bosses, the boss of each stage with its stars. A week's Arena is decided the week after and its world opens the week after that, so the season's last Arena winners and bosses fill in as they come ("Its Arena winners and bosses come on Monday, 22 February.").

Every drawing shows as a card; tapping one opens its details, like the album: the drawing big (tap it for full screen), what got it there, who drew it, the day and theme, and who wrote its prompt. Unlike the album, the recap shows every drawing to everyone, owned or not. Once more seasons are over, chips at the top switch between their recaps.

Speed mode has no weeks, so it has no seasons, and no recap, either.
