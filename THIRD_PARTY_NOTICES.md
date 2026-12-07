# Third-party notices | 第三方版权及许可声明

Audit baseline: 2026-12-07 (native Swift 6 / macOS 26+ source tree on `codex/poc-notch-window`, including `Package.swift`, `WeavePivot.xcodeproj`, `WeavePivot/`, `Tests/`, `scripts/`, and `.github/workflows/`).

- **Third-party SwiftPM packages**: **None (`0`)**. `Package.swift` defines 14 first-party modules with zero external package dependencies; `WeaveJSCWorker` has zero SwiftPM dependencies.
- **Third-party Python / CI dependencies**: **None (`0`)**. Tooling in `scripts/` uses the Python 3 standard library only; GitHub Actions workflows use only official `actions/*` steps and preinstalled `gh`.
- **Bundled third-party fonts**: **None (`0`)**. Enforced by automated gate `PRJ-02`; runtime UI uses macOS system fonts (`PingFang SC`, `SF Pro`) exclusively.
- **Platform dynamic libraries**: WeavePivot links only Apple macOS 26+ SDK frameworks plus the OS-provided `libsqlite3` and `zlib` libraries; none are vendored or statically bundled in the repository or release artifacts.

> This register documents the audited dependency baseline as of 2026-12-07. It is an engineering inventory, not formal legal counsel, and must be re-verified before every release.

## Register

| Component or asset | Version / source | License | Copyright / attribution | Distribution status |
| --- | --- | --- | --- | --- |
| GNU GPL v3.0 license text (`LICENSE`) | Version 3, 29 June 2007 · [GNU](https://www.gnu.org/licenses/gpl-3.0.html) · [SPDX](https://github.com/spdx/license-list-data/blob/main/text/GPL-3.0-only.txt) | Verbatim copying and distribution permitted; modification of license text prohibited | Copyright © 2007 Free Software Foundation, Inc. | License text distributed alongside source and release packages; not a runtime code dependency |
| Apple macOS 26+ SDK Frameworks (`SwiftUI`, `AppKit`, `ScreenCaptureKit`, `Vision`, `VisionKit`, `EventKit`, `ExtensionKit`, `JavaScriptCore`, `CryptoKit`, `Network`, `PDFKit`, `AVFoundation`, `AppIntents`, `NaturalLanguage`, `Translation`, etc.) | Apple macOS 26+ SDK | Apple SDK & Platform License Terms | Copyright © Apple Inc. | Dynamically linked OS frameworks; never bundled in app or repository |
| `libsqlite3` (macOS system library) | OS-provided `libsqlite3.tbd` | Public Domain | SQLite Authors | Dynamically linked OS library; not vendored |
| `zlib` (macOS system library) | OS-provided `libz.tbd` | zlib License | Copyright © Jean-loup Gailly and Mark Adler | Dynamically linked OS library; not vendored |
| Noto Serif CJK SC & EB Garamond (design-source typography only) | Design-time brand wordmark masters (`design/assets/branding/brand-weavepivot-wordmark-*.png`) | SIL Open Font License 1.1 (`OFL-1.1`) | Google / Adobe (Noto Serif CJK SC); Georg Duffner & Octavio Pardo (EB Garamond) | Outlined in offline design sources only; **zero font binaries bundled** in `WeavePivot.app` (`PRJ-02`) |

## Before adding dependencies or assets

- Inventory direct and transitive dependencies, vendored code, fonts, symbols, images, audio, snippets and generated assets; record exact version, source, license, copyright and required notices.
- Preserve upstream license texts and attribution where required. Check both planned community distribution and future proprietary/commercial distribution.
- Review copyleft, noncommercial, source-available, patent, attribution and redistribution restrictions before adoption; do not assume license compatibility.
- Apple SDKs, SF Symbols and platform assets remain subject to applicable Apple terms; references in planning documents are not evidence that those materials are bundled or redistributable.
- Do not include unknown-license materials until cleared. Recheck the inventory and packaging notices before every release.

Third-party licenses govern their respective materials and are not replaced by the root [LICENSE](LICENSE). See [ASSET_LICENSE.md](ASSET_LICENSE.md) for first-party artwork distinctions.
