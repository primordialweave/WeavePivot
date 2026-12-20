"""Local Release builder with isolated Dev variant, stable code signing, and LaunchServices hygiene.

Solves three macOS TCC / System Settings pitfalls during local development:
  1. Production vs Dev isolation: by default (`--variant dev`), builds `WeavePivot Dev.app`
     (`com.willxue.pw.weavepivot.dev`) with an independent worker sandbox ID, localized Dev name,
     distinct `DEV`-badged icon, `weavepivot-dev://` URL scheme, `Alternate` document handler rank,
     and isolated runtime data/cache/Keychain directories (`WeaveRuntimeEnvironment`).
  2. Duplicate .app copies across DerivedData/.build cause LaunchServices to resolve
     the bundle ID to an outdated bundle on "Quit & Reopen".
  3. Ad-hoc signing ('-') rotates the CDHash on every rebuild, invalidating Screen Recording
     and Accessibility TCC grants. Using a local self-signed Code Signing certificate in Keychain
     (e.g. "WeavePivot Local") or Apple Development / Developer ID keeps TCC grants stable.
"""

from __future__ import annotations

from pathlib import Path
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile

from . import (
    BUNDLE_IDENTIFIERS,
    DEV_BUNDLE_IDENTIFIERS,
    HOST_ARCH,
    REQUIRED_DEPLOYMENT_TARGET,
    ROOT,
)
from .bundle_verify import (
    VerificationError,
    assert_no_swift_warnings,
    assert_swift6_only,
    discover_local_signing_identity,
    read_localized_info,
    resign_inside_out,
    run_streaming,
    sync_launch_services,
    unregister_app_if_present,
    verify_info_plist,
    verify_macho_binaries,
    verify_release_bundle,
)
from .packaging import sha256_file

_DEV_ICON_RENDER_SWIFT = r"""
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 3 else {
    fputs("Usage: swift - <sourceAppIconSetDir> <outputIconsetDir>\n", stderr)
    exit(2)
}

let srcDir = URL(fileURLWithPath: args[1], isDirectory: true)
let outDir = URL(fileURLWithPath: args[2], isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let mappings: [(String, String)] = [
    ("app-icon-16.png", "icon_16x16.png"),
    ("app-icon-16@2x.png", "icon_16x16@2x.png"),
    ("app-icon-32.png", "icon_32x32.png"),
    ("app-icon-32@2x.png", "icon_32x32@2x.png"),
    ("app-icon-128.png", "icon_128x128.png"),
    ("app-icon-128@2x.png", "icon_128x128@2x.png"),
    ("app-icon-256.png", "icon_256x256.png"),
    ("app-icon-256@2x.png", "icon_256x256@2x.png"),
    ("app-icon-512.png", "icon_512x512.png"),
    ("app-icon-512@2x.png", "icon_512x512@2x.png"),
]

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

for (srcName, dstName) in mappings {
    let srcURL = srcDir.appendingPathComponent(srcName)
    let dstURL = outDir.appendingPathComponent(dstName)

    guard let imageSource = CGImageSourceCreateWithURL(srcURL as CFURL, nil),
          let cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
        fputs("Failed to read source icon: \(srcURL.path)\n", stderr)
        exit(1)
    }

    let width = cgImage.width
    let height = cgImage.height
    let w = CGFloat(width)
    let h = CGFloat(height)

    guard let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: srgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fputs("Failed to create CGContext for \(srcName)\n", stderr)
        exit(1)
    }

    ctx.interpolationQuality = .high
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

    if width >= 64 {
        let badgeW = w * 0.48
        let badgeH = h * 0.23
        let badgeRect = CGRect(
            x: w * 0.42,
            y: h * 0.11,
            width: badgeW,
            height: badgeH
        )
        let cornerRadius = badgeH * 0.40
        let pillPath = CGPath(
            roundedRect: badgeRect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -max(1.0, h * 0.014)),
            blur: max(2.0, h * 0.032),
            color: CGColor(colorSpace: srgb, components: [0.0, 0.0, 0.0, 0.42])!
        )
        ctx.setFillColor(CGColor(colorSpace: srgb, components: [0.788, 0.231, 0.169, 1.0])!)
        ctx.addPath(pillPath)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setStrokeColor(CGColor(colorSpace: srgb, components: [1.0, 1.0, 1.0, 0.55])!)
        ctx.setLineWidth(max(1.0, h * 0.012))
        ctx.addPath(pillPath)
        ctx.strokePath()
        ctx.restoreGState()

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx

        let fontSize = badgeH * 0.60
        let font = NSFont.systemFont(ofSize: fontSize, weight: .heavy)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
            .kern: fontSize * 0.08,
            .paragraphStyle: paragraph,
        ]
        let label = NSAttributedString(string: "DEV", attributes: attrs)
        let textSize = label.size()
        let textRect = CGRect(
            x: badgeRect.minX,
            y: badgeRect.midY - textSize.height * 0.52,
            width: badgeRect.width,
            height: textSize.height
        )
        label.draw(in: textRect)
        NSGraphicsContext.restoreGraphicsState()
    } else {
        let diameter = w * 0.44
        let dotRect = CGRect(
            x: w - diameter - max(1.0, w * 0.06),
            y: max(1.0, h * 0.06),
            width: diameter,
            height: diameter
        )
        ctx.saveGState()
        ctx.setFillColor(CGColor(colorSpace: srgb, components: [0.788, 0.231, 0.169, 1.0])!)
        ctx.fillEllipse(in: dotRect)
        ctx.setStrokeColor(CGColor(colorSpace: srgb, components: [1.0, 1.0, 1.0, 0.92])!)
        ctx.setLineWidth(max(1.0, w * 0.06))
        ctx.strokeEllipse(in: dotRect.insetBy(dx: max(0.5, w * 0.03), dy: max(0.5, w * 0.03)))
        ctx.restoreGState()
    }

    guard let rendered = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(
              dstURL as CFURL,
              UTType.png.identifier as CFString,
              1,
              nil
          ) else {
        fputs("Failed to create PNG destination for \(dstName)\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(dest, rendered, nil)
    if !CGImageDestinationFinalize(dest) {
        fputs("Failed to write PNG for \(dstName)\n", stderr)
        exit(1)
    }
}
"""


