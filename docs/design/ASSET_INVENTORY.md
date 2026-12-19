# 织枢 WeavePivot — 视觉资产与界面原型总清单 V3.0 正式定稿

> **文档版本**：V3.0 正式定稿（同步 Brand V3 与 `design/` 资产重构） · **最后更新**：2026-11-29  
> **校验清单**：全量 109 项资产 SHA-256 见 [design/assets/manifest.csv](../../design/assets/manifest.csv)；目录说明见 [design/README.md](../../design/README.md)。

---

## 1. 资产状态定义

| 状态标签 | 含义说明 |
|---|---|
| **已接入运行时（Installed in App）** | 已正式合入 `WeavePivot/Resources/Assets.xcassets` 或 `WeavePivot/DesignSystem/` 并通过 Xcode 编译与冒烟校验 |
| **已交付设计库（Staged in `design/`）** | 规范化导出件、源文件与 SHA-256 摘要已完整收敛于 `design/`，供原型参考或后续迭代按需引入 |
| **已接入发行镜像** | 由发行打包脚本写入 DMG 的资源 |
| **已交付原型库（Design Prototypes）** | 用于规格评审与工程对照的 `@2x` 静态原型与交互总控台，不直接打包进生产客户端 |

---

## 2. 视觉资产与运行时接入总表

| 资产组 ID | 仓库路径 | 资产内容与规格摘要 | 运行时状态 | 对应运行时位置 |
|---|---|---|---|---|
| **AST-BRAND-01** | `design/assets/branding/` | **Brand V3 四方青玉云结主标**（零杂点透明 RGBA `1024×1024`）、黑/白/青墨单色闭合矢量（SVG + PNG）、转曲中英字标（Noto Serif CJK SC + EB Garamond）、织枢朱砂印 | **已接入运行时** | `Assets.xcassets/brand-weavepivot-mark-primary`、`brand-jade-mark`、`brand-weavepivot-wordmark-{zh,en}`、`brand-weavepivot-seal-vermilion` |
| **AST-ICON-01** | `design/assets/branding/app-icon/` | **Brand V3 浅瓷青玉默认 `AppIcon.appiconset`**（完整 10 槽位 `16@1x`~`512@2x`）+ `brand-weavepivot-app-icon-light.png`（默认）与 `brand-weavepivot-app-icon-dark.png`（曜黑青玉备选） | **已接入运行时**（默认浅瓷青玉） | `Assets.xcassets/AppIcon.appiconset` |
| **AST-MENU-01** | `design/assets/icons/menu-bar/` | **Brand V3 原生菜单栏模板** `icon-weavepivot-menu-bar-template.svg`（`20×18 pt` 纯闭合 C4 无遮罩矢量 + `1x/2x/3x` PNG） | **已接入运行时** | `Assets.xcassets/icon-weavepivot-menu-bar-template`（`ShellMenuController.swift`） |
| **AST-ICON-02** | `design/assets/icons/feature/` | 8 枚 `24×24` 织枢专属模板矢量 SVG（`wp-icon-island-hub`、`wp-icon-weave-desk`、`wp-icon-weave-flow`、`wp-icon-quick-collect`、`wp-icon-capture-to-desk`、`wp-icon-clipboard-to-flow`、`wp-icon-flow-presets`、`wp-icon-flow-results`）及 `WeavePivotFeatureIcons.xcassets` | **已接入运行时（8/8 全量）** | `Assets.xcassets/wp-icon-*.imageset` |
| **AST-SYM-01** | `design/sources/icons/` | 30 个系统原生 SF Symbols 语义映射与回退表（`icon-mapping.json` / `icon-reference.md`） | **已接入运行时** | `WeavePivot/DesignSystem/Icons/WeaveIcons.swift` |
| **AST-JADE-ICON** | `WeavePivot/DesignSystem/Jade/` | **122 枚代码驱动动态青玉图标**（含 Brand V3 `.brand` 四方云结 + 暖金菱枢，支持光韵/质感/微动效与图鉴实时预览） | **已接入运行时（122/122）** | `JadeIconSystem.swift`、`JadeIconPathsCore.swift` 等 |
| **AST-PAT-01** | `design/assets/patterns/eastern/` | 8 款东方几何与自然纹样（平织、斜织、如意云、卷云边、平水纹、回水环、玉线角、织结分隔），浅/深独立 SVG + `@2x` PNG（共 32 件） | **精选已接入，其余设计库留存** | `Assets.xcassets/pattern-ruyi-cloud`、`pattern-thread-divider` |
| **AST-TEX-01** | `design/assets/textures/seamless/` | 3 款可复现无缝透明材质 PNG（玉石细纹 `jade-vein`、宣纸纤维 `paper-fibre`、微噪声 `micro-grain`，浅/深 `512×512`，脚本见 `design/sources/textures/generate-textures.py`） | **已交付设计库** | 按需选用（当前运行时青玉肌理由 `DesignSystem/Jade/` 程序化渲染） |
| **AST-BG-01** | `design/assets/backgrounds/interface/` | 3 主题界面留白背景 PNG（山水留白 `ink-wash`、竹影 `bamboo`、青瓷釉面 `celadon`，浅/深 × `wide`/`window`/`card` 共 18 件） | **精选已接入，其余设计库留存** | `Assets.xcassets/bg-{bamboo,celadon,ink-wash}-empty`、`bg-celadon-landscape-window-light` |
| **AST-BG-02** | `design/assets/backgrounds/installer/background-weavepivot-installer.tiff` | Finder 安装窗口背景，Brand V3 `织枢` 朱砂印与 `WeavePivot` 字标、素瓷青纱与羽化龙泉青釉天际（浅/深双外观可读）、无框悬浮图标区与液态玻璃香槟金菱枢青玉流向箭头，`660×432 pt`，内含 `660×432 @72dpi`、`1320×864 @144dpi` 两档栅格 | **已接入发行镜像** | DMG 的 `.background/installer.tiff` |
| **AST-MOTION-01** | `WeavePivot/DesignSystem/` | 织岛六态与「金纬」悬带弹簧形变、Liquid Glass 过渡、流光金线（ADR-021）及 Reduce Motion 降级 | **已接入运行时** | `DesignSystem/Tokens/`、`StageHosts/` |
| **AST-CTRL-01** | `WeavePivot/DesignSystem/` | 12 大原生 Liquid Glass 组件 + 青玉组件图鉴全量基础/提示/反馈/弹窗/12 组场景组件 | **已接入运行时** | `DesignSystem/Components/`、`DesignSystem/Jade/` |

