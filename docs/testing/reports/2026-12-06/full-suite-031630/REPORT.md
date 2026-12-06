# WeavePivot 全量自动化测试报告 · 2026-12-06

- 开始：2026-12-06T03:16:30.979028+08:00；结束：2026-12-06T03:25:53.512303+08:00（Asia/Shanghai）。
- 分支：`codex/poc-notch-window`；HEAD：`c07186e333282615805ace171aa3fd8bdf52c9d7`，包含开工时全部未提交改动。
- **结论：全部实际执行命令均满足预期退出码；测试通过，但未达到零警告目标。**
- 主工程与 PoC 合计 **691 个测试用例**。74 项冒烟重复三轮，不叠加为更多独立用例。

## 环境、目标与范围

- 实测 Mac16,8 / Apple M4 Pro / 24 GiB / arm64；macOS 27.2.1（26B131）；Xcode 27.2（27B52）；Apple Swift 6.4.2。
- 目标：验证当前工作树的全部 XCTest、六个独立 PoC 及 CI 的工程规范、插件工具、模块边界和 Release 验证；另外执行三轮原生 Debug 冒烟。
- 关联 CORE、ISL、CLIP/CLP、CAP、DESK、DATA、A11Y 与 ADR-016/026/027/028、JUI-07/15 的现有自动化回归；逐套件结果见 `.build/full-tests-20261206-031630/test-suite-summary.json`。不能将自动化通过等同于 TEST_PLAN 中整项人工 `TC-*` 已通过。
- 主 scheme 只有一个 XCTest target：`WeavePivotTests`，所有 32 个测试类均执行；没有另一个独立 UI/Integration target。部分用例自行创建真实 AppKit 窗口，这仍不等同于真人桌面验收。
- 源码 SHA-256 开始/结束清单各含 1324 个文件，测试期间 **0 处漂移**；完整初始工作树状态和 diff 均保存在本轮本地证据目录。

## 实际执行结果

| 检查 | 结果 | 本地证据 |
|---|---|---|
| 32 条工程规范 | 通过，264 个 Swift 文件 + 双语资源，0 违规 | `.build/full-tests-20261206-031630/engineering-standards.log` |
| 规范检查器自测 | 通过 | `.build/full-tests-20261206-031630/standards-self-test.log` |
| Xcode 工程语法 | plutil 通过 | `.build/full-tests-20261206-031630/project-plist-lint.log` |
| 主工程 XCTest | 506/506，32 个测试类，0 失败、0 跳过、0 预期失败 | `.build/full-tests-20261206-031630/FullTests.xcresult` |
| 六个 PoC SwiftPM 测试 | 185/185，0 失败、0 跳过、0 编译警告 | `.build/full-tests-20261206-031630/poc/results.json` |
| SwiftPM 五模块 DAG | Debug 构建通过，0 编译警告；根包没有 testTarget | `.build/full-tests-20261206-031630/swiftpm-core-build.log` |
| 插件 CLI 自测 | SELF-TEST PASSED，exit 0 | `.build/full-tests-20261206-031630/tooling/plugin-cli-self-test.log` |
| 青玉目录同步 | 213 图标，双语和图鉴索引一致，exit 0 | `.build/full-tests-20261206-031630/tooling/jade-catalog-check.log` |
| 独立 Debug 应用构建 | 通过，0 Swift 编译警告；1 条已签名 helper 跳过 strip 的构建警告 | `.build/full-tests-20261206-031630/debug-app-build.log` |
| 原生 Debug 冒烟 | 74/74 × 3 轮，均 exit 0 | `.build/full-tests-20261206-031630/smoke-summary.json` |
| 负向退出控制 | 故意失败 1 项并 exit 1，符合预期 | `.build/full-tests-20261206-031630/native-negative-control.log` |
| Universal Release | 双架构、最低系统、签名、Hardened Runtime 与 worker 沙盒校验通过 | `.build/full-tests-20261206-031630/universal-release-verification.log` |

主 XCTest 实际用例执行 86.451 秒；完整命令含冷构建 202.403 秒。PoC 六包串行构建与测试总计 88.258 秒。Release 构建及校验 162.625 秒。主 XCTest 的数字以 xcresult 为准。

