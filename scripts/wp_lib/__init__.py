"""Shared Python standard-library engineering toolkit for WeavePivot."""

from __future__ import annotations

from pathlib import Path
import platform

ROOT = Path(__file__).resolve().parent.parent.parent
LSREGISTER = (
    "/System/Library/Frameworks/CoreServices.framework/Frameworks/"
    "LaunchServices.framework/Support/lsregister"
)

REQUIRED_DEPLOYMENT_TARGET = "26.0"  # ADR-007
REQUIRED_SWIFT_LANGUAGE_MODE = "6"  # ADR-007
HOST_ARCH = (
    "arm64"
    if platform.machine().lower() in ("arm64", "aarch64")
    else platform.machine()
)

BUNDLE_IDENTIFIERS: dict[str, str] = {
    "WeavePivot": "com.willxue.pw.weavepivot",
    "WeavePivotTests": "com.willxue.pw.weavepivot.tests",
    "WeaveJSCWorker": "com.willxue.pw.weavepivot.jscworker",
}

DEV_BUNDLE_IDENTIFIERS: dict[str, str] = {
    "WeavePivot": "com.willxue.pw.weavepivot.dev",
    "WeavePivotTests": "com.willxue.pw.weavepivot.dev.tests",
    "WeaveJSCWorker": "com.willxue.pw.weavepivot.dev.jscworker",
}

ALLOWED_DEBUG_APP_ENTITLEMENTS: set[str] = {
    "com.apple.security.personal-information.calendars",
    "com.apple.security.personal-information.location",
    "com.apple.security.automation.apple-events",
    "com.apple.security.device.bluetooth",
    "com.apple.security.get-task-allow",
}

ALLOWED_RELEASE_APP_ENTITLEMENTS: set[str] = {
    "com.apple.security.personal-information.calendars",
    "com.apple.security.personal-information.location",
    "com.apple.security.automation.apple-events",
    "com.apple.security.device.bluetooth",
}

ALLOWED_DEBUG_WORKER_ENTITLEMENTS: set[str] = {
    "com.apple.security.app-sandbox",
    "com.apple.security.cs.allow-jit",
    "com.apple.security.get-task-allow",
}

ALLOWED_RELEASE_WORKER_ENTITLEMENTS: set[str] = {
    "com.apple.security.app-sandbox",
    "com.apple.security.cs.allow-jit",
}

GITHUB_REPO = "primordialweave/WeavePivot"
HOMEBREW_TAP_REPO = "primordialweave/homebrew-tap"
HOMEBREW_TAP_NAME = "primordialweave/tap"
HOMEBREW_CASK_TOKEN = "weavepivot"

