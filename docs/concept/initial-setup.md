---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: initial-setup
category: concept
---
When a server is created, the creator can prepopulate their own and all other player's names. Their own name starts as their account's first name; tapping it lets them go by another name on that server only (the account keeps its name).

They can then share a generated server code with friends to join. The lobby (while friends join) and the setup (while they finish their drawings) don't update on their own: a **refresh** button in the top right checks who joined or finished, and whether the game moved on or was cancelled.

After signing up, a player picks between joining a server and creating one. Joining comes first, since most players join a friend's server with its code. Until they dismiss it, new players also see a short note there: the game in one sentence (you and your friends draw each other as heroes and challengers, collect the drawings and send them into fights), and that everything is explained step by step once they join or create a server.

In the top right of the main screens (servers, lobby, setup and the daily hub), an **account** menu shows who you're signed in as, lets you change your account's first name, turn **Music** and **Sound effects** on or off, see **What's new** (the release notes, newest version first, with their dates), sign out, and delete your account (the mockup has no account, so neither). **Delete account** asks twice, the second time after a countdown. It deletes the sign-in, the name, and the player's ideas, comments and messages. Running games go on for the others: the player's seat becomes "Deleted player" (numbered from the second one on), nobody plays it any more, and their drawings, cards and results stay. If they were the server's admin, the next player in the roster takes over. A server that hasn't started yet is cancelled for everyone, as it can't start without all drawings, and one nobody else plays on is deleted with its drawings. The website's page `delete-account` explains it without signing in, as Google Play asks for. On a server, it also holds cancelling the server, and the server's **Ideas & bugs** board. In a server's daily loop (not in speed mode), it shows your **Addict streak** of the current 4-week round ("Addict streak: 5 days"), your longest one ever on the server and when it starts over ("Longest: 12 days. Starts over on Monday, 2 November 2026."), updated each time the menu opens.

A player can be on several servers at once: at most **3 regular servers** that weren't cancelled; speed sessions and test sessions don't count, so they can always be created or joined (at the limit, the server screen says so and only offers speed sessions). On a server, the account menu holds **Switch server**, which lists every server they're on (its code, whether it's a speed or test session, its phase and its number of players, the current one marked) and switches to another with a tap. Below the list, **Create or join** opens the server screen while they stay on their servers, with a back arrow to the server they came from. A server that waits on them (their setup drawings, or today's challenger title or drawing, unless they ended the day) shows **Your turn** in the list, and while another server than the current one does, a dot sits on the account menu and on **Switch server**. The game opens on the server the device was on last, else on the newest one. When a server is cancelled and others are left, the server screen shows who cancelled it, with a back arrow to the newest remaining server. The mockup plays one server at a time: creating or joining another one there replaces the current game.

**Report or block**, in the account menu while on a server, lists its other players. Blocking one hides their messages, ideas and comments from the player who blocks, on every server they share, until they unblock them. The blocked player isn't told, their drawings still show, and a hurry of theirs still hits, just without its message. The messages of the last 7 days' hurries are listed there too.

Drawings (once opened), these messages, ideas, comments and players can be reported, with a reason if the player likes. The report goes to the server's admin, the player who created it, without saying who reported it. A dot on the account menu tells the admin that reports wait; they remove what was reported, or keep it. A removed drawing becomes a grey card called "Removed drawing", for everyone and for good, so collections, fights and albums keep working; a removed player's name becomes "Player" with a number; messages, ideas and comments are gone. What the admin made themselves doesn't show up for them: players with the permission `manage:servers` see the reports of all servers, also decided ones, under **Reports** in the admin menu, and can still remove what an admin kept.

Signing up needs a tick at **I'm 16 or older, and I accept the terms of use**, next to links to them and to the privacy policy (the website's pages `terms` and `privacy`). Players who already have an account are asked once on opening the game, and again when the terms change in a way they have to agree to; until then they can only sign out or delete their account. The account menu links to both too. The mockup, without an account, doesn't ask.

Only the player ends their sign-in, by pressing **Sign out**: errors never sign anyone out. When a request fails mid-game, even because the server rejected the sign-in, the error shows and the player stays where they are, able to try again; a rejected sign-in's message adds a **Sign out** action, in case it keeps happening. On opening the game, a missing or rejected sign-in leads to the sign-in screen with the reason, which offers **Sign out** next to **Sign in** (to start over with another login). Any other problem loading the game, like no connection or the server being down, shows **Couldn't load the game** with the reason, **Try again** and **Sign out**, still signed in. A missing permission is an error like any other.

