# 织枢 WeavePivot — 品牌与界面视觉资产规范 V2.0 正式定稿

> **文档版本**：V2.0 正式定稿 · **最后更新**：2026-11-18 · **适用范围**：`design/` 源资产库与 `WeavePivot/Resources/` 运行时资源
> **关联文档**：视觉令牌见 [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md)，全量资产台账见 [ASSET_INVENTORY.md](ASSET_INVENTORY.md)。

---

## 1. 核心资产生产哲学

1. **原生控件为骨，独立源资产为韵**：所有按钮、列表、搜索框、液态玻璃容器与动效过渡均由原生 SwiftUI / AppKit 实时渲染；**严禁将包含文字或按钮的整张概念截图直接裁切当作界面背景或控件贴图**。
2. **源资产与运行时资源严格物理分离**：
   - `design/` 目录存放高分辨率母图、可编辑矢量 SVG、生成脚本、SHA-256 清单与界面原型参考图；
   - `WeavePivot/Resources/Assets.xcassets` 仅收录经过真机深浅色对比度审查、体积优化后的当前版本必需运行时资产，杜绝把未使用的营销横幅打入安装包膨胀体积。
3. **零字体二进制分发**：品牌字标一律采用 SIL OFL 1.1 开源字体转曲输出为纯闭合矢量路径 SVG/PNG，安装包内严禁附带任何 `.ttf`/`.otf`/`.ttc` 文件。

---

## 2. 标准目录布局与命名契约

### 2.1 权威目录结构
```text
design/
├── README.md                          # 品牌素材 V2 交接说明
├── README-BATCH01.md                  # 第一批增量资产（专属图标 + 东方纹样）说明
├── README-BATCH02.md                  # 第二批增量资产（无缝材质 + 界面背景）说明
├── prototypes/                        # 模块级高保真 @2x 界面原型、交互工作台 index.html 与 SPEC.md
│   ├── island/
│   ├── desk/
│   ├── clipboard/
│   ├── capture/
│   ├── flow/
│   ├── settings/
│   └── manifest-prototypes.csv
├── assets/                            # 已导出的规范化独立视觉资产与校验清单
│   ├── branding/                      # 品牌标志、转曲字标、朱砂印、横幅及 app-icon/
│   ├── icons/{menu-bar,feature,ui-reference}/
│   ├── patterns/{eastern,...}/
│   ├── textures/seamless/
│   ├── backgrounds/interface/
│   ├── animations/
│   └── manifest*.csv                  # 资产索引与 SHA-256 完整性台账
└── sources/                           # 可编辑矢量源、母图、原型生成管线与早期概念归档
    ├── prototypes/                    # V2.0 原型可复现源码（CSS 令牌 + Python/Swift WebKit @2x 导出器）
    └── legacy-concepts/               # 归档的早期综合概念图（原型早期.png / 原型 1.png / 原型 2.png）
WeavePivot/Resources/
├── Assets.xcassets/                   # 仅存放已批准接入运行时的图标与精选纹理（M2+ 接入）
└── Localizable.xcstrings              # 中英双语本地化字符串目录
```

### 2.2 命名铁律
- 新建设计资产与导出文件统一采用 **全小写英文连字符（kebab-case ASCII）**，结构为：`<类别>-<主题或模块>-<变体>-<外观>@<倍率>.<扩展名>`。
- 示例：
  - 品牌标志：`brand-weavepivot-mark-primary.svg`、`icon-weavepivot-menu-bar-template@2x.png`
  - 专属图标：`wp-icon-weave-desk`（Xcode ImageSet 标识）
  - 东方纹样与材质：`pattern-plain-weave-light.svg`、`texture-jade-vein-dark@2x.png`
  - 独立原型图：`prototype-island-expanded-light-v1.png`
- 严禁出现 `final2.png`、`未命名副本.png` 等不可追溯文件名。

---

## 3. 各类型视觉资产技术标准

### 3.1 品牌标志、应用图标与菜单栏图标
- **品牌主标与组合（Lockups）**：保持青玉双环交织主标轮廓及三个负形开孔一致；横式按中英字形可见下沿光学对齐，朱砂印作为独立视觉附件不挤占字标中轴。
- **应用图标（`AppIcon.appiconset`）**：基于 `1024 × 1024 px` 矢量/高分母图生成标准 macOS 10 槽位（`16pt` 至 `512pt` 的 `1x`/`2x`）；深色与黑色图标母图独立保留备选。
- **原生菜单栏图标（`icon-weavepivot-menu-bar-template`）**：严格采用 `20 × 18 pt` 纯黑单色连续轮廓矢量/PNG（`1x`/`2x`/`3x`），在 AppKit 中配置 `isTemplate = true`，由 macOS 自动适配浅色、深色及透明菜单栏；彩色状态图仅作设计参考或面板内指示，不得直接顶替系统模板图标。

