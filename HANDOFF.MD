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
- **多表 `.xcstrings` 与资产体积红线（Phase 4）**：
  - `WeavePivot/Resources/*.xcstrings` 已拆分为 5 份分域目录（`Localizable` / `Settings` / `Plugins` / `Toolbox` / `Gallery`），由 `ShellL10n.tableName(for:)` 按前缀 O(1) 路由并带哨兵回退 `Localizable`；新增 `.xcstrings` 表时务必同时在 `WeavePivot.xcodeproj/project.pbxproj` 的 `WeavePivot` `PBXResourcesBuildPhase` 注册（`PRJ-01` 已自动机检），测试代码统一经 `TestResourceCatalogLoader` 读取全量分表，禁止硬编码只读 `Localizable.xcstrings`。
  - `Assets.xcassets/bg-*.imageset` 不透明背景资产须使用 macOS 26 原生 `HEIC (q=90)`（`sips -s format heic -s formatOptions 90`），禁止塞回多 MB 未压缩 PNG；日常用 `python3 scripts/wp.py size-audit --strict` 巡检源码行数、分表均衡、`Assets.xcassets` 预算及 `poc/*/.build` 未追踪体积。
  - 将大单测类拆分为同目录 `extension <XCTestCase>` 时，跨文件共享的嵌套 helper / mock 类型须由 `private` 提升为模块 `internal`（注意含 `private final class` 形态），且不要把 `GeneralSettingsView.swift` 等拆分后的源文件路径写死为旧文件名。
- **静态门禁工具性能**：`scripts/check-jade-ui-standard.py` 提供 `@functools.lru_cache` 单趟正则词法分析 `lex_swift_dual(source)`，被 `scripts/check-engineering-standards.py` 复用；新增 Swift 扫描规则时务必复用 `lex_swift_dual`，不要新增逐字符循环。
- **Swift 6.3（CI `macos-26` / Xcode 26.6）vs Swift 6.4（本机 Xcode 27.2）并发隔离与类型推导差异**：本机 Swift 6.4 对 `@MainActor` 视图方法内传入 `Task` 与 `@escaping @MainActor () -> Void` 的泛型参数（如 `WritableKeyPath<UserSettings, Value>` 与 `Value`）推断更宽松，且类型检查超时预算更宽；但 GitHub Actions `macos-26`（Xcode 26.6 / Swift 6.3.3）会对未标注 `Sendable` 的泛型/KeyPath 报错，并对单表达式 `(range).map { ... }` 嵌套构造器/算术报 `unable to type-check this expression in reasonable time`。跨 `Task`/逃逸回调的泛型与 KeyPath 必须显式标 `Sendable`，长 `.map` 构造应拆分子表达式并标注闭包签名（可用 `OTHER_SWIFT_FLAGS='$(inherited) -Xfrontend -warn-long-expression-type-checking=150'` 提前自查）。
- **CI/验证构建性能与缓存踩坑**：
  - `xcodebuild test` 即使对非托管 `WeavePivotTests`（`TEST_HOST = ""`）也会向 `WeavePivot.app` 与 `WeaveJSCWorker` 注入 `testmanagerd` 临时权限；`scripts/verify-app.py` 必须**先**在纯 `xcodebuild build` 后完成 `codesign` / `verify_debug_bundle` / `--smoke` 验收，**再**复用同一 `AppDerivedData` 跑默认计划 XCTest（避免将 14 个 SwiftPM 模块从零编译两遍；下次 `--incremental` `xcodebuild build` 会自动将产物重新签回干净非测试权限）。
  - 不要在无头 `actions/cache` 的一次性云端 VM 上开启 `COMPILATION_CACHE_ENABLE_CACHING=YES`：实测会在 `AppDerivedData/CompilationCache.noindex` 额外写入 `~846 MiB` 冗余 CAS 副本，使 DerivedData 从 `~1.1 GiB` 膨胀到 `~2.0 GiB`；改用 `COMPILER_INDEX_STORE_ENABLE=NO`（省掉 64 MiB 索引 I/O）并直接缓存 `DerivedData/Build` + `ModuleCache.noindex` + `SDKExplicitPrecompiledModules`，且缓存 Key 必须包含 `xcodebuild -version` + `swift --version` 摘要以防 Runner 工具链升级导致 `.swiftmodule` 不兼容。

---

## 二、最新工程基线与近期交接记录

