# 织枢 WeavePivot · 视觉设计资产库（Brand V3 统一目录）

> **当前版本**：Brand V3（四方青玉云结 × 暖赤金枢） · **最后整理**：2026-11-29  
> **配套规范**：[仓库目录契约](../docs/engineering/REPOSITORY_STRUCTURE.md) · [资产规范](../docs/design/ASSET_GUIDELINES.md) · [资产总台账](../docs/design/ASSET_INVENTORY.md)

本目录统一收敛织枢（WeavePivot）的全部离线视觉资产、模块化高保真界面原型、映射元数据与离线复现脚本。所有文件名均遵循全小写 ASCII 连字符（`kebab-case`）规范，完整 SHA-256 与尺寸校验记录在 [assets/manifest.csv](assets/manifest.csv)。

---

## 1. 目录结构

```text
design/
├── README.md                            # 本目录总说明（Brand V3 统一版）
├── assets/                              # 规范化导出资产与唯一 SHA-256 清单
│   ├── manifest.csv                     # 全量 109 项资产索引、尺寸、接入状态与 SHA-256
│   ├── branding/                        # Brand V3 四方青玉云结主标、单色标、中英转曲字标、朱砂印
│   │   └── app-icon/                    # 浅瓷青玉默认 AppIcon（10 槽位）+ 浅/深色 1024×1024 母图
│   ├── icons/
│   │   ├── menu-bar/                    # 20×18 pt 纯闭合矢量无遮罩 C4 菜单栏模板（SVG + 1x/2x/3x PNG）
│   │   └── feature/                     # 8 枚 24×24 织枢专属模板 SVG + WeavePivotFeatureIcons.xcassets
│   ├── patterns/eastern/                # 8 款东方几何与自然纹样（浅/深 SVG + @2x PNG，共 32 件）
│   ├── textures/seamless/               # 3 款 512×512 无缝透明材质 PNG（玉石细纹/宣纸纤维/微噪声）
│   └── backgrounds/
│       ├── interface/                   # 3 主题（山水留白/竹影/青瓷釉面）× 浅/深 × wide/window/card PNG
│       └── installer/                   # Finder 安装卷背景（1x/2x TIFF）
├── prototypes/                          # 模块化高保真界面原型库与青玉组件扩展设计板
│   ├── README.md                        # 原型目录说明与复现指令
│   ├── index.html                       # 交互式总控台（6 大模块 14 张 @2x 原型 + 测量批注浮层）
│   ├── manifest-prototypes.csv          # 原型文件 SHA-256 校验清单
│   ├── {island,desk,clipboard,capture,settings,flow}/
│   └── components/                      # 青玉组件扩展提案设计板（关联 COMPONENT_EXPANSION_PROPOSAL.md）
└── sources/                             # 按资产类型归档的可编辑源文件、语义映射与复现管线
    ├── branding/                        # 中英转曲字标 SVG、朱砂印源图与 Brand V3 溯源文档
    ├── icons/                           # 30 项系统 SF Symbols 语义映射（icon-mapping.json / icon-reference.md）
    ├── patterns/                        # 8 款东方纹样平铺模式与叠加不透明度映射（pattern-mapping.json）
    ├── textures/                        # 无缝材质离线生成脚本（generate-textures.py）与背景裁切元数据
    └── prototypes/                      # 原型生成源码（CSS 令牌 + Python/Swift WebKit @2x 渲染管线）
```

---

## 2. 关键资产接入约定