### 3.2 功能图标体系（SF Symbols + 8 枚织枢专属模板）
- 常规控件（复制、搜索、删除、设置等 30 项）100% 调用系统 SF Symbols 并配置兼容回退符号（见 `design/sources/batch01/icon-reference.md`）。
- 织枢独有概念（织岛、织台、织流、收入织台、截图入台等 8 枚图标）采用 `24 × 24 pt` 画布、`1.65` 统一线宽的模板 SVG（`WeavePivotFeatureIcons.xcassets`），前景色随语义文本色动态着色。

### 3.3 东方纹样、无缝材质与留白背景叠加准则
1. **无缝材质（`assets/textures/seamless/`）**：`512 × 512 px` 透明 RGBA PNG 按 `@2x` 加载，以 **`256 × 256 pt` 逻辑尺寸双向平铺**，严禁拉伸至整窗；推荐图层叠加不透明度起点：
   - 玉石细纹（`jade-vein`）：浅色 `72%` / 深色 `63%`（仅空状态卡片或宽幅欢迎头）；
   - 宣纸纤维（`paper-fibre`）：浅色 `67%` / 深色 `56%`（空白阅读区）；
   - 微噪声（`micro-grain`）：浅色 `68%` / 深色 `62%`（消除大渐变色带，单面板最多一层）。
2. **东方纹样（`assets/patterns/eastern/`）**：严格区分 `tile-xy`（平织、斜织、平水纹）、`tile-x`（卷云边）与 `standalone`（如意云、回水环、玉线角、织结分隔），浅深色独立切换，禁止将浅色纹样直接色彩反相充当深色版。
3. **界面留白背景（`assets/backgrounds/interface/`）**：山水留白、竹影、青瓷釉面各备 `wide (1920×1080)`、`window (1440×900)`、`card (800×600)` 三种安全裁切构图，左侧 `x=8%–56%, y=16%–52%` 为预设文字安全区，仅用于欢迎页或空状态，严禁铺在常态高密度卡片网格下方。

---

## 4. 模块化界面原型图规范（指导下一轮原型完善）

早期综合展板（`原型早期.png`、`原型 1.png`、`原型 2.png`）已完成首轮美学探索使命。下一轮在 `design/prototypes/` 制作正式模块级原型时，每套原型须满足：
1. **一图一模块一明确状态**：按模块分目录存放，明确标注逻辑视口尺寸（Points）、缩放倍率（`@2x`）、浅色/深色外观及关联需求 ID（如 `ISL-01`、`DESK-01`）。
2. **符合 V2.0 定稿规范**：体现 macOS 26+ Liquid Glass 悬浮导航栏与清晰内容实底分层、淘汰 `#27E684` 荧光绿、校正默认快捷键（截图 `⇧⌘6`、搜索 `⌘F`）、严格遵循 V0.1 侧栏显隐边界（不混入未开放的 V0.2 按钮）。
3. **交互与无障碍批注层分离**：视觉底图不含干扰标尺，配套测量批注标明间距令牌、Tab 键盘焦点顺序、`Esc` 退出行为与空/错状态分支。

---

## 5. 资产准入与发布质量门禁

任何视觉资产从 `design/assets/` 合入 `WeavePivot/Resources/Assets.xcassets` 前，必须通过以下五项检查：
- [ ] **来源与许可清晰**：在 `manifest*.csv` 中登记源文件、生成或绘制方式、许可证及 SHA-256 摘要，无第三方版权隐患与隐式个人元数据；
- [ ] **矢量与通道纯净**：SVG 路径闭合无多余位图嵌套，PNG 透明边缘无白边/黑边杂色，色彩配置文件规范（sRGB / Display P3）；
- [ ] **深浅双外观与辅助功能合规**：浅色、深色、降低透明度与增加对比度下均不破坏文字 WCAG AA 对比度；
- [ ] **零固化文本**：运行时图像资产内不包含任何需要本地化的中英文字串；
- [ ] **体积克制**：桌面客户端运行时优先选用矢量 SVG/PDF 与优化 PNG，避免无谓打包超大未压缩母图。
