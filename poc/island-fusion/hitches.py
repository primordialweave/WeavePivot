#!/usr/bin/env python3
"""Measures real late frames with Instruments while the frame probe replays transitions.

Local only. Never captures screen contents, the clipboard or user files. The island opens and
closes on the notched display for about 30 seconds per configuration, after a quiet lead-in.

Each configuration is started through LaunchServices (`open`), because the way a process is
started changes which CPU cores it gets, and is then recorded by attaching `xctrace` with the
Hitches and os_signpost instruments.

What the Hitches instrument calls a hitch covers the whole display: its rows are labelled with
the attached process even when that process drew nothing, and a stall in one process is
reported shorter when other content keeps the display refreshing. So the island's late frames
are read from the same recording's frame lifetimes instead: a frame the island committed to is
late when it stayed in the pipeline at least one display frame longer than the steady state
and the island's picture skipped at least one refresh because of it.
It is charged to the island's main thread only if a main-thread pass longer than one frame ran
while it was being produced. That comes from the probe's run-loop record, lined up with the
recording through the probe's signposts. A planted block of known length checks the chain.

Raw recordings stay under output/ and are not evidence: they hold system-wide display events
and the names of other running processes.
"""
from pathlib import Path
import argparse
import hashlib
import json
import os
import shutil
import statistics
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

POC = Path(__file__).resolve().parent
REPO = POC.parent.parent
APP = POC / "output/IslandFusionPoC.app"
RECORDINGS = POC / "output/hitches"
PROCESS = "IslandFusionPoC"
SUBSYSTEM = "local.weavepivot.poc.island-fusion"
CRASHES = Path.home() / "Library/Logs/DiagnosticReports"
STALL_MS = 60
CONFIGS = [
    # Positive control first: a main-thread block of known length at a known place. If the
    # chain from recording to attribution cannot find it, nothing after it means anything.
    ("control-stall", ["--probe-stall-ms", str(STALL_MS)]),
    # Default and no-bloom alternate, so that drift in the machine's state hits both alike.
    ("default-1", []),
    ("no-bloom-1", ["--bloom-ms", "0"]),
    ("default-2", []),
    ("no-bloom-2", ["--bloom-ms", "0"]),
    ("default-3", []),
    ("no-bloom-3", ["--bloom-ms", "0"]),
    ("reduce-motion", ["--reduce-motion"]),
    ("reduce-transparency", ["--reduce-transparency"]),
    ("outline-only", ["--outline-only"]),
]
QUIET_SECONDS = 8

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("--evidence-dir", type=Path, default=POC / "output/evidence-hitches")
parser.add_argument("--lead-in", type=float, default=15, help="quiet seconds before the first transition")
parser.add_argument("--only", nargs="*", help="configuration names to run; default is all")
parser.add_argument("--reanalyze", action="store_true", help="skip recording and analyse the recordings already on disk")
options = parser.parse_args()
EVIDENCE = options.evidence_dir.resolve()
EVIDENCE.mkdir(parents=True, exist_ok=True)
RECORDINGS.mkdir(parents=True, exist_ok=True)


def fail(message):
    print(message, flush=True)
    sys.exit(1)


def sanitize(text):
    return text.replace(str(REPO), "<REPO>").replace(str(Path.home()), "<USER_HOME>")


def running():
    found = subprocess.run(["pgrep", "-x", PROCESS], capture_output=True, text=True)
    return found.stdout.split()


def crash_reports():
    return {p.name for p in CRASHES.glob(f"{PROCESS}-*")} if CRASHES.is_dir() else set()


