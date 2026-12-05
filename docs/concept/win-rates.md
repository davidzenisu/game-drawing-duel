---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: win-rates
category: concept
---
After each week, there are win rates that decide whether the selected heroes or the challenger get extra ☆ when fighting. They come from the **Arena** votes (see [The Arena](./premise.md#the-arena)), not from the fights: the fights only use them.

This works the following way:
- Every week, the win rates between every pair of players are calculated from the Arena voted on in the week before (which holds the challengers of the week before that). So the challengers of week X are voted on in week X+1, and their votes give the win rates of week X+2: the Arena decided on Monday gives the win rates of the week that starts then.
	- A challenger counts for the player it portrays.
	- A vote for a challenger portraying Sam over one portraying Alex is a **matchup** Sam won against Alex.
	- Draws ("can't decide") and matchups of two challengers portraying the same player count for nothing.
	- Only each voter's first **3** votes on a pair of players count, so every voter has the same small say in each pair, however much they vote. Votes on matchups showing the voter themselves count too.
	- It takes matchups from at least **3** different voters for a win rate to count, the same for every server size.
	- A player whose portraits won **enough** of their matchups with another player's gets **one** extra ☆ against that player this week. The fewer matchups, the clearer the win has to be: 4 of 4, 5 of 5, 6 of 6 or 7, 7 of 8, 8 of 9 or 10, 9 of 11 or 12, 10 of 13, 11 of 14 or 15, 12 of 16 or 17, 13 of 18, 14 of 19 or 20, 17 of 25, 20 of 30 (about 70% from 20 matchups on); 3 or fewer are never enough.
	- "Enough" is a confidence test: starting from no opinion (every share of wins equally likely), the wins have to make it at least **95%** sure that voters pick the player's portraits more often than not, i.e. P(Bin(matchups + 1, ½) ≤ wins) ≥ 95%. Players only ever see the wins needed.
	- So a single voter can't create or block an extra ☆: they give at most 3 wins to a pair, and an extra ☆ takes at least 4, from at least 3 voters.
	- Losing gives no negative stars: a player who clearly lost against another is the one the other player's bonus counts against.
- The first Arena is voted on in a server's second week, so the first win rates come in its third week; until then, there are none. Past fights never count.
- The numbers come from a simulation of Arena weeks with 5, 7 and 10 players (`backend/simulations/win_rates.py`), comparing each pair's share of the matchups with the share their drawings deserve, each also with a "grinder" who votes on every pair they can and strongly favours their own portraits. With the earlier rule (75% of at least 10 matchups, 10 votes per voter), one such player could supply all the matchups of a win rate and got two to four times their share of the extra ☆; with 3 votes per voter and at least 3 voters, they get no more than anyone else, about twice as many pairs get an extra ☆ a week, and about twice as many of the ones that deserve it, with a similar share by luck. 2 and 4 votes per voter and a 90% test were tried too: 2 leaves fewer matchups and gives fewer deserved extra ☆, 4 does about as well but gives a heavy voter more say in each pair, and 90% gives more extra ☆ by luck. Leaving out the votes on your own portraits was tried as well: it loses more matchups than it removes bias.
- The boost stars of the following week are balanced with bands of their own (see [Boost Balance](./boost-balance.md)), still from the fights.
- In a fight, each hero gets its extra stars against the challenger's player, and the challenger gets its extra stars once for each hero whose player it beat most of the time. Ties still go to the challenger.
- The fighters of a team each portray a different player, none of them the challenger's, so a player's extra ☆ counts at most once a fight: four portraits of the one player with an extra ☆ against today's challenger can't all be sent.
- The extra stars only decide the fight: the stars and pulls a win earns still come from the challenger's own and boost stars.
- Speed mode has no weeks and no Arena, so it has no win rates.

Where to see them:
- **Win rates** (in the heroes menu): every player as a card with their basic drawing, name and a "Win rates" button. The top says which Arena counts ("From the Arena votes of days 8 to 14, on the challengers of days 1 to 7."), or that there are none yet before the third week, then the rule in short ("Clearly win the Arena matchups against a player's portraits for +1 ★ against them the week after."), with a folded **How it works**: what a matchup is, the 3 votes per voter, the 3 voters, and examples of the wins needed ("4 of 4, 6 of 7, 8 of 10, 11 of 15, 14 of 20"), without percentages. A player's card opens their matchups side by side: both players' basic drawings and names, their extra ☆, how many matchups they won ("won 12 of 14") and, on the side with the extra ☆, the wins it took ("11 needed"); below, how many matchups counted and from how many voters ("14 matchups from 7 voters"). Only pairs of players that change stars on either side are shown. It opens once the first week is over (on the first Monday), so it doesn't give away everyone's basic drawing before players met them in fights and pulls. The win rates are kept on the device for the week they apply to, so they open without asking the server again; the refresh button in the top right asks anyway.
- **Picking fighters**: every hero shows the stars its player's win rate changes against today's challenger: "+N ★" in green when it gets them, "−N ★" in red when the challenger gets them against it. They show in the roster, on the stage and summed up below it.
- **Battles**: the fight reveal adds each side's extra stars to its stars and shows them as "+N from win rates".
- **Arena tutorial**: its last page explains that the votes set the next week's win rates.
