#!/usr/bin/env python3
"""Local-only evidence runner. Never captures screens or reads clipboard/user files.

Injected samples and a private stand-in pasteboard only. A real drag from another app
cannot be automated without a permission, so that part is in TEST_CHECKLIST.md.
"""
from pathlib import Path
import argparse
import hashlib
import json
import re
import subprocess
import sys
import time

POC = Path(__file__).resolve().parent
REPO = POC.parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--evidence-dir", type=Path, default=POC / "output/evidence")
EVIDENCE = parser.parse_args().evidence_dir.resolve()
EVIDENCE.mkdir(parents=True, exist_ok=True)
CRASHES = Path.home() / "Library/Logs/DiagnosticReports"


def crash_reports():
    return {p.name for p in CRASHES.glob("DragMagnetPoC-*")} if CRASHES.is_dir() else set()


def fail(message):
    print(message, flush=True)
    sys.exit(1)


def run(name, argv, expect=0):
    result = subprocess.run(argv, cwd=POC, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    sanitized = result.stdout.replace(str(REPO), "<REPO>").replace(str(Path.home()), "<USER_HOME>")
    (EVIDENCE / name).write_text(sanitized)
    print(f"{name}: exit={result.returncode}", flush=True)
    if result.returncode != expect:
        lines = sanitized.splitlines()
        errors = [line for line in lines if "error:" in line and len(line) < 500]
        fail("\n".join(errors) if errors else sanitized[-3000:])
    return result.stdout


def records(text):
    return [json.loads(line) for line in text.splitlines() if line.startswith("{")]


before = crash_reports()
hardware = json.loads(subprocess.check_output(["system_profiler", "SPHardwareDataType", "-json"], text=True))
device = hardware["SPHardwareDataType"][0]
environment = {
    "hardware": {key: device.get(key) for key in ("machine_name", "machine_model", "chip_type", "physical_memory", "number_processors")},
    "os": subprocess.check_output(["sw_vers"], text=True).strip(),
    "xcode": subprocess.check_output(["xcodebuild", "-version"], text=True).strip(),
    "swift": subprocess.check_output(["swift", "--version"], text=True, stderr=subprocess.STDOUT).strip(),
    "baseSHA": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=REPO, text=True).strip(),
    "sourceTracked": bool(subprocess.check_output(["git", "ls-files", "--", str(POC)], cwd=REPO, text=True).strip()),
    "sandbox": False,
    "signing": "ad-hoc local experiment",
    "capture": "none",
}
(EVIDENCE / "environment.json").write_text(json.dumps(environment, indent=2, ensure_ascii=False) + "\n")
source_paths = [POC / "Package.swift", POC / "build.sh", POC / "verify.py", *POC.glob("Sources/**/*"), *POC.glob("Tests/**/*")]
manifest = {str(p.relative_to(REPO)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(source_paths) if p.is_file()}
# Capture source identity even when a later build/check fails.
(EVIDENCE / "source-sha256.json").write_text(json.dumps(manifest, indent=2) + "\n")

tests = run("unit-tests.log", ["swift", "test"])
executed = re.findall(r"Executed (\d+) tests?, with (\d+) failures?", tests)
if not executed or int(executed[-1][0]) == 0 or int(executed[-1][1]) != 0:
    fail("Unit test summary rejected: " + json.dumps(executed[-1:] or "none"))
(EVIDENCE / "test-summary.json").write_text(json.dumps({"executed": int(executed[-1][0]), "failures": int(executed[-1][1])}) + "\n")
print(f"Unit tests: {executed[-1][0]} executed, {executed[-1][1]} failures", flush=True)

run("release-build.log", ["bash", "build.sh"])
app = POC / "output/DragMagnetPoC.app"
binary = str(app / "Contents/MacOS/DragMagnetPoC")
run("signature.log", ["codesign", "--verify", "--strict", "--verbose=2", str(app)])


def summary(text, keys):
    found = [record for record in records(text) if keys <= record.keys()]
    return found[0] if len(found) == 1 else None


smoke_keys = {"total", "passed", "failed", "skipped"}
check_ids = None
for trial in range(1, 4):
    smoke = run(f"native-smoke-run-{trial}.jsonl", [binary, "--smoke"])
    result = summary(smoke, smoke_keys)
    if not result or result["total"] == 0 or result["failed"] != 0 or result["skipped"] != 0 or result["passed"] != result["total"]:
        fail("Native smoke summary rejected: " + json.dumps(result))
    # Round two could not time its drags, because most records carried no time.
    if any(not isinstance(record.get("t"), (int, float)) for record in records(smoke)):
        fail("A record without a timestamp")
    ids = [record["check"] for record in records(smoke) if "check" in record]
    if check_ids is not None and ids != check_ids:
        fail("Native smoke ran a different set of checks than the previous trial")
    check_ids = ids
    print(f"Native trial {trial}: " + json.dumps(result), flush=True)

# A failed check must reach the exit code, or every pass above means nothing.
negative = run("harness-negative-control.jsonl", [binary, "--smoke", "--negative-control"], expect=1)
result = summary(negative, smoke_keys)
failed = [record["check"] for record in records(negative) if record.get("status") == "fail"]
if not result or result["failed"] != 1 or failed != ["negative-control-must-fail"]:
    fail("Negative control rejected: " + json.dumps([result, failed]))
print("Negative control: exit 1 with exactly the planted failure", flush=True)

probes = [record for record in records(smoke) if "probe" in record]
facts = [record for record in records(smoke) if "dragPasteboardAccessBehavior" in record]
# Observations, not pass/fail.
(EVIDENCE / "observations.json").write_text(json.dumps({"pollCost": probes, "systemFacts": facts}, indent=2) + "\n")

run("process-cleanup.log", ["pgrep", "-x", "DragMagnetPoC"], expect=1)
time.sleep(3)  # Crash reports are written a moment after the process dies.
new_crashes = sorted(crash_reports() - before)
(EVIDENCE / "crash-reports.log").write_text(json.dumps({"newCrashReports": new_crashes}, indent=2) + "\n")
if new_crashes:
    fail("New crash reports during this run: " + json.dumps(new_crashes))
print("Evidence files saved.", flush=True)
