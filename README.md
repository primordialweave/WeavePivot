# 织枢 WeavePivot

**Weave Your Flow, Effortlessly · 以织为枢，事随心成**

WeavePivot（织枢）是一款由 **Primordial Weave（原初织界）** 打造、专为 **macOS 26+** 原生构建的隐私优先桌面效率与素材流转中枢。基于 **Swift 6 + SwiftUI + AppKit** 与「温润青玉 × 液态玻璃（Liquid Celadon Glass）」设计体系，织枢以 **织岛（Island）→ 金纬（Weft）→ 织台（Desk）→ 织流（Flow）** 的统一交互模型，将剪贴板管理、区域截图、文件暂存、离线工具箱与串行自动化工作流收束为低打扰、可审计、100% 本地优先的原生体验。

---

## 核心特性

- **织岛（Weave Island）与金纬（Weave Weft）**：基于 100% 公开 `NSPanel` 与 `NSScreen` 辅助顶区几何，实现刘海屏顶边纯光学黑无缝融合与无刘海屏顶部胶囊自动降级；配合「金纬」悬带与 8 种宋韵器物形态、快速便签、本地日历与媒体播控微件，实现零打断轻量唤出与拖放收集。
- **剪贴板中枢（Clipboard Hub）**：支持多表示容错回退、富文本/纯文本双轨、SQLite FTS5 全文与端侧离线智能检索、自定义收藏板、动态片段模板、防回环自动化规则、粘贴栈 2.0、光标轻浮窗（`⌥⇧V`）、仅内存无痕模式、隐私应用过滤/暂停/雾隐护盾，以及 `.weaveclip` `AES-256-GCM` 离线加密备份。
- **精准截图与贴屏（Capture）**：默认 `⇧⌘6` 多屏区域/窗口/长图拼接与录屏采集，提供非破坏性标注工坊、本地 OCR 与桌面青玉贴屏。
- **织台（Weave Desk）**：统一 `Asset` 素材暂存席，支持网格/列表视图、多选批量浮岛与跨应用 `NSItemProvider` 原生无损拖放；严格区分受管缓存与用户外部文件引用，任何移除或清空绝不删除外部原文件。
- **织流（Weave Flow）与离线工具箱**：内置预设工作流与可配置串行编排器（静态端口类型校验、单步超时、断点重试与 `0o600` 脱敏执行历史），以及纯 `zlib` 防路径穿越 ZIP 预览解压、`ImageIO` 图片压转/抠图与常用离线开发者工具。
- **微内核与隔离扩展架构**：采用 **14 模块编译期 DAG**（6 个核心层 + 8 个物理零耦合内置插件），配套独立 0 SwiftPM 依赖的 App Sandbox 子进程 `WeaveJSCWorker`、`ExtensionKit` 双向 JSON-Data XPC、受控 `PluginNetworkGateway`（默认零联网）及 Ed25519 离线签名插件目录。
- **无障碍与设计一致性**：内置 213 枚代码驱动动态青玉图标（`JadeIcon`），支持浅色/深色 × 标准/增强对比度四象限色彩解析，并完整适配「降低透明度（Reduce Transparency）」与「减少动态效果（Reduce Motion）」，全程使用 `Localizable` 分域多表支持简体中文与英文。

---

## 系统要求与获取方式

### 运行环境
- **操作系统**：macOS 26.0 及以上（Universal Binary，原生支持 Apple Silicon `arm64` 与 Intel `x86_64`）
- **开发构建**：macOS 26.0+、Xcode 26+（支持 Swift 6）、Python 3（仅使用标准库）

