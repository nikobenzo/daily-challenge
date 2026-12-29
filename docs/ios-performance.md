# Keeping the iPhone app smooth

How the app's speed is measured, the rules that keep it fast, and what a simulator cannot show.
The figures of the first pass (build 18) are in `build/evidence/smooth/measurements.md` on the
machine that took them; they are not kept in the repository.

## Measuring

Everything is measured on an optimised build that still has the fixtures, on a simulator. A
simulator's clock times are not a phone's, so the figures are **counts** (bodies of views run,
saves, sync attempts, widget reloads) and **processor time of the main thread**, which move with
the cause and not with what else the Mac is doing. Repeat each round, alternate before and after,
and compare medians.

```sh
SIM=<simulator id>
bash iOS/scripts/perf-build.sh $SIM        # Release, optimised, fixtures compiled in
python3 iOS/scripts/perf-quiet.py $SIM "<app>" out/quiet             # idle, scrolling, tabs, ticks, pours
python3 iOS/scripts/perf-quiet.py $SIM "<app>" out/launch --round launch   # five launches on a saved history
python3 iOS/scripts/perf-quiet.py $SIM "<app>" out/sync --arguments "-jug-still -fixture-sync synced"
python3 iOS/scripts/perf-report.py --compare before/ after/         # folders of runs: medians, side by side
```

- **`perf-build.sh`** builds Release with `DC_PERF_FIXTURES=DEBUG`, which turns the Debug fixtures
  on for the app target only; the packages and the widgets build as they ship. The archive script
  never sets it, and `bundle-configuration.sh` fails an archive that does, so a TestFlight build
  cannot carry the fixtures.
- **`perf-quiet.py`** launches a fixture with `-perf-probe <file>` and drives it by notifications
  (`PerfProbe.drive`): no touch and no test runner. Use it for idle, scrolling, tab switches and
  launch. The UI test runner turns accessibility on, and SwiftUI then keeps the accessibility
  tree in step with every scrolled frame: scrolling read twice as dear under the runner.
- **`perf-measure.sh`** runs `SmoothnessUITests.testMeasure` against the same app with real
  touches, for what needs a finger: sheets, leaving and returning. Build the runner once with
  `xcodebuild build-for-testing`. Its taps cost the app about 15 ms each that a person's do not.
- **`perf-profile.py`** says where the main thread's time went in a Time Profiler trace
  (`xcrun xctrace record --device $SIM --template 'Time Profiler' --attach <pid>`). The SwiftUI
  instrument records nothing on a simulator, which is why the screens count their own bodies.

Measure with a history a person really has: `-fixture todayLived` is day 60 with about 785
entries, `-fixture-store shared` opens it through `PhoneSharedStore` with a running clock, as
the real app does, and `-fixture-sync synced` adds a server that answers in a third of a second
and returns timestamps in the hosted server's format. The ordinary fixtures skip the lock, the
account file and the widget reloads, and hold 60 entries: a tick on them costs a fraction of a
real one. `-jug-still` leaves the 3D jug out, so the rest of the app can be read without it.

## The rules