### 2026-12-08 · P0 CI/Release 构建速度纯软件优化（6 遍串行冷编 → 并行 + 去重 + 缓存 + 路径分流）

- **诊断基线**：`WeavePivot CI` 成功运行 `48029944461`（`macos-26` 3 vCPU）耗时 **33m 49s（2,029s）**，根因是单次运行把 14 个 SwiftPM 模块从头串行编译了 6 遍（SwiftPM Debug 135s + Release 275s + `AppDerivedData` 236s + 独立 `TestDerivedData` 重编 ~250s + Universal `arm64+x86_64` Release 672s），且 `codex/**` PR 双重触发。
- **改动清单**：
  1. [scripts/verify-app.py](scripts/verify-app.py)：调整为 `build` → 纯净签名/权限/`--smoke`/`--negative-control` → 默认计划复用 `AppDerivedData` 仅编译 `WeavePivotTests` 与运行 XCTest（`coverage`/`tsan` 仍保持独立 `TestDerivedData`），新增 `--derived-data`，启用 `COMPILER_INDEX_STORE_ENABLE=NO`，移除 `clean_derived_data` 后多余的 `xcodebuild clean`。
  2. [scripts/wp.py](scripts/wp.py) & [scripts/wp_lib/packaging.py](scripts/wp_lib/packaging.py)：`wp.py verify` 新增 `--skip-stage1` 与 `--debug-only`，并将 clean Release SwiftPM 隔离至 `spm-scratch-release` 以保持 `spm-scratch` 为精简 Debug 缓存；`packaging.py` 启用 `COMPILER_INDEX_STORE_ENABLE=NO` 并去除冗余 `clean` 动作。
  3. [.github/workflows/ci.yml](.github/workflows/ci.yml)：取消 `push.branches: ["codex/**"]` 双重触发；在 Ubuntu 阶段新增纯 `git diff` 路径分流（纯文档/元数据变更跳过 macOS Job，约 13s 完成）；将 macOS 拆分为并行 Job（`swiftpm-dag-and-core-tests` || `xcode-build-test-smoke` || `universal-release-gate`）；PR 走官方 `actions/cache@v4`（含工具链版本哈希 Key）增量构建并跳过 11.2m Universal Release，`main` 合并与手动触发维持全量 clean 0-warning 终审。
  4. [.github/workflows/release.yml](.github/workflows/release.yml)：将 `verify-swiftpm`、`verify-xcode`、`package-release` 拆为 3 个并行 `macos-26` Job，全部绿灯后由轻量 `publish-release`（`ubuntu-latest`）下载产物并发布 Release（保持 100% clean 发版门禁）。
- **本机验证（Mac16,8 Apple M4 Pro · macOS `27.2.1` · Xcode `27.2` · Swift `6.4.2`）**：YAML 语法通过、40 条工程规范与自测 0 违规、`wp.py --self-test` 11/11、`wp.py size-audit --strict` 0 错误、`wp.py verify --quick --skip-stage1` 47/47（增量构建 5.96s）、clean 统一 `verify-app.py --isolate-media-tests --smoke-trials 1` 通过（0 Swift 警告、`-swift-version 6`、74/74 Smoke、596/596 XCTest，耗时 207.3s），随后 `--incremental --skip-tests` 验证权限自动恢复干净并通过 Smoke（24.1s，增量构建约 2s）。云端 `macos-26` 实际耗时待推送 PR/分支后实测确认。
- **回滚**：未提交可用 `git checkout -- .github/workflows/ci.yml .github/workflows/release.yml scripts/verify-app.py scripts/wp.py scripts/wp_lib/packaging.py HANDOFF.MD`；提交后用 `git revert`。

### 2026-12-08 · GitHub CI 的 GIF 恢复与工具箱转码超时

