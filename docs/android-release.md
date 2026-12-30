# Releasing the Android app on Google Play

The app is `com.luvdav.drawing`. The **Android release** workflow
(`.github/workflows/android-release.yml`) builds it and publishes it with
[fastlane](https://fastlane.tools). This page has the steps that only work by
hand, in order, then the everyday releases. The work is tracked in the "Release
the Android app on Google Play" issue.

## How it fits together

| What | Where | Made by |
| --- | --- | --- |
| App signing key: signs what players install | At Google (Play App Signing) | Google, when the app is created |
| Upload key: proves that a bundle is ours | Key Vault `kvr-drawingduel-…`, secret `android-upload-keystore` | Terraform (`iac-tf`) |
| Test key: signs the "Android test APK" builds | The app's other Key Vault, `android-test-keystore` | Terraform (`iac-tf`) |
| Azure access: reads the release Key Vault | Identity `id-drawing-duel-release` | Terraform (`iac-tf`) |
| Google access: publishes the app | Service account `github-game-drawing-duel` | Terraform (`iac-tf`) |
| Approval before each run | GitHub environment `release` | `.github/scripts/setup_android_release.sh` |
| Lanes, store texts and images | `frontend/android/fastlane/` | This repository |

Azure and Google only let jobs of the GitHub environment `release` in, with
federated credentials: there's no key file or password to keep or renew. Nobody
needs the upload key on their own computer. The release Key Vault is apart from
the app's own because every pull request's workflows can read that one.

`fastlane init` and `fastlane supply init` aren't needed: the files they would
create are in the repository already.

## First release

Steps marked 👤 only work by hand, in a browser.

### 1. Before you start 👤

- **Developer account**: identity, address, phone number and email verified
  (Play Console → **Settings** → **Developer account**).
- **Personal or organisation?** A personal account created after 13 November
  2023 has to run a closed test with at least **12 testers for 14 days in a row**
  before it may publish to everyone. Organisation accounts don't, but need a
  D-U-N-S number. See
  [Google's page](https://support.google.com/googleplay/android-developer/answer/14151465).
- **App id**: `com.luvdav.drawing` can never change once it's uploaded.
- **Address**: Google shows a developer's contact details on the store page.
  Check which of yours it will show before publishing.

### 2. Create the keys and access

Merge the `iac-tf` change that sets `release = true` for `drawing-duel`. The
Terraform workflow creates everything marked `iac-tf` above. `play_access` is
still `"none"`: Google refuses access to an app that doesn't exist yet.

### 3. Set up the GitHub environment

With the Azure CLI and the GitHub CLI signed in on your computer:

```sh
.github/scripts/setup_android_release.sh
```

It creates the environment `release`, usable from `main` only, with you as the
one to approve each run, and stores the identity's id and the Key Vault's name
in it. Run it again any time; it changes nothing that's right already.

### 4. Build the first bundle

**Actions** → **Android release** → **Run workflow** on `main`, with **build
only**. Approve the run, then download the bundle (`.aab`, in a zip) from its
artifacts.

### 5. Create the app and upload it 👤

Google has no API for creating an app, and its first bundle has to be uploaded
in the browser too.

1. [Play Console](https://play.google.com/console) → **Create app**: name
   "Drawing Duel", default language English (United States), **Game**, **Free**.
   A free app can't become a paid one later.
2. **Test and release** → **Testing** → **Internal testing** → **Create new
   release**. For signing, keep the **Google-generated key**.
3. Upload the `.aab`, save, and add yourself to a list of testers.
4. Note the number in the page's address, `…/app/<number>/…`: that's what Google
   calls the app until it's first published.
5. Open the app signing page (in the release's app integrity settings; the menu
   has moved a few times) and copy the **SHA-256** fingerprint of the **app
   signing key certificate**. Not the upload key's.

### 6. Give the workflow access and let the app sign in

In `iac-tf`:

1. Update the Google Play provider to 0.7.2 or later, which knows both names of
   an app (number and package name):
   `terraform init -upgrade`, then commit `.terraform.lock.hcl`.
2. In `production.tfvars`, for `game-drawing-duel` in `android_apps`:

   ```hcl
   play_access = "release"
   play_app_id = "<number from step 5>"
   ```

3. For `drawing-duel` in `fullstack_apps`, add the app signing key's fingerprint
   to `sha256_cert_fingerprints`, **next to** the test key's. Without it, signing
   in never returns to the app installed from Google Play.

Once applied, run the workflow with **check access**. New access can take a
while to work; if it's refused, try again later.

### 7. Try it from Google Play

Uninstall the test APK first: it's signed with another key, so Android won't
replace it. Install through the internal test's link, then check signing in,
staying signed in after a restart, drawing, sound, and sharing a drawing.

### 8. Fill in the store page and the declarations 👤

Upload the texts and the icon with **store listing**. They're in
`frontend/android/fastlane/metadata/android/en-US/`. What's still missing there:

| File | Needs |
| --- | --- |
| `images/featureGraphic.png` | 1024 × 500, no transparency |
| `images/phoneScreenshots/1.png`, `2.png`… | At least 2, better 4 or more: portrait 1080 × 1920, no transparency |
| `images/sevenInchScreenshots/`, `images/tenInchScreenshots/` | Optional, for tablets |

Then **Policy** → **App content**. Answers that fit the app as it is now; check
them against the app before sending:

| Declaration | Answer |
| --- | --- |
| Privacy policy | The public page (see "What has to be ready") |
| Ads | No |
| App access | Everything needs a sign-in: give Google an account that works without a second factor, and a server to look at (a server only starts with 5 players) |
| Content rating | A game in which users interact and share content they make (drawings, messages). No real money, no gambling. The summons are random but only cost what's earned by playing |
| Target audience | Not for children: 13 and up at the very least, which keeps the Families policy out. Drawings from other players make 16 and up the safer choice |
| Data safety | See below |
| Government, finance, health, news | No |

**Data safety**: everything is encrypted on its way, nothing is sold or used for
ads. Collected, for the app to work and for accounts:

| Data | Why |
| --- | --- |
| Name, email address, user id | Signing in (Auth0) and the name shown to others |
| Other content made by users | Drawings, titles, prompts, ideas and comments |
| In-app messages | The short messages sent with a hurry |
| App interactions | The game itself: fights, votes, summons, trades |

Deleting the account needs a way in the app and a web address (#55).

Images uploaded with **store listing** replace those made in the Play Console:
change them in the repository.

### 9. Closed test, then everyone 👤

1. Set up the closed test's countries and testers in the Play Console, then run
   **promote to closed testing**. Google reviews it first.
2. Personal account: keep at least 12 testers opted in for 14 days in a row, who
   open the app now and then. Two servers of 6 friends would do. Then apply for
   production access on the console's dashboard, with what the testers said.
3. Choose the production countries. Then run **promote to production** with a
   rollout of 0.2, watch **Android vitals**, and raise it with **change
   production rollout**.
4. Once published, remove `play_app_id` in `iac-tf`: Google now goes by the
   package name.

## What has to be ready before publishing

- [ ] A public **privacy policy**, linked in the Play Console and in the app.
      Draft: [privacy-policy-draft.md](privacy-policy-draft.md) (#426).
- [ ] **Deleting your account**, in the app and from a web page (#55).
- [ ] **Reporting content and blocking players**, and accepting terms of use
      before drawing: Google asks for them in apps with content made by users
      (#707).
- [ ] **Old versions**: the web app is always the latest, an installed app isn't.
      The API has to keep working for old versions, or tell them to update (#708).
- [ ] The Android app doesn't sell anything or link to the web shop (#424).

## Everyday releases

Run **Android release** on `main` and approve it:

| Choice | What it does |
| --- | --- |
| build only | Builds the signed bundle and keeps it as an artifact for 90 days |
| internal testing | Builds, then publishes to the internal testers within minutes |
| promote to closed testing | Moves the internal build on, without building again |
| promote to production | Moves the closed test's build to a share of the players (**rollout**) |
| change production rollout | Changes that share; 1 is everyone |
| store listing | Uploads the store texts and images |
| check access | Only checks that Google lets the workflow in |

Until the app is first published, Google may answer "Only releases with status
draft may be created on draft app". Then tick **draft**, and send the release off
in the Play Console.

The version name comes from `frontend/pubspec.yaml`, the build number is the
workflow's run number, and the release notes are the latest version's in
`CHANGELOG.md`, shortened to Google's 500 characters.

## When something goes wrong

- **A bad release**: halt the rollout in the Play Console, then release a fixed
  version. Players can't go back to an older one.
- **The upload key leaked or is lost**: raise `value_wo_version` of
  `android_upload_keystore` in `iac-tf`. Then the account owner asks for an
  upload key reset on the app signing page, with the new certificate:

  ```sh
  az keyvault secret show --vault-name <release vault> --name android-upload-keystore \
    --query value -o tsv | base64 --decode > upload.keystore
  keytool -exportcert -rfc -keystore upload.keystore -storepass android \
    -alias upload -file upload_certificate.pem
  rm upload.keystore
  ```

  This needs the role Key Vault Secrets User on the release vault. Players notice
  nothing: the app signing key stays the same.
- **Signing in opens the browser and stays there**: the app signing key's
  fingerprint is missing in Auth0 (step 6).
- **"Package not found"**: no bundle was uploaded by hand yet (step 5), or
  `play_access` is still `"none"`.
- **"Version code has already been used"**: start a new run instead of re-running
  an old one.

## Every year

Google raises the Android version apps have to target, usually by the end of
August; since 31 August 2026 it's Android 16 (API level 36). The app takes it from
Flutter (`flutter.targetSdkVersion`, 36 in Flutter 3.44), so updating Flutter in
time is enough.
