# 织枢 WeavePivot — 仓库目录结构与微内核插件边界契约 V2.7 正式定稿

> **文档版本**：V2.7 正式定稿（同步 `0.2.0` Build `103`、16 模块 `Package.swift` + 4 个隔离 ObjC Helper 桥接、49 条工程门禁含 `PRJ-03` 领域命名与仓库卫生、10 分域 `.xcstrings` / `2,996` 词条、242 枚动态青玉图标、`SQLite v8` 与 `wp.py size-audit` 体积治理） · **最后更新**：2026-12-16 · **维护责任**：工程组
> **关联架构**：详见 [ARCHITECTURE.md](ARCHITECTURE.md)、[PLUGIN_ARCHITECTURE.md](PLUGIN_ARCHITECTURE.md) 与 [docs/architecture/05-module-boundaries.md](../architecture/05-module-boundaries.md)。

---

## 1. 当前仓库目录树（Microkernel + Plugins Canonical Layout）

```text
WeavePivot/ (仓库根目录)
├── README.md                             # 项目总览、实测基线与全仓文档导航地图
├── CHANGELOG.md                          # Keep a Changelog 1.1.0 中英双语变更日志与发版说明单一真源
├── AGENTS.md                             # AI 协作研发强制行为契约（49 条机检红线）
├── HANDOFF.MD                            # 跨阶段工程交接、决策演进与踩坑台账
├── Package.swift                         # 本地 SwiftPM 16 模块单向 DAG（6 核心 + 10 隔离插件 + 3 ObjC Helper）与无头 WeaveCoreTests 清单（ADR-027）
├── WeavePivot.xctestplan                 # Xcode 默认测试计划（Default）
├── WeavePivot-Coverage.xctestplan        # Xcode 代码覆盖率测试计划（--test-plan coverage）
├── WeavePivot-TSan.xctestplan            # Xcode Thread Sanitizer 并发检测计划（--test-plan tsan）
├── .github/workflows/
│   ├── ci.yml                            # GitHub Actions 持续集成门禁（49 条规范 + 16 模块 DAG + swift test + XCTest/Smoke + Release）
│   └── release.yml                       # Tag 驱动社区直发（三种架构的 DMG、通用 ZIP、SHA256SUMS、latest.json）
├── scripts/
│   ├── wp.py                             # 统一 Python 3 标准库工程 CLI（check / verify / build-local / package / version / hooks / icons / plugin / size-audit / clean）
│   ├── wp_lib/                           # 共享构建、签名、权限、LaunchServices、直发打包、版本、钩子、体积审计与缓存清理库
│   ├── check-engineering-standards.py    # 49 条全栈工程标准静态门禁（JUI / BKD / MOT / TST / L10N / PRJ / SEC + 词条、命名与 ObjC Helper 巡检）
│   ├── check-jade-ui-standard.py         # 青玉 UI 组件与五层表面专项静态扫描器（单趟正则缓存词法分析）
│   ├── verify-app.py                     # 原生应用门禁套件（ADR-007 基线、0 警告、隔离单测、Worker 沙盒签名与冒烟/负向对照）
│   └── weave-plugin.py                   # 零依赖插件脚手架、Ed25519 密钥/目录签名、SHA-256 核验与打包 CLI
├── examples/
│   └── weave-weather.weaveplugin/        # 官方示范受控联网外部插件包（ADR-026）
├── WeavePivot.xcodeproj/                 # 根原生 Xcode 16+ 工程（objectVersion = 77 同步目录；macOS 26.0+ / Swift 6；3 Targets: App / Tests / JSCWorker）
├── WeavePivot/                           # 正式生产源码根（共 395 份 Swift 源文件 = App/SwiftPM 393 + Worker 2，另含 4 份 ObjC Helper `.m`）
│   ├── App/                              # 应用组合根、插件服务代理、AppIntents、冒烟底座与 #if DEBUG 图鉴（57 files，含 Settings/）
│   │   └── Settings/                     # 独立设置壳层与模块化分区视图（通用/外观/织岛/插件/快捷键/隐私/关于，15 files）
│   ├── WeavePluginKit/                   # L0 纯插件契约层（纯 Foundation 零 UI 依赖：清单 V2、16 贡献点、模型，14 files）
│   ├── WeaveKernel/                      # 织枢微内核宿主（不含具体工具业务，91 files）
│   │   ├── StageHosts/                   # 织岛舞台、金纬器物悬带、轻浮窗、游离织囊、贴屏与归巢飞线（39 files）
│   │   ├── Registry/                     # L1 PluginRegistry、JSC/ExtensionKit 双宿主、Ed25519 目录与包校验（8 files）
│   │   ├── Network/                      # L1 PluginNetworkGateway 受控 HTTPS 代理与 DNS IP 钉扎防重绑定（1 file）
│   │   ├── Security/                     # L1 CapabilityGate、Keychain 密钥库、雾隐护盾与脱敏器（5 files）
│   │   ├── Shortcuts/                    # L1 Carbon 全局热键动态注册与系统保留键冲突检测（2 files）
│   │   ├── Storage/                      # L1 libsqlite3 FTS5 索引库（v8 schema + 离池 VACUUM 门控）与 O_NOFOLLOW Blob 池（14 files）
│   │   ├── Utilities/                    # L1 纯 Foundation 上下文识别、模板展开与离线文本变换（8 files）
│   │   └── FlowEngine/                   # L3a TaskEngine actor、WorkflowOrchestrator 单引擎与静态端口校验（14 files）
│   ├── WeaveServices/                    # L2a 平台基础设施适配器（粘贴板、截图、OCR、缩略图、SafeZip、加密备份、离线智能等，29 files）
│   ├── WeaveMediaUI/                     # L3b 共享富媒体预览与非破坏矢量标注 UI（21 files）
│   ├── WeaveJSCWorker/                   # 独立 App Sandbox 进程外 JavaScriptCore 插件执行器（2 files + entitlements）
│   ├── DesignSystem/                     # L2b 液态青玉视觉底座（Release 单一 Jade* 真源 + 242 枚动态玉器图标 + #if DEBUG 样板裁剪，72 files）
│   │   ├── Jade/                         # JadePalette 四象限令牌、五层表面、核心控件与 242 枚动态玉器图标体系
│   │   ├── Components/                   # NotchIslandShape、岛光学特效、声明式渲染器与 #if DEBUG 样板件
│   │   ├── Icons/                        # 冻结的 AppKit NSMenu SF Symbols 最小兼容桥（WeaveIcons.swift）
│   │   ├── Shaders/                      # Metal 玉振水波与流光金线着色器封装
│   │   └── Tokens/                       # 动效桥接与 #if DEBUG 遗留令牌兼容层
│   ├── Helpers/                          # 4 个隔离 Objective-C 平台桥接（PRJ-01 校验归属与 clang 严格编译）
│   │   ├── WeaveBluetoothHeadsetBridge/  # SwiftPM ObjC Target：蓝牙耳机电量桥接（供 ZhiweiPlugin）
│   │   ├── WeaveDisplayBrightnessBridge/ # SwiftPM ObjC Target：显示器亮度/原生硬件 HUD 桥接（供 ZhiweiPlugin）
│   │   ├── WeaveMenuBarAssessmentBridge/ # SwiftPM ObjC Target：菜单栏 Assessment Mode 桥接（供 MenuBarPlugin）
│   │   └── WeaveMediaRemoteBridge/       # Xcode 独立 dylib 编译阶段：按需隔离播控桥接（ADR-032，供 MediaControlPlugin）
│   ├── Plugins/                          # 一切业务功能皆为物理隔离插件（10 大内置插件，SwiftPM 编译期 + BKD-03 = 0 跨插件耦合，109 files）
│   │   ├── DeskPlugin/                   # 织台暂存席、网格/列表、分册目录与跨应用 NSItemProvider 拖放（13 files）
│   │   ├── ClipboardPlugin/              # 剪贴板中枢、收藏板、粘贴栈 2.0、自动化规则、加密备份与离线智能检索（10 files）
│   │   ├── CapturePlugin/                # 多屏区域/窗口/长图拼接/录屏采集、非破坏标注工坊与青玉贴屏（28 files）
│   │   ├── FlowPlugin/                   # 织流三栏工坊、织方模板与统一算子编排界面（6 files）
│   │   ├── ArchiveConvertPlugin/         # 工具箱：安全 ZIP、图片压转/抠图、文档转换与开发者离线微工具（12 files）
│   │   ├── QuickNotePlugin/              # 织岛离线随手便签微件与舱室（1 file）
│   │   ├── CalendarPlugin/               # 织岛本地 EventKit 日程微件与静默活翼倒计时（2 files）
│   │   ├── MediaControlPlugin/           # 织岛 CoreAudio + 按需隔离播控微件与活翼（8 files）
│   │   ├── MenuBarPlugin/                # 敛星菜单栏治理：星盘/列表、Assessment 引擎、macOS 27+ 原生逐应用开关与情景联动（13 files）
│   │   └── ZhiweiPlugin/                 # 知微系统态势：音量/亮度/背光/电池/耳机/来源校验下载追踪/磁盘/AI Coding Agent 审批协同（16 files）
│   └── Resources/
│       ├── Localizable.xcstrings         # 核心/壳层/通用与 DesignSystem 双语词条（654 keys，兜底表）
│       ├── Settings.xcstrings            # 设置页双语词条（553 keys）
│       ├── Plugins.xcstrings             # 剪贴板/截图/织台/织岛/敛星/插件通用词条（654 keys）
│       ├── Toolbox.xcstrings             # 工具箱双语词条（359 keys）
│       ├── Gallery.xcstrings             # 图鉴与样板双语词条（332 keys）
│       ├── Flow.xcstrings                # 织流工坊与算子双语词条（200 keys）
│       ├── Zhiwei.xcstrings              # 知微硬件态势与 Agent 协同双语词条（168 keys）
│       ├── Media.xcstrings               # 清音播控双语词条（35 keys）
│       ├── Calendar.xcstrings            # 月令日程双语词条（32 keys）
│       ├── InfoPlist.xcstrings           # Bundle 与 TCC 权限文案双语词条（9 keys，10 表合计 2,996 keys）
│       ├── Info.plist                    # LSUIElement、URL Scheme 与按需系统权限透明说明
│       └── Assets.xcassets/              # Brand V3 AppIcon、菜单栏模板与 HEIC（q=90）不透明背景资产（总预算 ≤ 5 MiB）
├── Tests/
│   ├── Core/                             # 16 份纯核心/设计系统/插件内核测试套件（140 项，供 swift test 无头秒跑）
│   └── Unit/                             # 74 份模块/集成/UI/并发/安全/迁移/规范测试文件（45 套件 / 837 项；与 Core 共 977 项入 WeavePivotTests，单文件 ≤ 2,000 行）
├── poc/                                  # 独立技术可行性实验区（严禁生产工程直接 import，留存历史证据）
├── design/                               # Brand V3 统一设计资产库、manifest.csv 与品牌源稿
├── docs/                                 # 权威决策（ADR-001~038）、产品、设计、工程、架构治理与测试报告库
│   ├── architecture/                     # 架构审查、模块边界、性能/安全基线、技术债与防腐治理档案（00..14 + adr/）
│   ├── decisions/                        # DECISIONS.md（最高架构与产品决策基准 ADR-001～038）
│   ├── product/                          # 愿景、PRD、功能矩阵与剪贴板/截图/织流/工具箱/敛星追踪台账
│   ├── design/                           # 液态青玉设计系统、JUI 标准、动效标准、术语规范、织岛与金纬交互规格
│   ├── engineering/                      # 系统架构、插件手册、后端/测试/多语言标准、目录契约与发布指南
│   └── testing/                          # 手工测试计划与里程碑/实机验证证据报告
└── .agents/skills/jade-icons/            # 仓库级动态青玉图标生成与像素居中验收技能
```

