# 织枢 WeavePivot — 系统技术架构设计说明书 V2.6 正式定稿

> **文档版本**：V2.6 正式定稿 · **最后更新**：2026-12-16 · **适用范围**：正式生产工程（`WeavePivot/`、`Package.swift` 与 `Tests/`）
> **系统与编译基线**：**macOS 26.0+**（Tahoe 及以上） · **Swift 6 严格并发安全模式** · **SwiftUI + AppKit + Liquid Glass**
> **工程现状说明**：根工程 `WeavePivot.xcodeproj`（版本 `0.2.0` / Build `103`）与本地编译期边界清单 `Package.swift` 已完成 M0–M8 全量工程、剪贴板/金纬 39/39（含 P0–P2）、织岛 3.0/4.5、织流 V2、双引擎安全外部扩展底座、敛星菜单栏治理（`WeaveMenuBarPlugin`，含 macOS 27+ 原生逐应用开关）、知微系统态势（`WeaveZhiweiPlugin`，含硬件 HUD / 蓝牙耳机 / 四层来源校验下载追踪 / AI Coding Agent 本地 `AF_UNIX` 双向审批）及全栈架构硬化（`ADR-001～038`）。日常 Swift 6 并发、16 模块单向依赖、存储非破坏性、TCC 零静默弹窗、日志脱敏、领域命名（`PRJ-03`）与 **49 条**全栈机检红线见 [SWIFT_BACKEND_STANDARD.md](SWIFT_BACKEND_STANDARD.md) 与 [docs/architecture/00-architecture-overview.md](../architecture/00-architecture-overview.md)。

---

## 1. 架构目标与五大核心原则

1. **纯净分层与编译期单向依赖**：通过 `Package.swift` **16 模块**无环图（**6 核心层**：`WeavePluginKit → WeaveKernelCore → WeaveServices → WeaveFlowEngine`、`WeaveDesignSystem → WeavePluginKit`、`WeaveMediaUI → {WeavePluginKit, WeaveKernelCore, WeaveServices, WeaveDesignSystem}` + **10 物理隔离内置插件**，另含 3 个独立 ObjC Helper Target）加 `BKD-01..12` 静态门禁双重锁定边界；UI 视图层严禁直接执行 `NSPasteboard` 轮询、同步磁盘 I/O、`ScreenCaptureKit` 索权或 SQLite 事务。
2. **Swift 6 编译期并发安全与故障隔离**：领域模型全面遵循 `Sendable`；可变仓储与底层服务采用 `actor` 或显式 `NSLock` 隔离；所有窗口宿主、协调器与动效驱动标注 `@MainActor` 并配备 `isolated deinit` 生命周期清理；插件激活与活翼查询采用 `SingleShotGate` 超时隔离，防止不协作插件拖垮宿主。
3. **纯函数式可测状态机**：织岛状态与弹性几何（`IslandStateMachine` / `IslandLayoutEngine` / `IslandBentoGridSolver`）、壳层状态（`ShellState`）、截图会话（`CaptureSession`）与剪贴板准入策略均为零 UI 依赖纯值类型，无需启动真实窗口即可完成确定性单元测试。
4. **macOS 26+ 原生光学直通与单一真源令牌**：悬浮层直接使用 `GlassEffectContainer`、`glassEffect(_:in:)`、`glassEffectID` 与 `NSGlassEffectView`（统一收口于 `DesignSystem/`，`JUI-13`）；色彩、字阶与焦点环统一收敛至 `JadePalette`（含浅/深 × 标准/增强对比度四象限 WCAG AAA 校验）与 `@Environment(\.jadeTypography)`，开发样板与遗留 `Weave*` 桥接经 `#if DEBUG || WEAVE_DEV_UI` 在 Release 中剥离。
5. **非破坏性数据边界与纵深安全**：严格区分「受管自有二进制缓存（Owned Blob）」与「外部用户文件引用（External Reference）」，底层存储强制目录 FD + `O_NOFOLLOW` + `0o600`/`0o700` 原子替换；外部插件默认零联网，出站请求一律经宿主 `PluginNetworkGateway`（HTTPS + 反 SSRF + 连接前 DNS IP 钉扎 + Keychain `{{secret:...}}` 注入）统一代理。

---

## 2. 微内核清洁架构与编译期 16 模块 DAG

> **权威目录契约**：物理路径以 [REPOSITORY_STRUCTURE.md](REPOSITORY_STRUCTURE.md) 第 1 节为唯一基准（`395` 份生产 Swift 源文件 = 主应用与 SwiftPM `393` 份 + 独立沙盒进程 `WeaveJSCWorker` `2` 份，另含 `4` 个隔离 Objective-C Helper 桥接文件）。

