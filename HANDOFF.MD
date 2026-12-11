# 织枢 WeavePivot — 工程交接与关键踩坑台账（HANDOFF）

> **阅读契约**：每次开工前先读本滚动台账，再按 `AGENTS.md §2` 查阅权威规格。
> **完整历史归档（2026-11-17 ～ 2026-12-07 早期里程碑与逐轮细节）**：见 [docs/archive/HANDOFF-2026-11-17-to-2026-12-07.md](docs/archive/HANDOFF-2026-11-17-to-2026-12-07.md)（本滚动文件保持精炼，仅保留永久有效的核心踩坑与最近 3 轮交接）。

---

## 一、永久有效的高频踩坑速查（不可重复踩）

### 1. 织岛窗口与物理刘海（Notch / AppKit）
- **逻辑点（Points）铁律**：坐标一律使用逻辑点而非像素；必须同时校验 `auxiliaryTopLeftArea` 与 `auxiliaryTopRightArea` 才算真刘海；半点缺口边界（如 `663.5 pt`）须外框 `floor/ceil` 取整并在内部按精确浮点 `restingContentRect` 裁剪，防止单侧 `0.5pt` 黑边凸出。
- **定时器代次 & 进程退出码**：所有悬停/自动收起定时器携带递增 `generation` 令牌；不要把 `NSApp?.windows` 全部视作织岛面板（`NSStatusItem` 自身持窗口）；`--smoke` 严禁直接调 `NSApplication.terminate`（会绕过真实退出码）。
- **测试卫生（`TST-01` / `TST-02`）**：单测严禁触碰 `NSPasteboard.general`（必须使用 `NSPasteboard.withUniqueName()` + `releaseGlobally()`）；离屏 `NSWindow`/`NSPanel` 必须设 `isReleasedWhenClosed = false` 并用 `orderOut(nil)`，禁裸调 `.close()`。
- **分段缓动浮点下溢 `NaN` 与 ProMotion 120Hz 手势/弹簧量纲坑（`ADR-029` 原型实测捕获）**：
  - 多拍分段曲线（如 `p = (u - 0.575) / 0.425`）在 `u == 1.0` 时因 IEEE-754 舍入可得 `p = 1.0000000000000002`，令 `1 - subP = -4.44e-16`，直接喂给分数次幂 `pow(1 - subP, 2.25)` 会在末帧产出 `NaN` 导致 Canvas/CoreGraphics 渐变或路径崩溃——任何分数次 `pow(base, exp)` 前必须先对底数做 `max(0, min(1, base))` 钳制；
  - 120Hz ProMotion 触控板 `pointermove` 每 `8 ms` 触发一次，单帧 `|dx|` 仅 `6–14 pt`，用单事件 `|dx| > 18` 判摇晃会漏检，必须记录**方向极值折返点（Turning-Point Anchor，单程折返位移 `≥ 24 pt`）**以实现帧率无关判定；对二阶谐振弹簧注入速度冲量 $\Delta v$ 时峰值位移按 $\approx \Delta v / (\omega_n e^{\dots})$ 衰减（$k \in [146, 440]$ 时衰减约 `17～28` 倍），角度/位移弹簧须直接使用真实物理单位（`deg` / `pt`）计算冲量，并防 `mouseenter` 与 `pointermove` 同帧重复叠冲量。
- **Swift 6 原生 `CADisplayLink`、`WeaveKernelCore` 模块边界与 `SIG-02` 双轨预算（`ADR-029` 落地捕获）**：
  - `Package.swift` 中 `WeaveKernelCore` 排除 `StageHosts/`（`IslandDisplayState`、`IslandFusionMode` 等仅存于主 App Target），任何放入 `WeaveKernelCore` 供 `swift test` 无头单测的物理与状态投影模型必须零 UI 导入且使用独立值类型（如 `WukongShellState`），严禁反向引用 `StageHosts` 类型；
  - 在 `@MainActor` `NSView` 子类中使用公开 `NSView.displayLink(target:selector:)` 驱动按需 VSync 帧循环时，一来 `CADisplayLink` 会强引用 `target`（必须经轻量 `weak owner` 代理对象转发并配合 `viewDidMoveToWindow` 断链防泄漏），二来满足 `BKD-12` 清理钩子时必须声明 Swift 6 `isolated deinit { link?.invalidate() }`（普通 `nonisolated deinit` 访问非 `Sendable` 的 `CADisplayLink?` 会触发 Swift 6 并发编译错误），且静默态/弹簧收敛后必须立即 `link?.isPaused = true` 保证 `0 fps` 休眠；
  - 经典归位曲线 `ReturnFlightSpec` 受既有单测契约 `duration <= 0.40s`（`0.32s`）约束，严禁直接篡改其时长常量；悟空/金箍禅意模式下的五拍九齿钉耙收宝动画通过独立 `WukongRakeFlightSpec`（`1.15s`）在 `ReturnFlightController.present(..., useWukongRake:)` 按 `companionMode.usesRuyiStaffProps` 分流，实现 `.classic` 100% 向后兼容。
- **玄曜黑金织岛 V4.5「鎏金墨玉」材质、黑金青玉五层雕琢表面、无背景等高灵猴首与无背景放大双玉图标契约（`ADR-030` 深化捕获）**：
  - `JadeMaterial` 新增第 10 种原石 `.obsidianGold`（「鎏金墨玉 / Obsidian Gold Jade」），必须同时满足三项单测光学契约：`spec.luster > 0.3`、`softSelectionSpec.isLight == true`、`iconGlassSpec` 前景对比度对 `crown` 与深色象牙底 `darkIvory(0.90, 0.94, 0.925)` 均达 WCAG 阈值，并通过 `resolvedIconBackSpec(for: .dark)` 将 `.duoJade` 背层玉石提亮为鎏金亮冠，使无圆形底衬的裸图标在墨玉底上直接呈现立体金镶玉光泽；
  - `ShellSmokeHarness.swift` 强断言 `controller.islandHost.accentMaterial == controller.accentMaterial`，因此切勿断开 `ApplicationController+FlowAndStageSync.swift` 向 `islandHost` 的 `accentMaterial` 同步；顶边三大浮层（`IslandStageView`、`WeaveWeftView`、`FloatingPouchHost`）须在 SwiftUI 根层显式注入 `.environment(\.jadeSurfacePalette, .obsidianGold)`、`.environment(\.jadeAccentMaterial, .obsidianGold)`（流光色板选主题玉色时透传 `host.accentMaterial`）与 `.environment(\.jadeTooltipVisualStyle, .obsidianGold)`，在不触碰主窗青玉色板的前提下让织岛 Bento 卡片、抽屉、搜索槽与丝缕分隔线完整复用五层青玉组件体系（`.jadeSurface(.card/.inset)`、`JadeSelectionLozenge`、`JadeDivider`）；
  - `.dormant` 静默态主织岛保持贴合物理刘海原宽无双翼（`width == gapWidth`, `earRadius == 0`, `#000000` 光学黑），常驻悟空通过独立 `externalCompanionRect`（物理刘海左侧 `9 pt` 处 `40 × 28 pt` 菜单栏等高命中区，**零胶囊背景框**，由 `38 × 28 pt` 立体鎏金墨玉灵猴首 `WukongGoldenVisorView` 直接呈现顶光金玉轮廓线、灵动双耳、桃心猴面与十态火眼金睛）由未受 `NotchIslandShape` 裁剪的 `IslandFloatingWukongCollarOverlay` 承载；悬停唤醒时张开双翼并以屏幕内可见抛物线（`jumpY = +14.5 * sin(π * p)`）做 `-360°` 后空翻跃入左翼，织岛内各图标按钮（顶领功能簇、紧凑搜索栏、瞬截控制簇、队列与结果操作、插件微件纯图标按钮）一律去除圆形/圆角矩形背景框并以 `18–22 pt` `.duoJade` 双玉动态图标直接呈现；
  - `IslandStageHost.recentShelfItems` 受 `ShellSmokeHarness` 与 `ADR-025` 契约保护**仅允许承载 `.deskResident` 织台驻留项**，严禁把剪贴板历史混塞进 `recentShelfItems`；`剪贴灵匣（builtin.system.clipboard）` Bento 组件必须读取独立通道 `recentClipboardItems`；
  - Smart Stack 叠放槽位（`stackWidgetIDs.count <= 3`）刷新微件快照时必须遍历槽位内**全部**插件微件 ID 预热 `islandWidgetSnapshots`，否则 3D 翻层切到背面微件首帧会出现异步空白闪烁。

### 2. 剪贴板、SQLite 与文件安全
- **多表示回退**：`NSPasteboard` 合成纯文本常返回 `nil` 或 0 字节 PNG，必须让原始 RTF/HTML 排在合成纯文本之前，且单表示失败时逐项回退而非丢弃整条剪贴项。
- **懒迁移清键前提**：`SettingsStore` / `PluginSettingsStore` 仅在 `.persistent` 原子写盘成功后才清理 `UserDefaults` 旧键，避免写盘失败丢配置或 JSON 被删后偏好回魂。
- **原文件非破坏性与 `O_NOFOLLOW`**：受管缓存仅操作目录 FD + `O_NOFOLLOW` + 硬链接数校验的 UUID 普通文件；任何删除/清空绝不触碰外部用户原件。

### 3. 安全脱敏（`LogRedactor`）与正则 ReDoS
- **诊断摘要零黑名单原则**：不要依赖黑名单正则清洗任意 `localizedDescription`，应采用零隐私确定性标识符与静态白名单（同时用 `safeErrorDomain` 阻断 `NSError.domain` 路径注入）。
- **PEM 与路径正则防回溯**：
  - 换行折叠前先处理完整与截断 PEM；外层 `*` 内相邻重叠空白必须拆成不相交字符类并用 possessive 量词（`*+` / `++`）；
  - RFC header 值必须显式负向前瞻阻止吞入后续 `-----BEGIN` / `-----END` marker，否则会产生 `O(N²)` 后缀重扫；
  - 负向后行断言必须与 `pathToken` 允许字符集严格互补；引号字符类必须同时排除开合双侧引号，并在 Swift 中用 `memchr`/`memmem` 原始 UTF-8 字节扫描做前置短路（规避 `BKD-11` 与 Unicode 归一化开销）；
  - 测试载荷字节数必须由代码计算，严禁目测估算。

### 4. Swift 6、青玉 UI 与工程构建
- **编译期警告即错误与 14 模块隔离**：`WeavePivot.xcodeproj/project.pbxproj` 已升级至 Xcode 16+ `objectVersion = 77`（`PBXFileSystemSynchronizedRootGroup` 同步目录，新增 `App/`、`StageHosts/`、`WeaveJSCWorker/` 或 `Tests/` 源文件无需手改 `project.pbxproj`），在 Debug & Release 开启 `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES`，并由 `PRJ-01` 强制校验 `Package.swift` **14 模块单向 DAG（6 核心层 + 8 物理隔离内置插件）** 与 Xcode Target 成员 100% 同步（`WeaveJSCWorker` 保持 0 SwiftPM 依赖，禁止兄弟插件互相依赖）。
- **Xcode Test Plans 分文件铁律**：不要把 `Default` / `Coverage` / `TSan` 写进同一个 `.xctestplan` 的 `configurations` 数组（否则 `xcodebuild test` / `⌘U` 会同时编译并串行跑全部 3 套变体含缓慢的 `Variant-TSan`）；必须拆分为独立文件（`WeavePivot.xctestplan` 默认 + `WeavePivot-Coverage.xctestplan` + `WeavePivot-TSan.xctestplan`），仅将默认计划在 `WeavePivot.xcscheme` 中标记 `default="YES"`，按需用 `--test-plan coverage|tsan` 切换。
- **插件模块边界与测试导入**：8 个内置插件（`Weave*Plugin`）均已升格为独立 SwiftPM 模块；仅 `App/` 8 文件组合根允许 `import Weave*Plugin`（`BKD-08`），面向宿主协调的插件方法须显式标 `public`；`Tests/Core` 由 `swift test`（~1s 无头运行）与 Xcode 共享，依赖 App/插件的测试放在 `Tests/Unit` 并显式 `@testable import Weave<Name>Plugin`。
- **无 Apple Developer 账号下的本地 TCC 与分发**：
  - 本地手工测试统一打开 `.build/WeavePivot.app`。用 `python3 scripts/wp.py build-local --arch host` 更新固定路径。仅修复注册时使用 `python3 scripts/wp.py build-local --register-only`。自动化验证产生的其他试用包结束后按路径注销并删除，保留测试日志和 `.xcresult`。
  - 本地运行 Ad-hoc 签名（`-`）每次重编都会改变 CDHash 导致屏幕录制/辅助功能 TCC 重置；可在本地钥匙串创建免费自签名代码签名证书（名称含 `WeavePivot`，如 `WeavePivot Local`），`python3 scripts/wp.py build-local` 会自动发现并稳定签名且同步 LaunchServices 去重；
  - 社区直发用 `python3 scripts/wp.py package --dmg --zip --stable-alias`。一次 Release 构建导出通用、Apple 芯片和 Intel 芯片 DMG 以及通用 ZIP。主应用与 Worker 逐架构验签，校验清单与 `latest.json` 对应本次产物。Developer ID 与公证使用 `--distribution`。
