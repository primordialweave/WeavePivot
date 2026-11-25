# M2 非阻塞底座切片 — DesignSystem 桥接与图标、`WeavePluginKit` / `PluginRegistry`、`CORE-02` 全局快捷键实测报告

> **执行日期**：2026-11-25（19:43–19:55 CST） · **关联需求与决策**：`CORE-02`、`A11Y-01`（令牌/动效桥接）、`AST-SYM-01`、`AST-ICON-02`（代码侧安全回退）、ADR-006、ADR-007、ADR-009、ADR-010、ADR-012、ADR-016 · **关联用例**：`TC-CORE-02`（自动化单元测试部分；物理按键交互未执行）
> **结论**：完成 M2 中全部不依赖未决裁决的三项纯底座切片，均按微内核边界接入 `WeavePivot.xcodeproj`。**非托管单元测试 41/41 通过，`verify-m0.py` 全量通过（3×27 冒烟 + 负向对照），Debug/Release 构建 0 Swift 警告，TCC 权限查询 0 次**。壳层界面与外观未改；改动已随本报告提交至本地分支 `codex/poc-notch-window`（基线 `35cd7fa`，未推送）。

---

## 1. 变更范围与模块边界

| 文件 | 内容与依赖边界 |
|---|---|
| `WeavePivot/DesignSystem/Tokens/WeaveTypographyBridge.swift`（新） | `WeaveTypography` 的 `NSFont` / `monospacedDigitNSFont` / SwiftUI `Font` / `lineSpacing` 桥接（纯系统字体，无内嵌字体文件，ADR-010） |
| `WeavePivot/DesignSystem/Tokens/WeaveMotionBridge.swift`（新） | `WeaveMotion` 的 SwiftUI `Animation?` 桥接（响应 `reduceMotion`；`completionHold` 静驻与 `0 ms` 降级均返回 `nil`，ADR-012） |
| `WeavePivot/DesignSystem/Icons/WeaveIcons.swift`（新） | 30 项系统 SF Symbols（`WeaveSystemIcon`）与 8 项专属模板图标元数据（`WeaveFeatureIcon`）及 `preferred → fallback → circle` 三级安全解析器（未合入未目视审验的 `Assets.xcassets`） |
| `WeavePivot/WeavePluginKit/PluginManifest.swift`（新） | 仅依赖 `Foundation`：`PluginTier`、`PluginCapability`（默认零联网能力）、`SemanticVersion`、`PluginManifest` 及其格式校验 |
| `WeavePivot/WeavePluginKit/AssetAndFlowModels.swift`（新） | 仅依赖 `Foundation` + `UniformTypeIdentifiers`：`WeaveAsset`、`PayloadStorageLocation`（严格区分 `managedBlob` 与 `externalReference`）、`TaskRecord`、`PermissionState`、`UserSettings`（固化 ADR-009 默认参数）、`AssetRepository` / `ClipboardObserving` / `TaskExecuting` 协议 |
| `WeavePivot/WeavePluginKit/WeavePlugin.swift`（新） | 仅依赖 `Foundation` + `UniformTypeIdentifiers`：`PluginContributionPoint`、`PluginContext`、`WeavePlugin` 根契约与六大贡献点描述/协议（不预押未批准的 `WeaveServices` 提案） |
| `WeavePivot/WeaveKernel/Security/CapabilityGate.swift`（新） | 仅依赖 `Foundation`：按 `PluginTier` 校验能力清单（明确注释为进程内纪律与测试门禁，不宣称为 OS 沙箱，遵守 ADR-016 裁决补充） |
| `WeavePivot/WeaveKernel/Registry/PluginRegistry.swift`（新） | `actor PluginRegistry`：注册校验、核版本兼容、重复 ID 拦截、能力门禁、单插件激活失败隔离、禁用即调 `deactivate()` 零开销停用，以及基于 `generation` 的重入 1-to-1 `activate/deactivate` 配对保护 |
| `WeavePivot/WeaveKernel/Shortcuts/GlobalShortcutModels.swift`（新） | 仅依赖 `Foundation`：`CORE-02` 四项冻结全局热键（`⌥Space` / 备选 `⇧⌘I`、`⇧⌘V`、`⇧⌘6`、`⇧⌘D`；刻意避开 `⇧⌘3/4/5`，暂不含待定热键的 `SIG-06`）、虚拟键码与系统保留冲突表 |
| `WeavePivot/WeaveKernel/Shortcuts/GlobalShortcutManager.swift`（新） | `@MainActor` 快捷键协调器：默认注册、冲突检测（无主修饰键/系统保留/应用内重复/OS 拒绝）、热键重绑与清空、基于单调代次的过期回调屏蔽 |
| `WeavePivot/WeaveKernel/Shortcuts/CarbonGlobalShortcutRegistrar.swift`（新） | 公开 `Carbon.HIToolbox` 适配器（`RegisterEventHotKey` / `InstallEventHandler`），零 TCC 权限需求，`isolated deinit` 干净释放句柄与事件处理器 |
| `WeavePivot/Resources/Localizable.xcstrings`（改） | 新增 12 条 `shortcut.action.*` 与 `shortcut.conflict.*` 中英双语词条（原有 6 条 M0 词条未改） |
| `Tests/Unit/DesignSystemBridgeAndIconsTests.swift`（新） | 5 项非托管单测：字阶/等宽数字桥接、动效与 Reduce Motion、30 项系统 SF Symbols 真机存在性、三级回退链、8 项专属图标回退 |
| `Tests/Unit/PluginKernelTests.swift`（新） | 6 项非托管单测：ADR-009 默认值与外部文件非破坏性边界、清单与核版本校验、分层能力门禁、零开销停用与贡献点可见性、单插件故障隔离、激活期重入停用清理 |
| `Tests/Unit/GlobalShortcutTests.swift`（新） | 5 项非托管单测：默认无冲突且拦截 `⇧⌘5`、键码与 Carbon 修饰掩码一致性、冲突检测/重绑/清空/过期回调屏蔽、OS 拒绝隔离恢复、真实 Carbon 注册/重复拒绝/反注册闭环 |
| `WeavePivot.xcodeproj/project.pbxproj`（改） | 登记上述 11 个生产文件（双目标编译）与 3 个测试文件及对应分组 |

