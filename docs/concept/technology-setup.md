---
share: true
repo:
  repo: game-drawing-duel
  branch: feature/docs
title: technology-setup
category: concept
---
- Frontend: TypeScript - React -  Vite?, Expo (App?), Flutter?? - Static Web App?
	- Web app first
	- Then pivot towards native app?
- Backend: Python - FastAPI - Function App (Flex Consumption Plan)
	- SQLModel + Alembic
- Database: PostgreSQL - Supabase
- Files: Blobs - CDN? 

Phones play upright: the screens are laid out for portrait, so a phone held sideways (shorter side under 600 px) shows "Turn your phone upright" over the game, which stays as it was underneath. A browser tab can't lock the rotation; the installed web app is locked to portrait by its manifest, and the Android app locks phones itself. Tablets and computers can be used either way. Landscape on phones is a later idea (#503).


Mockup (PR preview sites): the app can run without a backend, with everything in memory. The other players are sample data on canned demo days, not a simulation, so the game rules live only in the backend and the shared rules. A "Start on day 8" option on the sign-up screen jumps straight to the Monday after a first week, with its ranking, its weekly hero (a ★★★ hero), the Arena open with the rest of week 0's challengers (its friends' votes made up, the same every time; it crowns its winners and opens the Arena banner on day 15), win rates, a boost balance of +1 ★ from Sunday, day 7 (the demo challengers only win the fights of the ones drawn on days 2, 6, 10…, so the heroes win about three in four) and a trophy to accept on the notification board (you always lead the Addict streak there), and the two characters you sent into Sunday's fight resting: your rarest one for a few days, a basic one until the next day. "Start on day 15" goes two weeks on, to the Monday of the third week: the first Arena decided, its winners on the Arena banner, and week 0's campaign world open. "Start on day 22" goes one more week on, to the Monday of the fourth week: the second Arena decided, weeks 0 and 1's campaign worlds open, and the Trading Post open with week 0's cards, today's pack to open (packs wait 5 days there too), the calls to arms of week 0's heroes and the album. "Start on season 2" goes on to day 50, the Monday of week 7 and season 2's first day, with season 2's themes and season 1's recap (your drawings of the season, with made-up ones on the days you skipped, made-up boosts, a friend who hurried you with a few messages, and made-up season totals). The hub's **Christmas** button, next to **Next day**, starts the next day as the first of the four Christmas days (see [Themes](./themes.md)), with their prompts and decorations, whatever the date: the decorations follow their challengers up to their fights, so tap **Next day** to see the later steps. In the shipped app, players with the `manage:servers` permission can try the mockup too: "Try the mockup" in the app bar's Admin menu opens a fresh demo game over the real one, under a bar to exit it; nothing of it is kept.

Web startup: until Flutter draws its first frame, the page shows the app icon and a loading circle on the theme's background. When the browser drops Flutter's WebGL context while the app is in the background (Android does this), and the context doesn't come back within a second of the app being visible again, the page reloads by itself (at most once every 10 seconds), so the app never stays black. A drawing in progress is lost then. Chrome on Android may report a pen as not pressed for its first moves after it touches down lightly, which Flutter's web engine takes as the pen let go: a script that runs before Flutter makes those moves read as the pen touching, from the pen's `pointerdown` to its `pointerup`, so the stroke goes on. Safari on iPad may take an Apple Pencil stroke drawn quickly after another for one of its own gestures (double-tap zoom, Scribble, text selection), so it never reaches the page: a second script, also before Flutter, sets `touch-action: none` with no callout or text selection on the page and cancels the browser's default for the Pencil's touches. Flutter still gets the Pencil through pointer events, and fingers are left as they are.

New day: the app remembers the date (UTC, as the game's days) it was loaded on. When it's shown again or gets the focus on another date, a popup says "A new day has started: the app has changed since you last opened it and will be reloaded"; its only button, OK, reloads the page, which also brings the current version of the app. An app left on screen checks once at midnight UTC, with a single timer instead of regular checks. The popup waits while a drawing screen is open or something is being sent. It shows in every kind of session, speed mode and test sessions too, though their days don't follow the date. In the Android app, which has no page to reload, the popup says "The game will be loaded again", and OK starts the game over with a new session; a new version of the app has to be installed.

Android: the same Flutter app, `com.luvdav.drawing`. For now it's a test build, an APK built by hand in GitHub Actions ("Android test APK") to install on a phone, of the real game or the mockup. Releases for Google Play are built and published by a second workflow ("Android release"), also started by hand and only after an approval; the app isn't on Google Play yet (see [the release guide](https://github.com/davidzenisu/iac-tf/blob/main/docs/android-release.md)). Signing in opens the Auth0 login in a browser tab and returns to the app, through a link with the app's own scheme (`com.luvdav.drawing`). The app keeps the tokens encrypted on the phone and renews them, so you stay signed in for up to a year, or until you stay away for 30 days. The whole app stays above Android's navigation bar, with the theme's background behind it. Sound works as on the web, through a native sound engine; in the background, the app is silent and the music waits. The sound settings, the drawings and small answers of the API are kept in the app's storage; signing out deletes them, except the sound settings. Drawings are shared through the phone's share sheet instead of downloaded, and prompts for the game content are picked as a CSV file with the phone's file picker. An installed app can be older than the backend, so it sends its version with every request. When it's older than the lowest version the backend still supports, "Update the game" covers the whole app, with a button to Google Play. That lowest version is only raised for changes that would break older apps, so old versions work as long as possible.

Development directories:
- docs
- frontend
- backend
- database?

Architecture

```mermaid
flowchart TD
  Frontend -->
  Backend -->
  Database & Blob
```

Terraform infrastructure:
- Static Web App (Frontend, Static Flutter Deployment)
- Function App (Consumption Flex, Python, ASGI, Authentication)
- 2x Storage Accounts (One for Function App, one for blob storage)
- Supabase Account