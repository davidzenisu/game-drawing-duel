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

Every season gets a **recap** on the first day of the next season (the Monday of week 7 for season 1), open for good, in the heroes menu: its **Season highlights**, greyed out before then ("Season 1's recap opens when season 2 starts, on Monday, 15 February."), open a submenu with a tile for each: the season going on first, greyed out until its recap opens, then every finished season's recap, newest first. A short intro, **Seasons**, shows the first time one is opened: a season is six weeks (season 1 has the launch week on top), and once one is over its recap can be watched any time from Season highlights. Nothing to play: just a look back, and a thank-you. Server admins (`manage:servers`) can open the Season highlights early: in place of the greyed-out tile, a **Season N preview** shows the season going on as a recap with its numbers so far (up to today), marked **PREVIEW** in its corner, to test it on a live server; a preview never counts as seeing the recap, so it earns no pulls.

Until you've seen a recap, the daily hub asks you to each time it opens ("Season 1, wrapped": **Later** or **Watch now**), and its tiles (Season highlights and the season's own) carry a badge. Closing a season's recap for the first time, wherever you are in it, earns **10 pulls**, once per season: they fly into the pulls chip of the screen below.

It's your own season, told like a "wrapped": a story of full-screen pages, each with its own colours, sparkles floating up and its content animating in. Progress bars sit on top, with **Skip** and a close button. Tap the right of the screen (or → or Space) to go on, the left (or ←) to go back.

With music on, the recap plays a slow, epic chiptune loop of its own (timpani, a march and a soaring lead, in D minor), and the game's music comes back as it closes. With sound effects on, every page turns with a whoosh and its moments are heard: a star sparkles as the title pops in; each drawing pops up with a bubbly blip, and a chime once all of them show; the entire server's patter in wave by wave, with the same chime at the end; a star sparkles and a chime rings as the boost stars count up; a fanfare for your biggest fan; stars landing, then a fanfare, for the player you boosted most; a card flips over as each place on the podium rises; your best win lands a hard punch and a victory fanfare, your nemesis a knockout and a sad little tune (a victory fanfare if you're undefeated); for your hurrier, the buzzer goes off, then each message whooshes in; a star sparkles as the next season comes up, and each of its themes pops in with a blip; a star and a chime for the thank-you gift. The overview opens with a sparkling fanfare.

| Page | What it shows |
|---|---|
| **Season N Wrapped** | the title, popping in |
| **Your drawings** | how many challengers you drew that were fought in the season's weeks (as the week ranking counts them), counting up, and all of them as a grid of cards: the camera starts close on the first as it pops up, then zooms out while the others pop up one after another, until all of them show; close up, they run off the screen's edges and under the headline |
| **The entire server's drawings** | on from there without a fade: "While the entire server drew", the count going up from yours to everyone's (yours included, counted the same way), as the camera zooms out further and the other players' challengers pop up around yours in waves, until the whole season shows in one grid; yours stay together in the middle. If their drawings are still loading, a spinner stands in for the count and the zoom waits for them, 10 seconds at most. Without any of yours, it starts close on the server's first challenger |
| **Boost stars** | the boost stars they got, chance's too, counting up as stars burst out, and the average per challenger |
| **Your biggest fan** | the player who gave them the most boost stars, with hearts floating up, and their share of all your boost stars |
| **The player you boosted most** | the player whose challengers fought in the season got the most of the boost stars you gave (chance's too), with stars flying into their name, and their share of all the boost stars you gave |
| **Your most boosted** | your top 3 by their share of the most boost stars they could have got (its three boosters, as every player spreads their boost stars across three challengers, each giving it all of their stars of the day; the earliest drawn first on a tie), on a podium (2nd, 1st, 3rd), each with a ring filling up to its share |
| **Your best win** | the strongest challenger you defeated, by its stars in the fight with its win rate extra stars (the earlier fight on a tie), slamming in against your fighters' stars; each side's stars as the fight counted them, with how many came from win rates ("13 + 1 from win rates") |
| **Your nemesis** | the strongest challenger that defeated you, the same way, also in a fight you gave up ("You gave up" in place of your stars), shaking in |
| **Your hurrier** | the player whose hurries hit you most (the first to hurry you on a tie; on any other tie, the first in the roster), with an alarm clock ringing and up to 5 of their messages popping up as chat bubbles, newest first |
| **More to come** | the next season's seven daily themes, Monday to Sunday, each a little landscape in its colours popping in one after another; while the next season has no themes of its own yet, a promise of new worlds instead |
| **Thank you!** | a thank-you for playing the season, the hope you keep drawing in the next one, and the thank-you gift of 10 pulls, counting up: yours as you close the recap the first time |

A page with nothing to show says so lightly ("Undefeated!", "Nobody hurried you"…) rather than disappearing, so the story has the same pages for everyone. With animations turned off on the device, the sparkles stay still.

The story ends on an **overview**: your season at a glance (challengers drawn across the top, then boost stars received, biggest fan, the player you boosted most and hurrier, two by two), and your top 3, best win and nemesis, each opening its details: the drawing big (tap it for full screen), what got it there, who drew it, the day and theme, and who wrote its prompt. Below them come the **season champions**: every player's season totals of the week's player stats (Giant Slayer, Grand Artist, Addict, Hurry Crew, Prompt Engineer; Addict counts their longest streak within the season), the trophies of each they won over the season's weeks, and each stat's champions, its first places, ties included, if anyone scored. **Replay** plays the story again.

Speed mode has no weeks, so it has no seasons, and no recap, either.
