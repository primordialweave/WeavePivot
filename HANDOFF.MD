# 织枢 WeavePivot — 工程交接与关键踩坑台账（HANDOFF）

> **阅读契约**：每次开工前先读本滚动台账，再按 `AGENTS.md §2` 查阅权威规格。
> **完整历史归档（2026-11-17 ～ 2026-12-07 早期里程碑与逐轮细节）**：见 [docs/archive/HANDOFF-2026-11-17-to-2026-12-07.md](docs/archive/HANDOFF-2026-11-17-to-2026-12-07.md)（本滚动文件保持精炼，仅保留永久有效的核心踩坑与最近 3 轮交接）。

---

## 一、永久有效的高频踩坑速查（不可重复踩）

### 1. 织岛窗口与物理刘海（Notch / AppKit）
- **逻辑点（Points）铁律**：坐标一律使用逻辑点而非像素；必须同时校验 `auxiliaryTopLeftArea` 与 `auxiliaryTopRightArea` 才算真刘海；半点缺口边界（如 `663.5 pt`）须外框 `floor/ceil` 取整并在内部按精确浮点 `restingContentRect` 裁剪，防止单侧 `0.5pt` 黑边凸出。
- **定时器代次 & 进程退出码**：所有悬停/自动收起定时器携带递增 `generation` 令牌；不要把 `NSApp?.windows` 全部视作织岛面板（`NSStatusItem` 自身持窗口）；`--smoke` 严禁直接调 `NSApplication.terminate`（会绕过真实退出码）。
- **测试卫生（`TST-01` / `TST-02`）**：单测严禁触碰 `NSPasteboard.general`（必须使用 `NSPasteboard.withUniqueName()` + `releaseGlobally()`）；离屏 `NSWindow`/`NSPanel` 必须设 `isReleasedWhenClosed = false` 并用 `orderOut(nil)`，禁裸调 `.close()`。

### 2. 剪贴板、SQLite 与文件安全
- **多表示回退**：`NSPasteboard` 合成纯文本常返回 `nil` 或 0 字节 PNG，必须让原始 RTF/HTML 排在合成纯文本之前，且单表示失败时逐项回退而非丢弃整条剪贴项。
- **懒迁移清键前提**：`SettingsStore` / `PluginSettingsStore` 仅在 `.persistent` 原子写盘成功后才清理 `UserDefaults` 旧键，避免写盘失败丢配置或 JSON 被删后偏好回魂。
- **原文件非破坏性与 `O_NOFOLLOW`**：受管缓存仅操作目录 FD + `O_NOFOLLOW` + 硬链接数校验的 UUID 普通文件；任何删除/清空绝不触碰外部用户原件。

### 3. 安全脱敏（`LogRedactor`）与正则 ReDoS
- **诊断摘要零黑名单原则**：不要依赖黑名单正则清洗任意 `localizedDescription`，应采用零隐私确定性标识符与静态白名单（同时用 `safeErrorDomain` 阻断 `NSError.domain` 路径注入）。
- **PEM 与路径正则防回溯**：
  - 换行折叠前先处理完整与截断 PEM；外层 `*` 内相邻重叠空白必须拆成不相交字符类并用 possessive 量词（`*+` / `++`）；
  - RFC header 值必须显式负向前瞻阻止吞入后续 `-----BEGIN` / `-----END` marker，否则会产生 `O(N²)` 后缀重扫；
  - 负向后行断言必须与 `pathToken` 允许字符集严格互补；引号字符类必须同时排除开合双侧引号，并在 Swift 中用 `memchr`/`memmem` 原始 UTF-8 字节扫描做前置短路（规避 `BKD-11` 与 Unicode 归一化开销）；
  - 测试载荷字节数必须由代码计算，严禁目测估算。

