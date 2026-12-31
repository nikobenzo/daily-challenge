# iPhone brand: Soft 3D

The iPhone app and its widgets wear the "Soft 3D" brand: six colours, Apple system type, flat
shapes, and one soft 3D character (the jug). This page is the reference for anyone building a
screen or a widget. The Android app does not use it. The Mac app compiles none of it, but since
its redesign of 31 December 2026 (built, not released) it wears the same six colours and the
same artwork through its own `Theme`; see the [Mac design system](design-system.md).

## Where it lives

| Path | What |
| --- | --- |
| `iOS/Shared/Brand/Brand.swift` | Tokens: palette, colour roles, type scale, metrics, motion |
| `iOS/Shared/Brand/BrandComponents.swift` | Buttons, chips, rings, bar, goal row, field, segmented control, stepper |
| `iOS/Shared/Brand/GoalPictogram.swift` | Goal pictograms and the drawn shapes |
| `iOS/Shared/Brand/BrandLogo.swift` | Jug mark, wordmark, logo lockup |
| `iOS/Shared/Brand.xcassets` | Artwork both targets see (`BrandMark`, jug stills and badges) |
| `iOS/DailyChallengeWidgets/WidgetJug.swift` | [Widget jug](ios-widgets-look.md) with level stills and a one-colour silhouette |
| `iOS/DailyChallenge/PhoneComponents.swift` | App-only pieces: screen, header, tab bar, rows, notices, sheet look |

The app and the widget extension both compile `iOS/Shared`, so everything in `Brand/` and
`Brand.xcassets` is available to both. The Mac target compiles none of it: it keeps
`Sources/DailyChallengeProof/Shared/Theme.swift` and `SharedComponents.swift`, which the iPhone
targets no longer compile (see `iOS/project.yml`). `Theme.swift` repeats the six palette values,
so a colour changed here must be changed there too. The pictures are kept once:
`scripts/build-proof.sh` copies `BrandMark`, the nine badges and the jug's stills out of
`Brand.xcassets` into the Mac app when it builds, and stops if one is missing. Renaming or
removing one of those pictures therefore breaks the Mac build.

## Colours

The palette never changes with the appearance. Screens use the **roles**, which pick a palette
colour (or a tone between two of them) for Light and Dark.

| Palette | Hex | | Palette | Hex |
| --- | --- | --- | --- | --- |
| `Brand.Palette.ink` | #101B34 | | `Brand.Palette.mist` | #E8EDF5 |
| `Brand.Palette.cobalt` | #123CF0 | | `Brand.Palette.vermilion` | #ED3827 |
| `Brand.Palette.glacier` | #AACDFF | | `Brand.Palette.pearl` | #F8F9FC |

| Role | Light | Dark | Use |
| --- | --- | --- | --- |
| `Brand.ground` | Pearl | Ink | The screen, sheets, the tab bar |
| `Brand.surface` | Mist | #1D2946 | Fields, chips, round icon buttons |
| `Brand.track` | Mist | #3A4868 | The unfilled part of a ring or bar |
| `Brand.separator` | #D5DCEA | #2E3A58 | Hairlines |
| `Brand.inactive` | #D5DCEA | #2E3A58 | A disabled primary pill |
| `Brand.text` | Ink | Pearl | Text and pictograms |
| `Brand.textSecondary` | #566080 | #B4BFD6 | Supporting text |
| `Brand.outline` | #6B7698 | #8E9CBD | Empty circles, chevrons, quiet glyphs. Not text |
| `Brand.accent` | Cobalt | Glacier | Water, selection, progress, links, the primary action |
| `Brand.onAccent` | Pearl | Ink | Text on `accent` |
| `Brand.accentSoft` | Glacier | Cobalt | A softer fill: a completed day, the "all done" band |
| `Brand.onAccentSoft` | Ink | Pearl | Text on `accentSoft` |
| `Brand.detail` | Vermilion | Vermilion | The flame, a missed ring. Glyphs only |
| `Brand.danger` | #C8281B | #FF8D7E | Red text: errors, delete, "Late" |

