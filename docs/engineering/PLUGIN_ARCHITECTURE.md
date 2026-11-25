# 织枢 WeavePivot — 微内核与「一切皆插件」架构设计说明书 V2.2

> **文档版本**：V2.2（2026-11-25 裁决已正式将第 6–11 节并入 ADR-016，外部扩展开放时间统一为 V1.x） · **最后更新**：2026-11-25 · **适用范围**：`WeaveKernel`、`WeavePluginKit`、`WeaveServices`、全部内置业务插件与未来外部扩展生态
> **核心理念**：**微内核搭台，一切皆插件（Microkernel Host, Everything is a Plugin）** —— 从 V0.1 第一行正式业务代码起，剪贴板、区域截图、织台暂存、离线 OCR、归档转换乃至未来的开发者状态监控均作为遵循统一契约的独立插件运行于织枢微内核之上。

---

## 1. 开源实现与热门软件调研（2026-11-19 按源码与官方文档复核）

> 复核方式：读取各仓库 README、架构说明与源码片段。标「未核实」的条目只来自第三方评测，不作为设计依据。许可证为 GPL-3.0 的项目只借鉴思路，**不得复制代码**。

### 1.1 开源实现

| 项目（许可证） | 已核实的实现事实 | 织枢的取舍 |
|---|---|---|
| **cyclop**（MIT，Swift 6，零依赖） | 每屏一个无边框非激活 `NSPanel`，**外框固定为展开尺寸 `700×252 pt`**，动画只发生在内容里；`hitTest` 返回 `nil` 只会丢弃事件，**唯一可行的穿透是按指针位置切换 `ignoresMouseEvents`**；悬停靠定时读取 `NSEvent.mouseLocation`（近顶边或面板打开时 60 Hz，静止 3 s 后 8 Hz，屏幕休眠时停）；非 Key 窗口要用 `.cursorUpdate + .activeAlways` 的 `NSTrackingArea` 才有光标形态；页签悬停驻留 `150 ms`，打开延迟 `200 ms`（`50 ms` 会误触发）；iPhone 截图类型先到、图像后到，轮询最长等 `6 s`；显示器按 `CGDirectDisplayID` 匹配；隐藏内容时整行不绘制并用点阵覆盖，不泄露长度；关闭页签即停止其后台工作；空闲 `0.0% CPU` | 固定画布、动态穿透、自适应采样、按 ID 匹配显示器、停用即停工全部采纳。**不采纳**它用 `/usr/bin/perl` 加载私有 MediaRemote 的做法 |
| **boring.notch**（GPL-3.0，约 1.1 万星） | `NSPanel` 子类，层级 `.mainMenu + 3`；`NotchShape` 用 `AnimatablePair` 同时插值顶角与底角半径；`DragDetector` 在顶部中央矩形检测拖拽并直接切到暂存架；**使用私有 SkyLight / CGS 符号**；功能按管理器与服务分层，**没有通用插件机制** | 只借鉴单路径形变与拖拽唤起的思路；私有 API 一律不用 |
| **DynamicNotchKit**（MIT） | 面板取屏幕宽高的一半并贴顶，内容在其中形变；用辅助顶区判定刘海，无刘海时切换浮动样式；紧凑与展开之间先收拢、等 `0.25 s` 再展开；内容过渡叠加模糊、缩放与透明度 | 「先判定刘海再选样式」与过渡叠层可直接参考 |
| **SuperIsland**（开源，约 700 星） | 扩展是运行在独立 `JSContext` 里的 JS 包，返回**声明式视图树**，宿主映射成 SwiftUI，无 WebView；`manifest.json` 声明 `permissions` 与 `capabilities`；槽位为 `compact` / `minimalCompact`（刘海两侧各一项）/ `expanded` / `fullExpanded`；有 Normal / Smart / Low Power 三档能耗。**内置模块并不是插件**：靠 `ModuleType` 枚举加 `switch` 路由，新增模块要改三处视图 | 采纳声明式视图树与槽位思路。规避其弱点：整棵视图树按周期轮询、`network` 权限过粗且无域名白名单、内存与 CPU 限额只停留在注释、内置与扩展走两套路径 |
| **DynamicLanding**（MIT） | 几何是纯函数并有测试保证「顶边恒等于屏幕顶边且居中」；多个岛之间有 `priority` 与 `coordination` 协商 | 顶边锚定用纯函数加测试保证；翼位仲裁参考其优先级模型 |

