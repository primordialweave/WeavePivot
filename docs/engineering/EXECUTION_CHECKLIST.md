# 织枢 WeavePivot — 里程碑研发执行核查单 V2.0 正式定稿

> **文档版本**：V2.0 正式定稿 · **最后更新**：2026-11-18
> **遵循契约**：所有研发与 AI 协作任务必须严格遵守根目录 [AGENTS.md](../../AGENTS.md)、[DECISIONS.md](../decisions/DECISIONS.md)、[FEATURE_MATRIX.md](../product/FEATURE_MATRIX.md) 与 [PRD.md](../product/PRD.md)。

---

## 1. 单次研发切片通用执行规程

1. 按必读顺序审阅关联规格文档，检查当前 Git 工作区并完整保留用户已有修改；
2. 列出本次切片的目标、关联需求 ID、测试用例 ID（`TC-*`）、涉及的公开 API、系统权限影响及受影响文件清单；
3. 实现最小可独立验证的垂直切片，接入 `DesignSystem` 语义令牌与双语字符串目录；
4. 编写对应的纯逻辑单元测试与适配器 Fake 契约测试；
5. 在真实 macOS 环境执行编译与测试命令，**严格分开报告「已编码 / 已编译 / 自动化测试已通过 / 真机物理交互已验证」四层事实**（未执行的真机用例一律标注为 **未执行 Not Run**）。

---

## 2. M0 ～ M7 里程碑门禁检查表

### M0 — 原生工程壳层与决策定稿
- **输入**：`ARCHITECTURE.md`、`REPOSITORY_STRUCTURE.md`、`DECISIONS.md`
- **交付**：`WeavePivot.xcodeproj`、菜单栏状态项、主窗口与设置壳层、自动化冒烟脚本；V2.0 冻结 ADR-001～015。
- **门禁**：真机编译启动/退出零残留进程；决策冲突清零。

### M1 — 三大平台可行性隔离实验（`poc/`）
- **M1a（`poc/notch-window`）**：公开 API 刘海缺口检测、`NotchRestingShape` 平顶圆底贴合、整数外框 + 半点内容遮罩、正交状态机与代次令牌防竞态。
- **M1b（`poc/clipboard`）**：命名粘贴板观察、自适应退避轮询、敏感标记门禁、SHA-256 去重、POSIX `O_NOFOLLOW` 安全缓存与跨进程清空验证。
- **M1c（`poc/screen-capture`）**：`ScreenCaptureKit` 点/像素精确换算、四象限裁剪验证、权限预检与取消防泄漏。
- **门禁**：核心技术风险获得实测验证或明确修复/降级方案；严禁直接把未重构的 `poc/` 代码硬塞入正式模块。

### M2 — 液态青玉底座与织岛正式模块
- **输入**：V2.0 设计系统、模块化织岛原型（`PROTO-ISL-01/02`）、M1a 几何经验
- **交付**：工程部署目标升至 **`macOS 26.0+`**；`DesignSystem/`（含 Liquid Glass 封装、12 组件、品牌菜单栏模板）；`WeavePluginKit/` 最小契约、`WeaveKernel/StageHosts/` 织岛舞台；全局快捷键 `CORE-02`。
- **门禁**：`TC-CORE-01/02` 与 `TC-ISL-01..06` 通过；浅深色、降低透明度与减少动态效果实机核验通过；零焦点窃取。
- **进度（2026-11-25）**：已完成部署目标 `26.0` 与 Swift 6 模式（[M2-SHELL-SWIFT6.md](../testing/reports/2026-11-25/M2-SHELL-SWIFT6.md)）、正式 Bundle ID 与 `@Observable` 迁移（[M2-BUNDLE-OBSERVABLE.md](../testing/reports/2026-11-25/M2-BUNDLE-OBSERVABLE.md)）、`DesignSystem/Tokens/` 语义令牌（[M2-DESIGN-TOKENS.md](../testing/reports/2026-11-25/M2-DESIGN-TOKENS.md)）、全部非阻塞底座切片（[M2-UNBLOCKED-FOUNDATIONS.md](../testing/reports/2026-11-25/M2-UNBLOCKED-FOUNDATIONS.md)）、7 组裁决冻结与 AA 对比度清零（[M2-DECISIONS-AND-TOKENS-AA.md](../testing/reports/2026-11-25/M2-DECISIONS-AND-TOKENS-AA.md)）、运行时品牌资产与 12 组件（[M2-ASSETS-AND-COMPONENTS.md](../testing/reports/2026-11-25/M2-ASSETS-AND-COMPONENTS.md)），以及 **菜单栏图标放大（`26×16 pt` SVG）与织岛正式舞台落地**（[M2-ISLAND-STAGE.md](../testing/reports/2026-11-25/M2-ISLAND-STAGE.md)，含 `WeaveServices/`、`StageHosts/`、`SIG-01..05/07` 与全局热键接线，56/56 单测 + 3×34 冒烟通过，尚未提交）。真机刘海/拖放/快捷键/目视门禁各项 **未执行**。

