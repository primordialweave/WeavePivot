# 织枢 WeavePivot — 视觉资产与界面原型总清单 V2.0 正式定稿

> **文档版本**：V2.0 正式定稿 · **最后更新**：2026-11-18
> **重大修正说明**：旧版清单曾标注「所有资产均尚未存在」，与当前仓库真实沉淀严重脱节。本定稿版全面盘点 `design/` 目录下**已真实交付的三批设计资产**、**现有的 3 张早期综合概念参考图**，以及**下一轮待拆分完善的模块化界面原型清单**。

---

## 1. 资产状态定义

| 状态标签 | 含义说明 |
|---|---|
| **已交付设计库（Staged in `design/`）** | 源文件、导出件与 SHA-256 清单已完整存在于 `design/` 目录，待对应研发里程碑（M2–M5）按需接入 `WeavePivot/Resources/Assets.xcassets` |
| **已接入运行时（Installed in App）** | 已正式合入 Xcode 工程并在真机浅/深色外观下验证通过（当前 M0 壳层仅使用系统 SF Symbols 与 `Localizable.xcstrings`） |
| **早期概念参考（Concept Reference Only）** | 综合视觉探索图，仅供气质、布局灵感参考，**禁止直接切图入库或将其局部参数当作最终规格** |
| **规划待制作（Planned Next Phase）** | 首轮文档定稿完成后，下一阶段按 V2.0 规范制作的模块化高保真标注原型 |

---

## 2. 已交付独立视觉资产总表（`design/` 现有真实库存）

以下三批资产均已完成静态尺寸、透明通道、衔接连续性与 SHA-256 校验（详见 `design/README.md`、`README-BATCH01.md`、`README-BATCH02.md`）：

| 资产组 ID | 批次 | 仓库路径 | 资产内容与规格摘要 | 当前状态 | 计划接入里程碑 |
|---|---|---|---|---|---|
| **AST-BRAND-01** | 品牌 V2 | `design/assets/branding/` | 透明青玉主标志、黑/白/青墨单色标志（SVG+PNG）、转曲中英字标（Noto Serif CJK SC + EB Garamond）、朱砂印、横式/分行/居中/Hero 组合及水墨横幅（清单：`manifest.csv`） | 已交付设计库 | M5（关于页与品牌展示） |
| **AST-ICON-01** | 品牌 V2 | `design/assets/branding/app-icon/` | 主版、浅色、深色、黑色四套 `1024×1024` PNG 母图，以及含完整 10 槽位的 macOS `AppIcon.appiconset` | 已交付设计库 | M2 / M5（应用主图标） |
| **AST-MENU-01** | 品牌 V2 | `design/assets/icons/menu-bar/` | 原生菜单栏黑色单色模板 `icon-weavepivot-menu-bar-template`（`20×18 pt` SVG + `1x/2x/3x` PNG），另附默认/激活/更新/暂停彩色参考图 | 已交付设计库 | M2（替换 M0 临时符号） |
| **AST-ICON-02** | Batch 01 | `design/assets/icons/feature/` | 8 枚 `24×24` 织枢专属模板矢量图标及可直接导入 Xcode 的 `WeavePivotFeatureIcons.xcassets`（`wp-icon-island-hub`、`wp-icon-weave-desk`、`wp-icon-weave-flow` 等） | 已交付设计库 | M2–M4（V0.1 接入前 5 枚，V0.2 接入织流 3 枚） |
| **AST-SYM-01** | Batch 01 | `design/sources/batch01/` | 30 个系统原生 SF Symbols 语义映射表（`icon-reference.md`）与版本安全回退封装示例 `WeaveIcons.swift` | 已交付设计库 | M2（纳入 `DesignSystem`） |
| **AST-PAT-01** | Batch 01 | `design/assets/patterns/eastern/` | 8 款东方几何与自然纹样（平织、斜织、如意云、卷云边、平水纹、回水环、玉线角、织结分隔），浅/深色独立 SVG + `@2x` PNG 共 32 个文件（清单：`manifest-batch01.csv`） | 已交付设计库 | M4（按需精选用于空状态与分隔） |
| **AST-TEX-01** | Batch 02 | `design/assets/textures/seamless/` | 3 款可复现无缝透明材质（玉石细纹 `jade-vein`、宣纸纤维 `paper-fibre`、微噪声 `micro-grain`），浅/深色 `512×512` PNG/WebP（清单：`manifest-batch02.csv`） | 已交付设计库 | M4（空状态/欢迎面板按需选用） |
| **AST-BG-01** | Batch 02 | `design/assets/backgrounds/interface/` | 3 主题界面留白背景（山水留白 `ink-wash`、竹影 `bamboo`、青瓷釉面 `celadon`），浅/深色 × `wide`/`window`/`card` 三种裁切构图 PNG/WebP | 已交付设计库 | M4 / M5（仅用于空状态或引导页） |
| **AST-MOTION-01** | 代码原生 | `WeavePivot/DesignSystem/` | 织岛六态弹簧形变、Liquid Glass `glassEffectID` 过渡与 Reduce Motion 降级（纯代码驱动，不采用预渲染视频帧） | 架构已定稿（M1a 已验证原型） | M2（正式实现） |
| **AST-CTRL-01** | 代码原生 | `WeavePivot/DesignSystem/` | `JadeButton`、`FilterChipBar`、`AssetTile`、`BatchActionBar` 等 12 大原生 SwiftUI + Liquid Glass 组件 | 规格已定稿 | M2–M4（正式实现） |