### 1.2 热门商业软件（来自多篇 2026 年评测，未读源码）

| 产品 | 特征 | 对织枢的启示 |
|---|---|---|
| **Alcove** | 只做媒体、HUD 与实时活动，被公认动效与手势最接近 iPhone 灵动岛；官方 FAQ 承认依赖私有 API | 动效质感是这个品类的第一印象，但「克制到只有媒体」留出了素材流转的空位 |
| **NotchNook** | 品类开创者，小组件式布局，文件托盘、快捷指令小组件、近期加入编码代理监控 | 小组件网格已是红海，不跟 |
| **Droppy** | 文件暂存 + 剪贴板 + 40 余个默认关闭的「Droplets」扩展；评测指出功能多导致设置繁杂 | 「默认关闭、按需启用」可取；设置膨胀是插件化的主要代价，需要用场景预设对冲 |
| **Atoll** | 开源，系统状态见长，带扩展套件 AtollKit，但扩展市场仍为空 | 扩展生态冷启动很难，先把内置插件做成样板 |
| **Raycast**（未核实实现细节） | 扩展贡献命令，宿主统一渲染，界面风格由宿主保证 | 「扩展只给数据与意图，宿主负责长相」与 SuperIsland 的声明式视图树是同一结论 |

### 1.3 三条跨项目结论

1. **固定画布 + 内容形变 + 动态穿透已是事实标准**，ADR-017 方向正确，但织枢自己还没有任何实验证据。
2. **所有同类产品展开时都会盖住刘海两侧的菜单栏**（cyclop 的面板宽 `700 pt`，刘海只有约 `180 pt`）。业界的做法是「静默与悬停不遮挡，展开是瞬态、可一键收回」。`PRD.md` 的「不遮挡系统菜单栏关键控件」需要改写成这个口径，否则与 ADR-004 无法同时成立。
3. **没有一个开源项目做到内置功能与外部扩展走同一套契约**。这是织枢「一切皆插件」真正能领先的地方，也是最大的工程风险。

---

## 2. 微内核 + 双轨插件总体架构全景

织枢彻底告别传统的「单体 Feature 文件夹互相耦合」模式，重构为清晰的四横双纵微内核体系：

```mermaid
flowchart TB
    subgraph PLUGINS["插件生态层 (Everything is a Plugin)"]
        direction LR
        subgraph TIER1["第一轨：内置原生协议插件 (In-Process Swift 6 · V0.1–V0.2)"]
            P_DESK["builtin.desk<br/>织台暂存与磁吸织囊"]
            P_CLIP["builtin.clipboard<br/>剪贴板与固定短语"]
            P_CAP["builtin.capture<br/>区域截图与青玉贴屏"]
            P_OCR["builtin.vision-ocr<br/>离线识字与二维码"]
            P_ARCH["builtin.archive-convert<br/>安全解压与图像转换"]
        end
        subgraph TIER2["第二轨：安全沙箱扩展插件 (Sandboxed Extensions · V0.3–V1.0)"]
            E_EXT["ExtensionKit 原生扩展<br/>(XPC 进程级崩溃隔离)"]
            E_JSC["JavaScriptCore 轻量扩展<br/>(零外部依赖 + 声明式青玉 UI)"]
        end
    end

    subgraph SDK["统一插件契约层 (WeavePluginKit · 纯协议与声明式模型 · 零内核私有依赖)"]
        TRAITS["六大扩展贡献点协议：<br/>IslandWing · IslandTab · HubSidebar · DeskContextAction · FlowStep · QuickCommand"]
    end

    subgraph KERNEL["织枢微内核宿主 (WeaveKernel · 极简稳定核心)"]
        REG["PluginRegistry & Lifecycle<br/>(启停热插拔 · 禁用即 0% CPU)"]
        CAP_GATE["CapabilityGate & MistShield<br/>(权限令牌门禁 · 雾隐防窥护盾)"]
        STAGE["三大空间舞台宿主：<br/>IslandStageHost (固定画布 NSPanel) · HubStageHost · OverlayStageHost"]
        BUS["WeaveAssetBus & FlowGraphEngine<br/>(统一素材货币 · UUID 缓存池 · 算子乐高编排)"]
    end

    TIER1 --> SDK
    TIER2 --> SDK
    SDK --> KERNEL
```

