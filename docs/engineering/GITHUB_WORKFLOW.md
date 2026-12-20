# 织枢 WeavePivot — 研发工作流、工程门禁与自动发版手册

> **适用仓库**：`https://github.com/primordialweave/WeavePivot`
>
> **覆盖范围**：日常开发、分层本地验证、规模与资产治理、开源合规（GPL-3.0-only & CLA v1.0）、GitHub Issue / PR 协作、Tag 自动发版与官网直连对接。
>
> **分发基准**：遵循 `ADR-008`（默认无 Apple Developer 账号社区直发，GitHub Releases + 官网永久直链；保留 Developer ID + Notarization 无缝升级接口，详见 [RELEASE_DISTRIBUTION.md](RELEASE_DISTRIBUTION.md)）。

---

## 1. 端到端研发工作流总览

```text
GitHub Issue ──▶ 语义分支 (feat/ fix/ chore/) + 更新 CHANGELOG.md [Unreleased] ──▶ 本地快循环 (wp.py verify --quick)
                                                        │
                                                        ▼
PR 评审 + CI 全绿 ◀── 全量本地验收 (wp.py verify --full + wp.py changelog + size-audit --strict)
       │
       ▼ (Squash & Merge 至 main，外部贡献须完成 CLA v1.0 核验)
归档 CHANGELOG.md [X.Y.Z] + wp.py version --set X.Y.Z --bump-build ──▶ 推送 SemVer Tag (vX.Y.Z / vX.Y.Z-rc.1)
                                                        │
                                                        ▼
.github/workflows/release.yml (Preflight → Build/Test/Smoke → Three DMGs and Universal ZIP → GitHub Release → Homebrew Tap)
                                                        │
                                                        ▼
官网固定直链 (/releases/latest/download/WeavePivot-universal.dmg & latest.json)
```

---

## 2. 统一工程 CLI 速查（`scripts/wp.py`）

全仓自动化工具已统一收敛为 **零第三方依赖 Python 3 标准库 CLI**（`scripts/wp.py` + `scripts/wp_lib/`）：

| 命令 | 核心职责 | 典型使用时机 |
| --- | --- | --- |
| `python3 scripts/wp.py check --self-test` | 执行 49 条全栈工程规范静态门禁（含自测，~2.3s） | pre-commit 钩子、每次提交前 |
| `python3 scripts/wp.py verify --quick` | 49 条门禁 + 自测 + SwiftPM 16 模块增量编译（含 3 个 ObjC Helper，0 警告）+ 无头 `swift test`（140 项） | 日常编码快速反馈循环 |
| `python3 scripts/wp.py verify --full --smoke-trials 1` | 清理编译 16 模块 Debug/Release + `swift test` + Xcode 隔离单测（61 套件 / 977 项）+ 原生 `--smoke` + `--negative-control` | 提 PR 前与重构收口 |
| `python3 scripts/wp.py verify --release` | `--full` 全套 + Universal（`arm64 + x86_64`）Hardened Runtime 与 `WeaveJSCWorker` App Sandbox 验签 | 发版前最终演练 |
| `python3 scripts/wp.py verify --full --test-plan coverage\|tsan` | 切换运行代码覆盖率或 Thread Sanitizer 并发检测计划 | 并发改动 / 里程碑覆盖率审计 |
| `python3 scripts/wp.py build-local` | 构建本地 Release `.build/WeavePivot.app`、自动发现本地代码签名证书稳定 TCC 并同步 LaunchServices | 真机手工交互验证（加 `--arch host` 单架构加速） |
| `python3 scripts/wp.py package --dmg --zip --stable-alias` | 打包通用、Apple 芯片和 Intel 芯片三个 DMG，以及通用 ZIP、ZIP 固定别名、校验清单和发版说明 | 本地发版演练 / Release CI（加 `--distribution` 切换 Developer ID 公证） |
| `python3 scripts/wp.py homebrew --manifest <latest.json> --validate` | 由 `latest.json` 生成并校验 `Casks/weavepivot.rb`（自动选择分架构 `arm64`/`x86_64` 或回退 `universal` DMG） | 本地核验 Homebrew Cask / Release CI 自动同步 `primordialweave/homebrew-tap` |
| `python3 scripts/wp.py changelog [--require-version vX.Y.Z \| --extract vX.Y.Z]` | 校验根目录 `CHANGELOG.md` 满足 Keep a Changelog 1.1.0 与中英双语规范，或提取指定版本发版说明 | 每次改动后、CI 门禁与发版前核验 |
| `python3 scripts/wp.py version [--set X.Y.Z --bump-build \| --check-tag vX.Y.Z]` | 单真源查看、统一更新 4 处 `project.pbxproj` 版本/构建号并执行 `plutil -lint`、校验 Tag 一致性 | 准备发版与 CI Preflight |
| `python3 scripts/wp.py size-audit --strict` | 审计源码/测试单文件行数、10 份 `.xcstrings` 均衡、`Assets.xcassets` 体积与 HEIC 规范、`poc/` 缓存 | 提 PR 前与阶段体量治理 |
| `python3 scripts/wp.py icons --changed` | 校验修改过的液态青玉动态图标几何与居中（透传 `verify_jade_icons.py`） | 新增/修改 `JadeIconName` 图标时 |
| `python3 scripts/wp.py plugin --self-test` | 外部插件脚手架、Ed25519 目录签名与 SHA-256 核验（透传 `weave-plugin.py`） | 插件体系开发与回归 |
| `python3 scripts/wp.py hooks --install` | 安装 3 行受管 `.git/hooks/pre-commit` 钩子 | 首次克隆仓库初始化 |
| `python3 scripts/wp.py clean [--dry-run \| --poc-only \| --all]` | 安全回收 `.build/` 缓存与 `poc/*/.build`（默认保留 `.build/WeavePivot.app` 防止丢失本地 TCC 授权） | 磁盘空间回收 |