---

## 3. 已归档早期综合概念参考图盘点与偏差警示（`design/sources/legacy-concepts/`）

项目立项初期的 3 张综合概念图已统一归档至 `design/sources/legacy-concepts/` 目录（不再散落于 `design/` 根目录）。研发与设计查阅历史脉络时**必须注意以下已知偏差，实际实现一律以第 4 节已交付的 V2.0 模块化原型为准**：

| 归档文件路径 | 画面内容概览 | 可汲取的设计精华（已继承） | 已被 V2.0 正式定稿与新原型修正的冲突点（严禁照搬） |
|---|---|---|---|
| `design/sources/legacy-concepts/原型早期.png` | 桌面全局合成图：展示顶部织岛、左下织台主窗口、右下织流窗口及底部系统 Dock 示意 | 主窗口「织台」卡片分类直观清晰；底部选中态浮动操作条布局合理；整体温润青玉氛围出色 | 1. 顶部在黑色刘海下方又画了一条分离的大黑胶囊（违反 ADR-004 静默融合原则）；<br/>2. 截图快捷键标为 `⇧⌘5`（与系统截图冲突，已修正为 `⇧⌘6`）；<br/>3. V0.1 不开放右侧「织流」窗口。 |
| `design/sources/legacy-concepts/原型 1.png` | 综合规范展板 V1.0（含织岛五步状态、织台、织流、剪贴板、内置截图编辑及底部设计令牌） | 织台左侧统一导航栏与顶部胶囊筛选层级清晰；剪贴板类型标签与相对时间排版紧凑优雅；字体阶梯 `28/20/16/14/12` 比例协调 | 1. 品牌第三色使用了刺眼荧光绿 `#27E684`（已替换为深墨玉 `#2F7E6A`）；<br/>2. 织岛完整展开标为 `720×92 px` 且包含「解压缩/转换/织流」（尺寸过宽且混入 V0.2 模块，已修正为 `~520pt` 宽及 V0.1 纯净动作集）；<br/>3. 轻量展开动效标 `200ms`（已统一为 `220ms`）；<br/>4. 将「任务进行中」画成互斥步骤（已修正为正交后台状态）。 |
| `design/sources/legacy-concepts/原型 2.png` | 设计系统与开发实现指引展板 V1.0（侧重织岛时序、令牌、组件与右侧技术栈说明） | 按钮、开关、搜索框三态（默认/聚焦/错误）、状态标签与窗口推荐尺寸（`1280×800`，最小 `1024×640`，侧栏 `240`）具备良好参考价值 | 1. 右上动效表唤醒写 `120ms`、左下写 `150ms` 自相矛盾（已统一为 `150ms`）；<br/>2. 织岛展开高度误标为 `48px`（多行内容实际需 `220–290pt`）；<br/>3. 字阶出现 `22/30`、`18/26` 分歧（已统一回六级标准字阶）；<br/>4. 右侧架构推荐 `Combine`（已升级为 Swift 6 `async/await + Actor + @Observable`）及 `macOS 26+ Liquid Glass`。 |

---

## 4. 已交付 V2.0 模块化高保真界面原型清单（`design/prototypes/`）

全套 **6 大模块、14 张 `@2x` Retina 高清原型图**、配套工程批注单（各子目录 `SPEC.md`）、SHA-256 清单（`design/prototypes/manifest-prototypes.csv`）及交互式总控台（`design/prototypes/index.html`）已全部生成落位，可直接支撑 M2–M7 原生编码对照：

