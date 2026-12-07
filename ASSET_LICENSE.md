# Brand and visual asset licensing | 视觉资产授权

## Scope

Unless explicitly licensed otherwise, the following first-party **standalone brand and artwork assets** are excluded from the root software license and reserved by Will (willxue) for assets he owns, or by their respective rights holders, to the extent rights subsist:

- Official Primordial Weave and WeavePivot logos, wordmarks and App Icon masters, and official menu-bar brand marks.
- Dedicated character/Bot illustrations, mascot artwork, branded campaign art, wallpapers, and promotional imagery.
- Original decorative artwork, textures, patterns, backgrounds and animations designated as reserved in their asset manifest, including artwork for the celadon-jade visual identity.

This exclusion does not reserve ordinary software code, functional UI layout, design-token definitions or technical documentation merely because they implement the visual theme. Rights in concepts, styles and unprotectable elements are not claimed. Third-party and AI-assisted assets require separate provenance and rights checks; no exclusive right is asserted where none exists.

Reserved artwork must be separately identifiable, independently licensed and replaceable. Do not apply this exclusion to any material that forms part of a GPL-covered work or its Corresponding Source where doing so would impose additional restrictions or prevent GPL compliance. Provide appropriately licensed placeholders or replacements and build instructions so recipients can build and run the GPL-covered code without restricted assets. Do not distribute incompatible combined works.

## Use

Public visibility is not permission to reuse reserved artwork. Unless a separate license or applicable law permits it, reproduction, modification, redistribution, and commercial use require permission. Unofficial builds should replace restricted assets with appropriately licensed alternatives. The right to reference the original project accurately is addressed in [TRADEMARKS.md](TRADEMARKS.md).

## Asset inventory and implementation

Asset paths, hashes, rights holders, licenses, provenance, and replacement notes are tracked in [design/assets/manifest.csv](design/assets/manifest.csv). Explicit per-asset licenses take precedence for those assets. Preserve third-party terms and do not distribute an asset with unresolved rights.

### Building unofficial GPL-compliant distributions

To build and redistribute an unofficial fork under `GPL-3.0-only` without reserved official branding or decorative backdrops, replace the following isolated Asset Catalog entries under `WeavePivot/Resources/Assets.xcassets/` with your own appropriately licensed assets (no Swift code changes are required unless you also rename the app display name / bundle identifier):

- **App Icon & Brand Marks**: `AppIcon.appiconset`, `brand-app-icon-*.imageset`, `brand-jade-mark.imageset`, `brand-weavepivot-*.imageset`, and `icon-weavepivot-menu-bar-template.imageset`.
- **Reserved Decorative Backdrops & Patterns**: `bg-*.imageset` and `pattern-*.imageset`.

All functional Swift UI code, `JadePalette` design tokens, layout code, and programmatic `JadeIcon` vector paths remain covered by `GPL-3.0-only` and compile cleanly after replacing the above Asset Catalog imagesets.

See [Asset inventory](docs/design/ASSET_INVENTORY.md), [Asset guidelines](docs/design/ASSET_GUIDELINES.md), and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The inventory is an engineering manifest, not proof of legal clearance.

中文摘要：Will（willxue）保留其依法拥有的品牌及独立美术资产权利，不限制 GPL 覆盖代码的合法商用和分发。官方品牌图形、角色和指定独立美术素材保留权利；功能性代码和普通设计规范不因此排除在软件许可之外。第三方及 AI 辅助素材须逐项核实来源和权利。