def variant_config(variant: str) -> dict[str, object]:
    """Return canonical bundle/identity configuration for 'dev' or 'prod' local builds."""
    if variant == "dev":
        return {
            "variant": "dev",
            "app_name": "WeavePivot Dev.app",
            "dsym_name": "WeavePivot Dev.app.dSYM",
            "bundle_id": DEV_BUNDLE_IDENTIFIERS["WeavePivot"],
            "worker_bundle_id": DEV_BUNDLE_IDENTIFIERS["WeaveJSCWorker"],
            "display_name_en": "WeavePivot Dev",
            "display_name_zh": "织枢 Dev",
            "url_scheme": "weavepivot-dev",
            "url_name": "com.willxue.pw.weavepivot.dev.deeplink",
            "data_dir_name": "WeavePivot Dev",
            "icon_file": "AppIconDev",
        }
    if variant == "prod":
        return {
            "variant": "prod",
            "app_name": "WeavePivot.app",
            "dsym_name": "WeavePivot.app.dSYM",
            "bundle_id": BUNDLE_IDENTIFIERS["WeavePivot"],
            "worker_bundle_id": BUNDLE_IDENTIFIERS["WeaveJSCWorker"],
            "display_name_en": "WeavePivot",
            "display_name_zh": "织枢",
            "url_scheme": "weavepivot",
            "url_name": "com.willxue.pw.weavepivot.deeplink",
            "data_dir_name": "WeavePivot",
            "icon_file": "AppIcon",
        }
    raise VerificationError(f"Unsupported build variant: {variant!r} (expected 'dev' or 'prod')")


