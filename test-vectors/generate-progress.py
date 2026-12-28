#!/usr/bin/env python3
"""Writes progress-rules.json: the progress rules of docs/progress-rules.md (day and
streaks, badges, drops and level, stage, week strip, next up, the note after a missed day
and the day ending) as cases every client can run.

Each case records events in the wire form of challenge-rules.json, then states the whole
of `Challenge.progress(asOf:)` at chosen moments. The expected values come from the small
model of the rules in this file, written from the document rather than from the Swift
code, so the Swift run (Tests/ChallengeCoreTests/ProgressVectorTests.swift) checks two
independent implementations against each other; a Kotlin port runs the same file.
Regenerate with `python3 test-vectors/generate-progress.py` after adding a case.
"""
import json
import uuid
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

JERSEY = "Europe/Jersey"
OWNER = "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10"
LENGTH = 75
MILESTONES = [1, 3, 7, 14, 21, 30, 45, 60, 75]
COMEBACK_RUN = 3
DROPS_PER_REQUIREMENT = 1
COMPLETE_DAY_BONUS = 5
DAY_ENDINGS = 8
STAGES = [("spark", 1, 7), ("habit", 8, 21), ("grit", 22, 45), ("stride", 46, 60), ("summit", 61, 75)]
SLOTS = ["workout", "walk", "diet", "bibleReading"]
HABITS = ["workout", "walk", "bibleReading"]
STANDARD = {"water": {"goal": 4000, "glass": 450},
            "workout": {"name": "Workout", "amount": 45, "unit": "minutes", "icon": None},
            "walk": {"name": "Walk", "amount": 45, "unit": "minutes", "icon": None},
            "diet": {"name": "Diet", "amount": None, "unit": None, "icon": None},
            "bibleReading": {"name": "Bible", "amount": 10, "unit": "pages", "icon": None}}
MASK = (1 << 64) - 1
_counter = 0


def uid():
    global _counter
    _counter += 1
    return f"00000000-0000-4000-9000-{_counter:012X}"


def iso(moment):
    return moment.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


# Actions in their wire form.
def pour(ml): return {"pour": {"_0": ml}}
UNDO = {"undoLatestPour": {}}
def habit(name, done=True): return {"setHabit": {"_0": name, "completed": done}}
def diet(state): return {"setDiet": {"_0": state}}
def define(extra, title): return {"defineExtra": {"id": extra, "title": title}}
def tick(extra, done=True): return {"setExtra": {"id": extra, "completed": done}}
def schedule(extra, every): return {"scheduleExtra": {"id": extra, "every": every}}
def water(goal, glass): return {"setWater": {"goal": goal, "pour": glass}}
def target(slot, name, amount=None, unit=None, icon=None):
    value = {"_0": slot, "name": name}
    if amount is not None: value |= {"amount": amount, "unit": unit}
    if icon is not None: value["icon"] = icon
    return {"setTarget": value}


def level(drops):
    """Level L runs from 10 × (L − 1)² drops up to, not including, 10 × L²."""
    number = 1
    while 10 * number * number <= drops: number += 1
    low = 10 * (number - 1) ** 2
    return {"number": number, "dropsIntoLevel": drops - low, "dropsForLevel": 10 * number * number - low}


def stage(day):
    for index, (name, first, last) in enumerate(STAGES, start=1):
        if day <= last or index == len(STAGES):
            return {"name": name, "index": index, "firstDay": first, "lastDay": last}


