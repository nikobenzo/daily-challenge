# The first minute on iPhone

On a fresh iPhone, the app waits for session restoration. A signed-out person sees the welcome.
Someone already signed in goes straight to the app. After sign-out, the normal sign-in form opens.
**Me → Play the welcome again** runs all six scenes in memory, skips authentication and returns
to Me. It never asks for notification permission or changes a setting or record.

1. **Hello.** The jug watches a falling drop. **Let’s go** starts the welcome. **I already have an
   account** opens sign-in directly, with the usual setup if that account has no challenge.
2. **Pour your first glass.** Each tap adds 450 ml to a temporary counter. Minus takes a glass
   back. The water in the greeting is illustrative. The counter starts at zero.
3. **Pick your five.** Water stays fixed. The other four rings offer the same presets as the goal
   editors. The classic five are preselected.
4. **When is your day?** Choose a water reminder window in the challenge’s time zone (07–19,
   09–21 or 11–23). The interval defaults to 90 minutes. Only **Turn on water reminders** enables
   the existing iPhone setting and requests permission. **Not now** continues without asking.
5. **Your 75 days.** The path shows the nine streak milestones. Choose today or an earlier start
   and check the time zone. **Start day 1** opens the existing account and email-code screens.
   Back keeps the choices and withdraws the request to start.
6. **Day 1 has begun.** After authentication, the existing server check must allow setup before
   `TrackerModel.startChallenge` runs. Today’s glasses go through `addWater()` once each. Minus
   on Today undoes them. The last scene shows the actual day number for an earlier start.
   If there is already a challenge, **Welcome back** shows its day and keeps its goals and water.
   Back is available throughout replay. A real start is final, so its last scene goes to Today.

## What stays on this phone

`WelcomeFlow` in [Welcome](../iOS/DailyChallenge/Welcome/) keeps `welcome.done.v1` and a temporary
JSON draft, `welcome.draft.v1`, in app UserDefaults. The draft holds the scene, tap times, goal
choices, reminder window, start day, zone and account step. It keeps the destination email while
a sign-up code is pending. Passwords and codes are never saved. Once signed in, a pending start
is bound to that account. The draft is cleared on use or abandonment. If the check fails, retry
or choose manual setup, which still requires the same check. Dropping the welcome restores the
previous reminder setting if the welcome enabled it. Only iOS controls notification permission.

## Debug launches

Use `-fixture welcome -welcome-scene 1` through `6`, optionally with `-appearance light` or
`-appearance dark`. The fixtures use temporary stores, simulated accounts and a fake notification
centre. Existing auth fixtures such as `-fixture signIn` still open their named screens.

| Extra arguments | Result |
| --- | --- |
| `-welcome-glasses 0` to `9` | Glasses in the draft, normally two from scene 2 onwards |
| `-welcome-ring 0` to `4` | Selected ring in scene 3, starting with water |
| `-welcome-reminders on` or `-welcome-reminders denied` | Enabled or blocked notifications on scene 4 |
| `-welcome-earlier 3` | Start three days ago |
| `-welcome-account` or `-welcome-account confirm` | Create account or enter the code |
| `-welcome-checking` or `-welcome-checking failed` | Waiting for the server or retrying a failed check |
| `-welcome-existing` | Adopt a day 12 challenge |
| `-welcome-replay` | Demonstration from Me, optionally at a chosen scene |
| `-welcome-suite NAME` | Reuse a unique test defaults suite across launches. Add `-welcome-signed-in` on relaunch to simulate successful authentication |

This build still requires an account. It leaves out the proposed new reminder planner, age bands,
Apple sign-in and Google sign-in.
