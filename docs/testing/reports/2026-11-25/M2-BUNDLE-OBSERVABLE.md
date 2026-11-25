# M2 第二刀 — 正式 Bundle ID 与 `@Observable` 迁移实测报告

> **执行日期**：2026-11-25（09:41–12:58 CST） · **关联**：ADR-007 第 2 条（`@Observable`）、`CORE-01` 回归（`TC-CORE-01`，注入级）、`DIST-01`（仅 Bundle ID 一项）
> **结论**：应用标识已是 `com.willxue.pw.weavepivot`（测试目标 `.tests`），壳层状态改由 Observation 框架驱动，行为不变。**本地构建与启动/退出门禁通过（Pass）**：单测 13/13，冒烟 3×27，27 个检查项与同日改动前的对照逐条相同。物理交互、目视与 `macOS 26.x` 实机运行 **未执行**。改动与本报告在同一次提交里入库，未推送。

---

## 1. 范围

| 文件 | 改动 |
|---|---|
| `WeavePivot.xcodeproj/project.pbxproj` | `PRODUCT_BUNDLE_IDENTIFIER` 4 处：应用 `local.weavepivot.development` → `com.willxue.pw.weavepivot`，测试 `….development.tests` → `com.willxue.pw.weavepivot.tests` |
| `WeavePivot/App/ApplicationController.swift` | `ObservableObject` + `@Published` → `@Observable`；不参与界面的三个属性标 `@ObservationIgnored`；`import SwiftUI` 换成 `import Observation` |
| `WeavePivot/App/ShellViews.swift` | 两处 `@ObservedObject var controller` → `let controller` |
| `WeavePivot/App/ShellSmokeHarness.swift` | 新增 2 项「视图跟着状态重画」检查；首条记录带上运行时的 Bundle ID（仅 Debug） |
| `verify-m0.py` | 基线门禁加 Bundle ID：工程设置（Debug 与 Release、两个目标）、产物 `Info.plist`、运行时自报三处都要等于期望值 |
| `docs/engineering/ARCHITECTURE.md`、`M0_NATIVE_BASELINE.md`、`EXECUTION_CHECKLIST.md`、`HANDOFF.MD` | 现行写法与状态 |

- **Bundle ID 的来源**：维护者 2026-11-25 指定。`@Observable` 现在就迁，是主会话受维护者委托作的决定。
- **没有改动**：`ShellState.swift`（两个目标各编一遍的那个文件）、其余 5 个壳层文件、`Localizable.xcstrings`、`docs/testing/reports/` 下已归档的证据、`poc/` 各实验包的 `local.weavepivot.poc.*`。
- **不在这一刀内**：Developer ID 签名与公证（ADR-008）、品牌图标、`DesignSystem/`。

### 1.1 换 Bundle ID 的后果

偏好设置、窗口状态与系统授权（隐私与安全性里的各项）都按 Bundle ID 归属，换了之后系统把它当成另一个应用。壳层自己不存任何东西（源码里没有 `UserDefaults` 等持久化调用），目前也不申请任何权限，所以**现在没有可丢的数据**。本机留有旧标识的痕迹，我没有清理：`~/Library/Preferences/local.weavepivot.development.plist`，以及 LaunchServices 里 18 条指向旧构建路径的登记。等到有了持久化与授权（M3 起），再换标识就要做迁移，所以这件事宜早不宜迟。

---

## 2. 为什么先加检查再迁移

原有 25 项冒烟只看 AppKit 一侧（菜单项标题、窗口标题），而这两处由 `relabel()` 直接赋值，不经过观察机制。迁移弄坏 SwiftUI 的视图更新时，25 项会照样全过。所以先加 2 项检查，在旧实现上确认通过，再迁移：

- **做法**：把界面切到英文，等视图画稳后让它把自己画进位图（`NSView.cacheDisplay(in:to:)`）；切到中文，再画一次；两次的字节有足够差异才算通过。这是视图自己绘制，不是截屏，不涉及任何权限。
- **它能证明什么**：视图在状态变化后重画了。**证明不了**画出来的是哪几个字；字符串本身仍由菜单与窗口标题的检查覆盖。
- **它确实拦得住**：第 4 节 N1 把被观察的属性标成 `@ObservationIgnored`，原有 25 项全过，只有这 2 项失败。

---

## 3. 实测硬件、命令与结果

