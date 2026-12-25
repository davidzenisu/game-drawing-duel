---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: campaign
category: concept
---
The campaign lets players revisit the drawings of past weeks, outside the daily loop: every finished week becomes a **world**, a gauntlet of stages against that week's challengers. A stage is a puzzle, as **each hero fights only once per stage**. Worlds stay open for good, so past weeks' worlds can still be cleared later.

Every player of a server has it, with the **Campaign** button on the daily hub, below Heroes; its routes (`/servers/{code}/campaign`) take any player of the game. The mockup has it too (**Start on day 15** on the sign-up screen starts with week 1's world open). Speed mode has no campaign, as it has no weeks.

The first time a player opens it, an intro shows (replayable under **How to play**, like the others): *A world a week*, *Clear the stages* (with what the colors of a challenger's stars mean), *Pick your team* (the team rules, and borrowing a shared hero), *The boss* (the top-rated challenger, and its ability, e.g. Crowd) and *Pulls and medals* (the rewards below).

# Worlds

- **One world per week**: the world of a week holds the challengers ranked in it (see the week ranking in [premise](./premise.md)), but its **crowned** ones: the weekly hero and the 3 Arena winners of that week are heroes now (the 3 weekly heroes for the weeks whose finale crowned three).
- **Frozen**: a world is generated once and never changes after that: its challengers with their stars, their Arena ratings, its win rates, its stage order and its names. It's generated once the Arena of its challengers is decided, on the Monday a week after the week is over, and saved then: the challengers of week 1 are voted on in week 2, so week 1's world opens on the Monday of week 3 (day 15 in the mockup, with the mockup's sample win rates). Online, the daily settle generates it right after deciding the Arena, and saves it with its challengers' stars, themes and ratings and its win rates; the mockup generates its own.
- **Roles**: generating a world marks what it made of each of its challengers in the database, in their rarity (a challenger is saved as a **challenger** until then): a stage's boss is a **boss** (even where another stage fights it too), the other challengers it fights are **enemies**, and the ones it doesn't fight at all are **duds**. Its crowned challengers keep the rarity their crowning gave them. The game still shows the others as heroes, as before; the admin's drawing details and the drawings export show their role. The worlds generated before the roles were marked by the update that brought them in, with the bosses they had then. Nothing shows them yet: they're kept for a later step of a week's cycle.
- **Win rates**: a world uses the win rates from the **Arena of its own challengers** (see [Win Rates](./win-rates.md)), not this week's.
- **Names**: a world and each of its stages get a funny name, drawn from premade lists (one for worlds, one per theme for stages) when the world is generated. A world is **presented** by its week's first Arena winner: "Sam presents: The Realm of Unread Group Chats with Baron of The Lunch Table" (its player, the world's name, its title), with "Week 1" in small above it; a week without an Arena winner shows just the world's name. Admins are to edit the lists in **Game content**, like the prompts, later; for now they're the same premade lists online and in the mockup.
- A world shows its **win rates**, compactly, above its stages: every pair of players with extra stars ("Alex +1 ★ vs Sam"), or that there are none.
- The **Campaign** screen lists the worlds, newest first, each with a strip of its stages' sceneries, its stages cleared and its medals ("1 of 4 stages cleared · 2 of 12 medals"). Before the first world, it says "Week 1's world opens once its Arena is decided, on the Monday of week 3. A week without challengers left gets none." A week whose challengers were all crowned, or that had none (a launch week that ends before the first fights on day 4), isn't listed: its world has no stages.

# Stages

- **One stage per day of fights**: a world has a stage for each day its week had fights, one per theme; a challenger belongs to the stage of the theme it was drawn in. That's 7 stages, except in the first world: week 1 starts on launch day and its first fights are on day 4, so it only has the days from then to Sunday (4 stages for a server launched on a Monday, fewer for a later launch). The fights and stars below rise evenly over however many stages a world has.
- **At most 3 drawings of a player**: a stage never has more than **3** different drawings portraying the same player. When its theme's best ones would make more, it takes lower-ranked drawings instead, or one of the player's three again.
- **Effective stars**: how hard a challenger is to beat counts its win rates too: its own, boost and Arena stars, plus the win-rate stars its player's portraits get against each other player's, less the ones each other player's get against theirs, averaged over all players of the world's win rates and taken for each hero of a full team (4). A challenger whose player beats 3 of 4 players is 3 ★ harder; one beaten by 3 of 4, 3 ★ easier.
- **Order by difficulty**: the stages go from the easiest theme to the hardest: the average effective stars of its challengers; a theme without challengers counts as an average one; ties in weekday order.
- **3 to 7 fights**: the easiest stage has **3** fights, the hardest **7**, the ones between rising evenly (3, 4, 4, 5, 6, 6, 7).
- **Stars in all**: every stage has a target for all its fights' effective stars together, rising evenly from **10 ★** for the easiest stage to **50 ★** for the hardest (10, 17, 23, 30, 37, 43, 50). No stage has more than 50 ★, and no fight more than **15 ★** (four legends win it without win rates), counting stars before win rates. A challenger boosted past 15 ★ (with its Arena stars) counts as 15 ★ in the campaign, so it can still be a stage's boss: its Arena stars give way first, then its boost stars, and the fight shows it with 15 ★.
- **Who's fought**: a stage first fights its theme's highest-rated challengers in the Arena (one without enough matchups sits in the middle, like an average drawing), one fight each. For the fights it has too few challengers for (all of them without any), it **borrows** challengers of other themes: the ones in the world the least first, for as much variety as possible. Once every challenger is in a stage, the same ones come again, as separate fights, but never twice in a stage while another isn't in it.
- **More challengers in a fight**: while a stage's fights are short of its target, a fight takes another challenger, standing on its own standee beside the first, up to **3** in a fight: the weakest fight first, and the challengers fitting what's missing first (the same one can stand twice). A stage can be a couple of stars short of 50 ★ when no challenger fits what's missing.
- **The boss**: a stage's **boss** is its top-rated challenger in the Arena: its theme's best-rated one (one without enough matchups counting as an average drawing), or its first borrowed one when the theme has none. Its fight is always the last, whatever its stars; its other fights go from the fewest effective stars to the most (the fewest stars before win rates first on a tie). The stage's title is the boss's nameplate (its first challenger's) in the stage's name: "Kim, Ranger of the Dog Park in The Blanket Fort Citadel", with "Stage 1 · Royal Castle" in small above it.
- **Gallery**: the theme's other challengers are shown below the stage, "Also drawn in Royal Castle"; tapping one opens its details, as in the week ranking.
- **Unlocking**: the first stage is open, each other one opens once the one before it is cleared ("Clear stage 1 first").

# Boss abilities

Every stage's **boss** has an **ability**, drawn when the world is generated (and frozen with it) among the ones it can still be beaten under: four heroes win against it without win rates. It changes only the boss fight, and shows on the stage card ("3 fights · Boss: Mimic"), on the stage page and below the boss fight.

| Ability | What it does | A boss with it has at most |
|---|---|---|
| Giant slayer | Ignores your strongest hero (the first of the rarest): its stars and win rates don't count, and the boss's win rates against it neither. | 11 ★ |
| Mimic | Copies the stars of your weakest hero. | 11 ★ |
| Crowd | +1 ★ for each hero you send. | 11 ★ |
| Legend hunter | +2 ★ for each legend you send. | 11 ★ |
| Shield | Your heroes' win-rate stars don't count against it (its own still do). | 15 ★ |
| Rival | Its win-rate stars count double. | 15 ★ |

In the boss fight, a hero's "−N ★" in the roster and on the stage counts what the ability takes for it alone (Crowd, Legend hunter, Rival, Shield); what depends on the whole team (Giant slayer, Mimic) shows in the team's total. The fight reveal shows the boss's as "+N from its ability", and an ignored hero as "−N ignored by the boss".

# Fights

- **Up to 4 fighters**, as in the daily fight, from the whole collection: resting heroes can fight here, and campaign fights don't make them rest.
- **One portrait of each player per team**: a team can't have two heroes portraying the same player ("Sam is in your team").
- **None of the challengers' players**: a team can't have a hero portraying a player of the fight's challengers ("Sam is a challenger").
- **Each hero once per stage**: a hero that fought in the current attempt is greyed out ("Fought this stage").
- **Why not**: tapping a greyed-out hero says why in a short message at the bottom, like a sent hurry's, that goes away after a few seconds or with the next tap anywhere ("Sam is a challenger of this fight: your heroes can't portray the challengers' players.").
- **Win rates at hand**: the stage page shows the world's win rates below the boss's ability, to check them against the challengers ahead.
- **Stars shown**: the challengers of a fight stand side by side at the top, each with its nameplate below it: who it portrays, its title and its stars, on as many rows as they take, colored by where they come from: the 3 it was drawn with in purple, then its boost stars in yellow, then its Arena stars in red. Win-rate stars aren't among them: they show apart, as they depend on the heroes picked. The daily fights don't show a challenger's stars before the fight, so they keep no colors. The picked team shows whether it would win against them all: "Your 12 ★ against 11 ★: a win.". Win rates add stars as in the daily fight, with the world's frozen win rates, for every hero against every challenger of the fight: every hero shows its "+N ★" or "−N ★".
- **Crowd favourites**: a world's challengers rated in its Arena (see [The Arena](./premise.md#the-arena); one without enough matchups isn't) are ranked by their rating among themselves: the top **10%** of them get **+2★**, the next ones up to the top **30%** **+1★**, the rest none (with 12 rated challengers: the best +2★, the next 3 +1★). The counts are rounded to the nearest challenger, a half up, and ties in rating go by the week ranking. Arena stars are only ever added, never taken away. They're frozen with the world, shown in the fight as "+N from the Arena". The worlds generated before this rule keep the stars they had (+1★ for a challenger that beat an average drawing at least 70% of the time in its Arena, +2★ from 85%): the update that brought the rule in froze those into them, so every world keeps its own.
- **Clearing a stage**: win all its fights in a row. A lost fight (ties go to the challenger) ends the attempt: **Try again** starts the stage over with every hero back; **Start over** does the same during an attempt. A cleared stage can be played again, for the medals still missing.

# Supporting heroes

- **Your shared hero**: the **Campaign** screen has a card "Your shared hero", below the intro. A player shares one hero of their collection there, with its upgrades, or none; nobody shares one until they pick it. **Share** (or **Change**) opens the collection to pick from, with **Share none** once one is shared. It can change any time.
- **Borrowing**: before the first fight of an attempt, the stage page has a card "Supporting hero: none" with **Borrow**: it lists the other players' shared heroes ("Sam's hero", with who it portrays and its title). Only a hero you don't own a copy of can be borrowed ("You own Kim, Ranger of the Dog Park: borrow one you don't have."); anyone can borrow the same hero at the same time, and there's no limit for now. The card then shows "Supporting hero: Sam's", with **Change** and **No supporting hero**.
- **Locked in**: from the attempt's first fight on, the supporting hero can't change ("Locked in for this attempt."), even if its owner shares another hero or upgrades it meanwhile: it stays as it was when picked. **Try again**, **Start over** and a clear end it; the next attempt starts without one.
- **Fighting**: the supporting hero comes first in the roster, as "Sam's hero", with its owner's upgrades and element. It fights as one of yours: one of the 4 fighters, once per stage, with the same team rules, and it counts for every medal like any hero.
- **Thanks**: a player's **first clear** of a stage with a supporting hero picked for the attempt (whether it fought or not) gives its owner **1 ⭐**, as a gift to accept on the notification board ("Alex cleared world 1/stage 3 with your Kim!"). It's given once per player and stage, even if their progress is reset; a stage cleared before without a supporting hero gives nothing later.
- **Mockup**: the friends each share a different hero, the rarest of the pool first, none portraying its owner. Nobody borrows yours there.

# Rewards

- **A stage clear**: **1 pull**, the first time.
- **3 medals per stage**, each earned once, with any clear of the stage:

| Medal | Goal | Reward |
|---|---|---|
| Photo Finish (bronze) | Win **every** fight of the stage by exactly 1 ★ | 1 ⭐ |
| A twist (silver), one per stage, picked when the world is generated among the ones its fights allow (a legend brings 4 ★ at most, plus a win-rate star if its player isn't one of the challengers': e.g. Humble Beginnings only with a fight four basics can beat), counting the boss ability in the boss fight (e.g. no No Legends against an 8 ★ Crowd boss, which four heroes only tie, and no Win-Rate Wizard from a Shield boss's fight) | *Lone Wolf*: beat a challenger with a single hero. *Rainbow*: clear the stage with heroes of all four rarities (always possible, so also the twist of a stage no other one fits). *Humble Beginnings*: win a fight with basics only. *Win-Rate Wizard*: get 2 ★ or more from win rates in one fight. *No Legends*: clear the stage without a ★★★★ legend. | 2 ⭐ |
| Thrifty (gold) | Clear the stage with at most **N heroes** in total: as few as legends alone could win each fight with (4 ★ more for a Giant slayer, Mimic or Crowd boss), and one to spare | 3 ⭐ |

- **All three medals of a stage**: a single **card pack** of 3 of the world's cards (one per stage, not one per medal: one or two medals give none), waiting at the [Trading Post](./trading-post.md) until opened (see there), straight away: the newest world's cards come in no other pack until they reach the Trading Post a week later. Stages whose three medals were earned before it came give theirs too.
- A stage shows its three medals, in the stage list and on the stage: an earned one filled in its color (bronze, silver, gold), one still to win as a dim outline; the stage list shows its card pack after them the same way, a gift lit in gold once won. The stage's medal list also marks an earned medal with a small check mark, and ends with **"Card pack: all three medals"** ("One pack of this world's cards at the Trading Post, only once you've earned all three medals: none for one or two"), with "Won" and a check mark once it is, else how many medals so far ("2 of 3 medals"). A world's card in the campaign counts its stages cleared, medals and card packs won ("3 of 7 stages cleared · 12 of 21 medals · 2 of 7 card packs").
- A clear shows "Stage cleared!" with the pull and the new medals, given out with it: the pulls and stars at the top of the screen go up right away. The clear that earns a stage's last medal also shows "+1 card pack: you've earned all three medals" ("The stage's only pack, of this world's cards, waiting at the Trading Post").
- Each reward is given once per player: a stage whose progress was deleted (e.g. by an admin resetting a world) and cleared again shows its pull and medals again, but gives nothing twice; its card pack, once opened, doesn't come again either.
- A world gives up to 7 pulls, 42 ⭐ and 7 card packs (one per stage): the numbers are to be balanced.