def generate_dev_app_icon_icns(icon_source_dir: Path, output_icns: Path) -> None:
    """Render a vermilion DEV-badged AppIconDev.icns from AppIcon.appiconset using CoreGraphics + iconutil."""
    if not icon_source_dir.is_dir():
        raise VerificationError(f"Missing AppIcon source directory: {icon_source_dir}")

    with tempfile.TemporaryDirectory(prefix="weavepivot-dev-icon-") as tmp_dir:
        iconset_dir = Path(tmp_dir) / "AppIconDev.iconset"
        res = subprocess.run(
            ["swift", "-", str(icon_source_dir), str(iconset_dir)],
            input=_DEV_ICON_RENDER_SWIFT,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        if res.returncode != 0:
            raise VerificationError(
                f"Failed to render Dev app iconset:\n{res.stderr.strip() or res.stdout.strip()}"
            )

        output_icns.parent.mkdir(parents=True, exist_ok=True)
        iconutil = subprocess.run(
            ["iconutil", "-c", "icns", str(iconset_dir), "-o", str(output_icns)],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        if iconutil.returncode != 0:
            raise VerificationError(
                f"iconutil failed to build {output_icns}:\n{iconutil.stderr.strip() or iconutil.stdout.strip()}"
            )


def apply_dev_variant_bundle_customization(
    app_path: Path,
    *,
    icon_source_dir: Path | None = None,
) -> None:
    """Transform a built WeavePivot.app bundle into an isolated WeavePivot Dev bundle before code signing."""
    cfg = variant_config("dev")
    plist_path = app_path / "Contents/Info.plist"
    if not plist_path.is_file():
        raise VerificationError(f"Missing Info.plist at {plist_path}")

    info = plistlib.loads(plist_path.read_bytes())
    info["CFBundleIdentifier"] = cfg["bundle_id"]
    info["CFBundleDisplayName"] = cfg["display_name_en"]
    info["CFBundleName"] = cfg["display_name_en"]

    url_types = info.get("CFBundleURLTypes")
    if isinstance(url_types, list):
        for entry in url_types:
            if isinstance(entry, dict):
                entry["CFBundleURLName"] = cfg["url_name"]
                entry["CFBundleURLSchemes"] = [cfg["url_scheme"]]

    doc_types = info.get("CFBundleDocumentTypes")
    if isinstance(doc_types, list):
        for entry in doc_types:
            if isinstance(entry, dict):
                entry["LSHandlerRank"] = "Alternate"

    if icon_source_dir is not None and icon_source_dir.is_dir():
        dev_icns = app_path / "Contents/Resources/AppIconDev.icns"
        generate_dev_app_icon_icns(icon_source_dir, dev_icns)
        info["CFBundleIconFile"] = cfg["icon_file"]
        info.pop("CFBundleIconName", None)
        prod_icns = app_path / "Contents/Resources/AppIcon.icns"
        if prod_icns.exists():
            prod_icns.unlink()

    plist_path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_XML))

    localized_display_names = {
        "en": str(cfg["display_name_en"]),
        "zh-Hans": str(cfg["display_name_zh"]),
    }
    for locale, localized_name in localized_display_names.items():
        strings_path = app_path / f"Contents/Resources/{locale}.lproj/InfoPlist.strings"
        if not strings_path.is_file():
            raise VerificationError(f"Missing localized InfoPlist.strings at {strings_path}")
        localized = read_localized_info(strings_path)
        localized["CFBundleDisplayName"] = localized_name
        localized["CFBundleName"] = localized_name
        strings_path.write_bytes(plistlib.dumps(localized, fmt=plistlib.FMT_BINARY))


def _atomic_install_bundle(source_app: Path, destination_app: Path) -> None:
    """Atomically install source_app into destination_app without leaving partial bundles behind."""
    destination_app.parent.mkdir(parents=True, exist_ok=True)
    pid = os.getpid()
    staging_app = destination_app.parent / f".{destination_app.name}.staging.{pid}"
    prev_app = destination_app.parent / f".{destination_app.name}.prev.{pid}"
    try:
        subprocess.run(["ditto", str(source_app), str(staging_app)], check=True)
        if destination_app.exists():
            destination_app.rename(prev_app)
        staging_app.rename(destination_app)
        staging_app = None
        if prev_app.exists():
            unregister_app_if_present(prev_app)
            shutil.rmtree(prev_app)
            prev_app = None
    finally:
        for leftover in (staging_app, prev_app):
            if leftover and leftover.exists():
                unregister_app_if_present(leftover)
                shutil.rmtree(leftover, ignore_errors=True)


