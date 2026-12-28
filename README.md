# SwipeNext

Swipe to discover and track movies, web series, documentaries and anime.
Flutter + Material 3, dark theme, Android.

| Sign in | Discover | Saved | Profile |
|---|---|---|---|
| <img src="docs/screenshots/sign-in.png" width="200" alt="Sign-in screen"> | <img src="docs/screenshots/discover.png" width="200" alt="Discover: one title per card, with swipe buttons"> | <img src="docs/screenshots/saved.png" width="200" alt="Saved: the watchlist grid"> | <img src="docs/screenshots/profile.png" width="200" alt="Profile: taste profile and settings"> |

The pictures show the built-in demo catalogue, which draws its own cards. With
a TMDB key or the catalogue proxy, cards show posters and titles get a
"Where to watch" list.

It runs fully offline out of the box: a built-in catalogue of 45 titles and a
local demo Google account are used until you add a TMDB key and Firebase.

## Run

```bash
flutter pub get
flutter run                 # offline demo catalogue + demo sign-in
flutter analyze
flutter test
```

Built and checked with Flutter 3.50 / Dart 3.14. This Flutter version ships
Material in the `material_ui` package, so widgets are imported from
`package:material_ui/material_ui.dart`.

To try a debug build that has Firebase configured on an emulator with no
Google account, add `--dart-define=DEMO_SIGN_IN=true`: it uses the demo
account instead of Google sign-in. Release builds ignore it.

### Live data from TMDB

Copy `secrets.example.json` to `secrets.json` (ignored by git), put your TMDB
v3 API key in it, then pass the file to any run or build:

```bash
flutter run --dart-define-from-file=secrets.json
```

The key is compiled into the app, so treat it as public once you ship: anyone
can extract it from the APK.

If a request fails, the app quietly falls back to the offline catalogue. The
source in use is shown at the bottom of the Profile tab.

### Real Google Sign-In

1. Create a Firebase project and add an Android app with the id
   `io.github.kailashw.swipenext`.
2. Add the SHA-1 and SHA-256 of every key that signs a build you install:
   the debug key, the upload key, and later the Play app signing key.
3. In Firebase Authentication, enable the Google provider **before**
   downloading the config, so it includes the web client id sign-in needs.
4. Download `google-services.json` into `android/app/`. It is ignored by git;
   the Gradle plugin is applied automatically when the file is present.

Without the file, debug builds sign in a local demo account and show "Running
in local demo mode". Release builds have no demo account: without Firebase, or
when Google sign-in fails, the app shows an error and stays signed out.

## Release signing

