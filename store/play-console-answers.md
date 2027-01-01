# Play Console answers for SwipeNext

Draft answers for the App content section of Play Console, based on what the
submitted build (1.0.5) does. Question wording in the console may differ slightly. Review
before submitting: the declarations are the developer's responsibility.

## Store listing

- **App name (30 characters max):** `SwipeNext: Films & Books` (24)
- **Short description (80 max):** `Swipe through films, series and books. Save the good ones, pick one for tonight.` (80)
- **Name on the phone:** `SwipeNext`

The name was checked on Google Play (UAE storefront) and by web search on
26 December 2026: no app, company or trademark called SwipeNext was found.
This was not a formal trademark search. The app was first called CineSwipe,
which another app on Google Play already uses. The package id is
`io.github.kailashw.swipenext`.

Screenshots must not show real film posters or other companies' logos.

## Changes made for 1.1.0 (Books)

Sent for review on 1 January 2027 together with release 7 (1.1.0) to closed
testing: the new app name, short description and full description. Data
safety was left as it is. Still open from the list below: listing
screenshots (films only) and a second look at the content rating.

### New start, for everyone

The three-step questionnaire is gone. After sign-in the app opens on Discover
with nothing filtered, and a guide over the first card explains the swipes and
the tabs.

- **App access instructions:** still correct. Optional extra sentence:
  "After sign-in the app opens on the main screen; tap Got it to close the
  guide."
- **Data safety:** no change. Nothing new is collected.
- **Screenshots:** the phone screenshots on the listing show the old first
  screens if any of them shows the questionnaire. Retake those from the
  built-in demo catalogue (`flutter run --dart-define=DEMO_SIGN_IN=true`
  on a debug build), which has no real posters. `docs/screenshots/` has a
  current set at 540 × 1200; Play needs at least 1080 px on the long side,
  so take the listing ones at full emulator size.

### Books deck, only once it is switched on for users

While `books_enabled` is off, nobody can reach Books and the listing must not
mention it. When it is turned on:

- **App name:** `SwipeNext: Movie & TV Picks` no longer covers it. Option:
  `SwipeNext: Films & Books` (24).
- **Short description (80 max):** `Swipe through films, series and books.
  Save the good ones, pick one for tonight.` (80, joined with one space)
- **Full description:** add a Books paragraph: same four swipes with book
  words (Read, Not interested, Later, Want to read), a separate reading list,
  and films and books never influencing each other.
- **Privacy policy:** already has an Open Library section on this branch. Set
  the "Effective" date on the page to the day it goes live.
- **Data safety:** no change to the form. Book lists stay on the phone. Book
  requests go through the same relay and carry only the genre, language and
  year filters or a book's ID number; Open Library never sees the phone's
  address.
- **Content rating:** the catalogue then also shows book covers and
  descriptions. The answers below (mild violence and fear from cover art and
  summaries, no adult content) still describe it, but check the questionnaire
  again because the app is no longer only a film catalogue.
- **Category:** Entertainment still fits.
- **Credit:** add "Book information comes from Open Library" where the TMDB
  credit is given.

## Privacy policy

`https://kailashw.github.io/swipenext/privacy.html`

## App access

All functionality is behind sign-in, so choose "All or some functionality is
restricted" and add instructions:

> Sign-in uses Google Sign-In only. There is no separate username or password.
> Sign in with any Google account to reach every screen.

## Ads

No, the app does not contain ads.

## Data safety

### Data collection and security

| Question | Answer |
|---|---|
| Does your app collect or share any of the required user data types? | Yes |
| Is all of the user data collected by your app encrypted in transit? | Yes |
| Which methods of account creation does your app support? | OAuth |
| Delete account URL | `https://kailashw.github.io/swipenext/delete-account.html` |
| Do you provide a way for users to request that some or all of their data is deleted, without deleting their account? | No |

### Data types

"Collected" means sent off the device. Swipe history, watchlist and
preferences never leave the phone, so they are not declared.

