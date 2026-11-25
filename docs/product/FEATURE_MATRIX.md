# 织枢 WeavePivot — 功能矩阵与版本路线图 V2.0 正式定稿

> **文档版本**：V2.0 正式定稿 · **最后更新**：2026-11-18 · **适用平台**：macOS 26.0+（SwiftUI + AppKit + Liquid Glass）
> **权威声明**：本文件是织枢各模块功能**版本归属（V0.1 / V0.2 / V0.3 / V1.0 / V1.x）**与**交付门禁等级（Must / Should / Could / Out）**的唯一权威来源（Single Source of Truth）。

---

## 1. 等级与优先级定义（消除概念混用）

为避免工程排期与发布验收出现歧义，织枢严格区分**「业务重要度（P0/P1/P2）」**与**「当前版本交付门禁（Must/Should/Could/Out）」**：

### 1.1 版本交付门禁等级（决定是否阻塞当期发布）
- **Must（必须交付）**：当期版本的核心承诺，100% 验收通过方可进入 Beta 与正式发布；任何未解决的缺陷均构成发布阻塞（Blocker）。
- **Should（应当交付）**：高价值增强能力，当期版本全力实现；若因极端平台边界需顺延至下一小版本，须在发布说明中明确记录，不强行拖垮核心闭环。
- **Could（机会增强）**：锦上添花的体验加分项，仅在所有 Must/Should 稳定达标且工期充裕时合入；若合入则必须通过同等质量与安全验收，但**绝不作为发布隐性阻塞项**。
- **Out（明确排除）**：不属于当期版本范围，严禁在界面中暴露半成品空壳按钮或提前向用户承诺。
- **Conditional（条件准入）**：仅在独立公开 API 可行性实验（PoC）通过且满足隐私/安全约束后，方可正式纳入对应版本。

### 1.2 业务优先级标签（用于研发排期先后）
- **P0**：决定产品生死的核心闭环、数据安全与系统稳定性。
- **P1**：显著提升日常高频效率与完整度的关键特性。
- **P2**：面向进阶场景、自动化与生态扩展的长期能力。

> **历史冲突修正**：旧版文档第 37 行曾将稳定正式版误标为 `V1.1`，与产品愿景中的 `V1.0` 冲突。自 V2.0 定稿起，**产品里程碑统一为 `V0.1 → V0.2 → V0.3 → V1.0（及后续 V1.x）`**。

---

## 2. 全景功能矩阵与跨版本演进表