| 原型编号 | 已落位文件（位于 `design/prototypes/`） | 覆盖界面状态与外观 | 关联需求 ID | 当前状态 | 服务里程碑 |
|---|---|---|---|---|---|
| **PROTO-ISL-01** | `island/prototype-island-states-light-v2@2x.png`<br/>`island/prototype-island-states-dark-v2@2x.png`<br/>`island/SPEC.md` | 有刘海屏六态（`dormant` 纯黑贴合、`awake` 微光、`compact` 460×70 曜黑青玉、`result`、`expanded` 520pt 拖放与速览、`error`）浅/深色对照 | `ISL-01`、`ISL-02`、`ISL-03` | **已交付原型库** | M2 准入就绪 |
| **PROTO-ISL-02** | `island/prototype-island-fallbacks-v2@2x.png`<br/>`island/SPEC.md` | 无刘海外接显示器顶部液态玻璃胶囊降级态、菜单栏拥挤避让态、开启「降低透明度」不透明降级态 | `ISL-01`、`A11Y-01` | **已交付原型库** | M2 准入就绪 |
| **PROTO-CLIP-01** | `clipboard/prototype-clipboard-quickpanel-and-hub-light-v2@2x.png`<br/>`clipboard/prototype-clipboard-privacy-and-dark-v2@2x.png`<br/>`clipboard/SPEC.md` | `⇧⌘V` 轻量快取窗 + 主窗口详情检视（含多表示回退 TIFF）、已暂停琥珀横幅、敏感跳过、搜索无结果、原子清空确认弹窗 | `CLIP-01`、`CLIP-02`、`CLIP-03` | **已交付原型库** | M3 准入就绪 |
| **PROTO-CAP-01** | `capture/prototype-capture-region-and-preview-v2@2x.png`<br/>`capture/SPEC.md` | `⇧⌘6` 精确区域框选器、放大镜准星、键盘微调胶囊、截图后悬浮液态玻璃预览条（复制/另存为/收入织台） | `CAP-01` | **已交付原型库** | M4 准入就绪 |
| **PROTO-CAP-02** | `capture/prototype-capture-permission-and-ocr-v2@2x.png`<br/>`capture/SPEC.md` | 屏幕录制未授权/撤回引导卡（`CAP-01` Must）+ 本地离线 Vision OCR 浮层与轻量标注工具栏（`CAP-02` Could/V0.2） | `CAP-01`、`CAP-02` | **已交付原型库** | M4 / M6 |
| **PROTO-DESK-01** | `desk/prototype-desk-grid-multiselect-light-v2@2x.png`<br/>`desk/prototype-desk-grid-dark-v2@2x.png`<br/>`desk/prototype-desk-list-empty-drop-light-v2@2x.png`<br/>`desk/SPEC.md` | V0.1 统一悬浮液态玻璃侧栏主窗口（`1280×760`）+ 网格多选与底部批量浮岛（浅/深色）+ 列表视图、竹影留白空状态、拖放高亮、外部源文件缺失恢复态 | `CORE-01`、`DESK-01`、`DESK-02` | **已交付原型库** | M4 准入就绪 |
| **PROTO-SET-01** | `settings/prototype-settings-privacy-and-shortcuts-light-v2@2x.png`<br/>`settings/prototype-settings-general-and-about-dark-v2@2x.png`<br/>`settings/SPEC.md` | 隐私存储策略（30天/500条/仅内存模式/排除应用）、全局热键与 `⇧⌘5` 系统冲突提示、双语切换、权限诊断与品牌 V2 关于页 | `CORE-01/02`、`CLIP-02`、`DATA-01` | **已交付原型库** | M2–M5 就绪 |
| **PROTO-FLOW-01 / ARCH-01** | `flow/prototype-flow-presets-and-toolbox-light-v2@2x.png`<br/>`flow/SPEC.md` | V0.2 织流预设中心（截图提取文字清洗、批量转图、素材归档）+ 工具箱（安全 ZIP 结构预览解压与 ImageIO 格式转换） | `FLOW-01`、`ARCH-01` | **已交付原型库（V0.2）** | M6 准入就绪 |
| **PROTO-FLOW-02** | `flow/prototype-flow-configurable-editor-dark-v2@2x.png`<br/>`flow/SPEC.md` | V0.3 可配置串行工作流编排器、单步参数检查器与运行历史回溯（深色外观） | `FLOW-02` | **已交付原型库（V0.3）** | M7 准入就绪 |