```mermaid
flowchart TB
    subgraph APP_ROOT["应用组合根与外围宿主 (@MainActor · BKD-03 = 0 跨插件零耦合 · BKD-08 组合根边界)"]
        APP["App/ + App/Settings/ (ApplicationController 8 文件组合根 / 设置 / AppIntents)"]
        STAGE["WeaveKernel/StageHosts/ (织岛 / 金纬 / 轻浮窗 / 游离织囊 / 贴屏 / 飞线)"]
        HELPERS["Helpers/* (3 个 SwiftPM ObjC Helper + 1 个 Xcode dylib 隔离桥接)"]
        WORKERS["进程外扩展隔离层\n(WeaveJSCWorker App Sandbox 子进程 + ExtensionKit 双向 JSON-Data XPC)"]
    end

    subgraph SPM_DAG["Package.swift 编译期单向 16 模块 DAG (6 核心层 + 10 隔离内置插件 · Swift 6 Strict Concurrency)"]
        PLUGINS["L4 · 10 大物理隔离内置插件\n(Desk / Clipboard / Capture / Flow / ArchiveConvert / QuickNote / Calendar / MediaControl / MenuBar / Zhiwei)"]
        MEDIA_UI["L3b · WeaveMediaUI\n(共享富媒体预览 / 非破坏矢量标注 UI)"]
        FLOW_ENG["L3a · WeaveFlowEngine\n(TaskEngine actor / WorkflowOrchestrator / 统一算子校验)"]
        DS["L2b · WeaveDesignSystem\n(JadePalette 四象限令牌 / 242 动态玉器图标 / 5 层表面)"]
        SERVICES["L2a · WeaveServices\n(Pasteboard / ScreenCaptureKit / Vision OCR / ImageIO / SafeZip / 离线智能 / 加密备份)"]
        KERNEL["L1 · WeaveKernelCore (零 UI 导入)\n(SQLite v8 FTS5 + ManagedBlobStore / PluginRegistry / CapabilityGate / PluginNetworkGateway / Shortcuts)"]
        PKIT["L0 · WeavePluginKit (纯 Foundation · 零 UI 导入)\n(WeaveAsset / PluginManifest V2 / 16 大贡献点契约 / IslandPreferences / 声明式 UI 节点)"]
    end

    APP --> STAGE
    APP --> PLUGINS
    APP --> DS
    APP --> FLOW_ENG
    APP --> MEDIA_UI
    STAGE --> DS
    STAGE --> KERNEL
    STAGE --> MEDIA_UI
    PLUGINS --> DS
    PLUGINS --> FLOW_ENG
    PLUGINS --> MEDIA_UI
    PLUGINS --> SERVICES
    PLUGINS -.->|"受控隔离桥接"| HELPERS
    KERNEL -.->|"IPC / XPC 宿主代理"| WORKERS
    MEDIA_UI --> DS
    MEDIA_UI --> SERVICES
    MEDIA_UI --> KERNEL
    MEDIA_UI --> PKIT
    DS --> PKIT
    FLOW_ENG --> SERVICES
    FLOW_ENG --> KERNEL
    FLOW_ENG --> PKIT
    SERVICES --> KERNEL
    SERVICES --> PKIT
    KERNEL --> PKIT
```

---

## 3. 核心领域模型与协议契约（`WeavePluginKit`）

### 3.1 统一素材实体（`WeaveAsset`）
- `id: UUID`：全局稳定唯一标识（重复复制命中去重时保持原 ID 不变）。
- `kind: AssetKind`：`.text` / `.image` / `.file` / `.link`（支持单文件与多文件原子组 `isMultiFileBundle`）。
- `scopes: Set<RetentionScope>`：`.clipboardHistory`（30 天 / 500 条滚动淘汰，置顶与归属收藏板项豁免）、`.deskResident`（织台常驻）或双域共享。
- `payloadLocation: PayloadStorageLocation`：
  - `.inlineText(String)`：轻量文本直接入库并写入 FTS5 索引；
  - `.managedBlob(blobID: UUID, fileExtension: String)`：存于自有 `ManagedBlobs/`，删除记录时事务同步回收；
  - `.externalReference(bookmarkData: Data, lastKnownPath: String)`（及多文件引用数组）：指向用户外部原件，**任何删除、淘汰或一键清空操作绝不触碰外部原文件（`ADR-009`）**。
- `contentFingerprint: String`：规范化类型与载荷 SHA-256 摘要；辅以 `smartGroup`、`pinyinIndex` 与 `boardIDs`（SQLite `v8` schema）。
- `sourceBundleID: String?` 与 `sourceAvailability: SourceAvailability`（未知来源保持 `nil`，绝不伪造）。