| 需求 ID | 所属模块 | 功能名称与核心说明 | 优先级 | V0.1（MVP） | V0.2（效率扩展） | V0.3（工作流） | V1.0（旗舰版） | 核心技术依赖 |
|---|---|---|---|---|---|---|---|---|
| **CORE-01** | 核心壳层 | 应用生命周期、菜单栏常驻图标（20×18pt 模板）、主窗口统一液态玻璃侧栏、基础偏好设置与优雅退出 | P0 | **Must** | Maintain | Maintain | Harden | AppKit `NSStatusItem`、SwiftUI `NavigationSplitView` |
| **CORE-02** | 核心壳层 | 全局快捷键注册、冲突检测告警、快捷键自定义重映射与菜单栏保底唤起 | P0 | **Must** | Improve | Maintain | Harden | Carbon/AppKit 公开热键机制、冲突检测器 |
| **ISL-01** | 织岛 Island | 有刘海屏纯黑光学邻接融合（平顶圆底静默态）+ 无刘海屏/异常几何顶部液态玻璃胶囊自适应降级 | P0 | **Must** | Improve | Maintain | Harden | `NSPanel`、`NSScreen` 安全区与辅助顶区 API |
| **ISL-02** | 织岛 Island | 六态确定性转换（`dormant`/`awake`/`compact`/`expanded`/`result`/`error`）、液态青玉展开面板、文件拖入感知与 `Esc` 分层收起 | P0 | **Must** | Improve | Improve | Harden | 状态机、`GlassEffectContainer`、`NSTrackingArea` |
| **ISL-03** | 织岛 Island | 与展示态正交解耦的后台任务微徽标、非抢焦完成提示与可取消任务控制 | P1 | **Should** | Complete | Maintain | Harden | 内部 `TaskExecuting` 服务 |
| **CLIP-01** | 剪贴板 Clipboard | 纯文本/富文本/图片历史自动采集、多表示容错回退、关键词搜索、预览、固定（Pin）、一键复制回填与单条删除 | P0 | **Must** | Improve | Maintain | Harden | `NSPasteboard` 自适应观察器、`ImageIO` |
| **CLIP-02** | 剪贴板 Clipboard | 隐私保护控制：一键暂停记录（含定时恢复）、敏感标记自动跳过、启发式排除应用名单、30天/500条持久化与「仅内存模式」切换、一键清空 | P0 | **Must** | Improve | Maintain | Harden | 隐私门禁、受管缓存事务清理（ADR-009/013） |
| **CLIP-03** | 剪贴板 Clipboard | 本地文件引用与网页 URL 类型历史识别、元信息卡片预览、来源文件缺失优雅提示 | P1 | **Should** | Complete | Maintain | Harden | `UTType`、文件引用校验 |
| **CAP-01** | 截图 Capture | 用户主动触发区域截图（支持鼠标框选与键盘微调）、多屏与 Retina 精确裁剪、液态玻璃预览条（复制/保存/送入织台）、`Esc` 无残留取消及权限拒绝恢复引导 | P0 | **Must** | Improve | Maintain | Harden | `ScreenCaptureKit`（`SCScreenshotManager`） |
| **CAP-02** | 截图 Capture | 截图后本地离线中英 OCR 提取文字、基础轻量标注（箭头/矩形/马赛克/文字）与窗口级截图 | P2 | **Could** | **Complete** | Maintain | Harden | Apple `Vision` 框架、SwiftUI 画布绘制 |
| **DESK-01** | 织台 Desk | 统一素材暂存席（文本/图片为核心 Must）、网格视图、拖入导入、原生 `NSItemProvider` 拖出至 Finder/第三方应用、仅清理自有缓存且绝不误删外部原件 | P0 | **Must** | Improve | Maintain | Harden | `AssetRepository`、受管 Blob 缓存 |
| **DESK-02** | 织台 Desk | 网格/列表视图切换、类型筛选胶囊（全部/图片/文本/文件/链接）、全文与标签搜索、键盘/鼠标多选、液态玻璃底部批量操作栏与源文件丢失重定位 | P1 | **Should** | **Complete** | Improve | Harden | 全文检索索引、文件 Bookmark 解析 |
| **TASK-01** | 内部底座 | 内部单步异步任务执行器（供截图保存、缩略图生成、批量导出与未来织流复用，非用户态编排界面） | P0 | **Must** | Maintain | Improve | Harden | Swift 6 `actor` 并发与协作式取消 |
| **DATA-01** | 数据与安全 | SQLite（FTS5）本地存储（ADR-020 锁定，配 `:memory:` 仅内存模式）、UUID 二进制受管缓存、防符号链接/路径穿越校验、崩溃孤儿文件对账、脱敏诊断日志 | P0 | **Must** | Improve | Maintain | Harden | 系统 `libsqlite3`（FTS5）、POSIX 安全文件操作 |
| **A11Y-01** | 无障碍与体验 | 全键盘可达、VoiceOver 语义标签与播报节流、浅/深色外观、降低透明度与减少动态效果适配、中英双语本地化 | P0 | **Must** | Improve | Improve | **Complete** | macOS 辅助功能 API、`Localizable.xcstrings` |
| **DIST-01** | 构建与分发 | macOS 26.0+ 构建配置、Developer ID 签名、Hardened Runtime、Apple 官方公证（Notarization）、安装与干净卸载指引 | P0 | **Must** | Maintain | Maintain | **Complete** | Xcode 构建链、`notarytool` |
| **FLOW-01** | 织流 Flow | **面向用户的预设工作流**（如：截图提取文字并清洗换行、图片批量压缩转格式、选中素材一键打包整理）及侧栏「织流」专区 | P1 | **Out** | **Must** | Improve | Harden | `TASK-01`、`Vision`、`ImageIO` |
| **ARCH-01** | 归档与转换 | 安全 ZIP 归档结构预览与防穿越解压（含解压炸弹防护）、常见图片格式无损/有损批量转换（PNG/JPEG/WebP/HEIC） | P1 | **Out** | **Should** | Maintain | Harden | `ArchiveByteStream` / 安全解压器、`ImageIO` |
| **DOCK-01** | 窗口辅助 | 基于公开 API 的应用窗口快速预览与切换面板（**绝不修改或拦截系统 Dock**） | P2 | **Out** | **Conditional** | Conditional | Conditional | 独立 `POC-DOCK` 验证通过后准入 |
| **FLOW-02** | 织流 Flow | **可配置串行工作流编排器**：步骤增删排序、参数配置（OCR 语言/清洗规则/导出目录）、中断恢复、失败重试与运行历史 | P1 | **Out** | **Out** | **Must** | Harden | 工作流图模型、持久化运行日志 |
| **AUTO-01** | 自动化触发 | 可选的轻量规则触发（如特定类型素材入台时提示建议动作，可随时一键关闭） | P2 | **Out** | **Out** | **Could** | Should | 本地事件规则匹配器 |
| **EXT-01** | 扩展与智能 | 安全隔离的本地脚本/快捷指令桥接扩展与 100% 端侧离线语义整理能力 | P2 | **Out** | **Out** | **Out** | **V1.x 规划** | App Intents / 端侧模型评估 |
| **SIG-01** | 标志性体验 | 墨晕生长：织岛展开时轮廓先晕开再收敛，含减少动态效果与降低透明度降级（ADR-019） | P1 | **Should** | Improve | Maintain | Harden | SwiftUI `Canvas` / `ShaderLibrary` |
| **SIG-02** | 标志性体验 | 归岛飞线：主动截图或收入织台后，素材沿青玉细线飞入刘海（ADR-019） | P1 | **Should** | Improve | Maintain | Harden | 瞬态透明覆盖窗、`NSEvent.mouseLocation` |
| **SIG-03** | 标志性体验 | 键盘优先检索：唤起织岛后直接打字，跨剪贴板、织台与插件命令筛选（ADR-019） | P1 | **Should** | Complete | Improve | Harden | 内存索引、插件命令贡献点 |
| **SIG-04** | 标志性体验 | 玉振水波：文件拖入织岛或任务完成瞬间的 `360ms` 青玉涟漪与触控板力反馈，减少动态效果下静默降级（ADR-018，2026-11-24 裁决保持 Must） | P0 | **Must** | Maintain | Maintain | Harden | SwiftUI `ShaderLibrary`（Metal）、`NSHapticFeedbackManager` |
| **SIG-05** | 标志性体验 | 引力唤岛：拖拽文件距屏幕顶边 `60pt` 时织岛提前微张迎接（ADR-018，2026-11-24 裁决保持 Must）；光标轻晃唤出游离织囊为 V0.1 Should，暂未单列 | P0 | **Must** | Complete | Maintain | Harden | 拖拽会话感知（公开 API 路线已由 `poc/drag-magnet` 实验确定，2026-11-24 收口）、织岛状态机 |
| **SIG-06** | 标志性体验 | 雾隐护盾：一键为剪贴板与织台内容覆上不暴露字符长度的遮罩，支持悬停单条临时窥视（ADR-018）；默认快捷键定为 `⇧⌘M`（2026-11-25 裁决，避开 Finder `⇧⌘H` 与系统 `⌥⌘H`） | P1 | **Should** | Improve | Maintain | Harden | 内核全局雾隐状态、`DesignSystem` 遮罩组件 |
| **SIG-07** | 标志性体验 | 织结流光：耗时任务进行时沿刘海下缘游走的进度流光（ADR-018），与 `ISL-03` 任务徽标配合 | P1 | **Should** | Improve | Maintain | Harden | SwiftUI `ShaderLibrary` 或 `Canvas`、内部任务引擎 |

