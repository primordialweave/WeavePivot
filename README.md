# 织枢 WeavePivot

> **以织为枢 · 事随心成（Weave Your Flow, Effortlessly）** —— 专为 **macOS 26+** 打造的原生「温润青玉 × 液态玻璃（Liquid Celadon Glass）」桌面效率与素材流转中枢。

织枢（WeavePivot）由 **Primordial Weave（原初织界）** 原生构建，采用 **Swift 6 + SwiftUI + AppKit** 微内核与插件架构，围绕 **「织岛 Island（顶边感知入口） → 金纬 Weft（悬带快取流） → 织台 Desk（统一暂存席） → 织流 Flow（串行编排脉）」** 一体化模型，将剪贴板历史、区域截图、文件暂存、归档转换与多步工作流编织为 100% 本地离线、低打扰、可审计的原生桌面体验。

---

## 当前工程状态（2026-12-07 · 阶段 1–3 架构整改收官）

- **架构与功能落地（M0–M8 + 专项演进 + 阶段 1–3 全栈架构收口 + 现代工程化升级完成）**：
  - **14 模块编译期 DAG 微内核（6 核心层 + 8 物理隔离内置插件）+ Xcode 16+ 同步目录 + 双引擎安全扩展底座**：`Package.swift` 固化 `WeavePluginKit → WeaveKernelCore → WeaveServices → WeaveFlowEngine`、`WeaveDesignSystem`、`WeaveMediaUI` 6 大核心模块与 8 个独立插件模块（`WeaveDeskPlugin` / `WeaveClipboardPlugin` / `WeaveCapturePlugin` / `WeaveFlowPlugin` / `WeaveArchiveConvertPlugin` / `WeaveQuickNotePlugin` / `WeaveCalendarPlugin` / `WeaveMediaControlPlugin`，`BKD-03 = 0` 由 Swift 6 编译器强制隔离），并通过 `XCLocalSwiftPackageReference` 全量链接入采用 `PBXFileSystemSynchronizedRootGroup`（`objectVersion = 77`）的 `WeavePivot` 与 `WeavePivotTests`（配套 `WeaveCoreTests` 秒级无头 `swift test` 与 Default / Coverage / TSan 三套独立 `.xctestplan`）；`BKD-08` `App/` 8 文件显式组合根 + 3 个零插件可观察状态域、`WeaveBoundaryDiagnostics` 8 大核心边界 `try?` 归零，配套独立 0 SwiftPM 依赖 App Sandbox 子进程 `WeaveJSCWorker`、`ExtensionKit` 双向 JSON-Data XPC、受控 `PluginNetworkGateway` 与 Ed25519 离线签名插件目录。
  - **剪贴板与织岛「金纬（Weave Weft）」39/39 + 八雅器物全量实现**：涵盖自定义收藏板（SQLite `v7` schema，异步非阻塞冷启动 + 原子迁移）、动态片段模板、防回环自动化规则、粘贴栈 2.0、`.weaveclip` `AES-256-GCM` 离线加密备份、`⌥⇧V` 光标轻浮窗、端侧离线自然语言检索，以及含多文件「玉别书函（`folioSlipcase`）」在内的 8 种宋韵器物形态（详见 [CLIPBOARD_ROADMAP_TRACKER.md](docs/product/CLIPBOARD_ROADMAP_TRACKER.md)）。
  - **Brand V3 视觉、单一 `Jade*` 真源与 Release 体积瘦身**：`JadePalette` 内置浅/深 × 标准/增强对比度四象限 WCAG AAA 色值解析，配套 **213 枚代码驱动动态玉器图标**；开发图鉴/样板与遗留 `Weave*` 桥接经 `#if DEBUG || WEAVE_DEV_UI` 隔离（Phase 5 起 Universal Release 主二进制净减 `11.22 MiB`，支持 `-DWEAVE_DEV_UI` 按需编入 `WeaveDesignSystem`）。
  - **权威规格、治理档案与设计库**：全中文决策已演进至 **ADR-001～028**（[DECISIONS.md](docs/decisions/DECISIONS.md)），配套完整架构治理档案库（[docs/architecture/00-architecture-overview.md](docs/architecture/00-architecture-overview.md)）与 Brand V3 资产台账（[design/README.md](design/README.md)）。
