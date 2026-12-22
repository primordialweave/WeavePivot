#!/usr/bin/env python3
"""WeavePivot Plugin Developer CLI (`ADR-022`, `ADR-026` Phase 2 & 3).

Zero-dependency helper for scaffolding (`jscScript` & `extensionKit`), offline validating,
canonical recursive SHA-256 hashing, Ed25519 catalog signing/verifying, and zip packing.

Usage:
  python3 scripts/weave-plugin.py init <plugin-id> [--dir <out>] [--tier jscScript|extensionKit] [--network] [--island-widget]
  python3 scripts/weave-plugin.py validate <path/to/foo.weaveplugin>
  python3 scripts/weave-plugin.py hash <path/to/foo.weaveplugin>
  python3 scripts/weave-plugin.py pack <path/to/foo.weaveplugin> [-o <out.zip>]
  python3 scripts/weave-plugin.py keygen --out-dir <dir> --key-id <id> [--label <label>]
  python3 scripts/weave-plugin.py catalog-sign --catalog-id <id> --title <title> --key-id <key-id> --private-key <priv.pem> --bundles <b1> [<b2>...] -o <catalog.json>
  python3 scripts/weave-plugin.py catalog-verify <catalog.json> --trusted-key <trusted-key.json>
  python3 scripts/weave-plugin.py --self-test
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path
from typing import Any

MAX_MANIFEST_BYTES = 256 * 1024
MAX_SCRIPT_BYTES = 1024 * 1024
MAX_ICON_PDF_BYTES = 256 * 1024
EXTENSION_POINT_ID = "com.willxue.pw.weavepivot.extension"
ED25519_SPKI_PREFIX = bytes.fromhex("302a300506032b6570032100")

ALLOWED_CAPABILITIES_BY_TIER: dict[str, set[str]] = {
    "jscScript": {"localProcessStatus", "networkOutbound", "locationRead"},
    "extensionKit": {
        "assetStoreReadWrite",
        "pasteboardWrite",
        "localVision",
        "localTranslation",
        "localProcessStatus",
        "networkOutbound",
        "locationRead",
    },
}

PLUGIN_ID_CHARS = re.compile(r"^[A-Za-z0-9._-]+$")
DOMAIN_LABEL_RE = re.compile(r"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$")
SEMVER_RE = re.compile(r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$")


def normalize_declared_domain(raw: str) -> str | None:
    trimmed = raw.strip().lower()
    if not trimmed or "*" in trimmed:
        return None
    if trimmed.endswith("."):
        trimmed = trimmed[:-1]
    if not trimmed or len(trimmed) > 253:
        return None
    if any(ch in trimmed for ch in ":/?#[]@ \t\r\n"):
        return None
    labels = trimmed.split(".")
    if len(labels) < 2:
        return None
    all_numeric = True
    for label in labels:
        if not DOMAIN_LABEL_RE.match(label):
            return None
        if not label.isdigit():
            all_numeric = False
    if all_numeric:
        return None
    return trimmed


def compute_bundle_sha256(bundle_path: Path) -> str:
    """Canonical recursive SHA-256 matching Swift `PluginBundleDigest.computeSHA256`."""
    if os.path.islink(bundle_path):
        raise ValueError(f"symlinkRejected: {bundle_path.name}")
    if not bundle_path.exists() or not bundle_path.is_dir():
        raise ValueError(f"unreadableBundle: {bundle_path}")

    entries: list[tuple[str, Path]] = []
    for root, dirs, files in os.walk(bundle_path, followlinks=False):
        root_p = Path(root)
        for name in sorted(dirs):
            if name == ".DS_Store":
                continue
            cand = root_p / name
            if os.path.islink(cand):
                raise ValueError(f"symlinkRejected: {cand.relative_to(bundle_path).as_posix()}")
        for name in sorted(files):
            if name == ".DS_Store":
                continue
            cand = root_p / name
            if os.path.islink(cand):
                raise ValueError(f"symlinkRejected: {cand.relative_to(bundle_path).as_posix()}")
            if cand.is_file():
                entries.append((cand.relative_to(bundle_path).as_posix(), cand))

    entries.sort(key=lambda item: item[0].encode("utf-8"))
    hasher = hashlib.sha256()
    for rel_path, file_path in entries:
        raw = file_path.read_bytes()
        header = f"F\0{rel_path}\0{len(raw)}\0".encode("utf-8")
        hasher.update(header)
        hasher.update(raw)
        hasher.update(b"\n")
    return hasher.hexdigest()


def validate_bundle(bundle_path: Path) -> list[str]:
    issues: list[str] = []

    if os.path.islink(bundle_path):
        return [f"symlinkRejected: {bundle_path.name}"]
    if not bundle_path.exists() or not bundle_path.is_dir():
        return [f"notADirectory: {bundle_path}"]
    if bundle_path.suffix.lower() != ".weaveplugin":
        issues.append(f"invalidExtension: expected '.weaveplugin', got '{bundle_path.suffix}'")

    for root, dirs, files in os.walk(bundle_path, followlinks=False):
        root_p = Path(root)
        for name in dirs + files:
            candidate = root_p / name
            if os.path.islink(candidate):
                rel = candidate.relative_to(bundle_path)
                issues.append(f"symlinkRejected: {rel}")

    manifest_path = bundle_path / "manifest.json"
    if not manifest_path.exists():
        issues.append("missingManifest: manifest.json not found")
        return issues
    if os.path.islink(manifest_path):
        issues.append("symlinkRejected: manifest.json")
        return issues
    manifest_size = manifest_path.stat().st_size
    if manifest_size > MAX_MANIFEST_BYTES:
        issues.append(f"manifestTooLarge: {manifest_size} > {MAX_MANIFEST_BYTES}")
        return issues

    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except Exception as exc:
        issues.append(f"manifestDecodeFailed: {exc}")
        return issues
    if not isinstance(manifest, dict):
        issues.append("manifestDecodeFailed: root JSON must be an object")
        return issues

    plugin_id = str(manifest.get("id", "")).strip()
    if not plugin_id:
        issues.append("emptyPluginID")
    else:
        segments = plugin_id.split(".")
        if len(segments) < 2 or any(not s for s in segments) or not PLUGIN_ID_CHARS.match(plugin_id):
            issues.append(f"invalidPluginIDFormat: {plugin_id}")

    display_key = str(manifest.get("displayNameKey", "")).strip()
    if not display_key:
        issues.append("emptyDisplayNameKey")

    for ver_field in ("version", "minKernelVersion", "minMacOSVersion"):
        val = manifest.get(ver_field)
        if ver_field == "minMacOSVersion" and val is None:
            continue
        if not isinstance(val, str) or not SEMVER_RE.match(val.strip()):
            issues.append(f"invalid_{ver_field}: {val!r}")

    tier = manifest.get("tier")
    if tier == "builtInCore":
        issues.append("reservedBuiltInTierRejected: external bundles cannot use 'builtInCore'")
    elif tier not in ALLOWED_CAPABILITIES_BY_TIER:
        issues.append(f"invalidTier: {tier!r}")
    else:
        allowed = ALLOWED_CAPABILITIES_BY_TIER[tier]
        req_caps = set(manifest.get("requiredCapabilities") or [])
        opt_caps = set(manifest.get("optionalCapabilities") or [])
        disallowed = (req_caps | opt_caps) - allowed
        if disallowed:
            issues.append(f"disallowedCapabilities: {sorted(disallowed)}")

        if tier == "jscScript":
            entry = bundle_path / "index.js"
            if not entry.exists():
                issues.append("missingEntryPoint: index.js")
            elif entry.stat().st_size > MAX_SCRIPT_BYTES:
                issues.append(f"scriptTooLarge: {entry.stat().st_size} > {MAX_SCRIPT_BYTES}")
        elif tier == "extensionKit":
            appexes = [p for p in bundle_path.iterdir() if p.suffix == ".appex" and p.is_dir()]
            if not appexes:
                issues.append("missingEntryPoint: *.appex")
            else:
                plist = appexes[0] / "Contents" / "Info.plist"
                if not plist.exists():
                    issues.append(f"missingAppexInfoPlist: {appexes[0].name}/Contents/Info.plist")

    net_policy = manifest.get("networkPolicy")
    if net_policy is not None:
        if not isinstance(net_policy, dict):
            issues.append("invalidNetworkPolicy: expected object")
        else:
            domains = net_policy.get("domains") or []
            if not isinstance(domains, list):
                issues.append("invalidNetworkPolicy.domains: expected array")
            else:
                for idx, entry in enumerate(domains):
                    if not isinstance(entry, dict) or not isinstance(entry.get("host"), str):
                        issues.append(f"invalidNetworkDomain[{idx}]: missing host string")
                        continue
                    host = entry["host"]
                    if "*" in host:
                        issues.append(f"wildcardNetworkDomainRejected: {host}")
                    elif normalize_declared_domain(host) is None:
                        issues.append(f"invalidNetworkDomain: {host}")

    contrib_path = bundle_path / "contributions.json"
    if contrib_path.exists():
        try:
            contrib = json.loads(contrib_path.read_text(encoding="utf-8"))
            if not isinstance(contrib, dict):
                issues.append("invalidContributions: root JSON must be an object")
            else:
                for w in contrib.get("islandWidgets") or []:
                    wid = str(w.get("id", "")).strip() if isinstance(w, dict) else ""
                    if wid.startswith("builtin."):
                        issues.append(f"reservedWidgetID: {wid} cannot use 'builtin.' prefix")
        except Exception as exc:
            issues.append(f"invalidContributionsJSON: {exc}")

    xcstrings_path = bundle_path / "Localizable.xcstrings"
    if xcstrings_path.exists():
        try:
            catalog = json.loads(xcstrings_path.read_text(encoding="utf-8"))
            if not isinstance(catalog, dict) or not isinstance(catalog.get("strings"), dict):
                issues.append("invalidLocalizableXcstrings: missing 'strings' dictionary")
        except Exception as exc:
            issues.append(f"invalidLocalizableXcstrings: {exc}")

    icon_pdf = bundle_path / "icon-template.pdf"
    if icon_pdf.exists() and icon_pdf.stat().st_size > MAX_ICON_PDF_BYTES:
        issues.append(f"menuBarIconTooLarge: {icon_pdf.stat().st_size} > {MAX_ICON_PDF_BYTES}")

    return issues


def validate_safe_identifier(raw: str, *, require_reverse_dns: bool, field_name: str) -> str:
    value = raw.strip()
    if (
        not value
        or len(value) > 128
        or not PLUGIN_ID_CHARS.match(value)
        or value.startswith(".")
        or value.endswith(".")
        or ".." in value
    ):
        raise ValueError(f"invalid {field_name}: '{raw}' must contain only [A-Za-z0-9._-] without leading/trailing/double dots")
    if require_reverse_dns:
        parts = value.split(".")
        if len(parts) < 3 or any(not p for p in parts):
            raise ValueError(f"invalid {field_name}: '{raw}' must be a reverse-DNS identifier with >= 3 non-empty labels")
    return value


def scaffold_bundle(
    plugin_id: str,
    out_dir: Path,
    tier: str = "jscScript",
    with_network: bool = False,
    with_island_widget: bool = False,
) -> Path:
    plugin_id = validate_safe_identifier(plugin_id, require_reverse_dns=True, field_name="plugin_id")
    short = plugin_id.split(".")[-1]
    bundle_dir = out_dir / f"{short}.weaveplugin"
    bundle_dir.mkdir(parents=True, exist_ok=True)

    manifest: dict[str, Any] = {
        "id": plugin_id,
        "displayNameKey": f"{short}.title",
        "summaryKey": f"{short}.summary",
        "iconName": "globe" if with_network else "plugins",
        "author": "Developer",
        "category": "utilities",
        "license": "MIT",
        "version": "1.0.0",
        "minKernelVersion": "0.1.0",
        "minMacOSVersion": "26.0.0",
        "tier": tier,
        "trustLevel": "localDeveloper",
        "requiredCapabilities": ["networkOutbound"] if with_network else ["localProcessStatus"],
        "optionalCapabilities": [],
        "activationEvents": ["onLaunch"],
        "canDisable": True,
    }
    if with_network:
        manifest["networkPolicy"] = {
            "domains": [{"host": "api.example.com", "reasonKey": f"{short}.net.reason"}],
            "allowLocalhost": False,
            "allowUserCustomEndpoints": False,
        }

    contributions: dict[str, Any] = {
        "sidebarItem": {
            "id": f"{plugin_id}.hub",
            "titleKey": f"{short}.title",
            "iconName": "globe" if with_network else "plugins",
            "order": 90,
        },
        "quickCommands": [
            {
                "id": f"{short}.run",
                "titleKey": f"{short}.action.run",
                "iconSystemName": "bolt",
            }
        ],
        "supportsDiagnostics": True,
    }
    if with_island_widget:
        contributions["islandWidgets"] = [
            {
                "id": f"{plugin_id}.widget",
                "pluginID": plugin_id,
                "displayNameKey": f"{short}.title",
                "iconName": "globe" if with_network else "plugins",
                "supportedSizes": ["wide2x1", "small1x1"],
                "defaultSize": "wide2x1",
                "placement": "both",
                "supportsDormantLiveWing": False,
                "order": 80,
            }
        ]
    if with_network:
        contributions["settings"] = {
            "pluginID": plugin_id,
            "titleKey": f"{short}.title",
            "iconName": "globe",
            "order": 90,
            "presentation": {
                "declarative": {
                    "_0": {
                        "schemaVersion": 1,
                        "sections": [
                            {
                                "id": "credentials",
                                "titleKey": f"{short}.section.credentials",
                                "fields": [
                                    {
                                        "id": "api_key",
                                        "titleKey": f"{short}.setting.apiKey",
                                        "control": {
                                            "secret": {
                                                "placeholderKey": f"{short}.setting.apiKeyPlaceholder"
                                            }
                                        },
                                    }
                                ],
                            }
                        ],
                    }
                }
            },
        }

    strings: dict[str, Any] = {
        f"{short}.title": {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": short.capitalize()}},
                "zh-Hans": {"stringUnit": {"state": "translated", "value": short.capitalize()}},
            }
        },
        f"{short}.summary": {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": f"WeavePivot plugin {plugin_id}"}},
                "zh-Hans": {"stringUnit": {"state": "translated", "value": f"织枢插件 {plugin_id}"}},
            }
        },
        f"{short}.action.run": {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": "Run Action"}},
                "zh-Hans": {"stringUnit": {"state": "translated", "value": "运行动作"}},
            }
        },
    }
    if with_network:
        strings[f"{short}.net.reason"] = {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": "Example HTTPS API"}},
                "zh-Hans": {"stringUnit": {"state": "translated", "value": "示例 HTTPS 接口"}},
            }
        }
        strings[f"{short}.section.credentials"] = {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": "Credentials"}},
                "zh-Hans": {"stringUnit": {"state": "translated", "value": "密钥配置"}},
            }
        }
        strings[f"{short}.setting.apiKey"] = {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": "API Key"}},
                "zh-Hans": {"stringUnit": {"state": "translated", "value": "API 密钥"}},
            }
        }
        strings[f"{short}.setting.apiKeyPlaceholder"] = {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": "Stored in Keychain"}},
                "zh-Hans": {"stringUnit": {"state": "translated", "value": "仅存钥匙串"}},
            }
        }

    (bundle_dir / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    (bundle_dir / "contributions.json").write_text(
        json.dumps(contributions, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    (bundle_dir / "Localizable.xcstrings").write_text(
        json.dumps({"sourceLanguage": "en", "strings": strings, "version": "1.0"}, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    if tier == "extensionKit":
        appex_name = f"{short.capitalize()}Extension.appex"
        contents_dir = bundle_dir / appex_name / "Contents"
        contents_dir.mkdir(parents=True, exist_ok=True)
        info_plist = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>CFBundleIdentifier</key>
\t<string>{plugin_id}.extension</string>
\t<key>CFBundleShortVersionString</key>
\t<string>1.0.0</string>
\t<key>EXAppExtensionAttributes</key>
\t<dict>
\t\t<key>EXExtensionPointIdentifier</key>
\t\t<string>{EXTENSION_POINT_ID}</string>
\t</dict>
</dict>
</plist>
"""
        (contents_dir / "Info.plist").write_text(info_plist, encoding="utf-8")
        swift_stub = f"""import Foundation

/// Bidirectional JSON-over-Data XPC service template for `{plugin_id}` (`ADR-026` Phase 3).
@objc(WeaveExtensionRemoteXPCProtocol)
protocol WeaveExtensionRemoteXPCProtocol {{
    func performRequest(_ envelopeData: Data, reply: @escaping (Data?, String?) -> Void)
}}

@objc(WeaveExtensionHostCallbackXPCProtocol)
protocol WeaveExtensionHostCallbackXPCProtocol {{
    func performHostCallback(_ callbackData: Data, reply: @escaping (Data?, String?) -> Void)
}}

final class {short.capitalize()}XPCService: NSObject, WeaveExtensionRemoteXPCProtocol {{
    weak var connection: NSXPCConnection?

    func performRequest(_ envelopeData: Data, reply: @escaping (Data?, String?) -> Void) {{
        // Decode ExtensionKitRequestEnvelope JSON, optionally invoke host proxy via
        // `connection?.remoteObjectProxy as? WeaveExtensionHostCallbackXPCProtocol`,
        // and reply with encoded ExtensionKitResponseEnvelope JSON.
        reply(envelopeData, nil)
    }}
}}
"""
        (bundle_dir / "ExtensionService.swift").write_text(swift_stub, encoding="utf-8")
    else:
        js_lines = [
            f"// WeavePivot Plugin: {plugin_id}",
            "let revision = 1;",
            "module.exports = {",
            "  activate() {",
            f'    weave.log("info", "{plugin_id} activated");',
            "  },",
            "  deactivate() {},",
            "  renderHubView() {",
            "    return {",
            f'      title: "{short.capitalize()}",',
            '      subtitle: "Ready",',
            f'      iconName: "{"globe" if with_network else "plugins"}",',
            "      revision: revision,",
            "      nodes: [",
            "        {",
            "          card: {",
            f'            id: "{short}.card",',
            f'            title: "{short.capitalize()}",',
            '            subtitle: "Sandboxed WeavePivot Plugin",',
            f'            iconName: "{"globe" if with_network else "plugins"}",',
            "            children: [",
            '              { actionButton: { id: "run", title: "Run", iconName: "bolt", actionID: "run", emphasis: "primary" } }',
            "            ]",
            "          }",
            "        }",
            "      ]",
            "    };",
            "  },",
            "  handleHubAction(actionID) {",
            "    revision += 1;",
            '    if (actionID === "run") {',
            '      weave.toast("Executed " + weave.pluginID, "success");',
            "    }",
            "    return this.renderHubView();",
            "  },",
            "  executeQuickCommand() {",
            '    weave.toast("Quick command executed", "info");',
            "  }",
            "};",
            "",
        ]
        (bundle_dir / "index.js").write_text("\n".join(js_lines), encoding="utf-8")
    return bundle_dir


