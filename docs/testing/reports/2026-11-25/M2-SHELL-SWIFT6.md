# M2 第一刀 — 部署目标 `26.0` 与 Swift 6 语言模式实测报告

> **执行日期**：2026-11-25（00:07–01:17 CST） · **关联**：ADR-007、`DIST-01`（仅「macOS 26.0+ 构建配置」一项）、`CORE-01` 回归（`TC-CORE-01`，注入级）
> **结论**：正式工程已以 `macOS 26.0` 为部署目标、以 Swift 6 语言模式编译；M0 壳层源码未改，自动化验证的每一项结果与同日改动前的对照相同。**本地构建与启动/退出门禁通过（Pass）**。物理交互、目视与 `macOS 26.x` 实机运行 **未执行**。本报告不构成 M2 门禁或发布授权。

---

## 1. 范围

| 文件 | 改动 |
|---|---|
| `WeavePivot.xcodeproj/project.pbxproj` | 工程级 Debug 与 Release 两套配置：`MACOSX_DEPLOYMENT_TARGET` `14.4 → 26.0`，`SWIFT_VERSION` `5.0 → 6.0`（应用与测试两个目标都继承这两项） |
| `Tests/Unit/ShellStateTests.swift` | 新增 1 项编译期契约测试 `testStateMachineIsSendableAndRunsOffTheMainActor` |
| `verify-m0.py` | 环境说明里写死的 `14.4` 改为从工程读取；新增 ADR-007 基线门禁；记录工作区是否有未提交改动 |

- **没有改动**：`WeavePivot/App/` 下 9 个 Swift 文件、`Localizable.xcstrings` 与共享 Scheme。三者在 [before](m2-shell-swift6/before/source-sha256.json)、[after](m2-shell-swift6/after/source-sha256.json) 与 11-17 的清单里 SHA-256 相同。Swift 6 模式下它们零错误零警告，所以没有并发问题需要修。
- **不在这一刀内**：正式 Bundle ID、Developer ID 签名与公证（ADR-008）、品牌菜单栏图标、`@Observable` 迁移（ADR-007 第 2 条）、`DesignSystem/`、`WeavePluginKit/`、织岛模块。`poc/` 未触碰，正式工程不引用它。

---

## 2. 实测硬件与工具链

- **设备**：MacBook Pro（`Mac16,8`，Apple M4 Pro 12 核，24 GB），`arm64`。
- **系统与工具链**：macOS `27.2.1`（Build `26B131`），Xcode `27.2`（Build `27B52`），Swift `6.4.2`。11-17 的 M0 证据取自 macOS `27.0.1`，系统此后升级过，所以动手前先在今天的系统上跑了一遍对照。
- **源码快照**：基准提交 `d37054a` 加未提交改动（[environment.json](m2-shell-swift6/after/environment.json) 的 `uncommittedSourceChanges` 为 `true`）。数字对应 [after/source-sha256.json](m2-shell-swift6/after/source-sha256.json)，不对应 `d37054a` 本身。这些改动随后与本报告在同一次提交里入库，提交里的源码与该清单逐个一致。
- **构建形态**：Debug，本地 Ad-hoc 签名，无沙盒，`LSUIElement`；权限只有 Debug 的 `get-task-allow`。

---

## 3. 执行的命令与结果

三条命令都在仓库根目录执行，退出码都是 `0`。两次 `verify-m0.py` 之前都删掉了它自己的 `.build/m0/AppDerivedData` 与 `.build/m0/TestDerivedData`，所以都是从零构建。

```bash
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m2-shell-swift6/before   # 改动前对照，00:16 结束
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m2-shell-swift6/after    # 改动后，00:48 结束
bash docs/testing/reports/2026-11-25/m2-shell-swift6/supplementary-checks/run.sh              # 补充检查，01:17 结束
```

