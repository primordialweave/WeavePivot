"""Unified Mach-O, Swift compiler log, codesign, entitlements, and LaunchServices verification."""

from __future__ import annotations

from contextlib import nullcontext
from pathlib import Path
import os
import plistlib
import re
import shutil
import subprocess
import sys

from . import (
    ALLOWED_DEBUG_APP_ENTITLEMENTS,
    ALLOWED_DEBUG_WORKER_ENTITLEMENTS,
    ALLOWED_RELEASE_APP_ENTITLEMENTS,
    ALLOWED_RELEASE_WORKER_ENTITLEMENTS,
    BUNDLE_IDENTIFIERS,
    LSREGISTER,
    REQUIRED_DEPLOYMENT_TARGET,
    REQUIRED_SWIFT_LANGUAGE_MODE,
    ROOT,
)

SWIFT_WARNING_RE = re.compile(r"^.*\.swift:\d+:\d+: warning:.*$", re.M)
SWIFT_VERSION_FLAG_RE = re.compile(r"-swift-version\s+(\S+)")
HARDENED_RUNTIME_RE = re.compile(r"flags=0x[0-9a-fA-F]+\(([^)]*,)?runtime(,[^)]*)?\)")
SEMVER_RE = re.compile(r"^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$")


class VerificationError(RuntimeError):
    """Raised when a native build, signing, or bundle invariant fails."""


def sanitize_text(value: str, root: Path = ROOT) -> str:
    """Scrub local absolute paths, UUIDs, and device IDs before persisting logs."""
    value = value.replace(str(root), "<REPO>").replace(str(Path.home()), "<USER_HOME>")
    value = re.sub(
        r"\b[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\b", "<UUID>", value
    )
    return re.sub(r"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{16}\b", "<DEVICE_ID>", value)


def find_swift_warnings(log_text: str, *, sanitize: bool = True) -> list[str]:
    matches = [m.group(0).strip() for m in SWIFT_WARNING_RE.finditer(log_text)]
    if sanitize:
        matches = [sanitize_text(line) for line in matches]
    return sorted(set(matches))


def assert_no_swift_warnings(
    stage_name: str, log_text: str, *, allow_warnings: bool = False
) -> list[str]:
    warnings = find_swift_warnings(log_text)
    if warnings and not allow_warnings:
        preview = "\n".join(f"  {line}" for line in warnings[:20])
        raise VerificationError(
            f"Swift compiler warnings rejected in {stage_name} ({len(warnings)}):\n{preview}"
        )
    if warnings:
        print(
            f"Warning: {len(warnings)} Swift compiler warning(s) noted in {stage_name} (allowed).",
            flush=True,
        )
    return warnings


def extract_swift_version_flags(log_text: str) -> list[str]:
    return sorted(set(SWIFT_VERSION_FLAG_RE.findall(log_text)))


def assert_swift6_only(
    stage_name: str,
    log_text: str,
    *,
    incremental: bool = False,
    required_mode: str = REQUIRED_SWIFT_LANGUAGE_MODE,
) -> list[str]:
    flags = extract_swift_version_flags(log_text)
    if not incremental and not flags:
        raise VerificationError(
            f"{stage_name} build log missing required '-swift-version {required_mode}' compiler invocation."
        )
    non_matching = [flag for flag in flags if flag != required_mode]
    if non_matching:
        raise VerificationError(
            f"{stage_name} build log contains non-Swift-{required_mode} language mode flag(s): {non_matching}"
        )
    return flags


def run_streaming(
    cmd: list[str],
    *,
    cwd: Path = ROOT,
    log_path: Path | None = None,
    env: dict[str, str] | None = None,
    echo: bool = True,
    sanitize: bool = False,
) -> tuple[int, str]:
    """Stream and flush logs while the command runs; return raw output for validation."""
    if log_path is not None:
        log_path.parent.mkdir(parents=True, exist_ok=True)
    chunks: list[str] = []
    with (log_path.open("w", encoding="utf-8") if log_path is not None else nullcontext()) as log_file:
        with subprocess.Popen(
            cmd, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, errors="replace",
        ) as proc:
            assert proc.stdout is not None
            for line in proc.stdout:
                chunks.append(line)
                visible_line = sanitize_text(line) if sanitize else line
                if log_file is not None:
                    log_file.write(visible_line)
                    log_file.flush()
                if echo:
                    sys.stdout.write(visible_line)
                    sys.stdout.flush()
            returncode = proc.wait()
    output = "".join(chunks)
    return returncode, output


