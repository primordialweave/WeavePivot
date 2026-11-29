# M2 品牌菜单栏图标放大与织岛正式舞台（Weave Island Stage）实测报告

> **执行日期**：2026-11-25（21:00–21:12 CST） · **关联需求与决策**：`CORE-01`、`CORE-02`、`ISL-01..03`、`SIG-01..05`、`SIG-07`、ADR-004、ADR-012、ADR-015、ADR-016、ADR-017、ADR-018、ADR-019 · **关联用例**：`TC-CORE-01/02`、`TC-ISL-01..06`、`TC-SIG-01..05`（纯逻辑自动化与冒烟门禁部分；真机刘海对齐、物理拖放、触控板手感与热键按键均为 **未执行 Not Run**）
> **结论**：① 将菜单栏品牌模板 `icon-weavepivot-menu-bar-template` 升级为收紧 `viewBox` 的纯矢量 `26×16 pt` SVG 模板并改用 `NSStatusItem.variableLength`，彻底消除旧版 PNG 上下近 45% 留白导致的偏小问题；② 按 [REPOSITORY_STRUCTURE.md](../../../engineering/REPOSITORY_STRUCTURE.md) 晋升重构规程，完整落地 **`WeaveServices/`**（统一 `PointerSampler` + `HapticsService`）、**`WeaveKernel/StageHosts/`**（`IslandGeometry`、`IslandStateMachine`、`IslandDragMagnet`、`IslandSignatureModels`、`IslandWingArbitrator`、`IslandPanel`、`ReturnFlightOverlay`、`IslandStageView`、`IslandStageHost`）、**`DesignSystem/Components/NotchIslandShape.swift`** 与 **`DesignSystem/Shaders/`**，并与 `GlobalShortcutManager` 接入 `ApplicationController`。**`verify-m0.py` 全量通过（56/56 非托管单测 + 3×34 冒烟 + 负向对照 exit 1），Debug/Test/Release（`arm64`+`x86_64`）全部 0 Swift 编译器警告**。因本机 Xcode `27.2` 未安装 `MetalToolchain (27B47)`，按不改动宿主 Xcode 组件原则暂将 `.metal` 从编译列表移除并在 `WeaveRippleEffect` 提供等效 GPU 合成 SwiftUI 径向青玉水波（保留 `#000000` 刘海领口遮罩隔离），`ShaderLibrary` `.metallib` 运行时路径记为 **未执行（Not Run）**。本批改动 **尚未提交（Uncommitted）**，**未推送**。

---

## 1. 变更文件清单

- **品牌菜单栏图标放大（`20×18 pt` 留白 PNG → `26×16 pt` 收紧矢量 SVG）**：
  - `WeavePivot/Resources/Assets.xcassets/icon-weavepivot-menu-bar-template.imageset/`（删 `*.png`；新 `icon-weavepivot-menu-bar-template.svg` `26×16 pt` `viewBox="-37.90 -53.97 1390.63 855.77"`；改 `Contents.json` 开启 `preserves-vector-representation: true` + `template-rendering-intent: "template"`；`design/` 原资产零改动）
  - `WeavePivot/App/ShellMenuController.swift`（改：`NSStatusItem.variableLength`、`NSSize(width: 26, height: 16)`，新增顶部 `.toggleIsland` 菜单项）
- **`WeaveServices/` 系统能力代理层（ADR-016，双目标编译）**：
  - `WeavePivot/WeaveServices/PointerSampler.swift`（新：单一自适应指针采样器，空闲 `8 Hz` / 近顶边·展开·按下 `60 Hz`，响应 `screensDidSleep/WakeNotification`）
  - `WeavePivot/WeaveServices/HapticsService.swift`（新：`NSHapticFeedbackManager.defaultPerformer` 代理，开启减少动态效果时静默禁用）
- **`WeaveKernel/StageHosts/` 纯领域层（零 AppKit/SwiftUI，`Sendable`，双目标编译）**：
  - `WeavePivot/WeaveKernel/StageHosts/IslandGeometry.swift`（新：`IslandScreenTop` 双侧辅助区严校验、半点整数外框与精确内部几何、`detachedCapsule` 无刘海降级、织岛附近水平磁吸区 `midX ± 230 pt`）
  - `WeavePivot/WeaveKernel/StageHosts/IslandStateMachine.swift`（新：六态正交模型 + `WEAVE_ISLAND_SPEC` §5 全部 18 条流转、`activeTasks` 正交免疫 `Esc`）
  - `WeavePivot/WeaveKernel/StageHosts/IslandDragMagnet.swift`（新：`DragApproachDetector` 仅认当前按下期间变更计数变化且含 `public.file-url` + `DragActivationGuard` 仅非前台时禁激与上限 3 次即时交还）
  - `WeavePivot/WeaveKernel/StageHosts/IslandSignatureModels.swift`（新：`InkBloomSpec` `SIG-01`、`ReturnFlightSpec` `SIG-02`、`JadeRippleSpec` `SIG-04`、`IslandSearchEngine` / `IslandSearchSession` `SIG-03`）
  - `WeavePivot/WeaveKernel/StageHosts/IslandWingArbitrator.swift`（新：`error > result > task > ambient`、FIFO、`600 ms` 最短驻留与溢出列表）
