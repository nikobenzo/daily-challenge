# Today and Day is done on iPhone

`TodayScreen` reads `challenge.progress(asOf: tracker.now)` once for the screen. The
[progress rules](progress-rules.md) supply the day, current and best streaks, drops, level,
seven-day strip, badges, next goal, note after a miss and choice of ending. The challenge's
timezone sets the date. The header keeps the tap-to-sync status and any dismissible error.
Before day one the controls are locked. After day 75 the day number keeps going.

The selected day's summary supplies the water total, goal and glass size, habit names, icons,
ticks and extras. Water stays read-only in the list. Pour, undo and custom amounts live beside
the jug, or below it at accessibility sizes. The diet choices are written out. Tap a tick to
undo it, or use **Change my answer** after **Not today**. Extras keep their repeat and late
labels and never count towards the five.

## Finishing today

A saved tick or pour gives haptic feedback. A goal tick also cues the jug. The last goal gives
success feedback and opens **Day is done**. The tracker's existing local `CelebrationLedger`
produces a daily or milestone event once for that day. Opening a finished day, receiving history
through sync or re-ticking a goal does not restart the celebration. **Play it again** replays
the finished day's ending without writing to history. An extras event only cues a jump.

The eight endings use `progress.dayEnding`. Five drops arc towards the count or a newly earned
badge. Day 75 celebrates the last day separately from earning the 75-day streak badge. Reduce
Motion shows the settled scene. Tap **Done**, tap the scene or use VoiceOver's escape gesture.

## Directing the jug

```swift
@State private var cue: JugCue?
// In the view
JugCharacterView(millilitres: 3_150, goal: 4_000, height: 300, cue: cue,
                 expression: .happy, lookAt: CGPoint(x: 200, y: 320),
                 wavesOnTap: false, reactsToWater: false)
// In a button action
cue = JugCue(.cheer, then: .dance)
```

Height defaults to 140 points. A new cue starts a move, even the same move twice. Use
`.idle` to end a loop. `lookAt` is in points from the slot's top left. The eyes glance about
when it is nil. Both switches default to true. With `reactsToWater`, water past the goal also
runs over. The jug spares the phone by itself in Low Power Mode or when the phone is hot;
`.environment(\.jugSavingOverride, true)` shows that presentation whatever the phone reports. A
matching `JugFill0` through `JugFill8` still covers model loading and remains if loading fails.
See [the character](jug-character.md).

## Debug fixtures

Use `-fixture <name>`. Fixtures use temporary data and a fixed clock.

| Name | Scene |
| --- | --- |
| `todayStreak` | Day 12, eleven-day streak, 3,150 ml, workout and diet done |
| `todayEmpty`, `todayAlmost`, `todayDone` | Day 12 with none, four or all five complete |
| `todayAfterMiss`, `todayBeforeStart`, `todayAfter75` | Day 11 slipped, starts in three days, or day 78 |
| `todayBadge`, `todayDay75` | Finish reading to earn the 14- or 75-day badge |
| `todayGoals`, `todayRecurring` | Existing personalised targets and repeating extras |

`-day-done` opens the celebration on a finished fixture and finishes the reading on the
four-of-five fixtures. `-day-ending 0` through `7` override the ordinary ending. Hold the
effects with `-day-done-time 0.94` and the jug separately with `-jug-pose Cheer:0.9`.
Use `-reduce-motion` for the settled picture, `-jug-still` for the fallback,
`-today-width 375` for a narrow layout, or `-fixture-scroll-to today-goals` or
`-fixture-scroll-to today-water` to inspect the lower sections.

`-fixture today -jug-gallery` opens the character alone. Try `-jug-height 340 -jug-cue Jump,Hello
-jug-face Happy -jug-look 2,0.5`. The look here is in slot widths and heights.
`-jug-outline` shows the framing and `-jug-quiet` turns both automatic reactions off.
`-jug-low-power` forces the saving presentation and `-jug-meter` logs what the jug draws.
