# 架构决策记录索引（ADR Index · ADR-001 ～ ADR-038）

> **单一真源说明**：按照 `AGENTS.md §2/§7` 权威层级规定，织枢全部架构与产品决策统一维护于 [docs/decisions/DECISIONS.md](../../decisions/DECISIONS.md)，本目录作为 `docs/architecture/` 导航入口提供完整速查表，避免双份文件产生状态漂移。

| 编号 | 决策主题 | 状态 | 核心约束摘要 |
|---|---|---|---|
| **ADR-001** | 原生 macOS 技术栈与公开 API 铁律 | 已批准 | 100% SwiftUI + AppKit + 公开 API，禁 Electron/私有框架/注入 |
| **ADR-002** | 「织岛 → 织台 → 织流」三维一体交互模型 | 已批准 | 全应用共享统一 `WeaveAsset` 与 `TaskRecord` |
| **ADR-003** | 「液态青玉（Liquid Celadon Glass）」品牌视觉体系 | 已批准 | 淘汰旧荧光绿，锁定青瓷温玉令牌与四外观 WCAG AA+ |
| **ADR-004** | 织岛刘海一体化融合与无刘海胶囊降级 | 已批准 | 有刘海屏全状态贴顶生长，无刘海屏自动切换顶边胶囊 |
| **ADR-005** | 分阶段产品版本边界（V0.1 → V0.2 → V0.3 → V1.0） | 已批准 | 纵切交付，防止首版范围蔓延 |
| **ADR-006** | 本地优先（Local-First）与零默认云上传隐私契约 | 已批准 | 默认 100% 离线、按需索权、日志零明文素材/路径 |
| **ADR-007** | 最低支持系统锁定 macOS 26.0+ 与 Swift 6 | 已批准 | `MACOSX_DEPLOYMENT_TARGET = 26.0`，Swift 6 严格并发 |
| **ADR-008** | 独立分发优先（Developer ID + Hardened Runtime + 公证） | 已批准 | 非沙盒主包仍严守自有目录与外部原件零破坏边界 |
| **ADR-009** | 本地数据持久化与默认保留策略定稿 | 已批准 | 剪贴板默认 30 天 / 500 条 + 仅内存模式，清理绝不删外部原件 |
| **ADR-010** | Brand V3 设计资产准入与字体开源合规 | 已批准 | 浅瓷青玉图标、纯闭合 C4 菜单栏矢量，安装包禁内置第三方字体 |
| **ADR-011** | 六级文档权威优先级与冲突叫停机制 | 已批准 | 平台安全 > `DECISIONS.md` > `FEATURE_MATRIX`/`PRD` > 交互/设计 > 架构/测试 |
| **ADR-012** | 织岛动效令牌与「展示态 / 后台任务」正交解耦 | 已批准 | `Esc` 收起不取消后台任务，完成不抢前台焦点 |
| **ADR-013** | 剪贴板来源披露与敏感内容多层过滤 | 已批准 | 跳过 `Concealed`/`Transient`、排除应用、多表示容错回退 |
| **ADR-014** | 主窗口统一侧栏架构与模块显隐边界 | 已批准 | 悬浮液态玻璃侧栏，仅暴露已就绪模块 |
| **ADR-015** | Liquid Glass 分层渲染与顶边 `#000000` 曜黑融合铁律 | 已批准 | 领口纯光学黑、导航层玻璃、密集卡片画布清晰实底（禁玻璃叠玻璃） |
| **ADR-016** | 「微内核宿主 + 一切皆插件」双轨架构 | 已批准 | `WeavePluginKit` + `WeaveKernel` + `WeaveServices` + 内置/外部双轨 |
| **ADR-017** | 固定大画布透明 `NSPanel`、动态鼠标穿透与异步剪贴流等待 | 已批准 | 动画零改窗口 `frame`，非可视区 100% 穿透，单一 `PointerSampler` |
| **ADR-018** | 七大标志性差异化体验（水波/磁吸/织囊/雾隐/贴屏/灵犀/织席） | 已批准 | 雾隐快捷键定为 `⇧⌘M`，磁吸零抢焦保护 |
| **ADR-019** | 墨晕生长、归岛飞线与键盘优先检索 | 已批准 | 瞬态飞线窗 `≤ 400 ms` 即毁，减少动态效果自动降级 |
| **ADR-020** | 本地结构化存储锁定系统原生 SQLite（FTS5） | 已批准 | `libsqlite3` WAL + FTS5 + `:memory:` 无痕切换 + `O_NOFOLLOW` Blob 池 |
| **ADR-021** | 静默态「盘纬流光金线」与「金纬（Weave Weft）」悬带规范 | 已批准 | 三档能耗节律、悬停抽丝展线、同心织结左定右流 |
| **ADR-022** | 8 分区设置信息架构与插件三元注册契约（热键/权限/设置） | 已批准 | 动态热键释放、被动权限审计、双轨设置与 `PluginSettingsStore` |
| **ADR-023** | 织流 V2：单引擎算子注册表、流式载荷与全场景直跑 | 已批准 | 统一 `WorkflowOrchestrator`、流式溢出临时文件、禁空选暗扫 500 条 |
| **ADR-024** | 织岛 2.0：$G^2$ 超椭圆三气质、120 Hz 流体物理与真岛实时预览 | 已批准 | Metal 多玉种水波、双指纵向拉推、GPU 游龙边光与卫星玉珠 |
| **ADR-025** | 织岛 3.0：双形态插件上岛、有界弹性画布与三态职责收敛 | 已批准 | `4×2` Bento + 顶翼独立舱 + 静默活翼仲裁 + 快记/日程/播控插件 |
| **ADR-026** | 逐插件手动授权联网、域名白名单代理与独立 Keychain 密钥库 | 已批准 | 默认零联网、`PluginNetworkGateway`、Keychain `{{secret:...}}`、Ed25519 离线目录 |
| **ADR-027** | 全栈架构硬化、五模块编译期 DAG、并发/安全纵深与 Release 瘦身 | 已批准 | `Package.swift` 5 模块 DAG、DNS IP 钉扎、离池 `VACUUM` 重入门控、`JadePalette` 四象限高对比、Release 净减 `-11.24 MiB` |
| **ADR-028** | 通用应用级五维设置体系与用户显式可选开机自启（`SMAppService.mainApp`） | 已批准 | 通用页五维职责收口、默认关闭且仅限 `ShellWindowController.swift` 的 `SMAppService.mainApp`、纯偏好包零隐私迁移 |
| **ADR-029** | 织岛「灵枢大圣」交互体系与金箍棒/九齿钉耙动效原型 | 已演进（→ ADR-030） | 常驻灵枢大圣伴侣角色、120 Hz 空转零开销物理与九齿钉耙收宝飞线 |
| **ADR-030** | 织岛 V4.2「玄曜黑金 · 插件灵枢 & 十态微骨骼悟空」 | 已批准 | 织岛/织台色系正式切割、`4×2` Smart Stack 智能叠放、画内十态微骨骼悟空与顶领左悟空右实况分工 |
| **ADR-031** | 清音（`builtin.media`）可选在线封面与同步歌词补全 | 已批准 | 严格默认纯离线、复用 `ADR-026` 网关（`lrclib.net` / `api.deezer.com` / `cdn-images.dzcdn.net`）与 64 曲受管缓存 |
| **ADR-032** | 清音直发版隔离 MediaRemote 桥接器与多层级公开 API 回退 | 已批准 | 仅限独立直发 DMG 与 `builtin.media`；独立 Objective-C `.dylib` 经 `/usr/bin/perl` 按需事件驱动读写/播控/进度跳转，空闲 0% CPU / 0 MB RAM，自动回退纯公开 API |
| **ADR-033** | 敛星（`builtin.menubar`）双引擎菜单栏管理内置插件 | 已批准 | 公开 AX 织岛收纳舱与直发版隔离 `WeaveMenuBarAssessmentBridge` 隐藏引擎，严格零屏幕录制静默索权 |
| **ADR-034** | 知微（`builtin.zhiwei`）系统实时活动与专注脉搏内置插件 | 已批准 | Phase 1 纯公开 API 观察模式，覆盖电池、音量、专注番茄钟、磁盘挂载与下载状态脉动 |
| **ADR-035** | 知微直发版隔离亮度 / 键盘背光桥接与全功能硬件 HUD 接管 | 已批准 | 独立 `WeaveDisplayBrightnessBridge` 桥接，实现 Volume + Brightness + Backlight 织岛玄曜 HUD 接管并保留公开降级路径 |
| **ADR-036** | 知微蓝牙耳机型号精准识别、分耳/盒电量与充电织岛玄曜浮卡 | 已批准 | 独立 `WeaveBluetoothHeadsetBridge` 桥接，事件驱动展示耳机型号、左/右耳与充电盒实时电量及充电态 |
| **ADR-037** | 敛星 macOS 27+ 纯公开原生逐应用菜单栏开关引擎 | 已批准 | 基于 `group.com.apple.controlcenter` 原生偏好开关实现逐应用菜单栏显隐治理与自动恢复 |
| **ADR-038** | 知微 AI Coding Agent 双向交互架构与环境光亮度误弹根治 | 已批准 | 本地 `AF_UNIX` 审批协议 + 一键托管 Hook + 四重防乱弹 + ALS 环境光自动调光误弹过滤 |