### M3 — 领域存储与剪贴板中枢
- **输入**：`ADR-009/013/020`、`PROTO-CLIP-01`、M1b 经验（重点补齐多表示容错回退）
- **交付**：`WeavePluginKit/` 素材模型、`WeaveKernel/Storage/`（`SQLiteAssetRepository` FTS5 + `ManagedBlobStore` POSIX `O_NOFOLLOW`）、`WeaveServices/PasteboardBroker.swift`、`Plugins/ClipboardPlugin/`、30天/500条保留与仅内存模式、暂停与排除应用。
- **门禁**：`TC-CLIP-01..05` 与 `TC-DATA-01` 通过；暂停期零读取；清空绝不误删外部原文件。
- **进度（2026-11-25）**：已完成织岛右缘裁剪修复、`SIG-06`（`⇧⌘M`）接入与 M3 存储/剪贴板中枢 + V0.1 `NavigationSplitView` 主窗口全量编码，并通过 `verify-m0.py`（61/61 单测 + 3×36 冒烟，[M3-STORAGE-CLIPBOARD.md](../testing/reports/2026-11-25/M3-STORAGE-CLIPBOARD.md)，尚未提交）。真机 `.general` 连续复制与目视走查 **未执行**。

### M4 — 区域截图与织台完整闭环
- **输入**：`PROTO-CAP-01`、`PROTO-DESK-01`、M1c 经验、M3 统一素材仓储
- **交付**：`Plugins/CapturePlugin/`（多屏框选、液态玻璃预览条、权限恢复引导）与 `Plugins/DeskPlugin/`（统一侧栏主窗口、双视图、多选浮岛、`NSItemProvider` 拖放）。
- **门禁**：`TC-CAP-01..03` 与 `TC-DESK-01..04` 通过；完整跑通「采集 → 织台 → 跨应用拖出」闭环。
- **进度（2026-11-25）**：已完成 `WeaveKernel/FlowEngine/TaskEngine`、`Plugins/CapturePlugin/`（多屏框选遮罩、液态玻璃快览条、`PermissionExplainer` 恢复流）、`Plugins/DeskPlugin/`（网格/列表双视图、非破坏外部引用、失效重定位、`BatchActionBar`、`NSItemProvider` 拖出与异步导出）及应用接线；并通过 `verify-m0.py`（**65/65** 单测 + **3×38** 冒烟 + Release 双架构 0 Swift 警告，[M4-CAPTURE-DESK.md](../testing/reports/2026-11-25/M4-CAPTURE-DESK.md)，尚未提交）。真机 `⇧⌘6` 抓屏、跨应用拖出与目视走查 **未执行**。