The **Ideas & bugs** board is where players post ideas for the game and report bugs: a kind (idea or bug), a title and a description. For now each server has its own board: only its players and server admins (permission `manage:servers`) see its suggestions. The board lists them most upvoted first (then newest first); a tap opens one with its full description. Players upvote the ones they'd like to see done, once each and never their own, and can take their upvote back. Authors can remove their own suggestions, and server admins any, once confirmed; its upvotes go with it. Every suggestion has a status: **Open** when posted, then **In progress** (it is or will be worked on), **Rejected** (it won't be), **In review** (ready for its author to check) or **Done**. Server admins set the first four from a dropdown on the suggestion. While it's in review, its author sees a button **It's fixed now**: pressing it makes it done, and sends them 1 pull as a gift ("<title> has been fixed. Thank you for reporting it."), to accept on the notification board like any gift. A done suggestion keeps its status. If it isn't fixed after all, they talk it through outside the game for now. Players **comment** on suggestions to add to them: below the upvote button, a suggestion lists its comments oldest first (who wrote it, when, and the text), with a field to add one, up to 500 characters. Only open, in progress and in review suggestions take new comments; rejected and done ones keep theirs. Comments aren't edited: their authors remove their own, and server admins any, once confirmed. Nobody is notified of new comments. A comment written by a server admin has an **Admin** tag next to the name, also on a server they play on; comments from before the tag have none. Server admins get a **Server** picker above the board, to open the board of any server that wasn't cancelled. On another server than the one they're on, they read the board, set statuses, comment (with their account's first name if they have no seat there) and remove; posting and upvoting are left to its players. A comment by an admin without a seat can't be reported. The board shows how many comments each suggestion has, next to its status. The board shows the open, in progress and in review suggestions; a **Show all** toggle adds the rejected and done ones. The board doesn't update on its own: a refresh button reloads it. The mockup's board starts with two sample suggestions from the friends, one of them in progress, the other with a comment; there, you're like a server admin: you set statuses, your comments have the tag, and the picker has a second sample server, **DEMO**. A new first name is your default name on servers you create from then on; servers you already joined keep the name you have there.

Any player who joins needs to do 3-6 drawings and titles for other players. The title is asked once the drawing is done (pressing Done), so typing it never takes room from the canvas. The toolbar has the colours and the eraser, four brush sizes (three dots of their size, then the broad brush, shown as a brush) and the bucket. The broad brush, three to four times as thick as the next size, paints behind the strokes of the thinner sizes, so it colours areas in without covering their outlines (a later big stroke still covers an earlier one). The bucket fills the area touched with the colour picked: everything connected to that spot in the same colour, up to the lines around it, slipping a little under them so no light rim is left. A touch on the empty canvas, or on an area the lines don't close, fills all of it the colour reaches; a touch on a thin line fills nothing. Fills sit behind the thin strokes like the biggest brush, and get the same upgrade effects as strokes. With the eraser, the bucket fills with the cardboard, and the big eraser only rubs out big-brush paint and fills, never the lines. While drawing, undo takes back the last stroke or fill, and the bin clears the canvas without asking: a mis-tap costs nothing, since undo brings the whole drawing back in one tap (then takes back its strokes one by one, as before the clear). Redo brings back what undo took back, step by step, until the player draws or clears again. On a computer, the tools have hotkeys, named in their tooltips: 1 to 9 pick the colours in the toolbar's order and 0 the eraser (the number pad works too), Q, W and E the three brush sizes and R the broad brush, F the bucket; Ctrl/Cmd + Z undoes, Ctrl/Cmd + Y or Ctrl/Cmd + Shift + Z redoes and Delete clears. Done has none, so a slip can't end a drawing early.

The following prompts should be the default prompts:
- 1 star: basic
- 1 star (second): alter (based on the first)
- 2 star: Knight
- 2 start (second): Mage
- 2 star (third): Rogue
- 3 star: A legend

The "basic" and "alter" shouldn't need additional prompting, the alter should be drawn after the original has been created.

All can be redrawn but with a different time limit

- basics (normal & alter, 1 star): 30 seconds
- adventurers (2 stars): 1 minute
- heroes (3 stars): 2 minutes
- legends (4 stars): unlimited


| **Player** count | ☆                 | ☆☆      | ☆☆☆ | ☆☆☆☆ | Total |
| ---------------- | ----------------- | ------- | --- | ---- | ----- |
| 5                | 10 (basic +alter) | 15 (3x) | -   | 5    | 30    |
| 6                | 12 (basic +alter) | 12 (2x) | -   | 6    | 30    |
| 7                | 7                 | 14 (2x) | -   | 7    | 28    |
| 8                | 8                 | 16 (2x) | -   | 8    | 32    |
| 9                | 9                 | 9 (1x)  | -   | 9    | 27    |
| 10               | 10                | 10 (1x) |     | 10   | 30    |

Main idea: Always ~30 total at launch

Drawings per player

| Player count | Drawings |
| ------------ | -------- |
| 5            | 6        |
| 6            | 5        |
| 7            | 4        |
| 8            | 4        |
| 9            | 3        |
| 10           | 3        |