### 微内核（`WeaveKernel`）严守的「五只做、五不做」边界
- **内核只做五件事**：① 管理屏幕几何与三大窗口舞台（织岛、主窗口、悬浮贴层）；② 维护统一的 `WeaveAsset` 素材数据库与安全 UUID 缓存池；③ 调度插件注册、生命周期、能耗等级与快捷键路由；④ 执行 `CapabilityGate` 权限拦截与全局「雾隐隐私护盾」；⑤ 按 `UTType` 匹配串联各插件提供的织流算子。
- **内核绝不做五件事**：内核代码里**不写一行**剪贴板轮询、**不写一行** `ScreenCaptureKit` 截图、**不写一行** `Vision` OCR、**不写一行** ZIP 解压；所有具体功能全部作为标准插件通过 `WeavePluginKit` 挂载！

---

## 3. `WeavePluginKit` 核心 Swift 6 协议族规范

所有内置模块与外部扩展适配器均只针对无任何内核私有依赖的 `WeavePluginKit` 编译，严格保障编译隔离与并发安全：

```swift
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// 插件细粒度能力与隐私权限声明（默认零联网、零跨盘读取）
public enum PluginCapability: String, Codable, Sendable, Hashable {
    case assetStoreReadWrite    // 读写统一 WeaveAsset 总线与受管缓存
    case pasteboardObserve      // 观察系统粘贴板变化（需响应全局暂停与敏感过滤）
    case pasteboardWrite        // 写回系统粘贴板
    case screenCapture          // 按需触发 ScreenCaptureKit 单帧捕获
    case localVision            // 端侧离线 Vision OCR / 条码识别
    case localTranslation       // 端侧离线 Translation.framework 翻译
    case externalFileBookmark   // 创建或解析非破坏性外部文件 Bookmark
    case overlayPinWindow       // 请求 OverlayStageHost 创建置顶贴屏小窗
    case hapticsAndShader       // 触发触控板微震动与瞬态涟漪特效
    case localProcessStatus     // 只读接收本地开发工具/CLI 状态套接字（如 AI Agent 进度）
}

/// 插件静态元数据清单
public struct PluginManifest: Codable, Sendable, Equatable {
    public let id: String                           // 如 "com.primordialweave.plugin.clipboard"
    public let displayNameKey: String               // 本地化键
    public let version: String
    public let minKernelVersion: String
    public let tier: PluginTier                     // .builtInCore / .extensionKit / .jscScript
    public let requiredCapabilities: Set<PluginCapability>
    public let canDisable: Bool                     // 除极小基础底座外均允许用户一键停用
}

/// 所有织枢插件的根生命周期契约
public protocol WeavePlugin: AnyObject, Sendable {
    var manifest: PluginManifest { get }
    func activate(context: PluginContext) async throws
    func deactivate() async                         // 必须取消全部后台 Task 与观察器，归零 CPU 占用
}
```

### 六大标准扩展贡献点（Contribution Points）
插件按自身职责自由组合遵循以下特征协议（Trait Protocols），微内核在激活插件时自动扫描并挂载到对应舞台：

