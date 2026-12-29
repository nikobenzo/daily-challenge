# Today and Day is done on iPhone

`TodayScreen` reads `challenge.progress(asOf: tracker.now)` once for the screen. The
[progress rules](progress-rules.md) supply the day, the current and best streaks, the seven-day
strip, the next goal, the note after a miss and the choice of ending. The challenge's timezone
sets the date. Before day one the controls are locked. After day 75 the day number keeps going.

From the top, Today shows:

1. **The day and the streak**: "Day 12 of 75" with "11-day streak" beside it. Past day 75 it is
   "Day 82"; with no streak, "No streak yet". Before the start it is "Starts in 3 days" alone:
   no streak is shown until day 1, here or at the foot.
2. **The date**, on a quiet line of its own.
3. **The week strip.** It is one button that opens Journey. Before the start, one line under it
   says when day 1 is.
4. The jug and its controls, **Next up**, the five goals, Extras and the best streak.

Today does not show drops, the level, the days to a badge or the sync state. Drops, level and
badges are [Journey](ios-journey.md)'s, with **How progress works** to explain them. The sync
state is Me's. Nothing in the header moves, appears or changes when a goal is ticked or a glass
is poured. The note after a missed day and the dismissible error stay between the date and the
week.

The selected day's summary supplies the water total, goal and glass size, habit names, icons,
ticks and extras. Water stays read-only in the list. Pour, undo and custom amounts live beside
the jug, or below it at accessibility sizes. The diet choices are written out. Tap a tick to
undo it, or use **Change my answer** after **Not today**. Extras keep their repeat and late
labels and never count towards the five.

## Sync: quiet on Today, at home in Me

`SyncStatusModel` (`iOS/DailyChallenge/SyncStatus.swift`) watches the tracker's `SyncState` for
the whole app and gives both screens one calm reading of it. The tracker, the store and sync
itself are unchanged.

| Tracker state | Today | Me |
| --- | --- | --- |
| Synced | Nothing | "Synced at 19:27" |
| Syncing, checking, a change waiting | Nothing | The last synced line; after a second, "Syncing", "3 changes waiting" or "Waiting to sync" |
| Failed once | Nothing | "Can't sync", with what is waiting and the reason |
| Failed, and the retry failed too | "Can't sync. Your entries are safe." with **Try again** | The same as above |
| Clock warning | "This iPhone's clock looks ahead. Check Date & Time in Settings." with **Sync now** | "Synced at 19:27" and the warning in full |
| No server (saves locally by design) | Nothing | "Saved on this iPhone only", no button |

- **Me** has the row: the state in words and **Sync now**. A sync that finishes within a second
  leaves "Synced at 19:27" standing, so a tick or the half-minute check never blinks. A sync the
  person asked for shows "Syncing" at once. The button keeps its look while a sync runs.
- **Today's line** needs two failed attempts in a row: the first failure and its retry. The app
  retries after 10 to 30 seconds, on the next change, and when it comes back to the foreground,
  so a short drop never shows. The line carries no count and does not change while a retry
  runs. It goes with the first sync that works.
- **The clock warning** belongs to the entries one sync delivered, and the tracker drops it at
  the next sync with nothing to send. Both screens keep it until entries arrive on time again,
  or until a sync the person asked for comes back clean.
- The accessibility identifier `sync-status` is Me's row. Setup and "Checking for your existing
  challenge" keep the tap-to-sync chip, which has the same identifier.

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
| `todayDay82` | Day 82 with no streak: nine finished days, six missed ones behind today, 3,150 ml, 121 drops |
| `todayGoals`, `todayRecurring` | Existing personalised targets and repeating extras |

`-fixture-sync <mode>` gives any of them a server kept in memory:

| Mode | The server |
| --- | --- |
| `synced` | Answers in a third of a second; every tick or pour syncs |
| `syncing` | Never answers the first sync |
| `waiting` | Synced once, then three changes wait with no sync running |
| `failing` | Cannot be reached: the first attempt and its retry fail |
| `recovering` | The same two failures, then it answers **Try again** |
| `clock` | Receives this phone's entries ten minutes before they were written |

`-fixture-tab journey` or `-fixture-tab me` opens the fixture on that tab, and
`-after-miss-away` starts with the note after a missed day put away.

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
