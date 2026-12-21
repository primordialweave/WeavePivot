# 织枢 WeavePivot — 架构与产品决策记录（ADR）V2.0 正式定稿

> **文档版本**：V2.9 正式定稿（ADR-001～038） · **最后更新**：2026-12-16 · **维护方**：Primordial Weave（原初织界）
> **定位**：本文件是织枢（WeavePivot）产品方向、设计边界与核心工程决策的最高书面依据（仅次于 macOS 平台安全、用户隐私与公开 API 物理边界）。任何影响版本范围、系统兼容、隐私保留、交互语义或视觉令牌的变更，必须先在此新增或修订 ADR，再同步至下游规格文档。

---

## 1. 决策状态词典与治理规则

| 状态 | 含义 | 约束效力 |
|---|---|---|
| **已批准（Accepted）** | 经项目维护者正式拍板定稿的决策 | 研发、设计与 AI 协作代理必须严格执行，不得擅自偏离 |
| **已批准·真机矩阵收尾（Accepted / Matrix Pending）** | 产品与架构方向已定稿，特定极端硬件组合待真机矩阵最终闭环 | 允许按定稿架构推进正式开发；若真机触发硬性系统限制，按预设降级方案执行 |
| **提议中（Proposed）** | 尚待后续版本（如 V0.2+）实验数据支撑的远期议题 | 不得把假设当作既定承诺写入首发版本宣传 |
| **已替代（Superseded）** | 被后续编号 ADR 正式更新或覆盖 | 保留历史脉络备查，实际执行以新 ADR 为准 |
| **已否决（Rejected）** | 经评估明确放弃的方案 | 防止后续迭代重复踩坑或范围蔓延 |

**变更铁律**：严禁静默涂改已批准决策的核心语义；若业务演进需调整，须记录修订原因并同步更新关联文档（`PRODUCT_VISION.md`、`PRD.md`、`FEATURE_MATRIX.md`、`DESIGN_SYSTEM.md`、`INTERACTION_SPEC.md`、`WEAVE_ISLAND_SPEC.md`、`ARCHITECTURE.md`、`TEST_PLAN.md`）。

---

## 2. 核心架构与产品决策清单（ADR-001 ～ ADR-015）

### ADR-001 — 原生 macOS 技术栈与公开 API 铁律
- **日期**：2026-11-17（初立） / 2026-11-18（V2.0 定稿确认）
- **状态**：已批准（Accepted）
- **背景**：织枢需要与 macOS 屏幕顶部刘海区、菜单栏、全局粘贴板、屏幕捕获、跨应用文件拖放及系统级液态玻璃材质深度协同。
- **决策**：
  1. 核心客户端 100% 采用 **SwiftUI + AppKit** 原生混合构建，严禁使用 Electron、Tauri 或 WebView 替代核心交互界面。
  2. **仅使用 Apple 公开文档化的 macOS API**；严禁调用私有框架（Private Frameworks）、严禁向系统 Dock 或 WindowServer 注入代码、严禁声称可控制或修改物理刘海硬件。
- **备选方案**：跨平台 Web 容器（启动慢、常驻内存高、无法实现原生液态玻璃折射与非激活悬浮面板细节，已否决）。
- **影响与约束**：编译构建与界面集成测试必须在 macOS + Xcode 环境下执行；所有平台相关适配器须通过协议（Protocol）抽象隔离，保障纯领域层可独立单元测试。

---

### ADR-002 — 「织岛 → 织台 → 织流」三维一体核心交互模型
- **日期**：2026-11-17（初立） / 2026-11-18（V2.0 定稿确认）
- **状态**：已批准（Accepted）
- **背景**：传统桌面工具往往割裂为彼此孤立的剪贴板管理器、截图软件、文件暂存架与格式转换器，用户需要在多套窗口与不同数据结构间反复搬运。
- **决策**：确立织枢统一的三段式连续工作流模型：
  - **织岛（Weave Island · 感知与轻量入口）**：位于屏幕顶部边缘的低打扰呼出、状态反馈与拖放收集入口；
  - **织台（Weave Desk · 统一素材承载区）**：以单一 `Asset（素材）` 模型汇聚文本、图片、文件引用与网页链接，支持预览、分类检索、多选与跨应用拖出；
  - **织流（Weave Flow · 串行处理引擎）**：围绕织台与剪贴板素材执行一键预设处理（V0.2）与可配置自动化工作流（V0.3）。
- **影响与约束**：全应用共享统一的 `Asset` 与 `TaskRecord` 领域契约，严禁各功能模块各自维护互不相通的私有素材孤岛。

---

### ADR-003 — 「液态青玉（Liquid Celadon Glass）」品牌视觉识别体系
- **日期**：2026-11-17（初立） / 2026-11-18（V2.0 升级定稿）
- **状态**：已批准（Accepted）
- **背景**：织枢致力于打造兼具东方温润器物感与 Apple 新世代先锋美学的惊艳作品。随着系统基线锁定 macOS 26+，设计语言需将「温润青玉」东方意境与 macOS 26 原生 **Liquid Glass（液态玻璃）** 动态光学材质深度融合，同时修正早期概念原型中的刺眼荧光绿（`#27E684`）与过度装饰问题。
- **决策**：
  1. 确立 **「液态青玉（Liquid Celadon Glass）」** 视觉语言：以克制的青瓷温玉色相（`#67D0B1` 主色、`#4FB08E` 悬停、`#2F7E6A` 深青墨玉）微染 macOS 26 原生动态光学玻璃层，**正式淘汰早期原型中的高饱和荧光绿 `#27E684`**。
  2. 东方山水留白、竹影、青瓷釉面、宣纸纤维、玉石细纹与织结纹样仅作为空状态、欢迎横幅与轻量定界装饰，严禁压低正文对比度或干扰高频操作。
  3. 所有色彩、字阶、圆角、间距与动效统一收敛至 `DesignSystem` 语义令牌，禁止业务视图硬编码色值。
- **验证要求**：在浅色、深色、「降低透明度（Reduce Transparency）」与「增加对比度（Increase Contrast）」四种系统外观组合下均满足 WCAG AA 可读性标准。
- **裁决补充（2026-11-25，维护者）**：
  1. **消除浅色正文对比度缺口**：浅色 `color.text.secondary` 自 `#607B78` 微调至 **`#4F6966`**（对画布 `5.64`、卡片 `5.92`、浅青面板 `5.16`），浅色 `color.jade.deep` 自 `#2F7E6A` 微调至 **`#29705E`**（对画布 `5.59`、卡片 `5.88`、浅青面板 `5.12`），全表面 100% 满足 WCAG AA（≥ 4.5:1）。
  2. **四处令牌写法定稿**：`radius.lg` 定值为 **`24 pt`**；`motion.collapse` 在减少动态效果下定为 **`80 ms` 线性淡出**；`color.jade.glassTint` 在降低透明度/高对比下的实色替代复用 **`color.surface.panelSubtle` + `1pt color.border.soft`**；仅开启「降低透明度」（未开「增加对比度」）时，仅玻璃层退化为实底表面，常规实底文字与卡片保持标准对比度（不强套高对比列）。

---

### ADR-004 — 织岛全状态刘海一体化融合与无刘海胶囊降级策略
- **日期**：2026-11-17（初立） / 2026-11-18（V2.0 升级定稿：全状态顶边无缝生长）
- **状态**：已批准（Accepted）
- **背景**：若仅在静默态贴合刘海，而在展开态（`compact` / `expanded` / `result` / `error`）将面板放到刘海下方独立悬浮，会产生生硬的壁纸断层与「黑刘海 + 亮色悬浮窗」的割裂感，违背「织岛与系统刘海融为一体」的核心交互初衷。
- **决策**：
  1. **有刘海屏幕（`notchFused` 一体化融合模式）**：**所有六种状态均锚定于屏幕最顶边（`panel.frame.maxY == screen.frame.maxY`，零纵向断层）**，采用带顶部内凹肩部圆角（Concave Top-Shoulder Ears）的统一轮廓 `NotchIslandShape` 从物理刘海自然向外生长与收拢：
     - `dormant`（静默态）完全隐入中央摄像头缺口；
     - `awake` / `compact` / `result` 沿顶边向摄像头左右双翼（Left/Right Wings）及下沿丝滑延展，中央预留 `cameraExclusionRect` 物理摄像头避让区；
     - `expanded` / `error` 自顶边纯光学黑（`#000000`）颈部连续过渡为深曜青玉液态玻璃面板，收起（`collapse`）时平滑缩回物理刘海，常态绝不遮挡两侧应用菜单。
  2. **无刘海屏幕或无法确认双侧辅助顶区场景（`detachedCapsule` 降级模式）**：自动切换为屏幕顶部菜单栏下方的居中液态玻璃胶囊。
- **技术边界**：100% 基于公开 `NSPanel`（`.borderless` + `.nonactivatingPanel`、`statusBar` 层级、`constrainFrameRect` 顶边放行）与 `NSScreen` 辅助顶区几何实现，零私有 API。
- **裁决补充（2026-11-23，维护者）**：**接受展开时盖住刘海两侧的菜单栏**，织岛按贴顶展开实现，不改为刘海下方独立面板。依据是 `poc/island-fusion` 的实测（14 英寸屏每侧可用宽 `663.5 pt`）：轻量态每侧盖 `147.5 pt`，结果态 `142.5 pt`，异常态 `157.5 pt`，展开态 `177.5 pt`；静默态为 0。约束：遮挡只存在于用户主动唤起的瞬态，`Esc`、岛外点击或指针离开即收回；可视轮廓以外的区域点击必须穿透到菜单栏；静默态零遮挡。`PRD.md` 4.1、`ISL-01` 验收与 `TEST_PLAN.md` 的阻塞级定义已按此改写。同日追加裁决：**悬停态每侧 `36 pt` 的遮挡同样接受**（它由指针悬停触发，指针离开即收回）。

---

### ADR-005 — 分阶段产品版本边界（V0.1 → V0.2 → V0.3 → V1.0）
- **日期**：2026-11-17（初立） / 2026-11-18（V2.0 定稿确认）
- **状态**：已批准（Accepted）
- **背景**：早期概念图同时展示了织岛、织台、剪贴板、截图编辑、ZIP 解压缩、格式转换与织流编排。若首版强行铺开全部模块，会导致工程周期失控与交互品质下降。
- **决策**：坚持「少即是多、首版即精品」的纵切演进路线：
  - **V0.1（精品核心闭环 MVP）**：交付菜单栏与全局快捷键入口、织岛全状态交互、剪贴板历史（文本/图片 Must，文件/链接 Should）、区域截图与预览入台（本地 OCR 与轻量标注为 Could 机会性增强，不阻塞首发）、织台素材管理与跨应用拖放导出、内部单步任务执行引擎、完整本地隐私控制与无障碍支持。**V0.1 不暴露面向用户的多步「织流预设」与「解压/格式转换」**。
  - **V0.2（效率扩展与织流首秀）**：正式上线面向用户的「织流预设工作流」（如截图提取文字清洗复制、图片批量转换、素材打包归档）、安全 ZIP 解压与预览、图片格式转换；窗口预览（Dock 增强）仅在独立公开 API PoC 验证通过且不修改系统 Dock 的前提下合入。
  - **V0.3（可配置自动化工作流）**：将织流预设升级为可配置串行工作流编排器，支持参数校验、失败重试、中断取消与执行历史记录。
  - **V1.0（正式旗舰版）**：全面打磨性能功耗、极端异常恢复、全量无障碍体验、扩展能力与商业级公证分发体系。
- **版本命名纠偏**：消除旧版文档混用「文档版本 V1.1」与「产品版本 V1.1」的冲突——产品路线图统一为 `V0.1 → V0.2 → V0.3 → V1.0（及后续 V1.x）`，而 `V2.0` 仅代表本套规格文档的正式定稿版本号。

---

### ADR-006 — 本地优先（Local-First）与零默认云上传隐私契约
- **日期**：2026-11-17（初立） / 2026-11-18（V2.0 定稿确认）
- **状态**：已批准（Accepted）
- **决策**：
  1. 核心功能 100% 本地离线可用，不强制账号注册或云端同步。
  2. 严禁在未经用户显式主动授权的情况下上传任何剪贴板文本、图片、屏幕截图、OCR 文本或本地文件路径。
  3. 诊断日志与崩溃信息严禁记录用户素材明文、截图字节或敏感路径。
  4. 按需申请系统权限（Point-of-Use Consent）：仅在用户首次使用对应受保护能力（如区域截图）时展示清晰中文说明并引导授权，严禁首次启动集中弹窗索权。

---

### ADR-007 — 最低支持系统锁定 macOS 26.0+（Tahoe 及以上）与原生液态玻璃架构
- **日期**：2026-11-17（提议） / 2026-11-18（正式定稿批准）
- **状态**：已批准（Accepted）
- **背景**：macOS 26（Tahoe）确立了 Apple 新一代 **Liquid Glass（液态玻璃）** 设计规范，提供 SwiftUI `glassEffect(_:in:)`、`GlassEffectContainer`、`glassEffectID`、`glassEffectTransition` 以及 AppKit `NSGlassEffectView`、`NSGlassEffectContainerView` 等原生光学材质能力，并内置完善的 `@Observable`、`SwiftData`、`SCScreenshotManager`（14.0+）、`SCShareableContent.currentProcess`（14.4+）与 `NSPasteboard.accessBehavior`（15.4+）。
- **决策**：
  1. 织枢正式产品的最低部署目标统一锁定为 **`macOS 26.0+`**（同时完美兼容 macOS 27+；对 macOS 27.0 新增属性如 `NSGlassEffectView.effectIsInteractive` 使用 `#available(macOS 27.0, *)` 守卫）。
  2. 彻底摒弃旧版系统兼容层包袱，全面采用 Swift 6 并发安全模型、`@Observable` 响应式状态与原生 Liquid Glass 组件体系。
- **工程衔接**：仓库内昨日 M0 壳层与 M1 隔离实验保留的 `14.4` / `12.0` 编译下限仅为前期探路配置，进入 M2 正式开发时统一调整 `MACOSX_DEPLOYMENT_TARGET = 26.0`。

---

### ADR-008 — 首发分发渠道：独立分发优先（社区直发默认 + Developer ID / 公证可选升级）
- **日期**：2026-11-17（提议） / 2026-11-18（正式定稿批准） / 2026-12-07（修订：明确无 Apple Developer 账号阶段的社区直发基线）
- **状态**：已批准（Accepted · 2026-12-07 修订）
- **背景**：桌面效率中枢（对标 Raycast、CleanShot X、Dropover 等标杆产品）需要顺滑的外部文件暂存引用、全局快捷键、剪贴板协同以及后续归档解压与窗口辅助能力；Mac App Store 严格沙盒会大幅增加外部文件持久访问摩擦。同时项目当前不持有 Apple Developer 付费账号，分发渠道明确锁定为 **GitHub Releases 与官网直接下载**。
- **决策**：
  1. **V0.1–V1.0 采用 GitHub Releases + 官网独立分发（Direct Distribution）**，支持两档签名与可验证产物链路（统一由 `scripts/wp.py package` 驱动）：
     - **当前默认档 · 社区直发（无 Apple Developer 账号）**：保持 Universal（`arm64 + x86_64`，`minos 26.0`）、**Hardened Runtime（强化运行时）**、`WeaveJSCWorker` 强制 OS App Sandbox 且零 `get-task-allow` 残留，使用 Ad-hoc 签名并产出自校验的 `.dmg`（内置 `/Applications` 拖入软链）、`.zip`、`SHA256SUMS.txt`、`latest.json` 及 GitHub Build Provenance Attestation；官网与 Release Notes 须诚实披露无公证状态并提供 SHA-256 核验与系统设置 / `xattr -dr com.apple.quarantine` 首次放行指引。
     - **可选升级档 · Developer ID + Apple 公证**：保留完整 `DEVELOPER_ID_SIGNING_IDENTITY` + `NOTARY_KEYCHAIN_PROFILE` + `--distribution`（`notarytool` / `stapler` / `spctl`）环境变量切换路径，未来接入开发者账号时无需改动打包代码。
  2. 非沙盒环境下依然严守「最小权限与非破坏性文件边界」：自有数据严格收束于 `~/Library/Application Support/WeavePivot/` 与 `~/Library/Caches/WeavePivot/`，绝不静默修改或删除外部源文件。
  3. 文件访问层通过 `FileAccessProviding` 协议封装 URL 与 Bookmark 解析，为未来 V1.x 评估商店版保留架构弹性。
  4. **应用内更新（2026-12-10）**。用户可手动点击「检查更新」，或在通用设置中开启自动检查。自动检查默认关闭，开启后在启动时和运行期间每 24 小时查询一次，在右下角提示新版本。宿主从官方 `primordialweave/WeavePivot` 的 GitHub Releases 读取公开稳定版元数据。请求不附带凭据、剪贴板、文件路径或其他素材。用户确认后可在后台下载，宿主检查对应架构的发布制品与 SHA-256。当前实现按分发方式安装。可写的标准安装位置中的 Developer ID 版本验证同发布者、公证及系统信任后自动替换并重启。社区包和本地开发包在 Finder 中安装经过校验的 DMG。全程使用公开 API 和系统工具，沿用宿主进程与当前用户权限。

---

### ADR-009 — 本地数据持久化与默认保留策略定稿
- **日期**：2026-11-17（提议） / 2026-11-18（正式定稿批准）
- **状态**：已批准（Accepted）
- **背景**：剪贴板与织台既要保证「重启不丢、随取随用」，又必须避免缓存无限增长或敏感记录长期滞留。
- **决策**：正式冻结本地存储与数据生命周期默认参数：
  1. **剪贴板历史（Weave Clipboard）默认策略**：
     - 默认开启**本地持久化保存**；
     - **保留时长**：默认 **30 天**（用户可选：24 小时 / 7 天 / 30 天 / 90 天）；
     - **保留条数**：默认 **500 条**（用户可选：100 / 200 / 500 / 1000 条），已「固定（Pin）」条目免于自动滚动淘汰。2026-12-16 明确，未固定且不在看板的共享记录同样计入时长与条数，淘汰只移除剪贴板归属。共享载荷不计为剪贴板独占缓存；
     - **单条载荷上限**：默认 **≤ 10 MB**（超出上限的巨型二进制不复制入库，若为本地文件拷贝则仅记录文件引用 URL 与元信息；受管剪贴板二进制缓存默认软上限 **512 MB**，超限按 LRU 清理最旧未固定项）；
     - **「仅内存模式（会话级无痕）」**：设置内提供显式开关，开启后剪贴板历史仅驻留内存、零落盘，应用退出即清空。
  2. **织台暂存区（Weave Desk）默认策略**：
     - 用户主动拖入、收集或从截图/剪贴板送入织台的素材，**默认本地常驻保留，直至用户手动移出或删除**（设置中提供可选的「未固定暂存项满 30 天提醒清理」辅助开关）；
     - 外部拖入的本地文件默认采用**文件引用 + 轻量预览缩略图**方式登记，避免无谓占用双倍磁盘空间（支持在设置中切换为「导入时复制独立副本」）。
  3. **归属隔离（2026-12-16）**。截图页移除仅解除截图归属，保留织台与剪贴板；历史按明确归属查询，不以指纹恢复已删除的归属。旧库仅属织台的截图仍可在织台访问。撤销仅恢复本次移除的归属。
  4. **清理原子性铁律**：删除单条或「一键清空」时，必须同步清除元数据记录、受管 UUID 二进制载荷与缩略图缓存，**严禁删除任何外部引用的用户原始文件**。

---

### ADR-010 — 开源软件许可（GPL-3.0-only）、品牌与设计资产独立保护及字体合规
- **日期**：2026-11-17（提议） / 2026-11-18（结合三批已交付资产更新） / 2026-11-29（Brand V3 视觉升级与 `design/` 目录统一补充） / 2026-12-07（确立 GPL-3.0-only 开源许可与独立品牌保护，合入 PR #1）
- **状态**：已批准（Accepted · 发布前完成法务条款复核、第三方基线更新与资产许可清点）
- **决策**：
  1. **软件与技术文档许可（2026-12-07 维护者定稿）**：受覆盖的一方源代码与技术文档采用 **`GPL-3.0-only`**（[LICENSE](../../LICENSE)），允许个人与商业使用、学习、修改及合规再分发（含收费分发），前提是遵循 GPLv3 的版权/许可声明保留、修改标识、对应源码与传染性许可义务（见 [NOTICE](../../NOTICE) 与 [COPYRIGHT.md](../../COPYRIGHT.md)）。
  2. **独立品牌标识与美术资产保护**：Will（`willxue`）依法保留其拥有的官方品牌名称、Logo、App Icon 母版、菜单栏品牌标识及指定独立美术资产的权利，不因随软件并存而自动按 GPL 授权，且不附加任何限制 GPL 代码合法行使的条款（见 [TRADEMARKS.md](../../TRADEMARKS.md) 与 [ASSET_LICENSE.md](../../ASSET_LICENSE.md)）。保留显式签署 [CLA v1.0](../../CLA.md) 机制以支撑未来独立商业授权（[COMMERCIAL_LICENSE.md](../../COMMERCIAL_LICENSE.md)）。
  3. **品牌视觉资产准入（Brand V3）**：仓库 `design/` 已收敛为统一目录结构与单一 `design/assets/manifest.csv`，主品牌图形锁定「四方宋瓷青玉如意云纹交织结 + 中心暖香槟金 `#DFBE7A` 旋转菱枢」，默认 AppIcon 为 **浅瓷青玉（Light Porcelain）**（`AppIcon.appiconset` 10 槽位），原生菜单栏模板为无 `<mask>` 纯闭合路径 `20×18 pt` C4 矢量 SVG；过时废稿与早期概念图已移出工作树（保留于 Git 历史）。
  4. **开源字体与运行时零第三方字体红线**：品牌中英字标在设计源中采用 SIL OFL 1.1 开源字体（Noto Serif CJK SC 与 EB Garamond）转曲导出为纯矢量图形，**客户端安装包内严禁打包任何第三方字体二进制文件**；界面运行时 100% 使用系统原生 PingFang SC 与 SF Pro。
  5. **受限资产可替换性与发布前待办**：仅经浅/深色外观与对比度核验通过的运行时必需资产方可合入 `WeavePivot/Resources/Assets.xcassets`，且保留权利的独立美术素材须保持可识别、可独立替换而不妨碍 GPL 合规编译；正式对外发布前须完成：最终权利人主体与 CLA/法务条款复核、同步 [THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md) 至当前完整源码树基线，以及为 `design/assets/manifest.csv` 补齐逐项权属与许可字段。

