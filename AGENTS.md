# Working on this repository

## Concept docs

The game's concept docs live in `docs/concept/` (published from an
Obsidian vault: keep each file's front matter as it is).

- Whenever a change affects something a concept doc describes (rules,
  numbers, screens, flows, speed mode, the mockup…), update the doc in
  the same pull request as the code change.
- Describe what's built, in the docs' own style; leave sections marked
  as concepts or open ideas alone unless the change settles them.

## Release notes

`CHANGELOG.md` at the root holds the release notes; the app bundles the
same file and shows it under **What's new** in the account menu.

- Until a release mechanism is set up, every pull request that changes
  something players notice is a version of its own: it adds a new version
  at the top, with its changes in players' words under Added, Changed,
  Removed or Fixed. Never add to an existing version.
- Versions follow semantic versioning: minor (0.11.0 → 0.12.0) when the
  pull request adds or changes something, patch (0.12.0 → 0.12.1) when it
  only fixes. Date it with the day it's opened (UTC), and update the date
  if it's merged on a later day.
- If another version lands on main first, take the next number above it
  when bringing main in.
- A pull request players don't notice (internal changes, tests, docs only)
  adds no version.
- Keep the versions in `frontend/pubspec.yaml`, `backend/pyproject.toml`
  (and `backend/uv.lock`, via `uv lock`), `backend/app/main.py` (and
  `backend/openapi.json`, via `uv run python -m app.openapi`) equal to the
  latest one; tests check it.

## Formatting

Every source file is formatted, and CI fails a pull request that leaves
one unformatted. Format what you change before committing:

- Frontend: `dart format lib test tool` in `frontend/` (width 100, from
  `analysis_options.yaml`; run `flutter pub get` first, or it falls back
  to 80), then `flutter analyze`: an `if` that formatting splits over two
  lines needs braces (`dart fix --apply` adds them).
- Backend: `uv run ruff format` in `backend/` (line length 88, from
  `pyproject.toml`), then `uv run ruff check`.
- Other Python (`.github/scripts/`, `frontend/tool/`): `ruff format` too.
- Since the tree is already formatted, the formatter should only touch
  the files you changed. If it touches others, leave them out of the
  commit and say so.

## Changing the API

The web app is deployed together with the backend, but an installed Android
app stays on its version until the player updates it. So a change to the API
must not break the apps already out there:

- Fine: new paths, new optional parameters or body fields, new fields in an
  answer.
- Breaking: removing or renaming a path, a parameter or a field in an answer,
  changing its type or meaning, making something required, or answering with a
  value older apps can't read (e.g. a new phase or kind they match on).
- Prefer adding the new next to the old, and leave the old in place.
- If a change has to break older apps, raise `LOWEST_SUPPORTED` in
  `backend/app/app_version.py` to the version of that pull request, and say so
  in it: older apps then only show "Update the game". Once the game is on
  Google Play, ask the user first, as the new version has to be available there
  before the backend goes live.

## Backend tests

Most of the backend tests' time goes into playing the game's days through
the API, so what several tests start with is played once and copied:

- Get to a point of the game with the helpers that share it (`setUp`,
  `go_to_day`, `to_the_first_world`…), before the test does anything else.
- Put a new start several tests share in a method, and call it with
  `self.play_once(...)` (`backend/tests/helpers.py`, which has its rules).
- Share helpers through a base class without tests (`TradingPostTestCase`):
  a subclass of a class with tests runs those again.
- CI lists the 20 slowest tests at the end of the backend's Test step;
  check that new ones don't stand out.

## GitHub issues

Every change, bugfix or feature, is tracked by a GitHub issue.

- Before starting a change that has no issue yet, create one: what's wrong
  or wanted, how it works today (with the code it touches), a proposal, the
  open questions and the scope (backend, frontend, docs, release notes).
  Player reports keep their wording, translated to English if needed.
- Label every issue with the repository's existing labels, never new ones:
  one kind (`bug` or `enhancement`) and the parts it touches (`frontend`,
  `backend`, `database`, `storage`, `infra`, `ci-cd`, `testing`,
  `performance`, `security`, `privacy`, `observability`, `tech-debt`).
- A request that belongs to an existing issue goes into that issue instead
  of a new one.
- Give every issue a milestone: the week it's planned for. Milestones are
  weekly, named after the ISO week (`2026-CW50`, from `date -u +%G-CW%V`)
  and due on its Sunday. A new issue gets the current week's milestone,
  unless the user plans it for a later week. If the week's milestone
  doesn't exist yet, create it. Pull requests get none.

### Issue flow

Issues move through GitHub's built-in issue statuses: Backlog, Todo,
In progress, In review, then closed as Done (or Not planned, Duplicate).
The repository's board groups issues by these statuses.

Set the status through the REST API, by its name (GraphQL isn't
available from every session; the numeric id is refused):

```bash
gh api repos/davidzenisu/game-drawing-duel/issues/N -X PATCH -f 'status=In review'
```

The response's `status` field shows the new one; read the current one
with `gh api repos/davidzenisu/game-drawing-duel/issues/N -q .status`.

1. **Check the issue.** A new issue starts in **Backlog**. Read it, ask the
   user its open questions, and write the answers into the issue. Once none
   is left, set its status to **Todo**. If the user says to start on it
   right away, go straight to step 2.
2. **Start once the user says so.** Set its status to **In progress** and
   move it to the current week's milestone if it's in another one, then
   work on it on its own branch.
3. **Open a pull request when done, always**, without being asked, and set
   the issue's status to **In review**. The pull request
   references its issue with "Part of #N", never a keyword that closes the
   issue on merge ("Closes", "Fixes", "Resolves").
   Then post a breakdown of the pull request as a comment on its issue:
   the lines changed per part (backend code, migrations, frontend code,
   tests, docs and release notes) with the files behind them, what each
   part does, and where to start reading. Post a new one when later pushes
   change it noticeably.
4. **Watch the CI** of the pull request until it's green, fixing what
   fails, then send the user the link to its Azure Static Web Apps preview
   environment (the deployment comment on the pull request).
5. **Close the issue only when the user says so** in the chat, as **Done**
   (or **Not planned** or **Duplicate** if that's what the user says).