Tick these three under **Personal info**:

| Data type | Why it is declared |
|---|---|
| Name | Display name from the Google account, stored by Firebase Authentication |
| Email address | From the Google account, stored by Firebase Authentication |
| User IDs | The account ID Firebase Authentication creates |

For each of the three, answer the follow-up questions the same way:

| Question | Answer |
|---|---|
| Collected, shared, or both? | Collected only. Firebase is a service provider acting for the developer, which Play does not count as sharing. |
| Is this data processed ephemerally? | No |
| Is this data required, or can users choose? | Required (the app cannot be used without signing in) |
| Why is this data collected? | Account management. Also tick App functionality for Name and Email address, which are shown on the Profile screen. |

Also tick these, for Firebase Crashlytics (release builds send a report when
the app crashes):

| Category | Data type | Why it is declared |
|---|---|---|
| App info and performance | Crash logs | Stack trace, error type and message |
| App info and performance | Diagnostics | Phone model, Android version, free memory and storage at the time of the crash |
| Device or other IDs | Device or other IDs | Crashlytics installation UUID and Firebase installation ID, random and per install |

For each of these three:

| Question | Answer |
|---|---|
| Collected, shared, or both? | Collected only |
| Is this data processed ephemerally? | No (kept 90 days) |
| Is this data required, or can users choose? | Required (the app has no setting to turn crash reports off) |
| Why is this data collected? | Analytics. Check this against Firebase's "Prepare for Google Play's data disclosure requirements" page before submitting; it does not mean the app has usage analytics. |

### Not declared, and why

- **Location, contacts, photos, files, messages, audio, calendar, health,
  financial info:** not accessed.
- **App activity (swipes, watchlist, preferences):** stored only on the device.
- **Advertising ID:** not used. The app has no advertising ID permission and
  does not include Firebase Analytics.
- **IP address:** Firebase Authentication, the catalogue relay on Cloudflare
  and TMDB's image servers see it as part of any network request. The relay
  counts requests per IP address for a minute, in memory, to stop floods.
  Play's form has no separate IP address type; it is covered in the privacy
  policy.
- **Catalogue requests:** go through the relay on Cloudflare and carry the
  chosen filters (language, genre, type) or a title's ID number, and no
  account information. Posters load directly from TMDB.

## Advertising ID

No, the app does not use an advertising ID. (The release APK has no
`AD_ID` permission.)

## Target audience and content

- Target age groups: 13-15, 16-17 and 18 and over. Do not select under 13.
- Could the store listing unintentionally appeal to children? No.

## Content rating questionnaire

- Email address: the developer contact address.
- Category: **All other app types** (not a game, not a social or
  communication app).

The app shows a catalogue of films and series: poster art and plot summaries
for titles of every rating except adult titles, which are filtered out. It has
no user-generated content and no communication between users.

| Topic | Answer | Note |
|---|---|---|
| Violence | Yes, mild / references only | Posters and summaries of action, crime and horror titles |
| Fear or horror imagery | Yes, mild | Horror title posters |
| Sexuality or nudity | No | Adult titles are excluded (`include_adult=false`); poster art for mainstream titles only |
| Profanity or crude humour | No | Summaries may rarely contain mild language |
| Controlled substances (drugs, alcohol, tobacco) | References only, if asked | Plot summaries can mention them |
| Gambling, simulated or real | No | |
| Users can interact or exchange content | No | |
| Shares the user's location with other users | No | |
| Allows purchases of digital goods | No | |
| Unrestricted web browser or search engine | No | |

Answering "No" to every content question would give the lowest rating but
would not be accurate for a film catalogue. The answers above are the cautious
reading; expect a rating around Teen / PEGI 12.

## Other declarations

| Declaration | Answer |
|---|---|
| News app | No |
| Health apps | No health features |
| Financial features | None |
| Government app | No |
| COVID-19 contact tracing or status | No |

## Store listing

- App category: Entertainment.
- Contact email: the same address as in the privacy policy.