- **多表 `.xcstrings` 与资产体积红线（Phase 4）**：
  - `WeavePivot/Resources/*.xcstrings` 已拆分为 5 份分域目录（`Localizable` / `Settings` / `Plugins` / `Toolbox` / `Gallery`），由 `ShellL10n.tableName(for:)` 按前缀 O(1) 路由并带哨兵回退 `Localizable`；新增 `.xcstrings` 表时务必同时在 `WeavePivot.xcodeproj/project.pbxproj` 的 `WeavePivot` `PBXResourcesBuildPhase` 注册（`PRJ-01` 已自动机检），测试代码统一经 `TestResourceCatalogLoader` 读取全量分表，禁止硬编码只读 `Localizable.xcstrings`。
  - `Assets.xcassets/bg-*.imageset` 不透明背景资产须使用 macOS 26 原生 `HEIC (q=90)`（`sips -s format heic -s formatOptions 90`），禁止塞回多 MB 未压缩 PNG；日常用 `python3 scripts/wp.py size-audit --strict` 巡检源码行数、分表均衡、`Assets.xcassets` 预算及 `poc/*/.build` 未追踪体积。
  - 将大单测类拆分为同目录 `extension <XCTestCase>` 时，跨文件共享的嵌套 helper / mock 类型须由 `private` 提升为模块 `internal`（注意含 `private final class` 形态），且不要把 `GeneralSettingsView.swift` 等拆分后的源文件路径写死为旧文件名。
- **静态门禁工具性能**：`scripts/check-jade-ui-standard.py` 提供 `@functools.lru_cache` 单趟正则词法分析 `lex_swift_dual(source)`，被 `scripts/check-engineering-standards.py` 复用；新增 Swift 扫描规则时务必复用 `lex_swift_dual`，不要新增逐字符循环。
- **Swift 6.3（CI `macos-26` / Xcode 26.6）vs Swift 6.4（本机 Xcode 27.2）并发隔离与类型推导差异**：本机 Swift 6.4 对 `@MainActor` 视图方法内传入 `Task` 与 `@escaping @MainActor () -> Void` 的泛型参数（如 `WritableKeyPath<UserSettings, Value>` 与 `Value`）推断更宽松，且类型检查超时预算更宽；但 GitHub Actions `macos-26`（Xcode 26.6 / Swift 6.3.3）会对未标注 `Sendable` 的泛型/KeyPath 报错，并对单表达式 `(range).map { ... }` 嵌套构造器/算术报 `unable to type-check this expression in reasonable time`。跨 `Task`/逃逸回调的泛型与 KeyPath 必须显式标 `Sendable`，长 `.map` 构造应拆分子表达式并标注闭包签名（可用 `OTHER_SWIFT_FLAGS='$(inherited) -Xfrontend -warn-long-expression-type-checking=150'` 提前自查）。
- **CI/验证构建性能与缓存踩坑**：
  - `xcodebuild test` 即使对非托管 `WeavePivotTests`（`TEST_HOST = ""`）也会向 `WeavePivot.app` 与 `WeaveJSCWorker` 注入 `testmanagerd` 临时权限；`scripts/verify-app.py` 必须**先**在纯 `xcodebuild build` 后完成 `codesign` / `verify_debug_bundle` / `--smoke` 验收，**再**复用同一 `AppDerivedData` 跑默认计划 XCTest（避免将 14 个 SwiftPM 模块从零编译两遍；下次 `--incremental` `xcodebuild build` 会自动将产物重新签回干净非测试权限）。
  - 不要在无头 `actions/cache` 的一次性云端 VM 上开启 `COMPILATION_CACHE_ENABLE_CACHING=YES`：实测会在 `AppDerivedData/CompilationCache.noindex` 额外写入 `~846 MiB` 冗余 CAS 副本，使 DerivedData 从 `~1.1 GiB` 膨胀到 `~2.0 GiB`；改用 `COMPILER_INDEX_STORE_ENABLE=NO`（省掉 64 MiB 索引 I/O）并直接缓存 `DerivedData/Build` + `ModuleCache.noindex` + `SDKExplicitPrecompiledModules`，且缓存 Key 必须包含 `xcodebuild -version` + `swift --version` 摘要以防 Runner 工具链升级导致 `.swiftmodule` 不兼容。

### 5. Fluid Interface 120Hz 动效、手势物理与性能测量
- **浮窗退场必须走 Render Server（A2，禁 A1）**：不要用 AppKit `NSAnimationContext.animate` 直接驱动 `NSPanel.frame`（会在每次 120Hz tick 向 WindowServer 发送 IPC，`05-floating-overlays` 实测 A2 P95 仅 `0.89 ms` vs 旧淡入 `4.73 ms`）。统一使用固定静态阴影留白 `NSPanel`（`alphaValue = 1, hasShadow = false`）+ SwiftUI `JadeFloatingSurfaceContainer` + `completionCriteria: .logicallyComplete` + 单调递增 `generation` 令牌（`MOT-07`）；雾幕隐私模式（Mist）关闭预览窗必须传 `immediate: true` 零延迟隐藏。
- **高频 `@Observable` 与 120Hz `CADisplayLink` 必须用 `ViewModifier` 隔离**：严禁用 `@ViewBuilder let content: () -> Content` 包装器读高频 `@Observable` 状态（如 `WeftPendulumCardChannel`、`swipeScrubOffset`、`isRevealed`），否则每次 120Hz tick 都会重跑 `content()` 重建整棵子树；必须改用 `ViewModifier`（`WeftPendulumSwayModifier`、`IslandSwipeScrubModifier`、`WeftRevealOffsetModifier`）将刷新锁在叶节点 GPU 属性上。
- **`ShellHubView` 多 Tab 温保留必须加 `Equatable` 边界与首访预置态**：`ZStack` 温保留已访问 Tab 时，外层不要挂 `.animation(..., value: activeTab)`，也不要直接内联含闭包的 `DeskHubView/FlowHubView/...` 构造（Swift 闭包永不相等，会导致每次切页重 diff 全部 6 个 Tab）；须用 `ShellWarmTabSlot: View, Equatable`（`nonisolated static func ==`）包裹在 `ShellTabVisibilityHost` 内，并以非 `@Observable` 的 `ShellNavigationDirectionBox` 传递方向。温保留 Tab 复访时必须把「关闭动画置入入场起始位（`opacity = 0, offsetY = ±13, scale = 0.985`）」与「下一 `@MainActor` turn 触发 `withAnimation` 归位」拆开，否则 SwiftUI 会把同步双写合并并吞掉过渡；首次懒挂载 Tab 亦须在 `init` 预设起始位并在 `.onAppear` 下一 turn 触发入场。
- **SwiftPM `WeaveDesignSystem` 不会在 App Bundle 生成 `default.metallib`**：`Package.swift` 排除了 `WeaveIslandShaders.metal`，Xcode 产物 `WeavePivot.app` 内默认不存在 `default.metallib`；所有依赖 `ShaderLibrary` 的过渡（如 `WeaveJadeRippleModifier`、`JadeThemeCircularRevealModifier`）必须提供视觉等价、纯 GPU 合成（无离屏 `.blur`）的 SwiftUI 回退实现（如 `RadialGradient` 羽化遮罩 + `.plusLighter` 玉光波前）。
- **跨窗 Portal 传送门与全局主题切换的性能生死线（macOS 26 实测 100×+ 避坑铁律）**：
  1. **严禁在交互动画热路径调用 `NSView.cacheDisplay(in:to:)` 或 `CALayer.render(in:)`**：macOS 26 `NSGlassEffectView` + SwiftUI 下这两类 API 均在主线程按 ~394 ns/px 同步 CPU 光栅化（`1380×840 @2x` 实测 `1,829 ms`，`1x` 亦达 `455 ms`，`CALayer.render` 亦 `452 ms`）。主题切圆幕与跨窗 Portal 必须采用**零快照纯 GPU CoreAnimation Render Server 架构（`CASpringAnimation` + `CALayer`）**：主题幕层直接挂纯 `CALayer` 子层（禁 `NSHostingView.addSubview` 触发额外 ~10 ms 同步布局）+ 预生成缓存 `256×256` 反向圆孔遮罩 + 玉光波前；跨窗 Portal 直接以矩阵共轭 `CATransform3D` 驱动 `window.contentView.layer`（永久 `isOpaque = false, backgroundColor = .clear` 避免重分配 backing store）。
  2. **绕过 AppKit `NSWindow.performClose:` 100 ms 同步红灯自旋**：程序化调用 `performClose(nil)` 或按 `⌘W`/`Esc` 会触发 `NSButtonCell.performClick` 同步阻塞主线程 ~100 ms 闪烁红灯；`ShellWindow` 与 `AssetImageWindow` 重写 `performClose(_:)` 直接路由 `windowShouldClose` -> `close()`（`attachedSheet != nil` 时回退 `super`），将关闭触发延迟压至 `0.43 ms`。
  3. **外观/主题切换零同步磁盘 `fsync`、零 Dock IPC 阻塞、零 6 Tab 齐重绘与零 HEIC 同步解码**：仅变更 `appearance`/`island`/`general` 时走 `SettingsStore.updateAsyncPersist`（串行后台 `.utility` 队列合并写盘 + `cleanupBeforeTerminate()` 同步 `flushPendingPersistence()` 兜底），跳过剪贴板/Desk/Weft 全量重算；Dock 图标 `NSApp?.applicationIconImage` 经 420 ms 合并延迟在圆幕落定后更新；`ShellHubView` 在主题/背景切换首帧即按 `visitedTabsThemeSignature` 驱逐 5 个离屏温保留 Tab（只重绘当前活跃 Tab）；`JadeWallpaper` 缓存并后台预解码对侧主题的 `BGRA8888` `CGImage`。
  4. **锚点校验与 Mist 零残留**：温保留 Tab 非活动视图仍在树内，资产卡片 `WindowLaunchSource` 须显式校验 `selectedHubTab == expectedTab && selectedDynamicPluginTabID == nil`；`--smoke` / `--motion-bench` 仅在 `#if DEBUG` 编译启用，直接对 Release `.build/WeavePivot.app` 传参会作为普通应用常驻。
- **macOS 26 顶栏悬浮浮窗（`JadePopover`/`JadeMenu`/`JadeTooltip`/`JadeToastPresenter`）与雾幕热路径生死线**：
  1. **非对称零重叠阴影留白（`JadeCalloutShadowPadding`）**：若浮窗四角使用对称 `20 pt` 阴影留白且 `tipGap = 2.5 pt`，顶侧透明阴影像素会倒压相邻 32 pt 顶栏按钮高达 `55%`，导致打开一个浮窗后点旁边按钮首击被吞；鸟喙侧留白必须压缩为 `2 pt < tipGap`，保证 `panel.frame.maxY <= anchorFrame.minY` 零像素覆盖，且 `JadeCalloutHostingView` / `JadeFloatingStageView` 须重写 `hitTest` 对阴影留白区返回 `nil`。
  2. **独立纯 `CALayer` 动画舞台（`JadeFloatingStageView`）与 `NSHostingView` 隔离**：macOS 26 直接在 `NSHostingView.layer` 上叠加 `CASpringAnimation` 会触发同步 60 Hz SwiftUI 重绘循环；必须在 `NSHostingView` 外包一层普通 `NSView`（`animContainer`）专供 GPU `CASpringAnimation`（`transform` + `opacity`）在 WindowServer 零主线程开销运行。
  3. **常规窗口零 `addGlobalMonitorForEvents` IPC**：每次 `NSEvent.addGlobalMonitorForEvents` 在 macOS 26 上都会产生 `8.7–9.5 ms` 同步 WindowServer Mach IPC 阻塞；仅对 `.nonactivatingPanel` 宿主（织岛、金纬、JadePin）按需安装全局监听并在同窗切换复用，常规窗口仅用零成本本地事件监听（`monitorsMs: 9.46 ms → 0.0002 ms`）。
  4. **布局就绪锚点探针与 `0×0` 校验**：首次切换 Tab 或首次挂载工具栏时，SwiftUI `updateNSView` 可能在 `NSView` 尚未入窗/零尺寸时执行，若在校验前误置 `isVisible = true` 会把浮窗锁死在隐形 `0×0` 状态；必须由 `JadeAnchorProbeView` 在 `viewDidMoveToWindow`/`layout` 合帧回传非零 rect，并在 `presentOrUpdate` 中先校验 `anchorInScreen` 有效再置 `isVisible = true`。
  5. **常驻附着热 `NSHostingView` LRU 缓存 + 视觉等价箭嘴短路**：`JadePopoverPresenter` 在 `stage.animContainer` 内以 `isHidden` 保留最多 6 个按 token 缓存的 `NSHostingView`，跨按钮切换直接复用面板免 `orderOut`，并以 `JadeCalloutArrow.isVisuallyEquivalent(to:alongSpan:)` 消除 `sizingView` 测量后的重复 2 次 SwiftUI 重建。
  6. **macOS 26 `RenderBox` `SharedSurfaceGroup` 与同步隐私红线**：在 `Animatable` `NotchIslandShape` 内对 `Rectangle().fill(LinearGradient).clipShape(shape)` 做形变会触发 `RBLayer -> RB::SharedSurfaceGroup::wait_for_allocations -> CA::Context::synchronize`（~12 ms/帧主线程卡顿）；静默贴刘海黑体必须直接走 `shape.fill(Color.black)`（单 GPU `CAShapeLayer`）并仅在 `glintIntensity > 0.001` 时渲染流光描边；雾幕切换时 `menus.syncPinnedPluginStatusItems()` **必须保持同步**（隐私安全契约：立隐插件菜单栏图标），仅将 `NSStatusItem` 图标重绘与后台事件通知合帧至可取消的 `mistSideEffectsTask`。
