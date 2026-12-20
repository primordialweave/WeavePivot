<p align="center">
  <img src="design/assets/branding/brand-weavepivot-mark-primary.png" width="128" height="128" alt="织枢 WeavePivot 标志">
</p>

<h1 align="center">织枢 WeavePivot</h1>

<p align="center">面向 macOS 26.0 及以上版本的原生桌面效率与素材流转工具。</p>

<p align="center">
  <strong>简体中文</strong> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/primordialweave/WeavePivot/releases/latest">下载发布版</a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="https://github.com/primordialweave/WeavePivot/actions/workflows/ci.yml">持续集成</a> ·
  <a href="docs/decisions/DECISIONS.md">架构决策</a> ·
  <a href="https://github.com/primordialweave/WeavePivot/issues">问题反馈</a>
</p>

## 概览

织枢 WeavePivot 由原初织界 Primordial Weave 开发，基于 Swift 6、SwiftUI 与 AppKit 原生构建，不依赖第三方运行时或外部软件包。应用围绕织岛、织台与织流三段工作流组织日常操作。用户从屏幕顶部唤出织岛采集或检索内容，在织台集中暂存与预览素材，并通过织流或本地工具箱完成批处理后拖入目标应用。全部核心功能默认在本机离线运行。

## 功能模块

| 模块 | 功能说明 |
| --- | --- |
| 织岛与金纬 | 织岛基于公开 `NSPanel` 与 `NSScreen` 顶部辅助区域贴合硬件刘海，在无刘海显示器上切换为顶部胶囊。金纬提供全局检索、快捷动作、近期素材取用、速记便签、本地日历与媒体播控。 |
| 剪贴板 | 剪贴板记录纯文本、富文本、图片、链接与文件引用，内置多表示回退与 SQLite FTS5 全文检索。用户可配置收藏分组、常用短语、粘贴队列、按应用过滤、暂停记录、仅内存模式、雾隐护盾及 `AES-256-GCM` 加密的 `.weaveclip` 备份。 |
| 屏幕采集 | 屏幕采集默认通过 `⇧⌘6` 启动区域截图，并提供窗口采集、滚动长图拼接与 `MP4` 或 `GIF` 屏幕录制。内置工具提供本机 Vision OCR 识别、非破坏性标注、敏感信息脱敏与桌面贴屏。 |
| 织台 | 织台以网格或列表视图暂存和整理文本、图片、链接与文件引用，通过 `NSItemProvider` 执行跨应用拖放。织台严格隔离应用受管缓存与用户外部原件，移除条目或清空织台不会删除外部文件。 |
| 织流与工具箱 | 织流运行预设或自定义串行工作流，包含端口静态类型检查、单步超时控制、失败重试与执行记录。本地工具箱提供基于 `zlib` 的防路径穿越 ZIP 预览解压、`ImageIO` 图像格式转换与开发辅助工具。 |
| 敛星与知微 | 敛星（`builtin.menubar`）提供系统菜单栏整理、织岛收纳舱与逐应用开关治理；知微（`builtin.zhiwei`）在织岛呈现系统音量/亮度/键盘背光 HUD、电池与蓝牙耳机分耳电量、真实下载进度追踪、专注番茄钟及 AI Coding Agent 本地审批协同。 |

界面采用液态青玉设计体系，内置 242 枚代码绘制图标与 10 份分域多语言词条表，覆盖 2,996 个中英文词条。视觉与动效遵循 macOS 浅色与深色外观、「减少动态效果」、「降低透明度」与「增加对比度」系统设置，规范细节见 [设计系统文档](docs/design/DESIGN_SYSTEM.md)。

## 系统要求与安装

运行环境要求 macOS 26.0 或更高版本。支持通过 Homebrew Cask 安装，或手动下载 DMG 镜像（提供通用版、Apple 芯片版 `arm64` 和 Intel 芯片版 `x86_64`）。

### 通过 Homebrew 安装（推荐）

```bash
brew tap primordialweave/tap
brew install --cask weavepivot
```

或一条命令直接安装：

```bash
brew install --cask primordialweave/tap/weavepivot
```

升级与卸载：

```bash
brew upgrade --cask weavepivot
brew uninstall --cask weavepivot          # 仅移除应用，保留本地历史与设置
brew uninstall --cask --zap weavepivot    # 同时清理本地历史、缓存与偏好（绝不触碰外部原文件）
```

### 手动下载 DMG 安装

