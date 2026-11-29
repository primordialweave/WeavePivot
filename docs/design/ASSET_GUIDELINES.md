# 织枢 WeavePivot — 品牌与界面视觉资产规范 V3.0 正式定稿

> **文档版本**：V3.0 正式定稿（Brand V3 与统一资产结构） · **最后更新**：2026-11-29 · **适用范围**：`design/` 源资产库与 `WeavePivot/Resources/` 运行时资源  
> **关联文档**：视觉令牌见 [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md)，全量资产台账见 [ASSET_INVENTORY.md](ASSET_INVENTORY.md)，资产库总览见 [design/README.md](../../design/README.md)。

---

## 1. 核心资产生产哲学

1. **原生控件为骨，独立源资产为韵**：所有按钮、列表、搜索框、液态玻璃容器与动效过渡均由原生 SwiftUI / AppKit 实时渲染；**严禁将包含文字或按钮的整张概念截图直接裁切当作界面背景或控件贴图**。
2. **源资产与运行时资源严格物理分离**：
   - `design/` 目录存放规范化的高分辨率母图、可编辑矢量 SVG、语义映射、离线复现脚本、统一 SHA-256 清单与模块级高保真原型；
   - `WeavePivot/Resources/Assets.xcassets` 仅收录经过浅/深色对比度审查、零边缘杂点校验及体积优化后的运行时必需资产，杜绝把未使用素材打入安装包膨胀体积。
3. **零字体二进制分发**：品牌字标一律采用 SIL OFL 1.1 开源字体转曲输出为纯闭合矢量路径 SVG/PNG，安装包内严禁附带任何 `.ttf`/`.otf`/`.ttc` 文件。

---

## 2. 标准目录布局与命名契约

### 2.1 权威目录结构
```text
design/
├── README.md                          # 统一资产目录总说明（Brand V3）
├── assets/                            # 已导出的规范化独立视觉资产与唯一校验清单
│   ├── manifest.csv                   # 唯一资产索引与 SHA-256 完整性台账
│   ├── branding/                      # Brand V3 主标、单色标、转曲字标、朱砂印及 app-icon/
│   ├── icons/{menu-bar,feature}/      # 20×18 pt 菜单栏模板 + 8 枚专属功能图标
│   ├── patterns/eastern/              # 8 款东方几何与自然纹样（浅/深 SVG + @2x PNG）
│   ├── textures/seamless/             # 3 款无缝透明材质（512×512 PNG）
│   └── backgrounds/interface/         # 3 主题 × 浅/深 × wide/window/card 留白背景 PNG
├── prototypes/                        # 模块级高保真 @2x 界面原型、交互工作台 index.html 与组件提案板
│   ├── README.md
│   ├── index.html
│   ├── manifest-prototypes.csv
│   ├── {island,desk,clipboard,capture,settings,flow}/
│   └── components/                    # 青玉组件扩展提案静态设计板
└── sources/                           # 按类型归档的可编辑矢量源、语义映射与离线生成管线
    ├── branding/                      # 中英转曲字标 SVG、朱砂印源图与 Brand V3 溯源文档
    ├── icons/                         # 30 项系统 SF Symbols 语义映射（icon-mapping.json / icon-reference.md）
    ├── patterns/                      # 东方纹样铺排与叠加参数映射（pattern-mapping.json）
    ├── textures/                      # 无缝材质离线复现脚本（generate-textures.py）与背景裁切元数据
    └── prototypes/                    # 原型生成源码（CSS 令牌 + Python/Swift WebKit @2x 导出器）
WeavePivot/Resources/
├── Assets.xcassets/                   # 运行时必需资产（AppIcon、菜单栏模板、主标、字标、朱砂印、专属图标、空态背景与纹样）
└── Localizable.xcstrings              # 中英双语本地化字符串目录
```

### 2.2 命名铁律
- 所有设计资产、原型与源文件统一采用 **全小写英文连字符（kebab-case ASCII）**，结构为：`<类别>-<主题或模块>-<变体>-<外观>@<倍率>.<扩展名>`。
- 示例：
  - 品牌标志：`brand-weavepivot-mark-primary.png`、`icon-weavepivot-menu-bar-template.svg`
  - 专属图标：`wp-icon-weave-desk`（Xcode ImageSet 标识）
  - 东方纹样与材质：`pattern-plain-weave-light.svg`、`texture-jade-vein-dark@2x.png`
  - 独立原型图：`prototype-island-states-light-v2@2x.png`
- 严禁出现中文文件名、空格、`final2.png`、`未命名副本.png` 等不可追溯命名。

---

## 3. 各类型视觉资产技术标准