---

## 3. 日常开发、本地真机调试与门禁规范

### 3.1 首次初始化环境
```bash
python3 scripts/wp.py hooks --install
python3 scripts/wp.py verify --quick
```

### 3.2 本地稳定 TCC 权限调试（无 Apple Developer 账号）
- 直接使用 Ad-hoc（`-`）重编会改变二进制 CDHash，导致 macOS「屏幕录制 / 辅助功能」TCC 权限在每次重编后重置。
- 可在「钥匙串访问」创建本地免费自签名代码签名证书（名称包含 `WeavePivot`，如 `WeavePivot Local`），随后运行：
  ```bash
  python3 scripts/wp.py build-local --arch host
  ```
- 脚本将自动发现该证书签名并刷新 LaunchServices 注册，避免旧副本干扰。

### 3.3 模块隔离、同步目录与规模治理红线
1. **16 模块编译期 DAG（`Package.swift`）**：6 个核心层模块 + 10 个物理隔离内置插件模块（另含 3 个独立 ObjC Helper Target），兄弟插件间 `BKD-03 = 0` 由 Swift 6 编译器与静态门禁双重担保；仅 `App/` 8 个组合根文件允许装配内置插件（`BKD-08`）；`WeaveJSCWorker` 维持 0 SwiftPM 依赖。
2. **Xcode 16+ 同步目录（`objectVersion = 77`）**：`App/`、`StageHosts/`、`WeaveJSCWorker/` 与 `Tests/` 已采用 `PBXFileSystemSynchronizedRootGroup`，日常新增或拆分 Swift 文件无需手改 `project.pbxproj`；新增 `WeavePivot/Resources/*.xcstrings` 分表时须在 `WeavePivot` Target 的 `PBXResourcesBuildPhase` 注册（由 `PRJ-01` 自动机检）。
3. **三套独立 Xcode Test Plans**：
   - `WeavePivot.xctestplan`（默认，快速运行全部 61 套件 / 977 项隔离单测）；
   - `WeavePivot-Coverage.xctestplan`（按需启用 `--test-plan coverage`）；
   - `WeavePivot-TSan.xctestplan`（按需启用 `--test-plan tsan`）。
4. **体量与资产预算（`wp.py size-audit --strict`）**：
   - 非白名单生产 Swift 单文件 **≤ 1,500 行**，单测 Swift 单文件 **≤ 2,000 行**（大单测通过同目录 `extension <XCTestCase>` 拆分）；
   - 双语词条按 `ShellL10n.tableName(for:)` 路由拆分为 10 份 `.xcstrings`（`Localizable` / `Settings` / `Plugins` / `Toolbox` / `Gallery` / `Flow` / `Zhiwei` / `Media` / `Calendar` / `InfoPlist`，合计 `2,996` keys），单表 **≤ 12,000 行**且跨表 0 重复键；
   - `Assets.xcassets/` 源目录总预算 **≤ 5 MiB**，不透明 `bg-*.imageset` 背景图须采用 macOS 26 原生 `HEIC (q=90)`（`sips -s format heic -s formatOptions 90`）；
   - `poc/` 源码作为历史证据保留，其本地构建产物定期用 `python3 scripts/wp.py clean --poc-only` 清理。
5. **动态图标变更门禁（`JUI-15`）**：新增或修改 `JadeIconName` 时必须同步通过：
   ```bash
   python3 scripts/wp.py icons --changed
   python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --check
   ```

---

## 4. GitHub Issues、PR 协作与开源合规