---

## 3. 模块化高保真界面原型与组件设计板（`design/prototypes/`）

全套 **6 大模块、14 张 `@2x` Retina 高清原型图**、配套工程批注单（各子目录 `SPEC.md`）、SHA-256 清单（[manifest-prototypes.csv](../../design/prototypes/manifest-prototypes.csv)）、交互式总控台（[index.html](../../design/prototypes/index.html)）及 **2 张青玉组件扩展静态设计板**（`components/`）已统一维护：

| 原型编号 | 仓库文件（位于 `design/prototypes/`） | 覆盖界面状态与外观 | 关联需求 ID | 说明 |
|---|---|---|---|---|
| **PROTO-ISL-01** | `island/prototype-island-states-{light,dark}-v2@2x.png`<br/>`island/SPEC.md` | 有刘海屏六态（`dormant` 纯黑贴合、`awake`、`compact`、`result`、`expanded`、`error`）浅/深色对照 | `ISL-01..03` | M2 规格对照（后续新增「金纬」交互见 `WEAVE_WEFT_INTERACTION_SPEC.md`） |
| **PROTO-ISL-02** | `island/prototype-island-fallbacks-v2@2x.png`<br/>`island/SPEC.md` | 无刘海外接屏顶部液态玻璃胶囊降级、菜单栏拥挤避让、降低透明度降级 | `ISL-01`、`A11Y-01` | M2 降级对照 |
| **PROTO-CLIP-01** | `clipboard/prototype-clipboard-quickpanel-and-hub-light-v2@2x.png`<br/>`clipboard/prototype-clipboard-privacy-and-dark-v2@2x.png`<br/>`clipboard/SPEC.md` | `⇧⌘V` 快取窗、主窗口详情检视、暂停横幅、敏感跳过与原子清空确认 | `CLIP-01..03` | M3 规格对照 |
| **PROTO-CAP-01** | `capture/prototype-capture-region-and-preview-v2@2x.png`<br/>`capture/SPEC.md` | `⇧⌘6` 区域框选器、放大镜准星、键盘微调胶囊、悬浮液态玻璃预览条 | `CAP-01` | M4 规格对照 |
| **PROTO-CAP-02** | `capture/prototype-capture-permission-and-ocr-v2@2x.png`<br/>`capture/SPEC.md` | 屏幕录制未授权/撤回引导卡 + 离线 Vision OCR 与轻量标注工具栏 | `CAP-01`、`CAP-02` | M4 / M5 规格对照 |
| **PROTO-DESK-01** | `desk/prototype-desk-grid-multiselect-light-v2@2x.png`<br/>`desk/prototype-desk-grid-dark-v2@2x.png`<br/>`desk/prototype-desk-list-empty-drop-light-v2@2x.png`<br/>`desk/SPEC.md` | 统一悬浮液态玻璃侧栏主窗口、网格多选与批量浮岛、列表/空态/拖放/缺失恢复 | `CORE-01`、`DESK-01..02` | M4 / M5 规格对照 |
| **PROTO-SET-01** | `settings/prototype-settings-privacy-and-shortcuts-light-v2@2x.png`<br/>`settings/prototype-settings-general-and-about-dark-v2@2x.png`<br/>`settings/SPEC.md` | 隐私存储策略、快捷键冲突提示、双语切换、权限诊断与关于页 | `CORE-01/02`、`CLIP-02`、`DATA-01` | M2–M5 规格对照（实际 App 关于页已升级至 Brand V3） |
| **PROTO-FLOW-01 / ARCH-01** | `flow/prototype-flow-presets-and-toolbox-light-v2@2x.png`<br/>`flow/SPEC.md` | V0.2 织流预设中心 + 安全 ZIP 预览解压与 ImageIO 图片转换工具箱 | `FLOW-01`、`ARCH-01` | M6 规格对照 |
| **PROTO-FLOW-02** | `flow/prototype-flow-configurable-editor-dark-v2@2x.png`<br/>`flow/SPEC.md` | V0.3 可配置串行工作流编排器、单步参数检查器与运行历史回溯 | `FLOW-02` | M7 规格对照 |
| **PROTO-COMP-01** | `components/jade-component-proposal.png`<br/>`components/jade-feedback-and-dialogs-proposal.png` | 青玉组件扩展提案静态设计板（基础/提示/反馈/弹窗/场景组件） | `CORE-01`、`A11Y-01` | 关联 [COMPONENT_EXPANSION_PROPOSAL.md](COMPONENT_EXPANSION_PROPOSAL.md) |

---

## 4. 已退役历史资产归档说明（2026-11-29 清理）

为保持仓库整洁、消除非 ASCII 文件名与过期视觉干扰，以下历史资产已于 **2026-11-29** 从工作树移除（全部完整保留于 Git 历史中可随时追溯）：
- **早期立项中文概念截图**（原 `design/sources/legacy-concepts/` 10 张 PNG，含 `#27E684` / `⇧⌘5` 等已修正偏差，原提交如 `dbc988b`）；
- **被否决的非基线织岛原型**（原 `design/prototypes/png/island/fusion-v2/`，因违背 ADR-012/014/015 于 2026-11-19 明确否决）；
- **旧版 Brand V2 无限环资产与 V1 参考素材**（V2 横幅、组合 Lockup、黑色旧图标、彩色菜单栏参考图、V1 `ui-reference/` 图标、旧装饰废稿、重复 `.webp` 副本与批量交付审查拼图）。