### M5 — V0.1 Beta 稳定化与公证分发
- **交付**：多显示器/Spaces/全屏/睡眠唤醒全量回归、全键盘与 VoiceOver 验收、Instruments 性能能耗报告、Developer ID 签名与 Apple 公证安装包。
- **门禁**：所有 V0.1 **Must** 需求 100% 通过，零 Blocker/Critical 缺陷。
- **进度（2026-11-26）**：已完成 Stage 1（`SettingsStore`、`SecurityGuards`、`CaptureHubView`、分组设置页、键盘微调与打包脚本，[M5-HARDENING.md](../testing/reports/2026-11-25/M5-HARDENING.md)）、Stage 2（ImageIO 异步缩略图、离线 Vision OCR `TaskEngine`、青玉贴屏 `JadePinnedWindow`、`SIG-02` 真坐标飞线、`AssetContextDetector` 与剪贴板 `⌘1…⌘9`，[M5-SIGNATURE-POLISH.md](../testing/reports/2026-11-25/M5-SIGNATURE-POLISH.md)）及 **Stage 3 V0.1 规格收官**（游离织囊 `FloatingPouchHost`、截图轻量标注 `CaptureAnnotationWindow` 与 `PROTO-CAP-01/02`、织台 `1280×800` / `⌘F` / `Space` / `0B copy` / 受管拷贝与 Brand V2 关于页、插件零开销启停，[M5-V01-COMPLETE.md](../testing/reports/2026-11-26/M5-V01-COMPLETE.md)，**76/76** 单测 + **3×44** 冒烟 + Release 打包检查 0 警告通过；M5 增量已分 3 批本地提交 `77ad2af` / `596e421` / `c3ccef7`）。真机多屏/Spaces/游离织囊/截图与标注/Instruments/VoiceOver 与真实 Apple 公证账号提交 **未执行**。

### M6 / M7 — V0.2 织流预设与 V0.3 可配置编排
- **M6（V0.2）**：上线面向用户的织流预设、安全 ZIP 预览解压、图片格式转换及条件准入的窗口预览辅助。
  - **进度（2026-11-26）**：已完成 **M6 核心功能**（`FLOW-01` 3 条织流预设与 `FlowPlugin`/`FlowHubView`、`OCRTextCleaner`、`ARCH-01` `SafeZipArchiveService` + `ImageConversionService` + `ArchiveConvertPlugin`/`ToolboxHubView`、剩余 4 枚 V0.2 专属图标 `AST-ICON-02`、`WorkspaceProfile` 场景织席预设与 `DeskHubView`「送入织流」入口，[M6-FLOW-AND-TOOLBOX.md](../testing/reports/2026-11-26/M6-FLOW-AND-TOOLBOX.md)，**80/80** 单测 + **3×46** 冒烟 + 双架构 Release 打包 **0** 警告通过；M6 增量已分 3 批本地提交 `e0c16d6` / `d999776` / `2ab9ed1`）。`DOCK-01` 因无 `poc/dock-preview/` 验证目录仍按 Conditional 门禁保持 **未执行 / 未接入**；实机 UI 走查、`Instruments`、VoiceOver 与公证账号提交 **未执行**。
- **M7（V0.3）**：上线可配置串行工作流编排器、参数校验、中断重试与执行历史。
  - **进度（2026-11-26）**：已完成 **M7 全量功能**（`FLOW-02` 可配置串行工作流图、静态类型链校验、单步超时、断点续跑重试与 `0o600` 脱敏历史、`FlowHubView` 双栏编排工坊、`AUTO-01` `FlowRuleSuggestor` 轻量建议与全局开关，以及 `SIG-03` 织岛动态工作流检索指令，[M7-CONFIGURABLE-FLOW.md](../testing/reports/2026-11-26/M7-CONFIGURABLE-FLOW.md)，**84/84** 单测 + **3×48** 冒烟 + 双架构 Release 打包 **0** Swift 警告通过；M7 增量已分 3 批本地提交 `b55e485` / `c01ee1c` / `ff36ed1`）。真机 UI 交互走查、`DOCK-01` PoC、`Instruments`、VoiceOver 与公证提交 **未执行**。
- **M8（V1.0）**：稳定性加固、`1,200+` 条大库检索性能调优、崩溃自愈、无障碍完善（`A11Y-01`）与 Hardened Release 打包就绪（`DIST-01`）。
  - **进度（2026-11-26）**：已完成 **M8 全量工程与本地打包就绪**（`1,200` 条 FTS5 索引直查、`summaryCounts`、`verifyAndHealIndex`、`ThumbnailService` 防符号链接原子回收、`VoiceOverAnnouncer`、`DiagnosticReportBuilder`、全组件 `1.0.0` 版本统一、Release Hardened Runtime + `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO` 零调试权限残留校验与 `.zip`/`.sha256` 产出，[M8-V10-RELEASE-READINESS.md](../testing/reports/2026-11-26/M8-V10-RELEASE-READINESS.md)，**88/88** 单测 + **3×51** 冒烟 + Release ZIP 打包 **0** 警告通过，M8 增量尚未提交）。真机 VoiceOver/`Instruments`、`DOCK-01` PoC 与真实 Developer ID / Notarization 提交 **未执行**。