- **`DesignSystem/` 轮廓与着色器**：
  - `WeavePivot/DesignSystem/Components/NotchIslandShape.swift`（新：`InsettableShape` 内凹圆肩轮廓 + `IslandObsidianSurface` 纯 `Color.black` 刘海领口 + 主线程 `Canvas(rendersAsynchronously: false)` `SIG-01` 墨晕）
  - `WeavePivot/DesignSystem/Shaders/WeaveIslandShaders.metal`（新：已着色的 `[[ stitchable ]] weaveJadeRipple` 源码，暂未纳入 `Sources` 阶段）
  - `WeavePivot/DesignSystem/Shaders/WeaveRippleEffect.swift`（新：检测 `default.metallib` 启用 `ShaderLibrary` 或自动启用纯 SwiftUI 合成 `Canvas` `SIG-04` 径向青玉涟漪 + `WeaveProgressGlowView` `SIG-07`）
- **织岛窗口舞台、壳层装配与验证**：
  - `WeavePivot/WeaveKernel/StageHosts/IslandPanel.swift`（新：`.borderless` + `.nonactivatingPanel`、`constrainFrameRect` 贴顶、`holdsKey`、`releaseKeyboard()`、`.copy` 仅认 `.fileURL` 拖放）
  - `WeavePivot/WeaveKernel/StageHosts/ReturnFlightOverlay.swift`（新：`SIG-02` 忽略鼠标的 `< 400 ms` 单屏归岛飞线透明窗）
  - `WeavePivot/WeaveKernel/StageHosts/IslandStageView.swift`（新：六态织岛 UI，严格避让物理摄像头安全区与零冗余文案）
  - `WeavePivot/WeaveKernel/StageHosts/IslandStageHost.swift`（新：`@MainActor @Observable` 舞台协调器，管理面板、`PointerSampler`、`GlobalShortcutManager`、`DragActivationGuard` `500 ms` 投放宽限窗与 `1.5 s` 策略恢复）
  - `WeavePivot/App/ApplicationController.swift`、`WeavePivot/App/ShellSmokeHarness.swift`、`WeavePivot/Resources/Localizable.xcstrings`（新增 15 条织岛中英双语词条）、`Tests/Unit/IslandStageTests.swift`（新增 8 项单元测试）、`WeavePivot.xcodeproj/project.pbxproj`

---

## 2. 实测硬件、命令与结果

- **实测环境**：MacBook Pro（`Mac16,8`，Apple M4 Pro，24 GB），macOS `27.2.1`（`26B131`），Xcode `27.2`（`27B52`），Swift `6.4.2`。取证时基于提交 `298d1ae` 加未提交 M2 资产/组件与本批织岛改动，源码哈希见 [after/source-sha256.json](m2-island-stage/after/source-sha256.json)。

```bash
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m2-island-stage/after

xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Release \
  -derivedDataPath .build/m0/ReleaseDerivedData ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build
```

| 检查项 | 结果 | 证据 |
|---|---|---|
| Debug 干净构建（Swift 6 / `minos 26.0`） | `exit 0`，**0 Swift 编译器警告**（仅 1 条标准 `appintentsmetadataprocessor` 跳过提示） | [build.log](m2-island-stage/after/build.log)、[adr-007-baseline.json](m2-island-stage/after/adr-007-baseline.json) |
| Release 双架构干净构建（`arm64` + `x86_64`） | `exit 0`，**0 Swift 警告**，含 `AppIcon.icns` + `Assets.car`，双架构 `minos 26.0` | `.build/m0/release-build.log`（临时验证日志） |
| 非托管单元测试 | **56 / 56** 通过（原有 48 + 新增 `IslandStageTests` 8 项） | [test-summary.json](m2-island-stage/after/test-summary.json)、[tests.log](m2-island-stage/after/tests.log) |
| 冒烟 × 3、负向对照、签名、权限 | 每轮 **34 / 34**（含 `26×16` 品牌图标度量 + 5 项织岛安装/切换/Esc/销毁检查）；负向对照 `exit 1`；`codesign --verify --strict` 通过 | [native-run-1.jsonl](m2-island-stage/after/native-run-1.jsonl)、[entitlements-summary.json](m2-island-stage/after/entitlements-summary.json) |
| TCC 与进程/隐私审计 | `/usr/bin/log` 仅见 WindowServer/HIToolbox 针对 3 个冒烟 PID 的被动 `kTCCServiceListenEvent` `preflight=yes, query=1, desired_auth=0`（0 次 `preflight=no` 授权请求，0 弹窗）；`/Users/` 扫描 **0 命中**；无任何冒烟残留进程（仅维护者此前手动启动的旧版调试实例 PID `99471` 在运行） | 命令行实测输出 |

