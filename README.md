# WeavePivot · 织枢

Native macOS productivity hub — Island (织岛), Desk (织台), Flow (织流).

> **Status: documentation baseline V1.1; no native app build or hardware PoC has been verified.**

## Product direction
SwiftUI + AppKit, local-first, privacy-first, warm celadon-jade aesthetics. On compatible notched MacBooks, the Island should visually integrate with the notch; on unsupported or notch-free displays it uses a top capsule fallback. Only public macOS APIs.

## Roadmap
- **V0.1 Must:** menu bar/shortcut, Island, text/image clipboard history, user-initiated region capture, Desk storage and copy/drag export, privacy/accessibility baseline.
- **V0.1 optional:** OCR/basic annotations, file/link history and advanced search.
- **V0.2:** user-facing Flow presets, ZIP/image conversion, Dock window previews only after PoC.
- **V0.3:** configurable workflows.
- **V1.0:** production maturity, accessibility, performance and distribution refinement.

## Documentation
| Category | File |
|---|---|
| Product | [Vision](docs/product/PRODUCT_VISION.md) · [PRD](docs/product/PRD.md) · [Feature matrix](docs/product/FEATURE_MATRIX.md) |
| Design | [Design system](docs/design/DESIGN_SYSTEM.md) · [Island specification](docs/design/WEAVE_ISLAND_SPEC.md) · [Interaction specification](docs/design/INTERACTION_SPEC.md) · [Asset guidelines](docs/design/ASSET_GUIDELINES.md) |
| Engineering | [Architecture](docs/engineering/ARCHITECTURE.md) · [Technical feasibility](docs/engineering/TECHNICAL_FEASIBILITY.md) · [Development plan](docs/engineering/DEVELOPMENT_PLAN.md) · [Test plan](docs/engineering/TEST_PLAN.md) · [AI development guide](docs/engineering/AI_DEVELOPMENT_GUIDE.md) |
| Governance | [Decision log](docs/decisions/DECISIONS.md) · [AI agent contract](AGENTS.md) |

## Development readiness
Read AGENTS.md and the linked documents before coding. Accepted ADRs govern decisions; FEATURE_MATRIX governs version/tier, PRD behavior, interaction specs behavior states, DESIGN_SYSTEM visuals and ARCHITECTURE implementation. Do not claim PoC success without tests on real macOS hardware.

**Open decisions:** minimum macOS version (ADR-007), distribution/sandbox (ADR-008), clipboard retention defaults (ADR-009), notch fallback after PoC. These block release configuration but not isolated experiments.

## Next milestone
Create POC-NOTCH, POC-CLIP and POC-CAP as isolated native macOS experiments; record evidence in docs/testing/reports. No generated UI image is a substitute for a running build.

## V1.2 execution references
- [Canonical repository structure](docs/engineering/REPOSITORY_STRUCTURE.md)
- [Prototype and asset inventory](docs/design/ASSET_INVENTORY.md)
- [Milestone execution checklist](docs/engineering/EXECUTION_CHECKLIST.md)

These documents specify planned structure and outputs; they do not imply that source directories, assets or runnable macOS PoCs already exist.

## License | 许可证

WeavePivot is a source-available project. Covered first-party source code and technical documentation are licensed under the **[PolyForm Noncommercial License 1.0.0](LICENSE)** (`PolyForm-Noncommercial-1.0.0`), subject to separately licensed material.

Noncommercial use, study, modification and distribution are permitted within the license terms. Preserve the original-author and other required notices in [NOTICE](NOTICE) when redistributing. Commercial use outside the standard license's permissions requires separate written authorization. The license's express organizational exceptions remain in effect. Official brand assets are not included in the software grant where separately designated.

织枢采用源码可用（Source-Available）非商业授权：允许在协议范围内学习、使用、修改和分发，分发时须保留原作者及必要的版权声明。超出协议许可范围的商业用途须另行书面授权。官方品牌及指定视觉资产独立授权。

Original author / 原作者: **Will ([xuewill](https://github.com/xuewill))** · Primordial Weave (原初织界).

| Policy | File |
|---|---|
| Software license and attribution / 软件许可与署名 | [LICENSE](LICENSE) · [NOTICE](NOTICE) · [COPYRIGHT](COPYRIGHT.md) |
| Brand and visual assets / 品牌与素材 | [TRADEMARKS](TRADEMARKS.md) · [ASSET_LICENSE](ASSET_LICENSE.md) |
| Commercial licensing / 商业授权 | [COMMERCIAL_LICENSE](COMMERCIAL_LICENSE.md) |
| Contributions / 贡献规范 | [CONTRIBUTING](CONTRIBUTING.md) · [CLA](CLA.md) |
| Third-party notices / 第三方声明 | [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES.md) |
