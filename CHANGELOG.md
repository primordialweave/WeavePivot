# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

本项目的所有重要变更均以中英双语记录于此文件。格式基于 [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/)（[中文说明](https://keepachangelog.com/zh-CN/1.1.0/)），版本号遵循 [语义化版本 2.0.0](https://semver.org/spec/v2.0.0.html)。

## [Unreleased]

## [0.3.1] - 2026-12-20

### Added

- **首次安装四幕交互式引导「青玉开物（Celadon Unboxing）」**：新增独立引导窗口 `OnboardingWindowController` 与四幕实景引导（初见琢玉定调：120 Hz 日蚀主题波前与 6 枚玉质色球即时预览；寻枢唤醒织岛：真实织岛流光、刘海/胶囊形态适配与可拖拽/点击的「青玉试手笺」飞入织台体验；凝席场景与快捷键：3 套场景预设与 `⇧⌘V` / `⇧⌘6` 即时试唤与在线改绑；守界本地隐私与按需授权：三大隐私承诺、零冷启动弹窗的可选系统授权与开机自启开关，完成后平滑切入织台）。同步在 `SettingsStore` 引入 `completedOnboardingVersion` 与老用户静默迁移（不打扰已升级用户），并在帮助菜单与关于页提供随时重放入口。
  - **Four-Act Interactive First-Launch Onboarding ("Celadon Unboxing")**: Add a dedicated `OnboardingWindowController` with four hands-on acts (Act 1: live 120 Hz Solar Eclipse theme wavefront & 6 curated jade accent orbs; Act 2: real Weave Island wake with notch/capsule adaptation and draggable/clickable Celadon Welcome Note Return Flight to Desk; Act 3: 3 Workspace Profiles with live `⇧⌘V` / `⇧⌘6` testing and inline shortcut rebinding; Act 4: local-first privacy pact, optional point-of-use permissions with zero unsolicited TCC prompts, opt-in Launch at Login, and portal handoff to Desk). Includes `PersistedPreferences.completedOnboardingVersion` with silent existing-user migration and replay triggers in the Help menu and About settings.
- **本地开发与生产双变体隔离运行时**：新增 `WeaveRuntimeEnvironment` 与 `wp.py build-local --variant dev|prod --install`，隔离 `WeavePivot Dev.app`（`com.willxue.pw.weavepivot.dev`）与正式版 `WeavePivot.app` 的 Bundle ID、TCC 授权、LaunchServices 注册、`Application Support` 数据目录、缓存、钥匙串命名空间、URL Scheme 及知微 Agent 本地 Socket。
  - **Isolated Dev/Prod Runtime Environment**: Add `WeaveRuntimeEnvironment` and `wp.py build-local --variant dev|prod --install` to isolate Bundle IDs, macOS TCC grants, LaunchServices registrations, `Application Support` data directories, caches, Keychain namespaces, URL schemes, and Zhiwei agent Unix sockets between `WeavePivot Dev.app` and production `WeavePivot.app`.
- **中英双语变更日志与发版提取门禁**：在仓库根目录建立遵循 Keep a Changelog 1.1.0 的双语 `CHANGELOG.md`，并在 `wp.py changelog` 与 `.github/workflows/release.yml` 中接入格式校验、Tag 版本章节核验及 GitHub Release / 应用内更新说明自动提取。
  - **Bilingual Keep a Changelog & Release Notes Pipeline**: Add a root bilingual `CHANGELOG.md` following Keep a Changelog 1.1.0, integrated with `wp.py changelog` validation, release-tag section checks, and automated extraction into GitHub Releases and in-app update notes.

### Changed

- **软件更新弹窗视觉升级与常驻更新日志进度条**：重构 `AppUpdateDialog` 液态青玉弹窗布局，标题栏新增版本与包体大小徽标，点击「下载并更新」后保留上方可滚动更新说明并在下方平滑展开雕刻青玉线性下载进度条与实时百分比（覆盖下载、校验、安装、重启全阶段，消除切态后的空白塌陷并适配减少动态效果与降低透明度）。
  - **Refined Software Update Sheet with Persistent Notes & Progress Bar**: Redesign `AppUpdateDialog` with a header version/size pill, keep scrollable release notes mounted throughout download/verification/installation/restart, and dock a sculpted Liquid Celadon linear progress bar directly beneath the notes (eliminating modal void collapse while respecting Reduce Motion and Reduce Transparency).
- **知微冷启动零 TCC 弹窗与按需授权**：将「浏览器下载实时进度（下载目录）」与「蓝牙耳机增强桥接（开盖靠近弹窗 / 降噪模式切换）」的默认配置调整为按需关闭（与 Finder 拷贝进度及系统截图目录监听一致），并新增 `CBCentralManager` 授权前置守卫，即使重置 TCC 后再次冷启动也不会自动触发蓝牙权限弹窗；基础蓝牙耳机电量仍通过零权限 IORegistry / CoreAudio 开箱可用。
  - **Zero-TCC Cold Launch & On-Demand Authorization for Zhiwei**: Default Browser Downloads tracking (Downloads folder) and Bluetooth Enhanced Bridge (proximity lid-open / ANC mode control) to opt-in off alongside Finder copy progress and Desktop screenshot watching, and guard `CBCentralManager` creation against unprompted cold-launch TCC popups while keeping basic Bluetooth headset telemetry working via zero-TCC IORegistry/CoreAudio.

### Fixed

- **织纬主动试唤稳定性与屏幕录制悬浮拖拽授权引导贯通**：修复在引导页或菜单栏主动唤起织纬剪贴板时因沿用被动悬停模式（`openSearch: false`）在 160 ms 后自动闪退收拢的问题，统一改走主动检索态并延迟至按钮点击事件完成后展示；同时将截图插件 `CaptureCoordinator` 的「请求授权 / 打开系统设置」统一接入悬浮可拖拽权限中心（`PermissionCenterWindowController`），在打开系统设置屏幕录制面板的同时浮出可拖拽应用图标引导窗。
  - **Reliable Golden Weft Summon & Draggable Permission Center for Screen Recording**: Fix Golden Weft flashing and auto-dismissing after 160 ms when triggered from Onboarding or the menu bar by syncing assets and revealing in active search mode (`openSearch: true`) after button `mouseUp`; wire `CaptureCoordinator`'s Screen Recording authorization and Settings actions into the floating drag-to-grant `PermissionCenterWindowController` alongside System Settings.
- **官方正式版下载完成后自动安装并重启**：在 `AppUpdateInstaller` 中实现分级信任模型（`TrustMode.developerID` / `TrustMode.adHocHardened`），在保持 Developer ID 签名与公证单调不降级的前提下，为标准 `/Applications/WeavePivot.app` 与 `~/Applications/WeavePivot.app` 路径下的官方 `adhoc-hardened` 正式版启用「固定 HTTPS 源 + SHA-256 强制校验 + 嵌套代码签名与 Hardened Runtime 严格核验 + 原子替换与自动重启回滚」闭环，无需再手动打开 DMG 拖拽安装。
  - **Automatic In-Place Install & Relaunch for Official Releases**: Add two-tier trust verification (`TrustMode.developerID` / `TrustMode.adHocHardened`) in `AppUpdateInstaller` so official `adhoc-hardened` releases installed in `/Applications/WeavePivot.app` or `~/Applications/WeavePivot.app` automatically install atomically and relaunch after pinned-HTTPS + SHA-256 + strict nested hardened-runtime code-signature checks, while preserving strict non-downgrading Developer ID + notarization rules.
- **应用内检查更新免疫 GitHub API 匿名限流**：将 `AppUpdateService` 的主元数据查询源切换为不限流的静态发布清单 `releases/latest/download/latest.json`（含严格域名与版本 Tag 重定向锁定、SHA-256 校验与 `wp.py` 打包阶段自动内嵌的双语更新说明），对不含内嵌日志的历史版本降级为容错补全并保留 `api.github.com` 兜底回退，彻底修复出口 IP 触发 GitHub 60 次/小时限流（`HTTP 403`）导致「无法检查更新」的问题。
  - **Rate-Limit-Resilient In-App Update Checks**: Switch `AppUpdateService` primary discovery to the unthrottled static `releases/latest/download/latest.json` manifest (with strict tag/CDN redirect pinning, SHA-256 verification, and bilingual release notes embedded during `wp.py` packaging), degrade gracefully on older releases without embedded notes, and retain `api.github.com` as fallback so GitHub's 60 req/hr unauthenticated `HTTP 403` IP limit no longer breaks update checks.

## [0.3.0] - 2026-12-19

### Added

- **液态青玉控制中心**：新增全局控制中心面板、`ControlCenterContributing` 插件扩展契约与 `WeaveAcousticService` 轻触声学反馈，内置 9 大业务插件全量接入实时状态磁贴与快捷开关调节（`ADR-039`）。
  - **Liquid Celadon Control Center**: Add the global Control Center panel, `ControlCenterContributing` plugin contract, and `WeaveAcousticService`, integrating live status tiles and quick toggles across 9 built-in plugins (`ADR-039`).
- **青玉日蚀主题切换与 GPU 波前揭示**：新增 `JadeEclipseThemeToggle`（`C²` 五次多项式日蚀形态连续插值与 `nonisolated Animatable` 桥接），主窗口标题栏右侧挂载 `37 pt` 紧凑切换器，并由 `JadeWindowThemeTransitionCoordinator` 驱动原生 GPU `CAShapeLayer` 奇偶遮罩同心日冕波前切换。
  - **Celadon Eclipse Theme Toggle & GPU Wavefront Reveal**: Add `JadeEclipseThemeToggle` with `C²` quintic solar-eclipse morphing (`37 pt` shell header toggle and Appearance Settings showcase) paired with `JadeWindowThemeTransitionCoordinator` GPU `CAShapeLayer` even-odd corona wavefront transitions.
- **织台与剪贴板多选标签云及筛选栏**：为织台与剪贴板中枢新增多选标签云、独立筛选工具行以及结构化预览元数据展示。
  - **Multi-Select Tag Cloud & Filter Bar**: Add multi-select tag cloud filtering, a dedicated filter row, and styled preview metadata across Desk and Clipboard hubs.
- **流体动效 V3.3 切页令牌与 `CADisplayLink` 帧率探针**：在 `JadeMotion` 与 `MOTION_STANDARD.md`（V3.3）收口四类切页时钟与临界阻尼弹簧解析 `C¹` 速度连续性，新增 `JadeWarmTabActivationKind` 冷热三态生命周期、搜索/键盘 `0 ms` 瞬切路由及 `#if DEBUG` 按需 `CADisplayLink` 真实帧间隔基准（`04c`/`09c` 连切与折返场景）。
  - **Fluid Motion V3.3 Tab Tokens & `CADisplayLink` Probes**: Unify V3.3 tab transition clocks and analytical `C¹` critically damped spring velocity helpers in `JadeMotion`, add `JadeWarmTabActivationKind` 3-state lifecycle and search/keyboard `0 ms` instant routing, and add `#if DEBUG` on-demand `CADisplayLink` frame-interval benchmarks (`04c`/`09c` interrupt scenarios).

### Changed

- **零重排弧线 FLIP 编排与织岛/金纬物理交互升级**：修复并升级 `JadeCardChoreographyCoordinator` 持久化槽位与筛选/网格↔列表连续弧线 FLIP 飞行；统一青玉/玄曜双材质舱面、GPU 织岛外壳、热驻留舱室切换、悟空伴生层、截图归巢飞线与金纬拖拽物理曲线。
  - **Zero-Reflow Arc FLIP & Island/Weft Physics**: Upgrade `JadeCardChoreographyCoordinator` persistent per-ID slots for continuous grid/list and filter-reorganization arc FLIP flight, alongside unified Celadon/Obsidian dual-material decks, GPU Island shell, warm compartment deck, Wukong overlay, capture return flight, and Weft drag physics.
- **设置页 `09b`/`09c` 切页尾峰消除**：移除 `JadeSelectableRow` 整行选中态中文字形路径插值动画（对齐 GPU 滑轨）、为 `JadeActiveCursorCoordinator` 增加未跟踪窗口 O(1) 短路快路径、将 `AXIsProcessTrusted()` 迁出 `MainActor` 并合并异步权限探针与无变化状态写回守卫，设置页热切稳锁 120 Hz（`dl_p95 = 8.33 ms`）。
  - **Settings Tab-Switch Tail-Spike Elimination**: Remove whole-row `selected` CJK glyph-path animation on `JadeSelectableRow`, add O(1) untracked-window fast paths in `JadeActiveCursorCoordinator` and `JadeWarmTabDeckView`, move `AXIsProcessTrusted()` off `MainActor`, and guard no-op state writes to lock warm Settings switching at 120 Hz (`dl_p95 = 8.33 ms`).
- **液态青玉 DMG 安装界面重构与 Finder 布局校准**：重绘 Brand V3 `660×432 pt`（`72/144 dpi` 双页 Retina TIFF）安装背景图，校准 Finder 窗口为 `660×460 pt` 并对卷根 GPL 法律文本施加 HFS+ `UF_HIDDEN` 隐藏标记，在 Finder 四栏全开最窄视口下仍保持「2 个项目、零滚动条、零文字裁切」。
  - **Liquid Celadon DMG Artwork & Finder Layout Calibration**: Redesign the Brand V3 `660×432 pt` (`72/144 dpi` multi-page Retina TIFF) DMG background, calibrate Finder window bounds to `660×460 pt`, and mark root GPL legal files `UF_HIDDEN` in HFS+ staging so Finder cleanly displays 2 items with zero scrollbars or label clipping.
- **体量预算与构建版本推进**：拆分超大 Swift 源码与单测文件以通过严格单文件行数门禁，更新工程版本至 `0.3.0`（Build `104`）。
  - **File-Size Governance & Version Bump**: Split oversized Swift source and test files to satisfy strict repository line budgets and bump project version to `0.3.0` (Build `104`).

### Fixed

- **主题波前切换原点坐标修复**：修正非翻转 AppKit 窗口坐标系下 `JadeWindowThemeTransitionCoordinator` 日蚀波前揭示的 Y 轴原点映射偏移。
  - **Theme Wavefront Origin Mapping**: Fix inverted-Y origin mapping in `JadeWindowThemeTransitionCoordinator` on non-flipped AppKit window coordinates.
- **Xcode 26.6 / Swift 6 `Animatable` 显式构造隔离兼容**：将 `IslandJadeBorderBeamLayerView` 的显式 `init` 与默认参数常量标记为 `nonisolated`，消除跨 Xcode 版本编译 SE-0470 非隔离单测时的 `@MainActor` 隔离错误。
  - **Xcode 26.6 Swift 6 `Animatable` Initializer Isolation**: Mark `IslandJadeBorderBeamLayerView` explicit `init` and default constants `nonisolated` for Swift 6 SE-0470 compatibility across Xcode 26.6 CI and Xcode 27.2.
- **无头 `1024×768` CI 虚拟屏确定性单测修复**：消除硬编码菜单栏 `y: 800/820` 离屏坐标、宽屏弹性钳位假设与紧卡 `Task.sleep` 定时窗口，改用屏幕几何推导、`screenTopOverride` 与有界截止时间轮询。
  - **Deterministic CI Unit Tests on `1024×768` Headless Displays**: Replace hardcoded offscreen menu-bar coordinates, wide-screen width assumptions, and tight `Task.sleep` waits with screen-derived anchors, `screenTopOverride`, and bounded deadline polling.

## [0.2.0] - 2026-12-17

### Added

- **织岛黑金 Bento 舞台与悟空伴生交互**：新增黑金 Bento 微件栈、悟空伴生角色与如意金箍棒活翼交互、瞬态态势脉冲以及自适应舱室高度与常驻检索栏。
  - **Island Black-Gold Bento Stage & Wukong Companion**: Add the Black-Gold Bento widget stage, Wukong companion and Ruyi staff wing interactions, transient live pulses, adaptive compartment heights, and persistent Island search.
- **敛星菜单栏治理插件（`builtin.menubar`）**：新增系统菜单栏星盘/列表收纳舱、`WeaveMenuBarAssessmentBridge` 评估引擎、工作区情景织席联动，以及带自动恢复机制的原生逐应用菜单栏开关。
  - **Lianxing Menu Bar Governance Plugin (`builtin.menubar`)**: Add menu-bar tray organization in Island, `WeaveMenuBarAssessmentBridge` assessment engine, workspace profile linkage, and recoverable native per-app menu-bar visibility switches.
- **知微系统态势插件（`builtin.zhiwei`）**：在织岛呈现系统音量、显示器亮度、键盘背光原生级 HUD，电池与蓝牙耳机分耳电量、校验来源的下载进度追踪、专注番茄钟及 AI Coding Agent 本地审批协同桥接。
  - **Zhiwei Live System Posture Plugin (`builtin.zhiwei`)**: Add Island HUDs for system volume, display brightness, and keyboard backlight, battery and per-ear Bluetooth headset levels, provenance-verified Downloads tracking, Pomodoro focus timer, and a local AI Coding Agent approval bridge.
- **织流 Phase 2/3 串行编排引擎与三栏工坊**：上线面向用户的三栏织流工坊（Flow Studio）、织方预设模板、文件夹监听触发器、模板表达式、静态端口类型检查、单步超时与失败重试控制。
  - **Flow Phase 2/3 Workflow Engine & Three-Pane Studio**: Deliver the three-pane Flow Studio, workflow templates, folder-watch triggers, template expressions, static port type checking, per-step timeouts, and retry controls.
- **采集、织台与全栈内置插件升级**：屏幕采集新增指针标注工具、录屏实时反馈与视频裁剪编辑；织台新增批量流转、全文检索、分册工作集与织流结果回写；同步升级清音播控（按需隔离 `WeaveMediaRemoteBridge`）、月令黄历日程、剪贴板、速记便签、工具箱及官方示例插件「晴岚天气 v2.0」。
  - **Capture, Desk & Built-in Plugin Upgrades**: Add pointer annotation tools, recording feedback, and video trimming to Capture; add batch transfers, full-text search, worksets, and Flow output staging to Desk; upgrade Qingyin media (`WeaveMediaRemoteBridge`), YueLing calendar almanac, Clipboard, QuickNote, Toolbox, and the Qinglan Weather v2.0 example plugin.
- **分架构 DMG、应用内更新与 Homebrew Cask 自动分发**：构建发布 `universal`、`arm64`、`x86_64` 三种 DMG 镜像；新增带 SHA-256 校验的应用内检查与下载更新器，以及 `primordialweave/homebrew-tap`（`brew install --cask weavepivot`）发版自动同步流水线。
  - **Architecture-Specific DMGs, In-App Updater & Homebrew Tap**: Ship `universal`, `arm64`, and `x86_64` DMGs, add an in-app update checker/downloader with SHA-256 verification, and automate `primordialweave/homebrew-tap` Cask updates on release.
- **设计系统、多语言分表与 49 条工程门禁扩容**：动态青玉图标库扩充至 242 枚，双语词条拆分为 10 份分域 `.xcstrings`（2,996 词条），SwiftPM 模块图升级至 16 模块单向 DAG（含 4 个隔离 ObjC 桥接），静态工程门禁扩展至 49 条（新增 `L10N-04` 术语防漂移与 `PRJ-03` 领域命名/仓库卫生规则）。
  - **242 Jade Icons, 10 String Catalogs & 49 Engineering Gates**: Expand programmatic Jade icons to 242, split localization into 10 domain `.xcstrings` catalogs (2,996 bilingual keys), upgrade `Package.swift` to a 16-module unidirectional DAG with 4 isolated ObjC bridges, and expand static gates to 49 rules (adding `L10N-04` terminology drift and `PRJ-03` domain naming/repo hygiene).

### Changed

- **剪贴板后台轮询、SQLite FTS5 `v8` 与滚动重绘优化**：将 `PasteboardBroker` 轮询与解析移出 `MainActor` 并引入优先级惰性短路；升级 SQLite FTS5 至 `v8` 行号对齐与离池 `VACUUM` 门控；大幅减少金纬、剪贴板与组件图鉴滚动重绘及离屏文本焦点挂载开销。
  - **Off-MainActor Pasteboard Polling, SQLite FTS5 `v8` & Scroll Performance**: Move `PasteboardBroker` polling/parsing off `MainActor` with lazy priority short-circuiting, upgrade SQLite FTS5 to `v8` rowid alignment with gated `VACUUM`, and reduce scroll redraws and offscreen AppKit focus overhead across Weft, Clipboard, and Jade galleries.
- **全仓领域化重命名与模块拆分**：将含阶段前缀（`Phase*`/`Stage*`）的源码与测试文件统一重命名为稳定业务域名称，并拆分 `MenuBarPlugin`、`PasteboardBroker` 及大型单测套件以符合体量预算（Build `103`）。
  - **Domain-Oriented Renaming & Modular File Splitting**: Rename milestone-prefixed (`Phase*`/`Stage*`) source and test files after stable business domains, and split oversized modules and test suites to pass strict size-audit budgets (Build `103`).

### Fixed

- **受管资产所有权保护与 Swift 6.3.3 IRGen 崩溃规避**：加固存储与跨模块投递时的受管缓存所有权隔离；将 `DeskHubView` 方法引用包装为显式闭包以规避 Swift 6.3.3 编译器 IRGen 崩溃。
  - **Asset Ownership Preservation & Swift 6.3.3 IRGen Workaround**: Preserve managed asset ownership across storage delivery boundaries, and wrap `DeskHubView` method tear-offs in explicit closures to avoid a Swift 6.3.3 compiler IRGen crash.
- **雾隐/金纬切换后织岛活翼收拢与无刘海 CI 稳定性**：修复雾隐护盾与金纬状态变更后静默活翼残留问题，校准舱室过渡与金线描边，并使原生冒烟测试与 XCTest 在无刘海及开启「减少动态效果」的 CI 虚拟机上确定性通过。
  - **Idle Wing Retraction & Notchless CI Determinism**: Retract idle Island wings cleanly after Mist Shield and Weft transitions, align compartment transitions and gold rims, and stabilize native smoke and XCTest suites on notchless Reduce-Motion CI VMs.

### Security

- **文件系统反符号链接与最小权限加固**：对 SQLite WAL/SHM、知微 Agent Unix Socket、配置文件备份与外部插件包递归解包强制施加 POSIX `O_NOFOLLOW` 与 `0600`/`0700` 权限。
  - **Filesystem Anti-Symlink & Permission Hardening**: Enforce POSIX `O_NOFOLLOW` and strict `0600`/`0700` permissions across SQLite WAL/SHM files, Zhiwei agent Unix sockets, dotfile backups, and recursive external plugin bundles.
- **雾隐护盾闭锁门控与跨进程桥接看门狗**：对织岛实时舱面、瞬态脉冲与日历会议链接实施雾隐护盾闭锁脱敏（fail-closed）；为蓝牙突发扫描、子进程调用、`WeaveJSCWorker` 启动/执行握手、Perl 桥接环境、TOML 多行解析、`WeaveMediaRemoteBridge` 输入帧上限及下载来源校验补齐超时看门狗与类型守卫。
  - **Fail-Closed Mist Shield & IPC Bridge Watchdogs**: Enforce fail-closed Mist Shield masking across live Island decks, pulses, and calendar meeting links, and add bounded timeouts, framing caps, and type/provenance guards across BLE scans, `WeaveJSCWorker` handshakes, `WeaveMediaRemoteBridge`, Perl bridges, TOML parsing, and Downloads monitoring.

## [0.1.1] - 2026-12-09

### Added

- **Fluid Interface v2 120 Hz 连续流体动效体系**：新增 GPU 视口传送门过渡（Portal Transition）、热驻留标签页容器（`JadeWarmTabDeck`）以及 Wave 1+2 发布级稳定性加固（Build `102`）。
  - **Fluid Interface v2 120 Hz Continuity**: Add GPU portal transitions, warm tab deck switching (`JadeWarmTabDeck`), and Wave 1+2 release hardening (Build `102`).

### Changed

- **阻塞式视觉/图像与磁盘 I/O 协程池卸载**：将 Vision OCR 识别、`ImageIO` 编解码与同步磁盘读写全面移出 Swift 协作线程池，消除高负载并发下的主界面帧率抖动。
  - **Off-Cooperative-Pool Vision, ImageIO & Disk I/O**: Move blocking Vision OCR, `ImageIO`, and synchronous disk operations off the Swift cooperative thread pool to prevent UI hitches under load.
- **CI 流水线并行化与双语文档刷新**：并行化 GitHub Actions macOS 验证工作流、统一 `DerivedData` 构建缓存，并刷新中英双语 `README.md` / `README.en.md`（压缩包体积由 `42.50 MiB` 优化至 `26.64 MiB`）。
  - **Parallelized macOS CI & Refreshed Bilingual Docs**: Parallelize macOS CI workflows with unified `DerivedData` caching, refresh bilingual `README.md` / `README.en.md`, and reduce Universal DMG artifact size from `42.50 MiB` to `26.64 MiB`.

### Fixed

- **Swift 6.3 区域隔离与 `@MainActor` 闭包兼容**：修复 `JadeMenu` 与 `JadePopover` 视图构建闭包在 Swift 6.3 严格并发区域隔离下的 `@MainActor` 捕获编译问题。
  - **Swift 6.3 Region Isolation in `JadeMenu` & `JadePopover`**: Isolate `JadeMenu` and `JadePopover` view-builder closures and state reads to `@MainActor` for Swift 6.3 concurrency compliance.
- **`WeaveJSCWorker` 管道阻塞与实时脱敏证据流修复**：修复 CI 验证期间 `WeaveJSCWorker` 标准流管道阻塞问题，并支持流式输出经脱敏的原生测试实时日志证据。
  - **`WeaveJSCWorker` Pipe Deadlock & Live Sanitized Evidence**: Fix `WeaveJSCWorker` pipe blocking during CI verification and stream sanitized native test evidence logs in real time.

## [0.1.0] - 2026-12-07

### Added

- **首个公开版本与「织岛 → 织台 → 织流」原生桌面主链**：面向 `macOS 26.0+`（`arm64` + `x86_64` Universal Binary）发布 100% Swift 6 + SwiftUI + AppKit 原生效率中枢；织岛基于公开 `NSPanel` 与 `NSScreen` 顶部辅助区贴合硬件刘海（`#000000` 纯光学黑静默态），并在无刘海显示器上自动切换为顶部胶囊，联动金纬全局检索、快捷动作、速记便签、本地日历与媒体播控。
  - **First Public Release & Native Island → Desk → Flow Core**: Launch WeavePivot for `macOS 26.0+` (`Universal Binary: arm64 + x86_64`) built 100% natively in Swift 6, SwiftUI, and AppKit, featuring hardware-notch Island docking (`#000000` optical black silent state) with notchless top-capsule fallback and Weft global search, quick actions, quick notes, local calendar, and media controls.
- **本地剪贴板历史中枢**：支持纯文本、富文本、图片、链接与文件引用的本地 SQLite FTS5 全文检索持久化、仅内存模式、去重与固定保护、多表示容错回退、收藏分组、粘贴栈、按应用过滤、雾隐护盾（Mist Shield）隐私遮罩以及 `AES-256-GCM` 加密 `.weaveclip` 备份导入导出。
  - **Local Clipboard History Center**: Deliver SQLite FTS5 full-text persistent history (plus memory-only mode) for plain/rich text, images, URLs, and file references with deduplication, pin protection, multi-representation fallback, favorite boards, paste stack, per-app exclusions, Mist Shield privacy masking, and `AES-256-GCM` encrypted `.weaveclip` backups.
- **屏幕采集与织台非破坏性暂存流转**：提供默认 `⇧⌘6` 区域截图、窗口采集、本机 Vision OCR、非破坏矢量标注、敏感文字脱敏与桌面贴屏；织台支持网格/列表双视图与跨应用 `NSItemProvider` 原生拖放，严格隔离自有受管缓存与外部用户原始文件（移除或清空绝不删除外部原文件）。
  - **Screen Capture & Non-Destructive Desk Staging**: Provide `⇧⌘6` region capture, window capture, on-device Vision OCR, non-destructive vector annotation, sensitive-text redaction, and desktop pinning alongside grid/list Desk staging and cross-app `NSItemProvider` drag and drop that strictly protects external user files.
- **本地工具箱与基础流转引擎**：内置基于 `zlib` 的防路径穿越安全 ZIP 预览解压、`ImageIO` 非破坏性图片格式转换、离线开发者微工具与串行任务引擎基础底座。
  - **Local Toolbox & Task Engine Foundation**: Include `zlib` path-traversal-safe ZIP inspection and extraction, `ImageIO` non-destructive image conversion, offline developer utilities, and the sequential `TaskEngine` foundation.
- **液态青玉设计系统与全无障碍双语基线**：构建「温润青玉 × 液态玻璃（Liquid Celadon Glass）」组件体系、213 枚纯代码动态青玉图标、`HEIC (q=90)` 压缩视觉资产与简中/英文双语 String Catalogs，完整适配浅色/深色外观、减少动态效果（Reduce Motion）、降低透明度（Reduce Transparency）与增加对比度。
  - **Liquid Celadon Glass Design System & Bilingual Accessibility**: Ship the Liquid Celadon Glass (`Jade*`) component library, 213 programmatic dynamic icons, `HEIC (q=90)` background assets, and 100% Simplified Chinese and English String Catalogs with Light/Dark mode, Reduce Motion, Reduce Transparency, and Increase Contrast support.
- **微内核编译期模块隔离、统一工程 CLI 与开源合规体系**：建立 `Package.swift` 单向无环模块图（6 核心层 + 8 物理隔离内置插件，0 警告即错误）、零依赖 Python 3 工程 CLI（`scripts/wp.py` 静态门禁、`size-audit` 与 Tag 自动发版生成 `SHA256SUMS.txt` / `latest.json`），以及 `GPL-3.0-only` 开源许可与独立品牌视觉保护契约（`CLA.md`、`TRADEMARKS.md`、`ASSET_LICENSE.md`）。
  - **Microkernel SwiftPM DAG, Unified Engineering CLI & GPL-3.0 Compliance**: Establish a unidirectional SwiftPM module DAG (6 core layers + 8 isolated built-in plugins with warnings-as-errors), stdlib Python CLI (`scripts/wp.py`, `size-audit`, and Tag-driven GitHub Release packaging with `SHA256SUMS.txt` and `latest.json`), and `GPL-3.0-only` licensing with independent brand/artwork governance.

### Security

- **沙盒化外部插件执行与零隐私诊断加固**：外部 JavaScriptCore 插件强制运行于独立 `WeaveJSCWorker` macOS App Sandbox 子进程（默认零网络权限，经 `PluginNetworkGateway` HTTPS 代理与 DNS IP 钉扎防重绑定管控）；加固 `LogRedactor` 线性时间 16 KB 截断与 PEM 正则防回溯（ReDoS），并通过 `WeaveBoundaryDiagnostics` 收口零隐私边界异常摘要。
  - **Sandboxed Plugin Worker & Zero-Privacy Redaction Hardening**: Execute external JavaScriptCore plugins inside an out-of-process App Sandboxed `WeaveJSCWorker` (zero direct network access, mediated by `PluginNetworkGateway` HTTPS proxy and DNS IP pinning), harden `LogRedactor` against PEM/token ReDoS backtracking, and converge boundary error summaries onto zero-privacy `WeaveBoundaryDiagnostics`.

[unreleased]: https://github.com/primordialweave/WeavePivot/compare/v0.3.1...HEAD
[0.3.1]: https://github.com/primordialweave/WeavePivot/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/primordialweave/WeavePivot/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/primordialweave/WeavePivot/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/primordialweave/WeavePivot/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/primordialweave/WeavePivot/releases/tag/v0.1.0
