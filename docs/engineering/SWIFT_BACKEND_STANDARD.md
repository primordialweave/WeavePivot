# 织枢 WeavePivot — Swift 6 内核、服务与数据存储强制开发标准（Backend / Kernel Standard）

> **文档状态**：正式强制标准（V1.0） · **最后更新**：2026-11-29 · **目标基线**：macOS 26.0+ · Swift 6 Strict Concurrency
> **上位权威**：[AGENTS.md](../../AGENTS.md) · [DECISIONS.md（ADR-001～022）](../decisions/DECISIONS.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [REPOSITORY_STRUCTURE.md](REPOSITORY_STRUCTURE.md)
> **自动化门禁**：[scripts/check-engineering-standards.py](../../scripts/check-engineering-standards.py) 与 `EngineeringStandardsComplianceTests`
>
> **定位说明**：织枢默认 100% 本地离线运行，无远程云端后端；本标准规范的是应用内部非 UI 生产代码层——包括 **`WeavePluginKit/`（契约层）**、**`WeaveKernel/`（微内核、存储、权限、快捷键、流程与任务引擎）**、**`WeaveServices/`（系统能力桥接）** 与 **`Plugins/*`（业务状态存储与协调器）**。

---

## 1. 模块边界与单向依赖铁律（`BKD-01` / `BKD-02` / `BKD-03`）

严格遵循微内核单向拓扑：`WeavePluginKit` ← `WeaveKernel` / `WeaveServices` ← `Plugins/*` ← `App/`（组合根）。

| 目录层级 | 允许导入 | 严禁导入 / 引用 |
|---|---|---|
| **`WeavePivot/WeavePluginKit/`** | `Foundation`（纯值类型、协议、清单校验） | **严禁 `import SwiftUI` / `AppKit` / `Cocoa` / `WebKit`**（`BKD-01`） |
| **`WeavePivot/WeaveKernel/`（除 `StageHosts/` 外）** | `Foundation`、`SQLite3`、`Carbon.HIToolbox`、`os`、`UniformTypeIdentifiers`、`Vision` 等系统非 UI 框架 | **严禁 `import SwiftUI` / `AppKit` / `Cocoa` / `WebKit`**（`BKD-02`）；**严禁反向引用 `Plugins/*` 具体类型** |
| **`WeavePivot/WeaveKernel/StageHosts/`** | 窗口/面板宿主层，允许 `AppKit` + `SwiftUI` | 仅操作协议化状态与面板几何，严禁直接读写 SQLite |
| **`WeavePivot/WeaveServices/`** | 平台能力适配器，按需导入 `AppKit` / `ScreenCaptureKit` / `Vision` / `CoreGraphics` | 严禁反向引用 `App/` 控制器或插件私有视图 |
| **`WeavePivot/Plugins/<A>/`** | `WeavePluginKit`、`WeaveKernel`、`WeaveServices`、`DesignSystem` | **严禁新增对同级插件 `Plugins/<B>/` 内部类型的直接引用**（`BKD-03` 棘轮门禁）；跨插件协作仅通过内核仓库、事件总线与 `App/` 组合根回调注入 |

> **历史存量棘轮说明**：截至 2026-11-29，跨插件仅存 6 处历史工具/视图引用（`ClipboardStore.formattedByteCount` 静态格式化方法 3 处、`CaptureHubView → DeskStore` 1 处、`ClipboardStore → DeskStore/DeskViewMode` 2 处）。自动化门禁对存量列表做精确冻结，**严禁新增任何第 7 处跨插件耦合**；后续重构仅允许减少、不得增加。

---

## 2. 隐私安全、公开 API 与零静默后台红线（`BKD-04`～`BKD-07`）

1. **零未审批联网（`BKD-04` · ADR-006、ADR-008）**：未经维护者书面评审并写入 `DECISIONS.md`，生产源码**严禁**出现 `URLSession`、`NWConnection`、`NWBrowser`、`CFHTTP*`、`URLConnection` 或任何第三方网络/遥测 SDK。ADR-008 授权 `WeaveServices/AppUpdateService.swift` 在用户手动检查或开启自动检查时读取官方 GitHub 发布信息，并在用户确认后下载发布制品。
2. **仅限公开 API（`BKD-05`）**：**严禁**调用 `dlopen`、`dlsym`、`NSClassFromString` 动态探测私有类或导入自称私有的系统头文件（如 `libproc.h`；读取本进程 CPU 时间一律使用公开 `task_info(TASK_POWER_INFO_V2)`）。
3. **零静默开机自启与常驻守护（`BKD-06`）**：未经 ADR 审批严禁擅自引入 `SMAppService`、LaunchAgent/LaunchDaemon 或无用户感知的后台常驻进程。
4. **零裸标准输出（`BKD-07`）**：生产代码**严禁**使用 `print(`、`debugPrint(`、`NSLog(`（仅 `#if DEBUG` 下的 `ShellSmokeHarness.swift` 用于 `--smoke` 机器可读 JSON 输出例外）；统一使用 `os.Logger(subsystem: "com.willxue.pw.weavepivot", category: ...)`。

---

## 3. Swift 6 并发、Actor 隔离与防竞态规范

1. **隔离域明确划分**：
   - UI 可观察状态（`@Observable` Store / `ApplicationController` / 面板宿主）统一标注 `@MainActor`；
   - 磁盘存储与数据库引擎（`SQLiteAssetRepository`）、插件注册表（`PluginRegistry`）、任务调度（`TaskEngine`）使用 Swift `actor` 保护共享可变状态；
   - `Sendable` 模型优先使用不可变 `struct` / `enum`，`@unchecked Sendable` 仅可用于内部持有锁或由固定隔离域串行访问的桥接类，且必须配注释说明线程安全证明。
2. **异步任务必须可取消且持有弱引用**：
   - 所有轮询循环、防抖任务（如 `searchDebounceTask`、`mistReloadTask`、`appPickerScanTask`）必须保存 `Task` 句柄，在新请求触发与 `deinit` / `onDisappear` 时显式 `.cancel()`；
   - 异步 `Task.sleep` 前后必须通过 `[weak self]` 校验宿主存活并检查 `guard !Task.isCancelled else { return }`。
3. **递增代次令牌防异步回写竞态（`generation: UInt64`）**：
   - 悬停/收起定时器、全库异步检索、截图会话（`SCScreenshotManager` 无中途取消 API）、后台重载任务均必须携带递增 `generation` 令牌；异步结果返回后先校验 `generation == currentGeneration`，过期回调一律丢弃。
4. **防抖期间严禁先清空列表**：
   - 异步全库检索（如 150ms 防抖）必须以 `retainedSearchQuery == trimmedQuery` 门控切换展示数据源，防抖等待期继续保留内存快取同步命中，杜绝击键闪烁或快按回车误触其他命令。
5. **0 Swift 编译器警告铁律**：
   - Debug 单测、Debug App 与 Universal Release 构建必须保持 **0 条 Swift 6 并发/类型警告**（注意三元表达式构造可选 `@MainActor () -> Void` 闭包需显式标注类型与 `{ @MainActor in ... }`）。

---

## 4. 存储、受管缓存与外部原文件非破坏性保护

1. **受管缓存与外部原件物理隔离（ADR-002 / ADR-009）**：
   - 织枢自有数据仅限于 `~/Library/Application Support/WeavePivot/` 下的 SQLite 数据库、UUID 命名 Blob 文件、缩略图缓存及 `Preferences/` 配置；
   - 外部用户文件仅存引用或 Security-Scoped Bookmark；**任何删除、移除、淘汰或一键清空操作绝不允许删除、移动或修改外部原始文件**。
2. **文件权限与符号链接防御**：
   - 偏好与插件配置（`SettingsStore`、`PluginSettingsStore`）必须使用原子写入（临时文件 + `rename`）且权限强制锁定 **`0o600`**；
   - 缓存读写与清理必须防路径穿越，打开受管目录与校验外部 `.weaveplugin` 包时拒绝符号链接（`O_NOFOLLOW` / `isSymbolicLink` 检查），绝不强行删除缓存目录内来历不明的外部文件。
3. **存储降级弹性（`isStorageDegraded`）**：
   - 持久化 SQLite 初始化或迁移失败时，绝不允许崩溃，必须平滑降级至仅内存模式并置 `isStorageDegraded = true`（经 `JadeActionBanner` 提示用户，同时保护用户已有磁盘文件不被覆盖）。
4. **分页与排序正确性**：
   - 倒序分页查询严禁对 `is_pinned DESC, updated_at DESC` 结果直接 `.suffix(limit)`（会截断置顶项），必须先拆分置顶项锚定在前，再对非置顶项切片。

---

## 5. 系统能力桥接与 TCC 权限纪律

1. **被动检查、按需索权（零静默弹窗）**：
   - 页面打开（`onAppear`）或应用激活（`didBecomeActive`）时**只允许被动查询权限状态**（如 `AXIsProcessTrusted()`、`CGPreflightScreenCaptureAccess()`、`NSPasteboard.accessBehavior`），绝不主动触发系统 TCC 弹窗；
   - 首次系统授权请求必须由用户显式点击「开始记录」「请求授权」等动作触发。
2. **剪贴板写入与采集铁律（ADR-013）**：
   - **先构造并校验完整载荷，再调用 `NSPasteboard.prepareForNewContents`**：`prepareForNewContents` 会立即清空原板值，失效文件或损坏数据绝不可进入写板阶段；
   - 写入本机自产内容时必须同步调用 `suppressCurrent()` 防止回环自采；大图手动复制使用 `.currentHostOnly` 避免污染通用剪贴板；
   - 多表示容错回退：同一 `NSPasteboardItem` 遇到 0 字节或损坏的首选表示时，必须继续尝试后续合法候选表示，且原始 RTF/HTML 优先级高于 AppKit 合成空文本；
   - 暂停记录必须在读取正文前拦截，恢复记录与清空历史须立即重设 `changeCount` 基线，严禁回补暂停期内容。
3. **屏幕与几何坐标铁律**：
   - 所有窗口/屏幕几何推导统一使用逻辑点（Points），仅在调用 `ScreenCaptureKit` 输出像素尺寸时乘以 `pointPixelScale`；
   - 刘海屏幕判定必须同时核验 `auxiliaryTopLeftArea` 与 `auxiliaryTopRightArea`；校验屏幕矩形须直接判断 `size.width > 0 && size.height > 0`（防止 `CGRect.width` 自动标准化负尺寸）。
4. **零开销停用（ADR-016）**：
   - 停用任何插件时，必须立即注销其系统全局热键、停止目录监听（如 `SystemScreenshotWatcher`）与观察器，将停用插件后台 CPU 降至 **`0.0%`**。

---

## 6. 日志零隐私与错误脱敏标准

1. 任何 `Logger` 消息与诊断导出 JSON（`buildDiagnosticJSON()`）**严禁**包含用户剪贴板文本、截图/图像字节、OCR 识别文字、文件名或含用户名的完整路径。
2. 所有错误描述写日志前必须经过 **`LogRedactor.redact(...)`** 脱敏处理（如 [ApplicationController.swift](../../WeavePivot/App/ApplicationController.swift#L89)）。
3. 系统 API 失败（如 `CGEvent` 投递、`NSOpenPanel` 取消、SQLite 锁超时）须转化为可理解的本地化提示，绝不吞掉关键状态或伪造成功回执。

---

## 7. 自动化门禁清单

运行 `python3 scripts/check-engineering-standards.py`（或 `xcodebuild test` 中的 `EngineeringStandardsComplianceTests`）自动校验：

- `BKD-01`：`WeavePluginKit/` 零 `SwiftUI` / `AppKit` / `Cocoa` / `WebKit` 导入；
- `BKD-02`：`WeaveKernel/`（除 `StageHosts/` 外）零 `SwiftUI` / `AppKit` / `Cocoa` / `WebKit` 导入；
- `BKD-03`：`Plugins/*` 跨插件符号耦合棘轮门禁（禁止新增超出冻结基线的跨插件引用）；
- `BKD-04`：零未审批联网 API（`URLSession` / `NWConnection` / `CFHTTP*` 等）；
- `BKD-05`：零私有/动态探测 API（`dlopen` / `dlsym` / `NSClassFromString` / `libproc`）；
- `BKD-06`：零未审批开机自启（`SMAppService`）；
- `BKD-07`：生产源码零裸 `print(` / `debugPrint(` / `NSLog(`（`ShellSmokeHarness.swift` 除外）。
