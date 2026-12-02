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
- **3 to 7 fights**: the easiest stage has **3** fights, the hardest **7**, the ones between rising evenly (3, 4, 4, 5, 6, 6, 7).
- **Stars in all**: every stage has a target for all its fights' stars together, rising evenly from **10 ★** for the easiest stage to **50 ★** for the hardest (10, 17, 23, 30, 37, 43, 50). No stage has more than 50 ★, and no fight more than **15 ★** (four legends win it without win rates).
- **Who's fought**: a stage first fights its theme's highest-rated challengers in the Arena (one without enough matchups sits in the middle, like an average drawing), one fight each. For the fights it has too few challengers for (all of them without any), it **borrows** challengers of other themes: the ones in the world the least first, for as much variety as possible. Once every challenger is in a stage, the same ones come again, as separate fights, but never twice in a stage while another isn't in it.
- **More challengers in a fight**: while a stage's fights are short of its target, a fight takes another challenger, standing on its own standee beside the first, up to **3** in a fight: the weakest fight first, and the challengers fitting what's missing first (the same one can stand twice). A stage can be a couple of stars short of 50 ★ when no challenger fits what's missing.
- **Weakest first, boss last**: a stage's fights go from the fewest stars to the most; the last, hardest one is the **boss**. Its title carries the boss's nameplate (its first challenger's): "1 · Royal Castle: The Blanket Fort Citadel", "Boss: Kim, Ranger of the Dog Park" ("(+1)" with another challenger beside it).
- **Gallery**: the theme's other challengers are shown below the stage, "Also drawn in Royal Castle"; tapping one opens its details, as in the week ranking.
- **Unlocking**: the first stage is open, each other one opens once the one before it is cleared ("Clear stage 1 first").

# Rule cards

Every stage has a **rule card**, drawn when the world is generated (and frozen with it) among the ones its fights can be won under: every fight has fewer stars than a team can bring under it, without win rates. It shows on the stage card ("3 fights · Mixed party"), on the stage page and below every fight.

| Rule | What it does | A team brings at most |
|---|---|---|
| Basics count double | Basic heroes bring 2 ★. | 16 ★ |
| Tired legends | Legends bring 2 ★ fewer. | 12 ★ |
| Mixed party | No two heroes of the same rarity in a team (greyed out: "A legend is in your team"). | 10 ★ |
| Narrow pass | At most 3 heroes a fight. | 12 ★ |
| Home crowd | A hero portraying a player of the fight brings 2 ★ more. | 16 ★ |
| Upside down | Win rates switch sides: each side gets the other's win-rate stars. | 16 ★ |

A hero's "+N ★" / "−N ★" in the roster and on the stage counts its rule stars with its win rates, and the fight reveal shows them as "+N from the rule".

# Paths

Before every fight but the boss, the stage offers two ways (shown one above the other in the stage's path, and as two buttons, "Choose your way:"):
- **Steady**: the fight as it is.
- **Risky**: the same fight with one more challenger (the one in the world the least, within the rule's and the fight's limits), for a **reward** if it's won:
  - **Rally**: +2 ★ for your team in the boss fight (shown as "Rallied: +2 ★", and in the boss fight's reveal as "+2 rallied").
  - **Second wind**: the heroes of that fight can fight again in this stage.

A path has as many fights as the stage, so every path ends at the boss; once a fight is fought, the path shows only the way taken. A step where no challenger fits has only the steady way.

# Fights

- **Up to 4 fighters**, as in the daily fight, from the whole collection: resting heroes can fight here, and campaign fights don't make them rest.
- **One portrait of each player per team**: a team can't have two heroes portraying the same player ("Sam is in your team").
- **Each hero once per stage**: a hero that fought in the current attempt is greyed out ("Fought this stage").
- **Stars shown**: the challengers of a fight stand side by side at the top, each with its nameplate below it: who it portrays, its title and its stars (its own, boost and Arena stars) in red, as an enemy's, on as many rows as they take. The picked team shows whether it would win against them all: "Your 12 ★ against 11 ★: a win.". Win rates add stars as in the daily fight, with the world's frozen win rates, for every hero against every challenger of the fight: every hero shows its "+N ★" or "−N ★".
- **Crowd favourites**: a challenger that beats an average drawing at least **70%** of the time in its Arena (see [The Arena](./premise.md#the-arena)) gets **+1★**, from **85%** **+2★**, shown in the fight as "+N from the Arena".
- **Clearing a stage**: win all its fights in a row. A lost fight (ties go to the challenger) ends the attempt: **Try again** starts the stage over with every hero back; **Start over** does the same during an attempt. A cleared stage can be played again, for the medals still missing.

# Rewards

- **A stage clear**: **1 pull**, the first time.
- **3 medals per stage**, each earned once, with any clear of the stage:

| Medal | Goal | Reward |
|---|---|---|
| Photo Finish (bronze) | Win **every** fight of the stage by exactly 1 ★ | 1 ⭐ |
| A twist (silver), one per stage, picked when the world is generated among the ones its fights allow (a legend brings 4 ★ at most, plus a win-rate star: e.g. Humble Beginnings only with a fight four basics can beat) | *Lone Wolf*: beat a challenger with a single hero. *Mirror Match*: beat a challenger with a hero portraying the same player. *Humble Beginnings*: win a fight with basics only. *Win-Rate Wizard*: get 2 ★ or more from win rates in one fight. *No Legends*: clear the stage without a ★★★★ legend. | 2 ⭐ |
| Thrifty (gold) | Clear the stage with at most **N heroes** in total: as few as legends alone could win each fight with, and one to spare | 3 ⭐ |

- A clear shows "Stage cleared!" with the pull and the new medals; the stars and pulls are celebrated like others.
- A world gives up to 7 pulls and 42 ⭐: the numbers are to be balanced.