### 4. Swift 6、青玉 UI 与工程构建
- **编译期警告即错误与 14 模块隔离**：`WeavePivot.xcodeproj/project.pbxproj` 已升级至 Xcode 16+ `objectVersion = 77`（`PBXFileSystemSynchronizedRootGroup` 同步目录，新增 `App/`、`StageHosts/`、`WeaveJSCWorker/` 或 `Tests/` 源文件无需手改 `project.pbxproj`），在 Debug & Release 开启 `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES`，并由 `PRJ-01` 强制校验 `Package.swift` **14 模块单向 DAG（6 核心层 + 8 物理隔离内置插件）** 与 Xcode Target 成员 100% 同步（`WeaveJSCWorker` 保持 0 SwiftPM 依赖，禁止兄弟插件互相依赖）。
- **Xcode Test Plans 分文件铁律**：不要把 `Default` / `Coverage` / `TSan` 写进同一个 `.xctestplan` 的 `configurations` 数组（否则 `xcodebuild test` / `⌘U` 会同时编译并串行跑全部 3 套变体含缓慢的 `Variant-TSan`）；必须拆分为独立文件（`WeavePivot.xctestplan` 默认 + `WeavePivot-Coverage.xctestplan` + `WeavePivot-TSan.xctestplan`），仅将默认计划在 `WeavePivot.xcscheme` 中标记 `default="YES"`，按需用 `--test-plan coverage|tsan` 切换。
- **插件模块边界与测试导入**：8 个内置插件（`Weave*Plugin`）均已升格为独立 SwiftPM 模块；仅 `App/` 8 文件组合根允许 `import Weave*Plugin`（`BKD-08`），面向宿主协调的插件方法须显式标 `public`；`Tests/Core` 由 `swift test`（~1s 无头运行）与 Xcode 共享，依赖 App/插件的测试放在 `Tests/Unit` 并显式 `@testable import Weave<Name>Plugin`。
- **无 Apple Developer 账号下的本地 TCC 与分发**：
  - 本地运行 Ad-hoc 签名（`-`）每次重编都会改变 CDHash 导致屏幕录制/辅助功能 TCC 重置；可在本地钥匙串创建免费自签名代码签名证书（名称含 `WeavePivot`，如 `WeavePivot Local`），`python3 scripts/wp.py build-local` 会自动发现并稳定签名且同步 LaunchServices 去重；
  - 社区直发打包统一用 `python3 scripts/wp.py package --dmg --zip`（Universal `arm64 + x86_64`、`minos 26.0`、Hardened Runtime、`WeaveJSCWorker` App Sandbox、零 `get-task-allow`、`SHA256SUMS.txt`、`latest.json`）；未来接回 Apple 开发者账号时仅需注入环境变量加 `--distribution`。
- **静态门禁工具性能**：`scripts/check-jade-ui-standard.py` 提供 `@functools.lru_cache` 单趟正则词法分析 `lex_swift_dual(source)`，被 `scripts/check-engineering-standards.py` 复用；新增 Swift 扫描规则时务必复用 `lex_swift_dual`，不要新增逐字符循环。

---

## 二、最新工程基线与近期交接记录

### 2026-12-07 · 工程化 Phase 3：14 模块编译期插件隔离、无头 `swift test`、Xcode 同步目录与分层 Test Plans

- **目标与改动范围**：
  1. **8 大内置插件升格独立 SwiftPM 目标（14 模块编译期 DAG）**：`Package.swift` 扩展至 6 核心层 + 8 物理隔离内置插件（`WeaveArchiveConvertPlugin` / `WeaveCalendarPlugin` / `WeaveCapturePlugin` / `WeaveClipboardPlugin` / `WeaveDeskPlugin` / `WeaveFlowPlugin` / `WeaveMediaControlPlugin` / `WeaveQuickNotePlugin`），`BKD-03` 零跨插件耦合由 Swift 6 编译器强制担保；显式提升 `App/` 8 文件组合根所需的宿主协调 API 为 `public`，并为 8 个组合根文件与 21 份 `Tests/Unit` 套件补全模块导入。
  2. **无头 `swift test` 核心测试目标**：将 6 份纯核心/设计系统/插件内核测试迁至 `Tests/Core/`（47 项测试）并注册 `WeaveCoreTests` `.testTarget`，`swift test` 约 1 秒内无 Xcode 运行，`wp.py verify --quick` 与 CI 自动接入。
  3. **Xcode 16+ 现代化工程与 3 套独立 Test Plans**：将 `WeavePivot.xcodeproj/project.pbxproj` 重构为 `objectVersion = 77`（体积由 171 KB 精简至 17 KB），采用 4 个 `PBXFileSystemSynchronizedRootGroup`（`App`、`StageHosts`、`WeaveJSCWorker`、`Tests`）与 2 个 `PBXFileSystemSynchronizedBuildFileExceptionSet`（`WeavePivotTests` 排除 `WeavePivotApp.swift`，`WeaveJSCWorker` 排除 `.entitlements`），全部 14 个本地 SwiftPM 产品链接入 `WeavePivot` 与 `WeavePivotTests`（`WeaveJSCWorker` 保持 0 SwiftPM 依赖）；新增 `WeavePivot.xctestplan`（默认）、`WeavePivot-Coverage.xctestplan`、`WeavePivot-TSan.xctestplan` 并接入 `WeavePivot.xcscheme` 与 `verify-app.py`/`wp.py verify --test-plan`。
  4. **门禁与工作流同步**：升级 `scripts/check-engineering-standards.py`（`PRJ-01` 支持 `PBXFileSystemSynchronizedRootGroup` 解析、14 产品同步及 `Package.swift` 兄弟插件依赖禁止，同步自测）、`scripts/verify-app.py`、`scripts/wp.py` 及 `.github/workflows/{ci,release}.yml`。