def pack_bundle(bundle_path: Path, output_zip: Path) -> None:
    issues = validate_bundle(bundle_path)
    if issues:
        raise ValueError("Cannot pack invalid bundle:\n  - " + "\n  - ".join(issues))
    output_zip.parent.mkdir(parents=True, exist_ok=True)
    root_name = bundle_path.name
    with zipfile.ZipFile(output_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for root, _, files in os.walk(bundle_path, followlinks=False):
            root_p = Path(root)
            for name in sorted(files):
                if name == ".DS_Store":
                    continue
                full = root_p / name
                arcname = Path(root_name) / full.relative_to(bundle_path)
                zf.write(full, arcname.as_posix())


def generate_ed25519_keypair(out_dir: Path, key_id: str, label: str) -> tuple[Path, Path]:
    key_id = validate_safe_identifier(key_id, require_reverse_dns=False, field_name="key_id")
    out_dir.mkdir(parents=True, exist_ok=True)
    priv_pem = out_dir / f"{key_id}.private.pem"
    pub_json = out_dir / f"{key_id}.trusted-key.json"

    # Pre-create private key file atomically with 0o600 before openssl writes key material.
    priv_fd = os.open(str(priv_pem), os.O_CREAT | os.O_WRONLY | os.O_TRUNC, 0o600)
    try:
        os.fchmod(priv_fd, 0o600)
    finally:
        os.close(priv_fd)

    with tempfile.TemporaryDirectory(prefix="weave-keygen.") as tmp_dir:
        tmp_pub_path = Path(tmp_dir) / "pub.der"
        subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-out", str(priv_pem)], check=True)
        os.chmod(priv_pem, 0o600)
        subprocess.run(
            ["openssl", "pkey", "-in", str(priv_pem), "-pubout", "-outform", "DER", "-out", str(tmp_pub_path)],
            check=True,
        )
        raw_pub = tmp_pub_path.read_bytes()[-32:]

    trusted_key = {
        "id": key_id,
        "label": label or key_id,
        "publicKeyBase64": base64.b64encode(raw_pub).decode("ascii"),
    }
    pub_json.write_text(json.dumps(trusted_key, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return priv_pem, pub_json


def sign_catalog(
    catalog_id: str,
    title: str,
    key_id: str,
    private_key_pem: Path,
    bundle_paths: list[Path],
    output_path: Path,
    trust_tier: str = "communityVerified",
) -> dict[str, Any]:
    entries: list[dict[str, Any]] = []
    for bundle in bundle_paths:
        issues = validate_bundle(bundle)
        if issues:
            raise ValueError(f"Invalid bundle {bundle}:\n  - " + "\n  - ".join(issues))
        manifest = json.loads((bundle / "manifest.json").read_text(encoding="utf-8"))
        digest = compute_bundle_sha256(bundle)
        net_domains = [
            d["host"].strip().lower().rstrip(".")
            for d in (manifest.get("networkPolicy") or {}).get("domains") or []
            if isinstance(d, dict) and isinstance(d.get("host"), str)
        ]
        entries.append(
            {
                "author": manifest.get("author", "Community"),
                "bundleSHA256": digest,
                "category": manifest.get("category", "utilities"),
                "displayName": manifest.get("displayNameKey", manifest["id"]),
                "license": manifest.get("license", "MIT"),
                "minKernelVersion": manifest.get("minKernelVersion", "0.1.0"),
                "networkDomains": sorted(set(net_domains)),
                "pluginID": manifest["id"],
                "requiredCapabilities": sorted(set(manifest.get("requiredCapabilities") or [])),
                "summary": manifest.get("summaryKey") or "",
                "tier": manifest["tier"],
                "trustTier": trust_tier,
                "version": manifest["version"],
            }
        )

    payload = {
        "catalogID": catalog_id,
        "entries": entries,
        "generatedAt": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
        "schemaVersion": 1,
        "title": title,
    }
    payload_json = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    with tempfile.TemporaryDirectory(prefix="weave-sign.") as tmp:
        msg_path = Path(tmp) / "payload.json"
        sig_path = Path(tmp) / "sig.bin"
        msg_path.write_bytes(payload_json.encode("utf-8"))
        subprocess.run(
            [
                "openssl",
                "pkeyutl",
                "-sign",
                "-inkey",
                str(private_key_pem),
                "-rawin",
                "-in",
                str(msg_path),
                "-out",
                str(sig_path),
            ],
            check=True,
        )
        sig_b64 = base64.b64encode(sig_path.read_bytes()).decode("ascii")

    document = {
        "payloadJSON": payload_json,
        "signatureBase64": sig_b64,
        "signingKeyID": key_id,
    }
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(json.dumps(document, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return document


def verify_catalog(catalog_path: Path, trusted_key_path: Path) -> tuple[bool, str]:
    doc = json.loads(catalog_path.read_text(encoding="utf-8"))
    trusted = json.loads(trusted_key_path.read_text(encoding="utf-8"))
    if doc.get("signingKeyID") != trusted.get("id"):
        return False, f"untrustedSigningKey: {doc.get('signingKeyID')} != {trusted.get('id')}"
    raw_pub = base64.b64decode(trusted["publicKeyBase64"])
    if len(raw_pub) != 32:
        return False, "invalidPublicKey: expected 32 raw Ed25519 bytes"
    sig_bytes = base64.b64decode(doc["signatureBase64"])
    payload_bytes = doc["payloadJSON"].encode("utf-8")

    with tempfile.TemporaryDirectory(prefix="weave-verify.") as tmp:
        pub_der = Path(tmp) / "pub.der"
        msg_file = Path(tmp) / "payload.json"
        sig_file = Path(tmp) / "sig.bin"
        pub_der.write_bytes(ED25519_SPKI_PREFIX + raw_pub)
        msg_file.write_bytes(payload_bytes)
        sig_file.write_bytes(sig_bytes)
        proc = subprocess.run(
            [
                "openssl",
                "pkeyutl",
                "-verify",
                "-pubin",
                "-keyform",
                "DER",
                "-inkey",
                str(pub_der),
                "-rawin",
                "-in",
                str(msg_file),
                "-sigfile",
                str(sig_file),
            ],
            capture_output=True,
            text=True,
        )
        if proc.returncode != 0:
            return False, f"invalidSignature: {proc.stderr.strip() or proc.stdout.strip()}"

    payload = json.loads(doc["payloadJSON"])
    return True, f"VERIFIED catalog='{payload.get('catalogID')}' entries={len(payload.get('entries', []))} key='{trusted['id']}'"


def run_self_test() -> int:
    with tempfile.TemporaryDirectory(prefix="weave-plugin-cli-test.") as tmp:
        tmp_path = Path(tmp)
        # 1. JSC scaffold + validate + hash + pack
        created = scaffold_bundle("com.test.demo", tmp_path, tier="jscScript", with_network=True, with_island_widget=True)
        issues = validate_bundle(created)
        assert not issues, f"Expected valid JSC bundle, got {issues}"
        digest = compute_bundle_sha256(created)
        assert len(digest) == 64

        zip_out = tmp_path / "demo.weaveplugin.zip"
        pack_bundle(created, zip_out)
        assert zip_out.exists() and zip_out.stat().st_size > 0

        # 2. ExtensionKit scaffold + validate
        ext_bundle = scaffold_bundle("com.test.extdemo", tmp_path, tier="extensionKit", with_network=True)
        ext_issues = validate_bundle(ext_bundle)
        assert not ext_issues, f"Expected valid ExtensionKit bundle, got {ext_issues}"

        # 3. Ed25519 keygen + 0600 permissions + catalog-sign + catalog-verify + tamper rejection
        priv_pem, pub_json = generate_ed25519_keypair(tmp_path / "keys", "test-key-2026", "Test Key")
        assert (priv_pem.stat().st_mode & 0o777) == 0o600, f"Expected 0600 private key mode, got {oct(priv_pem.stat().st_mode)}"
        cat_path = tmp_path / "signed-catalog.json"
        sign_catalog("test.catalog", "Test Catalog", "test-key-2026", priv_pem, [created, ext_bundle], cat_path)
        ok, msg = verify_catalog(cat_path, pub_json)
        assert ok, f"Expected verified catalog, got: {msg}"

        tampered = json.loads(cat_path.read_text(encoding="utf-8"))
        tampered["payloadJSON"] = tampered["payloadJSON"].replace("Test Catalog", "Evil Catalog")
        tampered_path = tmp_path / "tampered-catalog.json"
        tampered_path.write_text(json.dumps(tampered), encoding="utf-8")
        ok_tampered, _ = verify_catalog(tampered_path, pub_json)
        assert not ok_tampered, "Tampered catalog MUST fail verification"

        # 4. Path traversal / malformed identifier rejection
        for bad_plugin_id in ["../escape", "com..bad.id", "short", "com/evil/plugin"]:
            try:
                scaffold_bundle(bad_plugin_id, tmp_path)
                raise AssertionError(f"Expected ValueError for bad plugin_id '{bad_plugin_id}'")
            except ValueError:
                pass
        for bad_key_id in ["../escape", "..", ".leading", "slash/key"]:
            try:
                generate_ed25519_keypair(tmp_path / "keys", bad_key_id, "Bad")
                raise AssertionError(f"Expected ValueError for bad key_id '{bad_key_id}'")
            except ValueError:
                pass

        # 4. Wildcard rejection
        manifest_file = created / "manifest.json"
        m = json.loads(manifest_file.read_text(encoding="utf-8"))
        m["networkPolicy"]["domains"].append({"host": "*.evil.example", "reasonKey": "r"})
        manifest_file.write_text(json.dumps(m), encoding="utf-8")
        bad_issues = validate_bundle(created)
        assert any("wildcardNetworkDomainRejected" in i for i in bad_issues), f"Expected wildcard failure, got {bad_issues}"

    print("SELF-TEST PASSED: weave-plugin CLI init (jsc+extensionKit) / validate / hash / pack / Ed25519 sign+verify / tamper rejection verified.")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="WeavePivot .weaveplugin developer CLI")
    parser.add_argument("--self-test", action="store_true", help="Run built-in CLI self-test")
    sub = parser.add_subparsers(dest="command")

    p_init = sub.add_parser("init", help="Scaffold a new .weaveplugin bundle")
    p_init.add_argument("plugin_id", help="Reverse-DNS plugin ID (e.g. com.example.mytool)")
    p_init.add_argument("--dir", default=".", help="Output parent directory")
    p_init.add_argument("--tier", choices=["jscScript", "extensionKit"], default="jscScript")
    p_init.add_argument("--network", action="store_true", help="Include ADR-026 networkOutbound & Keychain secret scaffold")
    p_init.add_argument("--island-widget", action="store_true", help="Include Weave Island 3.0 widget scaffold")

    p_val = sub.add_parser("validate", help="Offline validate a .weaveplugin bundle")
    p_val.add_argument("bundle", help="Path to .weaveplugin directory")

    p_hash = sub.add_parser("hash", help="Compute canonical recursive SHA-256 of a .weaveplugin bundle")
    p_hash.add_argument("bundle", help="Path to .weaveplugin directory")

    p_pack = sub.add_parser("pack", help="Validate and zip a .weaveplugin bundle")
    p_pack.add_argument("bundle", help="Path to .weaveplugin directory")
    p_pack.add_argument("-o", "--output", help="Output .zip path")

    p_keygen = sub.add_parser("keygen", help="Generate an Ed25519 signing keypair for offline plugin catalogs")
    p_keygen.add_argument("--out-dir", required=True, help="Directory to write private PEM and trusted-key JSON")
    p_keygen.add_argument("--key-id", required=True, help="Unique signing key ID")
    p_keygen.add_argument("--label", default="", help="Human-readable label for trusted key")

    p_sign = sub.add_parser("catalog-sign", help="Build and Ed25519-sign an offline plugin catalog JSON")
    p_sign.add_argument("--catalog-id", required=True)
    p_sign.add_argument("--title", required=True)
    p_sign.add_argument("--key-id", required=True)
    p_sign.add_argument("--private-key", required=True)
    p_sign.add_argument("--trust-tier", choices=["officialCurated", "communityVerified"], default="communityVerified")
    p_sign.add_argument("--bundles", nargs="+", required=True)
    p_sign.add_argument("-o", "--output", required=True)

    p_verify = sub.add_parser("catalog-verify", help="Verify an Ed25519-signed plugin catalog JSON offline")
    p_verify.add_argument("catalog")
    p_verify.add_argument("--trusted-key", required=True)

    args = parser.parse_args(argv)
    if args.self_test:
        return run_self_test()

    if args.command == "init":
        try:
            out = scaffold_bundle(args.plugin_id, Path(args.dir), args.tier, args.network, args.island_widget)
        except ValueError as exc:
            print(str(exc), file=sys.stderr)
            return 2
        print(f"Created {out}")
        return 0
    if args.command == "validate":
        issues = validate_bundle(Path(args.bundle))
        if issues:
            print("VALIDATION FAILED:")
            for item in issues:
                print(f"  - {item}")
            return 1
        print(f"VALIDATION PASSED: {args.bundle}")
        return 0
    if args.command == "hash":
        try:
            print(compute_bundle_sha256(Path(args.bundle)))
            return 0
        except ValueError as exc:
            print(str(exc), file=sys.stderr)
            return 1
    if args.command == "pack":
        bundle = Path(args.bundle)
        out_zip = Path(args.output) if args.output else bundle.with_suffix(".weaveplugin.zip")
        try:
            pack_bundle(bundle, out_zip)
        except ValueError as exc:
            print(str(exc), file=sys.stderr)
            return 1
        print(f"Packed {out_zip}")
        return 0
    if args.command == "keygen":
        try:
            priv, pub = generate_ed25519_keypair(Path(args.out_dir), args.key_id, args.label)
        except ValueError as exc:
            print(str(exc), file=sys.stderr)
            return 2
        print(f"Private key (keep secret, 0600): {priv}")
        print(f"Trusted public key JSON:         {pub}")
        return 0
    if args.command == "catalog-sign":
        try:
            sign_catalog(
                args.catalog_id,
                args.title,
                args.key_id,
                Path(args.private_key),
                [Path(b) for b in args.bundles],
                Path(args.output),
                args.trust_tier,
            )
            print(f"Signed catalog written to {args.output}")
            return 0
        except Exception as exc:
            print(str(exc), file=sys.stderr)
            return 1
    if args.command == "catalog-verify":
        ok, msg = verify_catalog(Path(args.catalog), Path(args.trusted_key))
        print(msg)
        return 0 if ok else 1

    parser.print_help()
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
