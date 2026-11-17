#!/usr/bin/env python3
"""Local-only ScreenCaptureKit validation of our synthetic process window."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import statistics
import subprocess
import sys

POC = Path(__file__).resolve().parent
REPO = POC.parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--evidence-dir", type=Path, default=POC / "output/evidence")
EVIDENCE = parser.parse_args().evidence_dir.resolve()
EVIDENCE.mkdir(parents=True, exist_ok=True)


def run(name, argv):
    result = subprocess.run(argv, cwd=POC, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    cleaned = result.stdout.replace(str(REPO), "<REPO>").replace(str(Path.home()), "<USER_HOME>")
    (EVIDENCE / name).write_text(cleaned)
    print(f"{name}: exit={result.returncode}", flush=True)
    if result.returncode:
        lines = [s for s in cleaned.splitlines() if ("error:" in s or '"status":"fail"' in s) and len(s) < 500]
        print("\n".join(lines) if lines else cleaned[-2000:], flush=True)
        sys.exit(result.returncode)
    return result.stdout


def capture(argv):
    return subprocess.check_output(argv, cwd=POC, text=True, stderr=subprocess.STDOUT).strip()


hardware = json.loads(capture(["system_profiler", "SPHardwareDataType", "-json"]))["SPHardwareDataType"][0]
environment = {"hardware": {k: hardware.get(k) for k in ["machine_name", "machine_model", "chip_type", "physical_memory"]},
               "os": capture(["sw_vers"]), "xcode": capture(["xcodebuild", "-version"]), "swift": capture(["swift", "--version"]),
               "baseSHA": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=REPO, text=True).strip(),
               "scope": "SCShareableContent.currentProcess + exact synthetic own window only",
               "permissionRequest": "Not called in automatic mode", "desktopCapture": "Not run", "sandbox": False,
               "signing": "local ad-hoc experiment; no team or release identity"}
(EVIDENCE / "environment.json").write_text(json.dumps(environment, indent=2) + "\n")
paths = [POC / "Package.swift", POC / "build.sh", POC / "verify.py", *POC.glob("Sources/**/*"), *POC.glob("Tests/**/*")]
(EVIDENCE / "source-sha256.json").write_text(json.dumps({str(p.relative_to(REPO)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(paths) if p.is_file()}, indent=2) + "\n")
test_output = run("tests.log", ["swift", "test"])
cases = re.findall(r"Test Case .* (passed|failed|skipped) \(", test_output)
if not cases or any(c != "passed" for c in cases):
    print("Actual XCTest cases rejected.", flush=True)
    sys.exit(1)
(EVIDENCE / "test-summary.json").write_text(json.dumps({"total": len(cases), "passed": len(cases), "failed": 0, "skipped": 0}, indent=2) + "\n")
run("release-build.log", ["bash", "build.sh"])
app = POC / "output/ScreenCapturePoC.app"
run("signature.log", ["codesign", "--verify", "--strict", "--verbose=2", str(app)])
trials = []; capture_metrics = []
for trial in range(1, 4):
    output = run(f"native-run-{trial}.jsonl", [str(app / "Contents/MacOS/ScreenCapturePoC"), "--self-test"])
    records = [json.loads(s) for s in output.splitlines() if s.startswith("{")]
    summaries = [r for r in records if {"total", "passed", "failed", "skipped"} <= r.keys()]
    if len(summaries) != 1 or not summaries[0]["total"] or summaries[0]["passed"] != summaries[0]["total"] or summaries[0]["failed"] or summaries[0]["skipped"]:
        print("Native summary rejected: " + json.dumps(summaries), flush=True)
        sys.exit(1)
    trials.extend(summaries); capture_metrics.extend(r for r in records if "captureSeconds" in r)
    print(f"Native trial {trial}: " + json.dumps(summaries[0]), flush=True)
if len(capture_metrics) != 3:
    print("Missing actual synthetic-window capture metrics.", flush=True)
    sys.exit(1)
latencies = [r["captureSeconds"] for r in capture_metrics]
(EVIDENCE / "capture-summary.json").write_text(json.dumps({"trials": trials, "samples": capture_metrics,
    "latencySeconds": {"sampleCount": 3, "min": min(latencies), "median": statistics.median(latencies), "max": max(latencies)},
    "performanceAcceptance": "Not reviewed; no desktop/large-image/idle-energy claim"}, indent=2) + "\n")
negative = subprocess.run([str(app / "Contents/MacOS/ScreenCapturePoC"), "--negative-control"], cwd=POC,
                          text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
(EVIDENCE / "harness-negative-control.jsonl").write_text(negative.stdout.replace(str(REPO), "<REPO>").replace(str(Path.home()), "<USER_HOME>"))
negative_records = [json.loads(s) for s in negative.stdout.splitlines() if s.startswith("{")]
if negative.returncode != 1 or len(negative_records) != 1 or negative_records[0].get("failed") != 1:
    print("Expected failure-control exit1/failed1 was not preserved.", flush=True)
    sys.exit(1)
print("Intentional negative control: exit1 preserved (expected).", flush=True)
print(f"XCTest {len(cases)} passed. Local self-process evidence saved.", flush=True)