- **设备与工具链**：MacBook Pro（`Mac16,8`，Apple M4 Pro，24 GB），macOS `27.2.1`（`26B131`），Xcode `27.2`，Swift `6.4.2`。
- **源码快照**：取证时是 `7a6c901` 加当时还没有提交的改动（[environment.json](m2-bundle-observable/after/environment.json) 的 `uncommittedSourceChanges` 为 `true`）；数字对应 [after/source-sha256.json](m2-bundle-observable/after/source-sha256.json)。这些改动随后与本报告在同一次提交里入库，提交里的源码与该清单逐个一致。对照 `before/` 是 `7a6c901` 只加上新检查（其余代码与 `7a6c901` 一致，运行前用 `git diff --quiet` 确认）。

三条命令都在仓库根目录执行，退出码都是 `0`；两次 `verify-m0.py` 都是删掉构建目录后从零构建。

```bash
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m2-bundle-observable/before   # 12:47 结束
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m2-bundle-observable/after    # 12:54 结束
bash docs/testing/reports/2026-11-25/m2-bundle-observable/supplementary-checks/run.sh              # 12:58 结束
```

| 检查项 | 改动前对照 | 改动后 | 证据 |
|---|---|---|---|
| Xcode Debug 构建 | `exit 0` | `exit 0`，Swift 编译器 0 错误 0 警告 | [build.log](m2-bundle-observable/after/build.log) |
| 工程里的 Bundle ID（Debug 与 Release） | `local.weavepivot.development`（`.tests`） | `com.willxue.pw.weavepivot`（`.tests`） | [adr-007-baseline.json](m2-bundle-observable/after/adr-007-baseline.json) |
| 产物 `Info.plist` 的 `CFBundleIdentifier` | 未记录（旧脚本不查） | `com.willxue.pw.weavepivot` | 同上 |
| 运行时 `Bundle.main.bundleIdentifier` | `local.weavepivot.development` | `com.willxue.pw.weavepivot` | [run-1](m2-bundle-observable/after/native-run-1.jsonl) 首行 |
| 部署目标、语言模式、产物 `minos` | `26.0` / Swift 6 | 未变 | [adr-007-baseline.json](m2-bundle-observable/after/adr-007-baseline.json) |
| 非托管单元测试 | 13 / 13 | **13 / 13** | [test-summary.json](m2-bundle-observable/after/test-summary.json) |
| `codesign --verify --strict`、权限 | 通过；仅 `get-task-allow` | 通过；仅 `get-task-allow` | [signature.log](m2-bundle-observable/after/signature.log) · [entitlements-summary.json](m2-bundle-observable/after/entitlements-summary.json) |
| `--smoke` × 3 | 每轮 27 / 27 | 每轮 **27 / 27**，检查项逐条相同 | [run-1](m2-bundle-observable/after/native-run-1.jsonl) · [run-2](m2-bundle-observable/after/native-run-2.jsonl) · [run-3](m2-bundle-observable/after/native-run-3.jsonl) |
| 两项视图检查的差异字节数 | 主窗口 `3940`，设置窗口 `2820` | 主窗口 `3940`，设置窗口 `2820` | 同上 |
| `--negative-control` | `exit 1` | `exit 1` | [negative-control.jsonl](m2-bundle-observable/after/negative-control.jsonl) |
| 结束后残留进程 | 0 | 0 | [console.log](m2-bundle-observable/after/console.log) |
| 运行期间应用对辅助功能、屏幕录制授权的查询 | 0 次 | 0 次 | [privacy-log-summary.txt](m2-bundle-observable/after/privacy-log-summary.txt) |

差异字节数在迁移前后、三轮之间完全相同，说明两种实现最终画出的中英文界面逐字节一致（在这项检查的噪声阈值之内）。主窗口重画约在状态变化后 `380 ms` 被观察到，设置窗口约 `30 ms`，迁移前后相同；主窗口为什么慢没有查。

短时资源采样（Debug，不作验收）：CPU 中位数 `0.046%` → `0.038%`，常驻内存中位数 `105.4` → `102.8 MiB`，差别在单次运行的波动之内。常驻内存比上一刀的 `91.7 MiB` 高，是因为新检查在进程里分配了位图；对照与改动后都带这项检查，可以互比，不能与上一刀比。

---

## 4. 负向对照（4 步，全部符合预期）

脚本 [run.sh](m2-bundle-observable/supplementary-checks/run.sh)，输出 [output.log](m2-bundle-observable/supplementary-checks/output.log)。植入都做在 `.build/` 下的临时副本里，工作区只读。