### 3.2 插件三元契约与任务模型
- **`WeavePlugin` & 16 大贡献点（`ADR-016` / `ADR-022` / `ADR-025` / `ADR-026`）**：涵盖 `ShortcutContributing`、`SettingsContributing`（声明式 Schema + 内置原生视图双轨）、`IslandWidgetContributing`（`4×2` Bento 微件 + 独立舱 + 静默活翼）、`FlowStepExecuting`、`ToolboxToolContributing`、`AssetTransformContributing`、`ContextSuggestionContributing`、`WorkspaceSearchContributing`、`ClipboardPolicyContributing`、`DiagnosticContributing` 与 `DeepLinkContributing`。
- **`TaskRecord`**：与织岛六态完全正交解耦（`ADR-012`），`Esc` 收起面板绝不中断后台任务，完成通知绝不抢占前台焦点。

---

## 4. 存储、并发与安全纵深护栏

1. **SQLite `v8` FTS5 + 离池压缩互斥（`SQLiteAssetRepository`）**：
   - 采用系统内置 `libsqlite3`（WAL + 外键 + FTS5 `rowid` 对齐表 + `v1 → v8` 幂等迁移；仅内存模式切换为 `:memory:`）；
   - `compactClipboardHistoryAsync()` 在独立 `.utility` 串行队列执行 `VACUUM;`、`realignFTSRowidsStatic` 与 `sqlite3_wal_checkpoint_v2(..., SQLITE_CHECKPOINT_TRUNCATE)`，所有数据库入口统一经 `try await openHandle()` 等待 `isCompacting == false`，在释放 Swift 协作线程池的同时彻底杜绝 `actor` 重入事务冲突；
   - 初始化或迁移异常时平滑回退内存仓储并置 `isStorageDegraded = true`，保护磁盘原库不被覆盖。
2. **POSIX 防穿越受管存储（`ManagedBlobStore` / `POSIXAtomicFileStore`）**：
   - 应用私有目录强制目录 FD + `O_NOFOLLOW` + `fstat` 硬链接计数校验 + `0o600`/`0o700` 临时文件原子 `rename`；
   - 用户自选导出路径（如 `.weaveclip` 加密备份、ZIP 解压）独立校验 `lstat` 拒绝软链且绝不篡改用户父目录权限。
3. **双引擎外部插件隔离与受控网络代理（`ADR-026` / `ADR-027`）**：
   - **`WeaveJSCWorker`**：独立可执行文件，启用 Hardened Runtime 与 OS `com.apple.security.app-sandbox`（无网络、无文件读写 entitlement），仅经单帧限长标准流 JSON IPC 与宿主通信；
   - **`ExtensionKitHostPlugin`**：基于 `AppExtensionProcess` 与纯 `Data` JSON 信封双向 `NSXPCConnection`，绑定一次性会话令牌与真实 `pluginID` 校验回调权限；
   - **`PluginNetworkGateway` & `PluginSecretStore`**：全仓唯一允许调用网络栈的受审网关（`BKD-04`），默认关闭，逐插件逐域名手动放行，强制 HTTPS、反私网/链路本地/IPv4-mapped IPv6 SSRF、连接前 DNS IP 钉扎、302 逐跳复检、雾隐联动熔断，并由宿主从 Keychain 注入 `{{secret:<key>}}` 请求头；
   - **`PluginCatalogVerifier` & `PluginBundleDigest`**：基于 `CryptoKit` Ed25519 验签后解码（Verify-Before-Decode）与防软链递归 SHA-256 包摘要核验。

---

## 5. 五大核心业务端到端数据流

1. **剪贴板与金纬流**：`AdaptivePasteboardObserver` 感知变更 → 暂停/敏感类型/排除应用/雾隐门禁 → 多表示容错回退提取（含 RTF/HTML 双轨与多文件组）→ 指纹去重与 SQLite `v8` 入库 → 触发离线 Vision OCR 与防回环自动化规则 → 同步刷新剪贴板中枢、「金纬（Weave Weft）」器物悬带与 `⌥⇧V` 光标轻浮窗。
2. **区域/长图/录屏采集流**：`⇧⌘6` 或入口触发 → 被动检查 `CGPreflightScreenCaptureAccess()` → 多屏逻辑点选区转像素裁剪 → `SCScreenshotManager` / 滚动拼接 / `SCStream` 录制 → 液态玻璃快览条、非破坏标注工坊、「青玉贴屏」或经「归岛飞线」落入织台。
3. **织台暂存与书函分册流**：拖入或游离织囊收集 → 按策略保存外部 Bookmark 引用或受管副本 → 异步限流生成内存/磁盘缩略图（含多文件组「玉别书函」前 3 册扇形微缩画片与索引级 Quick Look）→ 原生 `NSItemProvider` 跨应用无损拖出。
4. **统一织流编排流（`ADR-023`）**：显式输入源（织台/剪贴板/金纬右键/织岛 Drop-to-Flow/快捷键/`AppIntents`）→ `WorkflowValidator` 端口 `UTType` 校验 → `WorkflowOrchestrator` 串行调度流式 `PluginFlowItem`（大载荷溢出至 `0o700` 受管临时文件并自动回收）→ 输出落盘/写板与 `0o600` 脱敏轨迹记录。
5. **原子清空与启动自愈流**：显式 SQLite 事务移除目标记录并汇总无引用 UUID Blob → 安全清理受管 Blob 与缩略图（外部用户原件零触碰）→ 重置粘贴板 `changeCount` 基线；冷启动后台异步执行孤儿 Blob 对账与过期留存裁剪。

