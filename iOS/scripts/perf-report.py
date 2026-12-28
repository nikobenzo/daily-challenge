#!/usr/bin/env python3
"""Prints what iOS/scripts/perf-measure.sh measured (docs/ios-performance.md).

  perf-report.py results.json                     one run
  perf-report.py --compare before/ after/         medians of the runs in two folders, side by side

Processor time is in milliseconds. Per step: the main thread's and the whole app's processor time,
both divided by the number of taps or swipes when there are any, the longest unbroken piece of
main-thread work, how many such pieces were longer than a frame (8.3 ms, 16.7 ms), and the counts
the app kept: bodies of views that ran, saves, sync attempts, widget reloads.
"""
import json, statistics, sys
from pathlib import Path


def per_action(step, key):
    return step[key] * 1000 / max(1, step["actions"])


def counts(step):
    bodies = sum(v for k, v in step["counts"].items() if k[0].isupper())
    other = {k: v for k, v in step["counts"].items() if not k[0].isupper()}
    return bodies, other


def show(path):
    steps = json.loads(Path(path).read_text())
    marks = steps[0].get("marks", {})
    if marks:
        print("Launch (seconds since the process began; main-thread processor ms by then)")
        for name, mark in sorted(marks.items(), key=lambda item: item[1]["wall"]):
            print(f"  {name:24} {mark['wall']:7.3f} s   main {mark['cpuMain'] * 1000:7.1f} ms   app {mark['cpuProcess'] * 1000:7.1f} ms")
    print(f"{'step':34} {'n':>3} {'main ms':>9} {'app ms':>9} {'longest':>8} {'>8ms':>5} {'>17ms':>5} {'bodies':>7}  other counts")
    for step in steps:
        bodies, other = counts(step)
        n = step["actions"]
        scale = max(1, n)
        rest = ", ".join(f"{k} {v / scale:g}" for k, v in sorted(other.items()))
        print(f"{step['step']:34} {n:>3} {per_action(step, 'cpuMain'):>9.1f} {per_action(step, 'cpuProcess'):>9.1f} "
              f"{step['longestPassCPU'] * 1000:>8.1f} {step['over8ms']:>5} {step['over17ms']:>5} {bodies / scale:>7.1f}  {rest}")
    print(f"footprint at the end: {steps[-1]['footprint'] / 1e6:.1f} MB")


def load(folder):
    runs = [json.loads(path.read_text()) for path in sorted(Path(folder).glob("*/results.json"))]
    table = {}
    for run in runs:
        for step in run:
            table.setdefault(step["step"], []).append(step)
    return table, len(runs)


def median(steps, value):
    values = sorted(value(step) for step in steps)
    return statistics.median(values), values[0], values[-1]


def compare(before, after):
    old, old_runs = load(before)
    new, new_runs = load(after)
    print(f"{before}: {old_runs} runs; {after}: {new_runs} runs. Median (lowest to highest).")
    for title, value, unit in [
        ("Main-thread processor time per tap, swipe or step", lambda s: per_action(s, "cpuMain"), "ms"),
        ("Whole-app processor time per tap, swipe or step", lambda s: per_action(s, "cpuProcess"), "ms"),
        ("Longest unbroken piece of main-thread work", lambda s: s["longestPassCPU"] * 1000, "ms"),
        ("Pieces of main-thread work longer than 8.3 ms", lambda s: s["over8ms"], ""),
        ("Bodies of views run per tap, swipe or step", lambda s: counts(s)[0] / max(1, s["actions"]), ""),
    ]:
        print(f"\n{title}")
        print(f"  {'step':34} {'before':>26} {'after':>26}")
        for name in old:
            if name not in new:
                continue
            a, b = median(old[name], value), median(new[name], value)
            print(f"  {name:34} {a[0]:>9.1f} ({a[1]:.1f} to {a[2]:.1f}) {unit:2} {b[0]:>9.1f} ({b[1]:.1f} to {b[2]:.1f}) {unit}")
    print("\nOther counts per tap, swipe or step (first run of each)")
    for name in old:
        if name in new:
            a, b = counts(old[name][0])[1], counts(new[name][0])[1]
            scale = max(1, old[name][0]["actions"])
            keys = sorted(set(a) | set(b))
            if keys:
                print(f"  {name:34} " + ", ".join(f"{k} {a.get(k, 0) / scale:g} -> {b.get(k, 0) / scale:g}" for k in keys))


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--compare":
        compare(sys.argv[2], sys.argv[3])
    elif len(sys.argv) == 2:
        show(sys.argv[1])
    else:
        sys.exit(__doc__)