---

## 3. 模块依赖拓扑关系

```mermaid
flowchart TD
    CORE["CORE-01/02 应用壳层与全局热键"] --> ISL["ISL-01/02/03 织岛窗口与状态机"]
    CORE --> CLIP["CLIP-01/02/03 剪贴板观察与历史"]
    CORE --> CAP["CAP-01/02 区域截图与采集"]
    DATA["DATA-01 本地存储与受管缓存底座"] --> CLIP
    DATA --> DESK["DESK-01/02 织台统一素材承载"]
    TASK["TASK-01 内部异步任务引擎"] --> CAP
    TASK --> ISL
    TASK --> DESK
    CLIP -->|"一键收入织台"| DESK
    CAP -->|"截图直接入台"| DESK
    DESK -->|"V0.2 输入素材"| FLOW1["FLOW-01 织流预设工作流 (V0.2)"]
    TASK --> FLOW1
    ARCH["ARCH-01 安全解压与图片转换 (V0.2)"] --> FLOW1
    FLOW1 -->|"V0.3 升级编排"| FLOW2["FLOW-02 可配置工作流 (V0.3)"]
    A11Y["A11Y-01 液态青玉设计系统与无障碍"] -.->|"横切保障全模块"| ISL
    A11Y -.-> DESK
    A11Y -.-> CLIP
    A11Y -.-> CAP
```

---