| 贡献点协议 | 挂载目标舞台 | 能力说明与典型应用示例 |
|---|---|---|
| **`IslandWingContributing`** | 织岛刘海左右双翼（`0...32pt`） | 向摄像头左翼或右翼投递紧凑实时微视图（如：导出进度百分比、剪贴板暂停倒计时、番茄钟读秒、AI 编程代理思考状态点） |
| **`IslandPanelContributing`** | 织岛展开舱（`compact` / `expanded`） | 向织岛展开舱贡献快捷动作磁贴、独立子页签（`150ms` 驻留防误触切换）以及顶边拖拽接收器 `canAcceptDrop(types: [UTType])` |
| **`HubSidebarContributing`** | 主窗口 `NavigationSplitView` 侧栏 | 向主窗口液态玻璃侧栏动态注册一级导航页（如「织台」、「剪贴板」、「截图记录」、「织流」、「工具箱」） |
| **`DeskContextContributing`** | 织台卡片右键菜单与底部批量浮岛 | 声明 `supportedTypes: [UTType]`；当用户在织台选中对应类型素材时，自动注入上下文一键动作（如选中图片自动浮现「提取文字」、「青玉贴屏」、「转为 WebP」） |
| **`FlowStepContributing`** | 织流串行自动化编排引擎 | 声明输入 `UTType`、输出 `UTType`、参数表单 Schema 与纯异步执行函数 `execute(assets:params:)`，天然支持跨插件自由串联 |
| **`QuickCommandContributing`** | 全局指令面板与热键路由器 | 注册可绑定全局快捷键或通过命令面板模糊搜索直达的无界面极速动作 |

---

## 4. 官方内置插件全景矩阵（V0.1 ～ V0.3 全插件化演进）

| 插件唯一标识 | 中文名称 | 挂载的贡献点 | 申请能力令牌 | 交付版本与启停策略 |
|---|---|---|---|---|
| `builtin.desk` | **织台核心插件** | `IslandPanel`（拖拽槽+速览）· `HubSidebar` · `QuickCommand` | `assetStore`、`externalFileBookmark`、`hapticsAndShader` | **V0.1 Must**（核心承载席，常驻启用） |
| `builtin.clipboard` | **剪贴板与短语插件** | `IslandWing` · `IslandPanel` · `HubSidebar` · `FlowStep` | `pasteboardObserve/Write`、`assetStore` | **V0.1 Must**（可随时暂停或彻底停用插件） |
| `builtin.capture` | **区域截图插件** | `IslandPanel` · `HubSidebar` · `FlowStep` · `QuickCommand` | `screenCapture`、`pasteboardWrite`、`assetStore` | **V0.1 Must**（停用后释放热键与截图服务） |
| `builtin.jade-pin` | **青玉贴屏参考窗插件** | `DeskContext` · `QuickCommand` | `overlayPinWindow`、`assetStore` | **V0.1 Could / V0.2 Must** |
| `builtin.vision-ocr` | **离线视觉识字插件** | `DeskContext`（选中图浮现识字）· `FlowStep` | `localVision`、`pasteboardWrite` | **V0.1 Could / V0.2 Must** |
| `builtin.archive` | **安全归档解压插件** | `HubSidebar` · `DeskContext` · `FlowStep` | `externalFileBookmark`、`assetStore` | **V0.2 Should** |
| `builtin.media-convert` | **无损图像转换插件** | `DeskContext` · `FlowStep` | `assetStore`、`externalFileBookmark` | **V0.2 Should** |
| `builtin.translate` | **端侧离线秒译插件** | `IslandPanel` · `DeskContext` · `FlowStep` | `localTranslation`、`pasteboardWrite` | **V0.2 / V0.3 可选官方插件** |
| `builtin.dev-pulse` | **研发任务脉搏插件** | `IslandWing` · `IslandPanel` | `localProcessStatus`（只读本地 Socket） | **V0.3 特色开发者插件**（监控终端长任务或本地 AI 编码助手审批提醒） |

---

## 5. 零开销停用（Zero-Cost Deactivation）与外部沙箱扩展规范