- **macOS 26 主窗/设置页 Tab 切换百倍提速与双层零快照类 iPhone 跨窗传送门铁律（2026-12-09 实测）**：
  1. **严禁对温保留 `NSHostingView` Tab 切换 `NSView.isHidden` 或重调 `addSubview(positioned: .above)`**：在 macOS 26 下，把含 SwiftUI `PaintShapeLayer` / `NSGlassEffectView` 的 `NSView` 从 `isHidden = true` 翻回 `false` 会触发 CoreAnimation 回收重建 `CABackingStore`，导致主线程阻塞在 `CABackingStoreSynchronize -> wait_for_synchronize`（`mach_msg2_trap`，实测占 70% 主线程时间）；且 `addSubview(positioned:)` 会标脏全窗 `needsLayout`。`JadeWarmTabDeck` 必须保持已访问槽位 `isHidden = false`，纯用 GPU `layer.opacity = 0` + `layer.zPosition`（`-1 / 1 / 2`）控制层级，并重写 `hitTest(_:)` 与 `accessibilityChildren()` 将事件与辅助功能严格隔离至当前活跃槽位。
  2. **严禁在 `ScrollView` / `NSGlassEffectView` 侧栏内用 `withAnimation` + `matchedGeometryEffect` 驱动 `JadeSelectionLozenge`**：`matchedGeometryEffect` 会在 120 Hz 每帧触发 `AnimatableFrameAttribute -> ScrollViewLayoutComputer.Engine.sizeThatFits`，同时让 `JadeStoneSurface` 的渐变描边在每帧重绘 `PaintShapeLayer` 并撞上 `CABackingStoreSynchronize`；且 `SettingsShellView` 外层 `GeometryReader` + 包裹全高 `.jadeSurface(.shell)` + 双实例监听 `requestedSettingsDestination`（Hub 内嵌副本 + 独立设置窗）会把每次切 Tab 放大为 `133–172 ms` 严重卡顿。修复铁律：直接无事务突变选中状态交由 `JadeWarmTabDeck` 跑纯 GPU `CASpringAnimation`、将 `.jadeSurface(.shell)` 拆至独立底层 `ZStack`、用零尺寸 `SettingsDestinationRequestObserver` 隔离请求并校验可见性、用 `SettingsSidebarRowButton: Equatable` 隔离行重建、缩略图改走 `≤360 px` 后台预解码 `JadeWallpaper(isThumbnail: true)`、`refreshLaunchAtLoginState` 改 `updateAsyncPersist`。实测 `04b-shell-tab-warm` 提速 **3,260×**（`1,394.96 ms → 0.43 ms`, P95 `6.49 ms`, `over2 = 0`），`09b-settings-tab-warm` 提速 **384×**（`3,558.67 ms → 9.26 ms`, P95 `8.12 ms`, `over2 = 0`）。
  3. **macOS 26 跨窗 Portal 严禁直接修改 `NSHostingView.layer`**：`NSHostingController.view`（`NSHostingView`）与 `NSThemeFrame` 会覆写直接加在 `contentView.layer` 上的缩放松弛变换导致类 iPhone 弹出/回收视觉消失。必须用 `JadePortalHostingContainerController`（遵循 `JadePortalStageProviding`）在 `NSHostingController.view` 外包一层纯 `NSView`（`portalAnimStageView`），并协同零快照纯 `CALayer` 全屏飞渡桥面板 `PortalFlightBridgePanel`（单 `cardLayer`、`isReleasedWhenClosed = false`、`orderOut(nil)`、零 `cacheDisplay`、零 `NSHostingView`）在 `sourceRect ↔ targetFrame` 间以真 iPhone 级缩放幅度（`scale 0.24..0.68`、`±280/240 pt`）同步飞渡，兼得清晰类 iPhone 视觉与 ~1–7 ms 零卡顿。
- **`MotionVelocityTracker` 不可对 `timestamp <= 0` 伪造 120Hz 时钟**：无硬件时间戳的合成测试样本（`timestamp == 0`）或总跨度 `< 4 ms` 的突发样本必须返回 `velocity = 0`，回退到纯位移阈值，防止把普通合成拖拽误投射为极速甩手；真实 `NSEvent` 必须透传 `event.timestamp`。
- **动效基准与 `xcodebuild build-for-testing` 陷阱**：不要用 `build-for-testing` 产出的 `.app` 跑性能/内存基准（多 TestPlan 含 Coverage/TSan 桩会显著拉高内存和耗时），务必用与线上一致的无桩 `xcodebuild build` + LaunchServices `open -n -W` 运行；无交互 TTY 时 `xctrace` 会报无密码认证失败，需在终端或配合进程内 RunLoop Hitch 探针（`--motion-bench`）取证；清理临时 `DerivedData` 与 `.trace` 避免撑满根分区。
- **滚动基准必须校验实际位移和窗口生命周期**：`--motion-bench --motion-bench-scroll-only` 用合成滚轮进入金纬的 `NSPanel.sendEvent`，剪贴板和图鉴则直接移动原生 `NSClipView` 并分别记录首滚与返程。直接写金纬 `scrollOffset` 会跳过轮输入的钟摆与合帧。基准必须通过应用 shell 动作打开、关闭每个窗口，否则直接调用窗口控制器后 shell 的 close 动作会因状态未更新而空跑，留着上一窗口影响下一个场景。比较同程、中位数和已知 60 ms 阻塞对照。RunLoop 采样数值只描述主线程忙碌时间，显示器呈现帧时和实体触控板要另验。短进程用 `sample` 取活跃栈时，启动前加载符号的 `-mayDie` 在本机可耗尽整个场景，产出空调用图。

---

## 二、最新工程基线与近期交接记录

### 2026-12-11 · 切换雾隐与关闭金纬后的双翼回收

- 判断静默双翼是否展开，要检查实际待办项。开启雾隐和启用一个空的粘贴队列都曾让 185 pt 的刘海变成 314 pt。雾隐继续遮蔽插件私密读数，已显露的右翼可显示护盾。
- 金纬可见和普通悬停都将双翼展开，在本机分别为 354 × 32 pt 和 354 × 38 pt。金纬关闭时，即使鼠标还在刘海内，也要重新计算轮廓及命中区。复测时分别让指针停在岛内、移到岛外，按原生窗口实拍的黑色轮廓验收。透明面板的固定画布宽度不能代表刘海宽度。[验收记录](docs/testing/reports/2026-12-11/island-mist-collapse/REPORT.md)
- 金纬的摆动向画面中的相邻卡片传递。测试若要让中间一张带动左右两张，应给三张卡不同的固定更新时间。紧接着取三次 `Date()` 可能得到两个相同的值，排序后被测卡就到了端点。

### 2026-12-10 · 织岛悟空与右翼状态

- 悟空的顶领位置由已展开的舞台几何决定。之前占位、浮层和头像各自判断鼠标是否在岛内，导致经典与金箍禅意模式在紧凑或展开态移出鼠标时换成品牌图。纯静默时独立栖位仍遵循伴侣模式和自动隐藏设置。
- 雾隐、任务毫毛点与计数、粘贴队列、插件实况都在右翼排版。雾隐会过滤插件的自定义标题和读数。检验任务状态时同时查看顶领和原来在左侧 Canvas 绘制的毫毛点，检验高密度右翼时实际操作舱室导航。
- 搜索栏「织台」下横线、主岛右缘的玻璃过渡锚点、外侧可点击的状态副岛各有自己的显示条件。复核灰胶囊时需在普通玻璃下触发状态副岛，再与降低透明度时的同一位置对照。只拍降低透明度的窗口会漏掉灰胶囊。[验收记录](docs/testing/reports/2026-12-10/island-wing/REPORT.md)

### 2026-12-10 · 金纬、剪贴板与设计系统滚动优化

- 覆盖 `CLP-13/14/15`、`CLIP-01`、`DESK-01`、`A11Y-01` 与 `TC-PERF-01`，并对照 `MT-16/17`。金纬按显示帧提交位移，按滚动事件提取钟摆冲量，只更新视口附近的卡片。固定布局尺寸，使用叶子变换处理弧轨、垂角和边缘淡出。左右反向输入的竖向回弹和置顶命中有回归覆盖。
- 剪贴板和织台的 Portal 行锚点只跟随选中项和活跃素材窗。素材窗仍在且源卡可见时，切到其他素材也保留精确收回位置。图片元信息由检查器按需获取，缩略图回填局限在叶子和实际消费它的面板。静态外壳试验在剪贴板首滚出现回退，撤回该切片后才做交付对照。
- 设计系统把静态玉壳放在滚动内容背后，底部保留 8 pt 纹样空间，图标每次绘制共用材质解析。Mac16,8 / macOS 27.2.1 / Xcode 27.2 的同程窗口对照中，剪贴板首滚主线程累计超 8.33 ms 预算时间 49.27 → 32.61 ms，图标首滚 209.24 → 162.62 ms。金纬 P99 11.50 → 11.10 ms、峰值中位数 22.76 → 18.77 ms。基础组件首滚仍有回退，实体触控板与实际呈现帧未验收。 [完整对照](docs/testing/reports/2026-12-10/scroll-performance/REPORT.md)
- 42 条工程门禁零违规，`swift build` 成功，SwiftPM 86/86，专项 XCTest 7/7，完整原生和隔离媒体 XCTest 714/714，冒烟 75/75。第三个空闲 CPU 样本 0.0116%。 [本轮 Xcode 验证](.build/scroll-performance.pc2I8V/native-final/test-summary.json)
- 签名后的 arm64 Release 可从 `.build/WeavePivot.app` 试用，退出仍在运行的旧进程再重开。用 `git apply -R .build/scroll-performance.pc2I8V/scroll-optimization.patch` 可撤回本轮文件改动，再按现有命令重建本机包。 [本轮变更清单](.build/scroll-performance.pc2I8V/changed-files.txt)

### 2026-12-10 · 织台收发、检索、工作集与织流产物

- `DESK-01/02`、`DATA-01`、`FLOW-01/02`、`A11Y-01`。工作集只保存有序的织台素材引用。移出织台、撤销驻留归属、编辑文本与已有条目合并时，都需同步维护集合关系。启动期操作要先等织台临时库交接，防止提示成功后集合随旧内存库消失。
- 多选拖出要在真实接收应用内核对每个成员。Finder 的文件拖放可同时提供正文或图片表示，单用构造的 `NSItemProvider` 做验收会漏掉文件被当作内容副本的问题。列表、网格、书函及混合素材的记录见[验收报告](docs/testing/reports/2026-12-10/desk-roadmap/REPORT.md)。
- 联合搜索、全选与工作集取用应按仓库作用域读取。更新外部引用可达性时校验旧路径及书签，并保留排序时间，否则迟到的检查会覆盖重定位或扰乱分页。织流完成提示应捕获单次运行 ID，同一织方连续运行会产生不同批次。
- 其他实例可能在工作集详情打开期间移走最后一个成员。显式取用空集合必须清掉上次的选区并保留对话框，避免随后操作交付了别的素材。

### 2026-12-10 · 三种发行镜像与应用内更新

