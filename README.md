# SwipeNext

Swipe to discover and track movies, web series, documentaries and anime.
A second deck, Books, is built in and switched off by default.
Flutter + Material 3, dark theme, Android.

### Films

| Sign in | First-use guide | Discover | Saved | Profile |
|---|---|---|---|---|
| <img src="docs/screenshots/sign-in.png" width="160" alt="Sign-in screen with one button, Continue with Google"> | <img src="docs/screenshots/guide.png" width="160" alt="Guide over the first card: swipe right for Watched, left for Not interested, up for Later, double tap to Save"> | <img src="docs/screenshots/discover.png" width="160" alt="Discover: one title per card, filter chips above, five buttons below"> | <img src="docs/screenshots/saved.png" width="160" alt="Saved: the watchlist as a grid, with a Watched list beside it"> | <img src="docs/screenshots/profile.png" width="160" alt="Profile: counts of watched and saved titles, top genre and preferences"> |

### Books (when switched on)

| First-use guide | Discover | Details | Saved | Profile |
|---|---|---|---|---|
| <img src="docs/screenshots/books-guide.png" width="160" alt="Guide for books: swipe right for Read, left for Not interested, up for Later, double tap for Want to read"> | <img src="docs/screenshots/books-discover.png" width="160" alt="Discover on the Books side: a book card with author and page count"> | <img src="docs/screenshots/books-details.png" width="160" alt="Book details: description, author and keywords"> | <img src="docs/screenshots/books-saved.png" width="160" alt="Saved on the Books side: Want to read and Read lists"> | <img src="docs/screenshots/books-profile.png" width="160" alt="Profile on the Books side: books read, top author and top genre"> |

The pictures show the built-in demo catalogue, which draws its own cards. With
the catalogue proxy or a TMDB key, film cards show posters and titles get a
"Where to watch" list, and book cards show covers.

It runs fully offline out of the box: a built-in catalogue of 45 titles and 17
public-domain books, and a local demo Google account, are used until you add
the proxy or a TMDB key, and Firebase.

## What using it is like

1. **Sign in** with Google. There is no questionnaire.
2. **Discover** opens on Films with nothing filtered. The first time, a guide
   is laid over the card: what each swipe does and where the three tabs lead.
   "Got it" closes it for good; Profile → "Show the guide again" brings it back.
3. **Swipe** (or use the buttons under the card). Each swipe teaches the
   ranking, which runs on the phone.
4. **Filter** with the chips above the card whenever you like: language, type,
   genre, minimum rating, year.
5. **Saved** holds the watchlist and what you have watched. "Pick for Tonight"
   chooses one title for you; the share button sends the list as a link, a QR
   code or a picture.
6. **Profile** shows your numbers, lets you set preferred languages, genres
   and types (all optional), export your data and delete your account.

With Books switched on, a Films | Books toggle appears in Discover, Saved and
Profile. Books has its own guide, filters, lists and numbers.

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

The proxy keeps the key secret. It does not yet check that a request comes
from the genuine app (that is Firebase App Check), so anyone who learns its
address can make the same few kinds of request through it.

## Books deck (switched off by default)

A second deck, Books, sits behind a switch and is off in every normal build.
While it is off the app shows films and series only, and nothing in it
mentions books.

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
- **Same gestures, book words:** Read, Not interested, Later, Want to read.
- **Try it offline:** `flutter run --dart-define=BOOKS_DECK=true` uses the
  built-in books; add `API_PROXY_BASE_URL` for the real catalogue.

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

| Gesture | Films | Books | Effect |
| --- | --- | --- | --- |
| Swipe right | Watched | Read | Optional 👍 / 😐 / 👎 pill for 1.5 s |
| Swipe left | Not interested | Not interested | Hidden for good, lowers similar titles |
| Swipe up | Skip for now | Skip for now | Returns after 21 days with a "Skipped earlier" badge |
| Double tap | Save | Want to read | Goes to the watchlist or the reading list |

The buttons under the stack do the same, plus Undo. The first-use guide over
Discover (`lib/features/discover/widgets/deck_guide.dart`) shows this table as
a picture, once per deck.

## Ranking

`lib/data/recommendation_engine.dart` scores every unswiped title on device:

- `+3` per genre, language or type shared with a loved or saved title
- `+1` per genre, language or type shared with an unrated watched title
- `-2` when the primary genre matches a "not interested" title
- `0` for snoozed titles
- a small boost for the genres, languages and types picked in Profile, then
  public rating as a tie-break

Books are ranked separately by `lib/data/books/book_recommendation_engine.dart`,
from book swipes only: `+3` per genre shared with a saved or loved book, `+1`
with a book marked read, twice that for the same author, `-2` for the first
genre of a "not interested" book. Books that score the same take turns by
genre, so a new reader sees a mix.

## Layout

```
lib/
  main.dart
  core/      theme, router, providers, toast, region languages, genres,
             mock catalogue, book genres, mock books
  data/      models, local_db (sqflite), repositories (TMDB, mock), auth, scorer
             books/  Open Library repository and the book scorer
  features/  auth, onboarding (preference editor), shell (tabs, deck toggle),
             discover (deck, filters, first-use guide), saved, profile
proxy/       Cloudflare Worker: TMDB and Open Library routes
docs/        the public pages (home, privacy, delete account, shared list)
test/
  recommendation_engine_test.dart   film scoring rules
  app_flow_test.dart                sign-in → first-use guide → gestures → saved → profile
  deck_guide_test.dart              who sees the guide, and bringing it back
  books_test.dart                   book catalogue, caching and scoring
  books_deck_test.dart              the Books switch and films/books separation
```

## Notes

- The offline catalogue has no poster or cover images, so cards show a gradient
  with the title. Posters and covers appear once the proxy or a TMDB key is set.
- Preferences in Profile are optional. A new user starts with none, which
  means nothing is filtered.