1. **真·零开销停用承诺**：当用户在「偏好设置 → 插件工坊」关闭某个插件时，`PluginLifecycleManager` 立即调用 `await plugin.deactivate()`，强制取消其名下所有 `Task`、粘贴板观察器与文件监听句柄，并从织岛与侧栏移除对应入口——不用的功能绝不消耗一丁点后台电量与内存。
2. **外部扩展双引擎路线（V0.3–V1.0）**：
   - **重度性能扩展（`ExtensionKit`）**：编译为签名 `.appex` 扩展包，运行在独立受限子进程，通过类型化 XPC 与 `EXHostViewController` 交互；即便第三方扩展崩溃也绝不影响织枢主进程。
   - **轻量脚本扩展（`JavaScriptCore` + 声明式青玉 Schema）**：无需安装 Node.js 或任何外部运行时，直接由 macOS 原生 `JavaScriptCore.framework` 解释执行 `index.js`；脚本仅输出声明式 JSON 状态树（如 `Badge`、`ActionList`、`KeyValueCard`、`ProgressRing`），由 `WeaveKernel` 原生渲染为 100% 符合 `DESIGN_SYSTEM.md` 的液态青玉组件，彻底杜绝第三方插件破坏软件整体审美！

---

## 6. 细化一：内核之下增加「系统能力代理层」

第 2 节规定内核不写任何剪贴板轮询或截图代码。按这个规定，轮询只能写在剪贴板插件里，于是带来三个问题：全局暂停与敏感过滤要靠每个插件自觉遵守；两个插件都想看剪贴板时会出现两个轮询器；`CapabilityGate` 拦不住插件直接调用 `NSPasteboard`。

细化方案是把稀缺的系统资源收归一层代理，插件只拿句柄：

```mermaid
flowchart TB
    P["插件层：功能、界面、业务规则"] -->|"只依赖"| K["WeavePluginKit：协议与模型"]
    P -.->|"经 PluginContext 领取句柄"| S
    S["系统能力代理层 WeaveServices<br/>PasteboardBroker · CaptureBroker · HotkeyBroker<br/>FileAccessBroker · HapticsBroker · PointerSampler"]
    S --> H["WeaveKernel：注册表、舞台、素材总线、存储、门禁"]
```

| 规则 | 说明 |
|---|---|
| 一种系统资源只有一个代理 | 全应用只有一个 `changeCount` 轮询器、一个指针采样器、一张热键表 |
| 隐私闸门在代理里执行 | 暂停记录、敏感标记跳过、雾隐状态在代理层生效，插件拿到的已经是过滤后的事件 |
| 引用计数启停 | 没有任何已启用插件持有某项能力时，对应代理不启动。「停用即零开销」由此保证，而不是靠每个插件自觉 |
| 未声明即拿不到 | `PluginContext` 只暴露清单里声明过的代理句柄 |

**诚实边界**：内置插件与内核同进程，Swift 无法阻止一个模块直接 `import AppKit` 调用系统接口。这一层是**工程纪律加 CI 检查**（扫描 `Plugins/*` 的导入与符号），不是安全沙箱。真正的隔离只存在于第二轨的进程外扩展。

---

## 7. 细化二：声明先行，按需激活

用户装了十个插件、今天只用两个时，另外八个不应该在启动时执行任何代码。做法是把「入口长什么样」与「入口背后的代码」分开：

- **静态贡献清单**：每个插件随包附带一份声明，列出侧栏项、织岛磁贴、命令、可处理的 `UTType`、图标与本地化键。内核只读清单就能画出全部入口。
- **激活事件**：清单声明何时才调用 `activate`，例如 `onLaunch`（仅限必须常驻的观察类插件）、`onCommand`、`onAssetType(public.image)`、`onStageVisible(island)`。
- **回收**：非常驻插件空闲超过阈值后由内核调用 `deactivate`。

验收口径：冷启动只激活声明了 `onLaunch` 的插件；其余插件在首次使用前 CPU 与内存增量为零。

---

## 8. 细化三：织岛翼位仲裁

刘海两侧各只容得下一项内容，多个插件同时想占用时必须有确定的规则，否则会互相闪烁：

