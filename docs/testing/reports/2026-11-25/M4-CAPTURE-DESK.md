# M4 区域截图、TaskEngine 与织台完整闭环实测报告

- **日期**：2026-11-25
- **分支 / 基线**：`codex/poc-notch-window`（基于已提交 `298d1ae`，当前工作区包含未提交的 M2/M3/M4 全部增量改动）
- **实测环境**：MacBook Pro（`Mac16,8`，Apple M4 Pro，24 GB 内存），`macOS 27.2.1`（`26B131`），`Xcode 27.2`，`Swift 6.4.2`
- **关联需求与用例**：`TASK-01`、`CAP-01`、`DESK-01`、`DESK-02`、`SIG-02`、`SIG-07`、`CORE-02`；`TC-CAP-01..03`、`TC-DESK-01..04`

---

## 1. 交付内容清单

1. **核心任务调度底座（`TASK-01` & `SIG-07`）**：
   - 新增 [TaskEngine.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/FlowEngine/TaskEngine.swift)：`actor TaskEngine: TaskExecuting`，支持 `submit`、`run(_:work:)`、`cancel(id:)`、实时进度回调与 `AsyncStream<[TaskRecord]>` 广播。
   - 扩展 [SQLiteAssetRepository.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/Storage/SQLiteAssetRepository.swift)：新增 `updateSourceAvailability(id:availability:)` 与 `updateExternalReference(id:bookmarkData:lastKnownPath:availability:)` 并同步 FTS5 索引。
   - 更新 [IslandStageHost.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/StageHosts/IslandStageHost.swift)：新增正交计数同步 `setActiveTaskCount(_:)`（仅更新徽标计数，绝不从 `dormant`/`awake` 自动弹出）；触发 `.captureRegion` 时先优雅收起织岛以免遮挡屏幕取景。

2. **区域截图插件（`CAP-01`）**：
   - [CaptureGeometry.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/CaptureGeometry.swift)：零 AppKit/SwiftUI 纯几何模块，完成 AppKit 全局坐标系（左下原点）向 `ScreenCaptureKit` 显示器局部坐标系（左上原点）与 Retina 像素尺寸转换，内置极小选区（`<4 pt`）、越界与防溢出像素预算校验，以及 `CaptureSession` 状态机。
   - [CaptureBroker.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveServices/CaptureBroker.swift)：`SystemScreenCapturePermissionProvider`（`CGPreflightScreenCaptureAccess` / `CGRequestScreenCaptureAccess`）、`SystemScreenCaptureBroker`（`SCShareableContent` + `SCScreenshotManager` + `ImageIO` PNG 编码）与 `--smoke` / 测试专用的 `NoOpAutomatedCaptureBroker`。
   - [CaptureOverlayWindows.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/CaptureOverlayWindows.swift)：多屏全屏选区浮窗 `CaptureSelectionWindow`/`CaptureSelectionView`（反色挖空遮罩 + 青玉框选线 + 实时像素角标 + `Esc`/右键取消）、液态玻璃快览操作面板 `CapturePreviewPanel`（复制 / `NSSavePanel` 保存 / 收入织台），以及权限缺失恢复窗 `CapturePermissionWindow`（复用 `PermissionExplainer`）。
   - [CapturePlugin.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/CapturePlugin.swift)：`CaptureCoordinator`（支持无头单元测试 `presentsOverlays: false`）与 `CapturePlugin`（`builtin.capture`），`deactivate()` 时零残留关闭一切浮窗并重置会话。

3. **完整织台（`DESK-01` & `DESK-02`）**：
   - [DeskStore.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/DeskPlugin/DeskStore.swift)：`DeskSelectionModel`（单选/反选/Shift 范围多选/裁剪）、`DeskDragProviderFactory`（按 `UTType.fileURL` / `UTType.utf8PlainText` / `UTType.png` 构造跨应用 `NSItemProvider` 拖出对象）、非破坏性外部文件书签引用收录、`missingExternalFile` 失效状态检出与重定位恢复、`TaskEngine` 异步可取消批量导出。
   - [DeskPlugin.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/DeskPlugin/DeskPlugin.swift) 与 [DeskHubView.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/DeskPlugin/DeskHubView.swift)：网格/列表双视图切换、`.onDrop` 拖入、`.onDrag` 拖出、失效条目「重新定位…」引导、底部液态玻璃 `BatchActionBar`、`TaskProgressRow` 实时进度与可取消、以及明确声明绝不删除外部原文件的 `ConfirmSheet`。
   - 从 [ClipboardHubView.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView.swift) 移除临时 `DeskPreviewView`，并补充 `onRepositoryChanged` 回调确保切换「仅内存模式」时 `DeskStore` 与 `CaptureCoordinator` 同步切换仓储句柄。

