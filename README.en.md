<p align="center">
  <img src="design/assets/branding/brand-weavepivot-mark-primary.png" width="128" height="128" alt="WeavePivot mark">
</p>

<h1 align="center">WeavePivot</h1>

<p align="center">A native macOS 26.0+ desktop utility for clipboard history, screen capture, file staging, and local workflows.</p>

<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong>
</p>

<p align="center">
  <a href="https://github.com/primordialweave/WeavePivot/releases/latest">Releases</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="https://github.com/primordialweave/WeavePivot/actions/workflows/ci.yml">Continuous integration</a> ·
  <a href="docs/decisions/DECISIONS.md">Architecture decisions</a> ·
  <a href="https://github.com/primordialweave/WeavePivot/issues">Issue tracker</a>
</p>

## Overview

Primordial Weave builds WeavePivot in Swift 6, SwiftUI, and AppKit with zero third-party runtime dependencies. The application organizes desktop tasks across three stages: Island, Desk, and Flow. Users invoke Island at the top edge of the display to capture or search items, stage and inspect assets in Desk, and process batches through Flow or the local toolbox before dragging results into target applications. All core capabilities run offline on the local machine by default.

## Capabilities

| Module | Description |
| --- | --- |
| Island and Weft | Island anchors a non-activating `NSPanel` to the hardware notch via public `NSScreen` auxiliary top areas, and switches to a top capsule on displays without a notch. Weft provides global search, quick actions, recent item retrieval, quick notes, a local calendar view, and media playback controls. |
| Clipboard | Clipboard stores plain text, rich text, images, links, and file references with multi-representation fallback and SQLite FTS5 full-text search. Users can organize favorite boards, snippet templates, paste queues, per-app exclusion rules, recording pause controls, memory-only mode, Mist Shield privacy masking, and `AES-256-GCM` encrypted `.weaveclip` backups. |
| Capture | Capture starts region selection via `⇧⌘6` by default, alongside window capture, scrolling stitch capture, and `MP4` or `GIF` screen recording. Built-in tools run on-device Vision OCR, non-destructive annotation, sensitive-text redaction, and desktop pinning. |
| Desk | Desk stages text, images, links, and file references in grid or list views with cross-app drag and drop through `NSItemProvider`. Desk isolates managed cache files and preserves external user file references, so removing items or clearing Desk never deletes external source files. |
| Flow and toolbox | Flow runs preset and user-configured sequential workflows with static port type checking, per-step timeouts, retry controls, and execution logs. The local toolbox inspects and extracts `zlib` ZIP archives with path-traversal checks, converts images via `ImageIO`, and provides local developer utilities. |
| Lianxing and Zhiwei | Lianxing (`builtin.menubar`) organizes macOS menu-bar items with an Island tray and per-app visibility controls; Zhiwei (`builtin.zhiwei`) surfaces live hardware HUDs (volume, display brightness, keyboard backlight), battery and Bluetooth headset levels, provenance-verified downloads tracking, focus timers, and local AI Coding Agent approval workflows in Island. |

The Liquid Celadon Glass interface ships 242 programmatic icons and 10 domain string catalogs covering 2,996 keys in Simplified Chinese and English. Visual appearance and motion adapt to macOS Light and Dark modes, Reduce Motion, Reduce Transparency, and Increase Contrast. See the [design system documentation](docs/design/DESIGN_SYSTEM.md) for component and token rules.

## System requirements and installation

WeavePivot requires macOS 26.0 or later. Install via Homebrew Cask, or download a Universal, Apple silicon (`arm64`), or Intel (`x86_64`) disk image directly.

### Install via Homebrew (recommended)

```bash
brew tap primordialweave/tap
brew install --cask weavepivot
```

Or in a single command:

```bash
brew install --cask primordialweave/tap/weavepivot
```

Upgrade and uninstall:

```bash
brew upgrade --cask weavepivot
brew uninstall --cask weavepivot          # Remove the app bundle only (keeps local history and settings)
brew uninstall --cask --zap weavepivot    # Also remove managed preferences, caches, and database (never touches external files)
```

