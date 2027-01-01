---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: skipped-days
category: concept
---

Nobody has to do every step every day: the game never waits for a player. A day ends at midnight UTC on a regular server (in speed mode on its timer, or early once everyone is done; in a test session once the admin or everyone ends it), and whatever a player left undone is handled as below. Whatever is sent after its day ended never counts for the new day: the game says a new day has started. An app opened on an earlier date asks to reload before the player goes on (see [Technology setup](./technology-setup.md)). Every step but the drawing has a stand-in, so the others' days go on as if nothing happened.

# 1. Prompt
If a player writes no challenger title, a premade one stands in: the premade title of the theme hint they got that day (see [Themes](./themes.md)), for a person nobody picked that day yet, so each day's challengers portray as many players as possible. The premade titles are filled in roster order once the day is over, each portraying the player that day's titles portray least so far (the written ones, then the premade ones already filled), then the one picked least that week (the same count as the least-picked stars; not in speed mode), then one picked by chance. It's never the player who wrote none, nor the player who draws it. The person and title are kept from then on. Without any hint, the title is "The Mystery Challenger". The player who wrote none draws it themselves the day after: only the titles players wrote are handed round, among the players who wrote one, so skipping costs nobody else a title someone wrote. If only one player wrote a title, it goes to one of the others picked by chance, who hands their premade one to its author, so every title written is drawn. The drawing screen shows the person and title to draw in a blue nameplate, like any prompt (the day's question and theme are behind its info button, to leave the canvas the whole width); a player drawing their own premade one is told why ("You wrote no title yesterday, so you draw a premade one"). Others drawing a premade title aren't told who wrote none.

# 2. Drawing
The drawing has no stand-in. Its prompt can only be drawn on its own day; once the day is over, that challenger is never drawn. Only a drawing started before midnight may arrive a little late: on a regular server it still counts for its own day and prompt, with that day's pull and stars, until 10 minutes after midnight UTC. Drawing it again for stars ends with the day.
- The player misses the pull a drawing earns, and has no challenger in that week's ranking (or the race to become one of the weekly heroes).
- The player can't boost the next day: the boost step is greyed out, saying why, and chance doesn't spread their stars either.
- The next day, the challengers are handed out to boost and fight among the players who drew one first, so every challenger that was drawn is still boosted by as many players as each other one and fought once by the players who drew one.
- The day after, the player who drew none still fights: one of that day's challengers picked by chance, not one from a prompt they wrote where possible, so that one gets two fights. If several drew none, they fight different ones as far as there are enough.
- Hurries sent against that drawing do nothing.
- The other players aren't told; only the ranking shows that a challenger is missing.

This makes the drawing the only step whose skipping costs the others something: the prompt someone wrote goes undrawn, and a challenger gets a second fight.

# 3. Boosts
Once the day is over, the boost stars a player didn't give are spread as evenly as possible across their challengers to boost (see [Premise](./premise.md)). A player who skipped the drawing the day before has no boosts to give, by hand or by chance (see above). That's for balance: only the players who drew boost, so however many skip, there are as many boosters as challengers, and challengers get about the same boost stars as on a day everyone drew instead of a few challengers sharing everyone's stars.

# 4. Fight
Once the day is over, chance picks fighters for a player who didn't: their strongest team by rarity, out of their characters that don't rest after a fight. For each player their characters portray (never the challenger's player), it takes the rarest character portraying them, then sends the rarest of those, as many as possible up to 4, each portraying a different player (so fewer if their ready characters portray fewer other players, and none if they all portray the challenger's player or every one rests). Only rarity counts: not the win rate extra stars, nor how long a character rests afterwards. Among characters of the same rarity, chance decides, the same way all day. The fight is decided by the stars as usual and counts for the challenger's record, the ranking and next week's win rates (see [Win Rates](./win-rates.md)). A win by chance earns no pull and no stars, though: only fights a player picks themselves pay out. The characters chance sent rest afterwards like any others.

# Hurry
A free hurry that isn't sent is lost; it doesn't carry over to the next day.

# Open ideas
- A stand-in for a skipped drawing, e.g. one of the player's setup drawings or a premade sketch, so the prompt's author still sees a challenger and boosts and fights stay even.
- A reminder before the day ends for a player who hasn't drawn yet.
