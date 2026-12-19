# 织枢 WeavePivot · 视觉设计资产库（Brand V3 现役精简版）

> **当前版本**：Brand V3（四方青玉云结 × 独立暖香槟金菱枢） · **最后整理**：2026-12-16  
> **配套规范**：[仓库目录契约](../docs/engineering/REPOSITORY_STRUCTURE.md) · [资产规范](../docs/design/ASSET_GUIDELINES.md) · [资产总台账](../docs/design/ASSET_INVENTORY.md)

本目录仅保留与 `WeavePivot/Resources/Assets.xcassets`、DMG 打包脚本及项目 README 同步的现役离线视觉资产与品牌矢量源文件。所有文件名均遵循全小写 ASCII 连字符（`kebab-case`）规范，完整 SHA-256 与尺寸校验记录在 [assets/manifest.csv](assets/manifest.csv)。

---

## 1. 目录结构

```text
design/
├── README.md                            # 本目录总说明（Brand V3 现役精简版）
├── assets/                              # 现役导出资产与唯一 SHA-256 清单（共 24 项）
│   ├── manifest.csv                     # 全部 24 项现役资产索引、尺寸、接入状态与 SHA-256
│   ├── branding/                        # Brand V3 四方青玉云结透明主标与织枢朱砂印
│   │   └── app-icon/                    # 浅瓷青玉默认 AppIcon（10 槽位）+ 浅/深色 1024×1024 图标
│   ├── icons/menu-bar/                  # 20×18 pt 纯闭合矢量无遮罩 C4 菜单栏模板（SVG + 1x/2x/3x PNG）
│   ├── patterns/eastern/                # 2 款现役东方纹样矢量（如意云 / 织结分隔，浅/深 SVG 共 4 件）
│   └── backgrounds/installer/           # Finder 安装卷背景（1x/2x TIFF）
└── sources/branding/                    # 品牌矢量源稿与字体溯源文档
    ├── background-weavepivot-installer.svg
    ├── brand-weavepivot-wordmark-en.svg
    ├── brand-weavepivot-wordmark-zh.svg
    └── provenance-and-typography.md
```

---

## 2. 现役资产接入约定

- **品牌主标与 AppIcon（Brand V3）**：四方宋瓷青玉如意云纹交织结 + 独立镂空沟道 + 中心暖香槟金（`#DFBE7A`）旋转菱枢。
  - `assets/branding/brand-weavepivot-mark-primary.png`（`1024×1024` 零杂点透明 RGBA）同步至 `Assets.xcassets/brand-weavepivot-mark-primary`（运行时另派 `512×512` 至 `brand-jade-mark`），并供根目录 [README.md](../README.md) 引用。
  - `assets/branding/app-icon/AppIcon.appiconset` 为 **浅瓷青玉（Light Porcelain）** 10 槽位标准 macOS HIG 图标（`824×824` 居中网格、22.4% 连续曲率圆角、柔和底影），与 `brand-weavepivot-app-icon-{light,dark}.png` 均已同步至 `WeavePivot/Resources/Assets.xcassets`。
- **原生菜单栏模板**：`assets/icons/menu-bar/icon-weavepivot-menu-bar-template.svg`（`20 × 18 pt`，纯闭合 `fill-rule="evenodd"` C4 矢量、零 `<mask>`、零位图），同步至 `Assets.xcassets/icon-weavepivot-menu-bar-template`，在 AppKit 中以 `isTemplate = true` 自适应浅/深/透明菜单栏；同目录保留 CoreSVG 渲染的 `1x/2x/3x` PNG 伴生参考。
- **字标与朱砂印**：中文 Noto Serif CJK SC 与英文 EB Garamond 转曲矢量 SVG 位于 `sources/branding/brand-weavepivot-wordmark-{zh,en}.svg`，与朱砂印 `assets/branding/brand-weavepivot-seal-vermilion.png` 均已同步至 `Assets.xcassets`（零字体二进制）；详见 [sources/branding/provenance-and-typography.md](sources/branding/provenance-and-typography.md)。
- **东方纹样与生产图标**：`assets/patterns/eastern/` 保留现役 `pattern-ruyi-cloud-{light,dark}.svg` 与 `pattern-thread-divider-{light,dark}.svg`；界面背景已以 `.heic` 直接维护在 `WeavePivot/Resources/Assets.xcassets/bg-*/`；生产界面图标已统一由 242 枚代码驱动液态青玉动态图标体系（`JadeIconName`）提供。
- **Finder 安装卷背景**：`assets/backgrounds/installer/background-weavepivot-installer.tiff`（`660×432 pt`，内含 `72/144 dpi` 的 `1x/2x` 多页 Retina TIFF，采用温润青玉 × 液态玻璃 + 羽化龙泉青釉天际双外观可读方案）由 `scripts/wp_lib/dmg_layout.py` 在 DMG 打包时直接写入；可编辑矢量源稿见 [background-weavepivot-installer.svg](sources/branding/background-weavepivot-installer.svg)。

---

## 3. 清理归档记录

- **2026-12-16（现役精简化）**：清理工作树中全部未入包的历史原型与构建脚本（原 `prototypes/`、`sources/prototypes/`）、未使用的无缝材质与脚本（原 `assets/textures/`、`sources/textures/`）、未压缩界面背景 PNG 源图（原 `assets/backgrounds/interface/`，运行时已改用 `Assets.xcassets` 内的 `.heic`）、未入包的 6 套东方纹样与 `@2x.png` 预览及旧映射（原 `sources/patterns/`、`sources/icons/`）、过时的旧几何单色标与冗余 PNG/源图（原 `brand-weavepivot-mark-mono-*`、`brand-weavepivot-wordmark-*.png`、`source-vermilion-seal.png`、`brand-weavepivot-seal-vermilion.svg`），并同步移除 `manifest.csv` 中的 25 条历史 `icons/feature/*` 死记录。以上历史资产均完整保留在 Git 历史中，需要时可随时检出。
- **2026-11-29**：移除早期概念截图（`sources/legacy-concepts/`）、非基线原型（`prototypes/png/island/fusion-v2/`）及 V2 过时参考图。