- **最新自动化验证基线（2026-12-07，Mac16,8 Apple M4 Pro · macOS `27.2.1` · Xcode `27.2` · Swift `6.4.2`）**：
  - **全栈工程门禁与体积治理**：`python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py` **40 条规则 `0` 违规**（覆盖 `324` 份 Swift 源码、`project.pbxproj`、`Package.swift` 与 5 份分域 `.xcstrings`）；`python3 scripts/wp.py size-audit --strict` **0 越界**（生产非白名单 ≤ 1,500 行、单测 ≤ 2,000 行、5 表 2,322 词条均衡、`Assets.xcassets` 经 HEIC 压缩降至 `3.74 MiB`）；`swift build` & `swift build -c release` **14 模块 DAG `0` 错误 `0` 警告**；`swift test` 无头 `WeaveCoreTests` **6 套件 / `47 / 47` 通过（~1.5s）**；`sync_jade_catalog.py --check` **213 图标 100% 同步**。
  - **单元测试**：`xcodebuild test`（`TEST_HOST = ""` 隔离测试，`WeavePivot.xctestplan`）**36 个套件、`595 / 595` 通过**（0 失败，0 跳过，0 Swift 编译警告，0 `FocusState` 运行时警告；支持 `--test-plan coverage` 与 `--test-plan tsan` 按需专项运行）。
  - **原生自检冒烟**：Debug `WeavePivot --smoke` **`74 / 74` 通过**，`--negative-control` exit `1`；`python3 scripts/wp.py verify --full --smoke-trials 1` 非增量清理构建全绿。
  - **Universal Release 构建验签**：`arm64 + x86_64`（`minos 26.0`）`BUILD SUCCEEDED`、`0` Swift 警告（`Assets.car = 3.8 MiB`、`WeavePivot-v1.0.0-universal.dmg = 42.5 MiB` CRC32 VALID；主程序与 `WeaveJSCWorker` 均启用 Hardened Runtime、`WeaveJSCWorker` 启用 App Sandbox、无调试权限残留，`codesign --verify --deep --strict` 通过）。
- **诚实边界与未闭环项（Not Run / 待维护者实机收尾）**：
  - `DOCK-01`（窗口预览辅助）仍按 Conditional 门禁保持未接入；`EXT-01` 外部社区扩展生态归属 V1.x。
  - 真实 **Developer ID 签名与 Apple 公证装订**、开启系统级增加对比度/降低透明度/减少动态效果与 **人工 VoiceOver 朗读走查**、**Instruments GUI 长稳剖析** 以及 **Intel / macOS 26.0 物理真机矩阵验证** 当前为 **未执行（Not Run）**。

---

## 核心产品演进路线图

| 版本 | 阶段定位 | 核心能力范围 | 当前工程进度 |
|---|---|---|---|
| **V0.1（MVP）** | **精品核心闭环** | 菜单栏与无冲突全局热键、**织岛**六态与**金纬**悬带（刘海纯光学黑融合 + 展开态曜黑青玉液态玻璃 + 无刘海胶囊降级）、**剪贴板中枢**（多表示回退、富文本双轨、30天/500条与仅内存模式、隐私过滤/暂停/雾隐、OCR 搜图字、粘贴队列）、**区域截图**（`⇧⌘6` 多屏精确裁剪、液态玻璃快览、轻量标注、青玉贴屏）、**织台**（统一液态玻璃侧栏、网格/列表、多选浮岛、`NSItemProvider` 无损拖放） | **M2–M5 及剪贴板/金纬 24/24 已编码落地**；实机手工回归收口中 |
| **V0.2** | **效率扩展与织流首秀** | 面向用户的 **织流（Weave Flow）预设工作流**（截图提字清洗、图片批量转换、素材归档）、**工具箱**（纯 `zlib` 安全 ZIP 结构预览/防穿越解压 + `ImageIO` 非破坏图片转换）、场景织席预设 | **M6 核心功能已落地**；`DOCK-01` 待独立 PoC 评审 |
| **V0.3** | **可配置自动化** | **可配置串行工作流编排器**（6 类步骤组合、静态类型链校验、单步超时、断点续跑重试与 `0o600` 脱敏历史）及织台轻量规则建议 | **M7 已落地** |
| **V1.0 / V1.x** | **旗舰成熟版与生态** | `1,200+` 条大库 FTS5 索引调优与自愈、Hardened Runtime 双架构打包、无障碍认证、Developer ID 公证发布及 V1.x 外部扩展（`EXT-01`） | **M8 工程与本地打包就绪**；公证与实机矩阵待执行 |

---

## 全仓权威文档与设计导航

