---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: trading-post
category: concept
---
*Cards, their daily pack and medal packs, the album, trading cards with other players and raising an army are built, for every player.* The mockup's **Start on day 22**, on the sign-up screen, starts with it open (its friends draw too few challengers for a world to leave any unfought, so each of its stages gets a dud of its own, drawn that day and never fought), and in the mockup each call to arms has a **Mockup: hand me an army** button: it hands you cards of the hero's week that answer the call, and picks them, to try sending an army without collecting one first.

The Trading Post is the fourth and last phase of a week's drawings. A week's challengers go through four weeks:

| Week | Phase | What happens to week X's drawings |
|---|---|---|
| X | Daily loop | Drawn, boosted and fought; the finale crowns the weekly hero |
| X + 1 | Arena | Rated against each other; the top 3 become a legend, a hero and an adventurer, and their win rates are set |
| X + 2 | Campaign | Become a world of stages, frozen as it was generated; each challenger gets its role (boss, enemy or dud, see [Campaign](./campaign.md)) |
| X + 3 | Trading Post | Their cards, collected along the way, make up armies for that week's heroes |

So far a week's challengers are only ever fought. The Trading Post makes them something to keep: every challenger is a **card** you can collect, and cards are what you assemble into an army to win over the heroes you missed in the summons.

## Cards

Every challenger of a campaign world is a card, crowned ones left out (they're heroes already): the bosses of its stages, the enemies they fight and the **duds** no stage uses. A card keeps its challenger's role there, its **type**, which is its **rarity** (until version 0.98.0 it came from its stars: common, silver or gold), and its challenger's **stars** in the world, frozen with it: the stars it was drawn with, its boost stars and its Arena stars together (at most 15, as in the campaign; a dud gets Arena stars by its rank among the world's challengers too). Its stars show in a **star marker**, coloured by their band like a set symbol:

| Rarity | Frame | Pattern |
|---|---|---|
| Dud | grey | halftone specks |
| Enemy | steel blue, with a foil sheen | rows of chevrons |
| Boss (rarest) | crimson, with a strong foil sheen | dragon scales |

| Star marker | Stars |
|---|---|
| Black | up to 5 ★ |
| Silver | 6 to 9 ★ |
| Gold | 10 to 14 ★ |
| Orange silver | 15 ★ and up |