1. **A body runs only when what it shows changed.** `TrackerModel` announces a change every time
   it moves its clock or is handed a history other than the one it holds: on every action and
   every tab switch, mostly with nothing different to show on the screens behind the tabs. (It
   once did so four times in each sync as well; a sync that brings nothing now tells no view
   anything, and neither does the watch for midnight until the day has changed.) A screen
   that stays alive behind the tabs pays for each of them. Hand views values, compare the heavy
   ones by what they show (`Equatable` and `.equatable()`, as Journey's parts do), and never let
   a closure be the only thing that differs. `noteUpdate("Name")` at the top of a body is how a
   new view joins the counts.
2. **The history is read from disk once.** `PhoneSharedStore` keeps what it last read or wrote
   and reads again only when the file is another file or its state differs (inode, size, and the
   times it was born, modified and changed, taken under the lock after the files are protected).
   Every other writer replaces the file whole: a widget button, another accessor. Anything new
   that writes the history must do the same, through `ChallengeStore`; anything new that needs
   the history asks the tracker for it, and nothing decodes the file on the main thread a second
   time. `SmoothnessTests` pairs every other writer with every save the app makes.
3. **Saving is not traded for speed.** A tick or a glass is written, under the lock, with the
   same flushes, in the tap that made it. What may be delayed or merged is everything around it:
   sync requests, widget reloads, redrawing. The flush is the published account's: a use of the
   store that finds something saved in the folder since its last flush (by itself, by a widget's
   button, by anyone) ends by replacing `active-account.json` and flushing it and the folder, as
   every use once did; only a use with nothing to carry leaves it out, which is every use of a
   sync that brings nothing. `WatchedStore` in `SmoothnessTests` watches each use from outside
   and fails the test in which one ends with something saved and not flushed.
4. **Widgets reload when there is something new to draw**: after a transaction that added
   entries or changed the challenge, and after an account change. Not after each step of a sync.
   Everything a widget shows comes from the published account and the challenge's entries, and
   every change is one more entry; a change that is stored any other way would need its own
   reload (`everythingTheAppCanChangeInAWidgetAsksTheWidgetsToReload`).
5. **Nothing slow before the first frame.** Today is drawn from the history on disk, and never
   waits for the network, a sync or the jug's model. The `launch.*` marks in the probe
   (`perf-quiet.py --round launch`) show where the first frame's time goes: when the jug was a
   `RealityView`, making its view inside Today's first layout was a third of it.
6. **What cannot be seen does not run.** The jug's clock stops on another tab, under a cover, in
   the background and when scrolled away; a screen behind the tabs draws nothing again until
   what it shows changes.
7. **A scroll has the phone to itself.** While a screen is scrolled, a jug on it that only idles
   is not drawn (`JugScroll`, docs/jug-character.md); a pour or a move under way carries on. The
   scroll view's phase reaches the jug without any view being worked out again.
   `SmoothnessUITests.testTheIdlingJugIsNotDrawnWhileTodayScrollsAndAPourCarriesOn` counts the
   frames under a real finger. (`perf-quiet.py` moves the page without a touch, which is no
   scroll to the scroll view: the jug idles through that one.)
8. **A part that is compared must be handed everything it shows.** Journey's parts are drawn
   again only when their values differ, so none may read the clock or the tracker in its body.
   The day changes without an entry or a tap: the root view asks the tracker at least every
   half minute while the app is active whether the day has changed (`dayHasChanged`, which tells
   no view anything) and refreshes only then, and
   `SmoothnessUITests.testTodayAndJourneyFollowTheDayWhenItChangesAndAfterDaysAway` lets days go
   by on a fixture's running clock (`notifyutil -p app.daily-challenge.ios.perf.clock.nextDay`).
9. **Count, don't time, in tests.** `SmoothnessTests` and
   `SmoothnessUITests.testATickSyncsOnceReloadsTheWidgetsOnceAndLeavesThePathAlone` pin the causes
   as counts. A test with a time limit fails on a busy Mac and passes on a fast one.
10. **A sync does not wait where it never waited.** Between its fetch and its merge a sync waits
    only while enough receipt times (twenty) are read on another thread. An `await` on a
    function that belongs to no actor leaves the main actor and comes back even when the
    function returns on its first line, and whatever was queued gets a turn: so the tracker
    asks on the main actor whether there is anything to read (`TrackerModel.prepare`,
    `ChallengeEvent.hasReceiptsWorthAnotherThread`). `SyncWaitTests` runs the tracker with the
    `prepare` it comes with, beside the frozen copy of the code before this work.

## Known, and left

- **On the Mac, a history that was only read is compared with its file at every sync that
  brings nothing, until the first save.** `ChallengeStore.fileHolds` remembers its answer in the
  store it was asked on. The Mac's tracker keeps its own store and hands a copy to the merge
  (`TrackerModel.transact` without an accessor); when the merge changed nothing that copy is
  dropped, and the answer with it, so the next sync reads the file and encodes the history
  again. In the package benchmark such a sync takes 3.5 ms on the Mac's path and 1.2 ms on the
  iPhone's at 785 entries, 6.5 ms and 1.8 ms at 1,570. The iPhone's accessor keeps the store
  that was asked, and any save ends it on the Mac.

## What a simulator cannot show

- **The time before the app's own code runs.** On a simulator it is about 1.5 seconds of the
  simulator's own loader, which a phone does not have. Read real launch times in Xcode's
  Organizer or with Instruments on a phone.
- **Frames.** Hitches, the frame rate and 120 Hz need a phone: the Hitches instrument does not
  run on a simulator. The app does not set `CADisableMinimumFrameDurationOnPhone`; by Apple's
  account that key governs `CADisplayLink` callbacks and `CAAnimation` timing on iPhone, and
  scrolling and the system's own transitions do not need it.
- **Disk.** Each transaction that saved something flushes the account file and the folder
  (`fsync`), which costs half a millisecond on a Mac's disk and an unknown amount on a phone's.
- **The widgets' process.** Fixture runs have no widget on a Home Screen, so a reload costs
  nothing there. On a phone each reload wakes the extension, which reads the history under the
  same lock the app's next save waits for.
- **The saved session.** The real app shows the plain ground until the Keychain session has been
  read; fixtures start signed in.