| 检查项 | 改动前对照 | 改动后 | 证据 |
|---|---|---|---|
| 编译器实际收到的参数 | `-swift-version 5`、`-target arm64-apple-macos14.4` | `-swift-version 6`、`-target arm64-apple-macos26.0` | [before](m2-shell-swift6/before/build.log) · [after](m2-shell-swift6/after/build.log) |
| Xcode Debug 构建 | `exit 0` | `exit 0`，Swift 编译器 0 错误 0 警告 | 同上 |
| 工程解析出的设置与产物 `minos` | 未记录（旧脚本不查） | Debug 与 Release、两个目标均为 `26.0` / `6.0`；产物三个 Mach-O 均为 `minos 26.0` | [adr-007-baseline.json](m2-shell-swift6/after/adr-007-baseline.json) |
| 非托管单元测试 | 12 / 12 | **13 / 13**，0 失败，0 跳过 | [before](m2-shell-swift6/before/test-summary.json) · [after](m2-shell-swift6/after/test-summary.json) · [tests.log](m2-shell-swift6/after/tests.log) |
| `codesign --verify --strict --verbose=2` | `exit 0` | `exit 0` | [signature.log](m2-shell-swift6/after/signature.log) |
| `codesign -d --entitlements - --xml` | 仅 `get-task-allow` | 仅 `get-task-allow` | [entitlements-summary.json](m2-shell-swift6/after/entitlements-summary.json) |
| `<WeavePivot> --smoke` × 3 | 每轮 25 / 25 | 每轮 **25 / 25**；25 个检查项的名称与结果和对照逐条相同 | [run-1](m2-shell-swift6/after/native-run-1.jsonl) · [run-2](m2-shell-swift6/after/native-run-2.jsonl) · [run-3](m2-shell-swift6/after/native-run-3.jsonl) |
| `<WeavePivot> --negative-control` | `exit 1` | `exit 1`，故意失败没有被吞掉 | [negative-control.jsonl](m2-shell-swift6/after/negative-control.jsonl) |
| 结束后 `pgrep -x WeavePivot` | 0 个残留进程 | 0 个残留进程 | [before](m2-shell-swift6/before/console.log) · [after](m2-shell-swift6/after/console.log) |

`before/` 目录由改动前的脚本生成，其中 `environment.json` 的 `provisionalTarget` 等字段是旧脚本的手写说明，对那次运行而言属实。

---

## 4. 补充检查（12 步，全部符合预期）

脚本 [run.sh](m2-shell-swift6/supplementary-checks/run.sh)，输出 [output.log](m2-shell-swift6/supplementary-checks/output.log)。所有植入都做在 `.build/` 下的临时副本里，工作区只读；每一步都停在编译阶段或脚本的基线门禁，不启动应用。

| 步骤 | 做了什么 | 预期 | 实际 |
|---|---|---|---|
| P1 | 用 Release 配置编译工作区 | 通过 | `exit 0`；`-swift-version 6`；`arm64` 与 `x86_64` 两个切片均 `minos 26.0`；0 警告 |
| N1 | 在应用源码里植入一个未加保护的全局变量 | 失败 | `exit 65`，`[#MutableGlobalVariable]` |
| N1′ | 同一份植入源码，命令行加 `SWIFT_VERSION=5.0` | 通过 | `exit 0` |
| N2 | `ShellState` 去掉 `Sendable`，全部 13 项测试 | 失败 | `exit 65`，新增测试 3 处报错 |
| N2′ | 同一植入，只保留原有 12 项测试 | 通过 | `exit 0` |
| N3 | `apply` 标 `@MainActor`、测试类也标 `@MainActor`，全部 13 项测试 | 失败 | `exit 65`，新增测试 1 处报错 |
| N3′ | 同一植入，只保留原有 12 项测试 | 通过 | `exit 0` |
| N4 | 命令行加 `SWIFT_DEFAULT_ACTOR_ISOLATION=MainActor`，只保留原有 12 项测试 | 失败 | `exit 65`，`XCTestCase` 子类的 3 个继承构造器隔离不一致 |
| G1 | 只在应用目标上设 `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`，全部 13 项测试 | 通过（已知缺口） | `exit 0`，只有 `WeavePivot` 模块带上了该参数 |
| N5 | `verify-m0.py`：Release 的部署目标改回 `14.4` | 构建前失败 | `exit 1`，没有产生构建日志 |
| N6 | `verify-m0.py`：Debug 里混入 `OTHER_SWIFT_FLAGS = "-swift-version 5"` | 构建后失败 | `exit 1`，日志里的语言模式是 `5` |
| N7 | `verify-m0.py`：往构建产物里放一个按 `14.4` 编译的 dylib | 失败 | `exit 1` |