- **严格避开的受阻项**：未修改任何色彩数值（待 3 处浅色 AA 对比度裁决）；未合入品牌 `AppIcon` 与菜单栏模板（待维护者在场目视核验）；未构建受对比度/写法裁决约束的 12 大 UI 组件；未启动织岛正式模块（待融合与磁吸裁决）；未修改 `WeavePivot/App/` 任何壳层视图。

---

## 2. 实测硬件、命令与结果

- **实测环境**：MacBook Pro（`Mac16,8`，Apple M4 Pro，24 GB），macOS `27.2.1`（`26B131`），Xcode `27.2`（`27B52`），Swift `6.4.2`。取证时基于提交 `35cd7fa` 加当时未提交改动（`environment.json` 中 `uncommittedSourceChanges: true`），随后原样入库，全部文件哈希见 [after/source-sha256.json](m2-unblocked-foundations/after/source-sha256.json)。

```bash
rm -rf .build/m0/AppDerivedData .build/m0/TestDerivedData docs/testing/reports/2026-11-25/m2-unblocked-foundations
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m2-unblocked-foundations/after
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Release -derivedDataPath .build/m0/ReleaseDerivedData build
xcrun vtool -show-build .build/m0/ReleaseDerivedData/Build/Products/Release/WeavePivot.app/Contents/MacOS/WeavePivot
```

| 检查项 | 结果 | 证据 |
|---|---|---|
| Debug 干净构建（Swift 6 / `minos 26.0`） | `exit 0`，Swift 编译器 **0 错误 0 警告** | [build.log](m2-unblocked-foundations/after/build.log)、[adr-007-baseline.json](m2-unblocked-foundations/after/adr-007-baseline.json) |
| Release 干净构建（`arm64` + `x86_64`） | `exit 0`，Swift 编译器 **0 错误 0 警告**，双架构均为 `minos 26.0` / `sdk 27.2` | 命令行实测输出（临时构建产物已清理） |
| 非托管单元测试 | **41 / 41**（原有 25 + 新增 16：桥接与图标 5、插件微内核 6、全局快捷键 5） | [test-summary.json](m2-unblocked-foundations/after/test-summary.json)、[tests.log](m2-unblocked-foundations/after/tests.log) |
| 冒烟 × 3、负向对照、签名、权限、基线门禁 | 每轮 **27 / 27**；负向对照 `exit 1`；`codesign --verify --strict` 通过；仅含 `get-task-allow` | [native-run-1.jsonl](m2-unblocked-foundations/after/native-run-1.jsonl)、[entitlements-summary.json](m2-unblocked-foundations/after/entitlements-summary.json)、[resource-summary.json](m2-unblocked-foundations/after/resource-summary.json) |
| 双语键覆盖校验 | `GlobalShortcutModels.swift` 引用的 **12 / 12** 个 `shortcut.*` 键在 `Localizable.xcstrings` 中均含 `en` 与 `zh-Hans` | Python 脚本断言通过 |
| 系统 TCC 权限审计（`2026-11-25 19:53:43..19:54:41`） | `subsystem == "com.apple.TCC"` 匹配 `weavepivot\|xctest\|universalaccessAuthWarn\|hotkey\|listenEvent` 为 **0 条** | `log show` 实测 |
| 残留进程检查 | **0** 个 `WeavePivot` 进程 | `pgrep -l WeavePivot` |

