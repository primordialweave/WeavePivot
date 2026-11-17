#!/usr/bin/env python3
"""Local-only evidence runner. Never captures screens or reads clipboard/user files."""
from pathlib import Path
import argparse
import hashlib
import json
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
    sanitized = result.stdout.replace(str(REPO), "<REPO>").replace(str(Path.home()), "<USER_HOME>")
    (EVIDENCE / name).write_text(sanitized)
    print(f"{name}: exit={result.returncode}", flush=True)
    if result.returncode:
        lines = sanitized.splitlines()
        errors = [line for line in lines if "error:" in line and len(line) < 500]
        print("\n".join(errors) if errors else sanitized[-3000:], flush=True)
        sys.exit(result.returncode)
    return result.stdout


hardware = json.loads(subprocess.check_output(["system_profiler", "SPHardwareDataType", "SPDisplaysDataType", "-json"], text=True))
device = hardware["SPHardwareDataType"][0]
environment = {
    "hardware": {key: device.get(key) for key in ("machine_name", "machine_model", "chip_type", "physical_memory", "number_processors")},
    "os": subprocess.check_output(["sw_vers"], text=True).strip(),
    "xcode": subprocess.check_output(["xcodebuild", "-version"], text=True).strip(),
    "swift": subprocess.check_output(["swift", "--version"], text=True, stderr=subprocess.STDOUT).strip(),
    "baseSHA": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=REPO, text=True).strip(),
    "sandbox": False,
    "signing": "ad-hoc local experiment",
    "capture": "none",
}
(EVIDENCE / "environment.json").write_text(json.dumps(environment, indent=2, ensure_ascii=False) + "\n")
source_paths = [POC / "Package.swift", POC / "build.sh", POC / "verify.py", *POC.glob("Sources/**/*"), *POC.glob("Tests/**/*")]
manifest = {str(p.relative_to(REPO)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(source_paths) if p.is_file()}
# Capture source identity even when a later build/check fails.
(EVIDENCE / "source-sha256.json").write_text(json.dumps(manifest, indent=2) + "\n")
run("unit-tests.log", ["swift", "test"])
run("release-build.log", ["bash", "build.sh"])
app = POC / "output/NotchWindowPoC.app"
run("signature.log", ["codesign", "--verify", "--strict", "--verbose=2", str(app)])
for trial in range(1, 4):
    name = "native-smoke.jsonl" if trial == 1 else f"native-smoke-run-{trial}.jsonl"
    smoke = run(name, [str(app / "Contents/MacOS/NotchWindowPoC"), "--smoke"])
    records = [json.loads(line) for line in smoke.splitlines() if line.startswith("{")]
    summaries = [record for record in records if {"total", "passed", "failed", "skipped"} <= record.keys()]
    if len(summaries) != 1 or summaries[0]["total"] == 0 or summaries[0]["failed"] != 0 or summaries[0]["skipped"] != 0 or summaries[0]["passed"] != summaries[0]["total"]:
        print("Native smoke summary rejected: " + json.dumps(summaries), flush=True)
        sys.exit(1)
    print(f"Native trial {trial}: " + json.dumps(summaries[0]), flush=True)
print("Evidence files saved.", flush=True)
