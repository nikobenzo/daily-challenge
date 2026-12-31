# App Store listing (iPhone)

**1.2.1 (20)** was submitted on 30 December 2026 at 12:33 GMT. The en-GB listing keeps
the 1.2 description, promotional text, keywords and URLs. What's New and the review notes
cover the reminder changes. Apple showed the version, all 12 screenshots and the header
as waiting for review. Release is automatic on approval, with no phased release.

The promotional text, description, What's New, review notes and previous screenshot set
were entered in the App Store Connect draft of **1.2 (19)** on 29 December 2026 and submitted for review that day. The app is **free**,
available in **all countries and regions**, and the wording is generic ("75-day challenge"): the "75 Hard"
trademark is not used anywhere in the app or this listing.

Limits and requirements were checked on developer.apple.com on 11 October 2026 (counts below re-measured on 12 October 2026 for the custom goals text):

- [Platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information): promotional text 170 characters, description 4,000, keywords 100 bytes (each keyword over two characters; do not repeat the app name or use other apps' names), review notes 4,000 bytes, support URL must lead to real contact information.
- [App information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information): name 2 to 30 characters, subtitle up to 30, privacy policy URL required for iOS apps, primary and optional secondary category, age rating required.
- [Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/screenshot-specifications): see [Screenshots](#screenshots).
- [App privacy details](https://developer.apple.com/app-store/app-privacy-details/) and [age ratings values and definitions](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions).

## Name, subtitle, category

| Field | Draft | Length |
| --- | --- | --- |
| App name | Daily Challenge | 15 / 30 |
| Subtitle | 75-day habit and water tracker | 30 / 30 |
| Primary category | Health & Fitness | |
| Secondary category (optional) | Productivity | |

Check in App Store Connect that "Daily Challenge" is free to claim; if not, add a suffix such as "Daily Challenge: 75 Days".

## Promotional text (164 / 170)

Five daily goals for your 75-day challenge: use the standard set or make them your own. Watch the jug fill, collect streak badges, and tick things off from widgets.

## Description (2,542 / 4,000)

```text
Daily Challenge keeps a 75-day challenge simple. Every day you have five things to do. Log them in a few taps, and see your streak grow.

TODAY
One calm screen for the day: a friendly jug, your streak and your five goals. The jug fills to your real water level as you log, and spills over when you go past your goal. Finish all five and the day ends with a small celebration.

YOUR DAILY FIVE
Start with the standard five, or make them your own.
• Water: 4 litres by default. Add a glass in one tap (450 ml unless you change it), or log any amount.
• Workout and walk: by default a 45-minute workout and a 45-minute walk. Tick each one when it is done, or undo it.
• Diet: say whether you kept to your own rules today.
• Reading: by default 10 Bible pages. Tick it off when you have read.

MAKE THEM YOURS
Rename the two activities and the reading goal, with an optional amount, unit and icon. Pick a preset such as yoga, Pilates, stretching or audiobook, or type your own. Rename your diet. Set your own water goal from 1 to 5 litres and the size of your glass. Choose them when you start, and change them later from today: earlier days keep the goals they had. There are always five, the 75 days stay the same, and every goal has to be met for a day to count.

JOURNEY
See your 75 days as a path or a calendar, with your current streak and your best one. Look back at your week, and collect badges for streaks from your first finished day to all 75. A missed day restarts your streak, but you keep your badges. Tap any past day, then Edit this day, to fix a missed tick or a pour you forgot. Tracking carries on after day 75.

EXTRAS
Add up to ten personal extras of your own. A one-off extra carries over, marked Late, until you finish it. An extra can also repeat: every day, on weekdays, on days you choose, or every few days. A repeating extra is never late. Extras never count towards a complete day or your streak.

HOME SCREEN AND LOCK SCREEN WIDGETS
Log a glass of water, tick your goals under their own names and check off extras without opening the app. A small Lock Screen jug shows today's water.

WATER REMINDERS
Optional reminders at the times you choose, which stop once you reach your goal.

ON ALL YOUR DEVICES
Sign in with your email and your progress syncs between your iPhone and your Mac. Everything is saved on your device first, so nothing is lost when you are offline.

PRIVATE BY DESIGN
No ads, no tracking and no analytics. You can delete your account and all of your data inside the app.

Free, with no purchases.
```

## What's New (1.2.1)

```text
Water reminders are now scheduled at least 90 minutes apart. If you chose a longer interval, we’ve kept it.

Open Me to see how many reminders you can get each day. When you open the app, old water reminders clear from Notification Centre.
```

## What's New (1.2, 635 / 4,000)

Personalised goals and repeating extras were already in 1.1, so they are not listed as new.

```text
Daily Challenge has a new look.

• Meet the new jug. It fills to your real water level as you log, and spills over when you go past your goal.
• A calmer Today: the day, your streak, your water and your five goals. Finish all five and the day ends with a small celebration.
• Journey takes over from History. See your days as a path or a calendar, look back at your week, and collect badges for your streaks. A missed day restarts your streak, but you keep your badges.
• The widgets have the new look too.
• The app opens faster, and scrolling is smoother.

Account is now called Me. Your history, goals and extras are all still here.
```

## Keywords (92 / 100 bytes)

A draft. The store has `habit,water,hydration,streak,75 day,workout,walk,diet,checklist,routine,widget,goals,reminder`,
which 1.2 keeps.

```text
habit,water,hydration,tracker,streak,75 day,workout,walk,diet,checklist,routine,widget,goals
```

"daily" and "challenge" are left out because the name already indexes them.

## URLs

| Field | Value |
| --- | --- |
| Support URL | `https://[OWNER].github.io/daily-challenge/support.html` (the owner fills in once published) |
| Privacy Policy URL | `https://[OWNER].github.io/daily-challenge/privacy.html` |
| Marketing URL (optional) | `https://[OWNER].github.io/daily-challenge/` |

The pages are in [`site/`](../site/README.md), with the owner steps to fill the placeholders and publish them.
The support page lists a contact email, as Apple requires.

## Pricing and availability

- Price: **Free** (price tier 0), no in-app purchases, no subscriptions.
- Availability: **all countries and regions** (leave every storefront selected).
- Mac: **off**. Under **iPhone and iPad Apps on Apple Silicon Mac**, clear **Make this app available**. It is on by
  default, covers every version, and has no field in the App Store Connect API. The Mac has its own menu bar app; while
  this is on, the App Store installs the iPhone app over it. People who already have it on a Mac keep it.
- Release: 1.2 is set to release automatically once approved, without a phased release (1.1 was manual).

## Age rating

Answer the age-rating questionnaire in App Store Connect (App Information) as follows. Apple's current questions
cover in-app controls, capabilities, mature themes, medical or wellness, sexuality or nudity, violence and
chance-based activities.

| Question group | Answer |
| --- | --- |
| Parental controls, age assurance | No |
| Unrestricted web access | No (the app opens no web content) |
| User-generated content, social media, messaging or chat | No (extras are private to-dos, never shared) |
| Advertising | No |
| Profanity or crude humour, horror or fear, alcohol, tobacco or drug references | None |
| Medical or treatment information | None |
| Health or wellness topics | **Yes** (self-logged water, workouts, diet) |
| Mature or suggestive themes, sexual content or nudity | None |
| Violence of every kind, guns or other weapons | None |
| Gambling, simulated gambling, contests, loot boxes | None / No |

Two questions added since 1.1, **Shared Location** and **Dating and Relationships**, are answered No for 1.2, as the
owner confirmed. The rating stayed 4+.

Expected result: 4+. If "Health or wellness topics: Yes" raises the rating in the current form, accept the rating
App Store Connect calculates; do not answer No to lower it. Not Made for Kids.

## App Privacy questionnaire (draft)

Matches the [privacy policy](../site/privacy.html): the account and challenge are stored in Supabase, emails go
through Resend, nothing is used for tracking, advertising or analytics, and the iPhone app links no third-party
analytics SDK (its dependencies are `supabase-swift` and its support packages).

**Do you or your third-party partners collect data from this app?** Yes.

| Data type | Collected for | Linked to the user | Used for tracking |
| --- | --- | --- | --- |
| Contact Info › Email Address | App Functionality (sign-in, account emails) | Yes | No |
| Health & Fitness › Fitness (water amounts, workout, walk, diet and reading marks, and the water goal and glass size the user chose) | App Functionality | Yes | No |
| User Content › Other User Content (names of the user's extras and of their own goals, with the amounts, units and icons chosen) | App Functionality | Yes | No |
| Identifiers › User ID (account ID) | App Functionality | Yes | No |
| Identifiers › Device ID (random per-install ID attached to each synced entry, never an advertising ID) | App Functionality | Yes | No |

Not collected: location, contacts, photos or video, audio, browsing or search history, purchases, financial info,
sensitive info, usage data (no analytics), diagnostics (no crash or performance reporting), advertising data.
No data is shared with a third party for its own purposes: Supabase and Resend process data on our behalf. The
water reminders are local notifications and send nothing off the device.

Owner checks before answering: (1) whether to list the per-install device ID (listed here to be safe; it is
created by the app and not an advertising or hardware identifier); (2) the Health & Fitness choice, recorded here as "Fitness"
because the data is self-logged habit data, not HealthKit; the app's privacy manifest declares Fitness too, so change
both if the owner picks "Health"; (3) that no SDK has been added since this draft. The app and the widget extension
each declare a `PrivacyInfo.xcprivacy` privacy manifest (see [docs/ios-testflight.md](ios-testflight.md)); it
matches this table.

## App Review notes (1.2.1)

These replace the 1.1 notes in [app-review-1.1.md](app-review-1.1.md), whose steps name the old tabs. The contact
and the demo account stay in their own App Store Connect fields; never commit them. The demo account is a separate
account kept for reviews and is never deleted ([how it was made](app-review-1.1.md#4-demo-account)).

```text
Daily Challenge is a personal tracker for a 75-day daily challenge. Each day has five goals: water, two activities, a diet and a reading. By default: 4 litres of water, a 45-minute workout, a 45-minute walk, a clean diet and 10 pages of reading. Users can rename them and set their own amounts, water goal and glass size. Optional personal to-dos ("extras") can repeat on chosen days. Free, no purchases, no ads, no content shared with other users, iPhone only.

SIGNING IN
Version 1.2.1 sets a minimum interval of 90 minutes between scheduled water reminders. Me shows the daily limit. Opening the app clears old water reminders. A fresh install opens on a short welcome: tap "I already have an account" and sign in with the demo account in the Sign-In Information fields. Its challenge is already in progress, so no setup and no emailed code are needed. Please do not delete the demo account; it is needed for future reviews. To try Delete account, create a new account in the app (email, password, then a code sent by email).

THE THREE TABS
- Today: tap + to add a glass of water (the jug fills towards the day's goal), - to undo the latest pour, or ... to log any amount in ml. Below it, tap a goal to tick it, and answer the diet. Extras are under the goals; Manage extras adds, renames, archives (up to 10) and sets how an extra repeats.
- Journey (called History before 1.2): progress, the path or the calendar, this week and the badges. Tap a past day, then "Edit this day", to correct it. The ? button explains how progress works.
- Me (called Account before 1.2): sync, water reminders (optional local notifications; permission is asked only when they are turned on), appearance, Daily goals, Extras, Play the welcome again, Sign out on this iPhone, Delete account, and the version.
- Widgets: touch and hold the Home Screen, tap Edit > Add Widget, search "Daily Challenge": Water, Daily requirements and Extras. They use the same data and need no extra sign-in.

ACCOUNT DELETION
Me > Delete account > "Delete account..." > "Delete account" in the alert. This permanently deletes the account, its email address and all its challenge data from the server, and the copy on the iPhone. It needs a network connection.

EXTERNAL SERVICES
Supabase (sign-in, storage and sync of the user's entries); Resend (sign-up and password-reset code emails); GitHub Pages (privacy policy and support pages). No analytics, ads, payments or AI services, and no other third-party SDKs. No HealthKit and no medical advice.
```

## Screenshots

Apple's [specification](https://developer.apple.com/help/app-store-connect/reference/screenshot-specifications)
(checked 29 December 2026) requires at least one screenshot for the medium iPhone with Dynamic Island, one to ten per
size, PNG or JPEG without alpha. Both sizes are filled: 1320 × 2868 (6.9-inch, `APP_IPHONE_67` in the API) and
1206 × 2622 (medium, `APP_IPHONE_61`).

The 30 December submission uses six frames from each [gallery](screenshots/app-store/marketing/README.md),
`iphone-6.9/` and `iphone-medium/`, in file order. Their screens are real captures of the Debug app on invented data:

| Frame | Capture in `raw/` | Shows |
| --- | --- | --- |
| `01-today` | `01-today-light.png` | Today on day 12: 3,150 of 4,000 ml, two goals ticked |
| `02-goals` | `06-today-goals-dark.png` | Today in Dark with personal goals |
| `03-widgets` | `05-widgets-light.png` | Water, Daily requirements and Extras cropped from the Home Screen |
| `04-day-done` | `02-day-done-light.png` | Close-up of the celebration on day 12 |
| `05-journey` | `03-journey-light.png` | Journey's path on day 12 |
| `06-badges` | `04-badges-light.png` | The badges on day 40, after one missed day |

The [header](screenshots/app-store/marketing/header/README.md) uses the current walking jug mark.
The 3840 × 1646 PNG was submitted in the separate Header placement for this version.
The safe-area crop of Apple's processed image keeps the headline and walking jug in view.

To make them again, on a disposable iPhone 17 Pro Max simulator:

```sh
DEVICE_ID=<udid> bash iOS/scripts/capture-app-store-screenshots.sh
WIDGET_SIMULATOR_ID=<udid> WIDGET_OUT=build/widgets WIDGET_CAPTURE_MODE=phase5 WIDGET_LAYOUT=a WIDGET_PLACE=1 \
  WIDGET_VARIANTS=store APPEARANCE=light bash iOS/scripts/capture-widgets.sh
# The widgets stay on the Home Screen: set the status bar, then take the picture.
xcrun simctl status_bar <udid> override --time 9:41 --dataNetwork wifi --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
xcrun simctl io <udid> screenshot docs/screenshots/app-store/raw/05-widgets-light.png
cd scripts/app-store
npm ci && npm run setup
npm run render && npm run render -- --header
```

Look at every frame at full size. The live jug fades in over its still picture, so a capture taken too soon shows two.

## Build for review

**[1.2.1 (20)](ios-testflight.md#build-121-20-for-the-app-store)** was verified as App Store eligible and attached to 1.2.1.

## Open items

- The README pictures still show the design before 1.2.