- 对应 `DIST-01`、`ADR-008`、`TC-DIST-02/03`。`wp.py package --dmg` 一次构建通用 Release，再导出三种架构。对主应用与 Worker 分别核对 Mach-O 切片、最低系统、签名与权限。发行用的翻译选择框须能在关闭 `DEBUG` 和 `WEAVE_DEV_UI` 时编译，使用生产环境的 `JadeChoicePicker` 和 `JadeTypography`。
- Finder 需要读取安装卷自己的背景别名和图标坐标。在本机直接打开每个只读 DMG 可看到左侧应用、右侧 Applications 和中间的金箍棒。制作多页 TIFF 时要保留各页分辨率，确保 1×、2× 都解释为 660×448 pt。浅色 Finder 绘制黑色文件名，铜金底色给黑白文字都留出对比。金箍棒上的光迹是静态图案，Finder 的窗口背景没有文件拖动事件接口。
- 最终执行 `python3 scripts/wp.py package --dmg --zip --stable-alias --incremental --derived-data .build/update-package-verification/ReleaseDerivedData`。通用、arm64、x86_64 镜像分别为 27.2、15.5、16.5 MiB。三个镜像均在 Finder 自动打开，主应用与 Worker 的切片精确匹配，五份归档全部通过 SHA-256 核对。382 个发行输入在构建前后相同。清理验证副本后，LaunchServices 与工作区都只有固定试用包 `.build/WeavePivot.app`，其本地签名要求保持一致。 [打包验收](.build/update-package-verification/package-acceptance.log) · [Finder 实窗](.build/update-package-verification/finder-universal.png)
- 更新入口在「设置 → 关于」。通用设置的自动检查默认关闭，启用后在应用启动时和运行期间每 24 小时访问官方 GitHub Releases。右下角提示沿用青玉浮窗和辅助功能播报。下载需用户确认，弹窗可以收起继续下载，Esc 走取消路径。网络仅传输公开发布信息和用户选中的安装包，无新增系统权限或后台守护进程。
- 更新器使用 `URLSession`、`CryptoKit.SHA256` 和 Security 公开代码签名 API。本机的异步 `URLSession.download(for:)` 可以下载成功却不向原委托报告进度。使用显式 download task，在串行委托回调中检查大小、报告进度并移出临时文件。网络下载交给 Finder 前保留或设置 macOS 隔离标记。摘要、复制和签名检查在主线程外执行。清理时跳过系统仍挂载的 DMG。
- 符合自动安装条件时，验证新包的发布团队、公证、版本和架构，原子交换并通过 LaunchServices 重开。回滚助手等候旧进程退出后再次核对设备号和 inode，保留等待期间由其他安装写入的应用。用不同 Bundle ID 的隔离 App 实测了新版本启动、系统拒绝启动后恢复旧版、并发安装保留三个分支。
- 正式社区包使用 Ad-hoc 签名，下载校验后在 Finder 安装。官方 v0.1.1 的实网对照为 27,936,744 字节。本地 0.1.1 显示已是最新版本，以 0.1.0 触发更新可看到三条实际变更。旧版发布说明把安装附录放在变更前，读取新旧 Release 时都应去掉打包脚本生成的附录，保留维护者写的内容。实网记录有 64 次递增进度回调直至 100%，1% 取消以及超过声明大小的提前中止均通过。
- **构建与测试**。Mac16,8（M4 Pro、24 GB）、macOS 27.2.1、Xcode 27.2。`python3 scripts/check-engineering-standards.py --self-test` 与全检通过，42 条规则零违规。`swift build` 成功，`swift test` 83/83。`scripts/verify-app.py --incremental --smoke-trials 1 --isolate-media-tests` 执行原生构建、Xcode 测试 690/690、冒烟 75/75，零 Swift 告警。一次 Debug 启动的第三个空闲样本 CPU 为 0.0165%，RSS 182.6 MiB。上轮曾失败的缩略图清理用例连续复跑 15 次及本次全量均通过。发布 CLI 自测、插件自测及 `size-audit --strict` 均通过。 [原生测试结果](.build/update-package-verification/delivery-evidence/test-summary.json)
- **交互与发布边界**。用隔离配置和模拟发布数据操作真实设置窗口，验证右下角提示不抢焦点、辅助功能可读发布说明、下载转后台后可再次打开并用 Esc 取消。Developer ID 真实公证升级、Intel 物理设备、干净 macOS 26、真人 VoiceOver 及切换系统降低透明度为未执行。发布版本保持 0.1.1（102）。 [设置专项 XCTest](.build/update-package-verification/ui-check/UpdateUI-9.xcresult) · [实网更新](.build/update-package-verification/backend-recheck/github-release-verification.log) · [重启和回滚](.build/update-package-verification/backend-recheck/launch-services.log)
- 从仓库根目录执行 `git apply -R .build/update-package-verification/update-release.patch` 可撤销本次源码和资产变更。若需同步本机试用包，再执行 `python3 scripts/wp.py build-local --arch host`。 [完整变更清单](.build/update-package-verification/changed-files.txt)

### 2026-12-10 · 织岛与金纬金边、切舱顶部贴合

- 关联 `ISL-01/02`、`SIG-03`、`A11Y-01`、`ADR-015/030`，覆盖 `TC-ISL-01/02` 与 `TC-SIG-03` 的部分行为。主要文件为 `WeaveSearchAndBatch.swift`、`JadeSurfaces.swift`、`IslandStageView.swift`、`IslandPanel.swift` 和原生冒烟及像素回归。
- 两个顶部搜索框共用 `JadeSearchCapsule`。旧焦点边框直接读取通用青玉色，黑金变体应通过表面色板选择金边，聚焦时继续有更亮的辨识度。搜索胶囊只有 35–38 pt，需要紧凑纹样。采样不能把中央盘长结叠加到外沿当成两种状态的边框颜色差。
- 枢台微件沿用黑金 `inset`，1.2 pt 连续金边单独于角花绘制。左上亮度不能作为全边界对比度的代表，回归以 2× 像素在四个边中段分别取样，覆盖纹样关闭和不透明降级。
- `NSPanel.frame.maxY == screen.frame.maxY` 只能证明窗口贴顶。切舱时 AppKit 立即采用新高度，显式以布局高度定尺寸的 SwiftUI 根视图还在动画中，`NSHostingView` 自带内容尺寸约束也可能留下旧高度。根视图改由窗口分配尺寸并按左上填满，面板高度与形状动画自此各有单一来源。沿用公开 AppKit/SwiftUI 接口与物理刘海遮罩，保留自适应舱高和离屏胶囊形态。
- `WEAVE_ISLAND_PROOF_DIR` 使用合成内容采样实际织岛窗口的上沿，产出枢台及两处搜索样张。金纬在无常驻窗口的自动化环境中用离屏 `NSHostingView`，避免 `ImageRenderer` 用占位色块代替系统输入视图。这个采样仅供 Debug 验证。
- Mac16,8（Apple M4 Pro）、macOS 27.2.1、Xcode 27.2、1512×982 pt @2× 的本机刘海屏。42 条工程门禁零违规，`swift build` 零告警、`swift test` 70/70，XCTest 667/667、原生冒烟 76/76。四次切舱的 12 次原生上沿渲染采样均为不透明黑且窗口贴顶，空闲第三样本 CPU 0.0326%。不透明外观已用离屏回归，真人 VoiceOver 和外接屏未执行。
- 本次增量可用 `git apply -R .build/island-polish-verification/island-polish.patch` 回滚。验证日志及组合样张位于同目录。

### 2026-12-10 · 织岛常驻搜索与自适应舱高、金纬黑金控件

- 关联 `ISL-01/02/03`、`CORE-01`、`CLP-13/14/15`、`A11Y-01`、`ADR-025/030`。覆盖 `TC-CORE-01`、`TC-ISL-01..03` 和 `TC-A11Y-01` 的部分行为。主要改动在 StageHosts、`JadeMenu`、`JadeContextMenu`、`JadeResponderSearchField`、`JadeScrollViewport`、`JadeMemoryPreviewView` 与 App 组合根。
- 织岛紧凑态和所有展开舱共用一个常驻青玉搜索框。可点击输入或按 `⌘F`，输入层继续用公开 AppKit field editor 保护 IME 组字和切舱焦点。舱高随枢台网格、货架、任务、搜索结果和插件内容变化，贴顶安全区及可见屏幕上限继续生效，超长内容用青玉滚动条。
- 枢台微件使用 `.jadeSurface(.inset)`。普通 inset 纹样原先有 `150 × 104 pt` 下限，枢台小微件须启用紧凑纹样参数并从宿主注入当前 `AppearancePreferences`，使已有边框纹样开关生效。
- 织岛右侧「更多」、背景及卡片右键、金纬卡片菜单及子菜单统一走黑金样式。菜单栏状态项须考虑 AppKit 镜像窗口没有有效锚点和首帧 fitting size 为零两种情况。按点击所在显示器回算锚点，并用菜单实际条目估算最小尺寸。异步失焦和外部点击回调校验展示代次。
- 金纬搜索、文本编辑、预览滚动条和共享选项使用黑金青玉组件。共享仅在选中目标后调用公开 `NSSharingService`，雾隐或菜单作废时丢弃选项。自定义菜单使用兼容的命名系统服务，动态第三方扩展列表由 macOS 系统选择器提供。共享回调须在菜单退场后的同一个事件回合还能读取原始载荷，清理安排到下一次主线程执行。
- 系统 Quick Look 继续用于常规预览。仅内存预览由服务提供文本或图片，App 将青玉渲染入口注入预览控制器，保留模块依赖方向。来自织岛和金纬的窗口使用黑金，素材内容只在内存中构建。雾隐同步撤窗并释放宿主视图。
- M4 Pro、macOS 27.2.1、Xcode 27.2 下，工程门禁 42 条零违规，`swift build` 零警告，`swift test` 70/70。原生 Debug 全量 XCTest 662/662、冒烟 75/75，程序化点击真实状态栏按钮打开菜单成功，空闲第 3 样本进程 CPU 为 0.0305%。首轮插件超时偶发失败在单跑和全量复跑中通过。真人多屏锚点、IME 实际组字、VoiceOver、系统降低透明度切换和真实发送共享内容未执行。
- 本次增量可用 `git apply -R .build/island-weft-verification/island-weft.patch` 回滚。补丁从接手时的工作树快照生成。

### 2026-12-10 · 织枢业务界面统一使用青玉组件

- 关联 `CORE-01/02`、`DESK-01/02`、`CAP-P2-05`、`A11Y-01` 与 `ADR-008/015`，覆盖 `TC-CORE-01/02`、`TC-DESK-01`、`TC-CAP-04` 和 `TC-A11Y-01` 的部分行为。主要改动是 `JadeModal`、`JadeFileDialog`、`JadeWindowControls` 和 `JadeMenuPresenter`，接入主窗、设置、素材窗、组件图鉴及截图、剪贴板、织台、织流、工具箱各入口。
- 23 个文件入口共用青玉对话框，保留单选和多选、类型筛选、目录创建、扩展名和覆盖确认。同步文件窗的后台结果通过主 RunLoop 的 `.default`、`.modalPanel` 和 `.eventTracking` 模式回传。文件 URL 继续经过调用方原有路径验证，权限由 macOS Files and Folders 决定，外部文件只在授权选择或确认覆盖时交给既有调用方处理。
- 25 处 SwiftUI Sheet 迁移到青玉面板。AppKit `beginSheet/endSheet` 管理窗口模态与焦点。切换温保留标签页时清理旧弹窗，Esc 只处理当前层，已有安全取消焦点和忙碌锁继续有效。主窗、设置和素材窗的青玉按钮调用公开 `NSWindow` 方法，随现有窗口动画布局。
- 织枢与已固定插件的状态项通过公开 `NSStatusItem` 承载，展开使用青玉菜单。菜单打开时才要键盘焦点及外部点击监听，雾隐或注销插件时立刻撤菜单并作废旧命令。实际系统应用菜单栏、macOS 授权提示、金纬和系统 Quick Look 沿用现有路径。
- 截图翻译窗使用 `LanguageAvailability` 和 `TranslationSession(installedSource:target:)`。选择语言后只调用已经安装的端侧模型，缺语言包时从语言设置安装。切换素材或启用雾隐会撤翻译窗并丢弃过期结果。
- Mac16,8（M4 Pro），macOS 27.2.1，Xcode 27.2。工程门禁 42 条零违规，`swift build` 零警告，`swift test` 68/68。增量 Debug 原生验证与隔离媒体用例合并后 XCTest 656/656，原生冒烟 74/74。新增测试覆盖文件选择策略、覆盖确认与符号链接、面板关闭和失焦、窗口辅助功能动作。真人 VoiceOver、系统降低透明度切换、受保护目录首次授权和全屏桌面动作未执行。
- 本次增量用 `git apply -R .build/jade-controls-verification/jade-controls.patch` 回滚。回滚基线与上轮源文件 SHA-256 核对，保留接手时工作树改动。

### 2026-12-10 · 截图与录屏窗口、光标和历史录像剪辑

- 关联 `CAP-01/02`、`CAP-P1-02/04/05` 与 `CAP-P3-04`。覆盖 `TC-CAP-01/03`、`TC-A11Y-01` 和 `CMT-02..05/07/08/21` 的部分行为。主要改动在 CapturePlugin、共享标注画布、`JadeUtilityWindow`、`NativeJadeGlass` 与截图的 App 组合根。
- 无标题栏的标注与权限面板仍需可成为 key window。关闭按钮走既有的窗口回调，程序关闭先抑制用户取消回调。标注工具的顺序、样式与历史/变换操作复用工作台组件。
- `NSTrackingArea.activeAlways` 下要在进入、移动和拖动时主动解析光标，并用窗口的 cursor rect 兜底。选区八柄的方向随共享拖动状态跨屏保持，离开遮罩后交还光标。倒计时用带代次的单调时钟截止时间，取消后先收 HUD 再结束任务，完成时先收 HUD 再冻结屏幕。
- 录屏 HUD 的青玉 Tooltip 需要 `acceptsMouseMovedEvents`。按键气泡依旧由用户主动启用。其他 App 的按键回显由现有 macOS 辅助功能授权决定，安全输入和普通打字受过滤。快捷键 Tooltip 显示当前注册值；气泡像素和跨应用事件投递应各自验证。
- 历史 MP4 按截图归属和素材 ID 查受管文件，避免误剪最近一次录制。AVPlayer 只在工作台可见且有播放动作时观察进度。温保留 Tab 切走、窗口失焦或雾隐撤掉视图时暂停。导出用公开 AVFoundation API 生成独立 MP4，经既有截图和剪贴板历史通路发布。原件只读、离线处理，临时导出目录用 `0700` 并在结束后清理。GIF 沿用快录区的首尾裁剪。
- 共扫 292 个生产 Swift 源文件。截图内的系统文件面板、Quick Look、系统翻译和承载青玉 `ConfirmSheet` 的系统 Sheet 仍可见。全仓另有标准窗口控制、系统菜单和金纬两处按门禁豁免的输入视图。删除截图确认默认聚焦「取消」。
- Mac16,8（M4 Pro），macOS 27.2.1，Xcode 27.2。工程门禁 42 条零违规，`swift build` 零警告，`swift test` 65/65，截图专项 XCTest 9/9，原生冒烟 74/74。全量 XCTest 首轮 649/649，文案调整后复跑 648/649，金纬风刷邻卡用例单跑 1/1 通过。合成素材桌面检查覆盖轻量标注窗口开关、倒计时显示与取消，以及视频首尾拖动、方向键与辅助功能调整、播放在裁剪终点停止。跨应用实录、双屏指针、VoiceOver 和切换系统降低透明度的端到端验收未执行。
- 回滚命令为 `git apply -R .build/capture-ui-validation/capture-ui.patch`。补丁仅包含本次增量，保留原有工作树修改。