def week_start(day):
    """Weeks of seven from day 1; days 71 to 75 show 69 to 75; from day 76 weeks of seven again."""
    day = max(day, 1)
    if day > LENGTH: return LENGTH + 1 + (day - LENGTH - 1) // 7 * 7
    return min((day - 1) // 7 * 7 + 1, LENGTH - 6)


def ending_order(owner, start_day_number, block):
    """A shuffle of 0 to 7 from SplitMix64, seeded by the owner, the start date and the block."""
    number = uuid.UUID(owner).int
    state = ((number >> 64) ^ (number & MASK) ^ (start_day_number * 0x9E3779B97F4A7C15 & MASK)
             ^ (block * 0xD1B54A32D192ED03 & MASK))
    order = list(range(DAY_ENDINGS))
    for index in range(DAY_ENDINGS - 1, 0, -1):
        state = (state + 0x9E3779B97F4A7C15) & MASK
        value = state
        value = ((value ^ (value >> 30)) * 0xBF58476D1CE4E5B9) & MASK
        value = ((value ^ (value >> 27)) * 0x94D049BB133111EB) & MASK
        value ^= value >> 31
        other = value % (index + 1)
        order[index], order[other] = order[other], order[index]
    return order


def day_ending(owner, start_day_number, day):
    position = max(day, 1) - 1
    block = position // DAY_ENDINGS
    order = ending_order(owner, start_day_number, block)
    if block > 0 and order[0] == ending_order(owner, start_day_number, block - 1)[-1]:
        order[0], order[1] = order[1], order[0]
    return order[position % DAY_ENDINGS]


class Journey:
    """One challenge: the steps of its case, and a model of what has been recorded."""

    def __init__(self, name, start, zone=JERSEY, owner=OWNER):
        self.name, self.zone, self.owner = name, zone, owner
        self.start = date(*start)
        self.steps = []
        self.pours = {}     # day -> [ml]
        self.ticks = {}     # day -> {habit: bool}
        self.diets = {}     # day -> state
        self.changes = []   # (day, key, value) in event order

    def at(self, day, hour=12, minute=0):
        """A wall-clock time on challenge day `day`, as an instant."""
        on = self.start + timedelta(days=day - 1)
        return iso(datetime(on.year, on.month, on.day, hour, minute, tzinfo=ZoneInfo(self.zone)))

    def start_of(self, day): return self.at(day, 0)

    def record(self, action, day, at=None):
        """Records on `day`, at noon of that day unless a later day is given."""
        self.steps.append({"op": "record", "action": action, "on": self.at(day), "at": self.at(at or day), "id": uid()})
        (kind, value), = action.items()
        if kind == "pour": self.pours.setdefault(day, []).append(value["_0"])
        elif kind == "undoLatestPour": self.pours[day].pop()
        elif kind == "setHabit": self.ticks.setdefault(day, {})[value["_0"]] = value["completed"]
        elif kind == "setDiet": self.diets[day] = value["_0"]
        elif kind == "setWater": self.changes.append((day, "water", {"goal": value["goal"], "glass": value["pour"]}))
        elif kind == "setTarget":
            self.changes.append((day, value["_0"], {"name": value["name"], "amount": value.get("amount"),
                                                    "unit": value.get("unit"), "icon": value.get("icon")}))
        return self

    def complete(self, first, last=None):
        for day in range(first, (last or first) + 1):
            self.record(pour(4000), day)
            for name in HABITS: self.record(habit(name), day)
            self.record(diet("clean"), day)
        return self

    def targets(self, day):
        """The standard five, changed by every change dated that day or earlier; the latest
        dated change wins, then the last in event order."""
        targets = dict(STANDARD)
        for _, key, value in sorted((c for c in self.changes if c[0] <= day), key=lambda c: c[0]):
            targets[key] = value
        return targets

    def met(self, day):
        """Which of the five are met on a day, in the order water then the four slots."""
        ticks = self.ticks.get(day, {})
        return [sum(self.pours.get(day, [])) >= self.targets(day)["water"]["goal"], ticks.get("workout", False),
                ticks.get("walk", False), self.diets.get(day) == "clean", ticks.get("bibleReading", False)]

    def next_up(self, day):
        targets, met = self.targets(day), self.met(day)
        if not met[0]:
            left = targets["water"]["goal"] - sum(self.pours.get(day, []))
            return {"kind": "water", "millilitresLeft": left, "glassesLeft": -(-left // targets["water"]["glass"]),
                    **targets["water"]}
        for slot, done in zip(SLOTS, met[1:]):
            if not done and not (slot == "diet" and self.diets.get(day) == "missed"):
                return {"kind": "slot", "slot": slot, **targets[slot]}
        return {"kind": "nothingLeft"}

    def expect(self, day, hour=12, minute=0):
        """States the whole progress as of a wall-clock time on challenge day `day`."""
        today = max(day, 0)
        run = best = complete = drops = ended = lost = missed_row = 0
        missed_any = False
        badges, comeback, after, days = [], None, None, {}
        for number in range(1, today + 1):
            met = self.met(number)
            done = all(met)
            if number == today and missed_row:
                after = {"slippedDay": number - 1, "slippedDate": self.start_of(number - 1), "missedDays": missed_row,
                         "streakLost": lost, "round": ended + 1,
                         "kept": {"completeDays": complete, "drops": drops, "level": level(drops)["number"],
                                  "badges": len(badges) + (comeback is not None), "bestStreak": best}}
            drops += sum(met) * DROPS_PER_REQUIREMENT + (COMPLETE_DAY_BONUS if done else 0)
            badge = None
            if done:
                run, complete, missed_row = run + 1, complete + 1, 0
                best = max(best, run)
                if run in MILESTONES and all(b["milestone"] != run for b in badges):
                    badges.append({"milestone": run, "day": number, "date": self.start_of(number)})
                    badge = run
                if run == COMEBACK_RUN and missed_any and comeback is None: comeback = number
            elif number < today:
                if run: ended, lost = ended + 1, run
                missed_row, missed_any, run = missed_row + 1, True, 0
            days[number] = ("complete" if done else "missed" if number < today else "inProgress", sum(met), badge)

        today_met = self.met(today) if today else [False] * 5
        next_badge = None
        for milestone in MILESTONES:
            if all(b["milestone"] != milestone for b in badges):
                left = milestone - run
                on = max(today, 1) + left - (0 if all(today_met) else 1)
                next_badge = {"milestone": milestone, "daysLeft": left, "day": on, "date": self.start_of(on)}
                break
        if comeback is not None: comeback_state = {"state": "earned", "day": comeback, "date": self.start_of(comeback)}
        elif missed_any: comeback_state = {"state": "open", "daysLeft": COMEBACK_RUN - min(run, COMEBACK_RUN - 1)}
        else: comeback_state = {"state": "unavailable"}

        def strip_day(number):
            status, met, badge = days.get(number, ("future", 0, None))
            return {"number": number, "date": self.start_of(number), "status": status, "today": number == today,
                    "requirementsMet": met, "earnedBadge": badge,
                    "carriesNextBadge": next_badge is not None and next_badge["day"] == number}
        first = week_start(today)
        mapped = [days.get(number, ("future", 0, None)) for number in range(1, max(LENGTH, today) + 1)]
        letters = {"complete": "C", "missed": "M", "inProgress": "T", "future": "F"}
        self.steps.append({
            "op": "progress", "asOf": self.at(day, hour, minute),
            "day": today, "completeDays": complete, "currentStreak": run, "bestStreak": best,
            "today": {"complete": all(today_met), "requirementsMet": sum(today_met),
                      "drops": sum(today_met) * DROPS_PER_REQUIREMENT + (COMPLETE_DAY_BONUS if all(today_met) else 0)},
            "badges": badges, "nextBadge": next_badge, "comeback": comeback_state,
            "drops": drops, "level": level(drops), "stage": stage(today),
            "week": [strip_day(number) for number in range(first, first + 7)],
            # The journey map, a letter and a digit per day: Complete, Missed, Today still
            # open or Future, and how many of the five were met.
            "dayStatuses": "".join(letters[status] for status, _, _ in mapped),
            "dayRequirementsMet": "".join(str(met) for _, met, _ in mapped),
            "nextUp": self.next_up(today) if today else {"kind": "nothingLeft"}, "afterMiss": after,
            "dayEnding": day_ending(self.owner, (self.start - date(1970, 1, 1)).days, today)})
        return self

    def case(self):
        return {"name": self.name, "timeZone": self.zone, "owner": self.owner,
                "start": self.at(1), "steps": self.steps}


cases = []

j = Journey("a fresh challenge on day 1, and the evening before it starts", (2026, 10, 8))
j.expect(1).expect(1, 0, 0).expect(1, 23, 59).expect(0, 23, 59).expect(-30)
cases.append(j.case())

# soft-3d/today.png and done.png.
j = Journey("day 12 with an 11-day streak, as in the mock-up, and finishing it", (2026, 10, 8))
j.complete(1).expect(1).complete(2, 3).expect(3).complete(4, 7).expect(7).expect(8).complete(8, 11)
for _ in range(7): j.record(pour(450), 12)
j.record(habit("workout"), 12).record(diet("clean"), 12).expect(12)
j.record(pour(450), 12).expect(12).record(pour(450), 12).expect(12)
j.record(habit("walk"), 12).expect(12).record(habit("bibleReading"), 12).expect(12).expect(13, 7)
cases.append(j.case())

# The proposal's slider on day 23.
j = Journey("day 23 of the proposal: stage 3, level 5, the 30-day badge in 7 days", (2026, 10, 8))
j.complete(1, 22).expect(21).expect(22).expect(23).complete(23).expect(23)
cases.append(j.case())

j = Journey("a missed day restarts the streak, keeps everything else and opens the Comeback badge", (2026, 10, 8))
j.complete(1, 22).record(pour(4000), 23).record(habit("workout"), 23).expect(23, 23, 59).expect(24, 0, 0).expect(24)
j.complete(24).expect(24).expect(25).complete(25).expect(25).complete(26).expect(26).expect(27).expect(28).expect(29)
j.complete(29, 31).expect(31).expect(33)
cases.append(j.case())

j = Journey("filling in a missed day joins the two runs again", (2026, 10, 8))
j.complete(1, 22).record(pour(4000), 23).expect(24)
for name in HABITS: j.record(habit(name), 23, at=24)
j.record(diet("clean"), 23, at=24).expect(24)
cases.append(j.case())

j = Journey("unticking a past day takes back its drops and the badges its run had reached", (2026, 10, 8))
j.complete(1, 7).expect(8).record(habit("walk", False), 4, at=8).expect(8)
j.record(habit("walk"), 4, at=8).expect(8)
cases.append(j.case())

j = Journey("undoing a pour takes back the water drop", (2026, 10, 8))
j.record(pour(3600), 1).record(pour(450), 1).expect(1).record(UNDO, 1).expect(1).record(pour(400), 1).expect(1)
cases.append(j.case())

j = Journey("next up follows the day's own targets, and a changed goal never re-judges a day", (2026, 10, 8))
j.record(water(3000, 250), 1).record(target("walk", "Yoga", 30, "minutes", "yoga"), 1).record(target("diet", "No sugar"), 1)
j.record(pour(2400), 1).expect(1).record(pour(250), 1).record(pour(250), 1).expect(1).record(pour(250), 1).expect(1)
j.record(habit("workout"), 1).expect(1).record(habit("walk"), 1).expect(1).record(diet("clean"), 1).expect(1)
j.record(habit("bibleReading"), 1).expect(1)
j.record(water(4000, 500), 2).record(target("bibleReading", "Audiobook", 20, "minutes", "headphones"), 2)
j.record(pour(3000), 2).expect(2).record(pour(1000), 2).record(habit("workout"), 2).record(habit("walk"), 2)
j.record(diet("clean"), 2).expect(2).expect(3)
cases.append(j.case())

j = Journey("a diet marked missed is not open and earns no drop", (2026, 10, 8))
j.record(pour(4000), 1).record(habit("workout"), 1).record(diet("missed"), 1).expect(1)
j.record(habit("walk"), 1).record(habit("bibleReading"), 1).expect(1).record(diet("pending"), 1).expect(1)
j.record(diet("clean"), 1).expect(1)
cases.append(j.case())

stretch, journal = uid(), uid()
j = Journey("extras never earn drops or hold a day open", (2026, 10, 8))
j.record(define(stretch, "Stretch"), 1).record(define(journal, "Journal"), 1).record(schedule(journal, 1), 1)
j.record(tick(stretch), 1).expect(1).complete(1).expect(1).record(tick(journal), 2).expect(2).expect(3)
cases.append(j.case())

j = Journey("an empty history several days in", (2026, 10, 8))
j.expect(2).expect(5).expect(9).expect(80)
cases.append(j.case())

# The same three complete days, 11 to 13 October, under three start dates.
for start, first in [(11, 1), (8, 4), (1, 11)]:
    j = Journey(f"the start date decides the day numbers: started on {start} October", (2026, 10, start))
    j.expect(first, 6).complete(first, first + 2).expect(first + 2).expect(first + 3)
    cases.append(j.case())

# Day 3 is the day the clocks change, 23 or 25 hours long.
for zone, year, month, day in [(JERSEY, 2026, 3, 29), (JERSEY, 2026, 10, 25), ("America/New_York", 2026, 3, 8),
                               ("America/New_York", 2026, 11, 1), ("Australia/Sydney", 2026, 10, 4),
                               ("Australia/Sydney", 2026, 4, 5)]:
    first = date(year, month, day) - timedelta(days=2)
    j = Journey(f"calendar days across the daylight-saving change of {year}-{month:02}-{day:02} in {zone}",
                (first.year, first.month, first.day), zone)
    j.expect(2, 23, 30).expect(3, 0, 30).complete(1, 3).expect(3, 23, 30).expect(4, 0, 30).complete(4).expect(4, 0, 30)
    j.expect(5, 0, 0)
    cases.append(j.case())

j = Journey("day 75 earns the last badge, and tracking continues after it", (2026, 10, 8))
j.complete(1, 63).expect(63).complete(64).expect(64).complete(65, 70).expect(70).expect(71).complete(71, 74).expect(75)
j.complete(75).expect(75).expect(76).expect(77).complete(77, 79).expect(79).expect(82).expect(83).complete(83, 90)
j.expect(90).expect(150)
cases.append(j.case())

# A long mixed history: mostly complete days, some partly met, some with nothing at all.
class Chance:
    """A fixed sequence of small numbers, the same on every Python."""

    def __init__(self, seed): self.state = seed

    def below(self, limit):
        self.state = (self.state * 6364136223846793005 + 1442695040888963407) & MASK
        return (self.state >> 33) % limit


for seed in (1, 2):
    chance = Chance(seed)
    j = Journey(f"a mixed history of 96 days, seed {seed}", (2026, 6, 1), "America/New_York",
                f"0A0B0C0D-0E0F-4000-8000-00000000000{seed}")
    for number in range(1, 97):
        kind = chance.below(10)
        if kind < 7: j.complete(number)
        elif kind < 9:
            if chance.below(2): j.record(pour(4000), number)
            for name in HABITS:
                if chance.below(2): j.record(habit(name), number)
            if chance.below(3) == 0: j.record(diet(["clean", "missed"][chance.below(2)]), number)
        if number % 4 == 0 or number in (1, 2, 3): j.expect(number, 21)
    cases.append(j.case())

levels = [{"drops": drops, **level(drops)} for drops in
          [0, 1, 9, 10, 39, 40, 89, 90, 112, 120, 159, 160, 220, 230, 249, 250, 359, 360, 639, 640, 750, 809, 810,
           999, 1000, 3650, 10000]]
week_starts = [{"day": day, "start": week_start(day)} for day in
               [0, 1, 7, 8, 12, 14, 15, 63, 64, 70, 71, 73, 75, 76, 82, 83, 89, 90, 150]]
stages = [{"day": day, **stage(day)} for day in [0, 1, 7, 8, 12, 21, 22, 23, 45, 46, 60, 61, 75, 76, 400]]
# The first 80 day endings of a challenge depend on its owner and its start date only.
endings = [{"owner": owner, "timeZone": zone, "start": Journey("", start, zone, owner).at(1),
            "endings": [day_ending(owner, (date(*start) - date(1970, 1, 1)).days, day) for day in range(1, 81)]}
           for owner, zone, start in [
               (OWNER, JERSEY, (2026, 10, 8)), (OWNER, JERSEY, (2026, 10, 9)), (OWNER, "Australia/Sydney", (2026, 10, 8)),
               ("0A0B0C0D-0E0F-4000-8000-000000000001", JERSEY, (2026, 10, 8)),
               ("00000000-0000-0000-0000-000000000000", "GMT", (1970, 1, 1)),
               ("FFFFFFFF-FFFF-4FFF-BFFF-FFFFFFFFFFFF", "America/New_York", (2031, 2, 28))]]

out = {"about": "Generated by test-vectors/generate-progress.py; run by the Swift tests and meant for the Android "
                "tests. Instants are ISO 8601. A progress step states everything Challenge.progress(asOf:) "
                "returns; docs/progress-rules.md explains each value.",
       "constants": {"length": LENGTH, "milestones": MILESTONES, "comebackRun": COMEBACK_RUN,
                     "dropsPerRequirement": DROPS_PER_REQUIREMENT, "completeDayBonus": COMPLETE_DAY_BONUS,
                     "dayEndings": DAY_ENDINGS,
                     "stages": [{"name": name, "firstDay": first, "lastDay": last} for name, first, last in STAGES]},
       "cases": cases, "levels": levels, "weekStarts": week_starts, "stages": stages, "dayEndings": endings}


def line(value): return json.dumps(value, ensure_ascii=False, separators=(", ", ": "))
def lines(values, indent): return ",\n".join(" " * indent + line(value) for value in values)


# One step or table row to a line: small enough to commit, and a change still reads as a diff.
text = "{\n" + "".join(f' "{key}": {line(out[key])},\n' for key in ("about", "constants")) + ' "cases": [\n'
text += ",\n".join(
    "  {" + line({key: value for key, value in case.items() if key != "steps"})[1:-1] + ', "steps": [\n'
    + lines(case["steps"], 3) + "\n  ]}" for case in cases) + "\n ]"
for key in ("levels", "weekStarts", "stages", "dayEndings"):
    text += f',\n "{key}": [\n' + lines(out[key], 2) + "\n ]"
text += "\n}\n"
assert json.loads(text) == out
path = Path(__file__).with_name("progress-rules.json")
path.write_text(text)
checks = sum(step["op"] == "progress" for case in cases for step in case["steps"])
print(f"{path.name}: {len(cases)} cases, {checks} progress checks, {len(endings)} ending sequences")