---

## 3. 真实执行台账（Execution Ledger）

- **2026-11-17 · M1a 织岛隔离实验**：落地 [poc/notch-window](../../poc/notch-window/README.md) 与 [POC-NOTCH 报告](../testing/reports/POC-NOTCH-2026-11-17.md)，34 项单元测试与 3×51 项原生冒烟通过；随后实机手工对齐解决了 `1pt` 顶缝、圆角侧缝与 `0.5pt` 半点外框凸出问题（记录于 `poc-notch-manual/`）。
- **2026-11-17 · M1b 剪贴板隔离实验**：落地 [poc/clipboard](../../poc/clipboard/README.md) 与 [POC-CLIP 报告](../testing/reports/2026-11-17/POC-CLIP.md)，61 项单元测试、3×38 项原生命名板自检与独立缓存进程测试通过；评审定位出多表示回退缺口并记录于 `HANDOFF.MD` 待 M3 修复。
- **2026-11-17 · M1c 截图隔离实验**：落地 [poc/screen-capture](../../poc/screen-capture/README.md) 与 [POC-CAP 报告](../testing/reports/2026-11-17/POC-CAP.md)，30 项单元测试、3×20 项自进程真实 2× 四象限截图裁剪与负向对照通过。
- **2026-11-17 · M0 根工程原生壳层**：落地 `WeavePivot.xcodeproj` 与 [M0 报告](../testing/reports/2026-11-17/M0-NATIVE-SHELL.md)，12 项非托管测试与 3×25 项冒烟通过，本地启动/退出门禁 **Pass**。
- **2026-11-18 · V2.0 全仓库规格文档正式定稿**：完成全套文档中文统一与深度扩充，正式批准冻结 ADR-007（`macOS 26.0+` 与 Liquid Glass）、ADR-008（Developer ID 独立分发）、ADR-009（30天/500条持久化 + 仅内存模式）、ADR-014（统一侧栏显隐边界）与 ADR-015（液态玻璃三层分离与刘海纯黑保护），彻底消除早期原型图与规格冲突。
- **2026-11-18 · M1.5 模块化高保真原型体系完成（G2 设计标注门禁就绪）**：将 3 张早期概念图整齐归档至 `design/sources/legacy-concepts/`，基于品牌 V2、Batch 01/02 源资产与原生 macOS SF Symbols / WebKit 管线交付全套 **6 大模块、14 张 `@2x` Retina 原型图**（`PROTO-ISL-01/02`、`PROTO-DESK-01`、`PROTO-CLIP-01`、`PROTO-CAP-01/02`、`PROTO-SET-01`、`PROTO-FLOW-01/ARCH-01/FLOW-02`）、6 份模块工程批注单 `SPEC.md`、交互式总控工作台 [index.html](../../design/prototypes/index.html) 及 SHA-256 校验台账 `manifest-prototypes.csv`。下一阶段可直接启动 M2 正式工程推进。
- **2026-11-21 · 织岛顶边融合与三项标志性体验隔离实验**：落地 [poc/island-fusion](../../poc/island-fusion/README.md) 与 [POC-FUSION 报告](../testing/reports/2026-11-21/POC-FUSION.md)，24 项单元测试、3×131 项注入式原生自检、负向对照与 28 项离屏像素检查通过（源码未入库，数字对应报告内的 `source-sha256.json`）。**真机手工、观感与真实掉帧未执行**；内容出现时主线程停顿 `20–94 ms`，展开态每侧盖住菜单栏 `177.5 pt`，均待裁决，不构成晋升授权。
- **2026-11-22 · 织岛过渡真实掉帧实测（`TC-PERF-01`）**：新增 `poc/island-fusion/hitches.py` 与 [掉帧实测报告](../testing/reports/2026-11-22/POC-FUSION-HITCHES.md)。10 组 `xctrace` 录制，植入 `60 ms` 卡顿的对照 12/12 找回；默认配置每次 58–74 帧被主线程拖晚，无墨晕时相同，只画轮廓时 5 帧。同一份源码重跑 `verify.py` 通过（24 项单测、3×131 项自检、28 项离屏检查）。维护者目视看不出卡，但所看实例与测量条件不同（报告第 6 节）；手工清单其余项仍为 **未执行**。
- **2026-11-23 · PoC 收口评估与刘海窗口冒烟补跑**：`poc/notch-window` 在当前源码上重跑 `verify.py`，36 项单测与 3×51 项冒烟通过（`docs/testing/reports/2026-11-23/poc-notch-smoke/`）。维护者裁决：接受悬停与展开类状态瞬时盖住两侧菜单栏，织岛贴顶展开（ADR-004 裁决补充）。
- **2026-11-24 · 两项裁决与顶边磁吸隔离实验**：目录结构采用微内核加插件（ADR-016 裁决补充）；玉振水波与顶边磁吸保持 V0.1 Must，登记 `SIG-04..07` 与 `TC-SIG-04..07`（ADR-018 裁决补充）。落地 [poc/drag-magnet](../../poc/drag-magnet/README.md) 与 [POC-MAGNET 报告](../testing/reports/2026-11-24/POC-MAGNET.md)：22 项单测、3×86 项注入式自检与负向对照通过。三轮共 14 次真实的文件拖拽证实可以感知并接住投放（13 次投放全部接住），同时查清文件悬停约 `0.8 s` 后系统会激活本应用。两种办法在实验应用上各 3 次有效：立即交还，活动约 `57 ms`；拖拽期间禁止激活，一次都没有被激活。主窗口开着时的表现 **未执行**（实验应用没有主窗口）；文本拖拽、`Esc` 取消等其余手工项 **未执行**。维护者同日决定实验收口：正式模块在文件拖近时临时禁止激活、仍被激活则立即交还，未覆盖的情况并入 `TC-SIG-05`。
- **2026-11-25 · M2 第一刀：部署目标 `26.0` 与 Swift 6 语言模式**：`WeavePivot.xcodeproj` 的 Debug 与 Release 两套配置改为 `MACOSX_DEPLOYMENT_TARGET = 26.0`、`SWIFT_VERSION = 6.0`（ADR-007），见 [实测报告](../testing/reports/2026-11-25/M2-SHELL-SWIFT6.md)。壳层 9 个 Swift 文件未改，Swift 6 模式下零错误零警告。`verify-m0.py` 通过：13 项非托管测试（新增 1 项编译期契约测试）、3×25 项冒烟与负向对照，产物三个 Mach-O 均为 `minos 26.0`；同日改动前在同一系统上的对照是 12 项测试与 3×25 项冒烟，25 个检查项逐条相同。脚本新增 ADR-007 基线门禁；12 步补充检查（Release 编译、10 步植入错误的负向对照、1 个已知缺口）全部符合预期。已知缺口：默认主线程隔离若只加在应用目标上，现有检查都发现不了（报告第 4 节 G1）。在 `macOS 26.x` 上运行、物理点击、目视与 VoiceOver **未执行**；正式 Bundle ID、Developer ID 签名、品牌菜单栏图标与 `@Observable` 迁移不在这一刀内。改动与证据在同一次提交里入库（分支 `codex/poc-notch-window`），未推送。
- **2026-11-25 · M2 第二刀：正式 Bundle ID 与 `@Observable`**：应用标识改为 `com.willxue.pw.weavepivot`（维护者指定，测试目标 `.tests`），`ApplicationController` 由 `ObservableObject` 迁到 `@Observable`，见 [实测报告](../testing/reports/2026-11-25/M2-BUNDLE-OBSERVABLE.md)。迁移前先给冒烟加了 2 项视图重画检查（原有 25 项测不出视图更新是否失效），在旧实现上取了对照。`verify-m0.py` 通过：13 项非托管测试、3×27 项冒烟与负向对照，27 项与对照逐条相同；门禁新增 Bundle ID 三处核对。4 步负向对照符合预期，其中观察失效时只有新增的 2 项失败。在 `macOS 26.x` 上运行、物理点击、目视与 VoiceOver **未执行**。改动与证据在同一次提交里入库（分支 `codex/poc-notch-window`），未推送。
- **2026-11-25 · M2 第三刀：`DesignSystem/Tokens/` 语义令牌**：色彩 18 个、间距、圆角、字阶、动效令牌落成纯值类型，附颜色的 AppKit / SwiftUI 桥接，见 [实测报告](../testing/reports/2026-11-25/M2-DESIGN-TOKENS.md)。25 项非托管测试（新增 12 项）、3×27 项冒烟与负向对照通过；8 步植入错误的对照各自只让对应的测试失败。**没有界面使用令牌，壳层外观未变。** 按规格原值实现后算出 3 处浅色正文对比度不到 AA（与 ADR-003 冲突），另有 4 处规格写法不定，均待裁决。「增加对比度」打开时的真实表现、「降低透明度」、目视 **未执行**。品牌图标因资产准入需要真机目视而未做。改动与证据在同一次提交里入库，未推送。
- **2026-11-25 · M2 非阻塞底座三项（字体/动效桥接与 `WeaveIcons`、`WeavePluginKit` + `PluginRegistry`、`CORE-02` 全局快捷键）**：见 [实测报告](../testing/reports/2026-11-25/M2-UNBLOCKED-FOUNDATIONS.md)。落地 11 个生产源文件、12 条双语词条与 16 项新增单元测试，严格遵守 `WeavePluginKit` 零内核/UI 依赖与 `WeaveKernel` 零具体插件依赖红线。`verify-m0.py` 通过：**41/41** 非托管单元测试、3×27 项冒烟、负向对照与签名权限检查通过；Debug/Release 双架构均 0 Swift 编译器警告；`log show` 证实含真实 Carbon 注册测试的整轮运行产生 **0** 次 TCC 权限查询。壳层界面未改，物理按键 `TC-CORE-02`、目视与 `macOS 26.x` 运行 **未执行**。改动已提交至分支 `codex/poc-notch-window`（`ad795a5`），未推送。
- **2026-11-25 · 全量 M2/M3 裁决冻结、WCAG AA 对比度修复与早期版本对标矩阵**：见 [实测报告](../testing/reports/2026-11-25/M2-DECISIONS-AND-TOKENS-AA.md) 与 [早期版本对标基准](../product/COMPETITIVE_BENCHMARK.md)。7 组裁决全部写入 `DECISIONS.md`（含新增 **ADR-020** 锁定 `libsqlite3` + FTS5）及下游规格；浅色 `text.secondary` 调为 `#4F6966`、`jade.deep` 调为 `#29705E`，48/48 组合全部满足 WCAG AA；锁定 `radius.lg = 24 pt`、`jadeGlassTint` 实色替代与 `⌥⌘H` 冲突检测；`verify-m0.py` 通过（**42/42** 非托管单测、3×27 冒烟、Debug/Release 0 Swift 警告）。改动已提交至分支 `codex/poc-notch-window`（`298d1ae`），未推送。
- **2026-11-25 · M2 品牌资产接入与 `DesignSystem/Components/` 12 大原生 Liquid Glass 组件**：见 [实测报告](../testing/reports/2026-11-25/M2-ASSETS-AND-COMPONENTS.md)。创建 `WeavePivot/Resources/Assets.xcassets/`（`AppIcon`、`20×18 pt` 菜单栏模板、V0.1 4 枚专属图标），`ShellMenuController` 切至品牌菜单栏模板；落地 `WeaveGlassSurface`、`WeaveGlassGroup`、`WeaveSolidCardModifier` 与全部 12 大原生 SwiftUI 组件、150ms 搜索防抖、雾隐掩码及 6 项单测。`verify-m0.py` 通过（**48/48** 非托管单测、**3×29** 冒烟、0 Swift 警告）；品牌图标与组件浅/深色/降低透明度目视 **未执行**。改动尚未提交，未推送。
- **2026-11-25 · M2 菜单栏图标放大与织岛正式舞台落地（`WeaveServices/` + `WeaveKernel/StageHosts/`）**：见 [实测报告](../testing/reports/2026-11-25/M2-ISLAND-STAGE.md)。菜单栏品牌模板升级为 `26×16 pt` 矢量 SVG（`NSStatusItem.variableLength`）并接入「唤起或收起织岛」菜单项；落地统一 `PointerSampler`、`HapticsService`、零 UI 织岛几何/状态机/翼位仲裁/磁吸防抢焦模型、`NotchIslandShape`、`WeaveRippleEffect`（SwiftUI 合成回退，因本机未装 `MetalToolchain`）、`IslandPanel`、`ReturnFlightOverlay`、`IslandStageView` 与 `IslandStageHost`，并接入 `GlobalShortcutManager`。`verify-m0.py` 通过（**56/56** 非托管单测、**3×34** 冒烟、0 Swift 警告、Release 双架构 `minos 26.0`）；真机刘海、物理拖放、热键与目视 **未执行**。改动尚未提交，未推送。
- **2026-11-25 · M2 织岛右缘修复 & M3 本地 SQLite FTS5 存储与剪贴板中枢**：见 [实测报告](../testing/reports/2026-11-25/M3-STORAGE-CLIPBOARD.md)。修复织岛右侧 `34 pt` 偏移裁剪并补齐键盘搜索选中/`Esc` 路径；接入 `SIG-06` 默认 `⇧⌘M`；落地 POSIX `O_NOFOLLOW` `ManagedBlobStore`、原生 `libsqlite3` + FTS5 + `:memory:` `SQLiteAssetRepository`、多表示容错回退 `PasteboardBroker`（修复 M1b 缺口）、`ClipboardPlugin` 与 V0.1 `NavigationSplitView` 主窗口。`verify-m0.py` 通过（**61/61** 非托管单测、**3×36** 冒烟、0 Swift 警告、Release 双架构 `minos 26.0`、TCC **0** 命中）；真机目视与跨重启系统粘贴板 **未执行**。改动尚未提交，未推送。
- **2026-11-25 · M4 区域截图、`TaskEngine` 与织台完整闭环**：见 [实测报告](../testing/reports/2026-11-25/M4-CAPTURE-DESK.md)。落地 `actor TaskEngine: TaskExecuting`、`IslandStageHost.setActiveTaskCount(_:)`、`CapturePlugin`（多屏 AppKit→ScreenCaptureKit 坐标转换、全屏反色框选浮窗、液态玻璃快览与权限恢复流）及 `DeskPlugin`（双视图、多选批处理浮岛、`NSItemProvider` 跨应用拖出、缺失文件重定位与非破坏确认）；接入 `⇧⌘6` 菜单及仓储切换联动。`verify-m0.py` 通过（**65/65** 非托管单测、**3×38** 冒烟、Debug/Release 双架构 0 Swift 警告、`minos 26.0`）；真机截图权限与跨应用拖出 **未执行**。改动尚未提交，未推送。
- **2026-11-25 · 分批提交 M2–M4 & 落地 M5 Stage 1 + Stage 2**：M2/M3/M4 已分三笔本地提交（`f33e784`、`9224ab5`、`c6779c7`，未推送）；随即完成 M5 Stage 1（[M5-HARDENING.md](../testing/reports/2026-11-25/M5-HARDENING.md)）与 Stage 2（[M5-SIGNATURE-POLISH.md](../testing/reports/2026-11-25/M5-SIGNATURE-POLISH.md)）：`SettingsStore`、`SecurityGuards`、`CaptureHubView`、分组设置与录键、`ThumbnailService`、卡片视觉修复、离线 Vision OCR、`JadePinnedWindow`、`AssetContextDetector` 与剪贴板 `↑`/`↓`/`⌘1…⌘9`。`verify-m0.py` 与 `./scripts/package-release.sh` 全部 0 警告通过（**72/72** 单测、**3×42** 冒烟、`x86_64 arm64`、`minos 26.0`、`codesign --verify`）；真机 OCR/贴屏/多屏/Instruments/VoiceOver 及真实公证提交 **未执行**。
- **2026-11-26 · 落地 M5 Stage 3（V0.1 规格 100% 收官）**：完成游离织囊 `FloatingPouchHost`、截图轻量标注 `CaptureAnnotationWindow`、织台 `PROTO-DESK-01` 键盘/预览/`0B copy`/受管拷贝开关、插件热开关（停用即刻停跑 `PasteboardBroker`）及 Brand V2 关于页（[M5-V01-COMPLETE.md](../testing/reports/2026-11-26/M5-V01-COMPLETE.md)）。`verify-m0.py` 与 `./scripts/package-release.sh` 全量通过（**76/76** 单测、**3×44** 冒烟、`x86_64 arm64`、`minos 26.0`、0 Swift 警告、TCC 0 弹窗、隐私扫描纯净）。真机物理交互、Instruments 与真实 Apple 公证提交 **未执行**。M5 增量后续已分 3 批本地提交（`77ad2af` / `596e421` / `c3ccef7`）。
- **2026-11-26 · 落地 M6（V0.2 织流预设、安全归档转换工具箱与场景织席）**：导入 `AST-ICON-02` 剩余 4 枚 V0.2 图标；上线 `OCRTextCleaner`、`FlowPresetRunner`、`FlowPlugin`/`FlowHubView`（3 条 `FLOW-01` 预设及 `DeskHubView`「送入织流」）、纯 Swift 6 + 系统 `zlib` (`-lz`) 的 `SafeZipArchiveService`、纯 `ImageIO`/`CoreGraphics` 非破坏性 `ImageConversionService`、`ArchiveConvertPlugin`/`ToolboxHubView`（`ARCH-01`），以及 `SettingsStore.WorkspaceProfile`（`ADR-018 #7` 4 档场景织席预设）（[M6-FLOW-AND-TOOLBOX.md](../testing/reports/2026-11-26/M6-FLOW-AND-TOOLBOX.md)）。`verify-m0.py` 与 `./scripts/package-release.sh` 全量通过（**80/80** 单测、`0.604s`、**3×46** 冒烟、Debug/Tests/Release `arm64+x86_64` `minos 26.0` 均 **0** Swift 警告、中位空载 CPU `0.055%`、RSS `159–171 MB`、TCC 0 弹窗、隐私扫描纯净）。`DOCK-01` PoC、真机交互视觉走查、`Instruments`/VoiceOver 与真实 Apple 公证提交 **未执行**。M6 增量后续已分 3 批本地提交（`e0c16d6` / `d999776` / `2ab9ed1`）。
- **2026-11-26 · 落地 M7（V0.3 可配置串行织流编排器、轻量规则建议与织岛动态指令）**：上线 `WorkflowModels`、`WorkflowOrchestrator`（6 类步骤编排、静态类型链校验、单步超时、断点续跑重试、安全目录防覆盖导出及 `0o600` 脱敏历史）、`FlowHubView` 编排工坊与快捷预设双模式、`FlowRuleSuggestor`（`AUTO-01` 织台轻量建议与全局开关）及 `IslandStageHost` 动态插件检索指令（`SIG-03`）（[M7-CONFIGURABLE-FLOW.md](../testing/reports/2026-11-26/M7-CONFIGURABLE-FLOW.md)）。`verify-m0.py` 与 `./scripts/package-release.sh` 全量通过（**84/84** 单测、`1.786s`、**3×48** 冒烟、Debug/Tests/Release `arm64+x86_64` `minos 26.0` 均 **0** Swift 警告、中位空载 CPU `0.0781%`、RSS `169.4–193.5 MB`、TCC 0 弹窗、隐私扫描纯净）。真机交互视觉走查、`DOCK-01` PoC、`Instruments`/VoiceOver 与真实 Apple 公证提交 **未执行**。M7 增量后续已分 3 批本地提交（`b55e485` / `c01ee1c` / `ff36ed1`）。
- **2026-11-26 · 落地 M8（V1.0 旗舰稳定性、1,200+ 条性能调优、自愈与 Hardened Release 收官）**：上线 `SQLiteAssetRepository` 复合索引、`summaryCounts`、纯 ASCII FTS5 直查与 `verifyAndHealIndex`、`ThumbnailService` 防符号链接原子回收、`VoiceOverAnnouncer`、`DiagnosticReportBuilder`（关于页脱敏诊断导出），统一应用与 5 枚插件版本为 `1.0.0`，Release 启用 Hardened Runtime 且消除 `get-task-allow`（[M8-V10-RELEASE-READINESS.md](../testing/reports/2026-11-26/M8-V10-RELEASE-READINESS.md)）。`verify-m0.py` 与 `CREATE_ZIP=1 ./scripts/package-release.sh` 全量通过（**88/88** 单测、`1.921s`、**3×51** 冒烟、`x86_64 arm64`、`minos 26.0`、**0** Swift 警告、中位 CPU `0.0557%`、RSS `142.3–169.8 MiB`、`.zip` SHA-256 已生成、TCC 0 弹窗、隐私扫描纯净）。真机 VoiceOver/`Instruments`、`DOCK-01` PoC、`EXT-01` 与真实 Developer ID/公证提交 **未执行**。M8 增量已分 3 批本地提交（未 push）。