| 领域分类 | 核心权威文档 |
|---|---|
| **治理与决策** | [决策记录 ADR-001～028（DECISIONS.md）](docs/decisions/DECISIONS.md) · [架构治理与演进总览（docs/architecture/）](docs/architecture/00-architecture-overview.md) · [AI 协作研发契约（AGENTS.md）](AGENTS.md) · [工程交接与踩坑台账（HANDOFF.MD）](HANDOFF.MD) |
| **产品定义与追踪** | [产品愿景与战略（PRODUCT_VISION.md）](docs/product/PRODUCT_VISION.md) · [功能矩阵与路线图（FEATURE_MATRIX.md）](docs/product/FEATURE_MATRIX.md) · [产品需求规格说明书（PRD.md）](docs/product/PRD.md) · [竞品对标基准（COMPETITIVE_BENCHMARK.md）](docs/product/COMPETITIVE_BENCHMARK.md) · [剪贴板与金纬 24 项追踪台账（CLIPBOARD_ROADMAP_TRACKER.md）](docs/product/CLIPBOARD_ROADMAP_TRACKER.md) |
| **设计与交互规范** | [设计系统与液态青玉规范（DESIGN_SYSTEM.md）](docs/design/DESIGN_SYSTEM.md) · [青玉界面开发强制标准（JADE_UI_STANDARD.md）](docs/design/JADE_UI_STANDARD.md) · [东方美学与中国特色专有名词辞典（EASTERN_TERMINOLOGY.md）](docs/design/EASTERN_TERMINOLOGY.md) · [全局交互规范（INTERACTION_SPEC.md）](docs/design/INTERACTION_SPEC.md) · [织岛专项规格（WEAVE_ISLAND_SPEC.md）](docs/design/WEAVE_ISLAND_SPEC.md) · [金纬悬带交互方案（WEAVE_WEFT_INTERACTION_SPEC.md）](docs/design/WEAVE_WEFT_INTERACTION_SPEC.md) · [青玉组件扩展提案（COMPONENT_EXPANSION_PROPOSAL.md）](docs/design/COMPONENT_EXPANSION_PROPOSAL.md) · [视觉资产规范（ASSET_GUIDELINES.md）](docs/design/ASSET_GUIDELINES.md) · [视觉资产与原型总清单（ASSET_INVENTORY.md）](docs/design/ASSET_INVENTORY.md) |
| **设计资产与原型** | [Brand V3 资产库总览（design/README.md）](design/README.md) · [资产 SHA-256 清单（manifest.csv）](design/assets/manifest.csv) · [模块化高保真原型导览（design/prototypes/README.md）](design/prototypes/README.md) · [交互式原型工作台（index.html）](design/prototypes/index.html) |
| **架构与研发工程** | [系统技术架构（ARCHITECTURE.md）](docs/engineering/ARCHITECTURE.md) · [微内核插件架构（PLUGIN_ARCHITECTURE.md）](docs/engineering/PLUGIN_ARCHITECTURE.md) · [仓库目录契约（REPOSITORY_STRUCTURE.md）](docs/engineering/REPOSITORY_STRUCTURE.md) · [技术可行性评估（TECHNICAL_FEASIBILITY.md）](docs/engineering/TECHNICAL_FEASIBILITY.md) · [研发迭代计划（DEVELOPMENT_PLAN.md）](docs/engineering/DEVELOPMENT_PLAN.md) · [里程碑核查单（EXECUTION_CHECKLIST.md）](docs/engineering/EXECUTION_CHECKLIST.md) · [测试计划（TEST_PLAN.md）](docs/engineering/TEST_PLAN.md) · [M0 基线与门禁说明（M0_NATIVE_BASELINE.md）](docs/engineering/M0_NATIVE_BASELINE.md) · [Release 打包与公证指南（RELEASE_DISTRIBUTION.md）](docs/engineering/RELEASE_DISTRIBUTION.md) · [GitHub 协作与自动发版指南（GITHUB_WORKFLOW.md）](docs/engineering/GITHUB_WORKFLOW.md) · [AI 协同研发指南（AI_DEVELOPMENT_GUIDE.md）](docs/engineering/AI_DEVELOPMENT_GUIDE.md) |
| **测试计划与实测报告** | [剪贴板真人测试计划](docs/testing/CLIPBOARD_MANUAL_TEST_PLAN.md) · [织岛真人实测计划](docs/testing/ISLAND_MANUAL_TEST_PLAN.md) · [青玉组件图鉴验收（2026-11-28）](docs/testing/reports/2026-11-28/JADE_COMPONENT_GALLERY.md) · [剪贴板实机验收（2026-11-28）](docs/testing/reports/2026-11-28/clipboard-manual/REPORT.md) · [织岛验收（2026-11-28）](docs/testing/reports/2026-11-28/island-manual/REPORT.md) · [M8 发布就绪报告（2026-11-26）](docs/testing/reports/2026-11-26/M8-V10-RELEASE-READINESS.md) · 早期基线与 PoC：[M0](docs/testing/reports/2026-11-17/M0-NATIVE-SHELL.md) / [NOTCH](docs/testing/reports/POC-NOTCH-2026-11-17.md) / [CLIP](docs/testing/reports/2026-11-17/POC-CLIP.md) / [CAP](docs/testing/reports/2026-11-17/POC-CAP.md) / [FUSION](docs/testing/reports/2026-11-21/POC-FUSION.md) / [HITCHES](docs/testing/reports/2026-11-22/POC-FUSION-HITCHES.md) / [MAGNET](docs/testing/reports/2026-11-24/POC-MAGNET.md) |

