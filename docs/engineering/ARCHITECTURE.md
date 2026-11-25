# 织枢 WeavePivot — 系统技术架构设计说明书 V2.0 正式定稿

> **文档版本**：V2.0 正式定稿 · **最后更新**：2026-11-18 · **适用范围**：正式生产工程（`WeavePivot/` 与 `Tests/`）
> **系统与编译基线**：**macOS 26.0+**（Tahoe 及以上） · **Swift 6 并发安全模式** · **SwiftUI + AppKit + Liquid Glass**
> **工程现状说明**：根工程 `WeavePivot.xcodeproj` 已完成 M0 原生生命周期壳层落地（详见 [M0_NATIVE_BASELINE.md](M0_NATIVE_BASELINE.md)）；M2–M5 各业务与领域模块严格按本架构渐进构建。

---

## 1. 架构目标与五大核心原则

1. **纯净分层与单向依赖**：UI 视图层严禁直接执行 `NSPasteboard` 轮询、磁盘文件 I/O、`ScreenCaptureKit` 权限请求或数据库事务；一切有副作用的平台操作必须封装在基础设施协议背后。
2. **Swift 6 编译期并发安全**：领域模型全面遵循 `Sendable`；可变仓储与底层服务采用 `actor` 隔离；所有窗口协调器、视图模型与动效驱动标注 `@MainActor`；全面采用 `async/await`、`AsyncStream` 与 `@Observable`，摒弃早期概念图提及的旧式全局无类型 `Combine` 事件总线。
3. **纯函数式可测状态机**：织岛状态流转（`IslandStateMachine`）、壳层状态（`ShellState`）、截图会话（`CaptureSession`）与剪贴板准入策略均设计为零 UI 依赖的纯值类型结构，无需启动窗口即可完成确定性单元测试。
4. **macOS 26+ 原生光学直通**：直接使用 `GlassEffectContainer`、`glassEffect(_:in:)`、`glassEffectID` 与 AppKit `NSGlassEffectView` 构建悬浮导航层，同时内置「降低透明度」与「减少动态效果」降级分支。
5. **非破坏性数据边界**：严格区分「受管自有二进制缓存（Owned Blob）」与「外部用户文件引用（External Reference）」，底层存储拒绝符号链接穿越与静默覆盖。

---

## 2. 四层清洁架构拓扑

> **2026-11-24 裁决（ADR-016 裁决补充）**：目录结构采用微内核加插件，物理路径以 [REPOSITORY_STRUCTURE.md](REPOSITORY_STRUCTURE.md) 第 1 节为准。下图的四层说明的是依赖方向，图中标注已换成实际目录。

```mermaid
flowchart TB
    subgraph UI["表现与窗口层 (Presentation & Window Hosting · @MainActor)"]
        APP["App 组合根 (WeavePivotApp / MenuBar / Hub NavigationSplitView)"]
        ISL["WeaveKernel/StageHosts 织岛舞台 (NSPanel + NotchRestingShape + Liquid Glass)"]
        DESK["Plugins/DeskPlugin (网格/列表 + 悬浮胶囊栏 + BatchActionBar)"]
        CLIP["Plugins/ClipboardPlugin (悬浮快取面板 + 历史视图)"]
        CAP["Plugins/CapturePlugin (区域框选遮罩 + 液态玻璃预览条)"]
        FLOW["WeaveKernel/FlowEngine (V0.2 预设工作流 / V0.3 可配置编排)"]
        DS["DesignSystem (液态青玉令牌 / 12 大原生组件 / WeaveIcons)"]
    end
    subgraph APP_LAYER["应用编排层 (WeaveKernel)"]
        SM["纯状态机 (IslandStateMachine / CaptureSession)"]
        UC["用例协调器 (CollectClip / CaptureRegion / DeskExport)"]
        TE["内部异步任务引擎 (TaskEngine actor · TASK-01)"]
    end
    subgraph DOMAIN["纯领域核心层 (WeavePluginKit · 零 AppKit/SwiftUI 依赖 · Sendable)"]
        ENT["核心实体 (Asset / TaskRecord / UserSettings / PermissionState)"]
        PROTO["领域接口 (AssetRepository / ClipboardObserving / ScreenCapturing)"]
    end
    subgraph INFRA["基础设施适配层 (WeaveKernel/Storage 与平台适配器 · Actor 隔离)"]
        DB["本地索引数据库 (SQLite FTS5 · ADR-020)"]
        BLOB["UUID 受管二进制与缩略图缓存池 (POSIX O_NOFOLLOW)"]
        PB["粘贴板适配器 (自适应观察 + 多表示容错回退)"]
        SCK["截图与识别适配器 (ScreenCaptureKit + Vision OCR)"]
    end
    UI --> APP_LAYER
    UI --> DS
    APP_LAYER --> DOMAIN
    INFRA -.->|"实现协议"| PROTO
    APP -->|"依赖注入装配"| INFRA
```

---

## 3. 核心领域模型与协议契约（`WeavePluginKit`）