- **N1 / N1′**：严格并发检查确实在这个工程里生效，第 3 节的「0 错误」不是检查没开。
- **N2–N3′**：新增测试拦住两种写在源码里的退化（状态机丢掉 `Sendable`、被绑到主线程），原有 12 项都拦不住。
- **N4**：工程级开启默认主线程隔离会让测试目标编译失败。这是原有文件就有的行为，不是新测试带来的。
- **G1**：同一个设置如果只加在应用目标上，应用与全部测试照常编过，应用里的 `ShellState` 却已绑定主线程。`ShellState.swift` 由两个目标各编一遍，测试目标看不到应用目标的设置。**目前没有任何检查能发现这一点。**
- **N5–N7**：`verify-m0.py` 新门禁的三个分支都会以退出码 `1` 失败。

---

## 5. 短时资源采样（不作验收）

3 轮独立 Debug 启动 × 每轮 3 个约 3 秒的空闲区间，各 9 组样本。

| | 进程 CPU（最小 / 中位 / 最大） | 常驻内存（最小 / 中位 / 最大） |
|---|---|---|
| 改动前对照 | `0.027%` / `0.040%` / `1.885%` | `89.14` / `91.56` / `91.80 MiB` |
| 改动后 | `0.013%` / `0.042%` / `1.941%` | `89.03` / `91.67` / `91.97 MiB` |

两次的中位数之差小于单次运行内部的波动。Debug 构建的短采样，不声明预算达标、无泄漏或 Release 表现。原始数据：[before](m2-shell-swift6/before/resource-summary.json) · [after](m2-shell-swift6/after/resource-summary.json)。

---

## 6. 未执行与证据边界

- **在 `macOS 26.x` 上运行：未执行。** 本机是 `27.2.1`。`minos 26.0` 是产物声明的下限，没有在 26.0 上启动过。
- **物理点击、按键分发与目视：未执行。** 冒烟里的打开、设置、退出仍是 `sendAction` 注入。运行期间没有人看屏幕，没有截图，也没有比较改动前后的窗口外观。
- **无障碍与外观组合：未执行。** VoiceOver、降低透明度、减少动态效果、增加对比度、深浅色都没有走查；壳层视图源码未变。
- **Release 产物只编译，未运行**；`x86_64` 切片未运行。
- **`TC-CORE-02`、`TC-DIST-01`：未执行。** Developer ID 签名与公证未接入。
- **Instruments、能耗、长时运行、启动延迟：未执行。**
- CI 未接入。工具链关于 CoreSimulator 版本与 AppIntents 元数据提取的提示原样保留在日志里。

---

## 7. 公开 API、权限与数据处理

- **API**：应用没有新增任何 API 调用。验证脚本新用到 `xcodebuild -showBuildSettings -json` 与 `xcrun vtool -show-build`，都是 Xcode 自带的公开命令行工具。
- **权限**：无变化。没有新增权限声明，没有调用会触发授权提示的接口。
- **数据**：无网络请求，无第三方依赖，不读取剪贴板、截图或用户文件。证据经脚本脱敏；整个 `2026-11-25/` 目录检索用户名、主目录路径与主机名，均为 0 处。

---

## 8. 已知局限与回滚

- **契约测试看不到只加在应用目标上的构建设置**（第 4 节 G1）。它编译的是测试目标里的那份 `ShellState.swift`，也只约束 `ShellState` 及其动作与效果类型，不约束 `App/` 里其余类型的隔离方式。
- 基线门禁只检查 `Contents/MacOS/` 下的 Mach-O。工程目前没有内嵌框架；以后有了要把 `Contents/Frameworks/` 加进去。
- 增量构建的日志里没有编译参数，门禁对语言模式的日志检查此时为空；构建设置与产物 `minos` 两项不受影响。
- 部署目标升到 `26.0` 后，`macOS 14.4–25.x` 无法再启动这个应用。这是 ADR-007 的决定。

回滚。代码、文档与证据在同一次提交里（父提交是 `d37054a`），有两种退法。

撤销整次提交，文档与证据一并撤销：

```bash
git revert --no-edit "$(git log --diff-filter=A --format=%H -- docs/testing/reports/2026-11-25/M2-SHELL-SWIFT6.md)"
```

只把三个代码文件退回 `d37054a`，保留文档与证据。退回后的三个文件就是第 3 节「改动前对照」所验证的那一份，`verify-m0.py` 也随之回到没有基线门禁的旧版：

```bash
git checkout d37054a -- WeavePivot.xcodeproj/project.pbxproj Tests/Unit/ShellStateTests.swift verify-m0.py
```

两种退法之后都清掉旧的构建产物：

```bash
rm -rf .build/m0/AppDerivedData .build/m0/TestDerivedData
```
