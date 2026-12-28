# Progress rules

Progress that survives a missed day: badges, drops and levels, stages, the week strip, "next up", the note after a missed day and the day's ending. One pure function returns all of it:

```swift
let progress = challenge.progress(asOf: now)   // Sources/ChallengeCore/ChallengeProgress.swift
```

Nothing is stored or synced for it. Every value is worked out from the events the challenge already holds, so two devices with the same history show the same numbers, and a correction to a past day re-derives everything. `now` and the challenge's timezone decide which day is today, exactly as in `summary(on:asOf:)` and `streaks(asOf:)`. The function returns numbers, enums and identifiers; the screens choose the words.

The words here are those of `CONTEXT.md`: a **complete day** is what the screens call a finished day, and the five **daily requirements** are the screens' five goals.

The example used throughout is the mock-up: a challenge started on 8 October 2026 in Europe/Jersey, days 1 to 11 complete, and today, 19 October, with 3,150 ml of water, the workout ticked and a clean diet.

## The rules

### 1. Day and streak

The day number is today's calendar date counted from the start date: 1 on the start date, 76 and on after the 75 days, 0 before the start. Complete days, current streak and best streak are the existing rules, unchanged (`summary(on:asOf:).isComplete` and `streaks(asOf:)`): a missed day restarts the streak, and an open today keeps the streak that ended yesterday.

*Example: 19 October is day 12 of 75, with 11 complete days, a current streak of 11 and a best streak of 11.*

### 2. Badges

There are nine streak badges, at 1, 3, 7, 14, 21, 30, 45, 60 and 75. **A badge is earned on the day a run of complete days in a row first reaches its number.** It is earned once and kept after a missed day. The next badge is the smallest one not yet earned; the days left to it are its number less the current streak, and today counts as one of them while it is still open. The day the strip marks for it is the earliest day it can be earned on.

*Example: the run reached 1, 3 and 7 on days 1, 3 and 7, so three badges are held. The next is 14: 14 − 11 = 3 days left, earliest on day 14. Once day 12 is complete the streak is 12 and 2 days are left, still on day 14.*

*After a missed day 23 that ended a 22-day streak: the badges for 1, 3, 7, 14 and 21 are kept, the next is 30, 30 days are left and the earliest day is 53. The new run passes 1, 3 and 7 again without earning anything twice.*

The **Comeback badge** is earned once, on the first day that three complete days in a row directly follow a missed day. Until a day has been missed it is `unavailable`; after that it is `open` with 3, 2 or 1 days left; then `earned` with its day.

*Example: day 23 missed, days 24, 25 and 26 complete: Comeback is earned on day 26.*

### 3. Drops and level