### 3.1 统一素材实体（`Asset`）
- `id: UUID`：全局稳定唯一标识（重复复制命中去重时保持原 ID 不变）。
- `kind: AssetKind`：`.text` / `.image` / `.file` / `.link`。
- `scopes: Set<RetentionScope>`：标识该素材属于 `.clipboardHistory`（受 30 天 / 500 条滚动淘汰约束）、`.deskResident`（手动暂存常驻）或两者兼有。
- `payloadLocation: PayloadStorageLocation`：
  - `.inlineText(String)`：轻量文本直接入库索引；
  - `.managedBlob(blobID: UUID, fileExtension: String)`：存于自有受管缓存池，删除记录时事务同步清除；
  - `.externalReference(bookmarkData: Data, lastKnownPath: String)`：指向外部用户原文件，删除织枢记录时**绝不触碰原文件**。
- `contentFingerprint: String`：规范化类型与载荷的 SHA-256 摘要，用于幂等去重与完整性校验。
- `sourceBundleID: String?`：仅在启发式可判定时记录，未知时为 `nil`，绝不伪造归属。
- `isPinned: Bool` 与 `sourceAvailability: SourceAvailability`（`.available` / `.missingExternalFile`）。

### 3.2 异步任务与偏好设置契约
- **`TaskRecord`**：包含 `id`、`kind`、`inputAssetIDs`、`state`（`queued`/`running`/`succeeded`/`failed`/`cancelled`）、`progress: Double?`、`isCancellable`、`outputAssetIDs` 与用户可读错误摘要。**任务生命周期与织岛可视状态完全独立**。
- **`UserSettings`（固化 ADR-009 默认值）**：剪贴板默认开启本地持久化（`30 天` / `500 条` / 单条 `≤ 10 MB` / 二进制池软上限 `512 MB`），支持一键切换「仅内存模式」；外部文件拖入织台默认保存引用；全局热键默认配置无冲突组合（`⌥Space` / `⇧⌘V` / `⇧⌘6` / `⇧⌘D`）。

---

## 4. 核心基础设施协议与并发安全策略

### 4.1 标准服务接口定义
```swift
public protocol AssetRepository: Sendable {
    func upsert(_ asset: Asset) async throws -> Asset
    func query(_ filter: AssetQuery) async throws -> [Asset]
    func remove(ids: Set<UUID>) async throws         // 同步清除自有缓存，绝不删除外部原文件
    func clearClipboardHistory() async throws        // 原子清空未转入织台的剪贴板记录及 Blob
    func reconcileOrphanedBlobs() async throws -> Int
}

public protocol ClipboardObserving: Sendable {
    func start() async
    func pause(duration: TimeInterval?) async        // 暂停前立即停止正文读取并记录状态
    func resume() async                              // 重置 changeCount 基准，防止回溯补采
    func stop() async
}

public protocol TaskExecuting: Sendable {
    func submit(_ request: TaskSubmission) async -> UUID
    func cancel(id: UUID) async
    func snapshots() -> AsyncStream<[TaskRecord]>
}
```

### 4.2 并发、存储与安全护栏
1. **零主线程阻塞**：`NSPasteboard` 大载荷字节提取、`ImageIO` 缩略图下采样、`SCScreenshotManager` 异步截图、`Vision` 文本识别与磁盘写入一律在独立 `actor` 或结构化并发后台任务中执行；主线程仅接收轻量不可变视图状态。
2. **双层本地持久化架构**：
   - **结构化索引层**：采用系统原生 **SQLite（`libsqlite3` 配 FTS5 中英文全文索引，ADR-020 锁定）** 存储元数据，存放于 `~/Library/Application Support/WeavePivot/Database/`；开启「仅内存模式」时切换为纯内存 `:memory:` 数据库实例。
   - **UUID 受管二进制池**：截图 PNG、剪贴图片与富文本原始流以 `<UUID>.<ext>` 存入 `ManagedBlobs/`；继承 M1b 已验证的目录文件描述符（Directory FD）+ `O_NOFOLLOW` + 原子重命名（Atomic Rename）防护机制，杜绝符号链接劫持与半写入损坏。
3. **跨应用文件引用**：外部拖入文件默认生成 Bookmark 数据与类型元数据，读取预览时校验可访问性；失联时返回 `.missingExternalFile` 状态供界面引导重定位。

---

## 5. 五大核心业务端到端数据流