1. 插件不直接绘制翼位，只提交带优先级与有效期的「在场声明」。
2. 优先级固定为：需要用户处理的错误 > 用户刚触发的操作结果 > 进行中的任务进度 > 环境状态。
3. 同级按时间先后，被挤下的声明进入展开态的任务列表，不丢弃。
4. 最短展示 `600 ms`（与 `motion.completionHold` 一致），避免连续切换。
5. 仲裁写成零 UI 依赖的纯函数并配单元测试。

---

## 9. 细化四：插件间协作只走三条通道

| 通道 | 用途 | 形态 |
|---|---|---|
| 素材总线 | 「把这个东西交给别人」 | 投递 `WeaveAsset`，接收方按 `UTType` 订阅 |
| 动作 | 「对选中的东西做某事」 | 插件注册 `输入类型 → 输出类型` 的动作，内核按当前选中素材匹配并展示 |
| 事件流 | 「发生了某事」 | 内核定义的有限事件枚举，经 `AsyncStream` 广播，不允许自定义任意字符串事件 |

不提供插件直接互调的接口。织流就是把「动作」首尾相接，因此 V0.2 的织流不需要另一套算子协议。

---

## 10. 细化五：故障隔离与性能预算

- **激活失败不拖垮应用**：`activate` 抛错或超时，内核把该插件标为失败并在设置里显示原因，其余插件照常。
- **隔离名单**：同一插件连续三次启动期失败后自动停用，下次启动不再加载，直到用户手动重新启用。
- **安全模式**：按住 `⌥` 启动时只加载内核与设置，用于自救。
- **进程内崩溃无法隔离**：内置插件触发的崩溃仍会带走整个应用，只能靠测试与评审预防，这一点不对外宣称为「崩溃隔离」。
- **每个插件的预算**（数值为起点，待 M5 用 Instruments 校准）：

| 指标 | 预算 |
|---|---|
| 停用状态 | 0 个定时器、0 个观察器 |
| 启用但空闲 | 不新增周期性唤醒；观察类能力由代理层统一承担 |
| `activate` 耗时 | 主线程 ≤ 16 ms，总计 ≤ 50 ms |
| 贡献视图首帧 | ≤ 1 帧（120 Hz 屏为 8.3 ms） |

---

## 11. 与现有四层架构的对应关系及落地顺序

`ARCHITECTURE.md` 的四层与本文的插件布局描述的是同一套依赖方向，只是切法不同。2026-11-24 维护者裁决目录结构采用本文的插件布局（ADR-016 裁决补充）；下表里的 `WeaveServices` 属于第 6 节提案，尚未批准：

| `ARCHITECTURE.md` | 本文 | 说明 |
|---|---|---|
| `Core/Domain` | `WeavePluginKit` | 素材、任务、设置模型与全部协议 |
| `Core/Application` | `WeaveKernel` | 注册表、仲裁、总线、任务引擎 |
| `Core/Infrastructure` | `WeaveServices` + `WeaveKernel/Storage` | 平台适配器与存储 |
| `Features/*` | `Plugins/*` | 每个功能一个插件 |
| `DesignSystem` | `DesignSystem` | 不变，插件只能用它提供的组件 |

**落地顺序（协议先行，内核后长）**：不要先把内核全部写完再做功能。M2 只做四件事：`WeavePluginKit` 的最小协议、`PluginRegistry`、织岛舞台、一个真实插件（建议织台的最小版本）。每多做一个插件，再把它需要的那部分内核与代理补上。这样每个里程碑都有可运行的垂直切片，也能尽早暴露协议设计的问题。

**外部扩展的时间点**：ADR-016 写 V0.3–V1.0，`FEATURE_MATRIX.md` 的 `EXT-01` 写 V1.x，二者冲突，待裁决。建议以 `EXT-01` 为准：先让全部内置插件在同一套契约上跑满两个版本，再对外开放。Atoll 的扩展市场至今为空，说明过早开放换不来生态。