def read_macho_archs(binary_path: Path) -> list[str]:
    out = subprocess.check_output(
        ["lipo", "-archs", str(binary_path)], text=True, stderr=subprocess.STDOUT
    ).strip()
    return out.split()


def read_macho_minos(binary_path: Path, arch: str | None = None) -> list[str]:
    cmd = ["xcrun", "vtool"]
    if arch:
        cmd.extend(["-arch", arch])
    cmd.extend(["-show-build", str(binary_path)])
    res = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if res.returncode != 0:
        raise VerificationError(
            f"vtool failed for {binary_path.name} ({arch or 'all'}): {res.stdout.strip()}"
        )
    return sorted(set(re.findall(r"^\s*minos\s+(\S+)\s*$", res.stdout, re.M)))


def verify_macho_binaries(
    app_path: Path,
    *,
    require_universal: bool = False,
    required_architectures: tuple[str, ...] | None = None,
    required_minos: str = REQUIRED_DEPLOYMENT_TARGET,
) -> dict[str, list[str]]:
    """Verify WeavePivot and embedded WeaveJSCWorker architectures and minimum macOS version."""
    macos_dir = app_path / "Contents/MacOS"
    app_binary = macos_dir / "WeavePivot"
    worker_binary = macos_dir / "WeaveJSCWorker"
    for required_bin in (app_binary, worker_binary):
        if not required_bin.is_file():
            raise VerificationError(f"Missing required binary: {required_bin}")

    expected_architectures = ("arm64", "x86_64") if require_universal else required_architectures
    minos_map: dict[str, list[str]] = {}
    for item in sorted(macos_dir.iterdir()) + sorted((app_path / "Contents/Frameworks").glob("*.dylib")):
        if not item.is_file():
            continue
        archs = read_macho_archs(item)
        if expected_architectures:
            if set(archs) != set(expected_architectures):
                raise VerificationError(
                    f"Expected {' + '.join(expected_architectures)} slices for {item.name}, found: {' '.join(archs)}"
                )
            found_minos: set[str] = set()
            for arch in expected_architectures:
                slice_minos = read_macho_minos(item, arch=arch)
                if slice_minos != [required_minos]:
                    raise VerificationError(
                        f"Unexpected minimum macOS version {slice_minos} for {item.name} ({arch}); expected [{required_minos}]"
                    )
                found_minos.update(slice_minos)
            minos_map[item.name] = sorted(found_minos)
        else:
            found = read_macho_minos(item)
            if found != [required_minos]:
                raise VerificationError(
                    f"Unexpected minimum macOS version {found} for {item.name}; expected [{required_minos}]"
                )
            minos_map[item.name] = found
    return minos_map


def read_localized_info(path: Path) -> dict:
    """Xcode can emit UTF-16 strings with a UTF-8 XML declaration. Normalize without changing the signed file."""
    if Path("/usr/bin/plutil").is_file():
        result = subprocess.run(
            ["/usr/bin/plutil", "-convert", "xml1", "-o", "-", str(path)],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False,
        )
        if result.returncode:
            raise VerificationError(f"Invalid localized InfoPlist.strings in {path.parent.name}")
        localized = plistlib.loads(result.stdout)
    else:
        try:
            localized = plistlib.loads(path.read_bytes())
        except Exception as exc:
            raise VerificationError(f"Invalid localized InfoPlist.strings in {path.parent.name}: {exc}") from exc
    if not isinstance(localized, dict):
        raise VerificationError(f"Expected a localized dictionary in {path.parent.name}")
    return localized


