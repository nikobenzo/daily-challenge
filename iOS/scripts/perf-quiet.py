#!/usr/bin/env python3
"""Measures one built app on a simulator with no test runner attached (docs/ios-performance.md).

  perf-quiet.py <simulator id> <app> <output folder> [--arguments "-fixture-sync synced"] [--round launch|screens]

The app is launched with a fixture and `-perf-probe`, and driven by notifications (`PerfProbe.drive`):
no touch, no accessibility. `screens` (the default) reads idle, scrolling and showing each tab, and
ticks and pours; `launch` starts the app five times on the history the first start left and reads
how long each start took. Writes results.json, which perf-report.py prints and compares.
"""
import argparse, json, subprocess, sys, time
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("device"); parser.add_argument("app"); parser.add_argument("out")
parser.add_argument("--arguments", default="-jug-still")
parser.add_argument("--fixture", default="todayLived")
parser.add_argument("--round", default="screens")
options = parser.parse_args()
out = Path(options.out).resolve(); out.mkdir(parents=True, exist_ok=True)
probe = out / "probe.json"
bundle = "app.daily-challenge.ios"
sequence = 0


def simctl(*arguments, check=True):
    return subprocess.run(["xcrun", "simctl", *arguments], check=check, capture_output=True, text=True).stdout


def post(name):
    simctl("spawn", options.device, "notifyutil", "-p", f"{bundle}.perf.{name}")


def launch(store):
    global sequence
    simctl("terminate", options.device, bundle, check=False)
    time.sleep(1)
    probe.unlink(missing_ok=True)
    sequence = 0
    simctl("launch", options.device, bundle, "-fixture", options.fixture, "-fixture-store", store,
           "-perf-probe", str(probe), *options.arguments.split())


def reading():
    global sequence
    post("dump")
    deadline = time.time() + 10
    while time.time() < deadline:
        try:
            value = json.loads(probe.read_text())
            if value["seq"] > sequence:
                sequence = value["seq"]
                return value
        except (OSError, ValueError, KeyError):
            pass
        time.sleep(0.02)
    sys.exit("The app did not answer the probe")


results = []


def measure(step, actions, body):
    before, started = reading(), time.time()
    body()
    seconds, after = time.time() - started, reading()
    record = {"step": step, "actions": actions, "seconds": seconds, "footprint": after["footprint"],
              "longestPassCPU": after["longestPassCPU"], "longestPassWall": after["longestPassWall"]}
    for key in ("cpuMain", "cpuProcess", "passes", "over8ms", "over17ms", "over50ms", "over100ms", "over250ms"):
        record[key] = after[key] - before[key]
    record["counts"] = {k: v - before["counts"].get(k, 0) for k, v in after["counts"].items() if v != before["counts"].get(k, 0)}
    if not results:
        record["marks"] = after["marks"]
    results.append(record)


def repeat(name, count, pause):
    def body():
        for index in range(count):
            post(name if isinstance(name, str) else name[index % len(name)])
            time.sleep(pause)
    return body


simctl("install", options.device, options.app)
if options.round == "launch":
    launch("shared")
    time.sleep(8)
    starts = []
    for _ in range(5):
        launch("reopen")
        time.sleep(7)
        starts.append(reading()["marks"])
    simctl("terminate", options.device, bundle, check=False)
    (out / "launches.json").write_text(json.dumps(starts, indent=1))
    names = sorted(starts[0], key=lambda name: starts[0][name]["wall"])
    print("Launch on a saved history, five starts: median (lowest to highest)")
    for name in names:
        for key, unit, scale in (("wall", "s since the process began", 1), ("cpuMain", "ms of main thread", 1000)):
            values = sorted(start[name][key] * scale for start in starts if name in start)
            print(f"  {name:24} {values[len(values) // 2]:9.3f} ({values[0]:.3f} to {values[-1]:.3f}) {unit}")
    sys.exit(0)

launch("shared")
time.sleep(8)
for tab in ("today", "journey", "me"):
    if tab != "today":
        measure(f"{tab}: first show", 1, repeat(f"tab.{tab}", 1, 3))
    measure(f"{tab}: idle", 0, lambda: time.sleep(10))
    measure(f"{tab}: scroll", 6, repeat("scroll", 6, 2))
    if tab == "today":
        measure("today: tick", 8, repeat("tick", 8, 1.5))
        measure("today: glass", 8, repeat(["pour", "undo"], 8, 1.5))
measure("today: show", 1, repeat("tab.today", 1, 3))
measure("all: switch tabs", 9, repeat(["tab.journey", "tab.me", "tab.today"], 9, 1))
simctl("terminate", options.device, bundle, check=False)
(out / "results.json").write_text(json.dumps(results, indent=1))
subprocess.run([sys.executable, str(Path(__file__).with_name("perf-report.py")), str(out / "results.json")], check=True)