def build_local_app(
    *,
    variant: str = "dev",
    dev_ui: bool = True,
    register_only: bool = False,
    arch_mode: str = "universal",
    sign_identity_override: str | None = None,
    allow_swift_warnings: bool = False,
    install_to_applications: bool = False,
) -> Path:
    cfg = variant_config(variant)
    app_name = str(cfg["app_name"])
    dsym_name = str(cfg["dsym_name"])
    bundle_id = str(cfg["bundle_id"])
    worker_bundle_id = str(cfg["worker_bundle_id"])
    localized_names = {
        "en": str(cfg["display_name_en"]),
        "zh-Hans": str(cfg["display_name_zh"]),
    }

    build_target_app = ROOT / ".build" / app_name
    build_target_dsym = ROOT / ".build" / dsym_name
    applications_app = Path("/Applications") / app_name
    canonical_app = applications_app if install_to_applications else build_target_app

    if register_only:
        sync_launch_services(canonical_app, bundle_id)
        return canonical_app

    override = sign_identity_override or os.environ.get("WEAVE_SIGN_IDENTITY")
    sign_id, sign_kind = discover_local_signing_identity(override)

    (ROOT / ".build").mkdir(parents=True, exist_ok=True)
    temp_dd = Path(tempfile.mkdtemp(prefix="weavepivot-local-build-"))

    try:
        swift_flags = "$(inherited) -DWEAVE_DEV_UI" if dev_ui else "$(inherited)"
        require_universal = arch_mode == "universal"
        archs_arg = "arm64 x86_64" if require_universal else HOST_ARCH
        only_active = "NO" if require_universal else "YES"

        print(
            f"[1/5] Building Release ({variant}, {archs_arg}, WEAVE_DEV_UI={int(dev_ui)})...",
            flush=True,
        )
        build_log_path = temp_dd / "xcodebuild-release.log"
        cmd = [
            "xcodebuild",
            "-project",
            str(ROOT / "WeavePivot.xcodeproj"),
            "-scheme",
            "WeavePivot",
            "-configuration",
            "Release",
            "-derivedDataPath",
            str(temp_dd),
            f"ARCHS={archs_arg}",
            f"ONLY_ACTIVE_ARCH={only_active}",
            "CODE_SIGNING_ALLOWED=YES",
            f"OTHER_SWIFT_FLAGS={swift_flags}",
            "build",
        ]
        code, build_log = run_streaming(cmd, cwd=ROOT, log_path=build_log_path)
        if code != 0:
            raise VerificationError(f"Local Release xcodebuild failed with exit {code}")

        assert_no_swift_warnings("Local Release build", build_log, allow_warnings=allow_swift_warnings)
        assert_swift6_only("Local Release build", build_log, incremental=False)

        built_app = temp_dd / "Build/Products/Release/WeavePivot.app"
        built_dsym = temp_dd / "Build/Products/Release/WeavePivot.app.dSYM"
        unregister_app_if_present(built_app)

        if variant == "dev":
            dev_built_app = built_app.parent / app_name
            built_app.rename(dev_built_app)
            built_app = dev_built_app
            apply_dev_variant_bundle_customization(
                built_app,
                icon_source_dir=ROOT / "WeavePivot/Resources/Assets.xcassets/AppIcon.appiconset",
            )

        print(f"[2/5] Signing bundle ({bundle_id}, mode: {sign_kind})...", flush=True)
        if sign_id == "-":
            print(
                "Warning: No signing certificate found in Keychain (Developer ID / Apple Development / self-signed 'WeavePivot*').\n"
                "         Falling back to ad-hoc signing ('-'); macOS TCC permissions will reset on each rebuild.\n"
                "         Tip: Create a free local 'WeavePivot Local' Code Signing cert in Keychain Access to keep TCC stable.",
                file=sys.stderr,
                flush=True,
            )
        if variant == "dev" or sign_id != "-":
            resign_inside_out(
                built_app,
                sign_id,
                timestamp=(sign_kind == "developer-id"),
                worker_bundle_id=worker_bundle_id,
            )

        print(
            "[3/5] Verifying Info.plist, architectures, minos 26.0, Hardened Runtime, Worker sandbox & Designated Requirement...",
            flush=True,
        )
        verify_info_plist(
            built_app,
            expected_bundle_id=bundle_id,
            expected_localized_names=localized_names,
        )
        verify_macho_binaries(
            built_app,
            require_universal=require_universal,
            required_minos=REQUIRED_DEPLOYMENT_TARGET,
        )
        summary = verify_release_bundle(
            built_app,
            distribution=False,
            sign_id=sign_id,
            expected_worker_bundle_id=worker_bundle_id,
        )
        if sign_id != "-":
            print(
                f"    Signed with: {summary['authority']} (TeamIdentifier={summary['teamIdentifier']}, stable non-cdhash DR)",
                flush=True,
            )

        print(f"[4/5] Atomically installing into {build_target_app}...", flush=True)
        _atomic_install_bundle(built_app, build_target_app)

        if built_dsym.is_dir():
            if build_target_dsym.exists():
                shutil.rmtree(build_target_dsym)
            subprocess.run(["ditto", str(built_dsym), str(build_target_dsym)], check=True)

        if install_to_applications:
            print(f"    Deploying atomically into {applications_app}...", flush=True)
            _atomic_install_bundle(build_target_app, applications_app)
            unregister_app_if_present(build_target_app)

        print("[5/5] Syncing LaunchServices database...", flush=True)
        sync_launch_services(canonical_app, bundle_id)

        digest = sha256_file(canonical_app / "Contents/MacOS/WeavePivot")
        print(f"Done: {canonical_app}", flush=True)
        print(f"Variant: {variant} | Bundle ID: {bundle_id} | Worker ID: {worker_bundle_id}", flush=True)
        print(f"Data Dir: ~/Library/Application Support/{cfg['data_dir_name']}", flush=True)
        print(f"Binary SHA-256: {digest}", flush=True)

        running = subprocess.run(
            ["pgrep", "-f", str(canonical_app / "Contents/MacOS/WeavePivot")],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        if running.returncode == 0 and running.stdout.strip():
            pids = " ".join(running.stdout.split())
            print(
                f"\nNotice: A previous {app_name} process is still running (PID: {pids}).\n"
                f"        Quit it (⌘Q / menu bar Quit) and relaunch {canonical_app} so macOS loads the new binary.",
                flush=True,
            )
        return canonical_app
    finally:
        unregister_app_if_present(temp_dd)
        shutil.rmtree(temp_dd, ignore_errors=True)