---

## 2. 编译期与静态门禁双重依赖铁律

1. **`WeavePluginKit`（L0）处于依赖最底层**：仅允许导入 `Foundation` 与 `UniformTypeIdentifiers`（`BKD-01` 严禁 `SwiftUI` / `AppKit` / `WebKit`），在 `Package.swift` 中 `dependencies: []`。
2. **`WeaveKernelCore`（L1）纯内核无 UI 依赖**：除 `StageHosts/` 与 `FlowEngine/` 外，内核模块仅依赖 `WeavePluginKit` 与系统 `libsqlite3` / `Security` / `Network` / `CryptoKit`（`BKD-02` 严禁导入 `SwiftUI` / `AppKit`）。
3. **各 `Plugins/*` 之间 100% 物理零耦合（`BKD-03 = 0`）**：任一内置插件严禁直接引用兄弟插件类型；一切跨插件协同（如剪贴板自动化触发织流、截图送入织台、岛上微件动作分发）必须经 `PluginContext`、`KernelEventBus` 或组合根 `ApplicationController` 协调回调完成。
4. **`WeaveKernel` 不反向依赖具体业务插件**：微内核只识别 `any WeavePlugin` 及贡献点协议；仅由顶层组合根 `App/ApplicationController` 在启动时装配并注册插件实例。
5. **`poc/*` 与开发样板严格隔离**：`poc/*` 严禁进入生产 Target；`App/Gallery*`、`App/DesignSystem*` 与零生产调用样板组件一律受 `#if DEBUG || WEAVE_DEV_UI` 保护，绝不编入 Release 产物（`ADR-027`）。