4. **应用壳层与工程配置接线**：
   - 更新 [ApplicationController.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ApplicationController.swift)、[ShellMenuController.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ShellMenuController.swift)（新增 `captureRegion` `⇧⌘6` 菜单项）、[ShellViews.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ShellViews.swift)（统一侧栏 `desk` + `clipboard`）、[Localizable.xcstrings](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Resources/Localizable.xcstrings)、[ShellSmokeHarness.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ShellSmokeHarness.swift)（扩充至 38 项检查）及 [project.pbxproj](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot.xcodeproj/project.pbxproj)。
   - 新增单元测试 [TaskCaptureDeskTests.swift](file:///Users/willxue/will/primordialweave/WeavePivot/Tests/Unit/TaskCaptureDeskTests.swift)。

---

## 2. 自动化构建与测试实测输出

1. **基线门禁、Debug 构建、单元测试与 3 轮自动化冒烟**：
   - 命令：`python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m4-capture-desk/after`
   - 结果：脚本总退出码 **`0`**。
     - `build.log`：exit `0`，**0** 条编译警告。
     - `tests.log`：exit `0`，**65/65** 项单元测试通过（含 `TaskCaptureDeskTests` 4/4 通过，总耗时 `0.562s`），**0** 条编译警告。
     - `signature.log`、`entitlements.log`：exit `0`。
     - 3 轮 `--smoke` 原生冒烟：全部 **`38/38` Pass**（0 failed，0 skipped）；代表性空载采样（`native-run-1.jsonl`）：`1.12%` -> **`0.039%`** -> **`0.043%`** CPU，常驻内存约 **`146 MB`**（`145,997,824` 字节）。
     - 负向对照（`--negative-control`）：符合预期返回退出码 **`1`**。

2. **Release 双架构（Universal Binary）编译与部署目标校验**：
   - 命令：`xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Release -derivedDataPath .build/m0/ReleaseDerivedData ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=YES build`
   - 结果：`exit=0`，**0** 条 Swift 编译器警告；`lipo -info` 确认为 `x86_64 arm64`；`otool -l` 两个架构均确认为 `minos 26.0`。

3. **隐私、TCC 与残留检查**：
   - `grep -rn "/Users/" WeavePivot Tests`：**0** 匹配。
   - `pgrep -fl WeavePivot`：**0** 残留 `--smoke` 进程（仅存在测试前维护者已手动开启的既有 `PID 43026` Debug 实例）。
   - `/usr/bin/log show --last 3m --style compact --predicate 'subsystem == "com.apple.TCC" AND eventMessage CONTAINS[c] "weavepivot"'`：
     - 自动化冒烟期间 `CaptureCoordinator` 使用 `NoOpAutomatedCaptureBroker`，**未主动调用任何 `kTCCServiceScreenCapture` 请求**。
     - 日志观测到 `tccd` 在 `--smoke` 启动时记录了 `kTCCServiceListenEvent`（`preflight=yes, query=1`）、macOS 系统 `TCCAccessLaunchDisclosurePromptIfNeeded`（`REPLY: 501`）以及 `WindowServer` 侧对视图窗口的 `kTCCServiceScreenCapture`（`preflight=yes, query=1`）被动预检；所有冒烟进程均未弹出阻塞性系统权限弹窗，全部以 `exit=0` 结束。

---

## 3. 权限、数据安全与无障碍核查

- **公开 API 与权限声明**：区域截图仅使用公开 `ScreenCaptureKit`（`SCShareableContent`、`SCContentFilter`、`SCStreamConfiguration`、`SCScreenshotManager`）、`CoreGraphics` 预检/请求接口与 `ImageIO` PNG 编码；除用户显式操作外不触发屏幕录制弹窗。
- **原文件非破坏性保护（ADR-009）**：`DeskStore.ingestDroppedURLs` 仅创建 URL 书签与索引条目，不拷贝或修改原文件；`DeskStore.removeAssets` 仅删除数据库索引与织枢受管缓存；`DeskHubView` 通过 `ConfirmSheet` 明确告知不修改磁盘外部原文件。
- **无障碍与降低透明度**：截图权限恢复弹窗复用 `PermissionExplainer` 高可读实底卡片；织台网格/列表与预览条操作栏严格区分实底卡片画布（Layer 2）与悬停液态玻璃胶囊（Layer 1），各控件均具备完整本地化标签与语音标注。

---

## 4. 未执行（Not Run）的真机物理验收清单

以下能力受自动化离线隔离边界限制，当前记录为 **未执行（Not Run）**，需维护者实机启动新版后手工验证：
1. `⇧⌘6` 实机多显示器 / Retina 2x 跨屏框选与真实 `SCScreenshotManager` 抓屏像素对齐、暗黑遮罩挖空渲染与阴影消除。
2. 未授予屏幕录制权限时弹出 `CapturePermissionWindow`，按引导前往系统设置授权并点击「重新检测」恢复截图流程。
3. 截图快览浮窗（复制、保存到访达、收入织台）及收入后织岛完成回落反馈。
4. 真实外部文件拖入织台、删/移外部文件触发 `missingExternalFile` 徽章并通过 `NSOpenPanel`「重新定位…」、以及从织台卡片拖出到访达/备忘录/第三方应用。
5. 浅色/深色、「降低透明度」、「减少动态效果」及 VoiceOver 下 `CapturePreviewPanel` 与 `DeskHubView` 的视觉与读屏走查。