There is no green and no amber. Done is the accent; trouble is red. Vermilion is 3.8:1 on Pearl,
so it never carries text: `Brand.danger` does. Every text pair in `Brand.textPairs` is at least
4.5:1 and every glyph pair in `Brand.glyphPairs` at least 3:1 in both appearances; `BrandTests`
fails if a tone changes and one no longer is. The asset catalogue's `AccentColor` (Cobalt /
Glacier) tints system controls, and the app's root sets `.tint(Brand.accent)`.

## Type

Apple's system type only. `.brandText(_:)` sets the size, weight and tracking and follows
Dynamic Type (also inside a `dynamicTypeSize` limit, which widgets need). Nothing is smaller
than 15 pt at the default text size.

| Style | Size, weight | Use |
| --- | --- | --- |
| `.hero` | 64 heavy | One word that owns a screen |
| `.number` | 44 heavy, tabular | The big count |
| `.unit` | 24 heavy | The unit on the number's baseline |
| `.display` | 34 heavy | A screen's headline |
| `.title` | 28 bold | A sheet's or section's title |
| `.title2` | 22 bold | A smaller title |
| `.headline` | 20 bold | Row names, button labels |
| `.bodyStrong` / `.body` | 17 semibold / medium | Running text |
| `.label` / `.footnote` | 15 bold / medium | Chips, tab names, notes |

`MetricText(value: "3,150", unit: "ml")` sets a count with its unit smaller on the same baseline
in tabular figures. `Brand.Font.display`, `.title`, `.title2`, `.headline`, `.bodyStrong`, `.body`,
`.label` and `.footnote` are the same styles as plain `Font`s, for a `Label` or a button style.

## Shape

Flat. No gradients, no glass, no cards. Content sits on the ground in rows with a hairline
(`SectionSeparator`) between them. Buttons, fields and chips are capsules. The only shadow in the
brand is the soft one on the floor under the jug. Sizes are in `Brand.Metric` (margin 20, section
gap 24, row 56, pills 44 / 50 / 58, field 52).

## Components

