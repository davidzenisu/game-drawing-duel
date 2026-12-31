# frontend

## Auth0

The web app reads `AUTH0_DOMAIN`, `AUTH0_CLIENT_ID`, `AUTH0_AUDIENCE` and
`API_URL` at build time from `config/config.json` using Flutter's
`--dart-define-from-file` option. Start local development by creating the
ignored config file from the example:

```sh
cp config/config.json.example config/config.json
```

Replace the example values with your Auth0 domain, client ID and the identifier
of the Auth0 API (the audience the backend accepts), then run the VS Code
**Flutter: Frontend (Codespaces)** launch configuration or start Flutter with
`flutter run -d chrome --web-port 7357 --dart-define-from-file=config/config.json`.
`API_URL` is the API base URL; the example uses the local Functions host at
`http://localhost:7071`.

Signing in redirects to Auth0. Back in the app, `GET /me` decides whether the
player still has to finish the signup (pick a first name, prefilled from the
social login) or is ready to play. Every API call carries the Auth0 access
token for `AUTH0_AUDIENCE`. Signing out (app bar, or "Use a different account"
on the signup) logs out of Auth0 and returns to the app.

Register `http://localhost:7357` in the Auth0 application's **Allowed Callback
URLs**, **Allowed Logout URLs**, and **Allowed Web Origins**. Add the production
origin to the same settings.

The Azure Static Web Apps workflow reads these values from Key Vault
(`auth0-domain`, `auth0-client-id`, `auth0-api-audience`, `api-custom-domain`),
writes a temporary JSON defines file, and passes it to the release build. These
values are included in the client-side app, so they are not secrets.

## API models

The app reads the API's answers through Dart models generated from the API's
OpenAPI schema (`backend/openapi.json`), in `lib/backend/api/` (import it with a prefix, `as
api`: some names are the game's too). `ApiGameSession` turns them into the
game's own types (one file per feature in `lib/backend/api_game_session/`), and the fake API its tests run against
(`test/backend/fakes.dart`) answers with them too. So a field the API renames,
removes or changes the type of breaks the build instead of failing at runtime.

After changing the API, write its schema again (in `backend/`), then generate
the models again, and commit both:

```sh
uv run python -m app.openapi   # in backend/: writes openapi.json
tool/openapi/generate.sh       # in frontend/: writes lib/backend/api/
```

The generator needs Java 11 or later and Flutter's `dart`. It runs
[openapi-generator](https://openapi-generator.tech)'s `dart` target at a pinned
version, models only, with templates cut down to what the app uses in
`tool/openapi/templates/`. A backend test fails when `openapi.json` is out of
date, and the **API models** check in CI when the committed models are.

## Mockup gameplay loop

The app can run an offline mockup of the gameplay loop described in
`docs/concept`: account creation, server creation/join, the initial drawing
setup, gacha pulls with duplicate upgrades, and the daily loop. Every challenger
goes through four days, and each day every player works on a different stage:

1. choose a player for the day's description and write their challenger title,
2. draw a challenger from a prompt another player wrote the day before,
3. spread boost stars across a few of the challengers drawn the day before,
4. pick up to four fighters against a challenger drawn two days before.

Everything happens in memory within a single session, and no backend, database
or Auth0 is used. The other players are sample data on canned demo days, not a
simulation. "Start on day 8" on the sign-up screen jumps straight to the Monday
after a first week, with its ranking, weekly hero and win rates.

Every pull request that changes the frontend gets a preview site running the
mockup, so UI changes can be tried and screenshotted before they are merged.

Enable it with the `MOCKUP_GAMEPLAY` feature flag, either in
`config/config.json` (`"MOCKUP_GAMEPLAY": true`) or directly:

```sh
flutter run -d chrome --dart-define=MOCKUP_GAMEPLAY=true
```

The flag defaults to `false`, so regular builds start the real app.

In the real app, players with the `manage:servers` permission (`GET /me`
reports `can_manage_servers`) get "Try the mockup" in the app bar's Admin menu
(`lib/game/widgets/admin_menu.dart`), with the game content and sending gifts.
It opens a fresh mockup game over the real app,
under a bar with an Exit button; nothing of it is kept once they leave
(`lib/mockup/mockup_shell.dart`).

### Code layout

- `lib/game/`: everything the game needs regardless of where it is played.
  - `rules/`: the game rules (setup plan, gacha rates and pity, upgrade paths,
    daily loop, themes).
  - `screens/` and `widgets/`: the UI.
  - `game_session.dart`: the `GameSession` interface the screens use. State is
    read synchronously; actions return futures so a backend can implement it.
- `lib/mockup/`: `MockGameSession`, the in-memory implementation behind the
  mockup, with simulated players.
- `lib/backend/`: `ApiGameSession`, the implementation backed by the API and
  Auth0. Signing in, signing up and servers (create, join, lobby) work; the
  rest of the game follows step by step and reports that it isn't available
  yet.
- `lib/theme/palette.dart`: the shared colour palette.

## Android

`android/` is the Android app, `com.luvdav.drawing`.

What the browser does on the web, `lib/platform/` does itself there: sound plays
through [SoLoud](https://pub.dev/packages/flutter_soloud) (`soloud_engine.dart`),
and the settings, drawings and small answers of the API are files in the app's
storage (`device_files.dart`). `prepareDevice()` sets both up before the app
runs. Tests don't call it, so there nothing plays and nothing is kept. Drawings
go to the phone's share sheet instead of the browser's downloads
(`download_device.dart`).

The **Android test APK** workflow builds an APK, by hand only: **Actions** →
**Android test APK** → **Run workflow**, then download it from the run's
artifacts (a zip with the APK in it, kept for 30 days). On the phone, open the
APK and allow installing from that source. It's the real game, against the real
backend; with **mockup**, it's the offline one. Both are the same app to
Android: one installs over the other.

On `main`, it signs with one test key, so a new APK installs over an older one.
Terraform creates the key (`android = true` for the app in the infrastructure
repository, `iac-tf`) and keeps it in the app's Key Vault as
`android-test-keystore`. It isn't for the Play Store: the **Android release**
workflow builds and publishes those versions, with another key (see
the [release guide](https://github.com/davidzenisu/iac-tf/blob/main/docs/android-release.md)). On other branches, Azure
doesn't let the workflow in: only the mockup can be built, and it gets a one-time
key. Then the app has to be uninstalled before another APK is installed.

Google Play's pictures of the game, in `android/fastlane/metadata/`, are taken
from the mockup with drawings made for them (`test/tool/store_artist.dart`).
After a change that shows on them, take them again on a Linux computer:

```bash
flutter test test/tool/store_images_test.dart --dart-define=SAVE_STORE_IMAGES=true
```

Signing in (`lib/backend/auth0_android_auth_client.dart`) opens Auth0's login in
a browser tab and comes back through `https://<AUTH0_DOMAIN>/android/com.luvdav.drawing/callback`.
Android only hands that link to an app signed with a key whose fingerprint Auth0
knows (`sha256_cert_fingerprints` in `iac-tf`), so signing in doesn't work in an
APK signed with another key, e.g. your debug key. The app has its own Auth0
client; its id is in the Key Vault as `auth0-android-client-id`.

To build it locally (needs the Android SDK and Java 17 or later):

```sh
flutter build apk --release --dart-define=MOCKUP_GAMEPLAY=true
```