### 2026-12-07 · 工程化 Phase 2：GitHub 需求/PR 治理模板、Tag 自动发版流水线与版本号统一工具（`8e11f03`）

- **目标与改动范围**：
  1. **GitHub Issues / PR / Release Notes 治理模板**：新增 [.github/ISSUE_TEMPLATE/config.yml](.github/ISSUE_TEMPLATE/config.yml)、[feature_request.yml](.github/ISSUE_TEMPLATE/feature_request.yml)、[bug_report.yml](.github/ISSUE_TEMPLATE/bug_report.yml)、[engineering_task.yml](.github/ISSUE_TEMPLATE/engineering_task.yml)、[.github/pull_request_template.md](.github/pull_request_template.md) 与 [.github/release.yml](.github/release.yml)（按 PR 标签自动归类更新日志）。
  2. **Tag 驱动自动化发版流水线**：新增 [.github/workflows/release.yml](.github/workflows/release.yml)（支持 `vX.Y.Z` / `vX.Y.Z-rc.1` 推送触发与 `workflow_dispatch` 草稿演练），零第三方 Action 依赖（仅官方 `actions/*` 与内置 `gh` CLI），自动校验 Tag 与 `MARKETING_VERSION` 一致、执行 40 条门禁/SwiftPM/XCTest/Smoke、打包 Universal `.dmg`/`.zip` + 无版本稳定别名 + `SHA256SUMS.txt` + `latest.json` + 双语安装与 Gatekeeper 放行说明并发布 GitHub Release；同步为 [.github/workflows/ci.yml](.github/workflows/ci.yml) 收紧 `permissions: contents: read` 并加入版本一致性校验。
  3. **单真源版本管理工具与协作手册**：新增 [scripts/wp_lib/versioning.py](scripts/wp_lib/versioning.py) 与 `python3 scripts/wp.py version`（查看、统一更新 4 处 `project.pbxproj` 版本/构建号并执行 `plutil -lint`、校验发版 Tag），扩充 `scripts/wp_lib/packaging.py` 的 `render_release_notes_appendix` 与 `wp.py --self-test`（增至 9 组离线套件）；新增 [docs/engineering/GITHUB_WORKFLOW.md](docs/engineering/GITHUB_WORKFLOW.md) 并同步 `RELEASE_DISTRIBUTION.md` 与 `README.md`。
- **关键注意**：在 `project.pbxproj` 中 `MARKETING_VERSION` 与 `CURRENT_PROJECT_VERSION` 同时存在于 4 个 Target Build Configuration，发版前请始终用 `python3 scripts/wp.py version --set X.Y.Z --bump-build` 修改，不要手工改单处配置导致版本漂移。

### 2026-12-07 · 工程化 Phase 1：全仓 Python 统一 CLI、静态门禁 4.6× 提速与无开发者账号直发契约（`44a9434`）