---

### ADR-011 — 文档权威优先级与冲突升级裁决机制
- **日期**：2026-11-17（初立） / 2026-11-18（V2.0 定稿确认）
- **状态**：已批准（Accepted）
- **决策**：全仓库文档执行六级权威金字塔：
  1. **第一级**：macOS 平台安全、系统权限规则、用户隐私红线与公开 API 边界；
  2. **第二级**：`DECISIONS.md` 中已批准的 ADR；
  3. **第三级**：`FEATURE_MATRIX.md`（版本归属与 Must/Should/Could/Out 等级）与 `PRD.md`（业务行为与验收标准）；
  4. **第四级**：`INTERACTION_SPEC.md` 与 `WEAVE_ISLAND_SPEC.md`（交互状态机、快捷键、焦点与窗口几何）；
  5. **第五级**：`DESIGN_SYSTEM.md`、`ASSET_GUIDELINES.md`、`ASSET_INVENTORY.md`（液态青玉令牌、材质分层与资产清单）；
  6. **第六级**：`ARCHITECTURE.md`、`REPOSITORY_STRUCTURE.md`、`DEVELOPMENT_PLAN.md`、`TEST_PLAN.md`、`EXECUTION_CHECKLIST.md`（架构实现与测试验证）。
  - `AGENTS.md` 与 `AI_DEVELOPMENT_GUIDE.md` 约束协作代理执行规程。同级文档若出现冲突，必须暂停对应任务并请维护者裁决。

---

### ADR-012 — 织岛标准动效令牌与「展示态 / 后台任务」正交解耦
- **日期**：2026-11-17（初立） / 2026-11-18（消除旧文档与原型图冲突后定稿） / 2026-12-19（V3.3 单一数值真源修订）
- **状态**：已批准（Accepted · 数值由 V3.3 `MOTION_STANDARD.md` 单一真源接管）
- **决策**：
  1. 确立全仓动效令牌**单一数值真源**原则：禁止在多份文档中复制粘贴同一组毫秒值。2026-11-18 初版冻结的五项历史基线（`150 / 220 / 280 / 180 / 600 ms`）现已由 **`docs/design/MOTION_STANDARD.md`（§2）** 与代码真源 **`WeaveMetricTokens.swift` / `JadeTokens.swift`** 接管为唯一生效数值（当前 V3 生效值：`hoverWake = 110 ms`、`compactExpand = 240 ms`、`fullExpand = 300 ms`、`collapse = 190 ms`、`completionHold = 600 ms`）。其他文档引用织岛及全站切页参数时一律回指 `MOTION_STANDARD.md`，不再重复抄录数值表。
  2. **展示态与后台任务彻底解耦**（解决旧版 `WEAVE_ISLAND_SPEC.md` 第 3 节与第 11 节的自相矛盾）：织岛可视展示态固定为 6 种（`dormant` / `awake` / `compact` / `expanded` / `result` / `error`），后台任务集合 `activeTasks` 正交独立运行。按 `Esc` 收起面板**绝不取消后台任务**；后台任务完成时**绝不抢占前台应用输入焦点**。

---

### ADR-013 — 剪贴板来源归属披露与敏感内容多层过滤
- **日期**：2026-11-17（初立） / 2026-11-18（V2.0 定稿确认）
- **状态**：已批准（Accepted）
- **决策**：
  1. 读取剪贴板前优先检测 `ConcealedType` / `TransientType` / `AutoGeneratedType` 等敏感与临时约定标记，命中即跳过正文读取。
  2. 提供基于前台应用 Bundle ID 的启发式「排除应用名单」，并在界面文案中坦诚说明系统公开 API 的归因边界；同时提供 100% 可靠的「暂停记录（含定时恢复）」与「一键清空」。
  3. 读取剪贴板多项表示时，若首选格式为空字节或损坏数据，自动按优先级回退至同一剪贴项内其他合法表示（修复 M1b 评审发现的单表示跳过缺陷）。

---

### ADR-014 — 主窗口统一侧栏架构与 V0.1 模块显隐边界
- **日期**：2026-11-18（正式定稿新增）
- **状态**：已批准（Accepted）
- **背景**：概念原型（`原型 1.png`、`原型早期.png`）展示了统一侧栏主窗口，包含「织台、织流、剪贴板、截图、文件、设置」，而「织流预设」与「解压转换」归属 V0.2。
- **决策**：
  1. 主窗口（织枢工作台）采用 macOS 26 原生 `NavigationSplitView` 悬浮液态玻璃统一侧栏架构。
  2. **V0.1 侧栏仅展示已就绪的完整模块**：「织台（含全部/图片/文本/文件/链接筛选）」、「剪贴板」、「截图记录」及底部「设置」，**绝不在 V0.1 暴露未实现的空壳入口**。
  3. 剪贴板与截图同时支持「织岛/快捷键轻量唤起」与「主窗口深度管理」双路径无缝联动；V0.2 迭代时在侧栏原地解锁「织流」与「工具箱」。

---

### ADR-015 — macOS 26+ Liquid Glass 分层渲染与织岛曜黑青玉融合铁律
- **日期**：2026-11-18（正式定稿新增）
- **状态**：已批准（Accepted）
- **决策**：严格执行**「三层分离、顶边曜黑渐融」**材质规范：
  1. **物理刘海融合层（曜黑渐融禁区）**：在有刘海屏幕上，无论系统处于浅色还是深色模式，物理刘海硬件恒为纯黑；因此织岛全状态顶部贴合领口（`0...safeAreaTop`）必须保持 `#000000` 纯光学黑，展开主体采用**深曜青玉液态玻璃（Obsidian-Celadon Liquid Glass）**自顶向下无缝过渡，严禁在有刘海屏将织岛渲染为脱离刘海的浅白悬浮块。
  2. **悬浮导航与控制层（Liquid Glass 层）**：主窗口悬浮侧栏、顶部搜索与筛选胶囊栏、底部多选批量操作栏、无刘海屏降级胶囊及截图预览悬浮工具条，采用原生 `GlassEffectContainer` + `glassEffect` / `NSGlassEffectView`，辅以温润青玉微染。
  3. **高密度内容承载层（清晰实底）**：织台画布与密集素材卡片/列表采用高可读性实底表面，**严禁玻璃叠玻璃（Glass-on-Glass）**。
  4. **无障碍与功耗护栏**：完整适配「降低透明度」与「减少动态效果」，空闲态零常驻动画渲染。

---

## 3. 新增 ADR 标准模板

```markdown
### ADR-0XX — [决策标题]
- **日期**：YYYY-MM-DD
- **状态**：提议中 / 已批准 / 已替代（替代 ADR-0YY） / 已否决
- **背景**：[触发决策的产品诉求、系统限制或文档冲突]
- **决策**：[清晰、可验证的定稿结论]
- **影响与约束**：[对架构、界面、权限、数据或测试的具体要求]
- **验证依据**：[关联的 PoC 报告、测试用例编号或真机记录]
```

---

### ADR-016 — 确立「微内核宿主 + 一切皆插件（WeaveKernel & Everything-is-a-Plugin）」双轨架构
- **日期**：2026-11-18（架构升级正式定稿）
- **状态**：已批准（Accepted）
- **背景**：若在 V0.1–V0.2 将剪贴板、截图、织台、OCR、解压转换写死为单体紧耦合模块，不仅模块间交叉动作（如「截图后直接钉在屏幕」、「选中图片调用转换」、「织流任意串联」）会产生网状依赖，更会导致 V1.0 无法平滑开放插件生态。参考 Raycast、CodeEditKit、SuperIsland 与 cyclop 的成功经验，必须从首版起确立微内核插件架构。
- **决策**：
  1. **微内核极简化（`WeaveKernel`）**：宿主内核仅负责三大空间舞台（织岛、主窗口、悬浮层）、统一 `WeaveAsset` 存储总线、织流图调度器、能耗治理与权限沙箱门禁。
  2. **第一轨：内置一等公民原生插件（V0.1 起全面落地）**：织台（`builtin.desk`）、剪贴板（`builtin.clipboard`）、区域截图（`builtin.capture`）及后续的离线 OCR、归档解压、图片转换等**全部遵循 `WeavePluginKit` 协议实现**。禁用任一插件时，内核立即停止其后台轮询/监听并卸载其织岛与侧栏入口，实现被禁用插件 `0.0% CPU` 零开销。
  3. **第二轨：外部社区安全扩展（V0.3–V1.0 开放）**：采用 Apple 原生 **`ExtensionKit`（进程隔离扩展）** + 系统内置 **`JavaScriptCore`（免编译声明式液态青玉 UI 扩展，零 Node/Electron 依赖）** 双引擎，默认无网络权限（`.networkNone`），保障安全与统一颜值。
- **裁决补充（2026-11-24，维护者）**：正式工程的目录结构**采用微内核加插件**，以 `REPOSITORY_STRUCTURE.md` 第 1 节的目录树为唯一基准（`WeavePluginKit/`、`WeaveKernel/`、`DesignSystem/`、`Plugins/`），不采用 `Core/` + `Features/` 的四层目录。`ARCHITECTURE.md` 的四层保留为依赖方向的说明，路径已按下表改写：`Core/Domain` → `WeavePluginKit/`；`Core/Application` → `WeaveKernel/`；`Core/Infrastructure` 的存储 → `WeaveKernel/Storage/`；`Features/Island` → `WeaveKernel/StageHosts/` 与 `DesignSystem/Components/`；`Features/Clipboard`、`Capture`、`Desk` → `Plugins/` 下对应插件；`Features/Flow` → `WeaveKernel/FlowEngine/`。同进程的 `CapabilityGate` 是纪律与 CI 检查，不是沙箱，对外文案不得写成隔离。
- **裁决补充（2026-11-25，维护者）**：① 正式批准将 `PLUGIN_ARCHITECTURE.md` 第 6–11 节细化方案并入本 ADR——增设 **`WeaveServices` 系统能力代理层**（全应用单一粘贴板观察器、指针采样器、热键表与文件访问代理，隐私闸门与引用计数零开销启停收归代理层）、声明先行按需激活、织岛翼位纯函数仲裁、三条协作通道及单插件故障隔离预算；② 外部扩展（`ExtensionKit` / `JavaScriptCore`）开放时间统一以 `FEATURE_MATRIX.md` 的 `EXT-01`（**V1.x**）为准，消除原正文 V0.3–V1.0 冲突。
- **裁决补充（2026-12-02，维护者）**：提前补齐完整的微内核插件底座与联动机制（供后续升级现有内置插件与外部扩展共用）：① 在 `WeavePluginKit` 落地能力门禁服务句柄（`PluginContextServices`）、声明式液态青玉 UI 树（`JadeDeclarativeNode`）、强类型 `KernelEventBus`、`PluginDataStore`（POSIX `O_NOFOLLOW`）、`PluginLocalizer` 及全量可执行贡献点（织流算子 `FlowStepExecuting`、织台上下文 `DeskContextExecuting`、动态侧栏 `HubDeclarativeViewProviding`、右上角联合搜索 `WorkspaceSearchContributing`、工具箱微工具 `ToolboxToolContributing`、金纬微变换 `AssetTransformContributing`、统一灵犀上下文梭 `ContextSuggestionContributing`、菜单栏 `MenuBarContributing`、隐私过滤贡献 `ClipboardPolicyContributing`、脱敏诊断 `DiagnosticContributing`、深链 `DeepLinkContributing`）；② 在 `PluginRegistry` 落地 `activationEvents` 按需懒激活与空闲回收、3 次启动失败自动隔离名单、激活超时保护与 `⌥` 安全模式；③ 本轮同步纳入离线沙箱 `JavaScriptCore`（`JSCSandboxedPlugin`）、`ExtensionKit` 进程外宿主骨架（`ExtensionKitHostPlugin` + `ExtensionKitStageView`）与带能力升级差异审查的 `ExternalPluginManager`；④ 通过 `WeavePivot/Resources/Info.plist` 注册 `weavepivot://` URL Scheme 并启用 `AppIntents` 快捷指令入口，全部外部触发严格受安全模式、插件启停与雾隐护盾门禁管控。

---

### ADR-017 — 织岛固定大画布透明 `NSPanel`、动态鼠标穿透与单路径物理形变机制
- **日期**：2026-11-18（吸收开源社区最佳实践定稿）
- **状态**：已批准（Accepted）
- **背景**：对标调研 `cyclop`、`boring.notch` 与 `DynamicNotchKit` 证实：① 动画过程中逐帧调用 `NSWindow.setFrame` 会引发 WindowServer 重排抖动；② 在透明面板上重写 `NSView.hitTest` 返回 `nil` 并不能将鼠标点击穿透给下方的系统菜单栏；③ iPhone 通过通用剪贴板跨设备同步截图时存在「先更新 `changeCount`、后异步传输图像流」的两阶段延迟。
- **决策**：
  1. **每屏固定最大边界透明 `NSPanel`**：每块激活显示器按 `CGDirectDisplayID` 维护唯一顶边锚定透明 `NSPanel`（尺寸固定覆盖展开态最大安全包络，动画期间绝不改动窗口 `frame`）；内部仅用单一 `NotchIslandShape` 通过 `AnimatablePair<CGFloat, CGFloat>` 连续插值顶肩内凹圆角与底角半径。
  2. **动态 `ignoresMouseEvents` 精准穿透**：根据指针坐标是否落在当前织岛实际可视路径内动态切换 `panel.ignoresMouseEvents`，实现非可视透明区域 100% 原生穿透点击底部菜单栏与应用，配合 `.activeAlways` 的 `NSTrackingArea` 维护正确光标形态。
  3. **连续互通异步剪贴流等待**：剪贴板插件检测到已声明图像类型但数据尚未送达（如 iPhone 隔空拷贝截图）时，启动最长 `6s` 轻量退避重试（若期间 `changeCount` 再次变化则立即放弃旧等待），无缝打通「iPhone 截屏复制 → 自动落入 Mac 织台」。
- **裁决补充（2026-11-25，维护者）**：① 因静默态 `ignoresMouseEvents = true` 时 `NSTrackingArea` 收不到鼠标进入事件，正式采纳**自适应定时轮询 `NSEvent.mouseLocation`**（静默空闲 `8 Hz`，近顶边或展开时提频，并与 `SIG-05` 顶边磁吸合并为单一 `PointerSampler` 代理）；② **接受点击展开时织岛面板获取 Key 焦点**（以在零输入监控权限下响应 `Esc` 收起），约束是前台应用（`frontmostApplication`）与菜单栏归属（`menuBarOwningApplication`）不变，且悬停唤醒（`awake`）与拖拽磁吸仍严禁取 Key。

---

### ADR-018 — 织枢七大标志性差异化体验（Signature UX）与分阶段落地策略
- **日期**：2026-11-18（产品竞争力升级定稿）
- **状态**：已批准（Accepted）
- **背景**：为使织枢在同类 macOS 工具中一眼脱颖而出、令人惊艳，需在「液态青玉」视觉之外打造兼具物理触感、东方器物韵味与上下文智能的独创交互，同时严守 V0.1 研发节奏不被过度膨胀拖垮。
- **决策**：确立织枢七大标志性特色并明确版本归属：
  1. **「玉振水波」Metal 涟漪着色器 + 触控板微震动（V0.1 Must）**：文件拖入织岛或任务完成瞬间，利用原生 SwiftUI Metal `ShaderLibrary` 渲染 `360ms` 青玉入水折射微涟漪，并联动 `NSHapticFeedbackManager` 触发清脆触控板力反馈（开启减少动态效果时自动静默降级）。
  2. **「引力唤岛」顶边磁吸预判 + 光标轻晃「游离织囊」（顶边磁吸 V0.1 Must；晃动游离织囊 V0.1 Should / V0.2 Complete）**：拖拽文件距顶边 `60pt` 时织岛提前微张迎接；大屏拖拽轻晃光标可在手边唤出 `88pt` 液态青玉织囊就近收纳。
  3. **「雾隐护盾（Celadon Mist Shield）」一键投屏/咖啡厅防窥（V0.1 Should）**：快捷键 `⇧⌘H` 或菜单栏一键开启，将剪贴板与织台内容覆上不暴露字符长度的青瓷云雾遮罩（非简单高斯模糊），支持悬停单条临时窥视与盲拷。
  4. **「青玉贴屏（Jade Pinning）」置顶描图参考窗（V0.1 Could / V0.2 Must）**：截图或代码片段一键钉在屏幕顶层，支持滚轮调节透明度与鼠标点击穿透（UI 像素走查神器），拖回织岛即归档。
  5. **「灵犀上下文梭」UTType 动态动作注入（V0.1 基础 / V0.2 完备）**：根据素材特征（色值 `#HEX`、JSON、含字图片、多图）动态浮现已安装插件的一键微动作。
  6. **「织结流光」沿刘海轮廓进度灯带（V0.1 Should）**：多步或耗时任务进行时，一缕青玉流光沿物理刘海下缘弧线平滑游走，取代生硬矩形进度条。
  7. **「场景织席（Workspace Profiles）」插件组合一键切换（V0.2 Should）**：一键切换「编码研发席 / 视觉采集席 / 专注演示席」插件启停组合。
- **裁决补充（2026-11-24，维护者）**：第 1 项「玉振水波」与第 2 项的顶边磁吸**保持 V0.1 Must，不降级**。变更流程已补齐：登记为 `SIG-04`、`SIG-05`（Must），第 3、6 项登记为 `SIG-06`、`SIG-07`（Should），并写入 `FEATURE_MATRIX.md`、`PRD.md` 与 `TEST_PLAN.md`（`TC-SIG-04..07`）。**四项均无任何 PoC 证据，用例全部未执行**；`SIG-04/05` 自此是 V0.1 发布的硬门槛（M5 门禁要求全部 Must 通过）。尚未确定：两项 Must 排入哪个里程碑；顶边磁吸感知其他应用内文件拖拽的公开 API 路线；`⇧⌘H` 的替代快捷键。第 2 项的游离织囊、第 4 项青玉贴屏、第 5 项灵犀上下文梭的 V0.1 部分仍未单列需求 ID。 同日补充：`SIG-05` 的隔离实验见 [POC-MAGNET 报告](../testing/reports/2026-11-24/POC-MAGNET.md)。三轮共 14 次真实的文件拖拽证实零权限下可以感知拖拽并接住投放（13 次投放全部接住），同时发现接住投放会使本应用成为前台应用（违反「不抢焦」）。原因在第 3 轮查清：文件在面板上悬停约 `0.8 s` 后系统会激活本应用。两种办法在实验应用上各 3 次真实拖放都有效：一被激活立即交还，活动约 `57 ms`；拖拽期间把激活策略改为禁止激活，一次都没有被激活；都没有丢投放。实验应用与正式应用同为 `LSUIElement` 辅助应用，但实验应用没有主窗口；主窗口开着时两种办法的表现 **未执行**。文本拖拽、`Esc` 取消 **未执行**。不构成 `SIG-05` 达标的结论。
- **裁决补充（2026-11-24，维护者，顶边磁吸实验收口）**：`poc/drag-magnet` 到此收口，不做第 4 轮。感知的公开 API 路线已由实验确定：只读主键状态、指针位置与拖拽粘贴板的变更计数，不申请任何权限。实验同时查清，文件在织岛上悬停约 `0.8 s` 后系统会激活本应用。正式模块的对策：文件拖近时临时禁止激活，拖拽结束后恢复；仍被激活则立即把前台交还。`TC-SIG-05` 的「前台应用与键盘焦点不变」不放宽。实验没有覆盖的情况（主窗口开着、从自己的窗口拖入、文本拖拽、`Esc` 取消）并入 `TC-SIG-05`，在正式模块上验证。这不是 `SIG-05` 达标的结论，`TC-SIG-05` 仍为 **未执行**。
- **裁决补充（2026-11-25，维护者，遗留细则与排期定稿）**：① `SIG-04`（玉振水波）与 `SIG-05`（引力唤岛）作为 V0.1 Must 正式排入 **M2** 随织岛模块一并落地；② `SIG-05` 触发范围限定为**织岛附近水平区域**（避免向浏览器标签栏等顶部两侧拖放时误触）；③ 无输入监控权限下，未碰过面板时的 `Esc` 取消接受「松开鼠标后收回」（碰过面板则靠 `draggingEnded` 即时收回），同步更新 `TC-SIG-05` 措辞；④ V0.1 磁吸仅识别 `public.file-url`，文件承诺（File Promise）排入 V0.2；⑤ `WEAVE_ISLAND_SPEC.md` 第 5 节状态转换表并入拖拽 3 行并与指针采样合并为单一采样器；⑥ `SIG-06`（雾隐护盾）避开 Finder `⇧⌘H` 与系统「隐藏其他」`⌥⌘H`，默认快捷键正式定为 **`⇧⌘M`**（Mist）。

---

### ADR-019 — V0.1 三项标志性体验：墨晕生长、归岛飞线、键盘优先检索
- **日期**：2026-11-19
- **状态**：已批准（Accepted · 效果与性能待 PoC 验证）
- **背景**：同类刘海工具外观与交互高度同质（黑色药丸、弹簧展开、悬停驱动）。维护者从五个候选中选定三项进入 V0.1，分别覆盖动效、空间感与交互方式，全部只用公开 API。
- **决策**：
  1. **墨晕生长（`SIG-01`，V0.1 Should）**：有刘海屏织岛展开时，轮廓边缘先以墨在宣纸上晕开的方式外扩，约 `120 ms` 后收敛为清晰的 `NotchIslandShape`。总时长不超出 ADR-012 的 `compactExpand` / `fullExpand`，顶部 `0...safeAreaTop` 领口始终是 `#000000` 实边，不参与晕染。
  2. **归岛飞线（`SIG-02`，V0.1 Should）**：用户**主动**完成区域截图或点击「收入织台」后，一条青玉细线带着缩略图从起点飞入刘海。被动的剪贴板自动记录不触发。起点为截图选区中心；没有选区时取触发瞬间的指针位置（公开 API 无法得知其他应用内的复制位置，不伪造）。
  3. **键盘优先检索（`SIG-03`，V0.1 Should）**：`⌥Space` 唤起织岛后可直接打字，在剪贴板历史、织台素材与已启用插件的命令中统一筛选；方向键选择，`Return` 执行默认动作，`Esc` 先清空输入再收起。