### 2026-12-09 · ADR-029「灵枢悟空 · 一棒万象 · 幻耙敛宝」Swift 6 原生落地并与 Fluid Motion v2 合流

- **关联需求/规格**：`ADR-029`、`WEAVE_ISLAND_SPEC.md §10`、`ISL-01..06`、`SIG-02`、`SIG-05`、`MOT-01..07`、`BKD-01/02/12`、`TST-01/02`、`L10N-01..03`。
- **核心交付**：
  1. **偏好与预设（`WeavePluginKit`）**：[IslandPreferences.swift](WeavePivot/WeavePluginKit/IslandPreferences.swift) 新增 `IslandCompanionMode`（`.wukong` / `.goldenZen` / `.classic`）与 `IslandCompanionLiveliness`（`.serene` / `.lively` / `.playful`），支持旧 JSON 零迁移向后兼容解码与三套场景预设映射。
  2. **零 UI 物理与四层状态投影内核（`WeaveKernelCore`）**：新增 [WukongIslandModels.swift](WeavePivot/WeaveKernel/Utilities/WukongIslandModels.swift)，实现单棒守恒 `WukongStateProjector`（如意针/迎客耙/驻波音弦/金纬横梁/九齿钉耙/定海立柱 + 筋斗云 + 1~3 毫毛分身 + 10 态眼神气质）、120Hz 子步半隐式欧拉弹簧 `WukongSpring1D`、球面 Rodrigues 眼动领先 + `64%` 头部滞后跟随 `WukongSphericalGaze`、帧率无关折返摇晃检测 `WukongTurningPointShakeDetector`、非抢焦三连戳升级 `WukongPokeTracker`、体积守恒液态吞咽 `WukongLiquidSwallowSpec`、五拍武术感九齿钉耙运动学 `WukongRakeFlightSpec`（含 IEEE-754 负零 `NaN` 钳制防护）及金纬悬链铅垂角模型 `WukongWeftPendulumBank`。
  3. **StageHosts 渲染、交互接线与 Fluid Motion v2（`a808bcd`）融合**：新增 [IslandWukongStageOverlay.swift](WeavePivot/WeaveKernel/StageHosts/IslandWukongStageOverlay.swift)（按需 `NSView.displayLink` + 弱代理 + `isolated deinit`，收敛立即 `invalidate()` 零空转休眠，纳入 `MOT-07` 自休眠物理白名单）；升级 [ReturnFlightOverlay.swift](WeavePivot/WeaveKernel/StageHosts/ReturnFlightOverlay.swift) 支持跨屏 3D 九齿钉耙五拍钩拽收宝（`.classic` 保留 `0.32s` `ReturnFlightSpec`）；在 [WeaveWeftView.swift](WeavePivot/WeaveKernel/StageHosts/WeaveWeftView.swift) 紧边界同步 `Canvas`（零 `.blur`/`.mask`）内融合朱红乌金箍纹如意金箍棒与双端金箍铜套，并将 `180ms` 去重、`28%` 邻卡风刷耦合直接汇入 120Hz 自休眠 [WeftPendulumPhysics.swift](WeavePivot/WeaveKernel/StageHosts/WeftPendulumPhysics.swift) 与 `WeftPendulumSwayModifier`；在 [IslandSettingsView.swift](WeavePivot/App/Settings/IslandSettingsView.swift) 与 [Settings.xcstrings](WeavePivot/Resources/Settings.xcstrings) 补齐限宽分段控件与中英双语词条。
  4. **单测与门禁验证（Apple M4 Pro · macOS `27.2.1`）**：新增 [WukongIslandPhysicsTests.swift](Tests/Core/WukongIslandPhysicsTests.swift)（6 项）与 [IslandStageTests+WukongAndRake.swift](Tests/Unit/IslandStageTests+WukongAndRake.swift)（3 项），与远程 `a808bcd` 合流后 42 条全栈门禁 **0 违规**（340 Swift 文件）、`size-audit --strict` **0 错误**、`swift build && swift test` **63/63 通过**、`verify-app.py --incremental --smoke-trials 1` **Smoke + 636/636 XCTest 全绿**，并已重编启动 Release `.build/WeavePivot.app`。
- **回滚**：未提交前对本次改动文件执行 `git checkout --` 并移除新增未追踪文件；提交后使用 `git revert`。

### 2026-12-08 ～ 12-09 · Fluid Interface Continuity 动效体系重构与 Wave 1+2 发版加固（`feat/fluid-motion-v2` / `MOT-01..07`）

- **目标与改动范围**：
  1. **单一真源 Perceptual Spring 令牌（`MOT-06`）**：以「灵动轻弹」参数画像将 `JadeMotion`、`WeaveMotion`、`IslandMotion` 全部统一为 `Spring(duration:bounce:)`，全链路响应 `MotionRhythm`（`.spring`/`.snappy`/`.reduced`）与 `accessibilityReduceMotion`，并新增 `resolveSpring(_:reduceMotion:initialVelocity:rhythm:)` 支持 C¹ 初速度注入。
  2. **手势物理与 C¹ 连续性（Fork B = B2）**：新增零 UI `MotionVelocityTracker`（55 ms 滑动窗、35 ms 停顿归零、≤20 ms 抬手抖动滤波、Apple 减速度投射、`[-14, 14]` 归一化弹簧初速度）；为 `IslandSwipeCompartmentRecognizer` 与 `IslandStageView` 新增 120Hz `IslandSwipeScrubModifier` 跟手滑动与速度投射；为 `IslandVerticalPullRecognizer` 与 `IslandStageHost` 接入下拉/上推速度投射及 `interpolatingSpring` C¹ 速度交接。
  3. **跨引擎 AppKit 浮窗桥接（Fork A = A2，`MOT-07`）**：新增 `JadeFloatingSurfaceCarrier`（静态阴影留白 `NSPanel` + SwiftUI `JadeFloatingSurfaceContainer` + `completionCriteria: .logicallyComplete` + `generation` 防竞态令牌），迁移 `JadePopover`、`JadeMenu`、`JadeToastPresenter`、`JadeTooltip`、`WeaveWeftZoomPanel` 及 `WeaveWeftHost` 退场（彻底消除 `NSAnimationContext.runAnimationGroup` 淡入与 `asyncAfter` 退场时序）。
  4. **金纬自休眠 120Hz 2D 钟摆与去离屏化**：新增零 UI `WeftPendulumSolver`（`WeaveKernelCore`）+ 单共享自休眠 `CADisplayLink` 驱动 `WeftPendulumPhysics`（`isolated deinit`、静止立即 `invalidate` 0% 空转 CPU、Reduce Motion 直通）+ `WeftPendulumSwayModifier`；`GoldenWeftCordView` 改为紧边界（~48 pt 高）同步矢量 `Canvas`（消除全屏 `.blur(radius:)` + `.mask`）；`WeftArtifactBodyView` 改为静态常量阴影；`WeaveWeftView` 抽取 `WeftRevealOffsetModifier` 隔离 `isRevealed`；`NotchIslandShape` 按 ADR-015 分层接入 `GlassEffectContainer` + `glassEffectID`；`ShellHubView` 通过 `ShellWarmTabSlot`（`Equatable` 隔离）温保留全部已访问 Tab。
  5. **标准升级与自动化门禁（40 → 42 规则）**：重写 `docs/design/MOTION_STANDARD.md` 至 V2.0，同步 `DESIGN_SYSTEM.md` §7 与 `WEAVE_ISLAND_SPEC.md`；在 `scripts/check-engineering-standards.py` 与 `Tests/Unit/PluginContractsAndSettingsTests.swift` 同步新增 `MOT-06` 与 `MOT-07`；新增 `Tests/Core/FluidMotionContinuityTests.swift`（10 项）与 `Tests/Unit/FluidMotionStageTests.swift`（21 项）。
  6. **零快照纯 GPU Render Server 性能百倍重构（Theme Switch 135× / Portal Open 122× / Warm Tab 3,260×）**：
     - `JadeMotion.makeCASpringAnimation` 精确 WWDC23 闭式弹簧转换（`mass = 1`, `stiffness = (2π/T)²`, `damping = 4π(1-b)/T`），全链路在 WindowServer GPU 120 Hz 执行；
     - `JadeWindowThemeTransitionCoordinator` 改用零快照纯 `CALayer` 子层与预解码 `BGRA8888` 背景图；
     - `JadeWindowPortalCoordinator` + `JadePortalHostingContainerController` + 零快照纯 `CALayer` 飞渡桥 `PortalFlightBridgePanel` 恢复并保留高帧率类 iPhone 跨窗打开/关闭缩放效果（配合 `ShellWindow`/`AssetImageWindow` 永久 `isOpaque = false` 与无自旋 `performClose(_:)`）；
     - 新增纯 GPU AppKit 温保留翻页容器 `JadeWarmTabDeck`（独立 `NSHostingView` + 纯 `CALayer` 舞台 + `zPosition`/`opacity` 零 `isHidden` 回收 + 非 `@Observable` 回调句柄 `@Environment(\.jadeWarmTabActivity)` / `.onJadeWarmTabActiveChange` + `hitTest`/`performKeyEquivalent`/`accessibilityChildren` 隔离 + 离屏 3 秒自动 `evictInactiveSlots()`）；
     - 顶栏三按钮（雾幕 / 场景织席 / 主题色）与悬浮浮窗零吞点重构：`JadeCalloutShadowPadding` 非对称零重叠留白、`JadeFloatingStageView`、`JadePopoverPresenter` 6 槽热缓存 LRU、常规窗口零 `addGlobalMonitorForEvents` Mach IPC、`IslandObsidianSurface` 纯 GPU `shape.fill(Color.black)`。
  7. **发版前全局代码与性能审计 Wave 1 + Wave 2 全量加固（2026-12-09）**：
     - **Release 体积与链接器优化**：关闭 Release `ENABLE_CODE_COVERAGE` / `CLANG_ENABLE_CODE_COVERAGE`，启用 `DEAD_CODE_STRIPPING = YES`、`DEPLOYMENT_POSTPROCESSING = YES`、`STRIP_INSTALLED_PRODUCT = YES`（`non-global`），Release 主二进制体积由 `73 MB` 降至 `24 MB`（`-67%`，整包 `29 MB`）；版本号经 `wp.py version --set 0.1.1 --bump-build` 升至 `0.1.1`（`build 102`）；
     - **并发安全与非破坏性写盘**：`SettingsStore` 加代次锁根除 `updateAsyncPersist` 乱序覆盖；`ToolboxPhase3Services` 导出改用临时中转文件 + `replaceItemAt`；`ThumbnailService` 直接槽位交接消除 actor reentrancy 超发；`FlowPlugin.startEventObservation` 改为先同步订阅 `bus.events()` 再起消费 `Task` 根除激活后首个 `.mistShieldChanged` 竞态漏收；`PointerSampler` 闲置 2 拍即停 8 Hz 轮询改被动鼠标唤醒（0 Hz 静息）且按键未按下跳过拖拽剪贴板 IPC；`JadeWallpaper` 与 `JadeFileIconCache` 统一有界 `NSCache` 淘汰与 `NSImage(size:flipped:drawingHandler:)`；
     - **120 Hz 去离屏与主线程零阻塞**：`NotchIslandShape` 去除 `.mask`/`.blur` 离屏通道、`IslandCursorSpecularLeaf` 叶隔离、`WeaveWeftView` 补齐水平视口裁剪 + `itemsOrderGeneration`、`JadeSurfaces` 固定阴影半径并移除 `NSWorkspace` 同步对比度查询、`JadeSegmentedControl` 改纯 GPU `.offset(x:)` 滑块、`PrivacyPermissionsSettingsView` 后台异步探测 TCC、`ClipboardStore` 缓存分组与索引、`ToolboxHubView` 缓存建议 + `LazyVStack` + `ImageIO` 异步读头尺寸、`FlowHubView` 异步文件导入导出、`CalendarPlugin` 静态复用 `NSDataDetector`、`SQLiteAssetRepository` 新增 `idx_assets_scopes_order` 复合索引；
     - **安全 hygiene 与规模治理**：清理 `docs/` 历史本机路径并将 `docs/**/*.md` 与 `HANDOFF.MD` 纳入 `SEC-01` 门禁，统一反向域名 `com.willxue.pw.weavepivot.*`，拆分 `JadeContextMenu.swift` 保持 `JadeMenu.swift` < 1500 行，清理未追踪临时 `poc/fluid-motion-lab/`。
- **实测验收（Apple M4 Pro · macOS `27.2.1` · Build `26B131`）**：
  - 42 条全栈门禁 0 违规（336 Swift 文件 + `project.pbxproj` + `.xcstrings` + `docs/` + `HANDOFF.MD`）、`size-audit --strict` 0 错误 0 警告、`swift build && swift test` 0 警告 57/57 通过、`xcodebuild test` 全量 626/626 通过（含 `FluidMotionStageTests` 21/21）、Debug `--smoke` 74/74 通过（空转 CPU `0.02%`）、`--motion-bench` `04b-shell-tab-warm` `0.65 ms`（`over2=0`, P95 `6.33 ms`）/`09b-settings-tab-warm` `110.99 ms`（切 Tab 均耗时 `0.12 ms`）、Release `.build/WeavePivot.app` 实机常驻 `footprint = 96 MB` / 空转 CPU `0.0%`。

