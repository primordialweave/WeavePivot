# 织枢 WeavePivot — Swift 6 内核、服务、桥接与代码审查强制开发标准（Backend / Kernel Standard）

> **文档状态**：正式强制标准（V2.1） · **最后更新**：2026-12-16 · **目标基线**：macOS 26.0+ · Swift 6 Strict Concurrency
> **上位权威**：[AGENTS.md](../../AGENTS.md) · [DECISIONS.md（ADR-001～038）](../decisions/DECISIONS.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [REPOSITORY_STRUCTURE.md](REPOSITORY_STRUCTURE.md) · [05-module-boundaries.md](../architecture/05-module-boundaries.md)
> **自动化门禁**：[scripts/check-engineering-standards.py](../../scripts/check-engineering-standards.py)（49 条全栈机检）与 `PluginContractsAndSettingsTests`
>
> **定位说明**：织枢默认 100% 本地离线运行，无远程云端后端；本标准规范应用内部全部非 UI 生产代码层、跨语言桥接与项目结构卫生——包括 **`WeavePluginKit/`（契约层）**、**`WeaveKernel/`（微内核、存储、权限、快捷键、网络代理、流程与任务引擎）**、**`WeaveServices/`（系统能力桥接）**、**`WeaveJSCWorker/`（沙盒扩展子进程）**、**`Helpers/*`（隔离 Objective-C 桥接）** 与 **`Plugins/*`（10 大物理隔离内置插件）**。

---

## 1. 模块边界与单向依赖铁律（`BKD-01` / `BKD-02` / `BKD-03` / `BKD-08`）

严格遵循微内核 16 模块单向编译期拓扑（6 核心层 + 10 隔离内置插件，另含 3 个 SwiftPM ObjC Helper Target + 1 个 Xcode dylib 隔离桥接）：`WeavePluginKit` ← `WeaveKernelCore` ← `WeaveServices` ← `WeaveFlowEngine` / `WeaveMediaUI` ← `Plugins/*` ← `App/`（8 文件组合根）。

| 目录层级 | 允许导入 | 严禁导入 / 引用 |
|---|---|---|
| **`WeavePivot/WeavePluginKit/`** | `Foundation`、`UniformTypeIdentifiers`（纯值类型、协议、清单校验） | **严禁 `import SwiftUI` / `AppKit` / `Cocoa` / `WebKit`**（`BKD-01`） |
| **`WeavePivot/WeaveKernel/`（除 `StageHosts/` 外）** | `Foundation`、`SQLite3`、`Security`、`CryptoKit`、`Network`、`Carbon.HIToolbox`、`ExtensionFoundation`、`os`、`UniformTypeIdentifiers` | **严禁 `import SwiftUI` / `AppKit` / `Cocoa` / `WebKit`**（`BKD-02`）；**严禁反向引用 `Plugins/*` 具体类型** |
| **`WeavePivot/WeaveKernel/StageHosts/`** | 窗口/面板宿主层，允许 `AppKit` + `SwiftUI` + `QuartzCore` | 仅操作协议化状态与面板几何，严禁直接读写 SQLite、直连具体 `Plugins/*` 或裸用 `.glassEffect`（`BKD-08` / `JUI-13`） |
| **`WeavePivot/WeaveServices/`** | 平台能力适配器，按需导入 `AppKit` / `ScreenCaptureKit` / `Vision` / `ImageIO` / `CoreGraphics` 等 | 严禁反向引用 `App/`、`WeaveDesignSystem`、`WeaveMediaUI` 或具体插件（`BKD-08`） |
| **`WeavePivot/Plugins/<A>/`** | `WeavePluginKit`、`WeaveKernelCore`、`WeaveServices`、`WeaveDesignSystem`、`WeaveFlowEngine`、`WeaveMediaUI` 及专属 ObjC Helper | **严禁引用任何同级插件 `Plugins/<B>/` 类型（编译期 + `BKD-03 = 0`）**；**严禁直接引用 `StageHosts/`（`BKD-08`）**；跨插件协作一律经事件总线、协议契约或 `App/` 8 文件组合根回调完成 |
| **`WeavePivot/App/`（8 文件组合根外）** | 核心 SwiftPM Product、`WeaveMediaUI`、`BuiltInPluginID` | 除 `APP_COMPOSITION_ROOT_ALLOWLIST` 明确登记的 8 处组合根文件外，**严禁直连 `Plugins/*` 具体类型**（`BKD-08`） |

---

## 2. 隐私安全、公开 API 与零静默后台红线（`BKD-04`～`BKD-07`）

1. **零未审批联网（`BKD-04` · ADR-006、ADR-008、ADR-026）**：未经维护者书面评审并写入 `DECISIONS.md`，生产源码**严禁**出现 `URLSession`、`NWConnection`、`NWBrowser`、`CFHTTP*`、`URLConnection` 或任何第三方网络/遥测 SDK。目前仅两处经 ADR 审批白名单：`WeaveKernel/Network/PluginNetworkBroker.swift`（`ADR-026` 逐插件逐域名手动放行 + HTTPS + 反 SSRF + 连接前 DNS IP 钉扎 + Keychain 密钥注入）与 `WeaveServices/AppUpdateService.swift`（`ADR-008` 官方发布检查与用户确认下载）。
2. **仅限公开 API（`BKD-05` · ADR-032）**：Swift 生产源码**严禁**调用 `dlopen`、`dlsym`、`NSClassFromString` 动态探测私有类或导入非公开系统头文件（如 `libproc.h`；读取本进程 CPU 时间一律使用公开 `task_info(TASK_POWER_INFO_V2)`）；受控隔离桥接一律收敛在 `WeavePivot/Helpers/*` 并遵守 `PRJ-01` 归属与 `clang -Werror` 校验。
3. **零静默开机自启与常驻守护（`BKD-06` · ADR-028）**：严禁擅自引入 LaunchAgent/LaunchDaemon 或无用户感知后台常驻进程；仅允许在白名单 `App/ShellWindowController.swift` 中以用户显式勾选的公开 `SMAppService.mainApp` 实现登录自启。
4. **零裸标准输出（`BKD-07`）**：生产代码**严禁**使用 `print(`、`debugPrint(`、`NSLog(`（仅 `#if DEBUG` 下的 `ShellSmokeHarness.swift` 用于 `--smoke` 机器可读 JSON 输出例外）；统一使用 `os.Logger(subsystem: "com.willxue.pw.weavepivot", category: ...)`。

---

## 3. Swift 6 并发、C-ABI 回调、子进程看门狗与硬件能耗规范（`BKD-09`～`BKD-12`）

1. **隔离域明确划分与语法安全红线**：
   - UI 可观察状态（`@Observable` Store / `ApplicationController` / 面板宿主）统一标注 `@MainActor`；磁盘存储（`SQLiteAssetRepository`）、插件注册表（`PluginRegistry`）、任务调度（`TaskEngine`）使用 Swift `actor` 保护可变状态；
   - `Sendable` 模型优先使用不可变 `struct` / `enum`；`@unchecked Sendable` 仅可用于内部持有显式 `NSLock` 或固定串行隔离域的桥接类，并须附带线程安全说明；
   - 非 `View` 类型严禁声明 `@FocusState`（`BKD-09`）；生产代码严禁裸用 `NSApp.` / `NSApp!.`，必须使用安全可选链 `NSApp?.`（`BKD-10`）；校验换行/回车注入时严禁对 `String` 调 `.contains("\r")` 或 `.contains("\n")`（受 Swift 扩展字素簇 `\r\n` 合并影响会漏检），必须遍历 `.utf8` 或 `.unicodeScalars`（`BKD-11`）。
2. **资源释放钩子强制在主类声明（`BKD-12`）**：
   - 凡持有全局/本地 `NSEvent` 监听器、`DispatchSource`、存储型 POSIX 文件描述符或 `CADisplayLink` 的类/`actor`，必须在**主类型声明文件**内显式声明 `deinit` 或 Swift 6 `isolated deinit` 完成回收，严禁把 `deinit` 放进 `extension` 或遗漏注销。
3. **C-ABI 异步回调生命周期铁律（DiskArbitration / CoreGraphics / IOKit / CGEventTap）**：
   - 对可能跨线程或异步派发的原生 C 回调（如 `DARegisterDiskAppearedCallback`、`CGDisplayRegisterReconfigurationCallback`、`IONotificationPort`、`CGEvent.tapCreate`），**严禁直接将 `Unmanaged.passUnretained(self).toOpaque()` 交给 C 运行时**（卸载瞬间队列中仍在排队的回调会解引用已释放对象触发悬垂指针 UAF）。
   - 统一采用锁保护的弱引用盒 `final class CallbackBox`（持 `weak owner` + `isInvalidated` 标志）：停止监听时先 `box.invalidate()`，再从 RunLoop/DispatchQueue 注销回调，并向该派发队列提交一次异步 drain 闭包（在闭包内强持 `box` 直至队列已入队回调全部执行完毕），随后安全释放，实现零 UAF 与零内存泄漏。
4. **子进程、沙盒 Worker 与 Objective-C Helper 边界看门狗**：
   - **有界外部进程调用**：凡通过 `Process` 调用系统工具（如 `system_profiler`）必须走带硬超时的有界执行器（如 `runBoundedProcess(executableURL:arguments:timeoutSeconds:)`），超时先发 `terminate()`，短暂宽限（如 `150 ms`）后强发 `SIGKILL` 并关闭管道，严禁无超时阻塞调用线程；
   - **进程外 `WeaveJSCWorker` 握手与超时解耦**：`WorkerExecutable.swift` 在 JavaScriptCore 初始化完成后须先输出 `{"ready": true}` 就绪帧；宿主 `JSCWorkerProcessClient` 以独立启动预算（如 `10 s`）等待 `ready` 握手，再按严格执行预算（如 `4 s`）约束单次 JS 脚本执行，兼顾满负载冷启动稳定性与死循环快速熔断；
   - **Objective-C Helper 健壮性与强制编译门禁（`PRJ-01`）**：独立执行的 ObjC Helper（如 `WeaveMediaRemoteBridge.m`）必须对 `stdin` 单行帧施加硬长度上限（如 `16 KiB`，超长丢弃整行防 OOM），并对异步框架查询加单次触发超时看门狗（如 `2.5 s` 返回 `timedOut: true`）；所有 `WeavePivot/Helpers/*/*.m` 必须明确归属于 `Package.swift` 目标或 `PBXShellScriptBuildPhase.inputPaths`，并由 `PRJ-01` 强制跑过 `xcrun clang -fobjc-arc -Wall -Wextra -Werror -fsyntax-only`。
5. **硬件扫描能耗与异步竞态防护**：
   - 无线/外设扫描（如 `CBCentralManager.scanForPeripherals`）**严禁无限期常驻扫描**；须采用事件触发的有界突发扫描（如 `8 s` 自动 `stopScan()` + 唤醒通知按需触发），并在 `stopObserving()` 与 `deinit` 中取消全部任务、通知观察器与定时器；
   - 所有防抖/异步检索/截图/后台重载任务须携带递增 `generation: UInt64` 令牌并在 `Task.sleep` 前后检查 `[weak self]` 与 `!Task.isCancelled`；防抖等待期严禁先清空列表，以 `retainedSearchQuery == trimmedQuery` 门控结果切换；
   - Debug、Universal Release 与 SwiftPM 16 模块构建全程保持 **0 Swift 编译器警告**。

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

## 7. 文件命名、仓库卫生与交付前代码审查自查清单（`PRJ-01`～`PRJ-03`）

### 7.1 源码与测试领域命名铁律（`PRJ-03` 机检）
1. **按业务域命名，严禁里程碑前缀**：`WeavePivot/` 与 `Tests/` 下所有 Swift 源文件及 `XCTestCase` 类名**必须表达长期稳定的业务域与职责**（如 `ZhiweiEnvironmentProviders.swift`、`StorageSecurityAndDNSPinningTests.swift`、`FlowBranchingAndAutomationTests.swift`），**严禁出现 `Phase1..N` / `Stage1..N` 等研发阶段编号**（`PRJ-03` 静态门禁自动拦截）。
2. **大文件按域拆分**：生产单文件超 800–1,000 行或单测接近 2,000 行预算时，按 `<PrimaryType>+<Domain>.swift`（如 `ZhiweiPluginTests+HardwareAndSensors.swift`、`ApplicationController+PluginWiring.swift`）拆分；Swift 6 的 `isolated deinit` 与 `@FocusState` 保留在主类型文件内。
3. **保持公开插件命名稳定（KISS）**：避免无功能收益地重命名既有 SwiftPM 公开插件类型或模块边界，降低跨 Target 扰动。

### 7.2 仓库配置与权威文档同步铁律
1. **`.gitignore` 严禁忽略已受控治理文件（`PRJ-03` 机检）**：`HANDOFF.MD`、`AGENTS.md`、`Package.swift` 等受控协作契约严禁写入 `.gitignore`。
2. **结构性变动同批同步文档与 CI**：凡增减 SwiftPM 模块、内置插件、ObjC Helper、机检规则数、动态青玉图标数、SQLite Schema 版本或 `.xcstrings` 分表，必须在**同一变更**中同步 [AGENTS.md](../../AGENTS.md)、[Package.swift](../../Package.swift) 头部注释、[.github/workflows/ci.yml](../../.github/workflows/ci.yml)、[ARCHITECTURE.md](ARCHITECTURE.md)、[REPOSITORY_STRUCTURE.md](REPOSITORY_STRUCTURE.md) 与 [05-module-boundaries.md](../architecture/05-module-boundaries.md)。
3. **注释与 ADR 保持真实一致**：模块功能演进后（如引入 `ADR-032` 隔离桥接），须同步修正过时注释，严禁留下与当前实现矛盾的声明。

### 7.3 交付前代码审查十项自查清单（Pre-Flight Review Checklist）
每次功能落地、架构重构或提交前，逐项核对以下十条高危审查点：
1. **安全与非破坏存储**：无路径穿越/软链覆盖（`O_NOFOLLOW` + 原子写 `0o600`/`0o700`）、无真实密钥或本机路径泄漏（`SEC-01`）、无外部用户原文件破坏。
2. **并发与生命周期**：`@MainActor`/`actor` 边界清晰、所有监听器/`DispatchSource`/FD 在主类声明 `deinit`/`isolated deinit`（`BKD-12`）、异步任务具备取消与 `generation` 防过期回写。
3. **C-ABI 回调安全**：跨线程/异步 C 回调一律采用锁保护弱引用 `CallbackBox` + `invalidate()` + 派发队列 drain，绝不裸传 `Unmanaged.passUnretained(self)`。
4. **能耗与外部进程有界**：无无限常驻蓝牙/硬件扫描，无未设超时的 `Process` 阻塞调用，停用插件后台 CPU 归零。
5. **沙盒 Worker 与 ObjC 桥接健壮**：`WeaveJSCWorker` 维持 `ready` 握手与执行超时分离；`Helpers/*/*.m` 均设输入帧上限与异步查询看门狗，归属 `Package.swift` 或 `PBXShellScriptBuildPhase` 且 `clang -Wall -Wextra -Werror` 0 警告（`PRJ-01`）。
6. **模块与组合根边界**：零跨插件符号耦合（`BKD-03 = 0`）、非 8 文件组合根零直连 `Plugins/*`（`BKD-08`）、`WeaveJSCWorker` 0 SwiftPM 依赖。
7. **命名与体积预算**：新增/重命名文件与 `XCTestCase` 均按业务域命名（无 `Phase*`/`Stage*`，`PRJ-03`），通过 `python3 scripts/wp.py size-audit --strict`。
8. **双语、术语与图标一致**：`L10N-01..04` 全绿（含 `TERMINOLOGY_STANDARD.md` 术语真源）、`sync_jade_catalog.py --check` 100% 同步。
9. **测试卫生与回归覆盖**：零触碰 `NSPasteboard.general`（`TST-01`）、零裸 `NSWindow.close()`（`TST-02`）；并发/C 回调/超时修复须补反复 `start/stop/deinit` 与边界超时回归测试。
10. **文档、CI 与交接同步**：权威文档数字、CI 标签、`.gitignore` 与 [HANDOFF.MD](../../HANDOFF.MD) 踩坑台账与代码现状完全一致。

---

## 8. 自动化门禁清单

运行 `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py`（或 `xcodebuild test` 中的 `PluginContractsAndSettingsTests`）自动校验：

- `BKD-01`：`WeavePluginKit/` 零 `SwiftUI` / `AppKit` / `Cocoa` / `WebKit` 导入；
- `BKD-02`：`WeaveKernel/`（除 `StageHosts/` 外）零 `SwiftUI` / `AppKit` / `Cocoa` / `WebKit` 导入；
- `BKD-03`：`Plugins/*` 跨插件符号耦合归零门禁（`0` 跨插件直接引用）；
- `BKD-04`：零未审批联网 API（仅 `PluginNetworkBroker.swift` 与 `AppUpdateService.swift` 白名单）；
- `BKD-05`：零私有/动态探测 API（`dlopen` / `dlsym` / `NSClassFromString` / `libproc`）；
- `BKD-06`：零未审批开机自启（仅 `ShellWindowController.swift` 的 `ADR-028` 用户主动勾选 `SMAppService.mainApp` 白名单）；
- `BKD-07`：生产源码零裸 `print(` / `debugPrint(` / `NSLog(`（`ShellSmokeHarness.swift` 除外）；
- `BKD-08`：跨层模块边界门禁（`WeaveMediaUI` DAG、`App/` 8 文件组合根、`Plugins/* × StageHosts` 零耦合）；
- `BKD-09`：非 `View` 生产类型严禁声明 `@FocusState`；
- `BKD-10`：生产 Swift 严禁裸用 `NSApp.` / `NSApp!.`（强制使用 `NSApp?.`）；
- `BKD-11`：严禁对 `String` 调用 `.contains("\r")` / `.contains("\n")`（须用 `.utf8` / `.unicodeScalars`）；
- `BKD-12`：持有 `NSEvent` 监听、`DispatchSource` 或存储型 POSIX FD 的类/`actor` 必须在主类声明 `deinit` / `isolated deinit`；
- `PRJ-01`：`Package.swift` 16 模块、`WeavePivot.xcodeproj` 同步目录与 `WeavePivot/Helpers/*/*.m` 归属及 `clang -Werror -fsyntax-only` 门禁；
- `PRJ-02`：严禁打包第三方字体文件（`.ttf`/`.otf`/`.ttc`/`.woff`/`.woff2`）；
- `PRJ-03`：领域命名与仓库卫生门禁（`WeavePivot/` 与 `Tests/` 禁 `Phase\d+`/`Stage\d+` 文件名与 `XCTestCase` 类名；`.gitignore` 禁忽略 `HANDOFF.MD`/`AGENTS.md`/`Package.swift`）；
- `SEC-01`：零本机真实 `/Users/<user>` 路径、零内嵌 PEM 私钥与 API Token。