- **影响与约束**：
  - 三项均为 Should：全力实现，但不阻塞 V0.1 发布；各自先在 `poc/` 验证，通过后才进入正式模块。
  - 开启「减少动态效果」时，墨晕退化为不透明度淡入，飞线退化为织岛结果态提示；开启「降低透明度」时墨晕使用实色。
  - 飞线使用一个忽略鼠标事件的瞬态透明覆盖窗，存在时间不超过 `400 ms`，动画结束立即销毁，不构成常驻全屏层。
  - 检索只在用户显式按下热键后让面板成为 Key 窗口，遵守暂停记录与雾隐状态，不建立额外的后台索引进程。
  - ADR-018 的其余特色不因本条改变。「玉振水波」经 2026-11-24 裁决保持 Must（见 ADR-018 裁决补充）。
- **验证依据**：`TC-SIG-01..03`（`TEST_PLAN.md`）。2026-11-21 起有 `poc/island-fusion` 的注入级自动化证据（[POC-FUSION 报告](../testing/reports/2026-11-21/POC-FUSION.md)）；真机手工与观感仍为 **未执行**，墨晕的掉帧代理指标未达「展开期间无掉帧」。 2026-11-22 用 Instruments 实测：`SIG-01` 的「展开期间无掉帧」**不达标**，但去掉墨晕后掉帧不变，原因是内容视图的创建而非墨晕（[掉帧实测报告](../testing/reports/2026-11-22/POC-FUSION-HITCHES.md)）。 维护者 2026-11-23 答复目视看不出卡，但所看实例是终端直接启动的、也未含检索结果列表，与测量条件不同（同一报告第 6 节）。
- **裁决补充（2026-11-25，维护者）**：① 接受 `poc/island-fusion` 内容首次创建停顿现状进入正式模块，晋升时同步优化视图复用并做真机复测；② 保留 `SIG-01` 墨晕作为 V0.1 Should，观感与降级在正式模块真机目视验收；③ 批准将「`compact` + 首个可见字符 → `expanded`」与「`dormant`/`awake` + 用户主动收入 → `result`」两行正式并入 `WEAVE_ISLAND_SPEC.md` 第 5 节状态转换表。

---

### ADR-020 — 本地结构化存储引擎锁定系统原生 SQLite（FTS5）
- **日期**：2026-11-25（正式定稿批准）
- **状态**：已批准（Accepted）
- **背景**：先前规格在 `SQLite（FTS5）` 与 `SwiftData` 之间长期并列未定。剪贴板与织台需要毫秒级中英文全文检索、无痕「仅内存模式」零落盘无缝切换、显式事务原子清空（同步回收关联 UUID Blob 且零破坏外部文件）以及崩溃后确定性孤儿文件对账。
- **决策**：
  1. `WeaveKernel/Storage/` 正式锁定 macOS 系统内置 **`libsqlite3` + FTS5 全文索引**（零第三方依赖），开启 WAL 模式与外键约束；
  2. 「仅内存模式」直接切换为 SQLite `:memory:` 数据库实例，保证应用退出零落盘、接口与持久化模式 100% 一致；
  3. 元数据索引存放在 `~/Library/Application Support/WeavePivot/Database/`，受管二进制载荷独立存放于 `ManagedBlobs/`（POSIX 目录 FD + `O_NOFOLLOW` + 原子重命名），所有删除与一键清空走显式 SQLite 事务并对账回收 UUID Blob。
- **影响与约束**：不再在生产工程引入 SwiftData 或第三方 SQLite ORM 包；M3 开工即围绕 `libsqlite3` 实现 `AssetRepository` 并补充事务崩溃恢复与孤儿对账集成测试（`TC-DATA-01`、`TC-CLIP-04`）。
- **验证依据**：ADR-006、ADR-009、M1b 安全缓存验证报告（`POC-CLIP.md`）。

---

### ADR-021 — 织岛静默态「盘纬流光金线」与「金纬（Weave Weft）」顶边悬带交互规范
- **日期**：2026-11-27（维护者定稿批准）
- **状态**：已批准（Accepted · 修订 ADR-015 静默态零发光条款）
- **背景**：为将剪贴板历史、即时截图与常用片段升级为低摩擦空间化快取体验，项目吸收开源顶边悬带模型（借鉴 MIT 交互物理思路，100% 原创东方器物视觉与 Swift 原生实现）并将其命名为 **「金纬（Weave Weft）」**。
- **决策**：
  1. **静默态「盘纬流光金线」（修订 ADR-015）**：有刘海屏顶部 `0...safeAreaTop` 物理接缝仍严守 `#000000` 纯光学黑，但在织岛轮廓底缘与左右圆肩外缘叠加 `1.0 pt` 低饱和暖赤金丝线（`#DFBE7A`）；无刘海屏降级为顶边居中极细金丝微胶囊。
  2. **三档能耗节律开关**：默认采用 **「微金触光（`pulseOnEvent`）」**（常态为静态暗金细线，零常驻动画开销；仅在新复制、新截图入库或光标靠近屏幕顶边时扫过 `1.2 s` 柔和金芒）；设置内提供开关开启 **「全天候低频缓流（`ambientFlow`，限帧 ≤ 20 fps）」** 及回退 **「纯黑隐匿（`hidden`）」**；遇全屏应用、低电量模式或「减少动态效果」时自动静止。
  3. **悬停抽丝展线 & `⇧⌘V` 一体快搜**：鼠标悬停织岛经 `150 ms` 防抖（复用单一 `PointerSampler`，零额外轮询），边框金线向左右抽丝拉展为抛物线微弧「金纬」悬带，非激活不抢占前台焦点，全屏应用默认防误触；按 `⇧⌘V` 直接展线并唤醒下方液态青玉搜索胶囊（同步检索正文、链接、文件名与本地 Vision OCR 识字结果）。
  4. **东方器物分区与贴屏合一**：「同心织结」左定右流（结左置顶项挂鎏金墨玉扣稳锚不动、结右新项挂素青玉扣横向滚览）；右键「青玉贴屏（Hold）」与 ADR-018 #4 合一，支持图片与可划词文本置顶悬浮对照。
- **影响与约束**：严格使用公开 `NSPanel` / `SwiftUI` / `CGEvent` / `QuickLookUI` API；透明空白区 100% 鼠标穿透；摘下外部文件绝不删除原件。
- **验证依据**：详见 [WEAVE_WEFT_INTERACTION_SPEC.md](../design/WEAVE_WEFT_INTERACTION_SPEC.md) 与 [CLIPBOARD_ROADMAP_TRACKER.md](../product/CLIPBOARD_ROADMAP_TRACKER.md)（`CLP-12` ~ `CLP-17`）。

---

### ADR-022 — 可扩展设置信息架构、插件三元注册契约（快捷键 / 权限 / 设置）与插件市场演进基线
- **日期**：2026-11-29（维护者定稿批准）
- **状态**：已批准（Accepted · 扩展 ADR-016 微内核契约，补充修订 ADR-014 设置页市场预留口径）
- **背景**：随着剪贴板、区域截图、织流、工具箱等内置插件落地与 V1.x 外部插件生态临近，原设置页与 `WeavePluginKit` 暴露出四项结构性瓶颈：① 设置页 3 栏固定（所有子页右侧常驻 `previewColumn`），造成空间浪费与开关重复；② 快捷键写死为封闭枚举 `GlobalShortcutAction`，插件无法动态声明热键且停用后无法自动释放；③ 系统 TCC 权限与 `PluginCapability` 分散在各业务页，缺少统一的透明权限审计中心；④ 所有插件配置耦合于单一巨型 `UserSettings` 与硬编码 `ShellViews`，无法平滑演进至 `.weaveplugin` 开发规范与插件市场。
- **决策**：
  1. **设置界面 8 分区信息架构与自适应布局**：
     - **系统核心（侧栏顶部固定）**：
       1. **通用**：语言、织岛基础行为，以及常驻不可停用的核心插件 **织台（`builtin.desk`）** 配置（外部文件引用/复制策略、未固定清理提醒等）。
       2. **外观（唯一带实时微型预览区）**：玉石强调色（`JadeMaterial`）、**织岛与金纬视觉及悬索交互**（盘纬流光金线样式、悬停展开金纬、悬停卡片放大、金纬卡片尺寸）、系统无障碍降级态只读反馈；其余设置页移除右侧 `previewColumn`，回归清爽 2 栏阅读布局。
       3. **插件**：场景织席（`WorkspaceProfile`）、已安装插件管理（含核心锁定/启停/版本/能力标签/故障熔断态/直达设置），并**预留「发现市场」与「本地 `.weaveplugin` 验证加载」入口**（补充修订 ADR-014：此入口不得展示虚假目录或静默联网，须诚实呈现本地离线信任模型与真实本地清单检验能力）。
       4. **快捷键**：内核与所有已启用插件动态注册的快捷键统一管理表，按归属（内核 / 各插件）分组，支持内联录键、跨插件冲突检测、macOS 系统保留键防冲突、单条清空与恢复默认。
       5. **权限与隐私**：动态汇总所有已启用插件依赖的 **macOS 系统权限**（剪贴板读取、辅助功能、屏幕录制、文件夹访问书签，纯被动状态查询零静默弹窗）与 **`CapabilityGate` 插件能力审计矩阵**；集中承载全局「雾隐护盾（Mist Shield）」、本地离线声明与受管缓存清理；对「剪贴板排除应用与敏感正则」提供**只读摘要行 + 一键跳转至剪贴板设置**（避免两处重复表单）。
     - **插件设置（侧栏中部独立动态区）**：仅自动呈现 **「已启用 且 声明了配置项」** 的插件（初期自动挂载 `剪贴板`、`区域截图`、`织流`；无配置项的插件如当前 `工具箱` 不占空位）；停用正在浏览的插件时自动回退至「插件」总览页。未来插件数量超出侧栏舒适阈值（> 8）时保留置顶与「插件」页搜索直达。
     - **信息与开发（侧栏底部固定）**：**关于**（品牌徽章、版本、用户主动点击后通过默认浏览器打开的 GitHub 项目链接、脱敏诊断 JSON 复制）；**设计系统**严格以 `#if DEBUG` 隔离，Release 正式包绝不暴露。
  2. **插件三元注册契约（`WeavePluginKit` V2）**：
     - **元数据升级（`PluginManifest` V2）**：补齐 `summaryKey`、`iconName`、`author`、`category`、`license`、`minMacOSVersion`、`activationEvents`（声明先行、按需激活）与 `trustLevel`（`.builtInCore` / `.notarizedExtension` / `.localDeveloper`），向后兼容既有 JSON 编解码。
     - **快捷键注册契约（`ShortcutContributing`）**：将封闭枚举 `GlobalShortcutAction` 泛化为带命名空间的 `ShortcutActionID`（如 `kernel.toggleIsland`、`builtin.clipboard.showHistory`、`builtin.capture.region`）与 `ShortcutDescriptor`（含 `scope`、`defaultCombination?`）。第三方插件默认热键必须为 `nil` 或经冲突降级，严禁静默抢占已有键位；插件停用时 `GlobalShortcutManager` **自动反注册释放系统热键**；`SettingsStore` 自动平滑迁移旧版 `customShortcuts` 键名。
     - **双层权限注册契约（`PluginCapability` × `OSPermissionKind`）**：清单区分 `requiredCapabilities`（缺一不可激活）与 `optionalCapabilities`（按子开关按需触发，未开启功能绝不索权）；每项 `PluginCapability` 静态映射其对应的 `OSPermissionKind` 与 `usageReasonKey`，驱动「权限与隐私」页零硬编码自动审计。严守 ADR-006 默认零网络红线与 ADR-016 诚实边界（同进程内置插件为契约纪律 + CI 检查，OS 级沙箱归属 V1.x `ExtensionKit` / `JavaScriptCore`）。
     - **双轨设置注册契约（`SettingsContributing`）**：
       - **轨道 A（声明式 Schema，全层级通用、第三方强制）**：插件声明 `[PluginSettingSection]` / `[PluginSettingField]`（开关、分段、下拉、文本、正则列表、动作、权限状态条等），宿主使用 100% 原生 Jade 组件自动渲染，强制保证「液态青玉」视觉一致、双语与无障碍完整。
       - **轨道 B（原生视图逃生口，仅限 `.builtInCore`）**：允许剪贴板等重交互内置插件提供原生 SwiftUI 设置体，由宿主统一包裹插件顶栏（图标、版本、启停开关、权限胶囊）。
       - **插件隔离存储（`PluginSettingsStore`）**：面向未来插件建立独立命名空间 `Preferences/Plugins/<pluginID>.json`（`0o600` 权限，含 `schemaVersion`），卸载插件可清理其自有偏好而绝不触碰外部用户原文件；内置插件维持与 `UserSettings` 的平滑兼容迁移。
  3. **`.weaveplugin` 开发规范与离线优先插件市场契约**：
     - 冻结 `.weaveplugin` 包目录结构（`manifest.json`、`Localizable.xcstrings`、模板图标、入口载体）与 `docs/engineering/PLUGIN_DEV_GUIDE.md` 开发者规范。
     - 未来插件市场严守 ADR-006 离线优先：默认零后台联网轮询，仅用户主动触发「发现 / 刷新」才拉取只读签名索引；安装前强制展示**权限透明审查卡**；延续 ADR-016 连续 3 次激活失败熔断与 `⌥` 安全模式。
- **影响与约束**：
  - 全部公开 API 保持 100% 原生 Swift 6 + SwiftUI + AppKit（`macOS 26.0+`），零私有 API、零第三方依赖、零 Swift 警告。
  - 「权限与隐私」页仅在展示时调用被动查询 API（`NSPasteboard.general.accessBehavior`、`AXIsProcessTrusted()`、`CGPreflightScreenCaptureAccess()`），严禁打开设置页即触发系统弹窗。
  - 停用 `CapturePlugin` 必须同步停止 `SystemScreenshotWatcher` 与释放区域截图全局热键，确保 ADR-016 禁用插件 `0.0% CPU` 承诺。
  - 需同步维护中英双语 `Localizable.xcstrings`、无障碍标签、Reduce Motion / Reduce Transparency 适配与 `--smoke` 冒烟验证。
- **验证依据**：`WeavePluginKit` 契约单测、快捷键动态注册/注销与旧配置迁移单测、权限映射与零弹窗单测、设置页 8 分区中英及不透明降级离屏验证、原生 `--smoke` 与 Universal Release 签核（详见关联实施计划与 `PLUGIN_DEV_GUIDE.md`）。

---

### ADR-023 — 织流 V2 架构重构：单引擎算子注册表、流式载荷模型、优化三栏工坊与全场景触发闭环
- **日期**：2026-12-02（维护者拍板批准）
- **状态**：已批准（Accepted · 演进 ADR-002 / ADR-016 / ADR-022，追踪台账见 `docs/product/FLOW_ROADMAP_TRACKER.md`）
- **背景**：随着剪贴板（24/24）、截图工坊（22/22）、工具箱（21/21）与微内核 16 大贡献点相继成熟，早期 M6/M7 阶段的织流实现暴露出六项结构性瓶颈：① `FlowPresetRunner` 与 `WorkflowOrchestrator` 双引擎并存、界面「编排室/预设」割裂；② 内置算子硬编码在 `WorkflowStepKind` 并靠黑名单屏蔽插件重复项，`.pluginStep` 丢失 `UTType` 静态校验；③ 未选素材时默认静默扫全库最多 500 条织台记录，且缺乏显式输入源与运行产物预览；④ `WorkflowPipelineItem` 全内存加载存在大载荷峰值风险；⑤ 触发摩擦过高，织台/金纬/织岛/截图无法一键后台直跑，用户工作流无法绑定独立全局热键或动态暴露给系统快捷指令。
- **决策**：
  1. **单引擎与织方模板（Single Engine & Flow Recipes）**：彻底取消「编排室 / 预设」双模式切换，将旧版 `FlowPresetRunner` 收口为统一引擎兼容门面；全部高频预设升级为内置「织方模板（Flow Recipes）」，与用户自定义工作流共享单一 `WorkflowOrchestrator` 引擎、持久化模型与 `.weaveflow` 安全导入导出格式（导入强制清空外部导出路径防止目录越权）。
  2. **真·统一算子注册表与流式载荷（Unified Operators & Streaming Payload）**：扩展 `WeavePluginKit`（`PluginSettingValue`、`PluginSettingControl` 富控件、`FlowStepDescriptor` 分类/并发/搜索词、以及支持受管临时文件 `fileURL` 溢出与 `metadata` 的 `PluginFlowItem`），将工具箱高频离线能力（AI 抠图、目标体积压图、EXIF 洗白、PDF 合并/渲染、结构化互转、文本脱敏、正则替换、视频转 GIF 等）、剪贴板与截图算子统一接入 `FlowStepExecuting`，`WorkflowValidator` 基于真实 `UTType` 端口做链路校验；执行层支持限流 `TaskGroup` 并发、单项容错跳过与分步快照。
  3. **优化后的三栏织流工坊**：保留并升级三栏结构（左：我的织流 + 可折叠织方模板库；中：显式输入源卡片 [禁空选暗扫 500 条] + 可拖拽重排/原位插入/带流动介质胶囊的算子链 + 固定交付出口卡；右：步骤参数 / 产物与运行轨迹双签，支持原位文本复制、缩略图/体积对比、青玉贴屏与原生 `NSItemProvider` 拖出）。
  4. **全场景零摩擦触发闭环**：打通织台/剪贴板/金纬右键「交付织流 ▸」按类型匹配一键后台直跑（不抢焦）、织岛顶边 `SIG-05` 拖拽坞最多 3 枚置顶 **Drop-to-Flow** 落槽（无置顶时 100% 保持原双区几何）、截图浮卡一键接续织流、依托 `ADR-022` 为每条工作流动态注册独立全局快捷键，并升级 `AppIntents` 动态暴露 `WeaveFlowEntity` 与 `RunWeaveFlowIntent`。
  5. **分阶段路线边界**：Phase 1 聚焦上述单引擎重构、统一算子、三栏工坊与全场景直跑；Phase 2 规划轻流控（条件滤网/多路分发/跨步变量）、零轮询 `FSEvents` 目录守望与场景织席联动；Phase 3 规划 macOS 26+ 端侧 `FoundationModels` 离线 AI 算子与自然语言织流（仅编排期介入，重复执行保持 100% 确定性原生零开销）及 `.weaveflow` 社区生态。
- **影响与约束**：
  - 严守 `ADR-006` 离线隐私（含雾隐护盾下禁止泄露自定义工作流名称与剪贴板输入）、`ADR-009` 非破坏性原文件保护（外部输入只读，临时文件落 `0o700` 受管目录并在结束后自动清理）、`BKD-03` 零跨插件耦合、`JUI-15` 算子图标唯一性与 `MOT-01..05` 零空闲轮询。
- **验证依据**：`FLOW_ROADMAP_TRACKER.md` Phase 1 全量单测、32 条全栈工程门禁（`scripts/check-engineering-standards.py`）、`xcodebuild test` 全绿、离屏浅/深/降低透明度视觉验收、Debug `--smoke` 与 Universal Release 打包验签。
- **Phase 2 增量收口（2026-12-13）**：交付 `FLOW-P2-01`..`05`（`.flowBranch`/`.flowFork`/`.folderWatch` 三枚专属青玉图标、`WorkflowExpressionEvaluator`、`FSEvents` 零轮询 `FlowFolderWatchService`、自定义灵犀规则与场景织席联动）。
- **Phase 3 增量收口（2026-12-13）**：交付 `FLOW-P3-01`..`04` 全栈落地（`20 / 20` 完整收官）：
  1. **100% 离线端侧智能算子（`WeaveServices/FlowOnDeviceAIService.swift`）**：基于 `FoundationModels` `@Generable` + 确定性本地 `NaturalLanguage`/正则回退，严格在入模前执行 `SensitiveContentFilter.redactMatches` 预脱敏、`≤ 2,400` 字符上下文预算裁剪、雾隐护盾拦截（`WorkflowExecutionError.mistShieldBlocked`）并向用户诚实展示当前使用引擎（Apple 智能 vs 本地确定性引擎）；配套专属图标 `.aiSpark` 与内置配方 `ocrExtractStructuredJSON`；
  2. **自然语言生成确定性织流（`FlowPromptToWorkflowCompiler.swift`）**：严格按已注册 `WorkflowStepTemplate` + `availablePluginSteps` 白名单映射生成可编辑 `SerialWorkflowDefinition`（显式剔除 `.externalTool` 与未知算子、自动补齐安全交付锚点），日常重复跑流 zero LLM 开销；配套专属图标 `.promptFlow`；
  3. **`.weaveflow` v3 与权限安全审查卡（`WorkflowValidationAndExport.swift`）**：升级至 Schema v3（100% 向后兼容 v1/v2 导入），导入时独立扫描 AST 生成 `WeaveFlowImportReview`（不轻信导出头声明，强制剥离外部目录路径与宿主外部命令 UUID 绑定，区分缺失 vs 已停用插件并支持一键跳转插件设置）；配套专属图标 `.recipeAudit`；
  4. **默认关闭的受控 CLI / 本地 stdio MCP 扩展轨道（`FlowExternalToolRunner.swift`）**：`FlowExternalExtensionPolicy.isEnabled` 默认 `false`（绝不随 `.weaveflow` 导出），严格要求显式白名单、`PathSafetyGuard(rejectSymlinks: true)` 普通可执行文件校验、零 `/bin/sh -c` 直接 `Process` 拉起、最小化脱敏环境变量、`4 MB` 输出上限、雾隐护盾与安全模式双阻断以及超时/取消强制杀进程；支持 `.cliPipe` 与零联网本地 stdio JSON-RPC 2.0 `.mcpStdio`（`initialize` + `tools/call`）；配套专属图标 `.terminalBridge`。

---

