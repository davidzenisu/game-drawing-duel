---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: trading-post
category: concept
---
*Cards and their daily pack are built, for now only for accounts that manage servers (`manage:servers`), while they're tried out: the server answers no one else, and the app shows it to no one else. Raising an army is a concept, not built yet.*

The Trading Post is the fourth and last phase of a week's drawings. A week's challengers go through four weeks:

| Week | Phase | What happens to week X's drawings |
|---|---|---|
| X | Daily loop | Drawn, boosted and fought; the finale crowns the weekly hero |
| X + 1 | Arena | Rated against each other; the top 3 become a legend, a hero and an adventurer, and their win rates are set |
| X + 2 | Campaign | Become a world of stages, frozen as it was generated; each challenger gets its role (boss, enemy or dud, see [Campaign](./campaign.md)) |
| X + 3 | Trading Post | Their cards, collected along the way, make up armies for that week's heroes |

So far a week's challengers are only ever fought. The Trading Post makes them something to keep: every challenger is a **card** you can collect, and cards are what you assemble into an army to win over the heroes you missed in the summons.

## Cards

Every challenger of a campaign world is a card, crowned ones left out (they're heroes already): the bosses of its stages, the enemies they fight and the **duds** no stage uses. A card keeps its challenger's role there, and its **rarity** comes from its challenger's stars in the world, frozen with it: the stars it was drawn with, its boost stars and its Arena stars together (at most 15, as in the campaign; a dud gets Arena stars by its rank among the world's challengers too):

| Rarity | Stars | Frame |
|---|---|---|
| Common | up to 5 ★ | grey |
| Silver | 6 to 9 ★ | silver |
| Gold | 10 ★ and up | gold, glowing |

A card shows its challenger's drawing over its nameplate, in a frame of its rarity's color, with its rarity, role and stars ("Gold · Boss · 11 ★"), and its week and artist.

## Getting cards

A week's cards reach the Trading Post a week after its campaign world opens: week X's on the Monday of week X + 3 (day 22 for the first week of a server launched on a Monday). Every week counts, the ones before the Trading Post came too.

- **A pack a day**: once it's open, every player gets a free **pack** of **5 cards** a day for coming by: each a challenger drawn at random from every week that reached the Trading Post, any card any number of times. A day's pack is that day's only: a day you miss, its pack is gone.
- Campaign fights don't drop cards for now.

## The app

For now only accounts that manage servers see it. Except in speed mode, the hub has a **Trading Post** button below Campaign, greyed out until the first week's cards come ("The Trading Post opens on day 22, a week after the first campaign world, with its week's cards."), and with a badge while today's pack is there to open. The first time, an intro shows (replayable under **How to play**): *Every challenger a card*, *A pack a day*, *Common, silver and gold*.

The Trading Post shows **today's pack**, with **Open pack** until it's opened (then "Opened. Come back tomorrow for the next one."). Opening it shows its 5 cards turning up one after another, below it. **Your cards** (with how many you have) opens your cards.

Your cards are also under **Heroes**, **Cards** (for the same accounts, greyed out until the Trading Post opens): by week, the newest first, each challenger once with how many of it you have ("×2"), the rarest and most stars first.

## Raising an army

From week X + 3 on, week X's crowned heroes (the weekly hero and the Arena's top 3) are raising an army, and each joins whoever assembles it for them. Every hero has a **call to arms**: the army it asks for, drawn when its week reaches the Trading Post and frozen then, the same for every player, so friends can compare how they solved it. It stays open for good (there's no deadline).

An army is a handful of cards that together meet every one of the call's rules:

- **Size**: a hero asks for more the rarer it is: **5 cards** for a 2 star, **6** for a 3 star, **7** for a 4 star.
- **One per theme**: every card in the army comes from a different theme (a 7-card army takes one of each).
- **Strength**: the cards' rarities add up to at least the hero's target, counting a common card as 1, a silver one as 2 and a gold one as 4. The target is **10** for a 2 star, **14** for a 3 star and **18** for a 4 star.
- **A boss to lead it**: at least one boss card.
- **Wanted**: 2 named cards from the hero's own week, enemies or duds of two different themes, never the hero's own drawing ("Wanted: Sam's Pirate Toad"). They are the hero's comrades from its week, and each takes its theme's place in the army.

The other cards can be any you own, from any week. The wanted cards bring little strength and fix two of the themes, so the rest has to make up for them with rare ones (silver and gold cards) in the themes that are left: a light puzzle, mostly about which theme each rare card fills. With 7 cards for a 4 star, every theme is used, so there's no room for a weak one.

The call to arms shows the hero's card with a slot for each card it asks for: the wanted ones shown as silhouettes with their names, a strength bar filling up to the target, and the boss slot marked with a crown. Your cards fill the slots by theme, and **Send the army** (only once every rule is met) uses up the cards and brings the hero to your roster.

The hero comes as a copy: a new hero for the roster, or a duplicate that counts for its upgrades, like a summoned one. Raising an army is not a pull, though: it doesn't count towards the summons' pity (see [Gacha Rates](./gacha-rates.md)), and the summons don't change what an army costs. A hero can be recruited again with another army, as many times as you can assemble one.

## Open ideas

- How often packs come, and how many cards are in one.
- Trading cards with other players, one for one (later).
- The rarity points and strength targets, and the star bands of the rarities, to be tuned once players have cards.
- Shiny cards for crowd favourites, and campaign fights dropping cards.
- Royalties: a star to the player who drew a card whenever it marches in an army.
- An album of every card collected, week by week.
