#!/usr/bin/env python3
"""Build and verify the local synthetic named-pasteboard experiment."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import statistics
import subprocess
import sys
import tempfile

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
        print("\n".join(lines) if lines else cleaned[-2500:], flush=True)
        sys.exit(result.returncode)
    return result.stdout


def capture(argv):
    return subprocess.check_output(argv, cwd=POC, text=True, stderr=subprocess.STDOUT).strip()


hardware = json.loads(capture(["system_profiler", "SPHardwareDataType", "-json"]))["SPHardwareDataType"][0]
environment = {
    "hardware": {key: hardware.get(key) for key in ["machine_name", "machine_model", "chip_type", "physical_memory", "number_processors"]},
    "os": capture(["sw_vers"]), "xcode": capture(["xcodebuild", "-version"]), "swift": capture(["swift", "--version"]),
    "baseSHA": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=REPO, text=True).strip(),
    "scope": "unique named NSPasteboard + synthetic fixtures; general never accessed",
    "distribution": "SwiftPM CLI, ad-hoc linked executable; no app bundle/team/entitlements",
    "sandbox": False, "generalPrivacyPrompts": "Not run",
}
(EVIDENCE / "environment.json").write_text(json.dumps(environment, ensure_ascii=False, indent=2) + "\n")
source_paths = [POC / "Package.swift", POC / "verify.py", *POC.glob("Sources/**/*"), *POC.glob("Tests/**/*")]
manifest = {str(p.relative_to(REPO)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(source_paths) if p.is_file()}
(EVIDENCE / "source-sha256.json").write_text(json.dumps(manifest, indent=2) + "\n")
test_output = run("tests.log", ["swift", "test"])
test_cases = re.findall(r"Test Case .* (passed|failed|skipped) \(", test_output)
if not test_cases or any(value != "passed" for value in test_cases):
    print("XCTest actual-case counts rejected.", flush=True)
    sys.exit(1)
(EVIDENCE / "test-summary.json").write_text(json.dumps({"total": len(test_cases), "passed": len(test_cases), "failed": 0, "skipped": 0}, indent=2) + "\n")
run("release-build.log", ["swift", "build", "-c", "release"])
binary_dir = Path(capture(["swift", "build", "-c", "release", "--show-bin-path"]))
binary = binary_dir / "ClipboardPoC"
run("signature.log", ["codesign", "--verify", "--strict", "--verbose=2", str(binary)])
samples = []
summaries = []
for trial in range(1, 4):
    output = run(f"native-run-{trial}.jsonl", [str(binary), "--self-test"])
    records = [json.loads(line) for line in output.splitlines() if line.startswith("{")]
    summary = [r for r in records if {"total", "passed", "failed", "skipped"} <= r.keys()]
    if len(summary) != 1 or summary[0]["total"] == 0 or summary[0]["passed"] != summary[0]["total"] or summary[0]["failed"] or summary[0]["skipped"]:
        print("Native summary rejected: " + json.dumps(summary), flush=True)
        sys.exit(1)
    summaries.extend(summary)
    samples.extend(r for r in records if "idleSample" in r)
    print(f"Native trial {trial}: " + json.dumps(summary[0]), flush=True)
if len(samples) != 9:
    print("Expected nine actual idle samples.", flush=True)
    sys.exit(1)


def stats(key):
    values = [s[key] for s in samples if key in s]
    return {"sampleCount": len(values), "min": min(values), "median": statistics.median(values), "max": max(values)} if values else {"sampleCount": 0, "status": "Not available"}


performance = {"independentLaunches": 3, "intervalSeconds": stats("seconds"), "processCPUPercent": stats("processCPUPercent"),
               "residentBytes": stats("residentBytes"), "interruptWakeupsPerSecond": stats("interruptWakeupsPerSecond"),
               "platformIdleWakeupsPerSecond": stats("platformIdleWakeupsPerSecond"), "pollsPerInterval": stats("polls"),
               "payloadReadCallsPerInterval": stats("payloadReadCalls"), "trials": summaries,
               "acceptanceBudget": "TBD; not a performance acceptance result"}
(EVIDENCE / "performance-summary.json").write_text(json.dumps(performance, indent=2) + "\n")
with tempfile.TemporaryDirectory(prefix="WeavePivotClipboardRestart-") as synthetic_root:
    cache_root = Path(synthetic_root) / "owned-cache"
    for phase in ["write", "clear", "empty"]:
        output = run(f"cache-process-{phase}.jsonl", [str(binary), f"--fixture-cache-{phase}", str(cache_root)])
        records = [json.loads(line) for line in output.splitlines() if line.startswith("{")]
        if len(records) != 1 or records[0].get("passed") != 1 or records[0].get("failed") != 0:
            print("Synthetic cache process result rejected.", flush=True)
            sys.exit(1)
print(f"XCTest: {len(test_cases)} passed. Evidence saved.", flush=True)
