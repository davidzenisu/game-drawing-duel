# Game Drawing Duel

Game Drawing Duel is a daily, sketch-based competitive game where players draw challenger portraits, assemble a party of legends, and decide who wins the matchup.

## Core loop

- Daily prompt and challenger assignment
- One quick drawing pass each cycle
- Party-building battle phase
- Boosts for the challengers, and the stars decide the fights
- A weekly finale: the week's challengers are ranked by their stars; the best joins the gacha pool as a hero

## Release notes

What changed in each version, with its date: [CHANGELOG.md](CHANGELOG.md). The app shows the same notes under **What's new** in the account menu.

## Design docs

- [docs/concept/premise.md](docs/concept/premise.md) — the main game loop and daily structure
- [docs/concept/features.md](docs/concept/features.md) — feature ideas and progression mechanics
- [docs/concept/initial-setup.md](docs/concept/initial-setup.md) — roster balance and timing assumptions
- [docs/concept/visuals.md](docs/concept/visuals.md) — visual style and presentation direction

## Getting the code

Images, sounds and fonts are stored with [Git LFS](https://git-lfs.com)
(see `.gitattributes`). Install it and run `git lfs install` once before
cloning; without it those files come out as small text pointers, and the app
builds but shows no logo and plays no sounds. The images in `docs/` stay
plain files so the Obsidian vault works without Git LFS.

## CI/CD

This is a mostly Azure-dependent app.
For bootstrapping, the following GitHub secrets are required:

- AZURE_CLIENT_ID
- AZURE_KEY_VAULT_NAME
- AZURE_SUBSCRIPTION_ID
- AZURE_TENANT_ID

### Pipelines

| Workflow | Runs on | What it does |
| --- | --- | --- |
| `validation.yml` | Every pull request | Checks that every image, sound and font is stored with Git LFS, then runs only the checks for the parts a pull request touches. **Frontend:** `dart format` check, `flutter analyze` and `flutter test`. **API models** (frontend or backend): generates the frontend's API models from the API's OpenAPI schema, `backend/openapi.json`, and fails if they differ from the committed ones. **Backend:** `ruff format` check, `ruff check` and the unit tests (one fails if `backend/openapi.json` isn't the API's current schema). **Migrations:** applies all migrations to a fresh PostgreSQL, runs `alembic check` to make sure no migration is missing, then downgrades and upgrades again. Ends with the `Validation passed` check |
| `azure-swa-deployment.yml` | Pull requests and pushes to `main` touching `frontend/` | Builds the web app and deploys it to Azure Static Web Apps (pull requests get a preview environment with the gameplay mockup enabled) |
| `azure-functions-deployment.yml` | Pushes to `main` touching `backend/` | Runs the database migrations, stops if `alembic check` finds the models and the migrated schema out of sync, then deploys the Function App |
| `android-release.yml` | By hand, on `main` | Builds the Android app and publishes it on Google Play, after an approval (see the [release guide](https://github.com/davidzenisu/iac-tf/blob/main/docs/android-release.md) in `iac-tf`) |
| `load-test.yml` | Saturdays at 03:00 UTC, or by hand | Load-tests the production API and checks that it reaches the database only through Supabase's connection pooler; keeps a report of each run and adds it to the results board (see "Load test") |

Pull requests can only be merged when `Validation passed` succeeds. It is a
required status check in the branch ruleset for `main`; skipped jobs count as
passing, so pull requests that only touch documentation can still be merged.

The deployment reads the database connection for the migrations from the Key
Vault secret `database-url`.

### Load test

`load-test.yml` checks that the API's database connections stay within
Supabase's limits when Flex Consumption scales out to many instances. The API
connects through Supabase's transaction pooler (Supavisor), which shares a few
database connections among all instances; direct connections are the ones
Supabase limits.

It runs `.github/scripts/load_test.py` against the production API (Key Vault
secret `api-custom-domain`), as there's no test environment yet: every
Saturday at 03:00 UTC, or by hand from the Actions tab (**Run workflow**),
with these inputs:

| Input | Default | Meaning |
| --- | --- | --- |
| `concurrency` | 50 | Requests sent at the same time |
| `duration` | 60 | Seconds to send requests for |
| `path` | `/health` | Public route to request: `/health` runs `SELECT 1`, so every request needs a database connection |
| `max_growth` | 0 | How many direct database connections may be added during the run |

Before, during (every 5 seconds) and after the run, it counts the database's
client connections in `pg_stat_activity` through `database-url` (Supabase's
direct host is IPv6-only, which GitHub's runners lack). Connections through the
pooler show as `Supavisor`. The run fails if a request doesn't get a 2xx
response, or if the connections of the API's role (`postgres`) that don't
show as `Supavisor` grow by more than `max_growth`. The job summary shows the
latency percentiles, the responses, and the connections per application and
role before, at the peak and after.

Every run, failed ones included, also keeps:

- **A report:** the artifact `load-test-report` (kept 90 days) holds the run's
  `results.json` and `report.html` (`.github/scripts/load_test_report.py`), a
  self-contained page with the outcome, the key numbers, requests per second
  over the run, the latency distribution, and the database connections over
  time. Download it from the run's page and open `report.html` in a browser.
- **A row on the results board:** `.github/scripts/load_test_board.py` adds the
  run at the top of the table in the open issue titled **Load test results**
  (labels `testing` and `performance`), newest first: date, trigger, load,
  requests per second, p50, p99, slowest, failed requests, the pooler's peak,
  direct connections and the result, with a link to the run. The first run
  creates the issue; pin it to keep it at the top of the issues. When the table
  outgrows GitHub's limit for an issue body, the oldest rows go.

### API authentication

Every API route except `/health` and the API docs (`/docs`, `/redoc`,
`/openapi.json`, and the logo `/docs` shows as its icon, `/favicon.png`) requires an Auth0 access token for the API configured in
`AUTH0_AUDIENCE` that carries the `read:api` permission. Players get it through
the `user` role; the Auth0 API needs **Enable RBAC** and **Add Permissions in the
Access Token** turned on so it appears in the token's `permissions` claim.
Tokens without it (e.g. machine-to-machine) get `403`. A player's first `PUT /me` creates their database record
linked to the Auth0 user id; game routes load that record for every request and
answer `403` until the signup is finished. `/health` also checks that the
database answers, and reports the commit that's running as `version` (`dev`
outside a deployment). The backend deployment writes it into the package and
fails unless the live API reports it within 10 minutes.

`GET /me` lists the tutorials the player saw (`tutorials_seen`), and
`PUT /me/tutorials/{key}` marks one as seen, so the app shows each only once,
on any device. Keys are short lowercase names the app picks (`[a-z0-9-]`, up
to 40 characters); seeing one again changes nothing.

#### Signing in to the API docs

With `AUTH0_DOCS_CLIENT_ID` set, the interactive docs at `/docs` sign in with
Auth0 instead of needing a pasted token: **Authorize** → **Auth0** (leave
`client_secret` empty) → **Authorize** runs the same login as the game
(authorization code flow with PKCE, for `AUTH0_AUDIENCE`) and sends the access
token with every **Try it out**. Use an account that finished signing up in the
game. Pasting a token under **HTTPBearer** keeps working.
Auth0 posts the login code back (`response_mode=form_post`) and the API
redirects to the same page with the code in the URL fragment: Azure Functions
reads a `code` query parameter as a function key and would fail the redirect
with a `500`.

The setting is the client id of an Auth0 **Single Page Application**. The game's
own application works, or create a separate one (e.g. "API docs") so its
callback can be removed or the docs login switched off without touching the
game's. Either way, in its settings:

- **Allowed Callback URLs**: add `<API URL>/docs/oauth2-redirect`, e.g.
  `https://<function-app>.azurewebsites.net/docs/oauth2-redirect`. Auth0 also
  allows that origin for the token request (CORS).
- A separate application needs the same login connections as the game
  (**Connections** tab), and access to the API: allow it under the API's
  **Application Access** if the tenant requires authorizing user access.

### Servers

A player creates a server with the full list of players (5 to 10, including
the admin) and gets a unique 6-digit code to share. Friends look the server up
with the code and claim the seat with their name; the lobby shows who joined.
Once everyone joined, the admin starts the initial drawing setup for everyone
(the server's `phase` goes from `lobby` to `setup`) and every player gets
their drawing assignments. Once a player drew all of theirs, they finish their
setup (no more redrawing); when the last one finishes, the game launches
(`phase` becomes `running`): all drawings form the pool and everyone's own
drawings start their collection.

Any player who joined can cancel the server at any point of the game, e.g. when
dropping out (the app asks twice, the second time after a 10-second
countdown). All its game data is deleted: drawings (also from storage),
pulls, upgrades, prompts, fights, boosts and hurries. The server and its seats
stay, with `phase` `cancelled` and `cancelled_by` naming who cancelled, so the
other players find out when they return: any other request for the server
answers `410 Gone`, and the app shows who cancelled it, dismisses it and goes
back to creating or joining a server.

`DELETE /me` deletes your account (`app/account_deletion.py`): the Auth0 user,
and what you wrote to others. Your seat in a running game stays taken, by an
anonymous player record ("Deleted player"), as past days are worked out from
the seats that were taken. Servers that haven't started are cancelled, and
those nobody else plays on are deleted.

| Endpoint | Purpose |
| --- | --- |
| `DELETE /me` | Delete your account for good |
| `POST /servers` | Create a server (`"mode": "regular"` or `"speed"`); you take the first seat as admin |
| `GET /servers/mine` | The servers you joined, newest first, including cancelled ones you haven't dismissed |
| `GET /servers/{code}` | Roster and who joined |
| `POST /servers/{code}/seats/{position}/claim` | Join by claiming a free seat (`409` if it is taken) |
| `DELETE /servers/{code}` | Cancel the server for everyone and delete all its game data; any player who joined |
| `POST /servers/{code}/dismiss` | You saw that the server was cancelled; it leaves `GET /servers/mine` |
| `POST /servers/{code}/setup` | Start the initial drawing setup; admin only |
| `GET /servers/{code}/assignments` | Your drawings for the setup: prompt, subject seat, starter prompt (`hint`), the drawing it builds on and what you drew so far |
| `PUT /servers/{code}/assignments/{id}/drawing` | Draw or redraw an assignment: a title and the sketch's strokes |
| `POST /servers/{code}/setup/done` | Finish your setup drawings; the last player to finish launches the game |
| `GET /servers/{code}/pool` | The gacha pool of a launched game: everyone's setup drawings |
| `GET /servers/{code}/collection` | Your characters (your setup drawings and pulls) with how many copies you own |
| `GET /servers/{code}/gacha` | Your pulls left and pity progress |
| `POST /servers/{code}/pulls` | Spend 1 to 10 pulls on random characters of a banner (`{"banner": "standard"}` by default, or `"weekly"` from the first finale on) |
| `POST /servers/{code}/collection/{id}/upgrades` | Spend a duplicate on the character's next upgrade (`{"element": …}` for the element upgrade) |

### Daily loop

Day 1 is the launch day; regular servers move to the next day at midnight
UTC, and each day has the theme of its weekday (see "Themes" below). Every
day each player:

1. gets a description (one of the prompt hints), chooses the person who fits
   it best (anyone but themselves; several players may choose the same one)
   and writes a challenger title for them. The challenger takes the theme of
   the day it's fought, three days later, so each day's theme is the one of
   the challengers fought on it,
2. draws, within 1:30, the title the previous player wrote the day before,
   seeing the description it was written for too; if they wrote none, the
   premade title of their description stands in (with the description), for
   a random person other than them.
   The challenger
   is a hero and earns a pull (`challenger:day-N`). It doesn't
   join the gacha pool unless it wins a weekly finale (see below).
3. spreads 3 boost stars across up to three of the challengers drawn the day
   before, at most 3 on one, never the one they drew or the one they fight
   tomorrow. Everyone boosts the challengers of the players the same
   offsets on in the roster (picked per day), so when everyone drew, every
   challenger is boosted by three players and comes first for one of them;
   later offsets stand in for players who drew none. The stars can change
   all day; once it's over, chance spreads the ones a player left
   (`boost.by_chance`).
4. sends up to four characters of their collection against a challenger
   drawn two days before: the one of the player a number of seats on in the
   roster (picked per day; the next one on who drew stands in for a player
   who drew none). So when everyone drew, every challenger has exactly one
   fight and nobody fights their own. Every character fights
   once a week: after a fight it rests until Monday (UTC, the week of the
   themes), and `GET today` lists the resting ones as `fight.resting`.
   Basic (1-star) characters can fight every day, and everyone draws one
   during the setup, so nobody runs out. Fighters picked by chance come from
   the characters that can fight that day.

A fight is decided as soon as the fighters are picked, by stars: the
fighters' rarities (1 for a basic up to 4 for a legend; upgrades don't count
yet) against the challenger's 3 plus its boost stars, which stay secret
until then. The fighters need more stars to win; ties go to the challenger
(`rules.fighters_win`, shared with the mockup). With teams of four rolled at
the gacha rates and boosts spread at random, the fighters win about 40% of
the fights (`tests/test_balance.py`). A win earns a pull
(`fight:day-N`) and the challenger's stars as **victory stars**, a currency
to spend later (`victory_stars` in `GET gacha`, summed from the won fights).
A player who picked no fighters gets random ones from their collection once
the day is over (stored the first time the next day is opened); their wins
earn nothing. The next day, `GET today` lists those fights and the ones
against the player's challenger as `results`; the app doesn't show them for
now.

A fight's result is stored on its `fight` row (`boosts`, the challenger's
boost stars, `fighter_stars`, `challenger_stars`, `fighters_win`), so later
rule changes don't rewrite past fights. For example, how each player's
characters fared against each player's challengers, counting every fighter
of a team, without teams chance picked:

```sql
SELECT fighter.name AS fighter, challenger.name AS challenger,
       count(*) FILTER (WHERE f.fighters_win) AS wins,
       count(*) FILTER (WHERE NOT f.fighters_win) AS losses
FROM game.fight f
JOIN game.fighter fr ON fr.fight_id = f.id
JOIN game.character fc ON fc.id = fr.character_id
JOIN game.server_seat fighter ON fighter.id = fc.subject_seat_id
JOIN game.character cc ON cc.id = f.challenger_id
JOIN game.server_seat challenger ON challenger.id = cc.subject_seat_id
WHERE f.fighters_win IS NOT NULL AND NOT f.by_chance
GROUP BY fighter.name, challenger.name
ORDER BY fighter.name, challenger.name;
```

Seat names are per server; to follow a player across servers, group by
`server_seat.player_id` instead.

Once a week is over (after Sunday, UTC) comes the finale: the week's
challengers are ranked by their stars, their own 3 plus their boost stars.
A challenger counts for the week of its boosting day, the day after it was
drawn, so its stars are final when the week ends (a challenger drawn on a
Sunday counts for the next week). Every challenger is ranked; the one with
the most stars (then the most fights won by the end of the week, then the
one drawn first) joins the gacha pool as a hero (`app/finale.py`). `GET
today` shows the latest winner as `weekly_hero`, and `GET ranking` the whole
ranking of the latest finished week.

The random picks are derived from the server, day and seat, so they stay the
same without being stored ahead of time.

Every day each player can also send one free hurry to another player: with
between 55 and 15 seconds left, it takes 5 seconds off their challenger
drawing, which they only find out while drawing. Every hurry a player
receives counts, each on the time left when it hits (`GET today` lists them
as `incoming_hurries`). A hurry can carry an optional short `message` (up to
60 characters), shown to the target when it hits; `GET today` returns yours
as `hurry_message`.

The app sends the day each step was made for (`?day=`): the API answers `412`
if that day is over, instead of counting it for the new one (`app.days.day_sent_for`).

| Endpoint | Purpose |
| --- | --- |
| `GET /servers/{code}/today` | Day, theme, your prompt to write and to draw, the challengers to boost with the stars you gave them, your fight, yesterday's results and the latest weekly hero |
| `POST /servers/{code}/today/prompt` | Choose a person for today's description (`subject_position`, anyone but you) and write their challenger title, once |
| `PUT /servers/{code}/today/challenger` | Draw today's challenger, once. With `?day=`, yesterday's still counts for yesterday until 10 minutes after midnight UTC |
| `PUT /servers/{code}/today/boosts` | Spread your boost stars across today's challengers to boost (`boosts`, each a `challenger_id` and its `stars`), replacing the ones you gave today |
| `PUT /servers/{code}/today/fighters` | Send up to four fighters against today's challenger, once; the stars decide right away |
| `POST /servers/{code}/today/hurry` | Send today's free hurry to another player (`target_position`, with an optional `message`), once |
| `GET /servers/{code}/ranking` | The latest finished week's challengers, most stars first, with their stars, fights and wins; `null` before the first week is over. In speed mode, all of the session's challengers once it's over |
| `GET /servers/{code}/challengers` | The challengers you encountered (drew, fought against or boosted), newest first, with their decided fights and wins |
| `POST /servers/{code}/today/end` | Speed mode and test sessions: end your day; the next starts once everyone did |
| `POST /servers/{code}/days/next` | Speed mode and test sessions: the admin starts the next day |

### Themes

Every weekday has a fantasy theme, by the calendar in UTC: Monday the
Enchanted Forest, then Hot Sandy Beaches, Volcano Lair, Frozen Peaks, Misty
Jungle, Outer Space and the Royal Castle on Sunday. Test sessions count the
calendar on from their launch date as their days advance. The app shows only
the fantasy name; everyday situations that fit it come with the **prompt
hints** (`theme_hint`): each a description a player chooses a person and
writes a title for, and the premade title that stands in if they write none.
The first ones are in `docs/concept/themes.md`.

It's a database table, so new ones can be added any time. Accounts with the
`edit:content` permission (see below) manage them in the app or through the
API, e.g. in `/docs`; the Supabase table editor or SQL work too:

```sql
insert into theme_hint (theme, text, premade_title)
values ('volcano', 'a challenger who microwaves fish at work', 'Lord of the Office Microwave');
```

`theme` is one of `forest`, `beach`, `volcano`, `snow`, `jungle`, `space` and
`castle`; titles are at most 60 characters. A new row counts from the day
after it was added, and a retired one (`retired_at`) until the end of the day
it was retired, so the picks of a day never change. A server uses every hint
once only, ever: when a day's hints are first asked for, every player gets a
different one the server never gave out (`hint_assignment`), in an order of
the server's own. Once a theme's hints are used up, players get none and the
app shows "NO PROMPT" (they still choose a person and write a title), so a
theme needs about as many new hints a week as the server has players. A
player without a hint who writes no title has the fallback title "The Mystery
Challenger" drawn.

The setup drawings come with **starter prompts** (`setup_hint`) too: what a
drawing should show of the person drawn, e.g. "Them by night" for the alter.
Each setup prompt type (`basic`, `alter`, `knight`, `mage`, `rogue`, `hero`,
`legend`) starts with six. When the setup starts, every drawing gets a random
one of its type that isn't retired (`setup_assignment.hint_id`), without
repeats within the server until the type's run out. New rows are picked from
the next setup on:

```sql
insert into setup_hint (prompt, text) values ('rogue', 'The last thing they lied about');
```

| Endpoint | Purpose |
| --- | --- |
| `GET /content/hints?theme=` | The prompt hints in use, optionally of one theme |
| `POST /content/hints` | Add hints to a theme: `theme` and `hints`, each a `text` and its `premade_title`; descriptions the theme has already (ignoring case) are skipped |
| `POST /content/hints/batch` | Add hints to several themes at once, e.g. from a CSV file: `hints`, 1 to 1000, each a `theme`, `text` and `premade_title`; all or none, a row repeating another one's description in the same theme rejects the batch; descriptions a theme has already are skipped |
| `DELETE /content/hints/{id}` | Retire a hint: it's still used for the rest of the day |
| `GET /content/setup-hints?prompt=` | The starter prompts in use, optionally of one setup prompt type |
| `POST /content/setup-hints` | Add starter prompts to a type: `prompt` and `texts`; texts the type has already (ignoring case) are skipped |
| `POST /content/setup-hints/batch` | Add starter prompts to several types at once, e.g. from a CSV file: `hints`, 1 to 1000, each a `prompt` and `text`; all or none, like the hints' batch |
| `DELETE /content/setup-hints/{id}` | Retire a starter prompt: setups started from then on don't get it |

The content endpoints need the `edit:content` permission of the Auth0 API on
top of the player permission (`read:api`). `GET /me` tells the app with
`can_edit_content`: content editors get a "Game content" button in the app
bar to list, add and retire prompts per theme, each a description with its
premade title, and the starter prompts per setup prompt type. Both can also
be added many at once with **Upload CSV**: a UTF-8 file with commas (a field
with a comma in double quotes, `""` for a quote inside), at most 1000 rows
under the header `theme,description,premade_title` (themes by key: `forest`,
`beach`, `volcano`, `snow`, `jungle`, `space`, `castle`) or `prompt,text`
(setup prompt types by key: `basic`, `alter`…), e.g.

```csv
theme,description,premade_title
volcano,a challenger who burns dinner every night,Smoke Alarm Summoner
snow,"a challenger staring into the freezer, unable to decide",The One Who Holds the Freezer Door Open
```

A file with any wrong row (unknown theme, empty field, title over 60
characters, the same description twice) adds nothing and lists the problems
by line; descriptions already in use are skipped. Give it through a role, like the
`user` role gives `read:api`; the Auth0 setup lives in the infrastructure
repository.

### Gacha

Every pull a player earns is a `pull_grant` row with a timestamp and the
reason it was awarded, e.g. `launch-bonus:3` (everyone gets 10 at the
launch). A seat can't receive the same reason twice. A `pull` spends exactly
one grant (`grant_id` is unique) on a character, numbered per seat; a
player's pulls are serialised with a row lock, so the same grant can't be
spent twice. Each pull is on a banner (`pull.banner`): the standard one is
always there, with a legend guaranteed once within a player's first 10
standard pulls; the weekly one opens with the first finale and adds this
week's rate-up. Both pull from the whole pool: the setup drawings and every
weekly hero (each week's new 3 star, `app.pulls.in_pool`). The rarity is rolled
on the server (`app/gacha.py`) with the rates and pity from
`docs/concept/gacha-rates.md`: the pity follows from a player's pulls so far
instead of being stored, and the legend pity counts both banners. Within the
rolled rarity, every character is equally likely except, on the weekly
banner, this week's rate-up: the latest
weekly hero and the pool's legends of the same player share 50% of their
rarity (all of it if they're alone in it), and change every Monday with the
finale (`app.pulls.rate_up`, sent as `rate_up` with `GET /servers/{code}/gacha`).
Duplicates are copies of a
character in the collection: they unlock the upgrades of the character's
rarity path in order (`upgrade` rows, one per effect), each step costing
at least as many duplicates as the one before (`UPGRADE_COSTS`: 1, 2, 3, 5,
7 and 10 for the six steps of a 1 star, about 30 to max out a 1 or 2 star). Only the mockup unlocks upgrades on credit.
| `GET /characters/{id}/sketch` | The strokes of a drawn character, for the players of its server |
| `POST /characters/sketches` | The strokes of up to 100 characters at once, by id (`{"ids": [...]}`); characters you can't see and missing drawings are left out |

### Database schema

The game's tables, and Alembic's `alembic_version`, live in their own
PostgreSQL schema, `game` (`SCHEMA` in `app/database.py`), not in `public`:
Supabase's Data API serves `public` to anyone with the project's anon key,
and none of the tables has row-level security. The API connects as the role
in `DATABASE_URL`; Supabase's `postgres` user owns the tables, any other role
needs `USAGE` on the schema and privileges on its tables. Migrations name
the schema explicitly, starting from a single baseline (`6df1c84a8f00`) with
every table as it was when the tables moved there, and the seeded theme
hints. Alembic's `env.py` creates the schema on a fresh database and only
compares that one. The SQLite unit tests map it to SQLite's main
database.

### Database ids

Every table's primary key is a UUID the API generates (`uuid4`), so ids in the
API reveal nothing about how many players, servers or drawings exist. What
players see and type are the 6-digit server codes and seat positions.

### Stored markers

The API completes a day's boosts and fights by chance lazily, on the first
requests after the day is over (`app.fights.complete_boosts`,
`app.fights.complete_fights`). Since that completion never changes once the
day is over, the server stores markers so the next requests skip it. Values
that only depend on days that are over are stored the same way:

| Marker | What it means | Set | Cleared |
|---|---|---|---|
| `server.boosts_completed_through` | The last day whose leftover boost stars were spread by chance | In the transaction that completes the day's boosts, once it's over. It only ever moves up | By the recalculate route, or by hand |
| `server.fights_completed_through` | The last day whose fights chance picked the fighters for | In the transaction that completes the day's fights, once it's over. It only ever moves up | By the recalculate route, or by hand |
| `server.settled_through_day` | Every finale and Arena over by that day is decided (`app.finale.settle`), so settling returns at once until the next day | After settling, to yesterday. It only ever moves up | By the recalculate route, or by hand |
| `busy_streak_day` rows | A player's busy streak (Addict, `app.player_stats`) through a day that's over | For every day that's over, the first time player stats, a week's trophies or the account menu's streak ask for it, worked out forward from the latest stored one | By the recalculate route, or by deleting the server's seats' rows by hand |
| `boost_balance_week` rows | A week's boost balance (`app.boost_balance`): its stars and the fights they come from | The first time it's asked for once the fights up to the week before's Saturday are all completed (`fights_completed_through`) and decided | By the recalculate route, or by deleting the server's rows by hand |
| `arena_result` rows | A decided Arena's rankings, a row per challenger: everyone's (`seat_id` null) and each player's own (`app.arena.results`) | For everyone at once, the first time anyone asks for one (the album, the Arena's ranking) once it's decided | By the recalculate route, or by deleting the server's rows by hand |

Completing a day up to its marker returns at once. A null marker (every
server right after the migration) makes the next request run the full
passes once, then sets it. A missing week's balance is computed from the
fights again, and a missing Arena ranking from its votes.

Within a request, values it asks for several times (who draws which
prompt, a day's prompts and hints, the challengers of a day, the one a seat
drew, which challenger a seat fights, a week's balance) are kept in the session (`app.request_cache`) until it writes or
ends its transaction. Nothing of it outlives the request.

The one thing kept longer is the campaign worlds' `campaign_world.data`,
which never changes once a world is saved: each API process keeps the ones
it read in memory (`app.campaign_worlds`, the last 200 used), as reading them
on every request was a big part of the database's egress. After changing one
by hand, restart the Function App, or it keeps showing the old one. A
migration that changes them needs nothing: its deployment restarts the app.

To recalculate, e.g. after a rules fix or a data repair, clear a server's
markers, stored balances, Arena rankings and busy streaks with `POST /manage/servers/{code}/recalculate`
(the `manage:servers` permission). `?complete=true` also runs the full passes right away, for the
days up to yesterday, and returns the markers as they're set again. By
hand, `UPDATE game.server SET boosts_completed_through = NULL,
fights_completed_through = NULL, settled_through_day = NULL WHERE code =
'…'`, plus deleting the server's `boost_balance_week`, `arena_result` and
`busy_streak_day` rows, does the same as the route without
`complete`. Either way, only what's missing is added: boosts
and fights already stored stay as they are. Player routes have no way to
force the full passes.

### Drawings

Every drawing gets a new UUID: a `character` row in the database and a file of
that name in the storage container with the strokes as JSON (normalised
points, colours and brush widths, so the stroke effects can follow them).
The file's metadata labels it with the kind of drawing, server code, prompt,
rarity and the artist's and subject's seats. Redrawing creates a new
character and deletes the old file. The API reaches the container through
`app/storage.py`'s `FileStore` interface; in Azure that is the blob container
accessed with the Function App's managed identity, in tests an in-memory store. Deleting a
server's drawings (cancelling it, or the cleanup below) sends them in batch
requests of up to 256 blobs (`FileStore.delete_many`), ignoring ones that
are already gone.

#### Speed mode

Choosing **Speed** when creating a server (`"mode": "speed"`) makes a one-off
session of about 17 minutes, for playing the whole loop in one sitting
(`app/speed.py`, timings in `shared/rules.json` under `speed`):

- Everyone joins, like a regular server (5 to 10 players). The setup lasts 5
  minutes: everyone draws the basic character of the next player and a rarer
  one (adventurer, hero or legend, spread per player count) of the player
  after. Each player keeps only their basic drawing; the rarer ones go into
  the pool. The setup launches once everyone is done, or when the time is up
  with the drawings made so far (`setup_ends_at` in the server response).
- Days 1 to 6 follow back to back on timers (1, 2, 3, 3, 2 and 1 minutes).
  Challenger prompts are written on days 1 to 3 only, so the last days
  finish the loop: drawing on days 2 to 4, boosting on 3 to 5, fighting on
  4 to 6. `GET today` says when the day ends (`ends_at`); `prompt` is null on
  days without prompts.
- A day ends early once every player did everything there is to do, or
  ended their day (`POST today/end`); the admin can also start the next day
  (`POST days/next`). After day 6 the session is over (phase `finished`):
  `GET ranking` then ranks all of the session's challengers by their stars,
  and the app presents the winner with its stars, then scrolls through
  every other challenger.
- A won fight earns a pull per star of the challenger (`fight:day-N:1`,
  …) instead of one, so the strongest challengers pay the most.
- There is no weekly finale.

#### Test sessions

Test sessions (`"is_test": true`) start without everyone, use a short setup
and let the day be advanced on demand. Speed mode replaced them for players:
only accounts with the `manage:servers` permission can create one, for
debugging and the automated tests, and the ones still running when they were
retired were closed for their players like a cancelled server (migration
`b17ad0eded77`).

`POST /manage/servers/cleanup` deletes every test session and speed mode
session created more than a day ago, with its seats, game data and drawings,
and returns the deleted codes. The servers go in one `DELETE`, which the
database's `ON DELETE CASCADE`s carry to their seats and game data. It needs the `manage:servers` permission of
the Auth0 API on top of the player permission; like `edit:content`, give it
through a role in the infrastructure repository.

The same permission lets admins look at any drawing:
`GET /manage/servers/{code}/drawings` lists a server's drawings (its setup
drawings first, without a day, then each day's challengers with the day and
its date), and `GET /manage/characters/{id}/sketch` returns the strokes of any
character, like the players' own `GET /characters/{id}/sketch`.
Players report drawings, messages, suggestions, comments and players with
`POST /servers/{code}/reports` (`app/moderation.py`). The server's admin
decides about them (`GET /servers/{code}/reports`, `PUT
/servers/{code}/reports/{id}/decision`), except about their own things;
`GET /manage/reports` lists the reports of every server, with their
decisions, and `PUT /manage/reports/{id}/decision` decides about any. A
removed drawing's file is overwritten with a placeholder, so it can't be
brought back.

`GET /manage/servers/{code}/drawings/export` returns the same drawings with
every detail the game has on them so far (when and by whom each was drawn,
who wrote its prompt, its theme and hint, its boosts, weekly hero and Arena
results; not its fights) and the server's players and trophies, by their names on the
server only; it completes what chance gives for the days that are over
first, like the players' requests do. The app's Admin menu shows them on its
Drawings screen, where they download one by one or all at once as a zip
(the PNGs carry their details as text fields, and `drawings.json` their
strokes and details).

### Game rules

The rules the server enforces (`backend/app/rules.py`) and the ones the app
plays by (`frontend/lib/game/rules`) are implemented on both sides.
[`shared/rules.json`](shared/rules.json) is the specification both are tested
against: player limits, rarities, the setup prompts per player count and who
draws whom. Change it together with both implementations.

### Function App settings

The app settings are managed in the infrastructure repository. The API reads:

| Setting | Value |
| --- | --- |
| `DATABASE_URL` | PostgreSQL connection string (same as the Key Vault secret `database-url`): Supabase's transaction pooler, port 6543. The API prepares no statements, which that pooler can't keep (`app/database.py`) |
| `DATABASE_POOL_SIZE`, `DATABASE_MAX_OVERFLOW`, `DATABASE_POOL_TIMEOUT` | Optional: connections each instance keeps open (default 10), may open on top (20), and how many seconds a request waits for a free one before a 503 (10) |
| `FRONTEND_URL` | Origin of the web app, allowed for CORS, errors included: unhandled errors are logged (logger `app`, with the request) and answered as JSON, a 500, or a 503 when the database is busy |
| `AUTH0_DOMAIN` | Auth0 tenant domain without scheme, e.g. `your-tenant.eu.auth0.com` (same as `auth0-domain`) |
| `AUTH0_AUDIENCE` | Identifier of the Auth0 API (same as `auth0-api-audience`) |
| `AUTH0_DOCS_CLIENT_ID` | Optional: client id of the Auth0 application the API docs sign in with (see "Signing in to the API docs") |
| `AUTH0_MANAGEMENT_DOMAIN`, `AUTH0_MANAGEMENT_CLIENT_ID`, `AUTH0_MANAGEMENT_CLIENT_SECRET` | The tenant's own domain (not a custom one), and a machine-to-machine client that may only delete users (`delete:users`), for deleting accounts. Without them, `DELETE /me` answers 503 and deletes nothing |
| `STORAGE_ACCOUNT_NAME` | Storage account holding the drawings |
| `STORAGE_CONTAINER_NAME` | Blob container for the drawings |
| `FUNCTION_APP_CLIENT_ID` | Client id of the Function App's user-assigned managed identity, which needs **Storage Blob Data Contributor** on the container |

Without the two Auth0 settings every route except `/health` and the docs
answers `503 Authentication is not configured`.

### Planned: test infrastructure for pull requests

Once a test Function App and test database exist, pull requests should deploy
to them instead of only validating:

- `azure-functions-deployment.yml` also runs on pull requests touching
  `backend/`. A separate job migrates the test database and deploys to the test
  Function App, using the Key Vault secrets `function-app-name-test` and
  `database-url-test`. Like production, it runs one deployment at a time.
- `azure-swa-deployment.yml` builds pull request previews against the test API
  (Key Vault secret `api-custom-domain-test`) instead of the production one.

### Running the checks locally

```sh
# frontend
cd frontend && dart format --output=none --set-exit-if-changed lib test tool && flutter analyze && flutter test

# API models (needs Java 11 or later and Flutter's dart)
frontend/tool/openapi/generate.sh && git status --short frontend/lib/backend/api

# backend
cd backend && uv sync --locked && uv run ruff format --check && uv run ruff check && uv run python -m unittest discover -s tests

# migrations (needs a PostgreSQL in DATABASE_URL)
cd backend && uv run alembic upgrade head && uv run alembic check
```

The backend's randomness (gacha pulls, the setup, test prompts, server codes,
hurry times and every new ID) comes from `app.randomness`: the system's in
the game, and seeded from each test's name in the tests (`SeededTestCase`
in `backend/tests/helpers.py`, which every test case derives from). So a test
gets the same pulls, IDs and chance on every run, whatever runs before it.
Nothing but the tests can seed it. A test that needs something from random
state (a basic character, a challenger by someone else) takes it with
`self.first(items, what)`, which fails saying what was missing.

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE).
