#!/usr/bin/env python3
"""Says where the main thread's time went in a Time Profiler trace (docs/ios-performance.md).

  xcrun xctrace record --device <simulator id> --template 'Time Profiler' --attach <pid> \
      --time-limit 30s --output run.trace
  perf-profile.py run.trace [--thread main] [--top 40] [--under <text>] [--from s] [--to s]

Prints the processor time of each function with everything it calls (inclusive), heaviest first,
for the main thread (or every thread with --thread all). --under keeps only samples whose stack
has a function containing the text. Times are milliseconds of processor time, not of the clock.
"""
import argparse, subprocess, sys, xml.etree.ElementTree as ET
from collections import defaultdict

parser = argparse.ArgumentParser()
parser.add_argument("trace")
parser.add_argument("--thread", default="main")
parser.add_argument("--top", type=int, default=40)
parser.add_argument("--under")
parser.add_argument("--from", dest="start", type=float, default=0)
parser.add_argument("--to", dest="end", type=float, default=1e9)
parser.add_argument("--leaf", action="store_true", help="self time instead of inclusive")
arguments = parser.parse_args()

if arguments.trace.endswith(".xml"):
    # An export kept from an earlier look at the same trace.
    xml = open(arguments.trace, "rb").read()
else:
    xml = subprocess.run(["xcrun", "xctrace", "export", "--input", arguments.trace, "--xpath",
                          '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]'],
                         capture_output=True, check=True).stdout
known = {}


def resolve(element):
    """xctrace writes each value once with an id and refers to it afterwards."""
    if element is None:
        return None
    if "ref" in element.attrib:
        return known[element.attrib["ref"]]
    if "id" in element.attrib:
        known[element.attrib["id"]] = element
    return element


inclusive, total, threads = defaultdict(float), 0.0, defaultdict(float)
for row in ET.fromstring(xml).iter("row"):
    # Every element with an id, however deep, before anything refers to it.
    for element in row.iter():
        if "id" in element.attrib:
            known[element.attrib["id"]] = element
    time = resolve(row.find("sample-time"))
    thread = resolve(row.find("thread"))
    weight = resolve(row.find("weight"))
    backtrace = resolve(row.find("tagged-backtrace") if row.find("tagged-backtrace") is not None else row.find("backtrace"))
    if thread is None or weight is None or backtrace is None:
        continue
    frames = [resolve(frame) for frame in backtrace.findall("frame")]
    names = [frame.attrib.get("name", "?") for frame in frames]
    ms = int(weight.text) / 1e6
    seconds = int(time.text) / 1e9
    label = thread.attrib.get("fmt", "")
    threads[label.split(" 0x")[0]] += ms
    if arguments.thread == "main" and "Main Thread" not in label:
        continue
    if not arguments.start <= seconds <= arguments.end:
        continue
    if arguments.under and not any(arguments.under in name for name in names):
        continue
    total += ms
    for name in ([names[0]] if arguments.leaf else set(names)):
        inclusive[name] += ms

print(f"{total:.0f} ms of processor time in the samples kept. By thread, the whole trace:")
for label, ms in sorted(threads.items(), key=lambda item: -item[1])[:8]:
    print(f"  {ms:8.0f} ms  {label}")
print()
for name, ms in sorted(inclusive.items(), key=lambda item: -item[1])[:arguments.top]:
    print(f"{ms:8.0f} ms {100 * ms / max(total, 1):5.1f}%  {name[:150]}")