## 4. 各版本边界详细契约

### 4.1 V0.1：精品核心闭环（MVP）
- **核心承诺**：把「唤起织岛 → 剪贴板采集/区域截图 → 收入织台整理 → 跨应用拖出/粘贴」四个高频环节做到丝滑惊艳、零数据丢失、零隐私越界。
- **界面显隐铁律（对应 ADR-014）**：主窗口统一侧栏在 V0.1 仅开放「织台」、「剪贴板」、「截图记录」与「设置」；早期概念原型图（`原型 1.png`、`原型 2.png`、`原型早期.png`）中出现的「织流」、「解压缩」、「转换」按钮在 V0.1 中**不予渲染展示**，杜绝用户点击后弹出「敬请期待」的廉价感。
- **内部引擎边界**：`TASK-01` 在 V0.1 作为后台异步基础设施服务于截图编码、缩略图生成、文件导入导出进度与取消，不提供面向用户的流程编排界面。

### 4.2 V0.2：效率跃迁与织流首秀
- 在 V0.1 稳定闭环之上，正式解锁主窗口侧栏与织岛面板中的「织流（Weave Flow）」预设动作与「工具箱（ZIP 解压预览 + 图片转换）」。
- 若 V0.1 中作为 Could 的 `CAP-02`（本地 Vision OCR 与轻量截图标注）未在 V0.1 合入，则在 V0.2 升级为 Complete 完整交付，并与织流「截图提取文字」预设深度打通。
- `DOCK-01`（窗口预览辅助）必须先完成独立 `poc/dock-preview/` 验证公开 API 边界与 TCC 权限体验，若受系统保护窗口限制严重则果断裁剪或降级为纯窗口切换列表。

### 4.3 V0.3：跨工具串行自动化
- 将 V0.2 固定步骤的预设工作流升级为用户可自由组合步骤与配置参数的串行工作流（如自由组合：采集输入 → OCR/格式转换/重命名 → 清洗规则 → 复制到剪贴板或导出到指定目录），具备完善的参数合法性校验、单步超时取消与历史记录回溯。

### 4.4 V1.0 及 V1.x：旗舰成熟化与生态延展
- V1.0 聚焦长期运行稳定性、大库量（数千条素材）毫秒级检索性能、全量无障碍细节打磨、品牌终版视觉验收与成熟公证自动更新机制；V1.x 探索与 macOS 快捷指令（App Intents）及端侧模型的隐私安全联动。

---

## 5. 质量发布门禁（Release Gates）

| 门禁编号 | 门禁名称 | 准出判定标准 |
|---|---|---|
| **G0** | **规格与决策定稿** | `DECISIONS.md` 关键 ADR（001–015）全部批准，V2.0 全中文规格文档消除冲突并冻结基线（本轮已完成）。 |
| **G1** | **平台可行性闭环** | `POC-NOTCH`、`POC-CLIP`、`POC-CAP` 完成实机核心验证，已知平台边界（如刘海整数外框对齐、粘贴板多表示回退）形成明确工程方案。 |
| **G2** | **独立界面原型定稿** | `design/prototypes/` 下 V0.1 核心模块（织岛、织台、剪贴板、截图、设置）完成浅/深色独立原型与尺寸/焦点标注。 |
| **G3** | **核心闭环跑通** | M2–M4 所有 Must 功能模块集成完毕，端到端闭环可在真实 macOS 26+ 设备无报错连续运行。 |
| **G4** | **安全、无障碍与性能验收** | 权限拒绝/撤回、缓存原子清空、外部原件保护、全键盘与 VoiceOver、降低透明度/减少动态效果、空闲能耗全部达标。 |
| **G5** | **签名公证与 Beta 发布** | Developer ID 签名与 Apple 公证通过，零 P0/Blocker 与 Critical 缺陷，发布说明与回滚/迁移预案完备。 |

---

## 6. 范围变更控制铁律

1. **严禁「看图加需求」**：早期综合概念图（`design/sources/legacy-concepts/原型*.png`）用于确立美学气质与远期蓝图，任何控件是否进入当前版本，**唯以本表为准**。
2. **新增或跨版本调序流程**：任何功能若需从 V0.2 提前至 V0.1 或调整 Must/Should 等级，必须评估：① 用户真实场景价值；② 新增系统权限成本；③ 常驻内存/CPU 开销；④ 测试用例覆盖成本；并同步修订 `DECISIONS.md`（ADR-005）、`PRD.md`、`DEVELOPMENT_PLAN.md` 与 `TEST_PLAN.md`。
