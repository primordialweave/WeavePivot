#!/usr/bin/env python3
"""Verify the local Xcode native-shell baseline without user-data services."""
from pathlib import Path
import argparse
import hashlib
import json
import plistlib
import re
import statistics
import subprocess
import sys
import uuid

ROOT = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--evidence-dir", type=Path, default=ROOT / ".build/m0/evidence")
EVIDENCE = parser.parse_args().evidence_dir.resolve()
EVIDENCE.mkdir(parents=True, exist_ok=True)
DERIVED = ROOT / ".build/m0/AppDerivedData"
TEST_DERIVED = ROOT / ".build/m0/TestDerivedData"
RESULT = ROOT / ".build/m0" / ("Tests-" + uuid.uuid4().hex + ".xcresult")


def sanitize(value):
    value = value.replace(str(ROOT), "<REPO>").replace(str(Path.home()), "<USER_HOME>")
    value = re.sub(r"\b[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\b", "<UUID>", value)
    return re.sub(r"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{16}\b", "<DEVICE_ID>", value)


def run(name, argv):
    result = subprocess.run(argv, cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    cleaned = sanitize(result.stdout)
    (EVIDENCE / name).write_text(cleaned)
    print(f"{name}: exit={result.returncode}", flush=True)
    if result.returncode:
        errors = [s for s in cleaned.splitlines() if ("error:" in s or '"status":"fail"' in s) and len(s) < 500]
        print("\n".join(errors) if errors else cleaned[-3000:], flush=True)
        sys.exit(result.returncode)
    return result.stdout


def capture(argv):
    return subprocess.check_output(argv, cwd=ROOT, text=True, stderr=subprocess.STDOUT).strip()


REQUIRED_DEPLOYMENT_TARGET = "26.0"  # ADR-007
REQUIRED_SWIFT_LANGUAGE_MODE = "6"  # ADR-007
BUNDLE_IDENTIFIERS = {
    "WeavePivot": "com.willxue.pw.weavepivot",
    "WeavePivotTests": "com.willxue.pw.weavepivot.tests",
    "WeaveJSCWorker": "com.willxue.pw.weavepivot.jscworker",
}
TARGETS = set(BUNDLE_IDENTIFIERS)
SOURCES = ["verify-m0.py", "WeavePivot", "Tests", "WeavePivot.xcodeproj"]


def build_settings(configuration):
    """Resolved per-target settings, read from the project instead of written here by hand."""
    result = subprocess.run(["xcodebuild", "-project", "WeavePivot.xcodeproj", "-alltargets", "-configuration", configuration,
                             "-showBuildSettings", "-json"], cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    if result.returncode:
        print(f"Could not read the {configuration} build settings.", flush=True)
        sys.exit(result.returncode)
    keys = ["MACOSX_DEPLOYMENT_TARGET", "SWIFT_VERSION", "PRODUCT_BUNDLE_IDENTIFIER", "CODE_SIGN_IDENTITY"]
    return {entry["target"]: {key: entry["buildSettings"].get(key) for key in keys} for entry in json.loads(result.stdout)}


hardware = json.loads(capture(["system_profiler", "SPHardwareDataType", "-json"]))["SPHardwareDataType"][0]
environment = {"hardware": {k: hardware.get(k) for k in ["machine_name", "machine_model", "chip_type", "physical_memory", "number_processors"]},
               "os": capture(["sw_vers"]), "xcode": capture(["xcodebuild", "-version"]), "swift": capture(["swift", "--version"]),
               "baseSHA": capture(["git", "rev-parse", "HEAD"]),
               "uncommittedSourceChanges": bool(capture(["git", "status", "--porcelain", "--", *SOURCES])),
               "configuration": "Debug local development only",
               "deploymentBaseline": "see adr-007-baseline.json, read from the project and the built binaries",
               "identity": "ad-hoc local development signing, no team; the ADR-008 Developer ID identity is not applied yet",
               "services": "no feature or PoC imports, clipboard/capture/storage/permission services",
               "xcresultLocalPath": str(RESULT.relative_to(ROOT))}
(EVIDENCE / "environment.json").write_text(json.dumps(environment, indent=2) + "\n")
paths = [ROOT / "verify-m0.py", *ROOT.glob("WeavePivot/**/*.swift"), *ROOT.glob("WeavePivot/**/*.xcstrings"),
         *ROOT.glob("Tests/**/*.swift"), ROOT / "WeavePivot.xcodeproj/project.pbxproj", *ROOT.glob("WeavePivot.xcodeproj/xcshareddata/**/*.xcscheme")]
(EVIDENCE / "source-sha256.json").write_text(json.dumps({str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(paths) if p.is_file()}, indent=2) + "\n")
baseline = {"required": {"MACOSX_DEPLOYMENT_TARGET": REQUIRED_DEPLOYMENT_TARGET, "swiftLanguageMode": REQUIRED_SWIFT_LANGUAGE_MODE,
                         "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_IDENTIFIERS},
            "buildSettings": {configuration: build_settings(configuration) for configuration in ["Debug", "Release"]}}


def save_baseline():
    (EVIDENCE / "adr-007-baseline.json").write_text(json.dumps(baseline, indent=2) + "\n")


save_baseline()
drift = [f"{configuration}/{target}" for configuration, targets in baseline["buildSettings"].items()
         for target in sorted(TARGETS | targets.keys())
         if targets.get(target, {}).get("MACOSX_DEPLOYMENT_TARGET") != REQUIRED_DEPLOYMENT_TARGET
         or str(targets.get(target, {}).get("SWIFT_VERSION")).split(".")[0] != REQUIRED_SWIFT_LANGUAGE_MODE
         or targets.get(target, {}).get("PRODUCT_BUNDLE_IDENTIFIER") != BUNDLE_IDENTIFIERS.get(target)]
if drift:
    print("Project baseline rejected (deployment target, Swift language mode or bundle identifier): " + ", ".join(drift), flush=True)
    sys.exit(1)
common = ["xcodebuild", "-project", "WeavePivot.xcodeproj", "-scheme", "WeavePivot", "-configuration", "Debug",
          "-destination", "platform=macOS,arch=arm64", "-derivedDataPath", str(DERIVED)]
# An incremental build may compile nothing, so the log can only disprove the language mode.
baseline["swiftVersionFlagsInBuildLog"] = sorted(set(re.findall(r"-swift-version (\S+)", run("build.log", common + ["build"]))))
baseline["binaryMinimumOS"] = {item.name: sorted(set(re.findall(r"^\s*minos (\S+)\s*$", subprocess.run(
    ["xcrun", "vtool", "-show-build", str(item)], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT).stdout, re.M)))
    for item in sorted((DERIVED / "Build/Products/Debug/WeavePivot.app/Contents/MacOS").iterdir())}
baseline["builtInfoPlistBundleIdentifier"] = plistlib.loads(
    (DERIVED / "Build/Products/Debug/WeavePivot.app/Contents/Info.plist").read_bytes()).get("CFBundleIdentifier")
save_baseline()
if (not baseline["binaryMinimumOS"] or any(found != [REQUIRED_DEPLOYMENT_TARGET] for found in baseline["binaryMinimumOS"].values())
        or any(mode != REQUIRED_SWIFT_LANGUAGE_MODE for mode in baseline["swiftVersionFlagsInBuildLog"])
        or baseline["builtInfoPlistBundleIdentifier"] != BUNDLE_IDENTIFIERS["WeavePivot"]):
    print("Built-app baseline rejected (minimum OS, compiler flags or Info.plist identifier): " + json.dumps(baseline["binaryMinimumOS"]) + " "
          + json.dumps(baseline["swiftVersionFlagsInBuildLog"]) + " " + json.dumps(baseline["builtInfoPlistBundleIdentifier"]), flush=True)
    sys.exit(1)
test_command = common.copy()
test_command[test_command.index("-derivedDataPath") + 1] = str(TEST_DERIVED)
run("tests.log", test_command + ["-resultBundlePath", str(RESULT), "test"])
summary = json.loads(capture(["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(RESULT)]))
safe_summary = {k: summary.get(k) for k in ["totalTestCount", "passedTests", "failedTests", "skippedTests", "expectedFailures", "result"]}
(EVIDENCE / "test-summary.json").write_text(json.dumps(safe_summary, indent=2) + "\n")
if not summary.get("totalTestCount") or summary.get("passedTests") != summary.get("totalTestCount") or summary.get("failedTests") or summary.get("skippedTests") or summary.get("expectedFailures"):
    print("Xcode test summary rejected: " + json.dumps(safe_summary), flush=True)
    sys.exit(1)
app = DERIVED / "Build/Products/Debug/WeavePivot.app"
binary = app / "Contents/MacOS/WeavePivot"
run("signature.log", ["codesign", "--verify", "--strict", "--verbose=2", str(app)])
run("entitlements.log", ["codesign", "-d", "--entitlements", "-", "--xml", str(app)])
entitlement_result = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", str(app)], cwd=ROOT,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE)
entitlements = plistlib.loads(entitlement_result.stdout) if entitlement_result.stdout else {}
(EVIDENCE / "entitlements-summary.json").write_text(json.dumps(entitlements, indent=2) + "\n")
if any(key != "com.apple.security.get-task-allow" for key in entitlements):
    print("Unexpected ordinary-app entitlement keys: " + json.dumps(sorted(entitlements)), flush=True)
    sys.exit(1)
samples = []; trials = []
for trial in range(1, 4):
    output = run(f"native-run-{trial}.jsonl", [str(binary), "--smoke"])
    records = [json.loads(s) for s in output.splitlines() if s.startswith("{")]
    results = [r for r in records if {"total", "passed", "failed", "skipped"} <= r.keys()]
    if [r["bundleIdentifier"] for r in records if "bundleIdentifier" in r] != [BUNDLE_IDENTIFIERS["WeavePivot"]]:
        print("Running app reported an unexpected bundle identifier.", flush=True); sys.exit(1)
    if len(results) != 1 or not results[0]["total"] or results[0]["passed"] != results[0]["total"] or results[0]["failed"] or results[0]["skipped"]:
        print("Native result rejected: " + json.dumps(results), flush=True); sys.exit(1)
    trials.extend(results); samples.extend(r for r in records if "idleSample" in r)
    print(f"Native trial {trial}: " + json.dumps(results[0]), flush=True)
negative = subprocess.run([str(binary), "--negative-control"], cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
(EVIDENCE / "negative-control.jsonl").write_text(sanitize(negative.stdout))
negative_records = [json.loads(s) for s in negative.stdout.splitlines() if s.startswith("{")]
if negative.returncode != 1 or len(negative_records) != 1 or negative_records[0].get("failed") != 1:
    print("Expected failure-control exit1 was not preserved.", flush=True); sys.exit(1)
if len(samples) != 9:
    print("Missing nine actual idle samples.", flush=True); sys.exit(1)


def stats(key):
    values = [s[key] for s in samples if key in s]
    return {"sampleCount": len(values), "min": min(values), "median": statistics.median(values), "max": max(values)} if values else {"sampleCount": 0}


(EVIDENCE / "resource-summary.json").write_text(json.dumps({"trials": trials, "independentLaunches": 3,
    "intervalSeconds": stats("seconds"), "processCPUPercent": stats("processCPUPercent"), "residentBytes": stats("residentBytes"),
    "budget": "TBD; Debug shell baseline only, no performance acceptance"}, indent=2) + "\n")
print("Expected negative control exit1. Xcode/native evidence saved.", flush=True)