### 2.1 品牌主标、AppIcon 与菜单栏模板（Brand V3）
- **核心图形**：四方宋瓷青玉如意云纹交织结 + 中心拉丝暖香槟金（`#DFBE7A`）旋转菱枢，9 个独立负形开孔（四瓣内卷 + 四方框角 + 中心金菱）。
- **AppIcon**：`assets/branding/app-icon/AppIcon.appiconset` 为默认 **浅瓷青玉（Light Porcelain）** 10 槽位标准 macOS 图标，已全量安装至 `WeavePivot/Resources/Assets.xcassets/AppIcon.appiconset`；同目录保留 `brand-weavepivot-app-icon-dark.png`（曜黑青玉）作为深色备选。
- **独立主标与单色标**：`brand-weavepivot-mark-primary.png` 为零杂点透明 RGBA（侧栏 `54×54`、关于页 `56×56` 等方形位使用）；单色矢量 `brand-weavepivot-mark-mono-{black,jade,white}.svg` 与 PNG 共用闭合路径无遮罩轮廓。
- **原生菜单栏模板**：`assets/icons/menu-bar/icon-weavepivot-menu-bar-template.svg` 为 **`20 × 18 pt`** 纯闭合 `fill-rule="evenodd"` C4 矢量模板（零 `<mask>`、零位图），在 AppKit 中启用 `isTemplate = true` 自动随浅/深/透明菜单栏着色。
- **字体与朱砂印**：中文 Noto Serif CJK SC、英文 EB Garamond 均已转曲为路径或独立 PNG，安装包零字体二进制；详见 [sources/branding/provenance-and-typography.md](sources/branding/provenance-and-typography.md)。

### 2.2 图标、纹样、材质与背景
- **功能图标体系**：常规控件遵循 `sources/icons/icon-mapping.json` 的 30 项系统 SF Symbols 映射（带兼容回退，生产实现在 `WeavePivot/DesignSystem/Icons/WeaveIcons.swift`）；8 枚专属功能图标（`wp-icon-*`）与 **122 枚代码驱动动态玉器图标（`WeavePivot/DesignSystem/Jade/JadeIconSystem.swift`）** 均已接入运行时。
- **东方纹样（`assets/patterns/eastern/`）**：`tile-xy`（平织 `80×80`、斜织 `96×96`、平水纹 `160×72`）、`tile-x`（卷云边 `176×42`）、`standalone`（如意云 `224×110`、回水环 `220×130`、玉线角 `110×110`、织结分隔 `264×34`）；浅/深色独立选用，不直接反相。详细参数见 [sources/patterns/pattern-mapping.json](sources/patterns/pattern-mapping.json)。
- **无缝材质（`assets/textures/seamless/`）**：`512×512 px` 透明 `@2x` PNG 按 `256×256 pt` 双向平铺（不拉伸），浅/深色推荐图层叠加起点：玉石细纹 `72% / 63%`、宣纸纤维 `67% / 56%`、微噪声 `68% / 62%`。可通过 `python3 design/sources/textures/generate-textures.py <output_dir>` 离线复现。
- **界面留白背景（`assets/backgrounds/interface/`）**：`wide (1920×1080)`、`window (1440×900)`、`card (800×600)` 仅用于空状态或引导页，左侧 `x=8%–56%, y=16%–52%` 为预设文字安全区，禁止铺在常态密集素材列表下方。
- **Finder 安装卷背景（`assets/backgrounds/installer/`）**：`660×448 pt`，TIFF 内含 `1x` 与 `2x`，由打包脚本写入安装卷。可编辑源稿见 [background-weavepivot-installer.svg](sources/branding/background-weavepivot-installer.svg)。

---

## 3. 历史清理说明（2026-11-29）
- 已从工作树移除废弃的早期概念截图（原 `sources/legacy-concepts/`）、被否决的非基线原型（原 `prototypes/png/island/fusion-v2/`）、过时的 V2 无限环品牌横幅/组合图/彩色菜单栏参考图、旧版 V1 `ui-reference` 图标与装饰废稿、重复 `.webp` 副本及零体积 `assets/animations/` 目录；上述历史记录均完整保留在 Git 提交历史中。
- 原分散的 `README-BATCH01.md`、`README-BATCH02.md` 与 `manifest-batch01/02.csv` 已合并至本文件与统一的 [assets/manifest.csv](assets/manifest.csv)。