### ADR-024 — 织岛 2.0（Weave Island 2.0）：$G^2$ 超椭圆三气质材质、120 Hz 流体物理引擎、全面个性化配置与顶边真岛实时预览
- **日期**：2026-12-02（维护者拍板批准）
- **状态**：已批准（Accepted · 演进 ADR-012 / ADR-015 / ADR-017 / ADR-018 / ADR-019 / ADR-021 / ADR-022）
- **背景**：第一代织岛已完成固定画布顶边融合与三舱闭环，但仍存在三项核心短板：① 视觉层次单薄（`addQuadCurve` 耳角生硬、内部灰框同质化、`expanded` 恒定 `280 pt` 形成大片空黑盒、120 ms 墨晕短暂关停原生玻璃导致跳闪）；② 动效机械（状态与布局事务分离引发重排抖动、60 Hz `Timer` 驱动水波、缺少上下双指橡皮筋手势）；③ 个性化极度缺失（仅有静默金边与胶囊位置 2 项独立开关，未继承主窗 `AppearancePreferences`，缺少独立设置页与顶边真岛实时预览）。
- **决策**：
  1. **材质与几何升级（Phase 1）**：将 `NotchIslandShape` 升级为 $G^2$ 曲率连续三次贝塞尔超椭圆与 `14 pt` 羽化纯黑领口（`0...safeAreaTop` 严格 `#000000`、`ADR-015` 不可破），引入三套一键气质预设（`.obsidianGlass` 玄墨液态玻璃 / `.pureObsidian` 纯墨隐身 / `.celadonLustre` 青玉润光）、顶部线性淡出环境投影、内容驱动动态黄金尺寸（`IslandExpandedContentMetrics`）与迷你八雅货架编码；废除前 120 ms 关停原生玻璃的墨晕实现，改为全程无染色 `.glassEffect(.regular)` + `.blurReplace` 焦距浮现 + 固定终态宽度外框裁剪（Zero-Reflow Morphing）。
  2. **120 Hz 原生流体物理与四向手势（Phase 1）**：以 `IslandMotion`（双轴错拍果冻弹簧 + 严格临界阻尼 `bounce: 0.0` 回吸）替代刚性收起曲线；以 SwiftUI `Animatable` + 多玉种 RGB `weaveJadeRipple` Metal 着色器彻底消灭 60 Hz 动画 `Timer`；升级 `ReturnFlightOverlay` 为真实缩略图水滴吞咽飞线；新增展开态底缘青玉拂光（`cursorSpecularX`）与非打扰微探头（`sneakPeekSlim` / `inlineWings`）；新增零 TCC 纵向双指橡皮筋拉出/推回手势（`IslandVerticalPullRecognizer`，并支持在悬停金纬展开态下直接下滑丝滑收起金纬并拉出织岛）。
  3. **完整 `IslandPreferences` 与独立「织岛」设置页（Phase 2）**：在纯 Foundation `WeavePluginKit/IslandPreferences.swift` 落地 25 项完整配置模型并挂载于 `UserSettings.island`（100% 无损迁移旧版 JSON 并与旧字段双向同步），全量联动 `AppearancePreferences` 与 9 大 `JadeMaterial`；涵盖 3 套气质、3 个一键情景预设、3 档尺寸、金纬/玉石双色韵 GPU 静默边光、4 种动效风格、悬停行为/灵敏度/单击行为、四向手势与磁吸/织囊/飞线/水波/拂光/触觉独立开关、3–5 枚自选可重排枢台快捷磁贴、多屏策略、无刘海屏三形态（悬空胶囊 / 顶边 `4 pt` 玉丝 / 贴顶拟态刘海）与三位置（居左/居中/居右）、全屏策略与公开 `NSWindow.sharingType = .none` 录屏隐身。
  4. **顶边真岛实时预览锁与右键原地菜单（Phase 2）**：在设置侧栏核心区新增独立一级页签「织岛」（配套经 `jade-icons` 生成并验收的专属 `.weaveIsland` 动态青玉图标），内置顶边真岛实时预览控制条（不抢占设置窗焦点，切离或关闭自动解锁）与水波/飞线实机试播按钮；织岛非卡片区新增右键 `JadeContextMenu` 支持原地切换气质、雾隐与录屏隐身。
  5. **Phase 3 演进预留**：macOS 26 `GlassEffectContainer` 卫星珠玉露分合、GPU 单 Pass `JadeBorderBeam` 游龙任务边光、与 `CustomWorkspaceProfile` 情景织席联动以及 `open` 启动实机 `Animation Hitches` 压测。
- **影响与约束**：
  - 严守 `BKD-01`（`IslandPreferences.swift` 零 UI 导入）、`BKD-03`（快捷动作经宿主回调路由、零跨插件耦合）、`JUI-13`（原生 `.glassEffect` 仅收口于 `DesignSystem/`）、`JUI-15`（`.weaveIsland` 与 9 枚快捷动作图标 100% 专属无重复）、`MOT-01..05`（零空闲动画定时器、`--smoke` 空转 CPU `< 0.1%`）与 `ADR-006` 零联网离线隐私；录屏隐身仅用公开 `NSWindow.sharingType`。
- **Phase 3 增量收口（2026-12-03）**：在 `DesignSystem/Components/IslandOpticalEffects.swift` 集中落地 GPU CoreAnimation「游龙玉丝（`IslandJadeBorderBeamLayerView`）」轮廓彗星流光与 macOS 26 无染色 `GlassEffectContainer` + `glassEffectID` 液态玻璃卫星玉珠（严守 `JUI-13` 与 `MOT-01..05`）；扩展 `WorkspaceProfile` / `CustomWorkspaceProfile` 与 `PersistedPreferences.islandPreferencesBeforeProfileOverride` 实现场景织席无损联动（进入「专注演示」自动切纯墨防误触 + 录屏隐身，切回「全能织枢」无损恢复用户原调教）。
- **验证依据**：`verify_jade_icons.sh`（156 枚全检）、`scripts/check-engineering-standards.py`（32 条全绿，192 文件 0 违规）、`xcodebuild test` 全量 351/351 单测（含 `IslandStageTests` 51/51）、`IslandSettingsView`/`PluginsAndMarketplaceSettingsView`/GPU `JadeBorderBeam` + 卫星玉珠离屏视觉走查、Debug `--smoke` 66/66（空转第 3 样本 CPU `0.0076%`）、Universal Release 打包验签及 LaunchServices `open -n` + `xcrun xctrace` 轻量 `Hitches` 实测（`0` hitches、`0.0%` 空转 CPU）。详见 `docs/testing/reports/2026-12-03/WEAVE-ISLAND-2-PHASE3.md`。

---

### ADR-025 — 织岛 3.0（Weave Island 3.0）：模块化插件双形态上岛、有界弹性非固定画布与三态职责收敛
- **日期**：2026-12-03（维护者拍板批准）
- **状态**：已批准（Accepted · 演进 ADR-012 / ADR-015 / ADR-016 / ADR-022 / ADR-024）
- **背景**：织岛 2.0 完成了 $G^2$ 超椭圆三气质、120 Hz 流体物理与 25 项个性化配置，但面向未来音频控制、日历、天气、随手便签及第三方插件上岛时暴露出三项结构性限制：① 枢台（Hub）底部重复展示近期文件，与货架（Shelf）及金纬（Weft）存在职责重叠；② 货架混杂剪贴板与织台条目，未清晰绑定为纯织台文件舱；③ 展开态采用相对固定的槽位宽高，无法根据挂载微件数量或独立插件舱需求自适应弹性缩放，亦缺少纯 Foundation 的插件上岛契约。
- **决策**：
  1. **三态职责清晰收敛（Step 1）**：
     - **金纬（Weft）**：专职悬停态近期剪贴板与素材速取带（逻辑保持不变）；
     - **枢台（Hub）**：彻底移除底部近期文件条，回归「搜索栏（`26 pt`）+ 3–5 枚紧凑快捷磁贴（`46 pt`）+ 可选模块化插件 `4 × 2` 2D Bento 微件网格」；当 `0` 个微件开启时，画布自动弹性收束为极简紧凑高度（`436 × 102 pt` 领口下方）；
     - **货架（Shelf）**：收敛为**纯织台文件工作舱**（`468 pt` 宽，仅同步 `DeskStore` 织台常驻文件，最多 `16` 项），顶部内置曜黑青玉类型筛选胶囊（全部 / 图片 / 文档 / 链接）与匹配计数，保留原样拖出与悬停快览。
  2. **双形态插件上岛契约（`WeavePluginKit/IslandWidgetContracts.swift`）**：
     - 冻结纯 `Foundation` 协议 `IslandWidgetContributing`（严守 `BKD-01` 零 UI 导入），支持插件按需声明两种上岛形态：
       - **形态 A · 枢台横向 2D Bento 微件（`.hubGrid`）**：参考 iPhone 主屏 / StandBy 比例采用 **`≤ 4 列 × ≤ 2 行`（上限 `8` 格，最多并排展示 `4` 枚宽 `2` 插件，无纵向滚动高塔）** 紧凑网格，单格尺寸 `132 × 84 pt`（`8 pt` 间距，`2×1 = 272 × 84 pt`，`2×2 = 272 × 176 pt`，卡片圆角 `15 pt`）；由纯 2D 占位矩阵求解器 `IslandBentoGridSolver` 横向优先紧密装箱（支持 `2×2` 与双行 `2×1` 零空洞并列），超限微件归入 `overflowWidgetIDs` 并在设置页以琥珀「`4×2 已满`」与「`N / 8 格`」徽标清晰提示；
       - **形态 B · 顶翼独立插件舱（`.dedicatedCompartment`）**：最多同时展示 `4` 个活跃插件舱室（默认紧凑规格 `468 × 204–214 pt`），按需挂载于顶带左翼分隔圆点（`·`）之后，支持点击切换与触控板双指横扫统一遍历；同时支持 `.both` 双形态共存。
     - 岛上微件界面统一经 `PluginDeclarativeUI`（`PluginViewNode`）由宿主曜黑液态青玉渲染器（`IslandObsidianDeclarativeView`）绘制，强制保障深色高对比、零原生控件回退（`JUI-10` 使用 `JadeTextField`）与双语无障碍一致。
  3. **有界弹性非固定画布引擎（Bounded Elastic Canvas）**：
     - 升级 `IslandExpandedContentMetrics` 支持 `.hubBento(IslandBentoGridSolution)`、`.shelf(itemCount:hasFilterBar:)` 与 `.plugin(preferredWidth:preferredHeight:)`；
     - `IslandLayoutEngine` 为弹性展开施加紧凑桌面天花板（主体宽按 `1–2 列 = 436 pt`、`3 列 = 476 pt`、`4 列 = 576 pt` 自适应且 `≤ min(604 pt, 屏幕宽 × 48%)`；主体高 1 行 `194 pt`、2 行封顶 `286 pt` 且 `≤ min(300 pt, 可见屏高 × 36%)`；外底圆角 `26 pt`），彻底告别超大黑盒与无限纵向膨胀；
     - 保持 `0...safeAreaTop` 纯光学黑领口（`ADR-015` 不可破）与零重排外框裁剪。
  4. **配置模型、设置面板与 Step 1 零权限示范闭环**：
     - `IslandPreferences` 新增向后兼容字段 `widgetPlacements: [IslandWidgetPlacementConfig] = []`（旧 JSON 缺省平滑回退为空数组，`.sanitized()` 按 `widgetID` 去重）；
     - 「设置 → 织岛」第 4 分区新增「岛上插件与微件」编辑器，可实时启停微件、切换「枢台微件 / 顶翼舱室」形态与 `1×1 / 2×1 / 1×2 / 2×2` 尺寸，联动顶边真岛预览即刻见效；
     - 既有内置 `FlowPlugin` 率先实现 `IslandWidgetContributing`（`builtin.flow.quickRuns`「快捷织流」，默认关闭、零权限、零联网），开箱验证双形态运行链路。
  5. **Step 2 落地增量（2026-12-03）与 Step 3 演进边界**：
     - **Step 2（已落地）**：交付两款 100% 本地离线内置插件并配套专属液态青玉动态图标 `.quickNote` / `.calendar`（目录扩至 `211` 枚）：① **`QuickNotePlugin`**（`builtin.quicknote.scratchpad`，零 TCC 权限、零联网，依托 `PluginDataStore` `O_NOFOLLOW`/`0o600` 持久化，支持织岛原位回车快记、清单勾选、一键复制/存入织台并触发归岛飞线、清理已完成与雾隐自动脱敏）；② **`CalendarPlugin`**（`builtin.calendar.agenda`，零联网、零轮询，新增 `OSPermissionKind.calendars` + `PluginCapability.calendarRead` 与 `Info.plist` 日历说明，接入设置 → 权限与隐私零硬编码审计；被动检测 `EKEventStore.authorizationStatus(for: .event)` 绝不启动弹窗，仅在用户主动点击授权后读取本地日程，定时会议优先于全天横幅展示倒计时与一键复制会议链接，完整雾隐脱敏，并通过 `CalendarEventProviding` 协议隔离供离线测试与 `--smoke` 零 TCC 验证）；同步将枢台 Bento 行布局升级为原生 SwiftUI 等比列宽 `IslandBentoRowLayout`（精确 `2:1` / `1:1` 分配）。
     - **Step 3（已落地 · 2026-12-03）**：
       1. **静默双翼与卫星玉珠微件实况通道**：`IslandWidgetContributing` 扩展可选 `islandLiveWingSnapshot(widgetID:)`，经 `PluginRegistry.activeIslandLiveWingSnapshots()` 按优先级仲裁汇入 `IslandStageHost.activeWidgetLiveWing` 与 `IslandSatelliteBadgeModel.widget`（`CalendarPlugin` 30 分钟内会议优先级 `25` 琥珀倒计时、`MediaControlPlugin` 播放中优先级 `18` 青玉音符），点击卫星玉珠直达对应插件舱或枢台，无刘海屏 `detachedDormantLiveBar` 同步适配；纯事件驱动刷新、零后台轮询、雾隐护盾下自动隐藏；
       2. **外部 `.weaveplugin` 双形态上岛生态**：`ExternalPluginContributionsManifest` 新增向后兼容 `islandWidgets: [IslandWidgetDescriptor]`，`JSCSandboxedPlugin`（独立沙盒进程 `WeaveJSCWorker`）与 `ExtensionKitHostPlugin`（XPC 强类型信封 `renderIslandWidget` / `handleIslandWidgetAction` / `islandLiveWingSnapshot`）双双遵循 `IslandWidgetContributing`；强制执行 `sanitizedForExternalPlugin`（封堵 `builtin.` 保留 ID 伪造、重盖真实 `pluginID`、钳制独立舱尺寸与 `priority ≤ 19`），并优先经 `PluginLocalizer` 解析插件自身多语言；
       3. **纯公开 API 音乐播控内置插件（`MediaControlPlugin`）**：新增专属图标 `.skipPrevious`（目录扩至 `212` 枚），严禁私有 `MediaRemote.framework`、零联网；以公开 `DistributedNotificationCenter` 被动接收 Apple Music / Spotify 曲目变化（零权限、零轮询），以公开 `AEDeterminePermissionToAutomateTarget(..., askUserIfNeeded: false)` 被动检查权限，仅在用户主动点按播控按钮时执行硬编码字面量 `NSAppleScript` 且永不自动拉起未运行播放器；新增 `OSPermissionKind.automation`、`PluginCapability.mediaAutomation` 与 `Info.plist` `NSAppleEventsUsageDescription` 全量接入「设置 → 权限与隐私」；
       4. **天气微件（暂缓）**：按维护者决策与 `ADR-006` 暂缓接入，继续保持主工程 100% 本地离线零联网；未来如需接入须先签发独立外部联网隐私 ADR。
- **影响与约束**：
  - 严守 `BKD-01`（`IslandWidgetContracts.swift` / `QuickNotePlugin.swift` 仅 `import Foundation`，`CalendarPlugin.swift` 仅 `Foundation + EventKit`）、`BKD-03`（所有插件微件动作经 `PluginRegistry` + 宿主回调路由、零跨插件耦合）、`JUI-10`（声明式输入行使用 `JadeTextField` 并支持 `onSubmit` 回车提交）、`JUI-15`（`.quickNote` / `.calendar` / `.skipPrevious` 专属动态图标通过 212 枚全量像素审计 0 警告）、`ADR-006`（零联网、零私有 `MediaRemote` 与零静默 TCC 弹窗）、`ADR-009`（货架仅操作织台受管索引，绝不删除用户外部原文件）与 `MOT-01..05`（零新增常驻轮询定时器，微件快照与静默双翼纯事件驱动刷新）。
- **验证依据**：`verify_jade_icons.sh`（212 枚全量像素与动效审计 0 失败 0 Swift 警告）、`scripts/check-engineering-standards.py`（32 条全绿，199 文件 0 违规）、受影响 5 大单测套件 `109 / 109` 通过（含 `IslandStageTests` `57 / 57`、`JadeDesignSystemAndIconsTests` `35 / 35`、`PluginContractsAndSettingsTests` `9 / 9`、`BuiltInPluginUpgradesTests` `5 / 5`、`UIPolishAndAnimationTests` `3 / 3`）、Debug `--smoke` `69 / 69`（含 `4×2` 满格四枚 `2×1` 插件、音乐独立舱及静默双翼 + 液态玻璃卫星玉珠实图目视零截断验收）及 Universal Release 打包验签。


---

### ADR-026 — 逐插件手动授权联网、域名白名单代理与独立 Keychain 密钥库
- **日期**：2026-12-04（维护者拍板批准）
- **状态**：已批准（Accepted · 演进 ADR-006 / ADR-016 / ADR-022）
- **背景**：随着织枢完成微内核插件底座、独立子进程 `WeaveJSCWorker` 与织岛 3.0 插件生态，天气预报、外部 API 集成、自建本地模型端点与文档/代码协作类插件需要受控的出站 HTTP(S) 能力与安全的凭据保存机制。同时，织枢本地持有用户的剪贴板历史、屏幕截图、织台素材与日程，绝不允许插件获得静默联网、任意域名直连或将 API Key 明文落盘。
- **决策**：
  1. **宿主与默认安装保持 100% 离线（演进 ADR-006）**：
     - 织枢内核、应用壳层与现有默认启用的内置核心插件继续保持 100% 本地离线零静默联网；
     - 新增可选能力 `PluginCapability.networkOutbound`（可声明于 `builtInCore` / `extensionKit` / `jscScript`），但**安装或激活时一律默认未授权（`isEnabled == false`）**；插件仅在用户在「设置 → 插件 → 该插件设置 → 网络访问」中**手动开启总开关并逐域名放行**后方可联网。
  2. **清单声明式域名白名单与升级差异重审**：
     - `PluginManifest` 新增向后兼容字段 `networkPolicy: PluginNetworkPolicy?`（声明精确主机名列表 `domains: [PluginNetworkDomainDeclaration]` 含用途说明 `reasonKey`，以及可选 `allowLocalhost: Bool`、`allowUserCustomEndpoints: Bool`，默认均为 `false`）；
     - `PluginPackageValidator` 硬性拒绝无限制 `*` 域名通配符、协议头、路径段与非法主机名；
     - `PluginCapabilityDiff` 纳入 `addedNetworkDomains` / `removedNetworkDomains`；插件升级新增任意域名时强制触发用户二次确认，且新增域名默认保持未放行状态。
  3. **单一宿主代理 `PluginNetworkBroker`（OS 层禁直连）**：
     - 所有插件出站请求必须经宿主 `WeaveKernel/Network/PluginNetworkBroker.swift`（`PluginNetworkGateway`）统一代发；`WeaveJSCWorker` 子进程本身不直接调用 `URLSession` 或底层套接字，仅通过 IPC 向宿主发起 `weave.fetch`；
     - 静态门禁 `BKD-04` 仅白名单放行 `WeavePivot/WeaveKernel/Network/PluginNetworkBroker.swift` 一处受审文件，其余全部内核与插件源码保持零 `URLSession` 拦截。
  4. **强制安全与隐私护栏**：
     - **强制 HTTPS（TLS 1.2+）**：拒绝明文 `http://`，除非用户在插件设置中显式开启「允许本地环回」且目标为 `localhost` / `127.0.0.1` / `::1`；
     - **防 SSRF 与内网探测**：连接前校验目标字面量 IP 与 DNS 解析 IP，默认拦截回环（`127/8`, `::1`）、私网（`10/8`, `172.16/12`, `192.168/16`, `fc00::/7`）、链路本地与云元数据段（`169.254/16`, `fe80::/10`, `0/8`, `100.64/10`）及 IPv4-mapped IPv6（`::ffff:0:0/96`）；
     - **防 302 重定向逃逸**：在 `URLSessionTaskDelegate.willPerformHTTPRedirection` 中对每一跳目标重新校验协议、域名白名单与反 SSRF 规则，越界跳转立即中止；
     - **无状态隔离会话与硬配额**：统一使用 `URLSessionConfiguration.ephemeral`（禁用共享 Cookie 与磁盘缓存）；默认硬上限：单请求超时 `15s`、请求体 `≤ 1 MB`、响应体 `≤ 5 MB`、单插件滑窗限流 `30 req/min`；插件禁用、熔断、撤权或进入安全模式时立即 `cancelAllRequests(for:)`；
     - **雾隐护盾联动与脱敏审计**：默认开启「雾隐护盾激活时暂停联网」与「仅允许主动操作触发」；内存中按插件保留近 `20` 条脱敏审计记录（时间 / 方法 / 主机名 / 状态码 / 字节数 / 耗时，强制剥离 Query String、Fragment 与敏感 Header）。
  5. **独立 Keychain 密钥库与宿主侧模板注入（`PluginSecretBroker`）**：
     - 新增声明式设置控件 `.secret(placeholderKey:)` 与 `PluginSecretStore`（生产态写入 macOS Keychain `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`，测试与 `--smoke` 使用 `.ephemeral` 内存态零污染本机钥匙串，卸载插件时彻底清理）；
     - 支持在已授权白名单域名的请求头中使用 `{{secret:<key>}}` 模板由宿主代理注入，**外部脚本无需接触明文密钥**，防止密钥被拼接到未授权通道外泄；
     - **高危组合防线**：`jscScript` 与未公证外部扩展持续禁止同时获取静默剪贴板监听（`pasteboardObserve`）、屏幕录制（`screenCapture`）与辅助功能（`accessibilityEventPost`），从根源阻断后台静默窃取通道。