- **目标与改动范围**：
  1. **脚本语言统一（100% Python 3 stdlib-only，0 新增第三方依赖）**：
     - 新增统一入口 [scripts/wp.py](scripts/wp.py) 与共享核心库 [scripts/wp_lib/](scripts/wp_lib/)（`bundle_verify.py` / `packaging.py` / `local_build.py` / `hooks.py` / `clean.py`），合并原分散在 `verify-app.py` / `build-local-app.sh` / `package-release.sh` 的重复验签、Mach-O `minos`、Entitlements 与 LaunchServices 清理逻辑；
     - 将 `.agents/skills/jade-icons/scripts/verify_jade_icons.sh` 完整移植为 [.agents/skills/jade-icons/scripts/verify_jade_icons.py](.agents/skills/jade-icons/scripts/verify_jade_icons.py)（全参数兼容，亦可通过 `python3 scripts/wp.py icons` 调用）；
     - 退役并删除 5 份旧 `.sh` 脚本（`verify-all.sh` / `build-local-app.sh` / `package-release.sh` / `install-git-hooks.sh` / `verify_jade_icons.sh`），重装 3 行受管 `.git/hooks/pre-commit`（调用 `python3 "$REPO_ROOT/scripts/wp.py" check --self-test`）；
     - 保留 `scripts/weave-plugin.py`、`scripts/verify-app.py`、`scripts/check-engineering-standards.py`、`scripts/check-jade-ui-standard.py` 兼容路径（`Tests/Unit/PluginPhase3XPCAndCatalogTests.swift` 直接引用 `scripts/weave-plugin.py`）。
  2. **静态门禁提速 4.6×**：`scripts/check-jade-ui-standard.py` + `scripts/check-engineering-standards.py` 改用单趟编译正则词法分析 + `lru_cache`（与 `HEAD` 295 份 Swift 文件逐字节等价，`mismatches=0`），全仓 40 条扫描从 **10.46s 降至 ~2.26s**；`wp.py verify --quick` 默认走 SwiftPM 增量快循环（`--full` / `--release` / `--clean` 仍执行全量清理零警告审计）。
  3. **编译期护栏与直发契约**：
     - `WeavePivot.xcodeproj/project.pbxproj` Debug & Release 开启 `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES`；
     - 修订 `docs/decisions/DECISIONS.md` `ADR-008` 与 `docs/engineering/RELEASE_DISTRIBUTION.md`，确立无 Apple Developer 账号阶段的社区直发基线（`.dmg` + `.zip` + `SHA256SUMS.txt` + `latest.json` + Hardened Runtime + `WeaveJSCWorker` 沙盒 + 首次运行放行指引），保留 Developer ID + Notarization 可选升级路径；
     - 新增 `python3 scripts/wp.py clean`（默认保留 `.build/WeavePivot.app` 防止误删已授 TCC 本地应用，支持 `--dry-run` / `--all`）；
     - 更新 `.github/workflows/ci.yml`（同步修正旧 `5-Module` 文案为 `6-Module`）、`AGENTS.md`、`README.md`、`.agents/skills/jade-icons/` 及 `docs/` 活动文档；归档 901 KB 历史 `HANDOFF.MD` 至 `docs/archive/HANDOFF-2026-11-17-to-2026-12-07.md`。
- **回滚方式**：`git checkout -- . && rm -rf scripts/wp.py scripts/wp_lib .agents/skills/jade-icons/scripts/verify_jade_icons.py docs/archive/HANDOFF-2026-11-17-to-2026-12-07.md`（若尚未提交），或提交后对对应 commit 执行 `git revert`。

---

### 2026-12-07 · 独立 QA 返修：截断 PEM header 跨 BEGIN/END 的剩余 P1 二次扫描（`11f53ee` / `ada3117`）

- **概要**：修复 `LogRedactor` 中 `X: -----BEGIN A-----\n` 与 `X:z-----BEGIN A-----\n` 重复序列跨越后续 PEM marker 导致的 `O(N²)` 扫描与诊断前缀被吞问题（`SecurityGuards.swift` + `Stage3BoundaryDiagnosticsTests.swift`）。
- **验证基线（Mac16,8 · Apple M4 Pro · macOS 27.2.1 · Xcode 27.2 · Swift 6.4.2）**：65,520 bytes 载荷由 `1111–1261 ms`（倍增比 `3.89–4.17`）降至 `4.77–5.01 ms`（倍增比 `1.94–2.04`）；全量 **595 / 595 XCTest**、**74 / 74 native smoke**、40 条工程门禁与 SwiftPM Debug/Release 全绿。详见归档文件尾部。