### Manual DMG installation

1. Download the disk image for your Mac and `SHA256SUMS.txt`. Choose `WeavePivot-universal.dmg` if you are unsure which chip your Mac uses. [GitHub Releases](https://github.com/primordialweave/WeavePivot/releases/latest)
2. Compute the SHA-256 digest in Terminal and compare it against the matching entry in `SHA256SUMS.txt`:

```bash
shasum -a 256 WeavePivot-universal.dmg
```

3. Open the disk image and copy `WeavePivot.app` into `/Applications`.

### First-launch note (Gatekeeper)

Current community releases use ad hoc code signing with Hardened Runtime, and Apple Developer ID notarization is pending. Whether installed via Homebrew or a disk image, Gatekeeper may block the first launch of an unnotarized build. After verifying the checksum, approve the application in System Settings under Privacy & Security, or remove the quarantine extended attribute in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/WeavePivot.app
```

Open Settings → About → Check for Updates to read release notes and download an update. To receive update notices, enable automatic checks in Settings → General. Community DMG builds complete installation in Finder, while Homebrew users can upgrade via `brew upgrade --cask weavepivot`. [Release distribution guide](docs/engineering/RELEASE_DISTRIBUTION.md)

## Privacy, permissions, and data

- WeavePivot processes clipboard history, screen captures, OCR text, and workflow steps on the local device. The application installs no background daemon, registers no automatic login item, and embeds no telemetry SDK.
- The application requests macOS system permissions such as Screen Recording and Accessibility on demand when the user triggers the corresponding capability.
- External plugins receive no network access by default. The host mediates network requests after per-plugin authorization, as documented in the [architecture decision records](docs/decisions/DECISIONS.md).
- WeavePivot stores its SQLite database, preferences, and managed cache in `~/Library/Application Support/WeavePivot/`. Quitting the app and deleting `/Applications/WeavePivot.app` removes the application binary; deleting that support directory removes local history and cached data.

## Building from source

Building WeavePivot requires macOS 26.0 or later, Xcode 26 or later, Swift 6, and the Python 3 standard library. Repository build, verification, and packaging tasks run through [scripts/wp.py](scripts/wp.py).

Clone the repository and build a runnable local bundle at `.build/WeavePivot.app`:

```bash
git clone https://github.com/primordialweave/WeavePivot.git
cd WeavePivot
python3 scripts/wp.py build-local
```

Run static engineering rule checks and SwiftPM core unit tests:

```bash
python3 scripts/wp.py verify --quick
```

Run the full native XCTest suite, application smoke checks, and repository size audit:

```bash
python3 scripts/wp.py verify --full --smoke-trials 1
python3 scripts/wp.py size-audit --strict
```

Build the three DMGs, the Universal ZIP, and the SHA-256 checksum list.

```bash
python3 scripts/wp.py package --dmg --zip --stable-alias
```

## Architecture

`Package.swift` enforces a 16-module unidirectional directed acyclic graph with 6 core layers and 10 isolated built-in plugins (plus 3 standalone ObjC helper targets). Every build configuration treats compiler warnings as errors. The core layers consist of `WeavePluginKit`, `WeaveKernelCore`, `WeaveServices`, `WeaveDesignSystem`, `WeaveFlowEngine`, and `WeaveMediaUI`. Built-in plugins cannot import sibling plugin modules.

The Xcode project defines three targets: the `WeavePivot` host application, the `WeavePivotTests` test bundle, and `WeaveJSCWorker`, which runs JavaScriptCore plugin scripts inside a separate App Sandbox process. See the [repository structure contract](docs/engineering/REPOSITORY_STRUCTURE.md), [system architecture](docs/engineering/ARCHITECTURE.md), [plugin architecture](docs/engineering/PLUGIN_ARCHITECTURE.md), and [engineering workflow guide](docs/engineering/GITHUB_WORKFLOW.md) for module boundaries and CI pipelines.

## Verification status

On a GitHub-hosted macOS 26 runner, `main` passed static engineering rules (currently 49 active rules on the repository), SwiftPM core unit tests, native XCTest cases, native smoke checks, and Universal Release build, code-signature, and `WeaveJSCWorker` App Sandbox checks. The [GitHub Actions verification run](https://github.com/primordialweave/WeavePivot/actions/runs/48044685349) publishes historical logs and artifacts, and the [test plan](docs/engineering/TEST_PLAN.md) defines the test scope.

Three verification items remain pending: Apple Developer ID signing and notarization stapling, physical Intel `x86_64` hardware testing, and full manual VoiceOver walkthroughs under macOS accessibility settings.

## Roadmap

| Release | Scope |
| --- | --- |
| V0.1 | This milestone delivers Island, Weft, Clipboard history, region Capture, Desk staging, and cross-app drag and drop. |
| V0.2 | This milestone adds user-facing Flow presets, path-safe ZIP inspection and extraction, non-destructive image conversion, menu-bar management, and workspace profiles. |
| V0.3 | This milestone adds configurable sequential workflows with static port type checking, per-step timeouts, failure retries, Liquid Celadon Control Center, Eclipse theme toggle, Fluid Motion V3.3, and refreshed DMG installer UX. The current release baseline is `0.3.0`. |
| V1.0+ | Future releases target large-library performance tuning, full manual accessibility verification, notarized Developer ID distribution, and external plugin distribution. |

The [feature matrix](docs/product/FEATURE_MATRIX.md) tracks delivery scope and acceptance criteria.

## Documentation and contributing

| Area | Documents |
| --- | --- |
| Product and requirements | [Product vision](docs/product/PRODUCT_VISION.md) · [Feature matrix](docs/product/FEATURE_MATRIX.md) · [Product requirements](docs/product/PRD.md) |
| Design and interaction | [Design system](docs/design/DESIGN_SYSTEM.md) · [Jade UI standard](docs/design/JADE_UI_STANDARD.md) · [Interaction specification](docs/design/INTERACTION_SPEC.md) · [Island specification](docs/design/WEAVE_ISLAND_SPEC.md) · [Brand assets](design/README.md) |
| Architecture and engineering | [Architecture decisions](docs/decisions/DECISIONS.md) · [System architecture](docs/engineering/ARCHITECTURE.md) · [Plugin architecture](docs/engineering/PLUGIN_ARCHITECTURE.md) · [Engineering workflow](docs/engineering/GITHUB_WORKFLOW.md) · [Release guide](docs/engineering/RELEASE_DISTRIBUTION.md) |

Contributors can file bug reports, feature proposals, and engineering discussions in [GitHub Issues](https://github.com/primordialweave/WeavePivot/issues). Before opening a pull request, review the [contribution guide](CONTRIBUTING.md) and the [Contributor License Agreement](CLA.md).

## License and governance

First-party source code and technical documentation covered by the GPL use the GNU General Public License version 3 only, SPDX identifier `GPL-3.0-only`. The license permits personal and commercial use, study, modification, and redistribution, including paid distribution. When conveying covered works, distributors must preserve applicable copyright and warranty notices, mark modifications, and fulfill the corresponding-source and copyleft obligations of GPLv3. Full terms appear in [LICENSE](LICENSE), [NOTICE](NOTICE), and [COPYRIGHT](COPYRIGHT.md).

Separate policies govern official WeavePivot and Primordial Weave names, logos, app icons, and reserved standalone artwork, which the software license does not grant. Unofficial distributions must replace reserved brand and decorative assets before redistribution. Details appear in the [trademark policy](TRADEMARKS.md), [visual asset license](ASSET_LICENSE.md), [commercial licensing guide](COMMERCIAL_LICENSE.md), and [third-party notices](THIRD_PARTY_NOTICES.md).

Will, GitHub account [xuewill](https://github.com/xuewill), created WeavePivot at Primordial Weave.
