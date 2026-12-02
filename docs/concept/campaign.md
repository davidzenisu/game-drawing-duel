---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: campaign
category: concept
---
The campaign lets players revisit the drawings of past weeks, outside the daily loop: every finished week becomes a **world**, a gauntlet of stages against that week's challengers. A stage is a puzzle, as **each hero fights only once per stage**. Worlds stay open for good, so past weeks' worlds can still be cleared later.

For now, the campaign is **only in the mockup** (the **Campaign** button in the heroes menu); the regular app doesn't show it yet. Speed mode has no campaign, as it has no weeks.

# Worlds

- **One world per week**: the world of a week holds the challengers ranked in it (see the week ranking in [premise](./premise.md)), but its **crowned** ones: the 3 weekly heroes and the 3 Arena winners of that week are heroes now.
- **Frozen**: a world is generated once and never changes after that: its challengers with their stars, their Arena ratings, its win rates, its stage order and its names. Online, it's generated once the Arena of its challengers is decided, on the Monday a week after the week is over (week 1's world opens in week 3), and saved then. The mockup generates it as soon as the week is over, so it can be tried from day 8, with the Arena as if decided then and the mockup's sample win rates.
- **Win rates**: a world uses the win rates from the **Arena of its own challengers** (see [Win Rates](./win-rates.md)), not this week's.
- **Names**: a world and each of its stages get a funny name, drawn from premade lists (one for worlds, one per theme for stages) when the world is generated: "Week 1 · The Land of Five More Minutes". Online, admins are to edit the lists in **Game content**, like the prompts.
- The **Campaign** screen lists the worlds, newest first, each with a strip of its stages' sceneries, its stages cleared and its medals ("1 of 4 stages cleared · 2 of 12 medals"). Before the first world, it says "The first world opens once the first week is over."

# Stages

- **One stage per theme**: a challenger belongs to the stage of the theme it was drawn in, so a world has up to 7 stages. A theme without challengers left is left out, so the world has fewer.
- **Order by difficulty**: the stages go from the easiest theme to the hardest: the average stars of its challengers (their own, boost, Arena and best win-rate ☆ against any player); ties in weekday order.
- **2 to 5 fights**: the easiest stage fights **2** challengers, the hardest **5**, the ones between rising evenly (7 stages: 2, 3, 3, 4, 4, 5, 5). A theme with fewer challengers fights the ones it has. A stage fights its theme's highest-rated challengers in the Arena (one without enough matchups sits in the middle, like an average drawing), **weakest first**; the best one comes last as the **boss**. Its title carries the boss's nameplate: "1 · Royal Castle: The Blanket Fort Citadel", "Boss: Kim, Ranger of the Dog Park".
- **Gallery**: the theme's other challengers are shown below the stage, "Also drawn in Royal Castle"; tapping one opens its details, as in the week ranking.
- **Unlocking**: the first stage is open, each other one opens once the one before it is cleared ("Clear stage 1 first").

# Fights

- **Up to 4 fighters**, as in the daily fight, from the whole collection: resting heroes can fight here, and campaign fights don't make them rest.
- **One portrait of each player per team**: a team can't have two heroes portraying the same player ("Sam is in your team").
- **Each hero once per stage**: a hero that fought in the current attempt is greyed out ("Fought this stage").
- **Stars shown**: a challenger shows its stars (its own and boost stars, with its Arena stars: "5 ★ · +1 from the Arena"), and the picked team shows whether it would win: "Your 6 ★ against 5 ★: a win.". Win rates add stars as in the daily fight, with the world's frozen win rates: every hero shows its "+N ★" or "−N ★".
- **Crowd favourites**: a challenger that beats an average drawing at least **70%** of the time in its Arena (see [The Arena](./premise.md#the-arena)) gets **+1★**, from **85%** **+2★**, shown in the fight as "+N from the Arena".
- **Clearing a stage**: win all its fights in a row. A lost fight (ties go to the challenger) ends the attempt: **Try again** starts the stage over with every hero back; **Start over** does the same during an attempt. A cleared stage can be played again, for the medals still missing.

# Rewards

- **A stage clear**: **1 pull**, the first time.
- **3 medals per stage**, each earned once, with any clear of the stage:

| Medal | Goal | Reward |
|---|---|---|
| Photo Finish (bronze) | Win **every** fight of the stage by exactly 1 ★ | 1 ⭐ |
| A twist (silver), one per stage, picked when the world is generated | *Lone Wolf*: beat a challenger with a single hero. *Mirror Match*: beat a challenger with a hero portraying the same player. *Humble Beginnings*: win a fight with basics only. *Win-Rate Wizard*: get 2 ★ or more from win rates in one fight. *No Legends*: clear the stage without a ★★★★ legend. | 2 ⭐ |
| Thrifty (gold) | Clear the stage with at most **N heroes** in total, N being **2 per fight** | 3 ⭐ |

- A clear shows "Stage cleared!" with the pull and the new medals; the stars and pulls are celebrated like others.
- A world gives up to 7 pulls and 42 ⭐: the numbers are to be balanced.
