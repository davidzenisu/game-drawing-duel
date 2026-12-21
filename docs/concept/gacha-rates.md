---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: gacha-rates
category: concept
---
Each day you should be able to gain a pull ny drawing a challenger.
TODO: What's the currency?

Additionally, there should be the change to win additional pulls (having the best challenger in a week?)

The standard banner shows off three heroes of the starting pool (the setup drawings), the same all week: the basic (1 star) of one player, a 2 star of the next and the legend (4 star) of the one after, in roster order. In the server's first week that's players 1, 2 and 3; each week (Monday to Sunday) the next player starts, around the roster. A player without a drawing of that rarity hands the slot to the next one who has one. It's only what the banner shows: the pull rates don't change.

Each player can also **choose a rate-up legend** on their own standard banner, **once**: one of the starter legends (the 4 stars drawn during the setup; Arena winners and old finale 4 stars can't be chosen) that they don't own yet, so not the ones they drew themselves or already pulled. When a standard pull lands on a legend, it's the chosen one 50% of the time, like the weekly and Arena banners' rate-up (every time if it's the only legend, which only happens in a test session that one player joined). It lasts across weeks until the player pulls the chosen legend, on any banner: that pull uses it up (a 10-pull's later pulls are no longer rated up), and every legend is equally likely again. There's no second choice and no reset for now; a way to choose again may come later, e.g. as an achievement or each season. Until they choose (and while some starter legend is still missing from their collection), the standard banner shows a **Choose your rate-up** card below its description, whose **Choose a legend** opens the list of starter legends they don't own yet (each with its full title, wrapping on a phone, and the player it portrays), each picked with a tap, then **Rate up**, saying the choice is made only once and stays until the legend is pulled. Once chosen, the legend replaces the 4 star in the banner's showcase, the banner's caption reads "Your rate-up: …" (on up to two lines, so the whole title shows; after the beginner guarantee, while it's there), and **Your rate-up** shows it with its chance per pull, as it's marked in **See what you can pull**; it has no timer. Once pulled, a **Rate-up used** card names it instead. Speed mode sessions have no standard rate-up.

Admins can also gift pulls, stars or both outside the regular rewards, with a message (or send just a message, with neither): to everyone on every server, everyone on one server, or chosen players of one (up to 100 pulls and 1000 stars each). Players accept them on the notification board, and the pulls and stars only count once accepted (see [Premise](./premise.md)).

The gacha chances should be as follows:
- 1 star (Basics/Starters)
- 2 star (adventurers)
- 3 star (heroes)
- 4 star (legends)

The rates, with twice as many 1 stars as 2 stars, the same on both banners:
- 1 star: 60%
- 2 star: 30%
- 3 star: 8%
- 4 star: 2%

(At first stolen from Arknights rates: 40% 1 star and 50% 2 star, the rest the same; then 50% and 40% until 0.29.0.) With these rates, teams of four rolled at random win about 40% of their fights, so challengers win a bit more than half.

Every banner pulls from the same pool: the setup drawings, every weekly hero (the 1st place of each week's finale, a 3 star; for a while finales crowned their top 3 as a 4 star, a 3 star and a 2 star, and those stay) and every Arena winner (the top 3 of each Arena), crowned with the rarity of their place: a 4 star, a 3 star and a 2 star (see the [premise](./premise.md)). The weekly banner (from the first finale on) adds this week's rate-up: the hero of the latest finale and the setup legend portraying the same player (not the legends crowned since, Arena winners or old finale 4 stars, portraying them too; a finale that crowned three features them alone, without legends). A week without a hero has no rate-up, and the weekly banner stays closed until the next finale crowns some. The **Arena banner** (from the first Arena winners on, in a server's third week) adds the latest Arena's winners as its rate-up, the same way: when a pull lands on their rarity, it's one of them 50% of the time (every time if they're the only one). An Arena without winners (no challengers, or none that took part in the 5 matchups it takes to be ranked) leaves it without a rate-up, closed until the next Arena crowns some. The summon screen shows the open banners first (weekly, Arena, standard), then the ones still locked. Below the weekly and Arena banners, their dots and their description (so they stay in place when swiping to a banner without one), while they're open, a timer shows how long their rate-up lasts: until the next Monday at midnight UTC, when new weekly heroes and Arena winners take over (or the banner closes, if nobody is crowned). It counts whole days, rounded down, while more than a day is left ("6 days left", then "1 day left"), and on the final day the hours, minutes and seconds ("Ends in 13:04:59"), in white on red; when it runs out, the summon screen loads the new rate-up. The standard banner and locked ones have no timer. Further down come the rate-up of the weekly and Arena banners (and of the standard one, once chosen) and the rates (with the guarantees and **See what you can pull**), while **Pull ×1** and **Pull ×10** stay pinned to the bottom of the screen, in reach on every banner without scrolling. They have the look of the **Summon** button: the rarities' colors keep turning, little stars drift up at their edges and they glow. Pull ×1 is toned down (darker, with fainter stars and hardly any glow), so Pull ×10 stands out. Greyed out (a locked banner, or not enough pulls and stars), they're plain and still, and with less motion asked by the platform they stand still too. The standard one has the beginner guarantee; the legend pity counts the pulls on every banner. Before the first finale there's no 3 star yet: their 8% goes to the 2 stars.

Pulls come out of a cardboard **gacha box**, drawn in 3D, taped shut and stamped "Drawing Duel" (the weekly banner's is taped in gold and stamped "Weekly hero", the Arena banner's taped in red and stamped "Arena"). The box first drops in from above and lands with two small bounces; its tape can be cut once it's down. The camera sways gently round it while the player **cuts the tape open**: a swipe along it, left to right, the scissors following the finger (before the first swipe they slide along the tape to show what to do), fading out as the cut gets going; the last tenth cuts itself, so a swipe that falls a little short still opens the box. The phone buzzes as the cut starts and as it runs, the box trembles, and light shines out of the cut, a soft glow flaring where the blade is: white at first, brighter the further the cut, turning to the colour of the rarest pull inside only towards its end. On a computer, →, Enter or Space cuts it too, the blade running across like a full swipe, once the box is down; after that they do what a tap does. Tapping doesn't skip the cut; the Skip button does. The cut box then shakes, harder and longer the rarer the card (for a 10-pull, the rarest card in it), the camera pushing in, and leaks light through its seams. Then the flaps fold open with one heavy buzz of the phone, longer and heavier the rarer the best pull (from 150 ms for a ★ to 800 ms for a ★★★★), and the light pours out in a beam, the card rises out of the box towards you as the camera tilts up after it and the box sinks away, and the card flips and bursts into its reveal. A 10-pull has one box and one cut, shaking and opening like a single pull's for its rarest card (a tap hurries it open): its cards rise out of it one after another and fan out into the carousel of glowing card backs, then each gets its reveal on its own, without a box. Once the tape is cut a tap skips ahead, as before; with animations turned off on the device, the reveal shows straight away.

With sound effects on, the summon is loud: the box lands with a heavy thud, the tape tears as long and as loud as the swipe (the faster, the louder) and snaps free with a chime, the box knocks and rumbles as it shakes, over a rising tone, longer and more intense the rarer the pull, and the flaps burst open with a boom held as long as the buzz (with a cymbal crash for a ★★★ or ★★★★). The light pours out with a climbing shimmer, the card flips with a swish, and its reveal plays a fanfare of its rarity, the ★★★★'s the biggest, with a drum roll into its last chord. A 10-pull's box lands, tears, shakes and opens once, for its rarest card, then each card gets its rumble, flip and fanfare. Skip leaves out the build-up, but not the card's fanfare.

Arknights original ratio was roughly:
- 1 star: 21
- 2 star: 24
- 3 star: 29
- 4 star: 10

Arknights current ratio (2026-10-16)
- 1 star: 

Launch 84 > 30 start here
0.36 factor, ideal ratio

- 1 star: ~ 7
- 2 star: ~ 9
- 3 star: ~ 10
- 4 star: ~ 4


Actual ratio:
- 1 star: 8-14 ✅️
- 2 star: 9-15 ✅️
- 3 star: x
- 4 star: 5-10 much higher 😱


- Pity system:
	- First 10 guarantees 3 or 4 star (rotates every week or every two weeks?)
	- Every 50 a guaranteed 4 star becomes available
	- After 300 guaranteed to get the 4 star you want? (Tokens)


 