### 3.1 品牌标志、应用图标与菜单栏图标（Brand V3）
- **品牌主标（四方青玉云结 × 暖赤金枢）**：宋瓷温润冰青玉四方如意云纹交织结，居中嵌拉丝暖香槟金（`#DFBE7A`）旋转菱枢，保留 9 处纯净负形孔洞；透明独立主标（`brand-weavepivot-mark-primary.png`）须在浅米色背景 400% 微距下确认零边缘灰晕与黑杂点，在侧栏（`54×54`）与关于页（`56×56`）等正方形槽位展示。
- **应用图标（`AppIcon.appiconset`）**：默认主图标为 **浅瓷青玉（Light Porcelain，`brand-weavepivot-app-icon-light.png`）**，基于 `1024 × 1024 px` 母图生成 macOS 完整 10 槽位（`16pt` 至 `512pt` 的 `1x`/`2x`）；同目录独立保留 **曜黑青玉（`brand-weavepivot-app-icon-dark.png`）** 作为深色备选。
- **原生菜单栏图标（`icon-weavepivot-menu-bar-template.svg`）**：严格采用 **`20 × 18 pt`** 纯黑单色 C4 闭合路径矢量（`fill-rule="evenodd"`，零 `<mask>` 遮罩、零位图），配套 `1x`/`2x`/`3x` PNG 供参考；在 AppKit 中配置 `isTemplate = true` 与 `NSSize(width: 20, height: 18)`，由 macOS 自动适配浅色、深色及透明菜单栏。

### 3.2 功能图标体系（SF Symbols + 8 枚专属模板 + 122 枚动态玉器图标）
- 常规控件（复制、搜索、删除、设置等 30 项）调用系统 SF Symbols 并配置兼容回退符号（映射见 [design/sources/icons/icon-reference.md](../../design/sources/icons/icon-reference.md)，生产代码在 `WeavePivot/DesignSystem/Icons/WeaveIcons.swift`）。
- 织枢独有模块（织岛、织台、织流等 8 枚）采用 `24 × 24 pt` 画布、`1.65` 统一线宽的模板 SVG（`WeavePivotFeatureIcons.xcassets`），已全量安装至 `Assets.xcassets`。
- 玉器动效与高辨识界面图标采用 `WeavePivot/DesignSystem/Jade/JadeIconSystem.swift` 内置的 **122 枚代码驱动动态玉器图标**（含 Brand V3 `.brand`）。

### 3.3 东方纹样、无缝材质与留白背景叠加准则
1. **无缝材质（`assets/textures/seamless/`）**：`512 × 512 px` 透明 RGBA PNG 按 `@2x` 加载，以 **`256 × 256 pt` 逻辑尺寸双向平铺**，严禁拉伸至整窗；推荐图层叠加不透明度起点：
   - 玉石细纹（`jade-vein`）：浅色 `72%` / 深色 `63%`（仅空状态卡片或宽幅欢迎头）；
   - 宣纸纤维（`paper-fibre`）：浅色 `67%` / 深色 `56%`（空白阅读区）；
   - 微噪声（`micro-grain`）：浅色 `68%` / 深色 `62%`（消除大渐变色带，单面板最多一层）。
2. **东方纹样（`assets/patterns/eastern/`）**：严格区分 `tile-xy`（平织、斜织、平水纹）、`tile-x`（卷云边）与 `standalone`（如意云、回水环、玉线角、织结分隔），浅深色独立切换，禁止将浅色纹样直接色彩反相充当深色版。
3. **界面留白背景（`assets/backgrounds/interface/`）**：山水留白、竹影、青瓷釉面各备 `wide (1920×1080)`、`window (1440×900)`、`card (800×600)` 三种安全裁切构图，左侧 `x=8%–56%, y=16%–52%` 为预设文字安全区，仅用于欢迎页或空状态，严禁铺在常态高密度卡片网格下方。

---

## 4. 模块化界面原型图规范

早期立项综合概念图已于 2026-11-29 从工作树归档至 Git 历史。`design/prototypes/` 下的正式模块级原型与后续增量设计板须持续满足：
1. **一图一模块一明确状态**：按模块分目录存放，明确标注逻辑视口尺寸（Points）、缩放倍率（`@2x`）、浅色/深色外观及关联需求 ID（如 `ISL-01`、`DESK-01`）。
2. **严格遵守定稿规格**：体现 macOS 26+ Liquid Glass 悬浮导航栏与清晰内容实底分层、禁用 `#27E684` 荧光绿、采用无冲突快捷键（截图 `⇧⌘6`、搜索 `⌘F`）及版本边界。
3. **交互与无障碍批注层分离**：视觉底图不含干扰标尺，配套 `SPEC.md` 标明间距令牌、Tab 键盘焦点顺序、`Esc` 退出行为与空/错状态分支。

---

## 5. 资产准入与发布质量门禁

任何视觉资产从 `design/assets/` 合入 `WeavePivot/Resources/Assets.xcassets` 前，必须通过以下五项检查：
- [ ] **来源与许可清晰**：在 `design/assets/manifest.csv` 中登记路径、规格、接入状态与 SHA-256 摘要，无第三方版权隐患与隐式个人元数据；
- [ ] **矢量与通道纯净**：SVG 路径闭合无 `<mask>` 与多余位图嵌套，PNG 透明边缘在 400% 微距浅/深色对照下零白边、灰晕或黑杂点，色彩配置文件规范（sRGB / Display P3）；
- [ ] **深浅双外观与辅助功能合规**：浅色、深色、降低透明度与增加对比度下均不破坏文字 WCAG AA 对比度；
- [ ] **零固化文本**：运行时图像资产内不包含任何需要本地化的中英文字串；
- [ ] **体积克制**：桌面客户端运行时优先选用矢量 SVG 与优化 PNG，避免无谓打包超大未压缩母图。