### 4.1 结构化 Issue 模板与里程碑
仓库在 `.github/ISSUE_TEMPLATE/` 配置了 3 套表单并关闭空白 Issue：

| 表单 | 触发场景 | 自动标签 | 关键信息 |
| --- | --- | --- | --- |
| `feature_request.yml` | 新功能 / 交互改进 | `enhancement`, `triage` | 所属模块、目标里程碑（V0.1–V1.0）、验收标准、隐私/公开 API 红线自查 |
| `bug_report.yml` | 缺陷 / 崩溃 / 性能回退 | `bug`, `triage` | 版本号、macOS 版本、芯片架构、刘海/多屏形态、复现步骤、脱敏日志 |
| `engineering_task.yml` | 工具链 / 重构 / 技术债 | `chore` | 影响范围、门禁与文档完成标准 |

建议在仓库中建立 `V0.1`、`V0.2`、`V0.3`、`V1.0` 与 `Backlog` 里程碑，并为 PR 打上 `.github/release.yml` 支持的分类标签（`feat` / `bug` / `perf` / `security` / `ui` / `docs` / `chore`），以在发版时自动归类更新日志。

### 4.2 分支、PR 与开源许可核查
1. **分支命名**：从 `main` 拉取语义化短分支（`feat/*`、`fix/*`、`perf/*`、`docs/*`、`chore/*`）。
2. **同步维护双语 `CHANGELOG.md` 并执行提交前全量自检**：
   - 任何面向用户或工程基线的改动，必须在根目录 [CHANGELOG.md](../../CHANGELOG.md) 的 `## [Unreleased]` 下按 Keep a Changelog 1.1.0 分类（`Added` / `Changed` / `Deprecated` / `Removed` / `Fixed` / `Security`）补充中英双语条目；
   ```bash
   python3 scripts/wp.py changelog
   python3 scripts/wp.py verify --full --smoke-trials 1
   python3 scripts/wp.py size-audit --strict
   ```
3. **开源许可与贡献核验（合入前必检）**：
   - 新增一方源码文件须包含版权声明与 `SPDX-License-Identifier: GPL-3.0-only`；严禁篡改第三方许可头；
   - 外部贡献者须在 PR 中明示接受 [CLA v1.0](../../CLA.md)（见 [CONTRIBUTING.md](../../CONTRIBUTING.md)）；
   - 涉及第三方依赖、字体或视觉素材时，须同步更新 [THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md) 与 `design/assets/manifest.csv`，并确保独立保留的品牌/美术素材可识别且可替换（见 [ASSET_LICENSE.md](../../ASSET_LICENSE.md)）。
4. **CI 与合并策略**：
   - `.github/workflows/ci.yml` 自动运行 `standards-and-tooling`（Ubuntu 快速失败：49 条门禁 + 版本一致性 + CLI 自测 + `size-audit`）与 `macos-build-and-test`（`macos-26`：16 模块 DAG + `swift test` + XCTest + Native Smoke + Universal Release）；
   - 建议开启 `main` 分支保护（禁止直接 push、要求两项 CI 检查全绿、采用 **Squash and merge** 维持线性历史）。

---

## 5. 一键发版流程（Tag 驱动自动构建与发布）

### 5.1 正式版与预发布版（Pre-release）发版步骤
1. 在 `main` 或发版准备分支定稿根目录 [CHANGELOG.md](../../CHANGELOG.md)：
   - 将 `## [Unreleased]` 下累积的中英双语变更归档至新版本标题 `## [X.Y.Z] - YYYY-MM-DD`（保留顶部干净的 `## [Unreleased]`），并更新文件底部的 `[unreleased]` 与 `[X.Y.Z]` GitHub `compare` 链接；
   - 统一更新 4 处 `project.pbxproj` 版本号与构建号（严禁手工只改单处配置），并校验 `CHANGELOG.md` 已包含目标版本：
   ```bash
   python3 scripts/wp.py version --set 0.4.0 --bump-build
   python3 scripts/wp.py changelog --require-version v0.4.0
   ```
2. 执行发版前终检（含双架构打包与体量审计）并合入 `main`：
   ```bash
   python3 scripts/wp.py verify --release --smoke-trials 1
   python3 scripts/wp.py size-audit --strict
   git commit -am "chore(release): prepare v0.4.0 release and changelog"
   ```
3. 在 `main` 最新提交上打 SemVer 附注 Tag 并推送：
   - **正式版**（会更新 `/releases/latest/` 固定下载直链）：
     ```bash
     git tag -a v0.4.0 -m "Release v0.4.0"
     git push origin v0.4.0
     ```
   - **预发布版**（如 `v0.4.0-rc.1` / `v0.4.0-beta.1`，自动标记 GitHub `Pre-release`，**不会**覆盖官网 `/releases/latest/`）：
     ```bash
     git tag -a v0.4.0-rc.1 -m "Pre-release v0.4.0-rc.1"
     git push origin v0.4.0-rc.1
     ```