### 六个 PoC

| 包 | 通过/总数 | 命令退出码 |
|---|---:|---:|
| `notch-window` | 36/36 | 0 |
| `clipboard` | 61/61 | 0 |
| `screen-capture` | 30/30 | 0 |
| `island-fusion` | 24/24 | 0 |
| `drag-magnet` | 22/22 | 0 |
| `jade-workspace` | 12/12 | 0 |

`clipboard` 有三个测试 target：19 + 18 + 24 = 61。SwiftPM 日志最后一条 `Executed 24 tests` 不是整包总数。

## 发现与警告

1. **测试代码存在 1 条 Swift 编译警告**：`Tests/Unit/StorageAndClipboardTests.swift:1358:16`，`access` 在被 Sendable 闭包捕获后继续修改。该用例本轮通过；测试和 provider 使用 MainActor，不能据此直接认定生产代码存在数据竞争。仍未满足项目零编译警告目标，本轮只记录、不修改。
2. **xcresult 登记 3 条 FocusState 运行时告警**：`JadeControls.swift:105`、`:776`，离开 View body 访问 FocusState 可能产生不会更新的常量 Binding。涉及两个 IslandStage 用例与深色/降低透明度用例；不能宣称无害噪声，真实键盘焦点需另行验证。
3. **旧聚合验证脚本迁移路径未同步（静态核对发现，未作为本轮执行入口）**：`scripts/verify-app.py:14` 的 ROOT 仍取脚本父目录，现指向 `scripts/`，后续相对工程路径错误；第 54、79 行仍引用 `verify-m0.py`。本轮直接执行独立命令，未把该脚本路径问题误计为业务测试失败，也没有修订脚本。
4. **Debug 与 Universal Release 应用构建各有 1 条 strip 警告**：已签名的 `WeaveJSCWorker` 没有再次剥离符号（`not stripping binary because it is signed`）。这是构建步骤警告，与 Swift 编译警告分开统计；最终 Release 深度签名验证已通过，不应为了消除提示直接改写已签名 helper。
5. 原始测试日志另含 CoreUI、Contacts/CoreData、linkd 系统诊断；它们没有变成 XCTest 断言失败。不得据此宣称这些系统服务或真实权限路径已通过。原始日志与 xcresult 仅保留本地，不把其中系统路径纳入共享报告正文。

## 精确命令与退出码

所有命令均从仓库根目录执行。以下为实际 argv；Release 的关键环境变量显式固定为本轮独立 DerivedData、`CREATE_ZIP=0`、`DISTRIBUTION=0`，并移除公证 profile 与 Developer ID 环境变量，未执行上传或生产分发。

```sh
python3 scripts/check-engineering-standards.py  # exit 0
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination platform=macOS,arch=arm64 -derivedDataPath /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/TestDerivedData -parallel-testing-enabled NO -jobs 4 -resultBundlePath /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/FullTests.xcresult test CODE_SIGNING_ALLOWED=NO  # exit 0
xcrun xcresulttool get test-results summary --path /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/FullTests.xcresult  # exit 0
swift build --scratch-path /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/SwiftPMCoreBuild --jobs 4  # exit 0
python3 scripts/check-engineering-standards.py --self-test  # exit 0
plutil -lint WeavePivot.xcodeproj/project.pbxproj  # exit 0
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination platform=macOS,arch=arm64 -derivedDataPath /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/AppDerivedData -jobs 4 build  # exit 0
/Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/AppDerivedData/Build/Products/Debug/WeavePivot.app/Contents/MacOS/WeavePivot --smoke  # exit 0
/Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/AppDerivedData/Build/Products/Debug/WeavePivot.app/Contents/MacOS/WeavePivot --smoke  # exit 0
/Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/AppDerivedData/Build/Products/Debug/WeavePivot.app/Contents/MacOS/WeavePivot --smoke  # exit 0
/Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/AppDerivedData/Build/Products/Debug/WeavePivot.app/Contents/MacOS/WeavePivot --negative-control  # exit 1
DERIVED_DATA=/Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/ReleaseDerivedData CREATE_ZIP=0 DISTRIBUTION=0 \
  bash scripts/package-release.sh  # exit 0
python3 scripts/weave-plugin.py --self-test  # exit 0
python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --check  # exit 0
swift test --package-path /Users/willxue/will/primordialweave/WeavePivot/poc/notch-window --scratch-path /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/poc/notch-window-build --jobs 2  # exit 0
swift test --package-path /Users/willxue/will/primordialweave/WeavePivot/poc/clipboard --scratch-path /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/poc/clipboard-build --jobs 2  # exit 0
swift test --package-path /Users/willxue/will/primordialweave/WeavePivot/poc/screen-capture --scratch-path /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/poc/screen-capture-build --jobs 2  # exit 0
swift test --package-path /Users/willxue/will/primordialweave/WeavePivot/poc/island-fusion --scratch-path /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/poc/island-fusion-build --jobs 2  # exit 0
swift test --package-path /Users/willxue/will/primordialweave/WeavePivot/poc/drag-magnet --scratch-path /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/poc/drag-magnet-build --jobs 2  # exit 0
swift test --package-path /Users/willxue/will/primordialweave/WeavePivot/poc/jade-workspace --scratch-path /Users/willxue/will/primordialweave/WeavePivot/.build/full-tests-20261206-031630/poc/jade-workspace-build --jobs 2  # exit 0
```