| 步骤 | 做了什么 | 预期 | 实际 |
|---|---|---|---|
| P1 | 工作区现状构建并跑一次冒烟 | 通过 | 27 / 27 |
| N1 | 把被观察的 `state` 标成 `@ObservationIgnored`（观察失效） | 失败，且只有 2 项视图检查失败 | 25 过 2 败，两项的差异字节数都是 `0` |
| N2 | `verify-m0.py`：Debug 的应用标识改回 M0 的 | 构建前失败 | `exit 1`，没有产生构建日志 |
| N3 | `verify-m0.py`：只把 Release 的测试标识改掉 | 构建前失败 | `exit 1` |

---

## 5. 未执行与证据边界

- **在 `macOS 26.x` 上运行：未执行。** 本机是 `27.2.1`。
- **物理点击、按键分发与目视：未执行。** 设置窗口里的语言选择器没有被真实操作过；冒烟是直接调用 `apply(.chooseLanguage)`。视图检查比较的是位图字节，没有人看过画面，也没有截图。
- **无障碍与外观组合：未执行。** VoiceOver、降低透明度、减少动态效果、增加对比度、深浅色都没有走查。壳层视图的布局代码未改。
- **Release 产物、`x86_64` 切片：未运行。** 这一刀连 Release 编译也没有单独做（上一刀做过，之后只改了应用层的 Swift 源码与标识）。
- **`TC-CORE-02`、`TC-DIST-01`：未执行。** Developer ID 签名与公证未接入。
- CI 未接入。

---

## 6. 公开 API、权限与数据处理

- **API**：应用新用到 Observation 框架的 `@Observable`、`@ObservationIgnored`（macOS 14 起公开）。Debug 冒烟新用到 `NSView.bitmapImageRepForCachingDisplay(in:)` 与 `cacheDisplay(in:to:)`。脚本新用到标准库 `plistlib` 读产物的 `Info.plist`。
- **权限**：应用的权限声明无变化。位图检查不触发授权：两次 `verify-m0.py` 期间的系统隐私日志里，应用对辅助功能与屏幕录制的查询都是 0 次。
- **走过一次弯路，影响在仓库之外**：视图检查的第一版用了无障碍客户端接口读本进程的界面文字。它在未授权时读得到，但每次运行都会查询辅助功能授权并连接系统的授权提示服务；10:10 那一次，该服务往「隐私与安全性 → 辅助功能」的名单里写了一条记录（查询结果始终是未授权，没有任何权限被授予）。屏幕上是否弹过提示，我看不到。这版代码没有留下，产品源码里检索不到相关接口。详见 `HANDOFF.MD` 第 9 节。
- **数据**：无网络请求，无第三方依赖，不读取剪贴板、截图或用户文件。位图只在进程内比较，不落盘。新证据目录检索用户名、主目录路径与主机名均为 0 处。

---

## 7. 已知局限与回滚

- 视图检查只覆盖「切换语言」这一种状态变化，也只证明重画，不证明内容。
- 视图检查依赖窗口在屏幕上真实绘制，用固定阈值（单字节差大于 24、总数不少于 200）区分噪声，只在这台机器的 2× 屏上跑过。
- `ApplicationController` 上以后新增的属性默认会被观察；不参与界面的要记得标 `@ObservationIgnored`。
- 上一刀报告里的已知缺口 G1（默认主线程隔离只加在应用目标上时没有检查能发现）仍在。

回滚。代码、文档与证据在同一次提交里，父提交是 `7a6c901`：

```bash
git revert --no-edit "$(git log --diff-filter=A --format=%H -- docs/testing/reports/2026-11-25/M2-BUNDLE-OBSERVABLE.md)"
```

```bash
rm -rf .build/m0/AppDerivedData .build/m0/TestDerivedData
```

- 撤销后的代码就是 `7a6c901`，也就是上一刀提交前验证过的那一份。
- 语义令牌是紧接着的下一次提交，两次提交改了几份相同的文档。它还在的时候要先撤销它（命令在语义令牌那一刀的报告里），再撤销这一次。顺序反过来，代码、工程文件与证据能自动合并，但 `HANDOFF.MD`、`EXECUTION_CHECKLIST.md`、`M0_NATIVE_BASELINE.md` 三份文档会冲突（提交前用 `git merge-tree` 模拟过）。