---

## 6. M0 ～ `0.2.0` 落地演进与最新工程基线（2026-12-16）

- **M0 → M8 & 专项路线收官**：完成 macOS 26.0+ Swift 6 壳层、Brand V3 品牌资产、`242` 枚动态青玉图标、`10` 份分域 `.xcstrings`（`2,996` 中英文词条）、剪贴板 P0–P2 全量 `39/39`（收藏板、模板变量、自动化规则、`.weaveclip` `AES-256-GCM` 离线加密备份、光标轻浮窗、端侧离线自然语言检索）、截图工坊 `22/22`、工具箱 `21/21`、织流 V2 单引擎工坊、织岛 3.0/4.5（玄曜黑金 Bento 微件 + 独立舱 + `QuickNote` / `Calendar` / `MediaControl`）、敛星菜单栏治理（`WeaveMenuBarPlugin`，含 macOS 27+ 原生逐应用开关 `ADR-037`）、知微系统态势（`WeaveZhiweiPlugin`，含音量/亮度/背光 HUD、蓝牙耳机、四层下载来源核验与 AI Coding Agent 本地 `AF_UNIX` 双向审批 `ADR-038`）及 `ADR-026` 受控插件联网与 Ed25519 离线签名目录。
- **Phase 0 ～ Phase 6 及后续全栈架构硬化（`ADR-027`～`ADR-038`）**：
  - 将 `Package.swift` 编译期单向 DAG 演进至 **16 模块**（6 核心层 + 10 隔离内置插件，另含 3 个独立 ObjC Helper Target）并与 Xcode 16+ `PBXFileSystemSynchronizedRootGroup` 同步对齐；
  - 消除全部已确认 P0/P1/P2 安全与并发隐患（DNS 重绑定钉扎、XPC 会话令牌、不协作任务 `SingleShotGate`、SQLite `v8` FTS5 `rowid` 对齐与离池 `VACUUM` 重入门控、活翼刷新代次竞态、环境光误弹与 `~/Downloads` 非下载误报抑制）；
  - 完成 `Jade*` 唯一真源收敛与 `#if DEBUG || WEAVE_DEV_UI` Release 裁剪，全栈工程门禁升级至 **49 条规则**（`15 UI + 12 BKD + 12 MOT + 2 TST + 4 L10N + 3 PRJ + 1 SEC`）。
- **当前代码库规模与自动化门禁覆盖（`0.2.0` Build `103`）**：
  - 全栈静态工程门禁：`python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py` **49 条规则**扫描全仓 `485` 份 Swift 源文件（`395` 生产 + `90` 测试）；
  - SwiftPM 16 模块编译与核心测试：`swift build && swift test` 覆盖 `16` 模块 + `3` ObjC Helper + `WeaveCoreTests`（`16` 套件 / `140` 项无头测试，0 警告）；
  - 原生 Xcode 测试矩阵：`WeavePivotTests` 覆盖 `61` 套件 / `977` 项隔离单测（`WeavePivot.xctestplan` Default / `Coverage` / `TSan` 三套计划分离）；
  - 原生冒烟与双架构打包：`WeavePivot --smoke` + `python3 scripts/wp.py package`（Universal `arm64 + x86_64`，`minos 26.0`，主程序 + `WeaveJSCWorker` 双二进制 Hardened Runtime 与沙盒权限核验）。
- **诚实未执行边界（Not Run）**：真实 Apple Developer ID 证书公证装订（需维护者本机钥匙串凭据）、开启系统级增加对比度/降低透明度/减少动态效果/VoiceOver 的人工逐屏走查、Instruments GUI 长稳剖析，以及 `macOS 26.0` 最低基线与 Intel `x86_64` 物理真机运行（详见 [docs/architecture/12-acceptance-criteria.md](../architecture/12-acceptance-criteria.md)）。