def table(recording, schema):
    """Rows of one exported table as {column: (raw text, formatted text)}.

    xctrace writes each distinct cell once with an `id` and refers back to it with `ref`.
    """
    xpath = f'/trace-toc/run[@number="1"]/data/table[@schema="{schema}"]'
    done = subprocess.run(["xcrun", "xctrace", "export", "--input", str(recording), "--xpath", xpath],
                          capture_output=True, text=True)
    if done.returncode != 0:
        fail(f"Export of {schema} failed: " + sanitize(done.stderr)[-400:])
    cells = {}
    rows = []
    for node in ET.fromstring(done.stdout).iter("node"):
        columns = [column.findtext("mnemonic") for column in node.find("schema").findall("col")]
        for element in node.findall("row"):
            row = {}
            for name, cell in zip(columns, element):
                if "ref" in cell.attrib:
                    cell = cells[cell.attrib["ref"]]
                for inner in cell.iter():
                    if "id" in inner.attrib:
                        cells.setdefault(inner.attrib["id"], inner)
                row[name] = ((cell.text or "").strip(), cell.attrib.get("fmt", ""))
            rows.append(row)
    return rows


def text(cell):
    return cell[0] or cell[1]


def record_once(name, extra):
    """One launch and one recording. Returns None, or why the recording has to be thrown away."""
    if running():
        fail(f"{PROCESS} is already running. Quit it first; two panels would share the notch.")
    recording = RECORDINGS / f"{name}.trace"
    if recording.exists():
        shutil.rmtree(recording)
    out, err = RECORDINGS / f"{name}.stdout", RECORDINGS / f"{name}.stderr"
    for path in (out, err):
        path.unlink(missing_ok=True)
    arguments = ["--frame-probe", "--probe-delay", f"{options.lead_in:g}", *extra]
    subprocess.run(["open", "-n", "-a", str(APP), "--stdout", str(out), "--stderr", str(err), "--args", *arguments], check=True)
    deadline = time.time() + 5
    while not (pids := running()) and time.time() < deadline:
        time.sleep(0.1)
    if len(pids) != 1:
        fail(f"Expected one {PROCESS} process after launch, found {len(pids)}")
    limit = int(options.lead_in + 75)
    command = ["xcrun", "xctrace", "record", "--instrument", "Hitches", "--instrument", "os_signpost",
               "--attach", pids[0], "--output", str(recording), "--no-prompt", "--time-limit", f"{limit}s"]
    try:
        # xctrace can sit forever after the target has exited, and its own --time-limit does
        # not end it then. Seen once in about twenty recordings.
        done = subprocess.run(command, capture_output=True, text=True, timeout=limit + 60)
    except subprocess.TimeoutExpired:
        subprocess.run(["pkill", "-x", PROCESS])
        return f"xctrace was still running {limit + 60} s after it started and was killed"
    log = sanitize(done.stdout + done.stderr)
    (EVIDENCE / f"xctrace-{name}.log").write_text(log)
    deadline = time.time() + 5
    while running() and time.time() < deadline:
        time.sleep(0.1)
    if running():
        subprocess.run(["pkill", "-x", PROCESS])
        return f"{PROCESS} was still running after the recording ended"
    if done.returncode != 0 or "Target app exited" not in log:
        return "xctrace did not end with the target exiting: " + " ".join(log.split())[-300:]
    return None


def record(name, extra):
    """Records until one attempt is usable. Returns the reasons earlier attempts were thrown away."""
    discarded = []
    while len(discarded) < 3:
        reason = record_once(name, extra)
        if reason is None:
            return discarded
        discarded.append(reason)
        print(f"{name}: recording thrown away and repeated: {reason}", flush=True)
        time.sleep(5)
    fail(f"{name}: three recordings in a row could not be used")