1. **剪贴板采集流**：`AdaptivePasteboardObserver` 感知 `changeCount` 变化 → 检查未暂停 → 检查敏感标记（`Concealed`/`Transient`）与排除应用 → **按优先级遍历多表示并跳过空/坏表示回退读取有效数据** → 计算 SHA-256 指纹 → `AssetRepository.upsert`（执行 30 天 / 500 条 / 512 MB 配额裁剪）→ 推送 `@Observable` 快照刷新 UI（零焦点抢占）。
2. **区域截图流**：用户按 `⇧⌘6` 或点击入口 → `CGPreflightScreenCaptureAccess()` 检查授权（未授权则打开引导面板）→ 展示单屏/当前屏框选器 → AppKit 点坐标转换为 `SCDisplay` 顶部原点点坐标与像素宽高 → `SCScreenshotManager.captureImage` → 呈现液态玻璃预览条 → 用户选择复制（`currentHostOnly`）/ 另存为 / 收入织台。
3. **织台拖入与拖出流**：外部拖入 → 校验 `UTType` → 记录文件引用或写入受管缓存 → 后台生成高清缩略图 → 展示 `AssetTile`；向外拖出 → 构造 `NSItemProvider` 按目标兼容类型异步供应数据流或文件 URL。
4. **原子清空与启动自愈流**：用户确认「清空历史」→ 数据库事务移除目标记录并收集关联 `blobID` → 安全删除对应 UUID 二进制与缩略图 → 重置粘贴板 `changeCount` 防止重复采集当前剪贴项；应用每次冷启动后台异步扫描并对账清理无主孤儿缓存。
5. **织流执行流（V0.2+）**：选中预设工作流 → `TaskEngine` 按步骤顺序调度子处理器（采集 → OCR/转换 → 清洗 → 剪贴板/目录输出）→ 每步检查 `Task.isCancelled` → 输出结果记录。

---

## 6. M0 已落地开发基线与 M2 迁移衔接

- 当前仓库根工程 `WeavePivot.xcodeproj` 已实现 `WeavePivotApp`、`ApplicationController`、`ShellState`、`ShellMenuController`、`ShellWindowController` 与中英文 `Localizable.xcstrings`，不含任何 `poc/` 代码耦合（验证记录见 [M0 报告](../testing/reports/2026-11-17/M0-NATIVE-SHELL.md)）。
- **进入 M2 正式开发的首要架构动作**：
  1. 将 `WeavePivot.xcodeproj` 的 `MACOSX_DEPLOYMENT_TARGET` 从临时 `14.4` 正式上调至 **`26.0`**，启用 Swift 6 严格并发检查与正式 Bundle ID `com.willxue.pw.weavepivot`（维护者 2026-11-25 指定）；
     - **2026-11-25 进度**：部署目标 `26.0` 与 Swift 6 语言模式已完成（[实测报告](../testing/reports/2026-11-25/M2-SHELL-SWIFT6.md)）；同日第二刀切换到正式 Bundle ID，并把壳层迁到 `@Observable`（[实测报告](../testing/reports/2026-11-25/M2-BUNDLE-OBSERVABLE.md)）。
  2. 建立 `DesignSystem` 模块（落地液态青玉语义令牌、`GlassEffectContainer` 封装与 `WeaveIcons`），将菜单栏图标切换为品牌 V2 的矢量原生模板；
     - **2026-11-25 进度**：已落地语义令牌（[M2-DESIGN-TOKENS.md](../testing/reports/2026-11-25/M2-DESIGN-TOKENS.md)）、字体/动效桥接与 `WeaveIcons`（[M2-UNBLOCKED-FOUNDATIONS.md](../testing/reports/2026-11-25/M2-UNBLOCKED-FOUNDATIONS.md)）、`Assets.xcassets` 品牌图标及 12 大原生 Liquid Glass 组件（[M2-ASSETS-AND-COMPONENTS.md](../testing/reports/2026-11-25/M2-ASSETS-AND-COMPONENTS.md)），并进一步将菜单栏图标放大升级为收紧 `viewBox` 的 `26×16 pt` 纯矢量 SVG 模板；图标与组件真机目视待完成。
  3. 按 [REPOSITORY_STRUCTURE.md](REPOSITORY_STRUCTURE.md) 的晋升六步法将 M1 验证成熟的几何与状态机逻辑重构迁入 `WeavePluginKit/`、`WeaveServices/`、`WeaveKernel/StageHosts/` 与 `DesignSystem/`。
     - **2026-11-25 进度**：已落地 `WeavePluginKit/` 最小契约、`WeaveKernel/Registry/PluginRegistry`、`WeaveKernel/Security/CapabilityGate`、`WeaveKernel/Shortcuts/`（`CORE-02` + `SIG-06` `⇧⌘M`）、`WeaveKernel/FlowEngine/TaskEngine`、`WeaveServices/`（`PointerSampler` + `HapticsService` + `PasteboardBroker` + `CaptureBroker`）、**织岛正式舞台 `WeaveKernel/StageHosts/`**（[M2-ISLAND-STAGE.md](../testing/reports/2026-11-25/M2-ISLAND-STAGE.md)）、**M3 存储底座与 `Plugins/ClipboardPlugin/`**（[M3-STORAGE-CLIPBOARD.md](../testing/reports/2026-11-25/M3-STORAGE-CLIPBOARD.md)），以及 **M4 `Plugins/CapturePlugin/` 与 `Plugins/DeskPlugin/` 完整闭环**（[M4-CAPTURE-DESK.md](../testing/reports/2026-11-25/M4-CAPTURE-DESK.md)，尚未提交）。V0.1 全功能切片代码已齐备，下一步将进入 M5 稳定化与实机公证准备。
