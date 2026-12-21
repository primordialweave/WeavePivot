# AGENTS.md — 织枢（WeavePivot）AI 协作研发强制契约

> 适用于仓库根目录及所有子目录（除非子目录存在更具体的 `AGENTS.md` 覆盖声明）。

---

## 1. 核心使命（Mission）
构建 **织枢 WeavePivot** —— Primordial Weave（原初织界）出品的 **macOS 26+** 原生、隐私优先、融合「温润青玉 × 液态玻璃（Liquid Celadon Glass）」美学的桌面效率与素材流转中枢。
核心交互模型：**织岛 Island（感知入口） → 织台 Desk（统一素材承载） → 织流 Flow（串行处理流转）**。

---

## 2. 开工前必读文档顺序（Required Reading Order）
1. `docs/decisions/DECISIONS.md`（最高决策基准 ADR-001～038）
2. `docs/product/PRODUCT_VISION.md`
3. `docs/product/FEATURE_MATRIX.md`
4. `docs/product/PRD.md`
5. `docs/design/DESIGN_SYSTEM.md`、`docs/design/JADE_UI_STANDARD.md`、`docs/design/HOROLOGY_INSTRUMENT_STANDARD.md` 与 `docs/design/MOTION_STANDARD.md`（青玉组件、器物统一底座、五层表面层级、控件限宽与动效/渲染性能强制标准）
6. `docs/design/INTERACTION_SPEC.md`
7. `docs/design/WEAVE_ISLAND_SPEC.md`
8. `docs/engineering/ARCHITECTURE.md`、`docs/engineering/SWIFT_BACKEND_STANDARD.md`、`docs/engineering/TESTING_AND_L10N_STANDARD.md`、`CHANGELOG.md` 与 `HANDOFF.MD`

脚手架与目录调整前必读 `docs/engineering/REPOSITORY_STRUCTURE.md`；UI 与资产接入前必读 `docs/design/ASSET_GUIDELINES.md` 与 `docs/design/ASSET_INVENTORY.md`；里程碑推进必读 `docs/engineering/EXECUTION_CHECKLIST.md` 与 `docs/engineering/TEST_PLAN.md`。严禁虚构不存在的文档内容。

---

## 3. 不可逾越的研发红线（Non-Negotiable Rules）
- **100% 原生实现**：仅采用 Swift 6 + SwiftUI + AppKit（目标基线 `macOS 26.0+`），严禁使用 Electron / Tauri / WebView 替代核心界面。
- **仅限公开 API**：严禁调用 macOS 私有 API，严禁声称可控制或改变物理硬件刘海，严禁注入、拦截或替换系统 Dock 与系统菜单栏。
- **隐私与数据安全至上**：默认 100% 本地离线运行；未经用户显式主动触发，严禁上传任何截图、剪贴板内容、OCR 文字、文件名或本地路径；日志与测试夹具严禁包含真实个人隐私数据。
- **原文件非破坏性保护**：严格区分织枢自有受管缓存与外部用户文件引用；任何删除、移除或一键清空操作**绝不删除或损坏用户的外部原始文件**。
- **绝对工程诚实**：严禁内置密钥、严禁伪造测试结果、严禁用 AI 生成概念图冒充真实运行截图、严禁在无 macOS/Xcode 实机验证时宣称原生编译或硬件验证已通过。
- **最小依赖与零静默后台**：未经书面论证与隐私评估并写入 `DECISIONS.md`，严禁引入第三方依赖、外部联网服务、常驻后台守护进程、开机自启项或遥测 SDK。
- **模块化与多语言无障碍**：优先编写零 UI 依赖的纯状态机与协议化服务，杜绝臃肿单体视图；所有界面文案通过 `WeavePivot/Resources/*.xcstrings`（分域 String Catalog）支持简中与英文；生产界面图标统一采用原生液态青玉动态图标体系（`JadeIconName` / `JadeIcon` / `JadeGlyph`，见 `JUI-07` 与 `JUI-15`；旧 `WeaveIcons.swift` 仅保留冻结的 AppKit `NSMenu` 图标桥接，严禁在 SwiftUI 中回潮任何已删除的旧 `Weave*` 兼容层）。

---