- **实施分期**：
  - **阶段 1（已落地 · 2026-12-04）**：`WeavePluginKit` 网络与密钥契约、`PluginSecretStore`（Keychain）、`PluginNetworkGateway`（反 SSRF + 重定向校验 + 模板注入 + 审计）、`WeaveJSCWorker` 宿主代发 `weave.fetch`、`PluginSettingsHostView` 逐插件网络授权卡片与 `.secret` 控件、全量离线单测与文档更新；
  - **阶段 2（已落地 · 2026-12-04）**：`ExtensionKitHostPlugin` 对称反向宿主机网络/密钥代理（`ExtensionKitHostCallbackRequest`）、隐私中心「插件联网授权总览 + 一键全部撤权」、`examples/weave-weather.weaveplugin` 官方示范联网插件（Open-Meteo + 可选本机/自定义端点 + `.secret` Keychain 注入 + 织岛微件/主窗/织流步骤）、`scripts/weave-plugin.py` 零依赖脚手架/校验/打包 CLI，以及 `WeaveJSCWorker` 独立 OS 级 App Sandbox 权限清单（无 `network.client`）；
  - **阶段 3（已落地 · 2026-12-04）**：完成 `ExtensionKit` 双向真实 `NSXPCConnection` 协议（`WeaveExtensionRemoteXPCProtocol` + `WeaveExtensionHostCallbackXPCProtocol`，纯 `Data` JSON 信封杜绝任意 ObjC 对象反序列化，接入 `AppExtensionProcess.makeXPCConnection()` 并经 `NSXPCListener.anonymous()` 实测双向网络/密钥代理与崩溃隔离）、基于 Apple `CryptoKit` 的 **Ed25519 离线签名插件目录（`PluginCatalogVerifier` / `PluginCatalogStore`）** 与 **递归防软链 `SHA-256` 完整性核验（`PluginBundleDigest`）**、`ExternalPluginManager` 篡改包硬拦截、设置 → 插件 → 发现页离线目录导入/公钥管理，以及 `scripts/weave-plugin.py` 扩展（`hash`、`keygen`、`catalog-sign`、`catalog-verify`、`--tier extensionKit` `.appex` 脚手架）。

---

### ADR-027 — 全栈架构硬化、五模块编译期 DAG、并发与安全纵深防御及青玉单一真源 Release 瘦身定稿
- **日期**：2026-12-05（维护者批准 Phase 0–6 首席架构师重构收官）
- **状态**：已批准（Accepted · 演进 ADR-003 / ADR-007 / ADR-016 / ADR-020 / ADR-022 / ADR-026）
- **背景**：随着功能规模扩展至 8 大内置插件、织岛 3.0、双引擎外部插件运行时与全量青玉组件库，全仓只读架构审计识别出五类系统性工程债：① 单一 Xcode 应用 Target 缺乏编译期单向模块边界约束，且 `WeavePivotTests` 曾漏编 24 份壳层与宿主源码；② `ExtensionKit` 回调鉴权、`PluginNetworkGateway` DNS 重绑定防御、`WeaveJSCWorker` IPC 行缓冲与插件 CLI 私钥权限尚需纵深加固；③ `withThrowingTaskGroup` 激活超时会被不协作任务阻塞、`AsyncStream` 异步注册存在早发事件与泄漏窗口、SQLite 离池 `VACUUM` 存在 Swift `actor` 重入事务冲突，且存在 9 份 `1,800–5,753 LOC` 超长文件；④ `Jade*` 与历史遗留 `Weave*` 双轨令牌并存，18 份开发图鉴与样板视图随 Release 正式包一并编译膨胀；⑤ 增强对比度四象限 WCAG 校验、独立按钮键盘焦点环与外部插件独立多语言解析存在缺口。
- **决策**：
  1. **本地 SwiftPM 五模块编译期单向 DAG（`Package.swift`）**：在不引入任何第三方依赖的前提下，将核心层固化为编译期严格单向无环图 `WeavePluginKit (L0) → WeaveKernelCore (L1) → WeaveServices (L2a) → WeaveFlowEngine (L3)` 与 `WeaveDesignSystem (L2b) → WeavePluginKit`，配合 `BKD-03 = 0` 跨插件零耦合机检与 `WeavePivotTests` 全量非 `@main` 源码纳入编译（`224` 生产文件 + `32` 测试套件）。
  2. **插件运行时与网络/存储纵深安全硬化**：`ExtensionKit` 双向 XPC 回调绑定一次性会话令牌与真实 `pluginID`；`PluginNetworkGateway` 引入连接前 DNS 解析 IP 钉扎拨号器（`PinnedEndpointDialer` / `LiveNWConnectionPinnedDialer`）消除 TOCTOU DNS 重绑定窗口，并以 FIFO 队列串行化网络撤权同步；`WeaveJSCWorker` 强制单帧 IPC 上限并消除 `CODE_SIGN_INJECT_BASE_ENTITLEMENTS` 污染；`scripts/weave-plugin.py` 拦截路径穿越并以 `0o600` 原子预建私钥。
  3. **结构化并发、离池压缩互斥与超长模块拆解**：`KernelEventBus` 与 `TaskEngine` 改为 `AsyncStream` 构造期同步注册/移除观察者；`PluginRegistry` 以锁保护 `SingleShotGate` 隔离不协作超时插件与慢速活翼微件；`SQLiteAssetRepository`（`v5` schema）将 `VACUUM` + `SQLITE_CHECKPOINT_TRUNCATE` 迁至独立 `.utility` 串行队列，并通过 `openHandle()` / `close()` 异步门控 `isCompacting` 根除 `actor` 重入事务冲突；`IslandStageHost` 消除异步 `liveWingRefreshTask` 与直接 `refreshIslandLiveWingsNow()` 的代次抢占竞态；将 9 份超长源码拆解为 50 份职责单一的高内聚文件（单文件 `≤ 827 LOC`）。
  4. **青玉设计系统唯一真源、无障碍四象限与 Release 瘦身**：`JadePalette` 成为 Release 唯一色彩令牌源，内置浅/深 × 标准/增强对比度四象限确定性 sRGB 解析（增强对比度下 `ink ≥ 16:1`、`secondaryInk`/`deep`/`muted ≥ 7:1`、`divider ≥ 3:1`）；引入零锁争用的 `@Environment(\.jadeTypography)`，修复独立控件原生焦点可见性与增强对比度 `2.5 pt` 系统焦点环；将全部 18 份开发图鉴/样板视图及遗留 `Weave*` 令牌与 SF Symbol 兼容桥接纳入 `#if DEBUG || WEAVE_DEV_UI` 条件裁剪，Universal Release 主二进制实测净减 **`11.22 MiB`（`-10.38%`）**。
  5. **持续架构防腐治理**：落地 `.github/workflows/ci.yml`、`scripts/check-engineering-standards.py`（32 条全栈静态门禁）与 `docs/architecture/` 架构治理档案库，所有可机检规则一律编译期或 CI 强制拦截。
- **验证依据**：32 条静态工程门禁 `0` 违规、`swift build` Debug/Release 5 模块 DAG 零警告、`xcodebuild test` 全量单测（含 TSan 并发验证、`v1 → v5` SQLite 迁移兼容与 `1,200+` 条 FTS5 压测）、Debug `--smoke` `74 / 74` 全绿与 `scripts/package-release.sh` Universal Hardened Release 打包验签（详见 `docs/architecture/12-acceptance-criteria.md` 与 `HANDOFF.MD`）。

---

### ADR-028 — 通用应用级五维设置体系与用户显式可选开机自启（`SMAppService.mainApp`）
- **日期**：2026-12-05（维护者拍板批准）
- **状态**：已批准（Accepted · 演进 ADR-006 / ADR-009 / ADR-016 / ADR-022）
- **背景**：在将「织台」专属设置收口回 `DeskPlugin` 独立设置页后，「设置 → 通用（General）」需确立清晰的第一性原理边界：仅承载跨模块的宿主应用级运行形态、多屏与空间窗口调度、全局感官反馈以及纯离线本地存储配额与偏好配置迁移，同时需要支持效率工具用户高频诉求的可选「开机自动启动」。
- **决策**：
  1. **通用页五维职责边界（演进 ADR-022）**：
     - **语言与区域**：界面语言（跟随系统 / 简体中文 / English）；
     - **启动与驻留形态**：主窗口默认启动页（记住上次停留页 / 织台 / 剪贴板 / 织流）、应用驻留形态（仅织岛与菜单栏 `.accessory` / 标准 Dock 与菜单栏 `.regular`）、启动时打开主窗口开关、开机自动启动开关；
     - **窗口与多屏调度**：唤起主窗口所在屏幕（跟随鼠标所在屏幕 / 跟随活跃应用屏幕 / 固定主显示器）、桌面空间（Spaces）策略（跟随当前活跃空间 / 固定在打开时的桌面）、拖出素材时主窗口自动避让开关、失去焦点自动收起主窗口开关；
     - **全局感官反馈**：触控板触觉反馈档位（关闭 / 温润轻触 / 清脆确认，尊重系统「减少动态效果」）、操作提示轻音效开关；
     - **本地存储配额与偏好备份**：受管缓存软上限（`256 MB / 512 MB / 1 GB / 2 GB`）、实时受管空间占用条与孤立缓存清理、不含任何隐私素材与密钥的纯偏好 JSON 导出/导入及恢复出厂默认设置。
  2. **严格受控的可选开机自启（`SMAppService.mainApp`）**：
     - 默认严格关闭（`false`），严禁安装任何独立后台守护进程（`LaunchDaemon` / `LaunchAgent` plist 或辅助常驻进程）；
     - 仅在用户在「设置 → 通用」中显式拨动开关时，通过 macOS 13+ 公开 API `ServiceManagement.SMAppService.mainApp.register()` / `unregister()` 注册或注销主应用登录项，并在需要系统设置批准（`.requiresApproval`）时提供一键跳转系统登录项设置入口；
     - 通过 `LaunchAtLoginControlling` 协议隔离：自动化 `--smoke` 与单元测试注入纯内存替身，绝不触碰宿主机登录项；静态门禁 `BKD-06` 仅白名单放行 `WeavePivot/App/ShellWindowController.swift` 一处受审实现，其余全仓继续拦截未授权 `SMAppService` 调用。
  3. **零隐私泄露的纯偏好包迁移**：
     - 偏好导出包（`.json`）仅序列化语言、主题外观、织岛布局、通用运行偏好、快捷键映射与工作区画像，强制剥离剪贴板历史、贴板内容、织台素材、本地文件路径与插件 Keychain 密钥。

---

### ADR-029 — 织岛 4.0（灵枢悟空 · Wukong Diegetic Island）：常驻极简悟空角色、如意金箍棒多态变形（含幻化九齿钉耙敛宝）与四层并发状态机
- **日期**：2026-12-09（融合三轮前期探索精华与「幻化九齿钉耙敛宝」机制定稿）
- **状态**：已批准并演进至 ADR-030（Accepted · 演进 ADR-003 / ADR-004 / ADR-012 / ADR-015 / ADR-017 / ADR-019 / ADR-021 / ADR-024 / ADR-025；视觉色系与 Bento 舞台由 ADR-030 升级为玄曜黑金 V4.2）
- **背景**：织岛 2.0/3.0 已建成 $G^2$ 超椭圆贴顶形态、悬链金纬（`WeaveWeftView`）、游龙玉丝边光（`IslandJadeBorderBeamNSView`）、归岛飞线（`SIG-02`）与模块化 `4×2` Bento，但各视觉元素仍分属孤立隐喻（静默金边、抛物挂绳、搜索框、拖放分隔线与卫星圆珠彼此缺乏统一物理来源），且缺少具备持续陪伴感与状态直觉传达能力的环境角色（参考 Grok Bot 刘海化探索与 OpenAI `dots` 极简几何生命体）。
- **决策**：
  1. **叙事内生多态界面（Diegetic Polymorphic UI）而非贴纸式桌面宠物**：
     - 确立 **「一棒万象、金睛识物、幻耙敛宝、腾云巡天」** 统一世界观：织岛与金纬中的所有核心结构线均由**同一根如意金箍棒（`RuyiSpine`）**经同源容器拓扑过渡（Container Transform）与紧支集多项式有向距离场平滑并集（Clamped Polynomial `smin`）连续变形而成，严禁把悟空做成与面板脱节的孤立贴纸。
     - **色相秩序（演进 ADR-003）**：坚持 **「墨玉为体、青玉为气、鎏金点睛、朱砂示警」**——悟空灵体与流云沿用深曜青玉（`#0B1714` 基底 + 9 大 `JadeMaterial` 微光联动），紧箍金弧、如意棒双端金箍与火眼金睛使用克制的鎏金珀色（复用 `DormantGoldRimPalette` `#B57E22 → #D8A236 → #FFE699`），权限受阻/报错时紧箍泛起克制的朱砂红微光（`JadeMaterial.cinnabarRed`），彻底杜绝高饱和页游配色破坏液态青玉器物感。
  2. **极简几何悟空绑定（Grok Bot × `dots` 破框灵体 + 球面视线投影）**：
     - 采用极简平面 SDF 几何灵体（`24–30 pt`，Q 弹圆润灵猴耳廓剪影 + 灵动微卷猴尾 + 顶峰微翘）搭配顶部 `1.5 pt` **紧箍内卷如意金弧**；有刘海屏（`notchFused`）打破被动小圆珠束缚，在左/右翼边缘**破框探身**（严格避开中央 `cameraExclusionRect` 硬件盲区并经 `smin` 从 `#000000` 纯黑领口液态探出），无刘海屏（`detachedCapsule`）居中骑乘于筋斗云胶囊顶缘。
     - 双眼采用倾斜 `18°` 的圆角胶囊丸眼，基于**虚拟 3D 球面 Rodrigues 旋转 + 正交透视压缩（Spherical Gaze Projection）**实现带弹簧延迟的光标追随（复用 `IslandMotionTransientState.cursorSpecularX` 同源指针采样，零额外 Timer）、键盘检索 `↑/↓` 逐行扫视、边缘透视变窄与轮廓裁剪：
       - **常态灵眸**：温润玉白（`#EDF6F0`），自然眨眼洗牌与完成任务时的**得意弯月笑眼（`Celebrate`）**；
       - **火眼金睛（`SIG-03` 检索 / 本地 OCR / 脱敏扫描）**：切换为鎏金缩瞳态并向搜索框或目标文件投射扇形识物微光；
       - **朱砂紧箍与蚊香眩晕（`Blocked` / `Dizzy`）**：报错时紧箍柔和泛起朱砂红微光；高频摇晃光标或连戳第 3 下后呈现双螺旋蚊香眩晕眼；
       - **雾隐敛目（`mistEnabled`）**：主动闭合为静谧下弯新月眼并收敛金箍微光，直观传达隐私护盾生效。
  3. **如意金箍棒（`RuyiSpine`）全状态拓扑映射（含「幻化九齿钉耙」远程敛宝）**：
     - `dormant`（底缘微光绣花针）：金箍棒缩为卧于 `NotchIslandShape` 底缘的 `1.8 pt` 红金双箍微光绣花针（物理化统一原 `showDormantGoldRim`）；
     - `awake` 悬停金纬（千钧悬链）：悟空挥棒带起拂风（驱动 `gustToken`），底缘金针向屏幕两侧极速伸展并柔化垂落为横跨顶边的抛物悬链金纬（`GoldenWeftCordView`），两端保留红金双箍端帽，中央锚定同心织结（`WeaveKnotView`），玉扣素材卡随行波阻尼摆动；
     - **`SIG-02` 收入织台（大圣借宝 · 幻化九齿钉耙远程钩拉敛宝）**：当外部文件、区域截图、剪贴板或网页卡片触发「收入织台」时，金箍棒自织岛底缘破界射向目标素材屏幕坐标 $(x_s, y_s)$，远端金箍在飞抵途中液态分叉幻化为**猪八戒神兵「上宝沁金九齿钉耙」**（横梁金箍 + 九道弧形鎏金耙齿），精准扣拢目标卡片（伴随 `35 ms` 抓持下压蓄力），随即携战利品弹性回抽拖入织岛，入岛瞬间钉耙无缝收拢还原为金箍棒并激起 `weaveJadeRipple` 金玉双色折射水波与悟空得意弯眼笑（`Celebrate`）。语义分工由此彻底清晰：**九齿钉耙主「敛物入仓（耙入织台）」**，**筋斗云主「承托巡天（右翼多任务云朵副岛 & 无刘海踏云底座）」**；
     - `compact`（横棒撑关）：金箍棒跃至 `safeAreaTop` 下方，中段中空膨胀为持久搜索框（`IslandCompactSearchBarView`）的鎏金青玉箍环；
     - `SIG-05` 磁吸拖放（定海分水梁 + 九齿钉耙接引）：文件逼近顶边 `60 pt` 时，金箍棒竖立为「左 60% 收入织台 · 右 40% 挂上金纬」分水金梁；悬停左侧「收入织台」落区时棒端预幻化出微缩九齿金耙纹样并迎倾，松手即一耙钩入织台；
     - `expanded`（定海进度轨 / 青金声波弦 / 顶翼毫毛分身）：金箍棒横贯面板底缘化作红金端帽全局进度与分区主轴；当 `MediaControlPlugin` 播放音频时，棒身中段弹性柔化为**实时青金声波律动弦（`Audio Wave String`）**；后台多任务、粘贴队列与活跃微件在顶翼悟空身侧衍生 1–3 枚带独立色韵（青玉/琥珀/雾紫）的 **Q 弹毫毛小悟空分身气泡**（「主尊聚焦、分身在侧」，点击直达对应舱室）；
     - `activeTasks > 0`（游龙盘棒）：静默态下化作双端带金箍的流光彗星沿织岛外缘疾驰；
     - `error`（立棒示警 + 朱砂紧箍）：金箍棒竖直立于侧翼，下端弹出一枚金珠构成具象 `"!"` 惊叹号，悟空紧箍泛起 `cinnabarRed` 朱砂红微光指向恢复动作。
  4. **筋斗云内生融合（`GlassEffectContainer` 云朵副岛 + 无刘海踏云底座）**：
     - 右翼 `IslandLiquidSatelliteOverlay` 升级为三瓣流云液态玻璃副岛，承载后台任务计数、粘贴队列与静默双翼微件实况徽标；
     - 无刘海显示器下（`detachedCapsule`），织岛静默态化身悬浮三瓣筋斗云底座，悟空端坐云头执棒守望。
  5. **四层并发状态机与工程引擎选型（零依赖原生优先 + 配方数据解耦）**：
     - 状态架构拆分为四条正交并发层：**L1 宿主舞台层（既有 `IslandStateMachine`） × L2 如意神兵拓扑层（`RuyiSpineState`，含 `nineToothRake` 钉耙敛宝瞬态） × L3 火眼金睛视线层（`WukongGazeState`） × L4 灵性情绪层（`Calm / Celebrate / Poke1 / Poke2 / Annoyed / Dizzy / Blocked`）**；支持连续轻戳悟空 3 次与高频摇晃光标触发彩蛋，全程处于 `.nonactivatingPanel`（`holdsKey == false`，绝不抢夺前台 IDE/终端输入焦点）且绝不打断后台任务。
     - **运行时选型裁决**：生产客户端优先采用 **100% 原生 `Swift 6 WukongProceduralRig` + `Metal Stitchable SDF Shader` + `CoreAnimation`**（复用 `IslandMotionTransientState` 隔离 120 Hz 高频更新，零主视图树 diff），而非强绑 `rive-ios` 二进制运行时——独立 `.riv` 画布无法跨窗口将同一根金箍棒从 `32 pt` 刘海破界射向全屏任意文件坐标化为九齿钉耙钩回、或拉伸为 `1440 pt` 悬链金纬并与原生 macOS 26 `.glassEffect(.regular)` 实时融合；原生方案同时保持 **0 第三方依赖、0 C++ 编译增量、`GPL-3.0-only` 全源码可审计与 9 大 `JadeMaterial` 零延迟着色**。
- **影响与约束**：
  - **空转零开销硬红线（`MOT-01..05` / `TC-PERF-01`）**：`dormant` 无指针悬停且无活跃任务时，弹簧积分器与显示链路必须 **100% 休眠（`0 fps`、`0.00%` 空转 CPU）**，严禁常驻后台眨眼定时器；仅在 `PointerSampler` 感知指针进入顶边邻域或状态迁移期间按需唤醒 120 Hz 物理步进，速度收敛 `< ε` 立即停机。
  - **无障碍、专注织席与录屏隐身**：`Reduce Motion` 开启时关闭棒/耙伸展钩拉轨迹、声波弦振动、眼球弹簧追随与眩晕摇晃，退化为 `80–120 ms` 姿态直切；提供 `IslandPreferences.companionMode`（`灵枢大圣默认 / 金箍禅定静默 / 素墨经典`）与活泼度三档（`静谧 · 灵动 · 戏耍`），在「专注演示」场景织席下自动切换静谧模式并配合 `NSWindow.sharingType = .none` 录屏隐身。
- **验证依据**：高保真可交互原型（`design/prototypes/island-wukong/index.html`）全状态实机走查；进入代码阶段后须通过 `WukongBehaviorReducer` 纯函数单测、42 条工程门禁、`--smoke` 空转 CPU `< 0.1%` 与 `xctrace` 120 Hz 零掉帧验收。

---