1. 下载适合芯片的 DMG 及 `SHA256SUMS.txt`。不确定芯片类型时可用通用版。 [GitHub Releases](https://github.com/primordialweave/WeavePivot/releases/latest)
2. 在终端核对安装镜像的 SHA-256 摘要，确认与 `SHA256SUMS.txt` 中的同名记录一致：

```bash
shasum -a 256 WeavePivot-universal.dmg
```

3. 打开磁盘镜像，将 `WeavePivot.app` 拖入 `/Applications` 目录。

### 首次运行说明（Gatekeeper 放行）

当前社区直发版本采用 Ad-hoc 代码签名并启用 Hardened Runtime，尚未完成 Apple Developer ID 公证。无论通过 Homebrew 还是 DMG 安装，macOS Gatekeeper 可能拦截未公证构建的首次启动。核对哈希无误后，可在系统设置的「隐私与安全性」页面允许运行，或在终端移除下载隔离扩展属性：

```bash
xattr -dr com.apple.quarantine /Applications/WeavePivot.app
```

在「设置 → 关于 → 检查更新」中可以查看新版说明和下载安装包。「设置 → 通用 → 自动检查更新」可开启新版提醒，默认关闭。社区版下载后在 Finder 完成安装，Homebrew 用户可直接运行 `brew upgrade --cask weavepivot`。 [发布与分发指南](docs/engineering/RELEASE_DISTRIBUTION.md)

## 隐私、权限与本地数据

- 本地剪贴板记录、屏幕截图、OCR 识别与工作流任务均在本机处理。应用不安装后台常驻守护进程，不写入自动登录项，也不集成遥测组件。
- 应用仅在用户触发对应功能时按需申请屏幕录制与辅助功能等 macOS 系统权限。
- 外部插件默认无网络访问权限。宿主网关仅在插件获得单独授权后代理转发网络请求，相关约束见 [架构决策记录](docs/decisions/DECISIONS.md)。
- 应用将本地 SQLite 数据库、配置文件与受管缓存存储在 `~/Library/Application Support/WeavePivot/`。退出应用并删除 `/Applications/WeavePivot.app` 即可移除程序本体；删除上述支持目录即可清除本地历史与缓存数据。

## 源码构建与验证

本地编译需要 macOS 26.0 及以上版本、Xcode 26 及以上版本、Swift 6 与 Python 3 标准库。仓库工程脚本统一收敛在 [scripts/wp.py](scripts/wp.py) 中。

克隆仓库并构建本地可运行版本，产物位于 `.build/WeavePivot.app`：

```bash
git clone https://github.com/primordialweave/WeavePivot.git
cd WeavePivot
python3 scripts/wp.py build-local
```

运行静态工程规范门禁与 SwiftPM 核心单元测试：

```bash
python3 scripts/wp.py verify --quick
```

运行全量原生 XCTest 套件、应用级冒烟自检与仓库体积审计：

```bash
python3 scripts/wp.py verify --full --smoke-trials 1
python3 scripts/wp.py size-audit --strict
```

构建三种 DMG、通用 ZIP 和 SHA-256 校验清单。

```bash
python3 scripts/wp.py package --dmg --zip --stable-alias
```

## 工程架构

`Package.swift` 定义了 16 个模块组成的单向无环依赖图，包含 6 个核心层模块与 10 个相互隔离的内置插件模块（另含 3 个独立 ObjC Helper Target），所有编译配置均启用警告即错误。核心层由 `WeavePluginKit`、`WeaveKernelCore`、`WeaveServices`、`WeaveDesignSystem`、`WeaveFlowEngine` 与 `WeaveMediaUI` 构成，内置插件之间禁止直接互相引用。

Xcode 工程划分三个构建目标：主应用 `WeavePivot`、测试目标 `WeavePivotTests`，以及在独立 App Sandbox 子进程中执行 JavaScriptCore 扩展代码的 `WeaveJSCWorker`。目录职责与协作流程详见 [仓库目录契约](docs/engineering/REPOSITORY_STRUCTURE.md)、[系统技术架构](docs/engineering/ARCHITECTURE.md)、[微内核插件架构](docs/engineering/PLUGIN_ARCHITECTURE.md) 与 [研发工作流手册](docs/engineering/GITHUB_WORKFLOW.md)。

## 验证基线

`main` 分支在 GitHub 托管的 macOS 26 运行器上通过了静态工程规范检查（当前仓库已升级至 49 条规则）、SwiftPM 核心单元测试、原生 XCTest 用例、原生冒烟检查，以及 Universal Release 双架构编译、代码签名与 `WeaveJSCWorker` 沙盒权限校验。历史流水线日志见 [GitHub Actions 验证记录](https://github.com/primordialweave/WeavePivot/actions/runs/48044685349)，测试覆盖范围见 [综合测试计划](docs/engineering/TEST_PLAN.md)。

以下验证项当前尚未执行：Apple Developer ID 签名与 Apple 公证装订、Intel `x86_64` 物理真机测试，以及开启系统级辅助功能后的完整人工 VoiceOver 走查。

## 版本路线图

| 版本 | 交付范围 |
| --- | --- |
| V0.1 | 完成织岛、金纬、剪贴板历史、区域截图、织台暂存与跨应用拖放闭环。 |
| V0.2 | 提供面向用户的织流预设、防路径穿越 ZIP 预览解压、非破坏性图片格式转换、菜单栏整理与工作区场景织席。 |
| V0.3 | 提供可配置串行工作流编排器、静态端口类型检查、单步超时控制、失败重试、液态青玉控制中心、日蚀主题切换、120 Hz 流体动效 V3.3 与 DMG 安装体验升级。当前发布基线版本为 `0.3.0`。 |
| V1.0+ | 推进大样本集性能优化、完整人工无障碍验收、Apple Developer ID 公证分发与外部插件生态。 |

各功能点的版本归属与验收状态见 [功能矩阵](docs/product/FEATURE_MATRIX.md)。

## 文档索引与参与贡献

| 类别 | 文档入口 |
| --- | --- |
| 产品与需求 | [产品愿景](docs/product/PRODUCT_VISION.md) · [功能矩阵](docs/product/FEATURE_MATRIX.md) · [产品需求规格](docs/product/PRD.md) |
| 设计与交互 | [液态青玉设计系统](docs/design/DESIGN_SYSTEM.md) · [青玉 UI 标准](docs/design/JADE_UI_STANDARD.md) · [术语表与用语标准](docs/design/TERMINOLOGY_STANDARD.md) · [东方美学专名辞典](docs/design/EASTERN_TERMINOLOGY.md) · [全局交互规范](docs/design/INTERACTION_SPEC.md) · [织岛专项规格](docs/design/WEAVE_ISLAND_SPEC.md) · [品牌视觉资产](design/README.md) |
| 架构与工程 | [架构决策基准](docs/decisions/DECISIONS.md) · [系统技术架构](docs/engineering/ARCHITECTURE.md) · [微内核插件架构](docs/engineering/PLUGIN_ARCHITECTURE.md) · [研发工作流手册](docs/engineering/GITHUB_WORKFLOW.md) · [发布与分发指南](docs/engineering/RELEASE_DISTRIBUTION.md) |

欢迎通过 [GitHub Issues](https://github.com/primordialweave/WeavePivot/issues) 提交缺陷报告、需求建议或技术提案。提交 Pull Request 前请先阅读 [贡献指南](CONTRIBUTING.md) 并签署 [贡献者许可协议](CLA.md)。

## 开源许可与品牌治理

本仓库受 GPL 覆盖的第一方源代码与技术文档采用 GNU 通用公共许可证第 3 版授权，仅限第 3 版，SPDX 标识符为 `GPL-3.0-only`。该许可证允许个人及商业使用、研究、修改与再分发，包括有偿分发。分发受 GPL 覆盖的作品时，分发者须保留适用的版权与免责声明，标明修改记录，并履行对应源码提供与同许可证延续义务。完整条款见 [LICENSE](LICENSE)、[NOTICE](NOTICE) 与 [著作权说明](COPYRIGHT.md)。

织枢 WeavePivot 与原初织界 Primordial Weave 的名称标识、官方图标及受保留的独立美术资产不随软件许可证自动授权，由权利人按独立条款管理。非官方衍生构建在分发前应替换受保留的品牌与装饰资产，具体替换目录与权利边界见 [商标与标识政策](TRADEMARKS.md)、[视觉资产授权](ASSET_LICENSE.md)、[独立商业授权](COMMERCIAL_LICENSE.md) 与 [第三方声明](THIRD_PARTY_NOTICES.md)。

本项目原作者为原初织界 Primordial Weave 的 Will，GitHub 账号为 [xuewill](https://github.com/xuewill)。