---

## 3. 调用的公开 API、权限影响与安全合规

- **仅使用公开 API**：`NSScreen`（`frame`、`visibleFrame`、`safeAreaInsets`、`auxiliaryTopLeftArea`、`auxiliaryTopRightArea`）、`NSPanel`（`.borderless` + `.nonactivatingPanel`、`constrainFrameRect(_:to:)`、`ignoresMouseEvents`）、`NSView` 拖放目标（仅 `.fileURL` + `.copy`）、`NSApp.setActivationPolicy` / `yieldActivation(to:)` + `NSRunningApplication.activate(from:options:)`、`NSHapticFeedbackManager.defaultPerformer`、Carbon `RegisterEventHotKey` / `InstallEventHandler`、`NSEvent.mouseLocation` / `pressedMouseButtons` 与条件挂接的仅鼠标左/右键外部点击监听器。
- **权限与数据安全**：`Info.plist` 与签名 `entitlements` 无任何新增权限键；所有拖放与指针检测仅检查 `NSPasteboard(name: .drag).changeCount` 与 `.fileURL` 类型名，投放仅使用 `.copy` 读取 `[URL]` 而不改动用户原始文件。
- **工具链说明**：首次尝试编译 `.metal` 时因本机 Xcode `27.2` 缺少 `MetalToolchain (27B47)`（`xcodebuild -showComponent MetalToolchain` 为 `uninstalled`）失败；保持宿主环境不自动下载外部组件，`WeaveIslandShaders.metal` 暂不列入编译阶段，如需启用硬件 `.metallib` 编译可执行 `xcodebuild -downloadComponent MetalToolchain` 后将其重新拖入 `WeavePivot` `Compile Sources`。

---

## 4. 未执行（Not Run）与已知局限

- **未执行（Not Run）**：
  1. 放大后的 `26×16 pt` 菜单栏品牌图标在真实刘海与浅/深色壁纸下的目视观感（`TC-CORE-01`）；
  2. 真机刘海物理贴合度、半点坐标零白边与「减少动态效果 / 降低透明度」切换实测（`TC-ISL-01..06`）；
  3. 真实跨应用文件拖入顶边 3 秒悬停不抢焦、主窗口开启状态下拖入、`Esc` 取消、Force Touch 触感及 `SIG-01`/`SIG-02` 实际屏幕观感（`TC-SIG-01..05`）；
  4. 物理快捷键（`⌥Space` / `⇧⌘V` / `⇧⌘6` / `⇧⌘D`）实按、多显示器热插拔与 VoiceOver 焦点走查；
  5. 编译期 `default.metallib` 路径的 `ShaderLibrary.weaveJadeRipple` 运行时渲染（当前运行的是 SwiftUI 合成径向青玉涟漪回退）。
- **已知局限**：`ClipboardPlugin`（M3）与 `CapturePlugin`（M4）尚未落地，故织岛的「剪贴板」「截图」快捷操作与搜索结果中的素材数据源目前为空（命令组搜索与主窗口/设置跳转已完整贯通）。

---

## 5. 一键回滚方法（当前未提交）

```bash
git checkout -- WeavePivot.xcodeproj/project.pbxproj WeavePivot/App/ApplicationController.swift \
  WeavePivot/App/ShellMenuController.swift WeavePivot/App/ShellSmokeHarness.swift \
  WeavePivot/Resources/Localizable.xcstrings WeavePivot/Resources/Assets.xcassets/icon-weavepivot-menu-bar-template.imageset \
  HANDOFF.MD docs/engineering/EXECUTION_CHECKLIST.md docs/engineering/M0_NATIVE_BASELINE.md docs/engineering/ARCHITECTURE.md
rm -rf WeavePivot/WeaveServices \
  WeavePivot/DesignSystem/Shaders \
  WeavePivot/DesignSystem/Components/NotchIslandShape.swift \
  WeavePivot/WeaveKernel/StageHosts \
  Tests/Unit/IslandStageTests.swift \
  docs/testing/reports/2026-11-25/M2-ISLAND-STAGE.md \
  docs/testing/reports/2026-11-25/m2-island-stage \
  .build/m0/AppDerivedData .build/m0/TestDerivedData .build/m0/ReleaseDerivedData
```