### ADR-030 — 织岛 V4.2「玄曜黑金 · 插件灵枢 & 十态微骨骼悟空」：织岛/织台视觉正式切割、Droppy 级去描边 Bento 智能叠放与按需聚光检索
- **日期**：2026-12-09（维护者签核 `design/prototypes/island-blackgold-v4/` V4.2 原型并拍板落地 Swift 6）
- **状态**：已批准（Accepted · 修正演进 ADR-003 / ADR-015 / ADR-024 / ADR-025 / ADR-029）
- **背景**：在 ADR-029 初版落地的实机审视中发现三大体验结构病灶：① 将悟空与金箍棒嫁接在旧版青玉绿四层嵌套描边界面（顶栏胶囊 + 常驻搜索框 + 5 枚带框快捷按钮 + 带青玉描边与重复标题头的插件卡片）上，导致 `240 pt` 高度内视觉杂乱、缺乏精密硬件美感；② 物理摄像头刘海恒为 `#000000` 纯黑光学空洞，在黑洞旁叠加冷青玉绿不如「玄曜黑 × 香槟拉丝鎏金」与黑悟空精神内核自洽；③ 内置快捷操作与插件微件被人为割裂为上下两区，无法像 iPhone 主屏 / Control Center 那样自由拖拽混排、无级缩放与智能叠放（Smart Stack）。
- **决策**：
  1. **织岛与织台的色系正式切割（90% 玄曜黑 + 7% 暖岩白灰 + 3% 点睛香槟鎏金 · 0% 青玉绿）**：
     - 织台（`Weave Desk` 主窗口）继续保留温润青玉（`JadePalette` 9 大玉种）；
     - 生长于物理刘海之上的织岛（`Weave Island`）、金纬（`Weave Weft`）与跨屏九齿钉耙飞线（`ReturnFlightOverlay`）全面锁定独立黑金光学令牌 `IslandAccentOptics.obsidianGold`（`L0 #000000` 刘海黑洞 → `L1 #09090B` 哑光曜石母壳配底缘 `0.5–1 pt` `#DFB86C / #F6DFAA` 香槟鎏金镜面唇线 → `L2 #131317` 纯明度差曜石底块 → `L3` 暖调扁平微洗圆盘/胶囊 `rgba(255,246,228,0.068)` 与唯一主动作鎏金微洗 `rgba(223,184,108,0.18)`，朱砂 `#E0563B` 仅用于录屏/警示/移除微标）。
  2. **黑金容器与自解释排版（吸收 DroppyKit 设计铁律）**：
     - 枢台所有微件使用统一黑金 `.inset` 表面与连续香槟金描边。各尺寸角隅纹样响应外观中的边框纹样开关，卡片以大号等宽数字、频谱律动和扁平微洗按钮表达用途。
     - **搜索框常驻**。紧凑态与展开态的内建舱、插件舱共用同一青玉搜索输入组件，保留 AppKit field editor 的 CJK `markedText` 路径。舱高依据内容与显示器可见空间调整，搜索取得焦点时无需改变舱高。
  3. **iPhone 级统一 `4 × 2` 可拖拽、可调尺寸、可智能叠放（Smart Stack）插件灵枢（`IslandBentoSlotConfig`）**：
     - 彻底废除固定的「5 枚快捷按钮行」，将内置系统能力（`剪贴灵匣`、`瞬截控制簇 2×2`、`暂存叠扇`、`灵猴化身 1×1`）与全部 `IslandWidgetContributing` 内置/外部插件微件（媒体律动、番茄速记、日程时刻、织流引擎、百宝箱等）统一收敛为 `IslandPreferences.bentoSlots: [IslandBentoSlotConfig]`；
     - 每个槽位支持 `1×1` / `2×1` / `2×2` 尺寸及最多 `3` 层 **Smart Stack 智能叠放**（垂直滚轮或点击侧缘金点触发 3D 纵深翻牌过渡）；
     - 长按任意组件 `0.38 s` 或点击顶领 `✦` 进入**岛内直接拖拽定制态**：拾起卡片呈 `1.05×` 悬浮并根据横向拖拽速度实时产生 `±8.5°` 惯性倾角（Velocity Tilt），拖至目标外围实时 `Spring(duration:bounce:)` 避让重排、拖至中心区自动合成为 Smart Stack，角标悬浮外置绝不遮挡正文，底部同步滑出**黑金插件组件库抽屉**支持一键挂载。
  4. **画内十态微骨骼黑金悟空与五拍弧线金鞭化耙 2.0**：
     - **2026-12-10 顶领分工修订**。显露的左翼固定呈现悟空，鼠标移出只结束悬停反馈。雾隐、任务、队列和插件实况统一在右翼呈现。完全收起时保留各伴侣模式的独立栖位行为。
     - 摒弃外挂贴纸装饰，提炼为**顶领左侧「金箍火眼」几何取景徽印**与**可选 `1×1`「灵猴化身」互动微舞台**双处实时同步的 **10 态参数化微骨骼表情（`WukongVisorExpression`：`calm` 灵台澄明、`joy` 喜笑颜开 `⌒ ⌒`、`fiery` 火眼洞悉 `\ /`、`wink` 狡黠挤眼 `> ●`、`curious` 好奇凝视、`savor` 吞宝满足 `◡ ◡`、`dizzy` 紧箍微眩 `@ @`、`doze` 瞌睡打盹 `– –`、`sentinel` 警觉护法、`backflip` 三连戳 360° 筋斗翻天）**；
     - 剪贴板复制触发「飞金入眼」与底唇香槟金冲击波纹；跨屏收宝升级为弧线贝塞尔金鞭半空绽放黑金九齿钉耙 2.0，入岛液态吞咽后联动切换 `savor` 满足微点头。
- **验证依据**：通过 42 条全栈工程门禁（严守 `MOT-01..07` 零空转定时器与自休眠 `CADisplayLink`、`JUI-01..15`、`BKD-01..12`、`L10N-01..03`、`SEC-01`）、`swift test` 核心物理/叠放单测与 `verify-app.py` 全量 XCTest + 原生 Smoke 验收。

---

### ADR-031 — 清音（`builtin.media`）可选在线封面与同步歌词补全（复用 ADR-026 受管网络网关）
- **日期**：2026-12-12（维护者选定「增加可选在线补全」）
- **状态**：已批准（Accepted · 演进 ADR-025 / ADR-026）
- **背景**：清音（`MediaControlPlugin`）已支持 Apple Music / Spotify / 网易云音乐 / QQ 音乐及 `ego lite` 等全系统音频源，并具备本地音频文件内嵌封面/歌词提取与本地同目录 `.lrc` 匹配；但流媒体播放器（网易云音乐、QQ 音乐、Spotify 在线流、浏览器媒体标签页及 Apple Music 流媒体）不会在本地暴露专辑封面字节或同步歌词文件，仅靠纯离线探测无法稳定呈现专辑封面与逐句同步歌词。
- **决策**：
  1. **严格默认纯离线，复用 ADR-026 唯一受审网络网关**：
     - `MediaControlPlugin` 将 `.networkOutbound` 纳入 `optionalCapabilities`（绝不作为 `requiredCapabilities`，保持纯离线完整可用），并声明无通配符的最小显式域名白名单 `PluginNetworkPolicy`（共 3 个免密钥公开 HTTPS 端点）：
       - `lrclib.net`：开源公共同步歌词检索（`GET /api/get` 与 `GET /api/search`，优先同步 `.lrc`，缺省回退纯文本歌词）；
       - `api.deezer.com`：公开曲目与专辑元数据检索（`GET /search`，覆盖全球与中文曲库）；
       - `cdn-images.dzcdn.net`：单一确定性专辑封面 CDN 下载（`250×250` JPEG，不引入多子域或通配符）。
     - 严禁在插件内直连 `URLSession`（严格遵守 `BKD-04`）；所有请求唯一经由 `PluginContext.services?.network`（`PluginNetworkGateway`）发出，自动继承反 SSRF IP 钉扎拨号、重定向主机复验、5 MB 响应上限、滑动限流、无 Cookie/无持久缓存临时会话、雾隐护盾自动暂停并取消在途请求、安全模式阻断、隐私中心一键撤权与仅记主机名的脱敏审计日志。
  2. **单一开关与细粒度域名可控**：
     - 不重复堆叠双层开关：用户在「设置 → 插件 → 清音 → 网络访问」打开主开关即一键授权上述 3 域并立即触发当前曲目补全；亦可单独关闭 `lrclib.net`（仅封面）或关闭封面域（仅歌词），关闭主开关立即取消在途请求并退回 100% 纯离线。
  3. **最小化查询脱敏与隐私红线**：
     - 外发查询仅包含清洗后的曲名与艺人名（LRCLIB 精确查询可附带专辑名与取整秒数）；强制过滤空标题、文件路径/URL、带音频扩展名字符串以及播放器/浏览器通用窗口名（如 `ego lite`、`Google Chrome`、`网易云音乐`、`QQ音乐`），绝不上传本地路径、剪贴板、窗口正文或个人标识。
  4. **受管有界本地缓存与零空转开销**：
     - 命中结果写入插件隔离受管目录 `PluginData/builtin.media/online-metadata-cache.json`（经 `PluginDataDirectoryBroker` 防软链 `O_NOFOLLOW` 读写），LRU 上限 `64` 首曲目，封面经缩略图归一化与 JPEG 压缩单条不超过 `32 KB`；未命中曲目仅在内存中保留 `15 min` 负向冷却，切歌或撤权时立即取消前序在途任务，零轮询定时器、零空闲 CPU 占用。
- **验证依据**：新增离线默认零发包、雾隐护盾拦截、路径/通用窗口名过滤、LRCLIB 同步歌词与 Deezer 封面补全及受管缓存命中单元测试，并通过 42 条工程门禁（含 `BKD-04` 零新增白名单）、`swift test` 与 `xcodebuild test`。

---

### ADR-032 — 清音（`builtin.media`）直发版隔离 MediaRemote 桥接器与多层级公开 API 回退
- **日期**：2026-12-12（维护者基于 `poc/mediaremote-poc/` macOS 27.2.1 实机 PoC 结果签核「修订 ADR 并正式接入清音」）
- **状态**：已批准（Accepted · 演进 ADR-008 / ADR-025 / ADR-031；仅限独立直发 DMG 构建边界）
- **背景**：
  1. 在 macOS 15.4～27.2.1 上，网易云音乐 3.x（CEF 120）、QQ 音乐、主流浏览器（`ego lite`、Chrome、Safari）及 IINA 等播放器仅通过公开 `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` 向系统 `mediaremoted` 上报正在播放的曲名、艺人、专辑、原生封面字节、精确时长/进度并接收播控指令，既不开放 AppleScript 词典，亦不向第三方开放可读本地播放数据库或完整 Chromium AX 树；同时 macOS 26/27 的 WindowServer 在无 `kTCCServicePostEvent`（辅助功能）权限时会丢弃 `CGEventPost` 合成的媒体键事件，导致清音在零权限下无法读取曲目信息且上一首/暂停/下一首无效。
  2. 系统自带控制中心「正在播放」依赖私有 `MediaRemote.framework`。macOS 15.4+ 对第三方二进制直接调用 `MediaRemote.framework` 实施 entitlement 屏蔽（`poc/mediaremote-poc` 实测 `mr-direct` 返回 `infoKeyCount: 0`）。
  3. 实机 PoC（macOS 27.2.1 `Build 26B131`，`arm64`）证实：经由系统内置 `/usr/bin/perl`（`com.apple.perl`，`flags=0x0`）加载应用内置已签名的轻量 Objective-C 动态库 `Contents/Frameworks/libWeaveMediaRemoteBridge.dylib`，可在 **零 TCC 权限（无需辅助功能、自动化或录屏）** 下实时读取完整 `NowPlaying` 曲目元数据、原生 JPEG 专辑封面、精确总时长与实时进度，并使播放/暂停/上/下一首及进度条拖拽跳转（`MRMediaRemoteSetElapsedTime`）全部原生生效。
- **决策**：
  1. **严格限定适用范围与边界隔离（零污染 Swift 主工程）**：
     - 本豁免 **仅适用于织枢独立直发 DMG 构建（ADR-008，非 Mac App Store）**，且 **唯一限定于 `MediaControlPlugin`（`builtin.media` 清音）**。
     - Swift 业务代码（`WeavePivot/**/*.swift`）继续 **100% 严守 `BKD-04` 红线**，严禁出现任何 `dlopen` / `dlsym` / `NSClassFromString` 或直接链接私有框架；全部 `MediaRemote.framework` 动态符号查找与回调隔离在独立单文件 Objective-C 适配器 `WeavePivot/Helpers/WeaveMediaRemoteBridge/WeaveMediaRemoteBridge.m` 中，随 Xcode 构建生成多架构 `Contents/Frameworks/libWeaveMediaRemoteBridge.dylib` 并与主应用一同执行 Hardened Runtime 签名（`resign_inside_out`）。
     - **零第三方依赖**：直接复用 macOS 系统内置 `/usr/bin/perl`（SSV 只读签名）与系统 `Foundation`，不引入任何外部库或守护进程。
  2. **按需生命周期、事件驱动与零孤儿进程红线（性能硬标准）**：
     - **空闲零开销**：无音频播放且空闲超过 `15 s` 宽限期后自动终止桥接子进程，保持 **`0.0%` 空闲 CPU、`0 MB` 空闲内存**；仅当 `CoreAudioProcessMonitor` 检测到活跃音频输出，或用户主动点击播控/刷新/拖拽进度条时按需拉起单一事件驱动长连进程。
     - **事件驱动 + stdin 指令通道**：桥接进程运行在 `CFRunLoopRun()` 中监听 `mediaremoted` 推送通知（零轮询），以 NDJSON 行协议回传快照，并对封面字节执行 64 位 FNV-1a 哈希去重（仅在封面变更时附带 Base64 字节，单张上限 4 MB）；同一进程监听 `stdin` 接收 `send` / `seek` / `get` / `quit` 指令，播控延迟 `< 5 ms`。
     - **零孤儿保障**：Objective-C 侧通过 `DISPATCH_SOURCE_TYPE_PROC`（`DISPATCH_PROC_EXIT`）监听父进程退出并监听 `stdin` EOF，主应用正常退出、崩溃或 `SIGKILL` 后子进程毫秒级自退；Swift 侧 `MediaRemoteBridgeClient` 在 `stop()` 与 `isolated deinit`（`BKD-12`）显式关闭管道并回收子进程。
     - **熔断器**：连续异常退出达到 3 次/60 s 时自动冷却 5 分钟，杜绝紧循环拉起。
  3. **多层级优雅降级与零废弃公开 API 回退（未来 macOS 兼容性保证）**：
     - 若未来 macOS 系统更新封堵 `/usr/bin/perl` 加载本地 `.dylib` 或限制 `MediaRemote` 权限，桥接器返回不可用并自动静默回退至全公开 API 路径：
       1. AppleScript + `DistributedNotificationCenter`（Apple Music、Spotify、VLC、VOX、Swinsian、Apple TV）；
       2. `CoreAudioProcessMonitor` + 被动 AX / 本地只读适配器 + 可选在线补全（ADR-031，仍可为 MediaRemote 曲目按需补齐同步歌词）；
       3. `UniversalMediaKeyPoster`（公开 `NSEvent(.systemDefined).cgEvent?.post(tap: .cghidEventTap)`，避免引入已在 macOS 11 废弃的 `IOHIDPostEvent` 导致 `SWIFT_TREAT_WARNINGS_AS_ERRORS` 编译告警）。
  4. **隐私红线不变**：
     - 桥接进程仅在本地内存/管道传递当前播放元数据，绝不落盘、绝不联网；雾隐护盾（`MistShield`）开启时仍由 `MediaControlPlugin` 在展示层与在线补全层全面脱敏拦截。
- **验证依据**：
  - `poc/mediaremote-poc/` 实机验证（macOS 27.2.1 `arm64`，网易云音乐 3.1.12 零权限完整元数据、12.7 KB 原生 JPEG 封面、精确时长与实时进度、`send` 返回 `accepted: 1`）；
  - 新增 `MediaRemoteBridgeClient` NDJSON 协议解析、封面哈希缓存、实时进度推算与熔断降级单元测试；
  - 通过全部工程门禁（`check-engineering-standards.py` 47 条 0 违规，含 `BKD-04`/`BKD-12`/`PRJ-01`）、`swift build && swift test`、`xcodebuild test` 及 `wp.py build-local` Hardened Runtime 深度验签与实机运行验证。

---

### ADR-033 — 敛星（`builtin.menubar`）双引擎菜单栏管理内置插件：公开 AX 织岛收纳舱与直发版隔离 `MenuBarClientCore` 隐藏桥接
- **日期**：2026-12-12（维护者基于 `poc/menubar-manager/` macOS 27.2.1 双路线实机 PoC 结果拍板「敛星按路线 2 落地」）
- **状态**：已批准（Accepted · 演进 ADR-001 / ADR-008 / ADR-016 / ADR-025 / ADR-032；私有隐藏后端仅限独立直发 DMG 构建边界；演进追踪台账见 [MENUBAR_ROADMAP_TRACKER.md](../product/MENUBAR_ROADMAP_TRACKER.md)）
- **背景**：
  1. 配备物理刘海的 MacBook 右侧菜单栏可用宽度紧张（`1512 × 982` 机型 `auxRight = 663.5 pt`），高频工具图标极易被刘海或系统溢出箭头遮挡而难以触达。
  2. `poc/menubar-manager/` 在 `macOS 27.2.1 (Build 26B131)` 上的双路线实机 PoC 证实：macOS 27 已将全部菜单栏项合并渲染为单一 `MenuBarAgent` WindowServer 窗口（`CGWindowList` 仅返回 1 个 `1512 × 33` 窗口）；传统公开 `NSStatusItem` 占位符存在动态硬上限（实测 `347 pt`，`450 pt` 即遭逐出，双占位串联第 2 枚被丢弃到 `y = -33.0`），无法在 macOS 27 上独立实现按 App 精准隐藏。
  3. 同时，PoC 验证公开 `AXUIElement`（`AXExtrasMenuBar` + `MenuBarAgent` 槽位树）无需录屏权限即可枚举并触发被遮挡/折叠的图标；而私有 `MenuBarClientCore.framework`（`MBAssessmentModeConfiguration` / `MBAssessmentModeAssertion`，参考 `stepn1k/CapyBar`）在 `26B131` 上 ABI 匹配且 XPC 激活返回 `SUCCESS`，但强制受限于 `/Applications` 安装路径锁且在持有期间阻塞系统时钟点击。
- **决策**：
  1. **双引擎架构与公开 API 优先主体验**：
     - 交付内置隔离插件 **`WeaveMenuBarPlugin`（中文名「敛星」，英文名「Lianxing」，`BuiltInPluginID.menuBar = "builtin.menubar"`）**，作为织枢第 9 枚独立 Layer 4 内置插件接入 `Package.swift` 单向 DAG（零跨插件耦合）。
     - **核心底座 100% 公开 API**：通过公开 `AXUIElement`（`AXExtrasMenuBar` + `MenuBarAgent` 槽位树，仅按需请求辅助功能权限、**零录屏权限**、零后台轮询）扫描全部菜单栏应用并在织岛 Bento 微件 / 独立顶翼收纳舱中集中展示、收藏隐藏分组与一键 `AXPress` 触发原菜单；在 macOS 26 上配套标准公开 `NSStatusItem` 占位折叠，在 macOS 27 未开启或不符合条件时提供校准占位回退。
  2. **直发版隔离私有隐藏后端（延续 ADR-032 零污染 Swift 原则）**：
     - 严禁在任何 `.swift` 生产源码中出现 `dlopen` / `dlsym` / `NSClassFromString`（保持 `BKD-05` 零 Swift 白名单）；全部 `MenuBarClientCore.framework` 动态符号探查、ObjC 方法签名（`method_getTypeEncoding`）运行时校验及 `MBAssessmentModeAssertion` 桥接严格隔离在独立单文件 Objective-C 模块 `WeavePivot/Helpers/WeaveMenuBarAssessmentBridge/` 中，由 `WeaveMenuBarPlugin` 唯一链接。
     - **默认关闭与前置守卫**：顶部栏真实隐藏默认关闭（`hideHiddenAppsInSystemBar = false`）；仅当用户在插件设置中显式开启、系统为 macOS 27+、私有框架 ABI 校验通过、且 `MenuBarInstallLocation` 验证当前运行副本位于 `/Applications/` 并与 LaunchServices 解析路径一致时才激活评估模式断言；否则自动无损回退至公开收纳舱模式并清晰提示原因，绝不隐藏织枢自身图标。
     - **强制 Fail-Open 与系统副作用缓解**：采用代次（generation）新旧无缝切换与 `3 s` 响应超时机制，任何拒绝、超时、停用插件或应用退出/崩溃（进程级 XPC 自动回收）立即释放全部断言恢复全部图标；仅在持有活跃断言期间按需挂载轻量点击监听（主类声明 `isolated deinit` 符合 `BKD-12`），检测点击右上角系统时钟区域时自动 `suspend()` 放行通知中心并在关闭后 `resume()`，停用或无隐藏项时保持 `0.0%` 空闲 CPU。
  3. **隐私、雾隐与专属青玉图标**：
     - 100% 本地离线零联网；`AXIsProcessTrusted()` 启动与渲染期仅做被动检测绝不弹系统框，仅在用户主动点击授权按钮时才请求权限；雾隐护盾（`MistShield`）开启时自动隐藏第三方应用名与菜单标签；遵循 `JUI-15` 通过 `jade-icons` 生成专属液态青玉动态图标 `.menuBarStars`。
- **验证依据**：
  - `poc/menubar-manager/` macOS 27.2.1 实机双路线 PoC 数据（`poc/menubar-manager/README.md`）；
  - 新增 `MenuBarPluginTests` 覆盖路径校验、单调白名单、双引擎 fail-open/超时/挂起恢复、插件生命周期、雾隐脱敏与持久化存储；
  - 通过 `python3 scripts/wp.py icons`、`python3 scripts/check-engineering-standards.py`、`swift build && swift test` 及 `xcodebuild test`。

---