def analyse(name, extra, discarded=None):
    recording = RECORDINGS / f"{name}.trace"
    out = RECORDINGS / f"{name}.stdout"
    if not recording.exists() or not out.exists():
        fail(f"No recording on disk for {name}")
    lines = [line for line in out.read_text(errors="replace").splitlines() if line.startswith("{")]
    (EVIDENCE / f"probe-{name}.jsonl").write_text("\n".join(lines) + "\n")
    probes = {record.get("probe"): record for record in map(json.loads, lines)}
    if "frames" not in probes or "frames-timeline" not in probes:
        fail(f"{name}: the probe did not print both of its records")
    frames, timeline = probes["frames"], probes["frames-timeline"]
    frame_ms = 1000 / frames["displayMaxFPS"]

    # Clock alignment. The probe timed its marks itself and also emitted each one as a signpost.
    signposts = sorted((int(row["time"][0]), text(row["name"])) for row in table(recording, "os-signpost")
                       if text(row["subsystem"]) == SUBSYSTEM)
    marks = timeline["marks"]
    if [label for _, label in signposts] != [label for label, _ in marks] + ["probe-ended"]:
        fail(f"{name}: signposts in the recording do not match the probe's own marks")
    probe_ns = [seconds * 1e9 for _, seconds in marks] + [timeline["ended"] * 1e9]
    offsets = [mine - theirs for mine, (theirs, _) in zip(probe_ns, signposts)]
    offset = statistics.median(offsets)
    spread_us = (max(offsets) - min(offsets)) / 1000
    if spread_us > 1000:
        fail(f"{name}: probe and recording clocks disagree by {spread_us:.0f} us across the run")
    first, last = signposts[0][0], signposts[-1][0]
    seconds = (last - first) / 1e9
    # The quiet window stops a second short of the first transition: the probe starts its
    # display link half a second before it.
    quiet_to = first - 1e9
    quiet_from = max(0, quiet_to - QUIET_SECONDS * 1e9)

    # Main-thread passes longer than one display frame, as (start, end, ms) in recording time.
    stalls = sorted((end * 1e9 - offset - ms * 1e6, end * 1e9 - offset, ms)
                    for end, ms in timeline["passesOverHalfFrame"] if ms > frame_ms)

    lifetimes = {text(row["swap-id"]): (int(row["start"][0]), int(row["start"][0]) + int(row["duration"][0]))
                 for row in table(recording, "hitches-frame-lifetimes")}
    update_rows = table(recording, "hitches-updates")
    foreign_updates = sum(1 for row in update_rows if not row["process"][1].startswith(PROCESS))
    commits = [(int(row["start"][0]), int(row["start"][0]) + int(row["duration"][0]), text(row["swap-id"]))
               for row in update_rows if text(row["containment-level"]) == "0" and row["process"][1].startswith(PROCESS)]
    # A displayed frame is the island's when the recording ties one of the island's commits to it.
    island = sorted({lifetimes[swap] for _, _, swap in commits if swap in lifetimes}, key=lambda frame: frame[1])
    shown_before = {frame: island[index - 1][1] for index, frame in enumerate(island) if index > 0}
    # How long a commit normally takes to reach the glass, from the commits that sit inside their frame.
    to_glass = [(lifetimes[swap][1] - end) / 1e6 for start, end, swap in commits
                if swap in lifetimes and lifetimes[swap][0] <= start and end <= lifetimes[swap][1]]
    if len(to_glass) < 100:
        fail(f"{name}: too few island commits could be tied to a displayed frame")
    glass_ms = statistics.median(to_glass)

    def landed(frame):  # about when the island handed this frame over
        return frame[1] - glass_ms * 1e6

    measured = [frame for frame in island if first <= landed(frame) < last]
    steady_ms = statistics.median((shown - began) / 1e6 for began, shown in measured)

    def where(moment):
        index = max(i for i, (when, _) in enumerate(signposts) if when <= moment)
        label = signposts[index][1]
        return label, sum(1 for _, other in signposts[:index] if other == label)

    # An island frame is late when it stayed in the pipeline at least one display frame longer
    # than the steady state, and the island's previous picture stayed up at least one frame
    # longer because of it. Its lateness is the excess time in the pipeline. The second
    # condition drops frames whose commit merely landed at a different point between two
    # refreshes without the picture skipping one.
    late = []
    for began, shown in measured:
        lifetime = (shown - began) / 1e6
        held_ms = (shown - shown_before[(began, shown)]) / 1e6 if (began, shown) in shown_before else float("inf")
        if lifetime <= steady_ms + frame_ms / 2 or held_ms < frame_ms * 1.5:
            continue
        # Only a main-thread pass that ran while the frame was being produced can explain it.
        during = [ms for start, end, ms in stalls if start < landed((began, shown)) and end > began]
        label, rep = where(landed((began, shown)))
        late.append({"t": round((landed((began, shown)) - first) / 1e9, 4), "transition": label, "rep": rep,
                     "lifetimeMs": round(lifetime, 2), "latenessMs": round(lifetime - steady_ms, 2),
                     "previousPictureHeldMs": round(held_ms, 2) if held_ms != float("inf") else None,
                     "framesLate": max(1, round((lifetime - steady_ms) / frame_ms)),
                     "class": "main-thread" if during else "no-long-pass",
                     "longestPassMs": max(during, default=None)})

    def total(items):
        lateness = sum(item["latenessMs"] for item in items)
        return {"frames": len(items), "latenessMs": round(lateness, 2),
                "latenessMsPerSecond": round(lateness / seconds, 2),
                "displayFramesLate": sum(item["framesLate"] for item in items),
                "worstFrameMs": max((item["latenessMs"] for item in items), default=0)}

    by_main_thread = [item for item in late if item["class"] == "main-thread"]
    transitions = {}
    for label in dict.fromkeys(label for label, _ in marks):
        reps = sum(1 for other, _ in marks if other == label)
        mine = [item for item in by_main_thread if item["transition"] == label]
        per_rep = [round(sum(item["latenessMs"] for item in mine if item["rep"] == rep), 2) for rep in range(reps)]
        transitions[label] = {
            "reps": reps, "repsWithLateFrame": sum(1 for value in per_rep if value > 0),
            "latenessMsPerRep": per_rep, "firstRepMs": per_rep[0],
            "laterRepsMedianMs": statistics.median(per_rep[1:]) if reps > 1 else None,
            "laterRepsMaxMs": max(per_rep[1:], default=None),
            "worstFrameMs": max((item["latenessMs"] for item in mine), default=0),
            "lateFramesWithoutLongPass": sum(1 for item in late if item["transition"] == label and item["class"] == "no-long-pass"),
        }

    # What the instrument itself calls a hitch. These rows cover the whole display.
    rows = [(int(row["start"][0]), int(row["duration"][0]), text(row["swap-id"]), row["process"][1].startswith(PROCESS))
            for row in table(recording, "hitches")]

    def hitch_total(chosen, over):
        durations = [length / 1e6 for _, length, _, _ in chosen]
        return {"rows": len(durations), "totalMs": round(sum(durations), 2), "maxMs": round(max(durations, default=0), 2),
                "msPerSecond": round(sum(durations) / over, 2)}

    quiet_seconds = (quiet_to - quiet_from) / 1e9
    quiet_stalls = [ms for start, end, ms in stalls if quiet_from <= start and end < quiet_to]
    result = {
        "configuration": name,
        "arguments": ["--frame-probe", "--probe-delay", f"{options.lead_in:g}", *extra],
        "launch": "LaunchServices (open -n -a), recorded by xctrace --attach with Hitches + os_signpost",
        "frameMs": round(frame_ms, 3),
        "clock": {"signposts": len(signposts), "spreadMicroseconds": round(spread_us, 1)},
        "measured": {
            "seconds": round(seconds, 2),
            "displayFrames": sum(1 for began, shown in lifetimes.values() if first <= shown < last),
            "islandCommits": sum(1 for _, end, _ in commits if first <= end < last),
            "islandFrames": len(measured),
            "steadyLifetimeMs": round(steady_ms, 2),
            "commitToGlassMs": round(glass_ms, 2),
            "lateIslandFrames": total(late),
            "byMainThread": total(by_main_thread),
            # One frame late is 8 ms at 120 Hz. Two or more is the part more likely to be seen.
            "byMainThreadTwoFramesOrMore": total([item for item in by_main_thread if item["framesLate"] >= 2]),
            "withoutLongPass": total([item for item in late if item["class"] == "no-long-pass"]),
            "byTransition": transitions,
            "instrumentHitches": hitch_total([row for row in rows if first <= row[0] < last], seconds),
        },
        # The island is at rest here and commits nothing, so whatever the instrument reports
        # in this window is the rest of the desktop.
        "quiet": {
            "seconds": round(quiet_seconds, 2),
            "islandCommits": sum(1 for _, end, _ in commits if quiet_from <= end < quiet_to),
            "islandPassesOverOneFrame": len(quiet_stalls),
            "instrumentHitches": hitch_total([row for row in rows if quiet_from <= row[0] < quiet_to], quiet_seconds),
        },
        "instrument": {
            "hitchRows": len(rows),
            "rowsLabelledWithTheTarget": sum(1 for row in rows if row[3]),
            "rowsEndingWhenTheirFrameWasShown": sum(1 for start, length, swap, _ in rows
                                                    if swap in lifetimes and abs(start + length - lifetimes[swap][1]) <= 1_000_000),
            "islandCommitsNotTiedToAFrame": sum(1 for _, _, swap in commits if swap not in lifetimes),
            "updateRowsFromOtherProcesses": foreign_updates,
        },
        "probe": {key: frames[key] for key in ("wallSeconds", "cpuPercent", "passes", "passMaxMs", "passP99Ms",
                                              "passesOverOneFrame", "passesOverTwoFrames", "inkCanvasDraws",
                                              "reduceMotion", "reduceTransparency", "outlineOnly", "stallMs", "bloomMs", "peakRSSMB")},
        "scheduling": timeline["scheduling"],
        "loadAverage1m": round(os.getloadavg()[0], 2) if not options.reanalyze else None,
        "discardedRecordings": discarded,
        "lateFrames": late,
        "instrumentHitchRows": [[round((start - first) / 1e9, 4), round(length / 1e6, 2)] for start, length, _, _ in rows],
    }
    if "--probe-stall-ms" in extra:
        # Every planted block must come back as a late island frame, charged to the main thread
        # and at least as long as the block.
        found = [max((item["latenessMs"] for item in by_main_thread
                      if item["transition"] == "to-expanded" and item["rep"] == rep
                      and (item["longestPassMs"] or 0) >= STALL_MS), default=0)
                 for rep in range(transitions["to-expanded"]["reps"])]
        hitch_rows = [max((length / 1e6 for start, length, _, _ in rows
                           if first <= start < last and where(start) == ("to-expanded", rep)), default=0)
                      for rep in range(len(found))]
        result["control"] = {
            "plantedBlockMs": STALL_MS, "at": "start of every to-expanded step", "reps": len(found),
            "latenessMsPerRep": found,
            "repsFound": sum(1 for value in found if value >= STALL_MS),
            # For comparison: the longest row the instrument itself reported in each of those steps.
            "instrumentLongestHitchMsPerRep": [round(value, 2) for value in hitch_rows],
            "passed": all(value >= STALL_MS for value in found),
        }
    (EVIDENCE / f"hitches-{name}.json").write_text(json.dumps(result, indent=1, ensure_ascii=False) + "\n")
    return result