---

## 本地构建、测试与打包命令

> 环境要求：macOS 26.0+（或具备 macOS 26+ SDK 的 Xcode，建议开启 Swift 6 并发检查）。

```bash
# 0. 运行 40 条全栈工程规范门禁（含自测）、青玉图标 SSOT、14 模块编译期 DAG 与无头核心单测
python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py && python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --check && swift build && swift test

# 1. 运行全量单元测试（36 个套件 / 595 项，可选 -testPlan WeavePivot-Coverage / WeavePivot-TSan）
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/DerivedData test

# 2. 运行 Debug 原生冒烟自检（74 项）
.build/DerivedData/Build/Products/Debug/WeavePivot.app/Contents/MacOS/WeavePivot --smoke

# 3. 执行全栈应用门禁套件（ADR-007 基线核对 + 构建 + 0 警告检查 + 单测 + 签名/沙盒检查 + 3 轮冒烟 + 负向对照）
python3 scripts/verify-app.py

# 4. 统一 Python CLI 分层本地验证（--quick 增量快循环 | --full 含单测与冒烟 | --release 含双架构打包验签）
python3 scripts/wp.py verify --full

# 5. 构建 Universal (arm64 + x86_64) Hardened Release 包（社区直发：--dmg --zip 输出 SHA256SUMS.txt 与 latest.json）
python3 scripts/wp.py package --dmg --zip

# 6. 本地构建并同步 LaunchServices（自动查找本地证书保持 TCC 权限稳定；加 --arch host 可单架构加速）
python3 scripts/wp.py build-local

# 7. 查看/统一更新版本号与构建号，审计仓库体量预算，安装 Git pre-commit 钩子，或安全清理缓存（保留 .build/WeavePivot.app）
python3 scripts/wp.py version
python3 scripts/wp.py size-audit --strict
python3 scripts/wp.py hooks --install
python3 scripts/wp.py clean --dry-run
```

继续任何设计与编码任务前，请务必先按顺序阅读 [AGENTS.md](AGENTS.md)、[DECISIONS.md](docs/decisions/DECISIONS.md) 与 [HANDOFF.MD](HANDOFF.MD)。

---

## License | 许可证

WeavePivot is an open-source software project. Covered first-party source code and technical documentation are licensed under the **[GNU General Public License v3.0 only](LICENSE)** (`GPL-3.0-only`), subject to separately licensed material.

Personal and commercial use, study, modification and redistribution (including paid distribution) are permitted under GPLv3. When conveying GPL-covered works, preserve applicable copyright and licensing notices, mark changes and comply with corresponding-source and copyleft requirements. See [NOTICE](NOTICE). Official brand identifiers and independently reserved artwork owned by Will are not granted under the GPL merely by association with the software; the separate policies do not restrict GPL rights.

织枢采用 GPLv3 开源协议（仅第 3 版），允许个人与商业使用、学习、修改和销售合规版本；对外分发时须按 GPL 保留必要版权与许可声明，并履行相应源码和传染性许可义务。Will（xuewill）保留其依法拥有的织枢及原初织界品牌、Logo、独立角色与美术素材的权利；这些独立资产另行授权，不限制 GPL 代码的合法使用。

Original author / 原作者: **Will ([xuewill](https://github.com/xuewill))** · Primordial Weave (原初织界).

| Policy | File |
|---|---|
| Software license and attribution / 软件许可与署名 | [LICENSE](LICENSE) · [NOTICE](NOTICE) · [COPYRIGHT](COPYRIGHT.md) |
| Brand and visual assets / 品牌与素材 | [TRADEMARKS](TRADEMARKS.md) · [ASSET_LICENSE](ASSET_LICENSE.md) |
| Commercial licensing / 商业授权 | [COMMERCIAL_LICENSE](COMMERCIAL_LICENSE.md) |
| Contributions / 贡献规范 | [CONTRIBUTING](CONTRIBUTING.md) · [CLA](CLA.md) |
| Third-party notices / 第三方声明 | [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES.md) |