def verify_info_plist(
    app_path: Path,
    *,
    expected_bundle_id: str = BUNDLE_IDENTIFIERS["WeavePivot"],
    expected_version: str | None = None,
    require_lsui: bool = True,
    expected_localized_names: dict[str, str] | None = None,
) -> dict[str, object]:
    plist_path = app_path / "Contents/Info.plist"
    if not plist_path.is_file():
        raise VerificationError(f"Missing Info.plist at {plist_path}")
    info = plistlib.loads(plist_path.read_bytes())
    bundle_id = info.get("CFBundleIdentifier")
    version = str(info.get("CFBundleShortVersionString", ""))
    lsui = info.get("LSUIElement")

    if bundle_id != expected_bundle_id:
        raise VerificationError(
            f"Unexpected CFBundleIdentifier={bundle_id!r}, expected {expected_bundle_id!r}"
        )
    if not SEMVER_RE.match(version):
        raise VerificationError(
            f"Invalid CFBundleShortVersionString={version!r} (expected semver X.Y.Z[-prerelease])"
        )
    if expected_version is not None and version != expected_version:
        raise VerificationError(
            f"Info.plist version={version!r} does not match expected version={expected_version!r}"
        )
    if require_lsui and lsui is not True:
        raise VerificationError(f"Expected LSUIElement=true, got {lsui!r}")
    if info.get("LSHasLocalizedDisplayName") is not True:
        raise VerificationError(
            f"Expected LSHasLocalizedDisplayName=true, got {info.get('LSHasLocalizedDisplayName')!r}"
        )
    display_name = str(info.get("CFBundleDisplayName", "")).strip()
    if not display_name:
        raise VerificationError("Missing or empty CFBundleDisplayName in Info.plist")

    localized_names = expected_localized_names or {
        "en": "WeavePivot",
        "zh-Hans": "织枢",
    }
    for locale, expected_name in localized_names.items():
        strings_path = app_path / f"Contents/Resources/{locale}.lproj/InfoPlist.strings"
        if not strings_path.is_file():
            raise VerificationError(f"Missing localized InfoPlist.strings at {strings_path}")
        localized = read_localized_info(strings_path)
        for key in ("NSLocationUsageDescription", "NSBluetoothAlwaysUsageDescription",
                    "NSAppleEventsUsageDescription", "NSCalendarsFullAccessUsageDescription", "NSCalendarsUsageDescription"):
            if key in info and (not isinstance(localized.get(key), str) or not localized[key].strip()):
                raise VerificationError(f"Missing {locale} permission description for {key}")
        for key in ("CFBundleDisplayName", "CFBundleName"):
            actual = localized.get(key)
            if actual != expected_name:
                raise VerificationError(
                    f"Unexpected {locale} InfoPlist.strings {key}={actual!r}, expected {expected_name!r}"
                )
    return info


def read_codesign_info(path: Path, *, include_requirements: bool = False) -> str:
    cmd = ["codesign", "-dvvv" if include_requirements else "-dv", "--verbose=4"]
    if include_requirements:
        cmd.extend(["--requirements", "-"])
    cmd.append(str(path))
    res = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if res.returncode != 0:
        raise VerificationError(f"codesign -dv failed for {path}: {res.stdout.strip()}")
    return res.stdout