| Piece | Use |
| --- | --- |
| `PrimaryPillStyle(size:expands:)` | The filled action. One per screen. `size: .large` for the action a screen is about |
| `SecondaryPillStyle(size:expands:tone:)` | The outlined action. `tone: .accent` beside a primary, `.danger` to delete |
| `IconButtonStyle(size:selected:outlined:)` | A round icon-only button. Add an accessibility label |
| `TextLinkStyle(color:)` | A link in the accent |
| `ChoiceChipStyle(selected:)` | One of a few choices |
| `QuietButtonStyle()` | A label that is its own control (a row, a goal pill); a disabled one keeps its look |
| `BrandStepper(value:range:step:) { label }` | Minus and plus in place of the system stepper |
| `.toggleStyle(BrandToggleStyle())` | A flat switch whose knob shows in Light and Dark |
| `BrandSegmented(title:selection:options:)` | A flat segmented control |
| `Chip(symbol:text:tone:)` | A small flat label: `.quiet`, `.accent`, `.soft`, `.danger` |
| `SectionLabel(text:)`, `SectionSeparator()` | A quiet heading; the hairline |
| `GoalRow(pictogram:name:detail:state:)` | A goal as a row with its state at the end |
| `GoalStateMark(state:)` | The state alone: `.empty`, `.progress(0...1)`, `.done`, `.missed` |
| `RingGauge(pictogram:label:state:)` | A goal as a ring with its pictogram inside (Today's five, widgets) |
| `ProgressRing(value:diameter:lineWidth:showsPercent:)` | A plain ring |
| `ProgressBar(value:showsPercent:)` | A flat bar with its percentage after it |
| `.brandField(focused:)` | The look of a text field |
| `FieldError(text:)`, `LateMarker()` | Red text under a field; "Late" beside a title |
| `PhoneScreen { }`, `RowGroup { }` | A screen's scrolling ground; rows that belong together |
| `PhoneHeader(title:) { trailing }` | The header: the one-line logo, or a title when one is given |
| `SettingRow(symbol:title:) { trailing }`, `RowChevron()` | A settings row; the chevron of a row that opens something |
| `NoticeCard`, `InlineNotice`, `ErrorBanner`, `IconDisc` | Notices |
| `.brandSheet()` | On a sheet's root: the ground behind it, the accent on its bar buttons |
| `BrandTabBar(selection:)` | The flat tab bar: Today, Journey, Me |

The tabs keep their identifiers (`tab-today`, `tab-history`, `tab-account`); only the names the
person reads changed (History is Journey, Account is Me). Documents written before the redesign
still say History and Account.

## Pictograms

`PictogramView(.kettlebell)` draws a goal's pictogram in the current foreground colour, 28 pt
by default and growing with the text size; `PictogramView(.symbol("flame.fill"))` draws any SF
Symbol the same way. The five goals are `drop`, `kettlebell`, `shoe`, `apple` and `book`; the
others (`run`, `cycle`, `swim`, `yoga`, `pilates`, `stretch`, `bookClosed`, `headphones`, `study`,
`leaf`) are the icons a person can choose. `GoalWords.pictogram(slot, target)` gives the one for a
goal. The kettlebell and the apple are drawn in code (`KettlebellShape`, `AppleShape`), because
the kettlebell symbol needs a newer iOS than the app supports and the apple must be the fruit,
never Apple's logo. The icon ids stored with a goal did not change.

## Logo and artwork

- `BrandLogo(layout: .stacked, size: 34)` is the full lockup: the jug beside "Daily Challenge" on
  two lines. `BrandLogo(layout: .inline, size: 22)` is the one-line version for a header.
- `BrandWordmark(layout:size:color:)` is the name alone, in live bold type with the small drop
  that stands in for the dot of the "i". `BrandMark(height:shadow:)` is the jug alone.
- `BrandMark` (in `iOS/Shared/Brand.xcassets`, app and widgets) is the walking jug on a
  transparent background, at 1x, 2x and 3x.
- `AppIcon` (in `iOS/DailyChallenge/Assets.xcassets`) has three 1024 px pictures without alpha:
  the icon, a Dark one on Ink, and a grey one for the Tinted style. `LaunchBackground` is Pearl in
  Light and Ink in Dark.

All of it comes from the approved icon study with one script, on this Mac only:

```
swiftc -O iOS/scripts/brand/make-brand-assets.swift -o build/make-brand-assets
build/make-brand-assets <icon.png> build/brand-work
```

The script lifts the jug off its background with Vision, then works out each edge pixel's
coverage from its colour between the jug and the ground, so no pale fringe is left on Ink. It
writes the three icons, the cut-out at three sizes and check pictures of the cut-out on Ink and on
Pearl; look at those before copying the results into the asset catalogues.

The Mac's icon is the light one on Apple's Mac tile. After the iPhone icon changes, run
`bash scripts/make-app-icon.sh` and commit `Resources/AppIcon` and `Resources/AppIcon.iconset`.

## Checking a change

Run the Debug app on fixtures (`-fixture today`, and the others in
`iOS/scripts/capture-screenshots.sh`) with `-appearance light` and `-appearance dark`, and once
with `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL`. Look for a
gradient or glass, a grey system background in a sheet or a list, the old blue, pale secondary
text in Dark, and clipped text at the large size.

`-fixture today -brand-gallery` shows every piece on one screen (`BrandGallery`, Debug builds
only), to hold beside the design's system sheet; add `-fixture-scroll-to brand-pictograms` for its
second half. `-fixture setup -time-zone` opens the time zone list.

Two system controls keep Apple's own look: the compact date and time pickers (Setup's start date,
the reminder times) and a sheet's search field.