## 4. 视觉与交互保真纪律（UX & Liquid Glass Fidelity）
- 早期立项综合概念图（已于 2026-11-29 自工作树归档至 Git 历史）中的旧参数早已作废，严禁沿用任何已被 V2.0/V3 修正的旧参数（如严禁用 `#27E684` 荧光绿，默认区域截图热键为 `⇧⌘6` 而非系统占用的 `⇧⌘5`）。
- **Liquid Glass 分层铁律（ADR-015）**：`glassEffect` / `GlassEffectContainer` / `NSGlassEffectView` 仅用于悬浮导航栏、筛选胶囊、批量操作浮岛与瞬态展开面板；织岛贴合物理刘海的静默态必须保持 `#000000` 纯光学黑，密集素材卡片画布保持清晰实底（禁止玻璃叠玻璃）；无刘海屏幕必须提供顶部胶囊降级。
- **全栈工程标准自动化门禁（53 条机检规则：15 UI + 12 BKD + 12 MOT + 4 HOR + 2 TST + 4 L10N + 3 PRJ + 1 SEC）**：
  - **双轨唯一正统组件体系与器物门禁（`docs/design/JADE_UI_STANDARD.md` & `docs/design/HOROLOGY_INSTRUMENT_STANDARD.md`）**：全项目仅允许存在两套正统 UI 体系——**`Jade*`（主应用/Hub/设置）**与 **`Horology/` `JadeInstrument*`（织岛/独立舱/控制中心/菜单栏下拉）**；业务视图严禁回退系统原生 `Divider()` / `ProgressView()` / `DisclosureGroup` / `Picker` / `Slider` / `.alert` / `.help` / `Image(systemName:)` / 无 `.jadeSwitch`/`.jadeCheckbox` 的 `Toggle`；严格遵守 `L0 物理刘海 → L1 .floatingGlass → L2 .shell(20–22, 推荐 21) → L3 .card(15–18) → L4 .inset(9–15)` 嵌套规则；宽容器内 `JadeDropdown` 与 `JadeSegmentedControl` 必须显式限宽；业务分隔线一律使用默认玉雕 `.filigree` `JadeDivider()`；所有织岛小组件、独立舱、控制中心与菜单栏下拉必须复用 `WeavePivot/DesignSystem/Horology/`（`JadeInstrumentPalette`、`JadeInstrumentObsidianShell`、`JadeInstrumentCeladonShell` 等唯一真理源），由 `HOR-01..04` 强制锁死：严禁私自复制局部底壳/螺栓（`HOR-01`）、严禁在器物渐变中使用 `.clear` 终点（`HOR-02`）、严禁在控制中心/器物中使用旧 `.muttonFatWhite` 羊脂白（`HOR-03`）、严禁回潮已删除的旧 `Weave*` 兼容层类型（`HOR-04`），且控制中心全部 `1×1` 控件强制统一为 `64 × 64 pt` 纯圆形无文字器物。
  - **缺图必生铁律（`JUI-15`）**：任何新工具、操作按钮或功能入口若 `JadeIconName` 中缺少语义准确匹配的图标，**必须通过项目技能 `.agents/skills/jade-icons` 设计生成新的专属液态青玉动态图标并跑过 `python3 scripts/wp.py icons`（即 `verify_jade_icons.py`）与 `sync_jade_catalog.py --check` 图鉴与居中验收**；严禁随手借用语义无关的已有图标凑数，也严禁在同一工具栏/功能枚举中重复复用同一图标。
  - **内核/动效/测试/双语/工程同步（`SWIFT_BACKEND_STANDARD.md` / `MOTION_STANDARD.md` / `TESTING_AND_L10N_STANDARD.md` / `docs/architecture/05-module-boundaries.md`）**：`WeavePluginKit` 与非 `StageHosts` 内核零 UI 导入、`Package.swift` 16 模块单向 DAG（6 核心层 + 10 物理隔离内置插件，另含 3 个 ObjC Helper Target）与 Xcode 16+ 同步目录/本地 SwiftPM 链接及 `WeavePivot/Helpers/*/*.m` 归属同步（`PRJ-01`、`WeaveJSCWorker` 0 SwiftPM 依赖）、`App/` 8 文件组合根外严禁直连 `Plugins/*`（`BKD-08`）、严禁新增跨插件耦合（`BKD-03`，编译期 + 静态双门禁）、零未审批联网/私有 API/未脱敏 `print()`、非 `View` 禁声明 `@FocusState`（`BKD-09`）、禁裸 `NSApp.`（`BKD-10`）、禁对 `String` 调 `.contains("\r")`/`.contains("\n")`（`BKD-11`）、持全局/本地事件监听/`DispatchSource`/FD 必须主类声明 `deinit`/`isolated deinit`（`BKD-12`）、SQLite `v8` 异步冷启动与 `WeaveBoundaryDiagnostics` 诊断收口、严禁 `Canvas(rendersAsynchronously: true)` / `TimelineView` / 空闲 `Timer` / 业务层 `.repeatForever`、测试禁触碰 `NSPasteboard.general`（`TST-01`）与裸 `NSWindow`/`NSPanel` `.close()`（`TST-02`）、`WeavePivot/Resources/*.xcstrings` 中英双语 100% 齐备且零悬空 key 与术语漂移（`L10N-01..04`）、源码与 `XCTestCase` 按业务域命名且 `.gitignore` 禁忽略受控治理文件（`PRJ-03`）、严禁打包第三方字体或泄漏本机路径/密钥（`PRJ-02` / `SEC-01`）。
  - **强制验收命令**：任何代码改动交付前必须同步维护根目录中英双语 `CHANGELOG.md`（遵循 [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/)），并通过 `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py`（53 条全检，0 违规）、`python3 scripts/wp.py changelog`、`swift build && swift test`（单向 DAG 0 警告 + 无头 `WeaveCoreTests`）与 `xcodebuild test` 内置合规单测。