- `c366a75` 的 [分支](https://github.com/primordialweave/WeavePivot/actions/runs/48001218080) 和 [草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48001228590) 均执行 596 项，594 项通过，0 项跳过。主测试进程中的 `testQuickRecorderLatePreResumeFrameCannotReplaceOverlayBackground` 和 `testMediaTranscodeSynthesizedVideoToMP4GIFAndM4AAudio` 各达到 120 秒上限，XCTest 随后重启。原先独立的 MP4、GIF、Vision 五项全通过。两轮的原生 Smoke 与 Universal 验收均被前置测试失败阻断。先比对合并后的 `test-summary.json` 和每组日志，再判断具体挂点。
- `CAP-01`、`CAP-P3-04` 与 `TBX-P3-01` 的这两项回归复用同一份测试构建，各在单独的 XCTest 进程执行，继续接受完整计数与失败门禁。GIF 测试以帧回调同步暂停边界和恢复后的叠加帧，保留输出像素断言。转码夹具以软件 H.264 生成合成源文件，并在写入准备超时或写入失败时报告阶段，继续实际验证 MP4、GIF 和 M4A 输出。改动范围为测试与验证脚本，使用公开 AVFoundation／VideoToolbox API。
- 本机 Mac16,8（Apple M4 Pro、macOS 27.2.1、Xcode 27.2）两个聚焦用例均通过。GIF 恢复用例在 `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1` 的独立 XCTest 进程连续通过 10 次。至少核对下一轮 hosted CI 的全量 XCTest、Smoke 和 Universal 三项结束状态。日志只能定位到 XCTest 用例，底层调用的阻塞点尚未确认。提交后的回滚使用 `git revert`。
- `13d6b23` 的 [分支](https://github.com/primordialweave/WeavePivot/actions/runs/48006330390) 和 [草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48006336136) 均执行 596 项，595 项通过，0 项跳过。恢复背景和转码两个用例各自在独立进程中通过。主进程的 GIF 源帧时序用例在两轮达到 120 秒上限，静止录屏用例在 XCTest 重启后才执行并通过。CI 因此将驱动真实录屏管线的其余用例也放进独立的 MP4、GIF 时序和 GIF 叠加层进程，复用同一次测试构建。验证务必记录合并结果的总数、失败数和跳过数。
- `c091c8f` 的 [草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48010017293) 在 macOS 26.7.2 / Xcode 26.6 通过 596/596 项 XCTest，随后两个织岛 Smoke 断言失败。即时搜索现在等待实际防抖任务完成再核对合并顺序。下拉 Smoke 按系统「减少动态效果」验证拉伸反馈，并保留金纬让位及全部状态过渡断言。新日志在失败时记录各检查的布尔值，便于识别具体阶段。关联 `ADR-021/025` 和 `ISL-02`。
- `2bf7837` 的 [分支](https://github.com/primordialweave/WeavePivot/actions/runs/48013471436) 通过 XCTest 与原生 Smoke。[同提交的草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48013480884) 的静止 MP4 用例在关闭叠加层后的两次采样之间多出一帧。清除已写入的叠加层需要成功写入一帧干净画面，编码器背压会推迟该帧。改用 `AVAssetReader` 验证关闭与录制结束之间只有一次干净画面，并继续验证录制时长、帧时间单调递增、快捷键叠加层和音轨对齐。该测试继续覆盖 `CAP-P3-04` 的部分自动化行为，对应手动计划 `CMT-21`。
- `2b48141` 的[草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48017732584) 在 47 项 SwiftPM 测试中仅日志脱敏增长比例断言失败。32,760 字节样本测得 53.54 毫秒，超过相邻样本推算的 32.85 毫秒阈值，低于 150 毫秒绝对上限。同步脱敏调用改用 Darwin 当前线程 CPU 时间采样，避免把 Runner 调度等待计入相邻档位。保留原有夹具、三档数据量、绝对与相对阈值、上下文和脱敏断言。关联 `DATA-01` 与 `TC-SEC-01` 的部分日志回归。
- `92b58ab` 的[草稿 PR](https://github.com/primordialweave/WeavePivot/actions/runs/48022821309) 通过 SwiftPM，主进程 585/585 项通过。MP4 用例仍会在主线程提交清除请求与录制队列处理该请求之间写入一次带波纹的帧，时间戳落在请求之后。回归用例按解码后的顺序校验波纹出现、停止前写入干净画面、清除后停止补帧。请求提交时间与队列实际处理时间须分开考虑。

### 2026-12-08 · macOS 26 Runner 剩余三项采集超时与活翼并发测试

- 第一批修复 `0d68734` 后，[草稿 PR 运行](https://github.com/primordialweave/WeavePivot/actions/runs/47975331457) 为 593/596，[分支运行](https://github.com/primordialweave/WeavePivot/actions/runs/47975213255) 为 592/596。两轮均在窗口恢复、暂停时结束 MP4、GIF 首尾裁剪各达到 120 秒上限。活翼并发断言仅在分支运行失败。以后对照相同提交的两轮 `test-summary.json` 和 `tests.log`，用 `exceeded execution time allowance` 定位超时项。
- 关联 `CORE-01`、`CAP-01`、`CAP-P3-04`、`ADR-025/027`，覆盖 `TC-CORE-01` 与 `TC-CAP-01` 的部分行为。窗口生命周期用真实 AppKit 窗口和最小内容验证隐藏与恢复，保留雾隐关闭素材窗口及关闭设置后禁止复活的断言。MP4 用例通过 AVFoundation/VideoToolbox 的公开编码设置选择软件编码，读取产物核对时长，应用正常录制沿用系统的默认编码器选择。GIF 裁剪的同步 ImageIO 工作交给 Dispatch 队列，回归校验 8 帧裁成 4 帧及原生 GIF 剪贴板字节。活翼测试用同步点要求两个健康微件同时开始，超时结果先于取消请求提交，避免取消后的插件结果抢占超时。
- 本机 Mac16,8 / Apple M4 Pro、macOS 27.2.1、Xcode 27.2，四个集中运行的 XCTest 全过，`swift build` 与 `swift test`（47/47）通过。以草稿 PR 当前提交的完整 macOS CI 核对 Runner、原生 Smoke 和 Universal Release。真人录屏、VoiceOver 及降低透明度组合为未执行。改动只使用公开 AppKit / AVFoundation / VideoToolbox / Dispatch API 和合成测试数据，未引入权限、联网或数据策略变更。开工差异备份为 `.build/ci-fix/resume-20261208/start.patch`，提交后的回滚使用 `git revert`。
- `094990e` 的 [PR](https://github.com/primordialweave/WeavePivot/actions/runs/47991521708) 和 [分支](https://github.com/primordialweave/WeavePivot/actions/runs/47991516042) 都通过窗口恢复与活翼用例，录制收尾和 GIF 裁剪仍超时。[专项采集套件](https://github.com/primordialweave/WeavePivot/actions/runs/47994493526) 复现两项超时，[新 XCTest 进程](https://github.com/primordialweave/WeavePivot/actions/runs/47996136682) 中分别耗时 1.231 秒和 0.051 秒。`48c2d23` 的 [PR](https://github.com/primordialweave/WeavePivot/actions/runs/47997360478) 和 [分支](https://github.com/primordialweave/WeavePivot/actions/runs/47997353254) 又出现 GIF 帧上限和 Vision 条码往返测试超时，分支还出现录制恢复帧断言失败。CI 和 Release 的 `--isolate-media-tests` 以同一份构建产物分组运行 MP4、GIF 和 Vision 共五个集成用例，核验每组实际执行数量并合并结果包。恢复录制的测试用写入器回调同步帧边界，底层框架阻塞点仍待确认。
- 后续固定剪贴板切换任务对启动临时仓库的所有权。在清理拖拽暂存目录期间，冷启动可能完成仓库替换，剪贴板切换任务须使用暂停前捕获的所有权决定是否关库，以免在织台迁移前关闭共享仓库。雾隐预览测试直接触发该实例的悬停计时器，覆盖真实预览窗口的打开和关闭。两个回归各连续通过 10 次。

### 2026-12-08 · CI 卡住修复：JSC 管道、确定性单测与实时验证日志

- **关联需求/用例**：`ADR-006/016/026/027`、`CORE-01`、`CAP-01/02`、`A11Y-01`、`TC-CORE-01`、`TC-CAP-04`、`TC-A11Y-02`；保留原 CI 的九个失败 XCTest 方法名。开工快照在 `.build/ci-fix/snapshot/`（原会话）与 `.build/ci-fix/continuation-20261208-103043/`（接续会话），既有两段诊断完整保留。
- **已复现的实际问题**：普通本机聚焦九项全部通过，不能证明 CI 正常。直接以 `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 xcrun xctest -XCTest WeavePivotTests.PluginNetworkAndSecretTests/testJSCWorkerHostMediatedFetchAndSecretInjectionOffline .build/verify-app/TestDerivedData/Build/Products/Debug/WeavePivotTests.xctest` 限制协作线程池后，修复前复现 `activate` 4 秒超时（总计 5.606 秒）。仅给外层 `xcodebuild` 设置该环境变量不会保证变量传入测试进程，不可把该种通过当作严格线程池证据。
- **JSC 修复**：`JSCWorkerProcessClient` 不再用 `Task.detached` 执行阻塞 `availableData`；改由专用 Dispatch 队列读公开 POSIX 管道，读取方独占 FD 的读取/关闭，进程终止后从 EOF 退出，避免跨线程关闭触发不可捕获 `NSFileHandleOperationException`。`AsyncStream` 最多缓存 1024 个 16 KiB 块，保留单帧 16 MiB、stderr 16 KiB 与 host RPC 8 并发限制；代次 UUID 拒绝旧 stdout/EOF/host reply 污染重启进程，取消绑定请求 ID。修复后同一严格线程池用例 0.145 秒通过，另新增同一 client 超时/取消后立即重启的真实子进程回归。
- **测试夹具修复**：金纬动效断言必须遵守系统 Reduce Motion；侧栏高度以 AppKit 限制后的实际窗口高度计算。截图流程测试注入合成脱敏候选，验证真实脱敏渲染/装裱/PDF/落库；元数据回调测试注入合成分析并等待 XCTest expectation，避免依赖真实 OCR 冷启动在 1 秒内完成。默认生产路径仍使用原 Vision 引擎。线程采样 `.build/ci-fix/strict-seven.sample.txt` 显示真实 Vision 调用阻塞在 `VNImageRequestHandler` 内；不能把合成分析通过写成 Vision/VM 推理验收通过。
- **日志与 CI 修复**：共享 `run_streaming` 逐行 flush，`verify-app.py` 在输出及落盘前脱敏；失败后仍提取 `test-summary.json`，保留原失败退出码。两套 workflow 的证据上传改为 `always()`。XCTest 单测上限显式为 120 秒（原默认为 600 秒）；健康用例本地最长约 20.4 秒、原 CI 健康用例最长约 15.9 秒，失败不会因缩短上限被忽略。
- **当前本地验证**：Mac16,8 / Apple M4 Pro、macOS 27.2.1、Xcode 27.2、Swift 6.4.2；40 条门禁与自测 0 违规，`swift build` + `swift test` 47/47，`verify-app.py --incremental --smoke-trials 1 --evidence-dir .build/ci-fix/evidence` 原生 XCTest **596/596**、Smoke **74/74**、签名/Worker 沙盒及负向对照通过，Swift 警告 0。该运行复用 DerivedData，**不代表全量 clean 警告审计**。`wp.py --self-test` 11 组通过（含子进程退出前脱敏日志已落盘），另通过模拟 `xcodebuild exit 65` 验证失败摘要留存。详细日志位于 `.build/ci-fix/`。
- **公开 API、权限与数据**：仅用 `Process`、`Pipe`、`DispatchQueue`、POSIX `read`、`AsyncStream`、原 XCTest/AppKit API，无新增依赖、联网、TCC 权限或持久化策略；仅使用合成图像、临时仓库与命名剪贴板。无障碍仅完成相关自动化回归，真人 VoiceOver、完整系统外观矩阵、macOS 26 VM 修复后 CI 与 Release 公证分发仍须单独记录实际结果。
- **回滚**：未提交时，先保存当前改动，再以 `.build/ci-fix/continuation-20261208-103043/start.patch` 为基线仅撤回本轮 14 个代码/测试/workflow 文件；不要覆盖开工前的 `HANDOFF.MD` 诊断。提交后对本轮修复提交执行 `git revert <commit>`。

### 2026-12-08 · GitHub Actions macOS Runner “卡住”排查

- **现象与证据**：最近的 CI/Release run（commit `9f67350`）均已结束，没有活动中的 run。两个 CI job 被取消时 `runner_id=0` 且 `steps=[]`，GitHub annotation 为“Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times”，说明它们停在 `macos-26` arm64 Runner 分配/排队阶段，尚未执行任何脚本。Release job 成功拿到 Runner：SwiftPM 47 项测试在 5.436 秒内通过（含 Debug/Release 构建的整步耗时 7 分 46 秒），随后 `scripts/verify-app.py` 的 `xcodebuild clean test` 从北京时间 12 月 7 日 23:01:38 到 23:32:25 没有新的 Actions 日志（约 30 分 46 秒；该命令包含测试目标重新编译，不能确定已开始执行单测），最终 annotation 明确为“the run was canceled by @xuewill”；没有证据表明 GitHub 自动超时或测试已失败。
- **根因边界**：`scripts/verify-app.py:126-135` 使用 `subprocess.run(..., stdout=PIPE)`，只有子进程退出后才把 `tests.log` 写入证据目录并打印摘要；因此测试编译/执行期间 Actions 页面天然静默。取消还会跳过现有 `if: failure()` 证据上传步骤，导致该次运行没有可供定位的 `tests.log` artifact。现有本机证据显示同一套 595 项 XCTest 可在约 95 秒完成，但不能据此证明 macOS 26 Runner 上不存在单测或服务挂起。
- **下次复现要求**：保留运行，不要先手动取消；观察 `macos-26` job 是否仍为 `runner_id=0`（排队容量问题）或已进入 `Run Native...`（测试/编译问题）。进入测试阶段后应先改进 `verify-app.py` 为逐行流式输出并实时落盘，同时将验证证据上传条件改为 `always()`；在获得完整 `tests.log` 前不要把“卡住”归因到某个测试。当前未修改 workflow 或测试行为。
- **影响/限制**：本次排查没有执行新的 macOS/Xcode 构建或 GitHub rerun；因此未宣称 CI 已修复，下一次运行仍可能受 GitHub `macos-26` arm64 容量影响。

### 2026-12-08 · CI 重跑自然失败后的 XCTest 耗时与失败定位（run 47845453182 / attempt 2）

- **运行结果**：本次重跑已获得真实 `macos-26` arm64 Runner（macOS `26.7.2`、Xcode `26.6`、Swift `6.3.3`、Apple Virtual Machine 1，3 vCPU / 7 GB）；Ubuntu 工程门禁与 SwiftPM 14 模块 Debug/Release 均通过。Debug 原生构建于北京时间 `08:09:06` 成功，独立 `xcodebuild clean test` 于 `08:09:09` 开始，最终在北京时间 `08:58:25` 以 exit `65` 结束。Release 验证因前置测试失败而跳过，失败证据上传成功。
- **“卡住”真实原因**：`xcodebuild clean test` 含编译耗时约 **49 分 15 秒**；测试套件于北京时间 `08:13:59` 开始，测试操作计时 **2651.050 秒（约 44 分 11 秒）**。`tests.log` 记录了 **595 个测试均已启动、586 个明确通过**、XCTest 单测级 `10 minutes` execution allowance、**5 次**因测试超时或测试进程崩溃而自动重启；因此这不是 Runner 排队，也不是应用 Debug 编译卡住。`verify-app.py` 仍使用 `subprocess.run(..., stdout=PIPE)`，直到整个 `xcodebuild` 退出才写 `tests.log`，所以 Actions 页面在测试期间看不到这些进度。
- **失败分类**：最终报告列出 **9 个唯一失败用例**（最终失败列表将天气插件用例列了两次）：
  1. `IslandStageTests.testNonActivatingPanelsEnableMouseMovedAndTooltipActiveAlways`：断言 `0 != 1`；
  2. `JadeDesignSystemAndIconsTests.testFullHeightSidebarRailWrapsTrafficLightsAtMinAndDefaultSizes`：高度 `658.0 != 824.0`；
  3. `PluginNetworkAndSecretTests.testJSCWorkerHostMediatedFetchAndSecretInjectionOffline`：JSC Worker `activate` 4 秒超时；
  4. `PluginNetworkAndSecretTests.testOfficialReferenceWeatherPluginValidatesLoadsAndRunsEndToEndOffline`：断言失败，随后出现 `NSFileHandleOperationException`（`availableData`: file not found），测试进程重启；
  5. `TaskCaptureDeskTests.testCaptureFlowOperatorsSmartRedactGalleryFrameStitchAndMultiPagePDF`：单测执行超过 10 分钟；
  6. `TaskCaptureDeskTests.testCaptureThumbnailsSurviveBackgroundOCRAndWeftPrewarmsNewestTrailingItem`：收到的 metadata ID 为空而非预期素材 ID；
  7. `TaskCaptureDeskTests.testLiveCaptureWindowRestoreUsesWeakRefsAndNeverResurrectsMistClosedOrClosedShellWindows`：单测执行超过 10 分钟；
  8. `TaskCaptureDeskTests.testQuickRecorderFinishingWhilePausedRetainsTheStaticTail`：单测执行超过 10 分钟；
  9. `TaskCaptureDeskTests.testTrimmedRecordingUsesBothHistoriesAndCopiesOriginalGIFBytes`：单测执行超过 10 分钟。
- **证据位置**：本地完整 artifact 解压于 `.build/ci-monitor/47845453182-attempt2/artifact/`（含 `tests.log`、`build.log`、`environment.json`、`adr-007-baseline.json`、`source-sha256.json`）；GitHub artifact 名称为 `weavepivot-verify-evidence`，ID `16120609742`，保留至 `2027-03-07`。原始运行页：[CI run 47845453182](https://github.com/primordialweave/WeavePivot/actions/runs/47845453182)。
- **下一步边界**：不要再用整套 `xcodebuild clean test` 盲目重跑来判断是否“卡住”。修复前应分别聚焦四个超时用例、JSC Worker 管道的读取/关闭路径、两个可能受系统设置/屏幕尺寸影响的 AppKit/窗口几何断言及后台 OCR 回调，再用实时流式日志与 `always()` 证据上传改造验证。日志还出现 VM 不支持 GPU 推理的系统错误，但同类错误也出现在通过用例中，不能直接当作四个超时的共同根因；完整 `.xcresult` 未随 artifact 上传，失败时脚本也未生成 `test-summary.json`。当前只完成诊断与证据留存，**未宣称 CI 已修复**。

### 2026-12-07 · 合并开源许可（GPL-3.0-only）、研发工作流文档化与首个版本发布就绪度审计

- **目标与改动范围**：
  1. **合并远程开源协议提交（`origin/main` `b15e845` / PR #1 → `59cd670`）**：引入 `LICENSE`（`GPL-3.0-only`）、`NOTICE`、`COPYRIGHT.md`、`TRADEMARKS.md`、`ASSET_LICENSE.md`、`CLA.md`、`COMMERCIAL_LICENSE.md`、`CONTRIBUTING.md`、`THIRD_PARTY_NOTICES.md`，并无损合并 `docs/decisions/DECISIONS.md`（保留 `ADR-003`，并将 GPLv3 + 独立品牌保护 + CLA v1.0 决议整合进 `ADR-010`）。
  2. **研发工作流落实到权威文档**：升级 [docs/engineering/GITHUB_WORKFLOW.md](docs/engineering/GITHUB_WORKFLOW.md) 为完整研发/验证/规模治理/开源合规/自动发版手册（覆盖 `scripts/wp.py` 全部 10 个子命令、3 套 Xcode Test Plans、稳定本地 TCC 调试与 Tag 发版闭环），同步更新 [CONTRIBUTING.md](CONTRIBUTING.md)（修正过时的纯文档基线描述并保留全部 CLA/GPLv3 条款）与 `.github/workflows/{ci,release}.yml`（接入 `wp.py size-audit --strict`）。
  3. **重写正式开源版 `README.md`**：精简内部阶段术语，统一呈现产品定位、核心架构、安装与首次运行放行指引、源码构建与验证命令、路线图、诚实自动化验证基线（含明确 Not Run 项）、文档导航及双语 GPL-3.0-only + 品牌/视觉资产治理说明。
  4. **首版发布前置合规项与版本收口**：
     - [scripts/wp_lib/packaging.py](scripts/wp_lib/packaging.py) 新增 `stage_legal_notices()`，在 `.dmg` 根目录与 `.zip` 压缩包中自动随附 `LICENSE`、`NOTICE` 与 `THIRD_PARTY_NOTICES.md`（不破坏 `WeavePivot.app` 签名），并在 `render_release_notes_appendix` 加入 `GPL-3.0-only` 与对应源码 Tag 链接（同步扩充 `wp.py --self-test`）；
     - 同步更新 [WeavePivot/Resources/Settings.xcstrings](WeavePivot/Resources/Settings.xcstrings)（`settings.about.copyright`）、[WeavePivot/Resources/Info.plist](WeavePivot/Resources/Info.plist)（`NSHumanReadableCopyright`）及对应单测断言，准确呈现原作者 `Will (willxue)`、`Primordial Weave` 与 `GPL-3.0-only`；
     - 刷新 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 至真实原生源码基线（0 第三方 SwiftPM/Python/Action 依赖、仅动态链接 Apple SDK + `libsqlite3` + `zlib`、OFL 字体仅转曲未打包），为 [design/assets/manifest.csv](design/assets/manifest.csv) 全部 108 项资产补齐 `rights_holder / license / provenance / replacement_note` 栏位，并在 [ASSET_LICENSE.md](ASSET_LICENSE.md) 明确非官方 GPL 分支替换保留品牌/背景资产的操作指引；
     - 通过 `python3 scripts/wp.py version --set 0.1.0 --bump-build` 将首版版本号定为 `0.1.0`（`build 101`），与 `ADR-005` 诚实对齐。

### 2026-12-07 · 工程化 Phase 4：长期规模与仓库体积治理（资产 HEIC 压缩、5 表 `.xcstrings`、大文件拆分与 `wp.py size-audit`）

- **目标与改动范围**：
  1. **原生 HEIC 背景资产压缩（减负 ~69%）**：将 `WeavePivot/Resources/Assets.xcassets/bg-*.imageset/` 下 12 份不透明 PNG（`9.29 MiB`）无损尺寸转为 `HEIC (q=90)`（`1.08 MiB`），`Assets.xcassets/` 源目录由 `12.0 MiB` 降至 `3.74 MiB`，Universal Release 编译后 `Assets.car` 仅 `3.8 MiB`、`WeavePivot-v1.0.0-universal.dmg` 仅 `42.5 MiB`（零 Swift 业务代码改动）。
  2. **38,604 行 `Localizable.xcstrings` 拆分为 5 份分域 String Catalogs**：按 O(1) 键前缀均衡拆分为 `Localizable`（463 keys / 7,695 行）、`Settings`（518 keys / 8,594 行）、`Plugins`（661 keys / 10,951 行）、`Toolbox`（348 keys / 5,738 行）、`Gallery`（332 keys / 5,650 行），总计 2,322 键 0 重复；更新 `ShellL10n.swift`、`WeavePivot.xcodeproj/project.pbxproj`、`scripts/check-engineering-standards.py`（`L10N-01..03` 全表扫描 + `PRJ-01` `.xcstrings` 资源阶段机检）与 `Tests/Unit/TestResourceCatalogLoader.swift`。
  3. **7 份超 1,500 行生产源码 + 4 份超 4,700 行巨型测试文件精准拆分**：按 `// MARK:` 域边界将 `ToolboxPhase2Services`、`ToolboxDevAndVisualServices`、`GeneralAndAppearanceSettingsViews`、`AssetAndFlowModels`、`ToolboxDocumentWorkbenches`、`CaptureQuickRecorderEngine`、`DeskHubView` 拆为 21 份高内聚文件（全部非白名单生产文件 ≤ 1,500 行），并将 `StorageAndClipboardTests`、`JadeDesignSystemAndIconsTests`、`TaskCaptureDeskTests`、`IslandStageTests` 拆为 18 份分域 `extension` 文件（全部单测文件 ≤ 2,000 行，零 `project.pbxproj` 改动，595 项测试 100% 发现通过）。
  4. **自动化体积治理工具与留存策略**：新增 [scripts/wp_lib/size_audit.py](scripts/wp_lib/size_audit.py) 与 `python3 scripts/wp.py size-audit [--strict] [--json]`（并在 `wp.py --self-test` 增至 10 组离线套件）；在 `docs/engineering/REPOSITORY_STRUCTURE.md` 与 `README.md` 固化源码/测试/词条/资产预算与 `poc/`（`wp.py clean --poc-only`）、`docs/testing/reports/` 留存策略。
- **验证基线（Mac16,8 Apple M4 Pro · macOS `27.2.1` · Xcode `27.2` · Swift `6.4.2`）**：
  - `python3 scripts/wp.py size-audit --strict`：PASSED（0 error，273 生产 / 51 测试 Swift 文件、5 词条表、Assets `3.74 MiB`）；
  - `python3 scripts/wp.py verify --full --smoke-trials 1`：全绿（40 规则 0 违规覆盖 324 Swift + 5 `.xcstrings`、`wp.py --self-test` 10/10、SwiftPM 14 模块 Debug/Release 0 警告、`swift test` 47/47、隔离 XCTest **595 / 595 通过**、原生冒烟 **74 / 74 通过**）；
  - `python3 scripts/wp.py package --dmg` + `sync_jade_catalog.py --check`：Universal Release `BUILD SUCCEEDED`、`Assets.car = 3.8 MiB`、5 份 `.strings` 均编入 `en.lproj` & `zh-Hans.lproj`、DMG `42.5 MiB` CRC32 VALID、213 图标 100% 同步。

### 2026-12-07 · 工程化 Phase 3：14 模块编译期插件隔离、无头 `swift test`、Xcode 同步目录与分层 Test Plans（`60b321a`）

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