def environment():
    hardware = json.loads(subprocess.check_output(["system_profiler", "SPHardwareDataType", "-json"], text=True))
    device = hardware["SPHardwareDataType"][0]
    battery = subprocess.check_output(["pmset", "-g", "batt"], text=True)
    return {
        "hardware": {key: device.get(key) for key in ("machine_name", "machine_model", "chip_type", "physical_memory", "number_processors")},
        "os": subprocess.check_output(["sw_vers"], text=True).strip(),
        "xcode": subprocess.check_output(["xcodebuild", "-version"], text=True).strip(),
        "xctrace": subprocess.check_output(["xcrun", "xctrace", "version"], text=True).strip(),
        "power": "AC" if "'AC Power'" in battery else "battery",
        "baseSHA": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=REPO, text=True).strip(),
        "sourceTracked": bool(subprocess.check_output(["git", "ls-files", "--", str(POC)], cwd=REPO, text=True).strip()),
        "leadInSeconds": options.lead_in,
        "signing": "ad-hoc local experiment",
        "capture": "none",
    }


chosen = [config for config in CONFIGS if not options.only or config[0] in options.only]
if not chosen:
    fail("No configuration matches --only")
before = crash_reports()
if not options.reanalyze:
    (EVIDENCE / "environment.json").write_text(json.dumps(environment(), indent=2, ensure_ascii=False) + "\n")
    sources = [POC / "Package.swift", POC / "build.sh", POC / "verify.py", POC / "hitches.py",
               *POC.glob("Sources/**/*"), *POC.glob("Tests/**/*")]
    manifest = {str(p.relative_to(REPO)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(sources) if p.is_file()}
    (EVIDENCE / "source-sha256.json").write_text(json.dumps(manifest, indent=2) + "\n")
    built = subprocess.run(["bash", "build.sh"], cwd=POC, capture_output=True, text=True)
    if built.returncode != 0:
        fail(sanitize(built.stdout + built.stderr)[-2000:])

results = []
for name, extra in chosen:
    discarded = None if options.reanalyze else record(name, extra)
    result = analyse(name, extra, discarded)
    results.append(result)
    m, quiet = result["measured"], result["quiet"]
    print(f"{name}: island frames late {m['lateIslandFrames']['frames']} of {m['islandFrames']} "
          f"({m['byMainThread']['frames']} by main thread, {m['byMainThread']['latenessMs']} ms, worst {m['byMainThread']['worstFrameMs']} ms; "
          f"{m['withoutLongPass']['frames']} without a long pass) | instrument rows {m['instrumentHitches']['rows']} "
          f"({m['instrumentHitches']['totalMs']} ms) in {m['seconds']} s, quiet window {quiet['instrumentHitches']['rows']} rows "
          f"in {quiet['seconds']} s | P-core share {result['scheduling'].get('performanceCoreShare')}"
          + (f" | {len(discarded)} recording(s) thrown away first" if discarded else ""), flush=True)
    if "control" in result:
        print("control: " + json.dumps(result["control"]), flush=True)

summary_path = EVIDENCE / "hitches-summary.json"
summary = json.loads(summary_path.read_text()) if summary_path.exists() and options.only else {}
for result in results:
    summary[result["configuration"]] = {key: value for key, value in result.items()
                                        if key not in ("lateFrames", "instrumentHitchRows")}
summary_path.write_text(json.dumps(summary, indent=1, ensure_ascii=False) + "\n")

time.sleep(3)  # Crash reports are written a moment after the process dies.
crash_path = EVIDENCE / "crash-reports.log"
# With --only this run adds to an evidence set that is already there.
earlier = json.loads(crash_path.read_text())["newCrashReports"] if crash_path.exists() and options.only else []
new_crashes = sorted(set(earlier) | (crash_reports() - before))
crash_path.write_text(json.dumps({"newCrashReports": new_crashes}, indent=2) + "\n")
(EVIDENCE / "process-cleanup.log").write_text(json.dumps({"leftoverProcesses": len(running())}) + "\n")
problems = []
if new_crashes:
    problems.append("new crash reports: " + json.dumps(new_crashes))
if running():
    problems.append(f"{PROCESS} is still running")
for result in results:
    if result["quiet"]["islandCommits"] != 0:
        problems.append(f"{result['configuration']}: the island drew during the quiet window")
    if "control" in result and not result["control"]["passed"]:
        problems.append("the planted block was not found in full")
if problems:
    fail("\n".join(problems))
print("Evidence files saved.", flush=True)