Each daily requirement met on a day earns 1 drop (water earns its drop when the day's own goal is reached, not per glass), and a complete day earns 5 bonus drops, so a complete day is worth 10. Drops from a missed day's requirements are kept; a missed day and the passing of time never take a drop away. Only a correction can: unticking a requirement or undoing a pour takes back exactly the drop it earned.

Level L begins at 10 × (L − 1)² drops: level 1 at 0, 2 at 10, 3 at 40, 4 at 90, 5 at 160, 6 at 250, and so on without a limit. `level.dropsIntoLevel` of `level.dropsForLevel` is the progress bar.

*Example: 11 complete days give 110 drops, and today's workout and diet give 2: 112 drops, level 4, 22 of the 70 drops that level 4 takes. The two glasses that reach 4,000 ml make it 113, the walk 114, and the reading 115 plus the bonus: 120.*

### 4. Stage

Five stages by day number: Spark 1 to 7, Habit 8 to 21, Grit 22 to 45, Stride 46 to 60, Summit 61 to 75. Every day after day 75 is still Summit. A stage has an identifier (`spark`, `habit`, `grit`, `stride`, `summit`), an index from 1 to 5 and its day range.

*Example: day 12 is stage 2 of 5, Habit; day 23 is stage 3 of 5, Grit.*

### 5. Week strip

Seven days in a row with today among them. The 75 days are cut into weeks from day 1: 1 to 7, 8 to 14, up to 64 to 70. On days 71 to 75 the strip shows the last seven days, 69 to 75, so day 75 closes it. After day 75 the weeks run on from day 76: 76 to 82, 83 to 89 and so on. Before the start date it is days 1 to 7.

Each day has its number, its date (the start of that day in the challenge's timezone), a status (`complete`, `missed`, `inProgress` for an open today, `future` for a day to come), whether it is today, how many of the five were met, the badge earned on it, and whether it carries the next badge. Today turns `complete` when all five are met and is still marked as today.

*Example: on day 12 the strip is days 8 to 14: 8 to 11 complete, 12 in progress and today, 13 and 14 to come, and 14 carries the next badge.*

`days` holds the same values for the whole map: days 1 to 75, and on to today after day 75.

### 6. Next up

The first open requirement today in the order water, workout, walk, diet, reading, with that day's own target. For water: the millilitres still to drink and that amount in glasses of the day's glass size, rounded up. For a slot: its target (name, amount, unit, icon). A diet marked missed is answered, not open, so it is skipped. When nothing is open the value is `nothingLeft`: the day is complete, or the only thing unmet is a diet marked missed (`today.isComplete` tells them apart).

*Example: 3,150 of 4,000 ml leaves 850 ml, which is 2 glasses of 450 ml: "Water · 2 glasses to go". With a personal goal of 3,000 ml in 250 ml glasses and 2,400 ml drunk, 600 ml is 3 glasses.*

### 7. After a missed day

Present whenever the challenge day before today was missed, and for the whole of today. It gives the day that slipped, how many days in a row were missed, the streak those days ended (0 if none had begun), the round that starts today (1 more than the number of streaks a missed day has ended), and what is kept: complete days, drops, level, badges (Comeback included) and the best streak to beat. The kept values are as they stood when the missed day closed, so they do not move while today is being logged.

*Example: days 1 to 22 complete, day 23 left at water and the workout. On day 24: day 23 slipped, 1 missed day, a streak of 22 lost, round 2; kept are 22 complete days, 222 drops, level 5, 5 badges and a best streak of 22.*

### 8. Day ending

A number from 0 to 7 that picks one of eight endings. It depends only on the challenge's owner, its start date and the day number, so a day shows the same ending on every device, however often it is asked. Each block of eight days (1 to 8, 9 to 16, …) uses all eight endings once, in an order of its own, and two neighbouring days never share one. `challenge.dayEnding(onDay:)` gives it for any day.

*Example: for the fixture owner `6F1C2A43-…` starting on 8 October 2026, days 1 to 8 end with 4, 1, 6, 0, 2, 3, 5, 7 and days 9 to 16 with 4, 5, 3, 1, 6, 7, 0, 2.*

The order of a block is a Fisher–Yates shuffle of 0 to 7 driven by SplitMix64. The seed is the owner's ID as two 64-bit halves XORed together, XOR the start date's day count since 1970 × `0x9E3779B97F4A7C15`, XOR the block index × `0xD1B54A32D192ED03`. If a block would begin with the ending the block before finished on, its first two places swap.

### 9. After day 75

Nothing stops. The day number counts on (76, 77, …) while `length` stays 75 and `isPastLength` is true; the stage stays Summit; drops, levels, badges, the strip and the endings carry on by the same rules. With all nine badges earned, `nextBadge` is nil.

*Example: 75 complete days give 750 drops, level 9 and all nine badges, the last on day 75. On day 76 the strip is days 76 to 82.*

## Where the numbers came from

| Value | Source |
| --- | --- |
| Milestones 1, 3, 7, 14, 21, 30, 45, 60, 75 | The proposal page's script (`MS`) and `rewards.png` |
| Stage names and day ranges | The proposal page's script (`ST`) |
| 1 drop per requirement, 5 bonus, 10 per complete day | The proposal page's script: `drops = 110 + count() + (done ? 5 : 0)` on day 12 |
| Level = ⌊√(drops ÷ 10)⌋ + 1 | The proposal page's script |
| Next-up order and glasses rounded up | The proposal page's script |
| Badges follow the streak, not the count of complete days | The pictures: an 11-day streak is "3 days to your 14-day badge" |
| Drops of a missed day's met requirements are kept | Chosen: "every tick earns a drop" and "a missed day never takes them away" |
| Comeback: 3 in a row directly after any missed day | The proposal's wording, made exact |
| The strip at the end (69 to 75) and after day 75 | Chosen |
| A diet marked missed is not "next up" | Chosen: it is already answered |
| Round, streak lost and kept values after a miss | Chosen, to fit "Day 23 slipped. Round 2 starts today." |
| The day-ending shuffle | Chosen: only "eight endings, neighbours differ" was given |

The mock-up numbers, as these rules give them:

| Mock-up | These rules |
| --- | --- |
| Day 12, 11-day streak: "112 drops · Level 4" | 112 drops, level 4 |
| "3 days to your 14-day badge", rosette on day 14 | 3 days left, day 14 |
| "Next up: Water · 2 glasses to go" | 850 ml left, 2 glasses |
| Day 12 done: "12-day streak · 5 bonus drops", "2 more days" | Streak 12, 120 drops (5 of them the bonus), 2 days left |
| Day 23: "3 of 5 · Grit", "Level 5 · 230 drops", "30-day badge in 7 days" | Grit, level 5. 220 drops and 8 days left while day 23 is open; 230 drops and 7 days once it is complete (the page's slider counts the chosen day as done) |
| After the miss: "22 finished days, level 5, 5 badges, best streak 22" | The same, with 220 drops plus whatever day 23 earned |

## Tests and vectors

`Tests/ChallengeCoreTests/ChallengeProgressTests.swift` pins each rule with numbers worked out by hand. `test-vectors/progress-rules.json` states the whole result at 173 moments across 23 histories, plus tables for levels, stages, strip starts and day endings. Its expected values come from a second, independent model of these rules in `test-vectors/generate-progress.py`, and `ProgressVectorTests.swift` checks ChallengeCore against it. A Kotlin port should run the same file.

## Limits to know

- The function walks every day from the start date and asks the existing rules about each one, so its cost grows with the history: about 4 ms for a full 75 days in an optimised build. Work it out once per refresh and pass the value down, rather than once per view.
- The streak numbers are `streaks(asOf:)`'s own, so they share its behaviour everywhere. In the few timezones where the clocks go forward at midnight (Santiago, Cairo, Beirut, Havana), that function does not yet count a complete today once such a day has passed; the day number, dates, drops and badges here are not affected.