- 一切动效必须可打断，并完整适配系统「减少动态效果（Reduce Motion）」与「降低透明度（Reduce Transparency）」。

---

## 5. 版本优先级与范围边界（Priority & Scope）
- **V0.1（MVP）**：应用壳层与统一侧栏（仅开放已就绪模块）、织岛全状态交互、剪贴板历史（30天/500条持久化 + 仅内存模式 + 多表示容错回退）、区域截图、织台暂存与跨应用拖放；内部 `TaskEngine` 不等于面向用户的织流预设；Could 增强项绝不阻塞 V0.1 发布。
- **V0.2**：面向用户的织流预设、安全 ZIP 解压预览与图片转换、经独立 PoC 验证可行的窗口预览辅助。
- **V0.3**：可配置串行工作流编排器。
- **V1.0**：全面稳定性、无障碍认证、性能优化与公证分发成熟化。

---

## 6. 标准执行规程与强制交付报告（Work Protocol & Task Report）
每次开发任务必须执行：（1）重申目标、需求 ID 与受影响文件，完整保护用户已有改动；（2）识别公开 API 与权限风险；（3）实现最小可验证垂直切片；（4）补充单元测试/集成测试；（5）**同步更新根目录 `CHANGELOG.md`**（严格遵循 [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/) 规范与中英双语条目：日常任何功能、交互、性能、安全、修复或工程变动必须写入 `## [Unreleased]` 下的 `Added` / `Changed` / `Deprecated` / `Removed` / `Fixed` / `Security`；每次准备发版时必须将 `## [Unreleased]` 归档至 `## [X.Y.Z] - YYYY-MM-DD`、更新底部对比链接并通过 `python3 scripts/wp.py changelog --require-version vX.Y.Z`，供 GitHub Release 与应用内更新直接提取详实更新说明）；（6）在环境支持时运行真实构建与测试；（7）提交结构化报告。

**强制交付报告内容**：关联需求 ID（及 `TC-*` 用例 ID）、变更文件清单、调用的公开 API、系统权限影响、实际执行的构建/测试命令与输出、实测硬件与 macOS 版本、无障碍与降低透明度检查、数据处理安全性、已知局限与一键回滚方法。未执行的测试必须如实标记为 **未执行（Not Run）**。

---

## 7. 权威层级与冲突叫停机制（Source of Truth & Stop-and-Ask）
权威顺序：**平台安全与隐私及公开 API 物理边界 > `DECISIONS.md` 已批准 ADR > `FEATURE_MATRIX.md`（版本/等级）与 `PRD.md`（行为验收） > `INTERACTION_SPEC.md` 与 `WEAVE_ISLAND_SPEC.md` > `DESIGN_SYSTEM.md` > `ARCHITECTURE.md` > `TEST_PLAN.md`**。
当遇到 API 能力不确定、权限无法合理向用户解释、同级规格冲突或涉及架构/隐私/数据保留变更时，**立即暂停受影响切片**，引用具体章节向项目维护者请求裁决，严禁私自猜测。PoC 实验代码在未通过评审重构前保留在 `poc/` 目录内。