---

## 3. PoC 晋升六步法（`ARCHITECTURE.md` 引用）

`poc/*` 代码进入正式工程前必须逐项满足：
1. 具备写明设备型号、系统版本与局限的真机证据；
2. 公开 API 与权限策略已被接受，降级方案已获批准；
3. 纯逻辑有单元测试，平台适配器有集成测试；
4. 夹具内无密钥、用户内容、真实截图或隐私路径；
5. 经评审的逻辑按本契约重构迁入对应模块，PoC 原样保留为历史证据；
6. 同步更新架构文档、ADR、测试矩阵与发布范围。

---

## 4. 长期规模与仓库体积治理契约（`python3 scripts/wp.py size-audit`）

1. **源码与测试体量预算**：
   - 生产 Swift 源码单文件原则上 **≤ 1,500 行**（仅 `BKD-04` `PluginNetworkBroker.swift`、`BKD-08` `ShellSmokeHarness.swift` 与 `JUI-15` `JadeIcon*.swift` 纳入白名单，上限 2,200 行）；
   - 单测 Swift 文件单文件 **≤ 2,000 行**，超标测试套件按业务分域拆分为同目录 `extension <TestCase>` 文件（借助 Xcode 16+ 同步目录零 `project.pbxproj` 改动，XCTest 自动发现全部用例）。