1. Create an upload keystore once, outside this repo, and back it up:

   ```bash
   keytool -genkey -v -keystore ~/keys/swipenext-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

2. Copy `android/key.properties.example` to `android/key.properties` and fill
   in the path and passwords. That file and any `.jks` are ignored by git.
3. Build: `flutter build apk --release --obfuscate --split-debug-info=build/symbols`
4. Release builds send crashes to Firebase Crashlytics. Because the build is
   obfuscated, upload its symbols after each build so reports are readable
   (needs the Firebase CLI, signed in):

   ```bash
   firebase crashlytics:symbols:upload --app=FIREBASE_ANDROID_APP_ID build/symbols
   ```

   The app ID is `mobilesdk_app_id` in `android/app/google-services.json`.
   Debug and profile builds, and builds without that file, report nothing.

Without `key.properties` a release build is signed with the debug key so it
still runs locally. Never distribute a build signed that way.

## Catalogue proxy

`proxy/` is a Cloudflare Worker that sits between the app and TMDB and holds
the TMDB key as an encrypted secret, so a release build carries no key. It
forwards only `discover/movie`, `discover/tv`, `movie/{id}`, `tv/{id}` and
`{movie|tv}/{id}/watch/providers`, with the parameters the app uses, each
checked. Responses are cached for an
hour. One IP address gets at most 300 requests a minute, counted by a Durable
Object (`RateLimiter`); a counter in the Worker's own memory does not work,
because each request can run in a fresh copy.

```bash
cd proxy
npx wrangler login
npx wrangler secret put TMDB_API_KEY
npx wrangler deploy
npm test
```

Build the app against it with `API_PROXY_BASE_URL` set to the Worker's
address and **without** `TMDB_API_KEY`: a key passed to the build is compiled
in even when the proxy is used. With neither set, the app uses the built-in
demo catalogue.

### Books deck (switched off by default)

A second deck, Books, sits behind a switch and is off in every normal build.
While it is off the app shows films and series only, exactly as before.

- **Turn it on for everyone:** add `"books_enabled": true` to the remote
  config file. **For one test build:** `--dart-define=BOOKS_DECK=true`.
- **Where books come from:** Open Library, through the proxy's `/books`
  routes (search by one subject, a work's description, a cover picture).
  Open Library is slow, so the proxy keeps its answers in a Workers KV store
  (binding `BOOKS` in `proxy/wrangler.toml`) and serves repeats from there.
  The app never calls Open Library itself. Without `API_PROXY_BASE_URL` it
  uses a small set of built-in public-domain books.
- **On the phone:** a page of books is kept for a day and a description for a
  month (`catalog_cache` table, database version 3). Descriptions are only
  fetched when a book is opened.
- **Kept apart from films:** books have their own filters, their own ranking
  (`BookRecommendationEngine`) and their own half of the Saved tab. Film
  swipes never influence book suggestions, or the other way round. Books are
  not part of shared lists or the home screen widget.

The proxy keeps the key secret. It does not yet check that a request comes
from the genuine app (that is Firebase App Check), so anyone who learns its
address can make the same few kinds of request through it.

## Where to watch

A title's info sheet lists the services it is on in the device's country
(stream, free, rent, buy). It is looked up only when a title is opened, never
while swiping, and each answer is kept on the phone for a week. The data is
TMDB's watch-provider data, which comes from JustWatch and is credited in the
sheet. Tapping a service opens TMDB's page for the title, which has the links.

## Sharing and the home screen widget

- **Share a watchlist** (Saved tab, share icon): a link, a QR code of the same
  link, or a 1080 × 1920 picture. All three are made on the phone. The link is
  `https://kailashw.github.io/swipenext/list.html#v=1&i=…` and carries TMDB ids
  only, at most 40. That page (`docs/list.html`) hands over to the app with
  `swipenext://list?…`; the app validates the link and shows an import sheet.
  Titles from the built-in demo catalogue have no TMDB id and cannot be linked.
- **Pick for Tonight widget** (Android): shows one of the seven newest
  watchlist titles and moves to the next each day without the app running.
  There is no iOS widget; this project has no iOS target.

## Gestures

| Gesture | Action | Effect |
| --- | --- | --- |
| Swipe right | Watched | Optional 👍 / 😐 / 👎 pill for 1.5 s |
| Swipe left | Not interested | Hidden for good, lowers similar titles |
| Swipe up | Skip for now | Returns after 21 days with a "Skipped earlier" badge |
| Double tap | Save | Goes to the Watchlist |

The buttons under the stack do the same, plus Undo.

## Ranking

`lib/data/recommendation_engine.dart` scores every unswiped title on device:

- `+3` per genre, language or type shared with a loved or saved title
- `+1` per genre, language or type shared with an unrated watched title
- `-2` when the primary genre matches a "not interested" title
- `0` for snoozed titles
- a small boost for the genres, languages and types picked in Profile, then public rating as a tie-break

## Layout

```
lib/
  main.dart
  core/      theme, router, providers, toast, region languages, genres, mock catalogue
  data/      models, local_db (sqflite), repositories (TMDB, mock), auth, scorer
  features/  auth, onboarding (preference editor), shell, discover, saved, profile
test/
  recommendation_engine_test.dart   scoring rules
  app_flow_test.dart                sign-in → first-use guide → gestures → saved → profile
```

## Notes

- The offline catalogue has no poster images, so cards show a gradient with the
  title. Posters appear once a TMDB key is set.