---

## 3. 实现过程中发现并修复的问题

1. **Swift 6 闭包可变捕获警告**：初版 `GlobalShortcutManager.bind` 捕获局部变量 `var issuedToken` 并在 `register` 返回后赋值，Swift 6.4.2 在 Debug 与 Release 构建中均报 `warning: 'issuedToken' mutated after capture by sendable closure`。改为按动作维护单调递增 `bindGenerations: [GlobalShortcutAction: UInt64]`，闭包只捕获不可变 `let expectedGeneration`，消除警告且同步增强了重绑/清空后的过期回调拦截（已补入单元测试）。
2. **`PluginRegistry` 激活期重入配对**：当插件处于 `.activating` 挂起期间被调用 `deactivate()` 时，改为由代次递增触发 `activate()` 恢复后单次收尾调用 `plugin.deactivate()`，避免对未完成激活的插件并发重入或重复调用 `deactivate()`。

---

## 4. 未执行与证据边界（Not Run）

- **物理按键触发全局热键与第三方热键实机冲突（`TC-CORE-02` 真机项）：未执行（Not Run）。** 本轮通过 `FakeShortcutRegistrar` 覆盖了冲突/重绑/清空逻辑，并通过 `CarbonGlobalShortcutRegistrar` 验证了本进程对 `⌃⌥⇧⌘F19` 的真实注册、重复拒绝与反注册，但未在应用界面中绑定并物理按下热键。
- **在 `macOS 26.x` 上运行、Release 产物实际运行、物理点击、目视、VoiceOver、降低透明度与减少动态效果真机开关：未执行（Not Run）。**
- **界面接入**：`DesignSystem` 桥接、`WeaveIcons`、`PluginRegistry` 与 `GlobalShortcutManager` 尚未接入壳层界面（因设置 UI 组件与品牌图标等待维护者裁决），壳层运行时外观未变。
- **已知缺口 G1**：新增 11 个生产源文件同样采用双目标编译进 `WeavePivot` 与 `WeavePivotTests`，第 8 节记录的 `G1` 缺口仍适用。

---

## 5. 公开 API、权限与数据安全

- **新增调用的公开 API**：`NSFont.systemFont` / `monospacedSystemFont` / `monospacedDigitSystemFont`、`NSImage(systemSymbolName:accessibilityDescription:)`、`Bundle.image(forResource:)`、`SwiftUI.Font` / `SwiftUI.Animation`、`UniformTypeIdentifiers.UTType`、`Carbon.HIToolbox`（`InstallEventHandler`、`RemoveEventHandler`、`RegisterEventHotKey`、`UnregisterEventHotKey`、`GetEventParameter`、`GetApplicationEventTarget`）。无私有 API，无第三方依赖。
- **系统权限影响**：无新增权限或 Entitlement；`log show` 证实含真实 Carbon 注册测试的整轮验证对 TCC 产生 **0** 次查询。
- **数据处理与隐私**：无网络请求、无磁盘用户数据读写、无日志敏感内容；归档证据目录中 `/Users/` 路径与主机名检索为 0 条（仅含已定稿的正式 Bundle ID `com.willxue.pw.weavepivot`）。

---

## 6. 一键回滚方法（如有后续提交须从新到旧撤销）

```bash
git revert --no-edit "$(git log --diff-filter=A --format=%H -- docs/testing/reports/2026-11-25/M2-UNBLOCKED-FOUNDATIONS.md)"
rm -rf .build/m0/AppDerivedData .build/m0/TestDerivedData
```