2. **多表 String Catalogs 路由与防冲突契约**：
   - `WeavePivot/Resources/*.xcstrings` 共 10 份词表，按 `ShellL10n.tableName(for:)` O(1) 前缀分表（`settings.` → `Settings`、`toolbox.` → `Toolbox`、`gallery.` → `Gallery`、`flow.` → `Flow`、`zhiwei.` → `Zhiwei`、`media.` → `Media`、`calendar.` → `Calendar`、`clipboard./capture./desk./plugin./island./menubar.` 等 → `Plugins`，系统 Bundle/TCC 词条 → `InfoPlist`，其余与 `DesignSystem` 键保留在 `Localizable` 兜底表），单表 **≤ 12,000 行**；
   - `PRJ-01` 强制校验磁盘上全部 `WeavePivot/Resources/*.xcstrings` 与 `WeavePivot` Target `PBXResourcesBuildPhase` 100% 同步，`L10N-01..04` 跨表校验 0 重复键、0 缺失双语、0 悬空键与 0 术语漂移。
3. **资产目录体积预算**：
   - `Assets.xcassets/` 总源体积预算 **≤ 5 MiB**；所有不透明 `bg-*.imageset` 背景图须采用 macOS 26 原生 `HEIC (q=90)` 编码，禁止回退 > 250 KiB 的未压缩 PNG。
4. **`poc/` 与 `docs/testing/reports/` 留存与清理策略**：
   - `poc/` 源码（~2.6 MB）作为历史可行性证据长期留存 Git；其本地未追踪构建产物（`poc/*/.build`、`poc/*/output`）随时可能累积至 GB 级，统一使用 `python3 scripts/wp.py clean --poc-only` 定期安全回收；
   - `docs/testing/reports/` 保持轻量化文本日志与必要关键视觉证据（建议总量 ≤ 25 MiB），禁止将高分辨率录屏或重复全量截图提交入库；通过 `python3 scripts/wp.py size-audit --strict` 持续审计上述全部预算。
5. **源码/测试领域命名与仓库卫生契约（`PRJ-03`）**：
   - `WeavePivot/` 与 `Tests/` 下全部 Swift 文件名与 `XCTestCase` 类名必须采用稳定业务域命名，严禁出现 `Phase1..N` / `Stage1..N` 等里程碑编号；多文件拆分遵循 `<PrimaryType>+<Domain>.swift`；
   - `.gitignore` 严禁忽略已受控的工程治理文件（`AGENTS.md`、`CHANGELOG.md`、`Package.swift`），确保跨轮变更日志与协作红线始终受版本控制。
