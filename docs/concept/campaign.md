---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: campaign
category: concept
---
The campaign lets players revisit the drawings of past weeks, outside the daily loop: every finished week becomes a **world**, a gauntlet of stages against that week's challengers. A stage is a puzzle, as **each hero fights only once per stage**. Worlds stay open for good, so past weeks' worlds can still be cleared later.

For now, the campaign is **only in the mockup** (the **Campaign** button on the daily hub, below Heroes; **Start on day 15** on the sign-up screen starts with week 1's world open); the regular app doesn't show it yet. Speed mode has no campaign, as it has no weeks.

# Worlds

- **One world per week**: the world of a week holds the challengers ranked in it (see the week ranking in [premise](./premise.md)), but its **crowned** ones: the 3 weekly heroes and the 3 Arena winners of that week are heroes now.
- **Frozen**: a world is generated once and never changes after that: its challengers with their stars, their Arena ratings, its win rates, its stage order and its names. It's generated once the Arena of its challengers is decided, on the Monday a week after the week is over, and saved then: the challengers of week 1 are voted on in week 2, so week 1's world opens on the Monday of week 3 (day 15 in the mockup, with the mockup's sample win rates).
- **Win rates**: a world uses the win rates from the **Arena of its own challengers** (see [Win Rates](./win-rates.md)), not this week's.
- **Names**: a world and each of its stages get a funny name, drawn from premade lists (one for worlds, one per theme for stages) when the world is generated: "Week 1 · The Land of Five More Minutes". Online, admins are to edit the lists in **Game content**, like the prompts.
- A world shows its **win rates**, compactly, above its stages: every pair of players with extra stars ("Alex +1 ★ vs Sam"), or that there are none.
- The **Campaign** screen lists the worlds, newest first, each with a strip of its stages' sceneries, its stages cleared and its medals ("1 of 4 stages cleared · 2 of 12 medals"). Before the first world, it says "The first world opens once the Arena of week 1 is decided, on the Monday of week 3."

# Stages

- **One stage per theme**: a world always has 7 stages, one per theme; a challenger belongs to the stage of the theme it was drawn in.
- **Order by difficulty**: the stages go from the easiest theme to the hardest: the average stars of its challengers (their own, boost, Arena and best win-rate ☆ against any player); a theme without challengers counts as an average one; ties in weekday order.
- **2 to 5 fights**: the easiest stage has **2** fights, the hardest **5**, the ones between rising evenly (2, 3, 3, 4, 4, 5, 5). A stage fights its theme's highest-rated challengers in the Arena (one without enough matchups sits in the middle, like an average drawing). A theme with too few challengers for its fights (or none) **borrows** the best ones of other themes that aren't fought yet, and once every challenger is fought, the best ones again; they fight in the stage's scenery.
- **Copies**: every fight has a **target** of stars, and as many **copies** of its challenger as it takes to reach it ("×3", "3 × 4 = 12 ★"). The targets rise from **10 ★** for the first fight of the easiest stage to **12 ★** for its boss, and from 12 ★ to **15 ★** for the hardest stage's, fight by fight and stage by stage. A fight never has more than **15 ★** (four legends win it without win rates), so a challenger that two copies would take over it fights alone, even below its target.
- **Weakest first, boss last**: a stage's fights go from the fewest stars to the most; the best-rated challenger is the **boss**, the last and hardest fight, with more copies if it takes them to be the hardest (when even that isn't enough, the hardest fight is the boss). Its title carries the boss's nameplate: "1 · Royal Castle: The Blanket Fort Citadel", "Boss: Kim, Ranger of the Dog Park".
- **Gallery**: the theme's other challengers are shown below the stage, "Also drawn in Royal Castle"; tapping one opens its details, as in the week ranking.
- **Unlocking**: the first stage is open, each other one opens once the one before it is cleared ("Clear stage 1 first").

# Fights

- **Up to 4 fighters**, as in the daily fight, from the whole collection: resting heroes can fight here, and campaign fights don't make them rest.
- **One portrait of each player per team**: a team can't have two heroes portraying the same player ("Sam is in your team").
- **Each hero once per stage**: a hero that fought in the current attempt is greyed out ("Fought this stage").
- **Stars shown**: a challenger shows its stars, all copies together (each with its own, boost and Arena stars: "2 × 6 = 12 ★ · +1 each from the Arena"), and the picked team shows whether it would win: "Your 13 ★ against 12 ★: a win.". Win rates add stars as in the daily fight, with the world's frozen win rates: every hero shows its "+N ★" or "−N ★".
- **Crowd favourites**: a challenger that beats an average drawing at least **70%** of the time in its Arena (see [The Arena](./premise.md#the-arena)) gets **+1★**, from **85%** **+2★**, on every copy, shown in the fight as "+N from the Arena". A challenger's win-rate stars count once per hero it beat, not per copy.
- **Clearing a stage**: win all its fights in a row. A lost fight (ties go to the challenger) ends the attempt: **Try again** starts the stage over with every hero back; **Start over** does the same during an attempt. A cleared stage can be played again, for the medals still missing.

# Rewards

- **A stage clear**: **1 pull**, the first time.
- **3 medals per stage**, each earned once, with any clear of the stage:

| Medal | Goal | Reward |
|---|---|---|
| Photo Finish (bronze) | Win **every** fight of the stage by exactly 1 ★ | 1 ⭐ |
| A twist (silver), one per stage, picked when the world is generated among the ones its fights allow (a legend brings 4 ★ at most, plus a win-rate star: with fights of 10 ★ and more, Lone Wolf and Humble Beginnings never come up for now) | *Lone Wolf*: beat a challenger with a single hero. *Mirror Match*: beat a challenger with a hero portraying the same player. *Humble Beginnings*: win a fight with basics only. *Win-Rate Wizard*: get 2 ★ or more from win rates in one fight. *No Legends*: clear the stage without a ★★★★ legend. | 2 ⭐ |
| Thrifty (gold) | Clear the stage with at most **N heroes** in total: as few as legends alone could win each fight with, and one to spare | 3 ⭐ |

- A clear shows "Stage cleared!" with the pull and the new medals; the stars and pulls are celebrated like others.
- A world gives up to 7 pulls and 42 ⭐: the numbers are to be balanced.