A card looks like a **collectible card** (a mockup on [issue #544](https://github.com/davidzenisu/game-drawing-duel/issues/544)), in a frame by its rarity, its type's pattern printed faintly over it: grey for a dud, steel blue for an enemy, crimson for a boss; a crowned hero's or setup drawing's goes by its rarity: grey for basic, green for adventurer, purple for hero, yellow for legend, all printed with the same sparkles in their frame's colours. Its text is printed in a serif. It prints, from the top:

- its **name** and title, with a rarity gem (hollow for a hero or setup drawing, which doesn't trade);
- its **drawing**, on its white cardboard;
- its **type** and **theme** ("Boss — Hot Sandy Beaches"; a hero's or setup drawing's rarity, "Legend — Misty Jungle", "Basic — Setup drawing"), and "Tradeable" or "Not tradeable";
- its **stars**, colored as in its campaign fights (the ones every challenger is drawn with, its boost stars, its Arena stars; a hero's or setup drawing's are its rarity's, plain), with their total in a stat box: a card's is its star marker, in its band's colour;
- along the bottom, its album **number** (`#1-12`), its artist by a brush icon and its week (season 0's "Season 0").

In grids (today's pack, the album, trades, raising an army) a card shows **reduced**: its frame, name, drawing, its artist by a brush icon, number and total stars in its star marker, with how many of it you have ("×1", "×2"; none on cards that aren't yours, nor on the ones a pack just gave).

## Getting cards

A week's challengers become cards the day its campaign world opens, the Monday of week X + 2, and **reach the Trading Post** a week later: week X's on the Monday of week X + 3 (day 22 for the first week of a server launched on a Monday), with its heroes' calls to arms. In between, only medal packs hold them (see below), and they're in the album and trades already. Nothing comes before the Trading Post opens on day 22, though. Every week counts, the ones before the Trading Post came too. A week can leave no cards: nobody drew, all its challengers were crowned, or a launch week ended before the first fights on day 4 (a server launched from Friday to Sunday). It brings no packs or calls to arms: daily packs start once the first week with cards reaches the Trading Post, and keep holding the newest week's that has any.

- **A pack a day**: once it's open, every day brings every player a free **pack** of **3 cards** (5 until version 0.87.0; packs opened before keep theirs): each a challenger of the newest week that reached the Trading Post (see below), any card any number of times. A pack **waits 5 days** to be opened, the day it comes included: the packs of the last 5 days you haven't opened are there for you, so you can skip up to four days and lose none, and a pack older than that is gone. A player who joins the server later finds the last 5 days' packs waiting too (never from before it opened). **Open pack** opens the oldest waiting one first, as it was its own day: its cards are dated that day, drawn from the newest week that had reached the Trading Post by then. A pack stays opened once its cards are used up in an army or traded away.
- **The newest week, the more stars the less often**: a pack holds only the cards of the newest week that reached the Trading Post by its day (a waiting pack keeps its own day's week). Each card is drawn with a weight of 1 / its stars in its world, so a card with twice the stars comes half as often: in a world of 3, 4, 5, 6, 8, 10 and 12 ★ challengers, 26%, 20%, 16%, 13%, 10%, 8% and 7%. Older weeks' cards come from trades. Until version 0.91.0, each card was the newest week's with 50% chance, else an older week's, all equally likely; packs opened before keep their cards.
- **A medal pack**: earning all three medals of a campaign stage (see [Campaign](./campaign.md)) gives a single pack of **3 cards** (one per stage, not one per medal: one or two medals give none) of that stage's world, drawn the same way (1 / its stars), whatever newer weeks reached the Trading Post since, and whether or not its own week has: the newest world's medal packs are the way to its cards before the daily packs hold them. It comes as soon as the three medals are earned (from day 22, once the Trading Post is open), and **waits until opened**, outside the 5 days: it never goes away and doesn't count against them. A stage gives its pack once: it's worked out from your medals, so stages whose medals were earned before medal packs came give theirs too, and one opened doesn't come again even if the stage's progress is reset. **Open pack** opens the waiting daily packs first, then the medal packs, the oldest world first; a medal pack's cards are dated the day it's opened.
- Campaign fights don't drop cards for now.

## The app

Except in speed mode, the hub has a **Trading Post** button below Campaign, greyed out until the first week's cards come ("The Trading Post opens on Monday, 28 December, a week after the first campaign world, with its week's cards."), and with a badge counting the packs waiting to be opened. The first time, an intro shows (see [Intros](#intros)).

The Trading Post shows **today's pack**, or **"3 packs waiting"** with more than one (or **"A medal pack"** when that's the only one), the waiting packs side by side as small booster packs, oldest first and medal packs last, each in the colour of its own day's week (a medal pack its world's) and a daily pack with the time it has left in a bubble on its top right, like a resting character's days: a clock and "4d", or "7h" in its last day (medal packs none), with the week whose cards today's pack holds ("Week 3's cards · more stars, less often"), what they hold (the daily packs' 3 cards and 5 days, then "A medal pack for earning all three medals of a campaign stage, one pack per stage: 3 of its world's cards, waiting until opened.", or with more "2 medal packs, one per campaign stage you earned all three medals of: 3 of its world's cards each, waiting until opened."), and **Open pack** while one is waiting (once none is, "Opened. Come back tomorrow for the next one."; while no week with cards has reached it, **"No packs yet"** and "No cards have reached the Trading Post yet: the first ones come on Monday, 28 December."). Opening it rips the pack open full screen, much like a summon's 10-pull (see [Gacha Rates](./gacha-rates.md)), and its 3 cards then show below it. **Your cards** (with how many you have) opens the album (see below).

**Ripping a pack open.** The pack is a foil **booster pack**, crimped shut at both ends, printed "Drawing Duel" and "Trading cards · 3 cards", with the number of the week whose cards it holds big in a circle on its front; its foil takes that week's colour (crimson, blue, green, violet, orange, teal, magenta, indigo, then round again). It drops in from above and lands with a thud, then sways gently while the player **rips it open**: a swipe along the perforated seam under its top crimp, left to right, a finger sliding along it to show what to do until the rip starts. The strip peels up from the tear as it runs, the phone buzzes, the pack trembles and light shines out of the tear: white at first, turning to the best card's frame colour only towards its end (grey for a dud, blue for an enemy, red for a boss). The last tenth rips itself, and →, Enter or Space rips it too, like a full swipe; tapping doesn't, the Skip button skips everything. The strip flies off and the pack shakes, harder and longer the rarer its best card (by type), the camera pushing in, then opens with one heavy buzz: its cards slide up out of it one after another, the pack sinks away and they fan out face down, every back lighting up in its frame's colour. Then each card flips into its collectible card and bursts in that colour (bosses out of a white flash, enemies and bosses with sparkles), shorter than a summon's reveal since a pack comes every day; revealed, it tilts in the light like on the full card screen. A card you didn't have before (none of your cards is of its challenger, nor an earlier card of the pack) says **New card!** below it, in its frame's colour. It ends on **Your pack**, the 3 cards reduced, the new ones tagged **NEW** in red, each opening again on a tap, and **Done**. A tap hurries the pack open and the cards out, skips a card's flip, then moves on; Skip in a card's reveal skips the rest. With sound effects on it sounds like a summon: duds like a ★, enemies like a ★★★ and bosses like a ★★★★ (the pack's shaking and opening for its best card). With animations turned off on the device, the pack shows straight away.

## The album

Under **Heroes**, **Cards** (for the same accounts, greyed out until the Trading Post opens) is the **album**: every card there is, not only yours. It holds every challenger of every week whose campaign world opened (once the Trading Post is open, so the campaign's newest week too, a week before it reaches the Trading Post), that week's crowned heroes (the weekly hero and the Arena's winners) and the setup drawings, each with a **number** of its own by season: `#season-number`, like `#1-12`. A **season** is six weeks, season 1 with the launch week on top (weeks 0 to 6, see [Premise](./premise.md)); season 0 holds the setup drawings. Only cards that exist get a number, with no gaps, and a season's numbers never shift: a new week's cards come after them.

- **Season 0**: the setup drawings, by artist (in the roster's order), then rarity from basic to legend.
- **Every other season**: week by week and day by day, by the day each challenger was fought (two days after it was drawn, so it has that day's theme), and each day lowest-ranked first: the challengers without an Arena rating, then the rated ones from the lowest rating up, then the Arena's winners from 3rd to 1st, then the weekly hero last.

The album shows them by day, the newest first, with a button to show the oldest first; each day's header says its season, week, day and theme ("Season 1 · Week 1 · Day 9 · Hot Sandy Beaches"), season 0's "Season 0 · Setup drawings", with how many of its cards you have ("3/12"). At the top, how many you collected of all and per season ("Collected 14 of 52 · Season 0: 8 of 20 · Season 1: 6 of 32"), on as many lines as it needs. Every entry shows its number, printed on the card:

- a card you have shows as a reduced card, with how many of it you have ("×1", "×2");
- a crowned hero or setup drawing you own a copy of shows as one too, in its rarity's frame: it's in the album, but not a card, so it doesn't trade or go in an army;
- the others are **blanks**: only their number and name (title and who it portrays), who drew it ("by Kim"), no drawing, its type in its frame's colour ("Dud", "Enemy" or "Boss"; a hero's or setup drawing's rarity, "Legend"), and a card's stars ("★ 6"), to know what it's worth, in a trade too. A blank card also shows how many other players could give one right now (a people icon with "2"), counted as in a call's **Find cards** (see [Raising an army](#raising-an-army)). Tapping a blank card (with a small trade icon) opens **Give a card for it** with it as the card you want (see [Trading cards](#trading-cards)); once the trade is up, you're back in the album, with **See trades** leading to it. Heroes and setup drawings don't trade, so theirs can't be tapped.

**Jump to** (the button beside the sort) opens a sheet to get anywhere quickly: the seasons as a row of buttons, the chosen season's weeks as chips, and the chosen week's days, each with its number and theme ("Day 16 · Misty Jungle"). A day, or **Go to week 3** (the week's first day in the album's order), scrolls the album to it; nothing is filtered out. Season 0 has a single **Setup drawings**. Along the right edge, a thumb drags through the whole album like a photo timeline, with a bubble saying where you are ("Season 1 · Week 2 · Day 16 · Misty Jungle").

**Filter** (the button before **Jump to**) opens a sheet to narrow the album down by player: **Drawing of** (who a card portrays) and **Drawn by** (who drew it), each **Anyone** or one of the server's players; with both set, a card has to match both. The album follows at once, blanks included, and when picking the card you want for a trade too. The filters that are on show as chips above the album ("Drawing of Kim", "Drawn by Sam"), each removed with a tap. Days without a match are left out, from **Jump to** and the timeline too, and the counts at the top and of each day cover the matching cards only. If nothing matches, the album says so, with **Clear filter**. Sleeving still goes by all of a day's cards. The filter starts empty each time the album opens.

**Search** (the first button, a magnifying glass) opens a field in place of the album's title to find cards by their title. The album narrows down while you type to the cards whose title contains the text, upper or lower case alike, blanks included, and when picking the card you want for a trade too. The filter stays on, its chips in sight, so only cards that match it are found, and the counts cover the cards found only. If nothing is found, the album says so, with **Clear filter** if one is on. Tapping a card does what it does in the album: one you have opens its details, a blank one a trade for it. The details step through all the cards you have that match the filter, not only the ones found, and coming back from them ends the search, with the album at the card you last looked at. The back button closes the search too.

**Tapping** one you have opens its **details**: the card in full; tapping it shows it alone, as large as it fits, where it **tilts** as you point at it: hovering it with a mouse or dragging a finger across it turns it a little in 3D, the side you point at giving way, while it catches a light, and a foil sheen sweeps across every card but a dud, strongest on a boss and a legend; it eases back flat when you let go. (It doesn't tilt in the details, where dragging scrolls and swipes.) Below it, its number and what it is ("#1-12 · Boss card", "Arena winner, 1st (Legend)", "Weekly hero (Hero)"), and:

- who drew it, the day it was drawn and fought, its season and week, its theme and who wrote its prompt;
- its **Rarity** as a trading card: its type, Dud, Enemy or Boss, or **Unavailable** for a hero or setup drawing, which doesn't trade;
- a card's **Stars** in its world, with its star marker's colour ("12 ★ · Gold"); a hero's or setup drawing's **Type** in their place: its rarity (Basic, Adventurer, Hero or Legend);
- its place in its week's **Arena**, always out of how many ("Place 5 of 14", "Arena winner (Legend) · 1 of 14", "Not ranked · 12 of 14 (3 of 5 matchups)", or "Not in the Arena: a weekly hero"), and its place by **your votes**, out of how many ("4 of 12", "Not voted on", or "Your drawing");
- how many you have.

A setup drawing shows only who drew it, its Rarity and its Type. The arrows at the top, swiping and the ← → keys step to the one before or after, through the ones you have, in the album's order ("3 / 14"); with a filter on, only through the ones that match it, and never only through the ones a search found.

## Sleeving a day

Once you have **every card of an album day** (all the challengers fought that day, duds included) and **own every hero crowned from it** (its weekly hero or Arena winners, if it has any), you can **sleeve** that day, once, for **3 stars** (a day, not a card). Sleeving puts a copy of each of its cards in a sleeve for good: there's no taking them out. A sleeved card still counts as yours in the album, but it **doesn't trade or go in an army**; only its duplicates do. Heroes don't trade anyway, so they're only checked; they show in a sleeve too. The server picks, for each card, your oldest copy not up in a trade of yours; if your only copy of one is up in a trade, sleeving **withdraws that trade**. Older complete days can be sleeved too.

In the album, a complete day has **Sleeve +3 ★** on a row of its own below its header, so the header stays readable. It asks first ("Sleeve day 13?"): you have all its cards (and its crowned heroes), a copy of each card stays yours for good, for 3 stars, sleeved cards no longer trade or go in an army and can't be taken out of their sleeve, and, when it does, that the trade holding your only copy of one is withdrawn ("Your only copy of one of them is up in a trade: that trade is withdrawn."). Then "Day 13 sleeved: +3 ★." (with "A trade was withdrawn." when one was). A sleeved day shows **Sleeved** there, in the sleeve's dark seal colour, and its cards and crowned heroes show **in their sleeve**: a silver edge with a light inner line around the card, a faint sheen and glow, and a small seal in the top corner (the left one where a tile shows how many you have). In the mockup, a day that isn't complete has **Mockup: complete** in that row, which hands you its missing cards and heroes to try it.

## Raising an army

From week X + 3 on, week X's crowned heroes (the weekly hero and the Arena's top 3) are raising an army, and each joins whoever assembles it for them. Every hero has a **call to arms**: the army it asks for, drawn when its week reaches the Trading Post and frozen then, the same for every player, so friends can compare how they solved it. It stays open for good (there's no deadline). The weeks before the Trading Post came get theirs too. A call is only for the players who **don't have its hero yet**: the server refuses an army for a hero you have ("You already have this hero").

An army is a handful of cards that together meet every one of the call's rules:

- **Size**: a hero asks for more the rarer it is: **5 cards** for a 2 star, **6** for a 3 star, **7** for a 4 star. Fewer while the hero's week has fewer themes than that: a server's first week has fights from day 4 on only, so its calls ask for 4 at most.
- **The hero's week**: every card in the army comes from the hero's own week, the week that crowned it.
- **One per theme**: every card in the army comes from a different theme (a 7-card army takes one of each).
- **Stars**: the cards' stars (their challengers' stars in their worlds, as on the cards) add up to at least the call's **target**. It follows the hero's week: its size times the average stars of that week's cards, times **1.0** for a 2 star, **1.1** for a 3 star and **1.2** for a 4 star, rounded half up. In an early week (3 boost stars a day, about 6 ★ a card) that's about 30, 40 and 50; with 6 boost stars a day (about 9 ★ a card) about 45, 59 and 76. So it keeps up with the boost balance, the server's size and players who don't boost.
- **A boss to lead it**: at least one boss card.
- **Wanted**: 2 named cards from the hero's own week, enemies or duds of two different themes, never the hero's own drawing ("Wanted: Sam's Pirate Toad"). They are the hero's comrades from its week, and each takes its theme's place in the army.
- **Orders**: **1** for a 2 star, **2** for a 3 star, **3** for a 4 star, drawn from six, about the characters in the army:
  - **Many faces**: the cards portray at least **3 / 4 / 5** different players (for a 2 / 3 / 4 star; the hero's player counts too, so a 5-player server can meet it);
  - **Many hands**: they were drawn by at least **3 / 4 / 5** different artists;
  - **A rival**: a card portrays a player whose portraits clearly beat the hero's player's in its week's Arena (the win rates that Arena gave, see [Win Rates](./win-rates.md));
  - **Settle the score**: a card portrays a player the hero's player's portraits clearly beat there;
  - **Kin**: a card portrays the hero's player;
  - **The artist's hand**: a card was drawn by the hero's artist.

  A rival and Settle the score only come when the week has such a win rate (small or quiet servers often have none).

The other cards can be any of that week's you own. The wanted cards bring few stars and fix two of the themes, so the rest has to make up for them with strong ones in the themes that are left, while meeting the orders: a light puzzle. With 7 cards for a 4 star, every theme is used, so there's no room for a weak one.

**Every call can be answered.** Before a call is frozen, the server looks through the hero's week's cards for an army that meets it. If none does, it draws the wanted cards and orders again, then tries fewer orders, then fewer wanted cards, and if not even the strongest army reaches the target (a small week of evenly boosted challengers), the target becomes the most stars one can reach. Whether you own those cards is up to your packs. (The calls drawn before armies took only the hero's week's cards, when any week's would do, were drawn again then, unless someone had answered them.)

At the Trading Post, below your cards, **Calls to arms** lists the calls you can answer, the newest week's first, below when the next week's calls start ("The calls to arms for week 1 start on Monday, 28 December.", always shown): the hero's drawing, who it portrays and its title, its stars and week, and what it asks for ("6 cards, 40 ★"). A call you answered is gone. Then come, greyed out, the calls of heroes you have another way (pulled in a summons, say), "You have this hero" in place of what they ask: they open to the hero and the rules, with "You have this hero already: its call to arms is for players who don't." in place of your army. A hero you get while working on its call just turns greyed out: no card is used before the army is sent. With none, "No calls to answer". Tapping one opens it, after the **Calls to arms** intro the first time (see [Intros](#intros)):

- the hero's card, with its stars, the week that crowned it, and how many cards its army takes;
- **Your army**: a slot for each card it asks for, the wanted ones first, then the others, the first empty one marked with a crown ("Boss") while no boss leads the army. The wanted cards you have are in it from the start and stay in; one you miss shows as a silhouette with its name and theme, outlined in red ("You don't have this card"). **Tapping a slot** opens a sheet with your cards of the hero's week that fit it, each character once with its copies and its theme, the strongest first, and tapping one puts it in the army. Under each, a tick for every order it helps with: the order's name when the card meets it ("A rival", "Kin"), or "New face" or "New artist" when it adds one the army doesn't have yet:
  - an empty slot offers your cards of the themes not taken yet (the wanted cards take theirs, missing or not), the **Boss** one your bosses only, those of a theme another card took too ("Replaces Pirate Toad": it takes that card's place, whose slot is free again), or says you have none ("No cards of week 3 yet: they come in the Trading Post's packs.");
  - a filled slot offers the cards to swap it for, of its theme or one not taken yet, and **Remove**; with no slot left but the missing wanted cards', the cards that aren't bosses are greyed out for the army's only boss ("It's the army's only boss, so only another boss can take its place.");
  - a wanted slot offers the trade for its card if you miss it (see below);
- a star bar filling up to the target ("34 / 40 ★");
- every rule, each ticked once the army meets it: the cards of the hero's week, one per theme, the stars, the boss, the wanted cards, and each order with what it asks for: who counts, then why ("A portrait of Sam or Mia. They beat Alex in week 3's Arena.", "Another portrait of Sam"). Below it, how far the army got: "3 of 4 players" or "3 of 4 artists", or the card that meets it ("Met by Sam's Pirate Toad");
- **Find cards** on every order not met yet: a sheet with the cards of the hero's week that help meet it (for Many faces and Many hands, those that add a player or an artist), those of a free theme first, then the most stars, each with its theme and the card of the army it would replace. The wanted cards' themes are left out, but a wanted card you miss is there if it helps:
  - **You have**: tapping one puts it in the army; it's greyed out with no slot left ("No slot left") or only the boss's ("Would take the boss's slot");
  - **You could trade for**: the ones you don't have, as the album's blanks, with how many other players could give one right now ("2 players have it", never who; copies used up in an army or up in a trade don't count), or "Nobody has it to trade". Tapping one opens a new trade for it. One that another player's open trade gives says so ("Kim gives it for Pirate Toad"), and leads to **Trades** when you can accept it ("for your Pirate Toad"). With no trades left today, none can be tapped. They're loaded ahead when the call opens, so the sheet opens at once; until they're there it shows a spinner in their place (**Try again** if they can't be loaded), and how many players have one can be a minute or so old;
- **Send the army**, only once every rule is met. Sleeved cards stay out of it everywhere (the server refuses them: "Sleeved cards stay in their sleeve: send a duplicate"): a wanted card you only have sleeved counts as missing ("Your only copy of this card is sleeved"), and you can trade for another. A copy that isn't up in one of your trades goes first; when a card's only copy is, a note above it says so ("Pirate Toad is up for trade: sending the army cancels that trade.").

For each wanted card you don't have, **Missing Pirate Toad? Put up a trade for it** below the rules opens a new trade for that card (see below), where your cards the call wants are tagged "Wanted"; your cards load again when you come back.

**Send the army** asks first ("Send the army?", its cards are used up and the hero joins you, once per call), then the army fights the hero, and the call leaves the list:

- **The fight** plays like a daily fight, on the boss's theme's scenery, and the army always wins: the hero stands alone at the top, the army below it in up to three rows (the boss, then the wanted cards, then the others; a row with none is left out, and the cards shrink to fit). It shows only everyone's life, no stars, and ends with the hero's K.O., without an outcome or a stat report. **Skip** jumps to the end; with animations off it goes straight to the hero. It isn't kept: there's no replay of it.
- **The hero** then comes out of a box like a single summon's, labelled **CALL TO ARMS** and taped in a war banner's blue, always as a new hero. Closing it leads back to the Trading Post.

The hero comes as a new hero for the roster, like a summoned one (never a duplicate: its call is only for players who don't have it). Raising an army is not a pull, though: it doesn't count towards the summons' pity (see [Gacha Rates](./gacha-rates.md)), and the summons don't change what an army costs. Each player answers a call **once**.

## Trading cards

Players trade cards with each other, for the cards they miss in a call to arms, **one card for one**. A player picks a card they want in the album (or from a call to arms, for a wanted card or an order, see [Raising an army](#raising-an-army)), then one of their own to give for it, and **puts up the trade**: it joins the server's **open trades**, which every player of the server sees. Any other player who has a copy of the wanted card can **accept** it: the two cards change hands at once, the accepter giving their newest unused copy and earning **1 star** for it (once per trade; the player who put it up gets none). Any card you have and haven't used up in an army trades, your last copy of a challenger too, but not a sleeved one (see [Sleeving a day](#sleeving-a-day)); the wanted card is any card of the Trading Post's open worlds, but not the one you give. A trade stays open **24 hours**, then **expires**; its sender can **withdraw** it before that, or **renew** it: the same trade stays open a fresh 24 hours from then. An expired trade can be renewed too, while it's listed under **Lately** and its card is still free to trade. A trade can be renewed any number of times. A card is up in one of your open trades at a time, and a copy up in one of your trades isn't the one you give when accepting another; once it goes into an army, the trade holding it is **cancelled**.

Each player takes part in up to **3 trades a day**, so packs keep their pull: a trade counts the day it's put up, for its sender (accepted or not, withdrawn too), again each time it's renewed, and the day it's accepted, for the player accepting it. A traded card keeps its pack: it counts as opened for whoever opened it, never for whoever got it.

In the app, the Trading Post has **Trades** below your cards, with a badge and "2 trades you can accept" while open trades want a card you have; the notification board shows them too ("A trade you can accept", leading to them) and counts them in its badge. When someone accepts a trade you put up, the notification board tells you too: "Kim accepted your trade", with "You gave Pirate Toad and got Moon Cat.", each counted in its badge until you've seen it, by pressing **OK** or by opening **Trades** (tapping it leads there). It waits until then, also after the trade has left **Lately**; a trade that expired tells nothing. Like the rest of the board, it comes with the app and the day, not live. **Trades** shows how many trades are left today ("2 of 3 trades left today") and "One card for one. A trade stays open 24 hours.", then the trades as tiles in a grid that fills the screen's width, each with its player, when it expires ("Expires in 23 h"), the card it **Gives** and the one it **Wants** side by side (a blank with its stars when you don't have it, so you can offer one of about the same), with how many you have of the wanted card, and of the one you give in your own open trades:

- **You can accept**: other players' trades wanting a card you have, with **Accept +1 ★** (its star is celebrated right there, flying into the pulls chip at the top);
- **Your trades**: your open ones, with **Withdraw** and **Renew** (greyed out with no trades left today);
- **Open trades**: other players' trades wanting a card you don't have ("You don't have this card");
- **Lately**: the trades you took part in over the last 3 days, with how they ended (accepted, withdrawn, expired, or "Cancelled: its card went into an army"), your expired ones with **Renew**. A renewed trade moves back to **Your trades**, leaving nothing here.

**New trade** (greyed out with no trades left today) opens the album, titled **Pick the card you want**, where only cards can be tapped, each with how many other players could give one right now, the ones you have too (nobody having one doesn't stop you: someone may pull it in the next 24 hours); tapping one opens **Give a card for it**: **You give** and **You want** side by side (beside your cards on wide screens), with "2 players have it" or "Nobody has it to trade" below the one you want (or, when the only one is up in another player's trade, "Kim gives it for Pirate Toad"), your cards below in a grid, each character once with how many of it you have, so you know whether you give your only one (greyed out when every copy is up in another trade of yours, "Up for trade", else "1 up for trade", or when your only copy left is sleeved, "Sleeved"), tapped to pick, and **Put up trade**. It then shows your trades again.

Opening **Trades** the first time, from the Trading Post or the notification board, or tapping a blank card in the album, shows the **Trading cards** intro first (see [Intros](#intros)). In the mockup, your friends open their packs every day like you and two of them put up a trade a day, often for a card you have; they accept your open trades once you look at your trades again, or overnight (**Next day**, with a notification), when one of them has the card you want, and a day stands for the 24 hours, so open trades of an earlier day expire.

## Intros

Three intros explain the Trading Post, each shown once, the first time it's needed, and replayable under **How to play** (where they're hidden in speed mode, which has no Trading Post):

- **The Trading Post**, the first time it's opened: *Every challenger a card*, *A pack a day* (with its rate up), *Duds, enemies and bosses* (the frames by type and the star marker's colours), and *Raise an army, trade cards*, pointing to the other two.
- **Trading cards**, the first time **Trades** is opened or a blank card is tapped in the album: *One card for one* (picking the card wanted, from **New trade** or a call's wanted card, and one of yours for it), *Accept a trade* (everyone sees the open trades, accepting earns a star, the bell tells you when one wants a card you have, and when yours was accepted) and *Open for 24 hours* (expiring, withdrawing, renewing, 3 trades a day, a card going into an army cancelling its trade).
- **Calls to arms**, the first time a call is opened: *Heroes raising an army* (whose calls they are, and that they're for players without the hero), *The army* (its size, the hero's week, one card per theme, the target, a boss, tapping a slot to fill it), *Wanted cards and orders* (the ones you have being in from the start, trading for a missing wanted card, the orders, the rules ticking) and *Send the army* (the cards used up, the fight, the hero joining you once, with no deadline).

Players who saw the Trading Post's intro before the other two came still get them, the first time they open Trades or a call.

## Open ideas

- How often packs come, and how many cards are in one.
- The star targets' factors, the orders' counts and the star marker's bands, to be tuned once players have cards.
- Filling an army for you from your cards.
- Shiny cards for crowd favourites, and campaign fights dropping cards.
- Royalties: a star to the player who drew a card whenever it marches in an army.