4. `.github/workflows/release.yml` 自动执行：
   - **Preflight（Ubuntu）**：校验 Tag 与 `MARKETING_VERSION` 100% 一致 + `wp.py changelog --require-version` 校验 `CHANGELOG.md` 已定稿对应版本章节 + 49 条静态门禁 + CLI 自测（不匹配或漏写更新日志均秒级失败，零浪费 macOS Runner）；
   - **Build & Release（`macos-26`）**：SwiftPM 编译、XCTest 与原生 Smoke。使用 `wp.py package --dmg --zip --stable-alias` 一次构建通用应用，导出并校验三种 DMG、通用 ZIP 以及从 `CHANGELOG.md` 提取的 `RELEASE_CHANGELOG.md`。
   - **Publish（Ubuntu）**：确认架构、产物与校验清单匹配后，将 `CHANGELOG.md` 中该版本的详实中英双语更新日志置于安装校验附录之前，发布至 GitHub Release（同时直接供应用内「设置 → 关于 → 检查更新」展示）。
   - **Update Homebrew Tap（Ubuntu，仅正式非草稿版）**：从本次产物 `latest.json` 生成并校验 `Casks/weavepivot.rb`，在已配置 `HOMEBREW_TAP_TOKEN` 时自动提交推送至 `primordialweave/homebrew-tap`（未配置时发出 Warning 跳过，不阻断发版）。

### 5.2 手动发版演练（Draft Release）
在 GitHub → **Actions** → **WeavePivot Release** → **Run workflow** 中输入与当前 `MARKETING_VERSION` 匹配的 Tag，保持默认 `draft = true`，即可端到端演练构建、产物校验与草稿 Release 生成，确认无误后再公开。

---

## 6. GitHub Release 产物清单与官网直连对接

每次正式版发布后，GitHub Release 固定输出以下产物：

| 产物文件名 | 用途 |
| --- | --- |
| `WeavePivot-universal.dmg`（及 `.sha256`） | 适用于 Apple 或 Intel 芯片的安装镜像 |
| `WeavePivot-arm64.dmg`（及 `.sha256`） | Apple 芯片安装镜像 |
| `WeavePivot-x86_64.dmg`（及 `.sha256`） | Intel 芯片安装镜像 |
| `WeavePivot-vX.Y.Z-universal.zip`（及 `.sha256`） | 带版本号的压缩包 |
| `WeavePivot-universal.zip`（及 `.sha256`） | 无版本号稳定别名 |
| `SHA256SUMS.txt` | 全产物 SHA-256 校验总表 |
| `latest.json` | 官网前端静态版本元数据（版本号、发布时间、最低系统版本、架构、签名模式、体积、SHA-256、固定到当前 Tag 的下载链接） |

### 6.1 官网零改动下载直链
- **DMG 永久直链**：[通用版](https://github.com/primordialweave/WeavePivot/releases/latest/download/WeavePivot-universal.dmg)、[Apple 芯片版](https://github.com/primordialweave/WeavePivot/releases/latest/download/WeavePivot-arm64.dmg)、[Intel 芯片版](https://github.com/primordialweave/WeavePivot/releases/latest/download/WeavePivot-x86_64.dmg)
- **ZIP 永久直链**：`https://github.com/primordialweave/WeavePivot/releases/latest/download/WeavePivot-universal.zip`
- **最新元数据 JSON**：`https://github.com/primordialweave/WeavePivot/releases/latest/download/latest.json`
- **全部历史版本页**：`https://github.com/primordialweave/WeavePivot/releases`

### 6.2 官网前端动态读取版本号与 SHA-256
```js
const LATEST_JSON =
  "https://github.com/primordialweave/WeavePivot/releases/latest/download/latest.json";

async function hydrateDownloadSection() {
  const res = await fetch(LATEST_JSON, { cache: "no-cache" });
  if (!res.ok) return;
  const data = await res.json();
  const dmg = data.artifacts.find((item) => item.kind === "dmg" && item.architecture === "universal");
  // 字段：data.version, data.minMacOS ("26.0"), data.signingMode ("adhoc-hardened")
  // dmg.downloadUrl, dmg.sizeBytes, dmg.sha256
  console.log("Latest WeavePivot:", data.version, dmg?.sha256);
}
```

应用仅在用户主动检查更新，或开启通用设置中的「自动检查更新」后，才向官方 GitHub Releases 查询版本。自动检查默认关闭。详见 [发布与分发指南](RELEASE_DISTRIBUTION.md#4-应用内更新)。