### 2026-12-08 · P0 CI/Release 构建速度纯软件优化（6 遍串行冷编 → 并行 + 去重 + 缓存 + 路径分流）

- **诊断基线**：`WeavePivot CI` 成功运行 `48029944461`（`macos-26` 3 vCPU）耗时 **33m 49s（2,029s）**，根因是单次运行把 14 个 SwiftPM 模块从头串行编译了 6 遍（SwiftPM Debug 135s + Release 275s + `AppDerivedData` 236s + 独立 `TestDerivedData` 重编 ~250s + Universal `arm64+x86_64` Release 672s），且 `codex/**` PR 双重触发。
- **改动清单**：
  1. [scripts/verify-app.py](scripts/verify-app.py)：调整为 `build` → 纯净签名/权限/`--smoke`/`--negative-control` → 默认计划复用 `AppDerivedData` 仅编译 `WeavePivotTests` 与运行 XCTest（`coverage`/`tsan` 仍保持独立 `TestDerivedData`），新增 `--derived-data`，启用 `COMPILER_INDEX_STORE_ENABLE=NO`，移除 `clean_derived_data` 后多余的 `xcodebuild clean`。
  2. [scripts/wp.py](scripts/wp.py) & [scripts/wp_lib/packaging.py](scripts/wp_lib/packaging.py)：`wp.py verify` 新增 `--skip-stage1` 与 `--debug-only`，并将 clean Release SwiftPM 隔离至 `spm-scratch-release` 以保持 `spm-scratch` 为精简 Debug 缓存；`packaging.py` 启用 `COMPILER_INDEX_STORE_ENABLE=NO` 并去除冗余 `clean` 动作。
  3. [.github/workflows/ci.yml](.github/workflows/ci.yml)：取消 `push.branches: ["codex/**"]` 双重触发；在 Ubuntu 阶段新增纯 `git diff` 路径分流（纯文档/元数据变更跳过 macOS Job，约 13s 完成）；将 macOS 拆分为并行 Job（`swiftpm-dag-and-core-tests` || `xcode-build-test-smoke` || `universal-release-gate`）；PR 走官方 `actions/cache@v4`（含工具链版本哈希 Key）增量构建并跳过 11.2m Universal Release，`main` 合并与手动触发维持全量 clean 0-warning 终审。
  4. [.github/workflows/release.yml](.github/workflows/release.yml)：将 `verify-swiftpm`、`verify-xcode`、`package-release` 拆为 3 个并行 `macos-26` Job，全部绿灯后由轻量 `publish-release`（`ubuntu-latest`）下载产物并发布 Release（保持 100% clean 发版门禁）。
- **本机验证（Mac16,8 Apple M4 Pro · macOS `27.2.1` · Xcode `27.2` · Swift `6.4.2`）**：YAML 语法通过、40 条工程规范与自测 0 违规、`wp.py --self-test` 11/11、`wp.py size-audit --strict` 0 错误、`wp.py verify --quick --skip-stage1` 47/47（增量构建 5.96s）、clean 统一 `verify-app.py --isolate-media-tests --smoke-trials 1` 通过（0 Swift 警告、`-swift-version 6`、74/74 Smoke、596/596 XCTest，耗时 207.3s），随后 `--incremental --skip-tests` 验证权限自动恢复干净并通过 Smoke（24.1s，增量构建约 2s）。云端 `macos-26` 实际耗时待推送 PR/分支后实测确认。
- **回滚**：未提交可用 `git checkout -- .github/workflows/ci.yml .github/workflows/release.yml scripts/verify-app.py scripts/wp.py scripts/wp_lib/packaging.py HANDOFF.MD`；提交后用 `git revert`。

### 2026-12-08 · GitHub CI 的 GIF 恢复与工具箱转码超时