### ADR-034 — 知微（`builtin.zhiwei`）系统实时活动与专注脉搏内置插件（Phase 1 纯公开 API 观察模式）
- **日期**：2026-12-13（维护者拍板定名「知微 / Zhiwei Live」，首期从 Phase 1 纯公开 API 五大核心能力起步，暂不拦截硬件键替换原生 HUD，待后续专题调研）
- **状态**：已批准（Accepted · 演进 ADR-001 / ADR-006 / ADR-012 / ADR-015 / ADR-016 / ADR-022 / ADR-025 / ADR-030）
- **背景**：
  1. 织枢现有 9 枚内置插件已覆盖织台、剪贴板、截图、织流、工具箱、玉笺（便签）、月令（日历）、清音（音乐）、敛星（菜单栏），但在 macOS 刘海灵动岛的核心高频场景——**系统实时脉搏与轻量专注工具（Live Activities）**方面仍存在空白。
  2. 调研同类 macOS 刘海应用（Alcove、Boring Notch、NotchNook Pro、DynamicLake Pro、Droppy、Atoll、MediaMate）与本机 macOS 27.2.1 SDK 后确认：电源充电/低电、麦克风/摄像头系统级占用与一键闭麦、音量变化观察与音频输出切换、浏览器下载实时进度（Safari `.download/Info.plist` 精确百分比 + Chrome/Arc/Edge/Firefox `.crdownload`/`.part` 体积速率）、计时器/秒表/番茄钟均可 **100% 通过公开 API 实现、零私有框架依赖、零高危权限、空闲 `0.0%` CPU**。
  3. 硬件音量/亮度键拦截替换系统原生 OSD 需全局 `CGEventTap` 吞键及私有 `DisplayServices`/`CoreBrightness` 桥接，风险与维护成本较高，而 macOS 26/27 原生 HUD 已移至右上角不与中间织岛重叠，首期应严格保持纯公开观察模式。
- **决策**：
  1. **新增第 10 枚物理隔离内置插件 `WeaveZhiweiPlugin`（中文名「知微」，英文名「Zhiwei Live」/ 短名「Zhiwei」，`BuiltInPluginID.zhiwei = "builtin.zhiwei"`）**：
     - 独立注册为 `Package.swift` 第 10 枚 Layer 4 插件模块（零跨插件依赖 `BKD-03`，仅由 `App/` 组合根注入宿主回调 `BKD-08`）。
     - 实现 `WeavePlugin`、`IslandWidgetContributing`（支持 `1×1`、`2×1`、`1×2`、`2×2` 全尺寸 Bento 微件、独立织岛舱室、`.preview`/`.live` 双态画廊与常驻双翼快照）、`SettingsContributing`（逐子感知器独立开关与低电阈值/番茄钟时长配置）与 `ShortcutContributing`（一键切换麦克风静音、一键启停番茄钟）。
  2. **Phase 1 五大纯公开 API 核心能力（100% 本地离线、零私有 API `BKD-05`）**：
     - **计时器 / 秒表 / 番茄钟**：纯本地单调时钟 `ContinuousClock` + 可取消 `Task.sleep(1s)`（运行期才 tick，空闲 `0.0%` CPU，严禁 `Timer` / `TimelineView`），支持快捷预设（5m / 15m / 25m）、启停、重置与切换模式。
     - **电源充电 / 低电量 / 低电量模式**：纯回调 `IOKit/ps`（`IOPSNotificationCreateRunLoopSource` + `IOPSCopyPowerSourcesInfo`）与 `NSProcessInfoPowerStateDidChange`。
     - **摄像头 & 麦克风系统级占用感知 + 一键全局闭麦**：公开 `CoreMediaIO`（`kCMIODevicePropertyDeviceIsRunningSomewhere`）与 `CoreAudio`（`kAudioDevicePropertyDeviceIsRunningSomewhere` + `kAudioDevicePropertyMute`），只读占用状态无需申请相机/麦克风 TCC 权限。
     - **音量变化纯观察 + 音频输出快切**：公开 `CoreAudio`（`kAudioHardwarePropertyDefaultOutputDevice`、`kAudioHardwareServiceDeviceProperty_VirtualMainVolume`、`kAudioDevicePropertyMute`），仅观察与主动拖动调节，**不拦截硬件键、不抑制原生 OSD**。
     - **浏览器下载实时进度 + 完成后直通闭环**：基于 `DispatchSource.makeFileSystemObjectSource` 监听用户 `~/Downloads`（可配置开关），解析 Safari `.download/Info.plist` 精确进度及 Chrome/Arc/Edge/Firefox `.crdownload`/`.part` 体积与速率，完成后提供「打开 / 在访达中显示 / 收入织台」闭环动作（严格遵守原文件非破坏性保护，仅引用绝不删改用户文件）。
  3. **织岛「瞬态脉冲翼（Transient Pulse）」通道**：
     - 在 `IslandStageHost` 中复用既有 `IslandWingArbitrator` 的优先级与过期语义，新增面向实时活动的非抢焦瞬态脉冲通道（默认 `2.2 s` 自动回缩，鼠标悬停暂停回缩，兼容全屏免打扰、无刘海悬浮胶囊、`Reduce Motion` / `Reduce Transparency` 与雾隐护盾自动脱敏）。
  4. **专属液态青玉图标（`JUI-15`）与资源生命周期（`BKD-12`）**：
     - 通过 `jade-icons` 新增 7 枚专属图标（`.zhiweiPulse`、`.batteryCharge`、`.volume`、`.volumeMuted`、`.microphone`、`.microphoneMuted`、`.timerSandglass`，图鉴总数 225 → 232）。
     - 全部原生监听 Provider 主类显式声明 `deinit` 彻底反注册 CoreAudio / CoreMediaIO / IOKit RunLoopSource / `DispatchSource`，插件停用或关闭子项时后台 CPU 严格归零。
  5. **Phase 2 全量纯公开 API 扩展（2026-12-13 已全部落地）与后续调研备忘**：
     - **输入法切换 / Caps Lock / 外置盘挂载推出**：公开 `Carbon.HIToolbox`（`kTISNotifySelectedKeyboardInputSourceChanged`）+ `NSEvent` `.flagsChanged` 监听大写锁定 + `DiskArbitration`（`DASessionCreate` / `DARegisterDiskAppearedCallback`）监听外置卷挂载并提供一键「打开 / 安全推出」操作横幅；
     - **蓝牙音频与无线外设电量**：通过公开 CoreAudio `kAudioDevicePropertyTransportType` 识别蓝牙/AirPlay 音频接入与切换，叠加公开 `IOKit`（`IONotificationPortCreate` + `AppleDeviceManagementHIDEventService` / `IOHIDDevice` 纯回调，零蓝牙 TCC、零私有 `IOBluetooth` KVC）读取单值及单耳/盒电量，织岛弹出 `.headphones` 脉冲并联动悟空 `.headsetConnect` 无线耳塞表情与金箍棒电量进度条；
     - **AI Coding Agent 本地 Hook 脉搏（Claude Code / Codex / 自定义 Agent）**：监听受管目录 `~/Library/Application Support/WeavePivot/agent-hooks/*.json`（`O_EVTONLY` `DispatchSource`，零开放网络端口、零轮询），原生解析 WeavePivot JSON、Claude Code `hook_event_name` 与 Codex CLI `agent-turn-complete` 负载，支持运行中静默活翼、待审批高优脉冲、完成轻提示音与一键复制 Hook 配置脚本；
     - **网络 / 热点 / VPN 状态脉搏 + 外接显示器插拔 + 屏幕共享联动「雾隐护盾」**：基于公开 `Network.NWPathMonitor`（零外发包）与 `Darwin.getifaddrs` 活跃隧道接口检测、`CoreGraphics` `CGDisplayRegisterReconfigurationCallback` 监听外接屏与屏幕镜像、以及 `NSWorkspace` 监听系统屏幕共享代理进程（命中时自动开启雾隐护盾并在结束时按需无损恢复）；同时保留纯本地 `focusQuietEnabled` 专注计时静默非紧急脉冲；
     - **专属青玉图标与悟空动态表情**：Phase 2 累计新增 8 枚专属液态青玉动态图标（`.headphones`、`.wifi`、`.wifiOffline`、`.focusQuiet`、`.inputMethod`、`.capsLock`、`.externalDrive`、`.agentBot`，图鉴总数 232 → 240）及 9 套专属悟空动态表情（`WukongVisorExpression` 17 → 26 态）；
  6. **Phase 3 按需扩展与原生 HUD 边界裁决（2026-12-13 已落地公开部分）**：
     - **`SetFocusFilterIntent` 系统专注模式双向联动**：在 `WeaveAppIntents.swift` 新增 `ZhiweiFocusFilterIntent: SetFocusFilterIntent`（100% 公开 `AppIntents`，零私有 `DoNotDisturb` 文件），用户在「系统设置 → 专注模式 → 专注过滤条件 → 织枢」配置后，进入/退出系统专注模式自动静默非紧急织岛脉冲并按需开启/无损恢复雾隐护盾；
     - **可选 Finder 跨目录拷贝进度（默认关闭）**：`LiveFinderCopyProgressProvider` 通过公开 `Progress.addSubscriber(forFileURL:)` 按需监听 `~/Desktop` 与 `~/Documents` 的 Finder 拷贝/解压进度（默认关闭，不触发未授权目录弹窗；开启后复用知微下载进度条与完成后一键「打开 / 访达 / 入织台」）；
     - **可选硬件音量键接管替代原生音量 HUD（默认关闭，100% 公开 API）**：`LiveHardwareVolumeKeyInterceptor` 仅在用户显式开启且已授辅助功能（`AXIsProcessTrusted()`）时，通过公开 `CGEvent.tapCreate(.cgSessionEventTap, .headInsertEventTap, .defaultTap, ...)` 消费 `NX_SYSDEFINED`（`NX_KEYTYPE_SOUND_UP / DOWN / MUTE`，支持标准 `1/16` 与 `⌥⇧` `1/64` 步进）并经公开 `CoreAudio` 调音，原生音量 HUD 不再弹出、直接由织岛金箍棒音量尺呈现；
     - **Apple Silicon 内建亮度 / 键盘背光 OSD 接管**：随后由维护者正式批准立项为 **ADR-035**（直发版隔离 Objective-C 桥接器，延续 ADR-032 / ADR-033 零 Swift 污染原则）。

---

### ADR-035 — 知微（`builtin.zhiwei`）直发版隔离亮度 / 键盘背光桥接与全功能硬件 HUD 接管（Volume + Brightness + Backlight）
- **日期**：2026-12-13（维护者正式批准立项并执行）
- **状态**：已批准（Accepted · 演进 ADR-001 / ADR-016 / ADR-032 / ADR-033 / ADR-034；私有框架仅限独立直发 DMG 构建边界内的单文件 ObjC 隔离桥接模块）
- **背景**：
  1. 在 Apple Silicon（M 系列）Mac 上，内建 Liquid Retina 显示屏亮度与键盘背光不存在公开 Apple API（`IODisplayGetFloatParameter` 不支持 `AppleCLCD2`）。
  2. 实机验证（macOS 27.2.1 `Build 26B131`，`arm64`）确认：
     - `/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices` 提供 `DisplayServicesCanChangeBrightness`、`DisplayServicesGetBrightness`、`DisplayServicesSetBrightness`、`DisplayServicesRegisterForBrightnessChangeNotifications` 与 `DisplayServicesUnregisterForBrightnessChangeNotifications`；
     - `/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness` 的 `KeyboardBrightnessClient` 提供 `copyKeyboardBacklightIDs`（Apple Silicon 返回动态背光 ID，如 `95158272`，严禁硬编码 `1`）、`brightnessForKeyboard:`（`f24@0:8Q16`）、`setBrightness:forKeyboard:`（`B28@0:8f16Q20`）、`registerNotificationForKeys:keyboardID:block:`（`v40@0:8@16Q24@?32`）与 `unregisterKeyboardNotificationBlock`（`v16@0:8`）。
  3. 延续 **ADR-032（清音 MediaRemote）** 与 **ADR-033（敛星 MenuBarClientCore）** 已验证的架构铁律：把私有框架动态加载与 ABI 签名校验严格隔离在 `WeavePivot/Helpers/` 下的单文件 Objective-C 模块中，保证 100% `.swift` 生产代码零 `dlopen` / `dlsym` / `NSClassFromString`（`BKD-05` 零放行白名单），并在未来 macOS 变更符号或 ABI 时 **fail-closed 无损退回**（不崩溃、不误吞硬件按键）。
- **决策**：
  1. **新增隔离 Objective-C 桥接模块 `WeavePivot/Helpers/WeaveDisplayBrightnessBridge/`**：
     - 在 `Package.swift` 中注册独立 C/ObjC 目标 `WeaveDisplayBrightnessBridge`（`publicHeadersPath: "include"`），仅由 `WeaveZhiweiPlugin` 唯一链接（零跨插件耦合 `BKD-03`）。
     - 通过 `dlopen(..., RTLD_NOW | RTLD_LOCAL)`、`dlsym` 与精确 `method_getTypeEncoding` 校验加载 `DisplayServices` 与 `CoreBrightness`；任一符号或 ABI 不匹配立即 fail-closed 返回不可用，绝不崩溃。
     - 键盘背光 ID 始终先查 `copyKeyboardBacklightIDs` 取首项（为空才回退 `1`）。
  2. **双轨运行模式（纯观察零高危权限 + 可选接管替代原生 HUD）**：
     - **亮度与键盘背光纯观察（`brightnessEnabled`，默认开启，零辅助功能权限）**：通过回调通知监听系统亮度与键盘背光变化（含控制中心拖动与硬件键），实时在织岛展示金箍棒流光进度尺与悟空专属动态表情（`.sunBright` 金睛映日 / `.keyGlow` 键辉点星）；
     - **全功能硬件 HUD 接管（`volumeKeyHudTakeoverEnabled`，默认关闭，需辅助功能权限）**：扩展 `LiveHardwareVolumeKeyInterceptor` 统一解码 `NX_SYSDEFINED` 中的音量键（`SOUND_UP/DOWN/MUTE`）、亮度键（`BRIGHTNESS_UP/DOWN`）与键盘背光键（`ILLUMINATION_UP/DOWN/TOGGLE`），支持标准 `1/16` 与 `⌥⇧` `1/64` 精细步进；仅当对应后端确认可写（例如 `canChangeDisplayBrightness == true` 或存在键盘背光 ID）时才消费事件抑制系统原生 OSD，外接不支持亮度控制的屏幕自动放行交还系统。
  3. **专属图标与悟空动态表情（`JUI-15`）**：
     - 新增 2 枚液态青玉动态图标 `.brightness`（朝阳玉轮）与 `.keyboardBacklight`（键灯玉辉），图鉴总数 `240 → 242`；
     - 新增 2 套悟空动态表情 `.sunBright`（金睛映日）与 `.keyGlow`（键辉点星），全集总数 `26 → 28`。
- **验证依据**：
  - `python3 scripts/wp.py icons --only brightness,keyboardBacklight`（视觉与像素光学审计）；
  - `python3 scripts/check-engineering-standards.py`（47 项全检 0 违规，Swift 侧保持 `BKD-05` 零白名单）；
  - `swift build && swift test` + `xcodebuild test ... ZhiweiPluginTests` + `python3 scripts/wp.py build-local --arch host`（0 警告 + Hardened Runtime 签名校验）。

---

### ADR-036 — 知微（`builtin.zhiwei`）蓝牙耳机型号精准识别、分耳/盒电量与充电 ⚡ 织岛玄曜浮卡
- **日期**：2026-12-14（维护者正式批准立项并执行）
- **状态**：已批准（Accepted · 演进 ADR-001 / ADR-032 / ADR-033 / ADR-034 / ADR-035；隔离 ObjC 桥接 + 公开 `CoreBluetooth` BLE 广播 + 零权限 `SPBluetoothDataType` 自动降级）
- **背景**：
  1. 仅依靠 IOKit `IOHIDDevice` 无法稳定获取 AirPods / Beats 的精确型号、左右耳与充电盒 1% 电量、充电中闪电状态（⚡）、入耳检测及降噪/通透模式，也无法在耳机盒于 Mac 旁开盖瞬间触发原生级连接浮卡。
  2. 实机验证（`macOS 27.2.1` `Build 26B131`，`arm64`）确认：
     - `IOBluetooth.framework` 的 `IOBluetoothDevice` 暴露 `vendorID` / `productID`（`S16@0:8`）、`batteryPercentLeft` / `batteryPercentRight` / `batteryPercentCase` / `batteryPercentCombined` / `batteryPercentSingle`（`C16@0:8`）、`headsetBattery`（`q16@0:8`）、`inEar` / `isANCSupported` / `primaryInEar` / `secondaryInEar`（`B16@0:8`）以及 `listeningMode` / `setListeningMode:`（`C16@0:8` / `v20@0:8C16`）；
     - 公开 `CoreBluetooth`（`CBCentralManager`）可零私有 API 解析 Apple Continuity Proximity Pairing（`0x004C` 厂商广播 type `0x07`）帧中的型号 ID、左/右/盒电量、**各自充电中闪电标记（⚡）** 及开盖状态；
     - 未授权系统蓝牙权限时，按需执行 `system_profiler SPBluetoothDataType -json`（本机实测 `~51 ms`，零轮询、零蓝牙 TCC）仍可读取 Apple `vendorID/productID` 与已连接分耳/盒 1% 电量，实现无缝降级。
- **决策**：
  1. **新增隔离 Objective-C 桥接模块 `WeavePivot/Helpers/WeaveBluetoothHeadsetBridge/`**：
     - 在 `Package.swift` 中注册独立目标 `WeaveBluetoothHeadsetBridge`（`publicHeadersPath: "include"`），仅由 `WeaveZhiweiPlugin` 唯一链接（`BKD-03` 零跨插件耦合，`BKD-05` Swift 生产代码零 `dlopen`/`dlsym`/`NSClassFromString`）；
     - 全部私有/运行时选择器调用前经 `method_getTypeEncoding` 精确校验并 fail-closed 降级；所有跨队列 ObjC 回调块标注 `NS_SWIFT_SENDABLE`。
  2. **权限声明与自动零权限降级**：
     - 在 `WeavePivot/Resources/Info.plist` 声明 `NSBluetoothAlwaysUsageDescription`，在 `WeavePivot/Resources/WeavePivot.entitlements` 与 `scripts/wp_lib/__init__.py` 白名单中增补 `com.apple.security.device.bluetooth`；
     - 在知微设置提供独立开关 `bluetoothEnhancedBridgeEnabled`（默认开启；当用户关闭或系统蓝牙 TCC 拒绝/未授权时，自动回退至零 TCC 的 CoreAudio + 按需 `SPBluetoothDataType` + IOKit 路径，绝不反复弹窗打扰）。
  3. **织岛玄曜黑金耳机弹卡（`IslandDormantTransientPulseMode.headsetCard`）**：
     - 复用 `IslandTransientPulse`（新增可选 `headsetCard: IslandTransientPulseHeadsetCard?`），支持按精确型号（AirPods Pro 1/2/3、AirPods 1/2/3/4、AirPods Max、Beats 全系与第三方头戴/耳塞）渲染专属矢量雕琢图样、左/右耳智能合并或分列显示（电差 `≥ 5%`、单耳佩戴或充电态不一致时自动拆显 `L / R`）、充电盒电量、各自充电闪电 ⚡ 标记、关闭钮及支持设备的一键降噪/通透/关闭切换；雾隐护盾开启时自动脱敏保护。
- **验证依据**：
  - `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py`（47 项全检 0 违规）；
  - `swift build && swift test` + `xcodebuild test ... ZhiweiPluginTests`（覆盖 Apple Continuity BLE 解析、SPBluetoothDataType 解析、双路融合、左右合并/分列规则与 ANC 切换单测）；
  - `python3 scripts/wp.py build-local --arch host`（0 警告 + Hardened Runtime 蓝牙权限白名单验签）。

---

### ADR-037 — 敛星（`builtin.menubar`）macOS 27+ 纯公开原生逐应用菜单栏开关引擎（`group.com.apple.controlcenter`）
- **日期**：2026-12-15（维护者正式批准立项并接入敛星）
- **状态**：已批准（Accepted · 演进 ADR-001 / ADR-033；100% 公开 API + 单目录安全作用域书签 + 有界 `/usr/bin/defaults` 读写，零私有 API、零完全磁盘访问、零屏幕录制）
- **背景**：
  1. `ADR-033` 确立的 `MenuBarClientCore` 评估模式（Assessment Mode）在 `macOS 27.2.1`（`Build 26B131`）存在两项由系统级评估断言带来的物理局限：
     - 点击右上角时钟/控制中心/通知中心时，必须短暂撤销断言才能唤醒通知中心，导致其余隐藏图标在切换瞬间可见；
     - 受系统 `/Applications` 安装锁与私密框架 ABI 漂移约束。
  2. 独立 PoC（`poc/menubar-native-switches/`）于 `macOS 27.2.1`（`Build 26B131`，`arm64`）完成端到端读取、写入与 `MenuBarAgent` 实机生效闭环验证：
     - macOS 27「系统设置 → 菜单栏 → 允许在菜单栏中显示」的底层状态持久化在用户目录 `~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist` 的 `trackedApplications` 二进制 plist 键值中（Swift `PropertyListEncoder` 编码的交替 `[keyDict, valueDict]` 数组，其中 `keyDict["bundle"]["_0"]` 为 bundle ID，`valueDict["isAllowed"]` 为布尔开关）；
     - 通过单次精确目录 `NSOpenPanel`（`directoryURL` 直指 `group.com.apple.controlcenter` 并通过 `NSOpenSavePanelDelegate` 校验精确路径）获取 `withSecurityScope` 持久化书签后，在 `startAccessingSecurityScopedResource()` 作用域内调用公开 CLI `/usr/bin/defaults export/import` 即可经 `cfprefsd` 自动同步，**零私有 API、零完全磁盘访问权限（FDA）、零屏幕录制权限、无需重启 `MenuBarAgent`/`ControlCenter`**；
     - 实机系统日志（`MenuBarAgent` 进程）实测：`/usr/bin/defaults import` 写入耗时 **`107.7 ms`**，`MenuBarAgent` 在 **`+12 ms`** 内完成 `trackedApplications` 变更响应并撤下目标应用的 `FBWorkspaceScene`（`trailingItems.count` 精准减 1）；字节级恢复原始开关耗时 **`162.1 ms`**（`exactByteMatch=true`），`+23 ms` 重新激活 scene、`+41 ms` 恢复显示；全过程不持有任何评估模式断言，时钟与通知中心交互 100% 原生零闪烁。