def read_codesign_entitlements(path: Path) -> dict[str, object]:
    res = subprocess.run(
        ["codesign", "-d", "--entitlements", "-", "--xml", str(path)],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if res.returncode != 0:
        raise VerificationError(
            f"codesign entitlement read failed for {path}: {res.stderr.decode('utf-8', 'replace').strip()}"
        )
    if not res.stdout.strip():
        return {}
    return plistlib.loads(res.stdout)


def verify_codesign_strict(path: Path, *, deep: bool = True) -> str:
    cmd = ["codesign", "--verify"]
    if deep:
        cmd.append("--deep")
    cmd.extend(["--strict", "--verbose=2", str(path)])
    res = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if res.returncode != 0:
        raise VerificationError(f"codesign --verify failed for {path}:\n{res.stdout}")
    return res.stdout


def verify_release_bundle(
    app_path: Path,
    *,
    distribution: bool = False,
    sign_id: str | None = None,
    expected_worker_bundle_id: str | None = None,
) -> dict[str, object]:
    """Enforce strict Release signing, Hardened Runtime, zero get-task-allow, and worker App Sandbox."""
    worker_binary = app_path / "Contents/MacOS/WeaveJSCWorker"
    if not worker_binary.is_file():
        raise VerificationError(f"Missing embedded helper binary: {worker_binary}")

    verify_codesign_strict(app_path, deep=True)
    app_info = read_codesign_info(app_path, include_requirements=True)
    if not HARDENED_RUNTIME_RE.search(app_info):
        raise VerificationError("Release bundle does not enable Hardened Runtime.")

    if distribution:
        if not re.search(r"^Authority=Developer ID Application: ", app_info, re.M) or not re.search(
            r"^TeamIdentifier=[A-Z0-9]{10}$", app_info, re.M
        ):
            raise VerificationError(
                "Production distribution requires a Developer ID Application signature and 10-char TeamIdentifier."
            )

    app_ents = read_codesign_entitlements(app_path)
    if "com.apple.security.get-task-allow" in app_ents:
        raise VerificationError("Release bundle unexpectedly contains get-task-allow entitlement.")
    unexpected_app_keys = sorted(set(app_ents.keys()) - ALLOWED_RELEASE_APP_ENTITLEMENTS)
    if unexpected_app_keys:
        raise VerificationError(
            f"Release bundle contains unexpected entitlement keys: {unexpected_app_keys}"
        )
    if app_ents.get("com.apple.security.personal-information.calendars") is not True:
        raise VerificationError(
            "Release bundle missing Hardened Runtime calendar entitlement "
            "(com.apple.security.personal-information.calendars)."
        )

    verify_codesign_strict(worker_binary, deep=False)
    worker_info = read_codesign_info(worker_binary, include_requirements=False)
    if not HARDENED_RUNTIME_RE.search(worker_info):
        raise VerificationError("WeaveJSCWorker does not enable Hardened Runtime.")
    if expected_worker_bundle_id is not None:
        id_match = re.search(r"^Identifier=(.+)$", worker_info, re.M)
        actual_worker_id = id_match.group(1).strip() if id_match else ""
        if actual_worker_id != expected_worker_bundle_id:
            raise VerificationError(
                f"Unexpected WeaveJSCWorker Identifier={actual_worker_id!r}, expected {expected_worker_bundle_id!r}"
            )

    worker_ents = read_codesign_entitlements(worker_binary)
    if worker_ents.get("com.apple.security.app-sandbox") is not True:
        raise VerificationError(
            f"WeaveJSCWorker com.apple.security.app-sandbox must be true (got: {worker_ents.get('com.apple.security.app-sandbox')!r})"
        )
    if "com.apple.security.get-task-allow" in worker_ents:
        raise VerificationError("WeaveJSCWorker unexpectedly contains get-task-allow entitlement.")
    unexpected_worker_keys = sorted(set(worker_ents.keys()) - ALLOWED_RELEASE_WORKER_ENTITLEMENTS)
    if unexpected_worker_keys:
        raise VerificationError(
            f"WeaveJSCWorker Release entitlements contain unexpected keys: {unexpected_worker_keys}"
        )

    if sign_id and sign_id != "-":
        if re.search(r"^Signature=adhoc$", app_info, re.M):
            raise VerificationError("Expected non-adhoc signature when signing with local certificate.")
        if re.search(r"^# designated => .*cdhash", app_info, re.M):
            raise VerificationError("Designated requirement is still pinned to volatile cdhash.")

    team_match = re.search(r"^TeamIdentifier=(.+)$", app_info, re.M)
    auth_match = re.search(r"^Authority=(.+)$", app_info, re.M)
    return {
        "authority": auth_match.group(1).strip() if auth_match else "adhoc",
        "teamIdentifier": team_match.group(1).strip() if team_match else "not set",
        "appEntitlements": app_ents,
        "workerEntitlements": worker_ents,
    }


def verify_debug_bundle(app_path: Path) -> tuple[dict[str, object], dict[str, object]]:
    """Verify Debug app bundle and sandboxed WeaveJSCWorker signatures and entitlements."""
    worker_binary = app_path / "Contents/MacOS/WeaveJSCWorker"
    if not worker_binary.is_file():
        raise VerificationError(f"Missing embedded helper binary: {worker_binary}")

    verify_codesign_strict(app_path, deep=True)
    app_ents = read_codesign_entitlements(app_path)
    unexpected_debug_app_keys = sorted(set(app_ents.keys()) - ALLOWED_DEBUG_APP_ENTITLEMENTS)
    if unexpected_debug_app_keys:
        raise VerificationError(f"Unexpected ordinary-app entitlement keys: {unexpected_debug_app_keys}")

    verify_codesign_strict(worker_binary, deep=False)
    worker_ents = read_codesign_entitlements(worker_binary)
    unexpected_worker_keys = sorted(set(worker_ents.keys()) - ALLOWED_DEBUG_WORKER_ENTITLEMENTS)
    if worker_ents.get("com.apple.security.app-sandbox") is not True or unexpected_worker_keys:
        raise VerificationError(
            f"WeaveJSCWorker Debug entitlements rejected (missing app-sandbox or unexpected keys): {worker_ents}"
        )
    return app_ents, worker_ents


def resign_inside_out(
    app_path: Path,
    identity: str,
    *,
    timestamp: bool = True,
    app_entitlements: Path = ROOT / "WeavePivot/Resources/WeavePivot.entitlements",
    worker_entitlements: Path = ROOT / "WeavePivot/WeaveJSCWorker/WeaveJSCWorker.entitlements",
    worker_bundle_id: str = BUNDLE_IDENTIFIERS["WeaveJSCWorker"],
) -> None:
    """Re-sign nested binaries, sandboxed WeaveJSCWorker, and top-level .app inside-out."""
    ts_flag = "--timestamp" if timestamp and identity != "-" else "--timestamp=none"

    for nested_rel in ("Contents/Frameworks", "Contents/PlugIns", "Contents/XPCServices"):
        nested_dir = app_path / nested_rel
        if not nested_dir.is_dir():
            continue
        candidates: list[Path] = []
        for path in nested_dir.rglob("*"):
            if path.suffix in {".dylib", ".framework", ".xpc", ".appex"}:
                candidates.append(path)
        candidates.sort(key=lambda p: len(p.parts), reverse=True)
        for item in candidates:
            subprocess.run(
                ["codesign", "--force", "--options", "runtime", ts_flag, "--sign", identity, str(item)],
                check=True,
            )

    worker_binary = app_path / "Contents/MacOS/WeaveJSCWorker"
    if worker_binary.is_file():
        subprocess.run(
            [
                "codesign",
                "--force",
                "--options",
                "runtime",
                ts_flag,
                "--identifier",
                worker_bundle_id,
                "--entitlements",
                str(worker_entitlements),
                "--sign",
                identity,
                str(worker_binary),
            ],
            check=True,
        )

    app_sign_cmd = [
        "codesign",
        "--force",
        "--options",
        "runtime",
        ts_flag,
    ]
    if app_entitlements.is_file():
        app_sign_cmd.extend(["--entitlements", str(app_entitlements)])
    app_sign_cmd.extend(["--sign", identity, str(app_path)])
    subprocess.run(app_sign_cmd, check=True)


def discover_local_signing_identity(override: str | None = None) -> tuple[str, str]:
    """Discover best available local signing identity without ever hardcoding personal certs.

    Order:
      1. Explicit override ($WEAVE_SIGN_IDENTITY / CLI flag)
      2. First valid "Developer ID Application:" identity in login Keychain
      3. First valid "Apple Development:" identity in login Keychain
      4. First valid local self-signed identity matching "WeavePivot" in login Keychain
      5. Fallback to "-" (ad-hoc)
    """
    res = subprocess.run(
        ["security", "find-identity", "-v", "-p", "codesigning"],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    identities_text = res.stdout if res.returncode == 0 else ""

    if override:
        if override == "-":
            return "-", "adhoc"
        for line in identities_text.splitlines():
            if override in line:
                if "Developer ID Application:" in line:
                    return override, "developer-id"
                if "Apple Development:" in line:
                    return override, "apple-development"
                return override, "self-signed"
        return override, "custom"

    entry_rx = re.compile(r'^\s*\d+\)\s+([0-9A-Fa-f]{40})\s+"([^"]+)"', re.M)
    entries = entry_rx.findall(identities_text)

    for sha1, name in entries:
        if name.startswith("Developer ID Application:"):
            return sha1, "developer-id"
    for sha1, name in entries:
        if name.startswith("Apple Development:"):
            return sha1, "apple-development"
    for sha1, name in entries:
        if "weavepivot" in name.lower():
            return sha1, "self-signed"
    return "-", "adhoc"


def unregister_app_if_present(derived_root: Path) -> None:
    if not Path(LSREGISTER).is_file() or not derived_root.exists():
        return
    if derived_root.suffix == ".app" and derived_root.is_dir():
        subprocess.run(
            [LSREGISTER, "-u", str(derived_root)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return
    for app_bundle in sorted(derived_root.glob("Build/Products/*/*.app")):
        subprocess.run(
            [LSREGISTER, "-u", str(app_bundle)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )


def clean_derived_data(derived_root: Path) -> None:
    unregister_app_if_present(derived_root)
    if derived_root.exists():
        resolved = derived_root.resolve()
        if resolved in {Path("/"), ROOT.resolve()}:
            raise VerificationError(f"Refusing to delete unsafe path: {resolved}")
        shutil.rmtree(derived_root)


def sync_launch_services(
    canonical_app: Path, bundle_id: str = BUNDLE_IDENTIFIERS["WeavePivot"]
) -> None:
    """Prune stale LaunchServices registrations for bundle_id and register canonical_app."""
    if not canonical_app.is_dir():
        raise VerificationError(f"Canonical app not found at {canonical_app}")

    print(f"[LS] Pruning stale LaunchServices registrations for {bundle_id}...", flush=True)
    canonical_real = os.path.realpath(str(canonical_app))
    dump = subprocess.check_output(
        [LSREGISTER, "-dump"], text=True, errors="ignore"
    )
    stale: set[str] = set()
    id_rx = re.compile(rf"^identifier:\s+{re.escape(bundle_id)}(?:\s|$)", re.M)
    path_rx = re.compile(r"^path:\s+(.+?)\s+\(0x[0-9a-f]+\)\s*$", re.M)
    for block in dump.split("-" * 80):
        if id_rx.search(block):
            for m in path_rx.finditer(block):
                p = m.group(1)
                real = os.path.realpath(p) if os.path.exists(p) else p
                if real != canonical_real and p != str(canonical_app):
                    stale.add(p)

    for p in sorted(stale):
        subprocess.run(
            [LSREGISTER, "-u", p],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    subprocess.run([LSREGISTER, "-f", str(canonical_app)], check=True)
    print(
        f"    Unregistered {len(stale)} stale entry(s); registered {canonical_app}",
        flush=True,
    )

    swift_probe = (
        "import AppKit; "
        f'let ws = NSWorkspace.shared; let id = "{bundle_id}"; '
        'let p = ws.urlForApplication(withBundleIdentifier: id)?.path ?? "nil"; '
        'let c = ws.urlsForApplications(withBundleIdentifier: id).count; '
        r'print("\(c)|\(p)")'
    )
    resolved = subprocess.check_output(["swift", "-e", swift_probe], text=True).strip()
    count, _, primary = resolved.partition("|")
    print(f"[LS] Active registrations: {count} | Primary: {primary}", flush=True)
    if primary != str(canonical_app) and os.path.realpath(primary) != canonical_real:
        print(
            f"Warning: LaunchServices primary path ({primary}) differs from {canonical_app}.\n"
            "         Another copy of WeavePivot.app may still exist outside .build (e.g. /Applications).",
            file=sys.stderr,
            flush=True,
        )