## 性能采样边界

- Debug 空闲进程 CPU（%）：9 个样本，min / median / max = 0.0101 / 0.1717 / 4.2382。
- Debug RSS（MiB）：9 个样本，min / median / max = 475.1562 / 480.1562 / 489.3594。
- 采样来自三次 Debug 自动化独立启动，包含刚完成离屏 UI 检查后的进程状态；不代表日用常驻、Release 能耗或发布性能达标，未做 Instruments 验收。

## API、权限与数据安全

- 本次未改生产代码，未新增 API、依赖、网络路径、系统权限、数据库 schema 或数据保留策略。测试使用既有公开 AppKit/SwiftUI、SQLite 等接口及合成文件/命名粘贴板。
- 原生 smoke 使用 automated 隔离模式、内存仓储和命名粘贴板；没有以个人历史或真实原文件作夹具。系统框架诊断不构成读取用户通讯录内容的证据。
- TestDerivedData、AppDerivedData、ReleaseDerivedData 和 SwiftPM scratch 全部隔离在本轮 `.build` 证据目录。未替换 `.build/WeavePivot.app`，未终止用户已有应用进程。

## 未执行（Not Run）

- 真人实体键鼠、个人真实历史与跨第三方应用粘贴/拖放；物理刘海、外接屏混合 DPI、热插拔、Spaces/合盖等硬件矩阵。
- 真实 TCC 首次拒绝/授权/撤回生命周期；系统级 VoiceOver、减少动态效果、降低透明度、增加对比度的人工验收。已有离屏降级测试不能替代上述检查。
- Thread Sanitizer、Address Sanitizer；五模块独立 SwiftPM Release 配置（CI 只要求 Debug 模块边界，应用 Universal Release 已单独执行）。
- macOS 26.0 设备和 Intel 物理机运行；arm64 主机只编译并核验 x86_64 切片。
- Developer ID 正式分发、公证、Gatekeeper 干净系统安装；Release 性能/能耗验收。
- 未额外生成全套图标证明图或进行视觉人工评审；本轮已执行完整图标 XCTest 和 213 图标目录一致性检查。

## 本轮文件变更与回滚

- 仅新增本报告，并在 `HANDOFF.MD` 末尾追加本轮结果及新踩坑；所有已有源码、测试、资源及既有文档改动保持原样。
- 本轮 `.build` 目录保存原始日志、xcresult、构建产物、JSON 汇总、开始/结束 SHA-256 和开工 diff；不纳入版本控制。
- 只回滚本轮文档可在仓库根目录执行：`git apply -R .build/full-tests-20261206-031630/report-only.patch`。反向补丁已执行 `git apply --reverse --check` 验证通过；不回退用户原有工作树改动。
- 没有提交、推送或发布。
