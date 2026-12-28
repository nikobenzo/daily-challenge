# Journey on iPhone

The middle tab opens on today. Tap **Journey** at the top to jump to progress, today on the path, the calendar, this week or badges. Scrolling also reaches every section. The tab keeps its `tab-history` identifier.

Drops, the level and the next badge show here and not on [Today](ios-today.md). The sync state is on Me, so the header has no sync chip.

## What the numbers mean

[Progress rules](progress-rules.md) defines all progress. `JourneySnapshot` calls `challenge.progress(asOf:)` once for the tracker’s current history and clock. The tab makes no writes of its own.

- **Your progress** shows the stage, day, level, drops, finished days and current and best streaks. The bar divides drops into this level by drops needed for the level. After a miss the note uses the values kept when yesterday closed.
- **Path** draws the five stage ranges from the rules. A tick or an earned badge marks a finished day. Misses are hollow, future days are quiet and the jug on today reflects water against today’s own goal. A finished today gets the happy jug. The path adds up to 70 recent days after day 75. The calendar retains every tracked date.
- **This week** uses the seven challenge days in `progress.week`. It counts finished days and sums recorded water, including partial days and extra pours. A tick contributes that day’s target amount. Totals stay separate by goal slot, name and unit. Amounts reflect self-reported goal completion.
- **Badges** shows the first day and date each run was earned. The next badge uses the rules’ earliest day. Later silhouettes follow at the remaining streak intervals, so a miss can move them past day 75. All nine stay on the shelf. Comeback appears after the first miss and counts towards the shelf total from then on. Tap any badge for its story. At the accessibility text sizes the shelf is a list, and the next badge’s “days to go” mark wraps onto two lines when it cannot fit, so nothing runs past the edges.

## How progress works

The **?** button in the header opens it wherever the path is scrolled to. So do the **How progress works** rows under **Your progress** and on Me. The sheet has one entry each for the day, the streak, badges, drops, the level and the stage. Each gives the rule in a sentence or two, then the person's own numbers:

> **Drops.** You earn one for every goal you finish, and five more when you finish all five in a day. Water earns its drop when you reach the day's goal. **You have 112. A missed day never takes drops away.**
>
> **Level.** Levels come from your drops, and each level takes more drops than the one before. A missed day never takes a level away. **You are on level 4, which starts at 90 drops. Level 5 starts at 160: 48 to go.**

`ProgressGuide` (`Journey/ProgressGuide.swift`) holds the words. Every figure comes from `Challenge.Progress` or the rules' own constants, and `ProgressGuideTests` checks them on the fixtures. The Badges entry counts with `JourneyWords.badgeTally`, the same count as the badges row and the shelf, so the two never give different totals: nine until a day has been missed (“There are nine, for streaks of…”, “You have 3 of the nine.”), and ten once the Comeback badge is on the shelf (“There are ten. Nine are for streaks of…; the Comeback badge is for three finished days in a row straight after a missed day.”, “You have 3 of the ten.”). The days still needed for Comeback use Journey’s own words.

## Looking back

Tap a step through today or choose **Calendar** and tap a date. The same sheet shows that day’s five goals, water, extras and activity. Use the arrows for adjacent days. **Edit this day** unlocks corrections through the existing tracker, including glass, custom pour, undo, goal marks and extras. Changing day or reopening the sheet locks it again. Earlier dates keep their own targets. Late and archived extras follow the same rules as History.

## Debug fixtures

Launch with `-fixture journeyDay12 -appearance light` or substitute any fixture below. Use `-appearance dark` for Dark and `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL` for large text.

| Fixture | State |
| --- | --- |
| `journeyDay1` | First day, 900 ml and the workout |
| `journeyDay12` | 11 finished days, 112 drops, level 4 |
| `journeyAfterMiss` | Day 24 after a 22-day run and a missed day |
| `journeyDay40` | Comeback earned on day 19, 21-day badge earned on day 37 |
| `journeyDay75` | Finished today and all nine streak badges |
| `journeyAfter75` | Day 80, tracking continues |
| `journeyEmpty` | Day 4 with no entries |
| `journeyGoals` | Day 12 with new goals and a 330 ml glass from today |

Use `-journey-calendar`, `-journey-day 9`, `-journey-badge 14`, `-journey-badge comeback` or `-journey-guide` for a specific view (`-journey-guide-end` opens the guide at its last entries). Use `-fixture-scroll-to` with `journey-standing`, `journey-map`, `journey-week` or `journey-badges` for a section. The previous `history`, `historyExtras`, `historyExtrasEditing`, `historyCarryOver`, `historyGoals` and `historyGoalsBefore` fixtures open their selected day directly.

No sharing, buddies, colour unlocks, yearly recap, new round or keeper mode after day 75.
