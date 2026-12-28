# iPhone widgets and water reminders

The three WidgetKit kinds keep their existing identifiers, App Intents, deep links, App Group
and refresh rules. The [iPhone brand](brand.md) supplies the artwork, colours and pictograms.

| Widget | What it shows and does |
| --- | --- |
| Water, small | A jug above the uncapped total in ml. The pill adds the day's glass and the minus undoes the latest pour. |
| Water, medium | The same controls, with the day, date, goal and number of glasses to go. The last glass can be partial. |
| Water, circular Lock Screen | A one-colour jug filled to the day's level and litres rounded down to one decimal. Read only. |
| Daily requirements, medium | The day, streak and five goals. Water shows a percentage rounded to the nearest whole number, capped at 99 until complete. The other four columns toggle their goals. A missed diet opens the app for correction. |
| Extras, medium and large | Tap a row to tick it. See up to three or ten rows, including late and repeat labels. At accessibility sizes the limits are one and five. A link opens the full list when more remain. |

The five goal columns switch to water beside two rows of named controls for accessibility text
or long custom names. VoiceOver reads the full names and amounts even if text needs shortening.
Before day one the heading reads “Starts soon”. VoiceOver drops “of 75” after day 75.
The gallery uses synthetic data. If signed out,
waiting for setup or unable to read storage, Home Screen widgets prompt the person to open
the app. The Lock Screen shows only the jug. No cached data appears in those states.

## Jug and colour

`WidgetJugLevel.step` uses the entry day's own goal. Zero selects `JugFill0`. Below the goal,
positive amounts select the closest eighth from 1 to 7, rounding ties down. At or above the goal
the jug stays at `JugFill8`. A habit tick only refreshes Daily requirements, so that widget shows
the completed day and the Water picture depends solely on water.

In full colour, one Light or Dark still stands on a shared ground line above a soft shadow.
The container uses Pearl or Ink. Tinted and clear Home Screens use the system background,
accented marks and a full-colour picture where supported. An Ink backing keeps the white
pour, undo and Open labels legible against pale wallpaper. Vibrant mode uses a drawn silhouette.
Privacy redaction replaces all progress, including the fill shape, with a lock symbol.

## The reminder's words

> **Water check**
>
> Still below your goal? Have a glass, or just what’s left.

iOS can deliver a queued reminder after another device or widget logs a pour. The question
makes no assumption about progress or pace. The suggestion applies only while the goal is open
and allows for less than a glass. The iPhone passes its own `DeviceWording` to the notification
centre. The Mac keeps its original text. The [schedule and settings](water-reminders.md) are
unchanged.

## Checking a change

`WidgetRenderTests` renders synthetic data, including Day 12, narrow phones and privacy
redaction. Set `TEST_RUNNER_WIDGET_RENDER_DIR` to save PNGs. Judge system margins, tint and
vibrancy on a disposable simulator using the [placement procedure](ios-widgets-phase5-evidence.md#reproduce).
For example, after setting `WIDGET_SIMULATOR_ID`, run the following from the repository root.

```sh
export WIDGET_OUT="$PWD/build/evidence/widgets/placed"
WIDGET_CAPTURE_MODE=phase5 WIDGET_PLACE=1 WIDGET_LAYOUT=a WIDGET_EXTRA_STYLES=tinted,clear \
  WIDGET_VARIANTS=complete,partial APPEARANCE=dark bash iOS/scripts/capture-widgets.sh
```

Layout a places all medium widgets. Layout b places Water small and Extras large.
`WIDGET_EXTRA_STYLES` captures the last variant again in each requested style. The Lock Screen
test uses the unlocked Cover Sheet. Passcode redaction still needs a physical phone.