- **决策**：
  1. **引擎分层与默认优先策略（向后兼容 `ADR-033`）**：
     - `MenuBarActiveEngine` 新增 `.nativeSwitches`，`MenuBarEnginePreference` 新增 `.nativeSwitchesPreferred`；
     - 在 macOS 27+ 且已持有有效控制中心目录安全作用域书签时，`.automatic` **默认优先选用 `.nativeSwitches`**（完全不启用 `Assessment Mode`、不挂接 `MenuBarClockClickBridge` 事件拦截、不受 `/Applications` 评估锁限制）；未授权时自动平滑回退至既有 `ADR-033` 路径（`.assessmentMode` / `.publicSpacer` / `.publicDrawerOnly`），零破坏性升级。
  2. **四重安全与无损防护边界**：
     - **单目录最小权限与隔离存储**：`NSOpenPanel` 严格校验选中路径等于 `~/Library/Group Containers/group.com.apple.controlcenter`（父目录不会穿透 TCC），安全作用域书签独立保存于插件私有数据目录 `controlcenter-container.bookmark`，**严禁随 `MenuBarConfigTransfer` JSON 导入导出**；
     - **先读后改与原值保护（Read-Modify-Write）**：每次写入前必须通过有界超时（`4 s`，超时 `terminate()` 后 `150 ms` 升级 `SIGKILL`）的 `/usr/bin/defaults export` 读取最新在线 plist，仅修改本次托管的第三方 `bundleID` 的 `isAllowed`。2026-12-16 维护者裁决允许在缺项时最小追加匹配的 `menuItemLocations`，并在写入前持久化原始开关和自身增量，恢复仅移除自身追加且未被外部修改的条目。完整保留 `remoteLiveActivityApplications`、`adhocBinary`、`location`、`menuItemLocations` 及用户在系统设置中手动调整的其余应用开关；
     - **受管基线持久化与一键无损恢复**：在首次隐藏某应用前将其原始 `isAllowed` 值持久化至 `MenuBarPersistedState.nativeSwitchOriginalAllowedByBundleID`；关闭隐藏、取消收集、切换引擎、停用插件、撤销授权或异常重启后，均仅按记录的基线值无损恢复受管应用，绝不误改用户原本在系统设置中手动关闭的应用；
     - **绝对防锁死与防自伤**：永远拒绝将 `ownBundleID`（WeavePivot 自身）及任何 `com.apple.*` 系统进程写入 `isAllowed = false`；自动化测试/冒烟模式强制注入无害模拟控制器，绝不触碰宿主机真实系统 plist。
  3. **架构边界与交互一致性**：
     - 纯编解码与有界控制器封装在 `WeavePivot/Plugins/MenuBarPlugin/MenuBarNativeSwitchEngine.swift`（0 私有 API、0 `dlopen`/`dlsym`/`NSClassFromString`、`isolated deinit` 确定性释放安全作用域资源）；
     - 宿主 `NSOpenPanel` 授权与撤销严格经 `ApplicationController+PluginEcosystem.swift` 纯值桥接暴露给 `PluginSettingsHostView.swift`（保持 `BKD-08` 组合根隔离）；
     - 点击敛星织岛中已隐藏的图标时，沿用 `triggerItem` 临时放行与 `autoRehidePolicy` 自动重隐闭环。
- **验证依据**：
  - `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py`（48 项全检 0 违规）；
  - `swift build && swift test` + `xcodebuild test ... MenuBarPluginTests`（覆盖 `trackedApplications` 交替数组编解码、`adhocBinary` 与未知键保留、并发外部修改保护、基线无损恢复、自保护拦截、引擎优先级与降级回退、临时放行重隐单测）；
  - `python3 scripts/wp.py build-local --arch host` 并部署 `/Applications/WeavePivot.app` 实机验证。

---

### ADR-038 — 知微（`WeaveZhiweiPlugin`）AI Coding Agent 完整双向交互架构（本地 `AF_UNIX` 审批 + 一键托管 Hook + 四重防乱弹）与环境光亮度误弹根治
- **日期**：2026-12-15（维护者正式批准完整版立项：Phase 1 + Phase 2 一体落地）
- **状态**：已批准（Accepted · 演进 ADR-034 / ADR-035；100% 原生 Swift 6 + 公开 API + 私有本地 `AF_UNIX` 域套接字，零开放网络端口、零第三方依赖、零空闲轮询）
- **背景**：
  1. 实机排查发现两项独立体验痛点：
     - **环境光自动亮度/键盘背光闲置渐暗误弹**：`WeaveDisplayBrightnessBridge` 此前同时订阅 `KeyboardBacklightLevel`（硬件环境光/闲置渐暗通道）且 `handleBrightnessChange` 以 `0.8%` 阈值响应被动 `DisplayServices` 回调，导致用户静坐阅读时每当系统自动微调屏幕亮度或 30 秒渐暗键盘背光即弹出 `Wukong(太阳星芒) + 百分比` 浮条，且其星芒造型易被误认为 Claude 图标；
     - **既有 AI Agent v1 文件投递模型简陋易误报**：`cat > claude-code.json` 截断覆写引发重复触发、`SubagentStop` 被误判为主任务完成、单文件多会话互相覆盖、缺少前台终端防打扰抑制、关闭 `agentHooksEnabled` 不撤回在屏脉冲，且仅支持单向只读通知而无法在织岛直接审批或跳回终端。
- **决策**：
  1. **环境光与闲置背光误弹根治**：
     - `WeaveDisplayBrightnessBridge` 移除 `KeyboardBacklightLevel` 订阅，仅监听用户级 `KeyboardBacklightBrightness`；
     - `handleBrightnessChange` 区分主动硬件键/滑块控制（`forceDisplayPulse` / `forceKeyboardPulse`）与被动系统回调：在硬件 HUD 接管启用时，被动回调仅在主鼠标键按下（拖动控制中心/系统设置滑块）才弹脉冲；纯观察模式下要求单步跃变 `>= 4.5%` 或拖动滑块，彻底过滤 `< 4.5%` 的 ALS 自动微调；同步重绘 `drawSunBrightProp` 为明确太阳圆盘造型。
  2. **本地双通道事件与 `AF_UNIX` 双向审批通道（零网络端口、零空闲 CPU）**：
     - 升级 `LiveAgentHookProvider` 为本地双通道：`DispatchSource` 驱动的私有 Unix Domain Socket（`AF_UNIX` + `SOCK_STREAM`，`chmod 0600` + `getpeereid` 同 UID 校验 + `SO_NOSIGPIPE` + 客户端 EOF 监听，路径过长自动回退 `/tmp/wp-agent-<uid>.sock`）叠加 `O_EVTONLY` 原子文件投递（忽略 `.tmp`）；
     - Claude Code `PermissionRequest` 通过本地桥接脚本经 `AF_UNIX` 挂起等待审批回包，用户在织岛玄曜浮卡或知微舱室点击「批准 / 拒绝」后即时回写官方 `hookSpecificOutput.decision` JSON；若用户在终端直接响应、关闭开关或织枢退出，服务端立即侦测 EOF / 优雅断开，桥接脚本返回 `0` 令终端原生接管，永不卡死 Agent。
  3. **四重「零乱弹」状态机（`ZhiweiAgentSessionEngine`）**：
     - **开关即断、在屏即撤**：关闭 `agentHooksEnabled` 立即停监听、清空会话、递增代际令牌并定向撤回 `zhiwei.agent.*` 脉冲；
     - **严格去噪与幂等去重**：丢弃 `SubagentStop` 与 `stop_hook_active == true`，按 `(session_id, event_id)` 幂等去重，`SessionEnd` 立即移出会话；
     - **前台抑制与短回合静默**：经 `__CFBundleIdentifier` / `TERM_PROGRAM` 识别来源终端/IDE（含 Rex / Ghostty / iTerm2 / Terminal / Warp / Cursor / VS Code / Claude Desktop），开启「终端在前台时静默」后若用户已在该终端则吞掉冗余弹窗；已记录起始时间且 `< 5s` 无工具调用的普通回复不弹完成横幅；
     - **回看即消与短时衰减**：监听 `NSWorkspace.didActivateApplicationNotification`，用户切回来源终端立刻清零该终端的已完成/报错徽标并撤回完成浮卡；已完成条目最长保留 `30s`。
  4. **一键托管 Hook 安装器（`ZhiweiAgentHookInstaller`）**：
     - 内置零依赖 `/usr/bin/perl`（`IO::Socket::UNIX` + `JSON::PP`）本地桥接脚本 `weavepivot-agent-bridge`，支持 `AF_UNIX` 双向审批与原子 `rename` 降级；
     - 提供 Claude Code（`~/.claude/settings.json`）与 Codex CLI（`~/.codex/config.toml`，保留并链式透传原有 `notify` 命令）一键无损安装与干净卸载（自动 `.weavepivot.bak` 备份、仅增删带 `weavepivot-agent-bridge` 标记的条目，绝不破坏用户既有 `rtk`/`rex`/`SkyComputerUseClient`/`oh-my-codex` 配置）。
  5. **织岛玄曜智能体浮卡（`IslandAgentPulseCardView`）与一键跳回终端**：
     - 新增 `IslandTransientPulseAgentCard` 与 `IslandDormantTransientPulseMode.agentCard`，按工具风险分级着装（只读翡翠 / 编辑晴蓝 / 终端命令琥珀），完整联动「雾隐护盾」脱敏；
     - 支持在线审批态（`批准 / 拒绝 / 跳回终端`，最长驻留 `120s` 与 Hook 超时对齐）与后台完成/报错态（`跳回终端 / 关闭`），经公开 `NSRunningApplication.activate(from:)` 协同激活来源终端。
- **验证依据**：
  - `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py`（48 项全检 0 违规）；
  - `swift build && swift test` + `xcodebuild test ... ZhiweiPluginTests`（覆盖自动亮度/ALS 抑制、四重防乱弹状态机、真实 `AF_UNIX` 双向批准/拒绝与 EOF 自动撤回、Claude/Codex 一键安装卸载无损保留、Agent 浮卡雾隐脱敏与几何契约）；
  - `python3 scripts/wp.py build-local --arch host` 并部署 `/Applications/WeavePivot.app` 实机验证。

---

### ADR-039 — 菜单栏温润青玉控制中心（Liquid Celadon Control Center）、`ControlCenterContributing` 插件扩展契约与双材质 Deck 统一
- **日期**：2026-12-17（维护者批准 4 项架构裁决并全量落地）
- **状态**：已批准（Accepted · 演进 ADR-015 / ADR-025 / ADR-030；100% 原生 Swift 6 + SwiftUI + AppKit，零私有 API、零空闲轮询、零玻璃叠玻璃）
- **背景**：
  1. 织枢原菜单栏左键下拉采用 24 行玄曜黑金（`.obsidianGold`）纯文字纵向列表，信息密度失衡且无法承载插件的实时开关、滑块与功能卡片；
  2. 织枢主状态栏菜单及所有固定到菜单栏的插件下拉浮窗长期硬编码黑金材质，且 7 个插件 Deck 视图内部强行锁死 `.environment(\.jadeSurfacePalette, .obsidianGold)`（其中 `JadeObsidianMenuBarDeckView` 甚至写死 `.preferredColorScheme(.dark)`），导致菜单栏下拉与主窗动态插件页无法呈现浅/深双色「温润青玉 × 液态玻璃」风格。
- **决策**：
  1. **带 45° 圆弧青玉三角指引的控制中心与极简右键菜单**：
     - 织枢主状态栏图标**左键**弹出带 45° 圆润切弧顶部青玉三角指引的液态青玉浮板（`JadeCalloutMetrics.controlCenterBeaked`，`showsArrow: true`，`cornerRadius: 21 pt`，`arrowHeight: 9.0 pt`，`surfacePalette: .celadon`），默认 4 列整数网格（面板宽 `356 pt`，单元 `73 × 64 pt`，间距 `12 pt`）：顶部极简品牌 + 工作区场景微胶囊 + 无框设置钮，中部区域截图 `2×1`（`158 × 64 pt`）+ 剪贴板 `2×1` 与专版 `2×2` 青玉清音卡（`158 × 140 pt`）并排，第 3 行雾隐护盾 `2×1` + 织岛 `1×1`（`64 pt` 纯图标圆钮）+ 主题切换 `1×1`，第 4 行金纬 / 织台 / 敛星暂展 / 快捷织流 4 枚 `64 pt` 纯图标雕塑圆钮，底栏居中「编辑控制」；下钻子面板在原控制中心界面内以**背景置灰浮层卡**原地弹出（点击灰底/关闭/`Esc` 收回，外窗零缩放抖动）；编辑态支持**整卡拖拽实时重排**（纯算法能量递减无抖动换位）与**右下角弯弧手柄实时拉伸改尺寸**（`1×1`/`2×1`/`2×2`/`4×1`/`4×2`，点击亦支持轮换），并保留完整无障碍操作。
     - **右键**保留极简 5 项青玉快捷菜单（打开织枢 `⌘O` / 编辑控制中心… / 权限管理… / 设置… `⌘,` / 退出织枢 `⌘Q`）。
     - **单层 `L1 .floatingGlass` 外壳 × 3D 蛋面雕塑玉钮内卡（`ADR-015` 零玻璃叠玻璃）**：外层浮板采用原生 `L1 .floatingGlass`（`JadeCalloutMetrics.controlCenterBeaked` + `NativeJadeGlass`，零额外雾面叠层与冗余阴影）；内部所有磁贴（`1×1` / `2×1` / `2×2` / `4×1`）、顶栏工作区微胶囊与背景置灰原位下拉浮卡统一采用 5 层圆润立体蛋面玉石按钮材质（`JadeStoneSurface(.muttonFatWhite)` / 激活态 `JadeGemSurface` 与软选玉面，零嵌套 `.glassEffect`），兼顾浅/深双色高对比清晰度、温润立体按键手感与单通道 Metal 渲染性能；`2×1` 胶囊常态保持统一克制玉面，重点点亮左侧 `38 pt` 3D 玉珠球（仅强模式如雾隐开启时轻染外壳），且支持「左球主操作 + 胶囊主体下钻」。
     - `JadeDeclarativeViewRenderer` 新增 `embedDeckFrame: Bool`（卡片容器内传 `false`），根除 `2×2` 媒体卡双层套框、`minHeight: 168` 裁切及闲置播放钮 `.obsidianGold` 串色；全部固定插件菜单栏浮窗同步恢复顶部青玉三角指引（`showsArrow: true, style: .controlCenter`）。
  2. **`ControlCenterContributing` 插件扩展契约（零 UI 依赖 + 外置安全收口）**：
     - `WeavePluginKit` 新增 `PluginContributionPoint.controlCenter` 与 `ControlCenterContributing` 协议（零 SwiftUI/AppKit 导入），定义 `ControlCenterTileSize`（`1×1`/`2×1`/`2×2`/`4×1`）、`ControlCenterControlKind`（`toggle` / `action` / `slider` / `drilldown` / `card`）、纯算法 4 列装箱器 `ControlCenterGridSolver` 及 `ControlCenterPreferences`（向后兼容写入 `PersistedPreferences` 与 `PortablePreferencesBundle`）；
     - 9 个内置插件实现 `ControlCenterContributing`，`PluginRegistry+ControlCenter` 统一负责按需激活、雾隐脱敏、`linkedIslandWidgetID` 自动拉取声明式卡片、以及未实现新协议的旧 `MenuBarContributing` 插件自动桥接；
     - 外置 JSC / ExtensionKit 插件可通过 `contributions.json` 的 `controlCenterControls` 声明控件，并经 `sanitizedForExternalPlugin()` 强制收口（单插件最多 6 枚、允许白名单图标、限制标题/徽标长度、压低优先级不得覆盖核心内置控件）；
     - 仅在浮窗打开期间按事件/交互按需刷新状态，关闭后零空闲定时器、零后台轮询（严守 `MOT-01..12`）。
  3. **菜单栏全青玉化与 7 个 Deck 视图双材质解耦**：
     - 织枢主下拉与全部固定到菜单栏的插件左键浮窗/右键菜单统一切换至 `surfacePalette: .celadon`（彻底清零 `ShellMenuController` 中的 `.obsidianGold`）；
     - 新增 `JadeDeckPalette` 按 `@Environment(\.jadeSurfacePalette)` 与 `colorScheme` 动态解析色板：7 个 Deck 视图（`MenuBarDeck` / `MediaDeck` / `WeatherDeck` / `CalendarDeck` / `NoteDeck` / `FlowDeck` / `LivePulseDeck`）及 `JadeDeclarativeViewRenderer` 移除硬编码黑金与 `.preferredColorScheme(.dark)` 锁——织岛与金纬通过宿主环境保持 `.obsidianGold`（不违背 `ADR-030`），而控制中心、菜单栏插件浮窗与主窗动态插件页原生呈现浅/深双色温润青玉；
     - `JadePopoverPresenter` 补充 `showsArrow`、`onEscapeIntercept`（Esc 先退子面板/编辑态再关浮窗）及 `JadeMenuPresenter.ownsWindow(_:)` 透传，避免在青玉浮窗内唤起右键菜单时误关闭外层浮窗。
- **验证依据**：
  - `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py`（49 项全检 0 违规）；
  - `python3 scripts/wp.py size-audit`（所有生产 Swift 文件 `<= 1500` 行、`.xcstrings <= 12000` 行）；
  - `swift build && swift test`（16 模块 DAG 0 警告 + `ControlCenterContractsTests` 与全部 `WeaveCoreTests` 通过）；
  - `xcodebuild test`（`ControlCenterIntegrationTests` 与相关核心单测全绿）。

---

### ADR-040 — 译枢（`builtin.translate`）多引擎路由架构与可选联网翻译隐私契约
- **日期**：2026-12-20（维护者批准多引擎重构方向并落地）
- **状态**：已批准（Accepted · 演进 ADR-006 / ADR-016 / ADR-022 / ADR-026）
- **背景**：
  1. 织枢 P0–P2 已建立跨舞台 Apple 端侧离线翻译底座与独立内置插件「译枢（`builtin.translate`）」，但仅靠系统离线语言包无法覆盖专业技术文档润色、小语种及用户已有翻译 API（Google / 微软 Azure / OpenAI 兼容模型 / 本机 Ollama / DeepLX / LibreTranslate 等）。
  2. 为避免「各舞台割裂配置」与「绕过 `ADR-026` 零信任网络治理私自联网」，需将多引擎能力收口于共享路由层，并严格复用 `PluginNetworkGateway` 与 `PluginSecretStore`。
- **决策**：
  1. **单点配置、全域共享的 `TranslationRouter`（`WeaveServices/Translation/`）**：
     - 在 `WeavePluginKit` 声明纯 Foundation 的 `TranslationEngineID`（`.appleOffline` / `.google` / `.microsoft` / `.openAICompatible` / `.customHTTP`）、`TranslationEngineConfig`、`TranslationEngineDescriptor` 与 `TranslationConnectivityCheckResult` 契约；
     - 在 `WeaveServices/Translation/` 实现 5 组统一 `TranslationEngineProviding` 适配器：
       - **Apple 本地（默认）**：`LiveOfflineTranslationService`（零联网、零费用、默认首选及离线兜底）；
       - **Google 翻译**：支持官方 Cloud Translation v2（`translation.googleapis.com` + Keychain `X-Goog-Api-Key` 注入 + 原生数组批译）与可选社区免密通道（`translate.googleapis.com`，标注可能限流）；
       - **微软翻译**：支持官方 Azure Translator v3（`api.cognitive.microsofttranslator.com` + Keychain `Ocp-Apim-Subscription-Key` + Region + 原生多段批译）与可选 Edge 免密通道（`edge.microsoft.com` + `api-edge.cognitive.microsofttranslator.com`，内存短效令牌缓存）；
       - **OpenAI 兼容模型**：统一适配 OpenAI / DeepSeek / Gemini 兼容端点 / OpenRouter 及本机 `127.0.0.1` Ollama / LM Studio（`allowLocalhost`），支持自定义 Base URL、Model、System Prompt 与 JSON 数组结构化批译；
       - **自定义 HTTP 模板**：支持自定义 URL、HTTP Method、Headers（含 `{{secret:custom_api_key}}` 占位）、JSON Body 模板（`{{text}}` / `{{source}}` / `{{target}}`）与轻量 JSONPath 提取器，免写死兼容 DeepLX、LibreTranslate 及企业网关。
     - 通过 `TranslationRouter` 统一封装：内容哈希内存 LRU 缓存（雾隐护盾开启时立即清空）、**`SensitiveContentFilter` 出站前敏感词拦截**（命中密钥/私钥/Token 等禁止上传云端，自动回落 Apple 本地或阻断）、以及可配置失败降级链（云端断网/限流/未授权域名时自动回落 Apple 本地离线）。
  2. **100% 遵循 `ADR-006` + `ADR-026` 零信任联网边界**：
     - `WeaveTranslatePlugin` 将 `.networkOutbound` 列为**可选能力**并声明 `TranslateOnlineNetworkPolicy`（显式域名列表 + `allowLocalhost: true` + `allowUserCustomEndpoints: true`）；默认保持 100% 离线，仅在用户手动开启总开关并逐域名放行后才允许对应云端/本机引擎出站；
     - 全部在线引擎**严禁直接调用 `URLSession`**（`BKD-04`），统一经宿主 `PluginNetworkGateway` 代发、反 SSRF 校验、`{{secret:<key>}}` Keychain 模板注入与脱敏审计；API Key 永不落明文配置或日志；
     - 雾隐护盾开启时网络网关与路由器双层熔断，不发生任何外部请求。
  3. **专属青玉设置页与全舞台赋能**：
     - 「译枢」设置页升级为 `builtInCustom`（`TranslatePluginSettingsView`），提供主引擎与降级策略选择、逐引擎参数与 Keychain 密钥录入、一键「测试连接」，下方无缝衔接既有 `PluginNetworkAccessSection` 与系统权限审计；
     - `ApplicationController` 将共享 `TranslationRouter` 注入全舞台（截图原位图译/视觉卡、剪贴板、织台、织纬、百宝箱、青玉贴屏、独立素材窗、织岛译仓、织流 `.translateText` 可选按步覆写引擎及 `AppIntents`）。
- **验证依据**：
  - `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py`（49 项全检 0 违规，严守 `BKD-04` / `BKD-08`）；
  - `swift build && swift test`（17 模块 0 警告 + `TranslationRouter` 与 5 引擎适配器全量离线 Mock 单测通过）；
  - `xcodebuild test` 与 Universal `Release`（`arm64 + x86_64`）构建全绿。