### 安装与首次启动（社区直发版）
1. 前往 [GitHub Releases](https://github.com/primordialweave/WeavePivot/releases) 下载 `WeavePivot-universal.dmg`（或带版本号的 `WeavePivot-vX.Y.Z-universal.dmg`），并对照 `SHA256SUMS.txt` 校验文件完整性。
2. 打开镜像并将 `WeavePivot.app` 拖入 `/Applications/`。
3. 社区直发包当前采用 Ad-hoc + Hardened Runtime 签名（未接入 Apple Developer ID 公证，详见 `ADR-008` 与 [RELEASE_DISTRIBUTION.md](docs/engineering/RELEASE_DISTRIBUTION.md)）。首次启动若触发 macOS Gatekeeper 提示，可在 **系统设置 → 隐私与安全性 → 安全性 → 仍要打开** 放行，或在核对校验和后执行：
   ```bash
   xattr -dr com.apple.quarantine /Applications/WeavePivot.app
   ```
4. **隐私与卸载**：应用默认 100% 本地离线运行，不安装后台守护进程，不自动注入登录项。卸载时退出应用并删除 `/Applications/WeavePivot.app`；如需清除本地数据库与受管缓存，可手动删除 `~/Library/Application Support/WeavePivot/`（绝不影响外部用户原始文件）。

---

## 从源码构建与验证

全仓构建、规范门禁、测试、打包与体量治理均由统一入口 [scripts/wp.py](scripts/wp.py)（100% Python 3 标准库，零外部依赖）驱动。详细协作规范与 CI/CD 发版流程请参阅 [研发工作流、工程门禁与自动发版手册](docs/engineering/GITHUB_WORKFLOW.md)。

```bash
# 1. 安装受管 Git pre-commit 钩子（40 条全栈规范静态门禁 + 自测）
python3 scripts/wp.py hooks --install

# 2. 日常开发快循环（40 条门禁 + 自测 + SwiftPM 14 模块增量编译 + 无头 swift test）
python3 scripts/wp.py verify --quick

# 3. 提 PR 前全量验收（清理编译 0 警告 + 595 项隔离 XCTest + 74 项原生冒烟 + 体量预算审计）
python3 scripts/wp.py verify --full --smoke-trials 1
python3 scripts/wp.py size-audit --strict

# 4. 本地构建可运行 App（自动发现本地代码签名证书稳定 TCC 并同步 LaunchServices）
python3 scripts/wp.py build-local

# 5. 构建 Universal (arm64 + x86_64) Hardened Runtime 分发包（DMG / ZIP / SHA256SUMS / latest.json）
python3 scripts/wp.py package --dmg --zip --stable-alias

# 6. 按需专项：覆盖率 / TSan 并发检测 / 版本管理 / 安全清理缓存
python3 scripts/wp.py verify --full --test-plan coverage
python3 scripts/wp.py verify --full --test-plan tsan
python3 scripts/wp.py version
python3 scripts/wp.py clean --dry-run
```

---

## 工程架构概览

```text
WeavePivot/
├── Package.swift                 # 14 模块单向编译期 DAG（6 核心 + 8 物理隔离插件）+ WeaveCoreTests
├── WeavePivot.xcodeproj/         # Xcode 16+ 同步目录工程（App / Tests / WeaveJSCWorker 三目标）
├── WeavePivot/
│   ├── App/                      # 组合根、设置壳层、AppIntents 与冒烟测试底座
│   ├── WeavePluginKit/           # L0 纯 Foundation 插件契约与领域模型（零 UI 依赖）
│   ├── WeaveKernel/              # L1 微内核（织岛舞台、注册中心、受控网关、安全/热键、SQLite FTS5、织流引擎）
│   ├── WeaveServices/            # L2a 平台基础设施适配层（剪贴板、截图、OCR、SafeZip、加密备份、离线检索）
│   ├── DesignSystem/             # L2b 液态青玉设计系统（JadePalette、五层表面、Metal 着色器、213 动态图标）
│   ├── Plugins/                  # 8 个物理隔离内置插件（Desk / Clipboard / Capture / Flow / ArchiveConvert / QuickNote / Calendar / MediaControl）
│   ├── WeaveJSCWorker/           # 独立 App Sandbox 进程外 JavaScriptCore 执行器（0 SwiftPM 依赖）
│   └── Resources/                # 5 份分域 .xcstrings（2,322 词条）、HEIC 背景资产与 Brand V3 AppIcon
├── Tests/
│   ├── Core/                     # 无头核心单测（swift test ~1.5s，47 项）
│   └── Unit/                     # 隔离模块/集成/并发/安全/规范单测（与 Core 合计 36 套件 / 595 项）
├── scripts/                      # 统一 Python 3 工程 CLI（wp.py / wp_lib / 40 条门禁 / 插件签名工具）
├── design/                       # Brand V3 品牌资产源、manifest.csv 与交互原型
└── docs/                         # 决策基准（ADR-001~028）、产品、设计、工程、架构治理与实测报告
```

---

## 产品演进路线图

| 阶段 | 定位 | 核心范围 | 当前状态 |
| --- | --- | --- | --- |
| **V0.1（MVP）** | 核心闭环 | 织岛六态与金纬悬带、剪贴板中枢（多表示/隐私过滤/OCR/粘贴栈）、区域截图与贴屏、织台暂存与无损跨应用拖放 | 已完成代码实现与自动化验收；实机矩阵收口中 |
| **V0.2** | 效率扩展 | 面向用户的织流预设工作流、安全 ZIP 预览解压、非破坏图片转换与场景织席 | 核心能力已落地；`DOCK-01` 按条件门禁暂不接入 |
| **V0.3** | 可配置编排 | 串行工作流编排器（静态类型链校验、单步超时、断点续跑与脱敏历史） | 核心能力已落地 |
| **V1.0 / V1.x** | 旗舰成熟与生态 | 大库性能优化、全面无障碍认证、Developer ID 公证分发与外部扩展生态（`EXT-01`） | 工程与社区直发流水线已就绪；公证与实机矩阵待执行 |

---

## 自动化验证基线与诚实边界

**最近验证环境**：`Mac16,8`（Apple M4 Pro）· `macOS 27.2.1` · `Xcode 27.2` · `Swift 6.4.2`（2026-12-07）

| 验证维度 | 执行结果 |
| --- | --- |
| 40 条全栈工程规范门禁 & CLI 自测 | **通过**（`0` 违规，覆盖 324 份 Swift 文件、5 份 `.xcstrings`、`Package.swift` 与 `project.pbxproj`；`wp.py --self-test` 10/10） |
| 仓库规模与体量审计（`wp.py size-audit --strict`） | **通过**（`0` 越界；`Assets.xcassets = 3.74 MiB`，5 表 2,322 双语词条均衡） |
| 14 模块 SwiftPM DAG & 无头单测 | **通过**（Debug & Release `0` 警告；`WeaveCoreTests` `47 / 47`） |
| 隔离单元测试（`WeavePivot.xctestplan`） | **通过**（36 套件、`595 / 595` 通过，`0` 警告） |
| 原生冒烟自检 & 负向对照 | **通过**（`WeavePivot --smoke` `74 / 74`；`--negative-control` 正常返回退出码 `1`） |
| Universal Release 打包与安全验签 | **通过**（`arm64 + x86_64`，`minos 26.0`，Hardened Runtime + `WeaveJSCWorker` App Sandbox，`codesign --verify --deep --strict` 通过，`DMG = 42.5 MiB`） |

**当前明确未执行项（Not Run）**：
- Apple Developer ID 签名、Apple 公证（Notarization）与 `spctl` 装订验收；
- Intel（`x86_64`）与 `macOS 26.0` 物理真机矩阵实测；
- 开启系统级无障碍开关下的完整人工 VoiceOver 朗读走查与 Instruments GUI 长时间剖析；
- `DOCK-01`（窗口预览辅助）与 V1.x 外部扩展生态（`EXT-01`）。

---

## 文档导航

| 类别 | 核心文档 |
| --- | --- |
| **架构决策与治理** | [架构决策基准 ADR-001～028](docs/decisions/DECISIONS.md) · [架构治理总览](docs/architecture/00-architecture-overview.md) · [AI 协作研发契约](AGENTS.md) · [工程交接台账](HANDOFF.MD) |
| **研发与发布工程** | [研发工作流、门禁与自动发版手册](docs/engineering/GITHUB_WORKFLOW.md) · [仓库目录与模块边界契约](docs/engineering/REPOSITORY_STRUCTURE.md) · [系统技术架构](docs/engineering/ARCHITECTURE.md) · [微内核插件架构](docs/engineering/PLUGIN_ARCHITECTURE.md) · [Release 打包与公证指南](docs/engineering/RELEASE_DISTRIBUTION.md) |
| **产品与交互规范** | [产品愿景](docs/product/PRODUCT_VISION.md) · [功能矩阵](docs/product/FEATURE_MATRIX.md) · [产品需求规格（PRD）](docs/product/PRD.md) · [全局交互规范](docs/design/INTERACTION_SPEC.md) · [织岛专项规格](docs/design/WEAVE_ISLAND_SPEC.md) |
| **设计系统与资产** | [液态青玉设计系统](docs/design/DESIGN_SYSTEM.md) · [青玉 UI 强制标准](docs/design/JADE_UI_STANDARD.md) · [动效与性能标准](docs/design/MOTION_STANDARD.md) · [Brand V3 资产库](design/README.md) |
| **测试计划与报告** | [综合测试计划](docs/engineering/TEST_PLAN.md) · [剪贴板真人实测报告](docs/testing/reports/2026-11-28/clipboard-manual/REPORT.md) · [织岛实机验收报告](docs/testing/reports/2026-11-28/island-manual/REPORT.md) · [M8 发布就绪报告](docs/testing/reports/2026-11-26/M8-V10-RELEASE-READINESS.md) |

---

## Contributing | 参与共建

欢迎通过 [GitHub Issues](https://github.com/primordialweave/WeavePivot/issues) 提交缺陷报告、功能建议与工程提案。提交 Pull Request 前，请阅读 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [CLA v1.0](CLA.md)，确保遵循本地优先隐私红线、公开 API 约束与工程质量门禁。

---

## License | 许可证

WeavePivot is an open-source software project. Covered first-party source code and technical documentation are licensed under the **[GNU General Public License v3.0 only](LICENSE)** (`GPL-3.0-only`), subject to separately licensed material.

Personal and commercial use, study, modification and redistribution (including paid distribution) are permitted under GPLv3. When conveying GPL-covered works, preserve applicable copyright and licensing notices, mark changes and comply with corresponding-source and copyleft requirements. See [NOTICE](NOTICE). Official brand identifiers and independently reserved artwork owned by Will are not granted under the GPL merely by association with the software; the separate policies do not restrict GPL rights.

织枢采用 **GPLv3 开源协议（仅第 3 版，`GPL-3.0-only`）**，允许个人与商业使用、学习、修改和分发合规版本（含收费分发）；对外分发时须按 GPL 保留必要版权与许可声明，标明修改并履行对应源码及传染性许可义务。Will（`willxue`）依法保留其拥有的织枢及原初织界官方品牌、Logo、独立角色与美术素材的权利；这些独立资产另行授权，不限制 GPL 代码的合法行使。

Original author / 原作者：**Will ([xuewill](https://github.com/xuewill))** · Primordial Weave（原初织界）

| Governance & Legal Policy / 许可与治理文件 | File |
| --- | --- |
| Software license and attribution / 软件许可与署名 | [LICENSE](LICENSE) · [NOTICE](NOTICE) · [COPYRIGHT](COPYRIGHT.md) |
| Brand and visual assets / 品牌与视觉资产 | [TRADEMARKS](TRADEMARKS.md) · [ASSET_LICENSE](ASSET_LICENSE.md) |
| Commercial licensing / 独立商业授权 | [COMMERCIAL_LICENSE](COMMERCIAL_LICENSE.md) |
| Contributions / 贡献规范与 CLA | [CONTRIBUTING](CONTRIBUTING.md) · [CLA](CLA.md) |
| Third-party notices / 第三方版权与许可声明 | [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES.md) |