- `c366a75` 的 [分支](https://github.com/primordialweave/WeavePivot/actions/runs/48001218080) 和 [草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48001228590) 均执行 596 项，594 项通过，0 项跳过。主测试进程中的 `testQuickRecorderLatePreResumeFrameCannotReplaceOverlayBackground` 和 `testMediaTranscodeSynthesizedVideoToMP4GIFAndM4AAudio` 各达到 120 秒上限，XCTest 随后重启。原先独立的 MP4、GIF、Vision 五项全通过。两轮的原生 Smoke 与 Universal 验收均被前置测试失败阻断。先比对合并后的 `test-summary.json` 和每组日志，再判断具体挂点。
- `CAP-01`、`CAP-P3-04` 与 `TBX-P3-01` 的这两项回归复用同一份测试构建，各在单独的 XCTest 进程执行，继续接受完整计数与失败门禁。GIF 测试以帧回调同步暂停边界和恢复后的叠加帧，保留输出像素断言。转码夹具以软件 H.264 生成合成源文件，并在写入准备超时或写入失败时报告阶段，继续实际验证 MP4、GIF 和 M4A 输出。改动范围为测试与验证脚本，使用公开 AVFoundation／VideoToolbox API。
- 本机 Mac16,8（Apple M4 Pro、macOS 27.2.1、Xcode 27.2）两个聚焦用例均通过。GIF 恢复用例在 `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1` 的独立 XCTest 进程连续通过 10 次。至少核对下一轮 hosted CI 的全量 XCTest、Smoke 和 Universal 三项结束状态。日志只能定位到 XCTest 用例，底层调用的阻塞点尚未确认。提交后的回滚使用 `git revert`。
- `13d6b23` 的 [分支](https://github.com/primordialweave/WeavePivot/actions/runs/48006330390) 和 [草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48006336136) 均执行 596 项，595 项通过，0 项跳过。恢复背景和转码两个用例各自在独立进程中通过。主进程的 GIF 源帧时序用例在两轮达到 120 秒上限，静止录屏用例在 XCTest 重启后才执行并通过。CI 因此将驱动真实录屏管线的其余用例也放进独立的 MP4、GIF 时序和 GIF 叠加层进程，复用同一次测试构建。验证务必记录合并结果的总数、失败数和跳过数。
- `c091c8f` 的 [草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48010017293) 在 macOS 26.7.2 / Xcode 26.6 通过 596/596 项 XCTest，随后两个织岛 Smoke 断言失败。即时搜索现在等待实际防抖任务完成再核对合并顺序。下拉 Smoke 按系统「减少动态效果」验证拉伸反馈，并保留金纬让位及全部状态过渡断言。新日志在失败时记录各检查的布尔值，便于识别具体阶段。关联 `ADR-021/025` 和 `ISL-02`。
- `2bf7837` 的 [分支](https://github.com/primordialweave/WeavePivot/actions/runs/48013471436) 通过 XCTest 与原生 Smoke。[同提交的草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48013480884) 的静止 MP4 用例在关闭叠加层后的两次采样之间多出一帧。清除已写入的叠加层需要成功写入一帧干净画面，编码器背压会推迟该帧。改用 `AVAssetReader` 验证关闭与录制结束之间只有一次干净画面，并继续验证录制时长、帧时间单调递增、快捷键叠加层和音轨对齐。该测试继续覆盖 `CAP-P3-04` 的部分自动化行为，对应手动计划 `CMT-21`。
- `2b48141` 的[草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48017732584) 在 47 项 SwiftPM 测试中仅日志脱敏增长比例断言失败。32,760 字节样本测得 53.54 毫秒，超过相邻样本推算的 32.85 毫秒阈值，低于 150 毫秒绝对上限。同步脱敏调用改用 Darwin 当前线程 CPU 时间采样，避免把 Runner 调度等待计入相邻档位。保留原有夹具、三档数据量、绝对与相对阈值、上下文和脱敏断言。关联 `DATA-01` 与 `TC-SEC-01` 的部分日志回归。
- `92b58ab` 的[草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48022821309) 通过 SwiftPM，主进程 585/585 项通过。MP4 用例仍会在主线程提交清除请求与录制队列处理该请求之间写入一次带波纹的帧，时间戳落在请求之后。回归用例按解码后的顺序校验波纹出现、停止前写入干净画面、清除后停止补帧。请求提交时间与队列实际处理时间须分开考虑。

### 2026-12-08 · macOS 26 Runner 剩余三项采集超时与活翼并发测试

- 第一批修复 `0d68734` 后，[草稿 PR 运行](https://github.com/primordialweave/WeavePivot/actions/runs/47975331457) 为 593/596，[分支运行](https://github.com/primordialweave/WeavePivot/actions/runs/47975213255) 为 592/596。两轮均在窗口恢复、暂停时结束 MP4、GIF 首尾裁剪各达到 120 秒上限。活翼并发断言仅在分支运行失败。以后对照相同提交的两轮 `test-summary.json` 和 `tests.log`，用 `exceeded execution time allowance` 定位超时项。
- 关联 `CORE-01`、`CAP-01`、`CAP-P3-04`、`ADR-025/027`，覆盖 `TC-CORE-01` 与 `TC-CAP-01` 的部分行为。窗口生命周期用真实 AppKit 窗口和最小内容验证隐藏与恢复，保留雾隐关闭素材窗口及关闭设置后禁止复活的断言。MP4 用例通过 AVFoundation/VideoToolbox 的公开编码设置选择软件编码，读取产物核对时长，应用正常录制沿用系统的默认编码器选择。GIF 裁剪的同步 ImageIO 工作交给 Dispatch 队列，回归校验 8 帧裁成 4 帧及原生 GIF 剪贴板字节。活翼测试用同步点要求两个健康微件同时开始，超时结果先于取消请求提交，避免取消后的插件结果抢占超时。
- 本机 Mac16,8 / Apple M4 Pro、macOS 27.2.1、Xcode 27.2，四个集中运行的 XCTest 全过，`swift build` 与 `swift test`（47/47）通过。以草稿 PR 当前提交的完整 macOS CI 核对 Runner、原生 Smoke 和 Universal Release。真人录屏、VoiceOver 及降低透明度组合为未执行。改动只使用公开 AppKit / AVFoundation / VideoToolbox / Dispatch API 和合成测试数据，未引入权限、联网或数据策略变更。开工差异备份为 `.build/ci-fix/resume-20261208/start.patch`，提交后的回滚使用 `git revert`。
- `094990e` 的 [PR](https://github.com/primordialweave/WeavePivot/actions/runs/47991521708) 和 [分支](https://github.com/primordialweave/WeavePivot/actions/runs/47991516042) 都通过窗口恢复与活翼用例，录制收尾和 GIF 裁剪仍超时。[专项采集套件](https://github.com/primordialweave/WeavePivot/actions/runs/47994493526) 复现两项超时，[新 XCTest 进程](https://github.com/primordialweave/WeavePivot/actions/runs/47996136682) 中分别耗时 1.231 秒和 0.051 秒。`48c2d23` 的 [PR](https://github.com/primordialweave/WeavePivot/actions/runs/47997360478) 和 [分支](https://github.com/primordialweave/WeavePivot/actions/runs/47997353254) 又出现 GIF 帧上限和 Vision 条码往返测试超时，分支还出现录制恢复帧断言失败。CI 和 Release 的 `--isolate-media-tests` 以同一份构建产物分组运行 MP4、GIF 和 Vision 共五个集成用例，核验每组实际执行数量并合并结果包。恢复录制的测试用写入器回调同步帧边界，底层框架阻塞点仍待确认。
- 后续固定剪贴板切换任务对启动临时仓库的所有权。在清理拖拽暂存目录期间，冷启动可能完成仓库替换，剪贴板切换任务须使用暂停前捕获的所有权决定是否关库，以免在织台迁移前关闭共享仓库。雾隐预览测试直接触发该实例的悬停计时器，覆盖真实预览窗口的打开和关闭。两个回归各连续通过 10 次。

### 2026-12-08 · CI 卡住修复：JSC 管道、确定性单测与实时验证日志

- **关联需求/用例**：`ADR-006/016/026/027`、`CORE-01`、`CAP-01/02`、`A11Y-01`、`TC-CORE-01`、`TC-CAP-04`、`TC-A11Y-02`；保留原 CI 的九个失败 XCTest 方法名。开工快照在 `.build/ci-fix/snapshot/`（原会话）与 `.build/ci-fix/continuation-20261208-103043/`（接续会话），既有两段诊断完整保留。
- **已复现的实际问题**：普通本机聚焦九项全部通过，不能证明 CI 正常。直接以 `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 xcrun xctest -XCTest WeavePivotTests.PluginNetworkAndSecretTests/testJSCWorkerHostMediatedFetchAndSecretInjectionOffline .build/verify-app/TestDerivedData/Build/Products/Debug/WeavePivotTests.xctest` 限制协作线程池后，修复前复现 `activate` 4 秒超时（总计 5.606 秒）。仅给外层 `xcodebuild` 设置该环境变量不会保证变量传入测试进程，不可把该种通过当作严格线程池证据。
- **JSC 修复**：`JSCWorkerProcessClient` 不再用 `Task.detached` 执行阻塞 `availableData`；改由专用 Dispatch 队列读公开 POSIX 管道，读取方独占 FD 的读取/关闭，进程终止后从 EOF 退出，避免跨线程关闭触发不可捕获 `NSFileHandleOperationException`。`AsyncStream` 最多缓存 1024 个 16 KiB 块，保留单帧 16 MiB、stderr 16 KiB 与 host RPC 8 并发限制；代次 UUID 拒绝旧 stdout/EOF/host reply 污染重启进程，取消绑定请求 ID。修复后同一严格线程池用例 0.145 秒通过，另新增同一 client 超时/取消后立即重启的真实子进程回归。
- **测试夹具修复**：金纬动效断言必须遵守系统 Reduce Motion；侧栏高度以 AppKit 限制后的实际窗口高度计算。截图流程测试注入合成脱敏候选，验证真实脱敏渲染/装裱/PDF/落库；元数据回调测试注入合成分析并等待 XCTest expectation，避免依赖真实 OCR 冷启动在 1 秒内完成。默认生产路径仍使用原 Vision 引擎。线程采样 `.build/ci-fix/strict-seven.sample.txt` 显示真实 Vision 调用阻塞在 `VNImageRequestHandler` 内；不能把合成分析通过写成 Vision/VM 推理验收通过。
- **日志与 CI 修复**：共享 `run_streaming` 逐行 flush，`verify-app.py` 在输出及落盘前脱敏；失败后仍提取 `test-summary.json`，保留原失败退出码。两套 workflow 的证据上传改为 `always()`。XCTest 单测上限显式为 120 秒（原默认为 600 秒）；健康用例本地最长约 20.4 秒、原 CI 健康用例最长约 15.9 秒，失败不会因缩短上限被忽略。
- **当前本地验证**：Mac16,8 / Apple M4 Pro、macOS 27.2.1、Xcode 27.2、Swift 6.4.2；40 条门禁与自测 0 违规，`swift build` + `swift test` 47/47，`verify-app.py --incremental --smoke-trials 1 --evidence-dir .build/ci-fix/evidence` 原生 XCTest **596/596**、Smoke **74/74**、签名/Worker 沙盒及负向对照通过，Swift 警告 0。该运行复用 DerivedData，**不代表全量 clean 警告审计**。`wp.py --self-test` 11 组通过（含子进程退出前脱敏日志已落盘），另通过模拟 `xcodebuild exit 65` 验证失败摘要留存。详细日志位于 `.build/ci-fix/`。
- **公开 API、权限与数据**：仅用 `Process`、`Pipe`、`DispatchQueue`、POSIX `read`、`AsyncStream`、原 XCTest/AppKit API，无新增依赖、联网、TCC 权限或持久化策略；仅使用合成图像、临时仓库与命名剪贴板。无障碍仅完成相关自动化回归，真人 VoiceOver、完整系统外观矩阵、macOS 26 VM 修复后 CI 与 Release 公证分发仍须单独记录实际结果。
- **回滚**：未提交时，先保存当前改动，再以 `.build/ci-fix/continuation-20261208-103043/start.patch` 为基线仅撤回本轮 14 个代码/测试/workflow 文件；不要覆盖开工前的 `HANDOFF.MD` 诊断。提交后对本轮修复提交执行 `git revert <commit>`。

### 2026-12-08 · GitHub Actions macOS Runner “卡住”排查

- **现象与证据**：最近的 CI/Release run（commit `9f67350`）均已结束，没有活动中的 run。两个 CI job 被取消时 `runner_id=0` 且 `steps=[]`，GitHub annotation 为“Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times”，说明它们停在 `macos-26` arm64 Runner 分配/排队阶段，尚未执行任何脚本。Release job 成功拿到 Runner：SwiftPM 47 项测试在 5.436 秒内通过（含 Debug/Release 构建的整步耗时 7 分 46 秒），随后 `scripts/verify-app.py` 的 `xcodebuild clean test` 从北京时间 12 月 7 日 23:01:38 到 23:32:25 没有新的 Actions 日志（约 30 分 46 秒；该命令包含测试目标重新编译，不能确定已开始执行单测），最终 annotation 明确为“the run was canceled by @xuewill”；没有证据表明 GitHub 自动超时或测试已失败。
- **根因边界**：`scripts/verify-app.py:126-135` 使用 `subprocess.run(..., stdout=PIPE)`，只有子进程退出后才把 `tests.log` 写入证据目录并打印摘要；因此测试编译/执行期间 Actions 页面天然静默。取消还会跳过现有 `if: failure()` 证据上传步骤，导致该次运行没有可供定位的 `tests.log` artifact。现有本机证据显示同一套 595 项 XCTest 可在约 95 秒完成，但不能据此证明 macOS 26 Runner 上不存在单测或服务挂起。
- **下次复现要求**：保留运行，不要先手动取消；观察 `macos-26` job 是否仍为 `runner_id=0`（排队容量问题）或已进入 `Run Native...`（测试/编译问题）。进入测试阶段后应先改进 `verify-app.py` 为逐行流式输出并实时落盘，同时将验证证据上传条件改为 `always()`；在获得完整 `tests.log` 前不要把“卡住”归因到某个测试。当前未修改 workflow 或测试行为。
- **影响/限制**：本次排查没有执行新的 macOS/Xcode 构建或 GitHub rerun；因此未宣称 CI 已修复，下一次运行仍可能受 GitHub `macos-26` arm64 容量影响。

### 2026-12-08 · CI 重跑自然失败后的 XCTest 耗时与失败定位（run 47845453182 / attempt 2）

- **运行结果**：本次重跑已获得真实 `macos-26` arm64 Runner（macOS `26.7.2`、Xcode `26.6`、Swift `6.3.3`、Apple Virtual Machine 1，3 vCPU / 7 GB）；Ubuntu 工程门禁与 SwiftPM 14 模块 Debug/Release 均通过。Debug 原生构建于北京时间 `08:09:06` 成功，独立 `xcodebuild clean test` 于 `08:09:09` 开始，最终在北京时间 `08:58:25` 以 exit `65` 结束。Release 验证因前置测试失败而跳过，失败证据上传成功。
- **“卡住”真实原因**：`xcodebuild clean test` 含编译耗时约 **49 分 15 秒**；测试套件于北京时间 `08:13:59` 开始，测试操作计时 **2651.050 秒（约 44 分 11 秒）**。`tests.log` 记录了 **595 个测试均已启动、586 个明确通过**、XCTest 单测级 `10 minutes` execution allowance、**5 次**因测试超时或测试进程崩溃而自动重启；因此这不是 Runner 排队，也不是应用 Debug 编译卡住。`verify-app.py` 仍使用 `subprocess.run(..., stdout=PIPE)`，直到整个 `xcodebuild` 退出才写 `tests.log`，所以 Actions 页面在测试期间看不到这些进度。
- **失败分类**：最终报告列出 **9 个唯一失败用例**（最终失败列表将天气插件用例列了两次）：
  1. `IslandStageTests.testNonActivatingPanelsEnableMouseMovedAndTooltipActiveAlways`：断言 `0 != 1`；
  2. `JadeDesignSystemAndIconsTests.testFullHeightSidebarRailWrapsTrafficLightsAtMinAndDefaultSizes`：高度 `658.0 != 824.0`；
  3. `PluginNetworkAndSecretTests.testJSCWorkerHostMediatedFetchAndSecretInjectionOffline`：JSC Worker `activate` 4 秒超时；
  4. `PluginNetworkAndSecretTests.testOfficialReferenceWeatherPluginValidatesLoadsAndRunsEndToEndOffline`：断言失败，随后出现 `NSFileHandleOperationException`（`availableData`: file not found），测试进程重启；
  5. `TaskCaptureDeskTests.testCaptureFlowOperatorsSmartRedactGalleryFrameStitchAndMultiPagePDF`：单测执行超过 10 分钟；
  6. `TaskCaptureDeskTests.testCaptureThumbnailsSurviveBackgroundOCRAndWeftPrewarmsNewestTrailingItem`：收到的 metadata ID 为空而非预期素材 ID；
  7. `TaskCaptureDeskTests.testLiveCaptureWindowRestoreUsesWeakRefsAndNeverResurrectsMistClosedOrClosedShellWindows`：单测执行超过 10 分钟；
  8. `TaskCaptureDeskTests.testQuickRecorderFinishingWhilePausedRetainsTheStaticTail`：单测执行超过 10 分钟；
  9. `TaskCaptureDeskTests.testTrimmedRecordingUsesBothHistoriesAndCopiesOriginalGIFBytes`：单测执行超过 10 分钟。
- **证据位置**：本地完整 artifact 解压于 `.build/ci-monitor/47845453182-attempt2/artifact/`（含 `tests.log`、`build.log`、`environment.json`、`adr-007-baseline.json`、`source-sha256.json`）；GitHub artifact 名称为 `weavepivot-verify-evidence`，ID `16120609742`，保留至 `2027-03-07`。原始运行页：[CI run 47845453182](https://github.com/primordialweave/WeavePivot/actions/runs/47845453182)。
- **下一步边界**：不要再用整套 `xcodebuild clean test` 盲目重跑来判断是否“卡住”。修复前应分别聚焦四个超时用例、JSC Worker 管道的读取/关闭路径、两个可能受系统设置/屏幕尺寸影响的 AppKit/窗口几何断言及后台 OCR 回调，再用实时流式日志与 `always()` 证据上传改造验证。日志还出现 VM 不支持 GPU 推理的系统错误，但同类错误也出现在通过用例中，不能直接当作四个超时的共同根因；完整 `.xcresult` 未随 artifact 上传，失败时脚本也未生成 `test-summary.json`。当前只完成诊断与证据留存，**未宣称 CI 已修复**。

### 2026-12-07 · 合并开源许可（GPL-3.0-only）、研发工作流文档化与首个版本发布就绪度审计

- **目标与改动范围**：
  1. **合并远程开源协议提交（`origin/main` `b15e845` / PR #1 → `59cd670`）**：引入 `LICENSE`（`GPL-3.0-only`）、`NOTICE`、`COPYRIGHT.md`、`TRADEMARKS.md`、`ASSET_LICENSE.md`、`CLA.md`、`COMMERCIAL_LICENSE.md`、`CONTRIBUTING.md`、`THIRD_PARTY_NOTICES.md`，并无损合并 `docs/decisions/DECISIONS.md`（保留 `ADR-003`，并将 GPLv3 + 独立品牌保护 + CLA v1.0 决议整合进 `ADR-010`）。
  2. **研发工作流落实到权威文档**：升级 [docs/engineering/GITHUB_WORKFLOW.md](docs/engineering/GITHUB_WORKFLOW.md) 为完整研发/验证/规模治理/开源合规/自动发版手册（覆盖 `scripts/wp.py` 全部 10 个子命令、3 套 Xcode Test Plans、稳定本地 TCC 调试与 Tag 发版闭环），同步更新 [CONTRIBUTING.md](CONTRIBUTING.md)（修正过时的纯文档基线描述并保留全部 CLA/GPLv3 条款）与 `.github/workflows/{ci,release}.yml`（接入 `wp.py size-audit --strict`）。
  3. **重写正式开源版 `README.md`**：精简内部阶段术语，统一呈现产品定位、核心架构、安装与首次运行放行指引、源码构建与验证命令、路线图、诚实自动化验证基线（含明确 Not Run 项）、文档导航及双语 GPL-3.0-only + 品牌/视觉资产治理说明。
  4. **首版发布前置合规项与版本收口**：
     - [scripts/wp_lib/packaging.py](scripts/wp_lib/packaging.py) 新增 `stage_legal_notices()`，在 `.dmg` 根目录与 `.zip` 压缩包中自动随附 `LICENSE`、`NOTICE` 与 `THIRD_PARTY_NOTICES.md`（不破坏 `WeavePivot.app` 签名），并在 `render_release_notes_appendix` 加入 `GPL-3.0-only` 与对应源码 Tag 链接（同步扩充 `wp.py --self-test`）；
     - 同步更新 [WeavePivot/Resources/Settings.xcstrings](WeavePivot/Resources/Settings.xcstrings)（`settings.about.copyright`）、[WeavePivot/Resources/Info.plist](WeavePivot/Resources/Info.plist)（`NSHumanReadableCopyright`）及对应单测断言，准确呈现原作者 `Will (willxue)`、`Primordial Weave` 与 `GPL-3.0-only`；
     - 刷新 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 至真实原生源码基线（0 第三方 SwiftPM/Python/Action 依赖、仅动态链接 Apple SDK + `libsqlite3` + `zlib`、OFL 字体仅转曲未打包），为 [design/assets/manifest.csv](design/assets/manifest.csv) 全部 108 项资产补齐 `rights_holder / license / provenance / replacement_note` 栏位，并在 [ASSET_LICENSE.md](ASSET_LICENSE.md) 明确非官方 GPL 分支替换保留品牌/背景资产的操作指引；
     - 通过 `python3 scripts/wp.py version --set 0.1.0 --bump-build` 将首版版本号定为 `0.1.0`（`build 101`），与 `ADR-005` 诚实对齐。

### 2026-12-07 · 工程化 Phase 4：长期规模与仓库体积治理（资产 HEIC 压缩、5 表 `.xcstrings`、大文件拆分与 `wp.py size-audit`）

- **目标与改动范围**：
  1. **原生 HEIC 背景资产压缩（减负 ~69%）**：将 `WeavePivot/Resources/Assets.xcassets/bg-*.imageset/` 下 12 份不透明 PNG（`9.29 MiB`）无损尺寸转为 `HEIC (q=90)`（`1.08 MiB`），`Assets.xcassets/` 源目录由 `12.0 MiB` 降至 `3.74 MiB`，Universal Release 编译后 `Assets.car` 仅 `3.8 MiB`、`WeavePivot-v1.0.0-universal.dmg` 仅 `42.5 MiB`（零 Swift 业务代码改动）。
  2. **38,604 行 `Localizable.xcstrings` 拆分为 5 份分域 String Catalogs**：按 O(1) 键前缀均衡拆分为 `Localizable`（463 keys / 7,695 行）、`Settings`（518 keys / 8,594 行）、`Plugins`（661 keys / 10,951 行）、`Toolbox`（348 keys / 5,738 行）、`Gallery`（332 keys / 5,650 行），总计 2,322 键 0 重复；更新 `ShellL10n.swift`、`WeavePivot.xcodeproj/project.pbxproj`、`scripts/check-engineering-standards.py`（`L10N-01..03` 全表扫描 + `PRJ-01` `.xcstrings` 资源阶段机检）与 `Tests/Unit/TestResourceCatalogLoader.swift`。
  3. **7 份超 1,500 行生产源码 + 4 份超 4,700 行巨型测试文件精准拆分**：按 `// MARK:` 域边界将 `ToolboxPhase2Services`、`ToolboxDevAndVisualServices`、`GeneralAndAppearanceSettingsViews`、`AssetAndFlowModels`、`ToolboxDocumentWorkbenches`、`CaptureQuickRecorderEngine`、`DeskHubView` 拆为 21 份高内聚文件（全部非白名单生产文件 ≤ 1,500 行），并将 `StorageAndClipboardTests`、`JadeDesignSystemAndIconsTests`、`TaskCaptureDeskTests`、`IslandStageTests` 拆为 18 份分域 `extension` 文件（全部单测文件 ≤ 2,000 行，零 `project.pbxproj` 改动，595 项测试 100% 发现通过）。
  4. **自动化体积治理工具与留存策略**：新增 [scripts/wp_lib/size_audit.py](scripts/wp_lib/size_audit.py) 与 `python3 scripts/wp.py size-audit [--strict] [--json]`（并在 `wp.py --self-test` 增至 10 组离线套件）；在 `docs/engineering/REPOSITORY_STRUCTURE.md` 与 `README.md` 固化源码/测试/词条/资产预算与 `poc/`（`wp.py clean --poc-only`）、`docs/testing/reports/` 留存策略。
- **验证基线（Mac16,8 Apple M4 Pro · macOS `27.2.1` · Xcode `27.2` · Swift `6.4.2`）**：
  - `python3 scripts/wp.py size-audit --strict`：PASSED（0 error，273 生产 / 51 测试 Swift 文件、5 词条表、Assets `3.74 MiB`）；
  - `python3 scripts/wp.py verify --full --smoke-trials 1`：全绿（40 规则 0 违规覆盖 324 Swift + 5 `.xcstrings`、`wp.py --self-test` 10/10、SwiftPM 14 模块 Debug/Release 0 警告、`swift test` 47/47、隔离 XCTest **595 / 595 通过**、原生冒烟 **74 / 74 通过**）；
  - `python3 scripts/wp.py package --dmg` + `sync_jade_catalog.py --check`：Universal Release `BUILD SUCCEEDED`、`Assets.car = 3.8 MiB`、5 份 `.strings` 均编入 `en.lproj` & `zh-Hans.lproj`、DMG `42.5 MiB` CRC32 VALID、213 图标 100% 同步。

### 2026-12-07 · 工程化 Phase 3：14 模块编译期插件隔离、无头 `swift test`、Xcode 同步目录与分层 Test Plans（`60b321a`）

- **目标与改动范围**：
  1. **8 大内置插件升格独立 SwiftPM 目标（14 模块编译期 DAG）**：`Package.swift` 扩展至 6 核心层 + 8 物理隔离内置插件（`WeaveArchiveConvertPlugin` / `WeaveCalendarPlugin` / `WeaveCapturePlugin` / `WeaveClipboardPlugin` / `WeaveDeskPlugin` / `WeaveFlowPlugin` / `WeaveMediaControlPlugin` / `WeaveQuickNotePlugin`），`BKD-03` 零跨插件耦合由 Swift 6 编译器强制担保；显式提升 `App/` 8 文件组合根所需的宿主协调 API 为 `public`，并为 8 个组合根文件与 21 份 `Tests/Unit` 套件补全模块导入。
  2. **无头 `swift test` 核心测试目标**：将 6 份纯核心/设计系统/插件内核测试迁至 `Tests/Core/`（47 项测试）并注册 `WeaveCoreTests` `.testTarget`，`swift test` 约 1 秒内无 Xcode 运行，`wp.py verify --quick` 与 CI 自动接入。
  3. **Xcode 16+ 现代化工程与 3 套独立 Test Plans**：将 `WeavePivot.xcodeproj/project.pbxproj` 重构为 `objectVersion = 77`（体积由 171 KB 精简至 17 KB），采用 4 个 `PBXFileSystemSynchronizedRootGroup`（`App`、`StageHosts`、`WeaveJSCWorker`、`Tests`）与 2 个 `PBXFileSystemSynchronizedBuildFileExceptionSet`（`WeavePivotTests` 排除 `WeavePivotApp.swift`，`WeaveJSCWorker` 排除 `.entitlements`），全部 14 个本地 SwiftPM 产品链接入 `WeavePivot` 与 `WeavePivotTests`（`WeaveJSCWorker` 保持 0 SwiftPM 依赖）；新增 `WeavePivot.xctestplan`（默认）、`WeavePivot-Coverage.xctestplan`、`WeavePivot-TSan.xctestplan` 并接入 `WeavePivot.xcscheme` 与 `verify-app.py`/`wp.py verify --test-plan`。
  4. **门禁与工作流同步**：升级 `scripts/check-engineering-standards.py`（`PRJ-01` 支持 `PBXFileSystemSynchronizedRootGroup` 解析、14 产品同步及 `Package.swift` 兄弟插件依赖禁止，同步自测）、`scripts/verify-app.py`、`scripts/wp.py` 及 `.github/workflows/{ci,release}.yml`。

### 2026-12-07 · 工程化 Phase 2：GitHub 需求/PR 治理模板、Tag 自动发版流水线与版本号统一工具（`8e11f03`）

- **目标与改动范围**：
  1. **GitHub Issues / PR / Release Notes 治理模板**：新增 [.github/ISSUE_TEMPLATE/config.yml](.github/ISSUE_TEMPLATE/config.yml)、[feature_request.yml](.github/ISSUE_TEMPLATE/feature_request.yml)、[bug_report.yml](.github/ISSUE_TEMPLATE/bug_report.yml)、[engineering_task.yml](.github/ISSUE_TEMPLATE/engineering_task.yml)、[.github/pull_request_template.md](.github/pull_request_template.md) 与 [.github/release.yml](.github/release.yml)（按 PR 标签自动归类更新日志）。
  2. **Tag 驱动自动化发版流水线**：新增 [.github/workflows/release.yml](.github/workflows/release.yml)（支持 `vX.Y.Z` / `vX.Y.Z-rc.1` 推送触发与 `workflow_dispatch` 草稿演练），零第三方 Action 依赖（仅官方 `actions/*` 与内置 `gh` CLI），自动校验 Tag 与 `MARKETING_VERSION` 一致、执行 40 条门禁/SwiftPM/XCTest/Smoke、打包 Universal `.dmg`/`.zip` + 无版本稳定别名 + `SHA256SUMS.txt` + `latest.json` + 双语安装与 Gatekeeper 放行说明并发布 GitHub Release；同步为 [.github/workflows/ci.yml](.github/workflows/ci.yml) 收紧 `permissions: contents: read` 并加入版本一致性校验。
  3. **单真源版本管理工具与协作手册**：新增 [scripts/wp_lib/versioning.py](scripts/wp_lib/versioning.py) 与 `python3 scripts/wp.py version`（查看、统一更新 4 处 `project.pbxproj` 版本/构建号并执行 `plutil -lint`、校验发版 Tag），扩充 `scripts/wp_lib/packaging.py` 的 `render_release_notes_appendix` 与 `wp.py --self-test`（增至 9 组离线套件）；新增 [docs/engineering/GITHUB_WORKFLOW.md](docs/engineering/GITHUB_WORKFLOW.md) 并同步 `RELEASE_DISTRIBUTION.md` 与 `README.md`。
- **关键注意**：在 `project.pbxproj` 中 `MARKETING_VERSION` 与 `CURRENT_PROJECT_VERSION` 同时存在于 4 个 Target Build Configuration，发版前请始终用 `python3 scripts/wp.py version --set X.Y.Z --bump-build` 修改，不要手工改单处配置导致版本漂移。

### 2026-12-07 · 工程化 Phase 1：全仓 Python 统一 CLI、静态门禁 4.6× 提速与无开发者账号直发契约（`44a9434`）

- **目标与改动范围**：
  1. **脚本语言统一（100% Python 3 stdlib-only，0 新增第三方依赖）**：
     - 新增统一入口 [scripts/wp.py](scripts/wp.py) 与共享核心库 [scripts/wp_lib/](scripts/wp_lib/)（`bundle_verify.py` / `packaging.py` / `local_build.py` / `hooks.py` / `clean.py`），合并原分散在 `verify-app.py` / `build-local-app.sh` / `package-release.sh` 的重复验签、Mach-O `minos`、Entitlements 与 LaunchServices 清理逻辑；
     - 将 `.agents/skills/jade-icons/scripts/verify_jade_icons.sh` 完整移植为 [.agents/skills/jade-icons/scripts/verify_jade_icons.py](.agents/skills/jade-icons/scripts/verify_jade_icons.py)（全参数兼容，亦可通过 `python3 scripts/wp.py icons` 调用）；
     - 退役并删除 5 份旧 `.sh` 脚本（`verify-all.sh` / `build-local-app.sh` / `package-release.sh` / `install-git-hooks.sh` / `verify_jade_icons.sh`），重装 3 行受管 `.git/hooks/pre-commit`（调用 `python3 "$REPO_ROOT/scripts/wp.py" check --self-test`）；
     - 保留 `scripts/weave-plugin.py`、`scripts/verify-app.py`、`scripts/check-engineering-standards.py`、`scripts/check-jade-ui-standard.py` 兼容路径（`Tests/Unit/PluginPhase3XPCAndCatalogTests.swift` 直接引用 `scripts/weave-plugin.py`）。
  2. **静态门禁提速 4.6×**：`scripts/check-jade-ui-standard.py` + `scripts/check-engineering-standards.py` 改用单趟编译正则词法分析 + `lru_cache`（与 `HEAD` 295 份 Swift 文件逐字节等价，`mismatches=0`），全仓 40 条扫描从 **10.46s 降至 ~2.26s**；`wp.py verify --quick` 默认走 SwiftPM 增量快循环（`--full` / `--release` / `--clean` 仍执行全量清理零警告审计）。
  3. **编译期护栏与直发契约**：
     - `WeavePivot.xcodeproj/project.pbxproj` Debug & Release 开启 `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES`；
     - 修订 `docs/decisions/DECISIONS.md` `ADR-008` 与 `docs/engineering/RELEASE_DISTRIBUTION.md`，确立无 Apple Developer 账号阶段的社区直发基线（`.dmg` + `.zip` + `SHA256SUMS.txt` + `latest.json` + Hardened Runtime + `WeaveJSCWorker` 沙盒 + 首次运行放行指引），保留 Developer ID + Notarization 可选升级路径；
     - 新增 `python3 scripts/wp.py clean`（默认保留 `.build/WeavePivot.app` 防止误删已授 TCC 本地应用，支持 `--dry-run` / `--all`）；
     - 更新 `.github/workflows/ci.yml`（同步修正旧 `5-Module` 文案为 `6-Module`）、`AGENTS.md`、`README.md`、`.agents/skills/jade-icons/` 及 `docs/` 活动文档；归档 901 KB 历史 `HANDOFF.MD` 至 `docs/archive/HANDOFF-2026-11-17-to-2026-12-07.md`。
- **回滚方式**：`git checkout -- . && rm -rf scripts/wp.py scripts/wp_lib .agents/skills/jade-icons/scripts/verify_jade_icons.py docs/archive/HANDOFF-2026-11-17-to-2026-12-07.md`（若尚未提交），或提交后对对应 commit 执行 `git revert`。

---

### 2026-12-07 · 独立 QA 返修：截断 PEM header 跨 BEGIN/END 的剩余 P1 二次扫描（`11f53ee` / `ada3117`）

- **概要**：修复 `LogRedactor` 中 `X: -----BEGIN A-----\n` 与 `X:z-----BEGIN A-----\n` 重复序列跨越后续 PEM marker 导致的 `O(N²)` 扫描与诊断前缀被吞问题（`SecurityGuards.swift` + `Stage3BoundaryDiagnosticsTests.swift`）。
- **验证基线（Mac16,8 · Apple M4 Pro · macOS 27.2.1 · Xcode 27.2 · Swift 6.4.2）**：65,520 bytes 载荷由 `1111–1261 ms`（倍增比 `3.89–4.17`）降至 `4.77–5.01 ms`（倍增比 `1.94–2.04`）；全量 **595 / 595 XCTest**、**74 / 74 native smoke**、40 条工程门禁与 SwiftPM Debug/Release 全绿。详见归档文件尾部。
