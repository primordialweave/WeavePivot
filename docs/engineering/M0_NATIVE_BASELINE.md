# 织枢 WeavePivot — M0 原生应用壳层开发基线说明

> **文档版本**：V2.0 正式定稿 · **最后更新**：2026-11-26 · **实测报告**：[M0-NATIVE-SHELL.md](../testing/reports/2026-11-17/M0-NATIVE-SHELL.md)（11-17，部署目标 `14.4`、Swift 5 模式）· [M2-SHELL-SWIFT6.md](../testing/reports/2026-11-25/M2-SHELL-SWIFT6.md)（11-25，部署目标 `26.0`、Swift 6 模式）· [M2-BUNDLE-OBSERVABLE.md](../testing/reports/2026-11-25/M2-BUNDLE-OBSERVABLE.md)（11-25，正式 Bundle ID、`@Observable`）· [M2-DESIGN-TOKENS.md](../testing/reports/2026-11-25/M2-DESIGN-TOKENS.md)（11-25，语义令牌）· [M2-UNBLOCKED-FOUNDATIONS.md](../testing/reports/2026-11-25/M2-UNBLOCKED-FOUNDATIONS.md)（11-25，桥接与图标、`WeavePluginKit`/`PluginRegistry`、`CORE-02` 全局快捷键）· [M2-DECISIONS-AND-TOKENS-AA.md](../testing/reports/2026-11-25/M2-DECISIONS-AND-TOKENS-AA.md)（11-25，裁决落地与 WCAG AA 修复）· [M2-ASSETS-AND-COMPONENTS.md](../testing/reports/2026-11-25/M2-ASSETS-AND-COMPONENTS.md)（11-25，品牌资产与 12 组件）· [M2-ISLAND-STAGE.md](../testing/reports/2026-11-25/M2-ISLAND-STAGE.md)（11-25，菜单栏图标放大与织岛正式舞台）· [M3-STORAGE-CLIPBOARD.md](../testing/reports/2026-11-25/M3-STORAGE-CLIPBOARD.md)（11-25，织岛右缘修复与 M3 SQLite FTS5 + 剪贴板中枢）· [M4-CAPTURE-DESK.md](../testing/reports/2026-11-25/M4-CAPTURE-DESK.md)（11-25，M4 TaskEngine + 区域截图 + 织台闭环）· [M5-HARDENING.md](../testing/reports/2026-11-25/M5-HARDENING.md)（11-25，M5 Stage 1）· [M5-SIGNATURE-POLISH.md](../testing/reports/2026-11-25/M5-SIGNATURE-POLISH.md)（11-25，M5 Stage 2）· [M5-V01-COMPLETE.md](../testing/reports/2026-11-26/M5-V01-COMPLETE.md)（11-26，M5 Stage 3 V0.1 规格收官）· [M6-FLOW-AND-TOOLBOX.md](../testing/reports/2026-11-26/M6-FLOW-AND-TOOLBOX.md)（11-26，M6 V0.2 织流预设、安全归档转换工具箱与场景织席）· [M7-CONFIGURABLE-FLOW.md](../testing/reports/2026-11-26/M7-CONFIGURABLE-FLOW.md)（11-26，M7 V0.3 可配置串行织流编排器、轻量规则建议与织岛动态指令）· [M8-V10-RELEASE-READINESS.md](../testing/reports/2026-11-26/M8-V10-RELEASE-READINESS.md)（11-26，M8 V1.0 旗舰稳定性、1,200 条 FTS5 性能、自愈、无障碍与 Hardened Release 收官）
> **当前状态（2026-11-26）**：M2–M8 已全部分批本地提交（未 push；`DOCK-01` 仍为未验证 Conditional 项，`EXT-01` 归属 V1.x）。**88** 项非托管测试与 **3×51** 项冒烟全部 **0** 编译警告通过，双架构 Release（Hardened Runtime + 零调试权限残留 + `.zip`/`.sha256`）通过（签名仍为本地 Ad-hoc）。

---

## 1. 当前 M0 基线范围

仓库根目录下的 `WeavePivot.xcodeproj` 已构建最小可复现的 SwiftUI + AppKit 原生应用壳层：
- 包含系统菜单栏常驻状态项、唯一可复用的主窗口壳层（Hub）、偏好设置窗口（Settings）与安全退出（Quit）；
- 内部状态由纯值类型状态机 `ShellState`（位于 `WeavePivot/App/ShellState.swift`）驱动，不耦合任何 `poc/` 实验代码、剪贴板监听、屏幕捕获或本地隐私存储服务。

---

## 2. 本地编译、运行与自动化验证命令

在仓库根目录下可直接执行：

```bash
# 1. 编译普通 Debug 开发包
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/m0/AppDerivedData build

# 2. 手动启动应用壳层体验菜单栏与双语切换
open .build/m0/AppDerivedData/Build/Products/Debug/WeavePivot.app

# 3. 执行完整自动化验证：基线门禁（部署目标、语言模式、Bundle ID）+ 构建 + 非托管单元测试 + 签名权限检查 + 3 轮冒烟
#    （会启动应用 4 次并短暂显示壳层窗口）
python3 verify-m0.py
```

---

## 3. 交互行为与验证机制说明

1. **窗口与菜单行为**：启动后仅在系统菜单栏生成图标，不主动弹窗抢焦；点击菜单打开主窗口或设置窗口时自动复用同一实例；关闭窗口仅隐藏界面并保持菜单栏常驻，执行「退出（`⌘Q`）」则干净销毁所有可见壳层窗口、移除状态栏项并终止进程。
2. **多语言即时生效**：设置窗口支持切换「跟随系统 / English / 简体中文」，菜单栏与窗口标题无需重启即刻刷新（M0 阶段仅保存在进程内存中，M3 起接入正式偏好持久化）。
3. **测试产物严格隔离**：Xcode 在构建测试包时可能注入测试专用权限（Testing Entitlements）；`verify-m0.py` 将普通应用构建于 `AppDerivedData`、非托管单元测试构建于独立的 `TestDerivedData`，并对普通应用执行严格的 `codesign --xml` 权限白名单校验，杜绝将测试包当作正式开发包验收。
4. **负向对照防误判**：自动化冒烟在 Debug 模式下注入原生 Selector 校验，并专门运行 `--negative-control` 确保当断言失败时进程必然返回退出码 `1`，防止 `NSApplication.terminate` 吞掉错误码造成假通过。
5. **ADR-007 基线门禁（2026-11-25 起）**：脚本不再手写部署目标，而是从工程读出 Debug 与 Release 两套配置下两个目标的 `MACOSX_DEPLOYMENT_TARGET` 与 `SWIFT_VERSION`，再核对产物内每个 Mach-O 的 `minos` 和编译日志里实际传给编译器的 `-swift-version`，结果写入证据目录的 `adr-007-baseline.json`。任何一处不是 `26.0` / Swift 6 即以退出码 `1` 结束。增量构建时日志里没有编译参数，最后一项只能证伪。同日起门禁也核对 Bundle ID：工程设置、产物 `Info.plist` 与应用运行时自报的三处都要等于期望值。
6. **视图更新检查（2026-11-25 起）**：冒烟在切换语言前后让两个窗口的 SwiftUI 内容各把自己画进位图并比较字节，确认视图跟着状态重画。它不截屏、不涉及权限；只证明重画，不证明画的是哪几个字。

---

## 4. 向 V2.0 定稿配置的迁移状态

| 配置项 | M0（2026-11-17） | 现状（2026-11-25） | 说明 |
|---|---|---|---|
| 部署目标 | `14.4` | **`26.0`** | ADR-007；Debug 与 Release、应用与测试两个目标一致 |
| Swift 语言模式 | Swift 5 | **Swift 6** | ADR-007；数据竞争检查为错误级 |
| Bundle ID | `local.weavepivot.development` | **`com.willxue.pw.weavepivot`** | 维护者 2026-11-25 指定；测试目标为 `….tests`。偏好与系统授权按标识归属，旧标识名下的不会带过来 |
| 签名 | 本地 Ad-hoc，无团队 | 未变 | ADR-008 的 Developer ID 签名与公证未接入 |
| 菜单栏图标 | SF Symbol `square.stack.3d.up` | **品牌 `26×16 pt` 矢量 SVG 模板** | 收紧 `viewBox` 并改用 `NSStatusItem.variableLength`；真机浅/深色目视待核验 |
| 响应式状态 | `ObservableObject` | **`@Observable`** | ADR-007 第 2 条；`ApplicationController` 只有 `state` 被视图观察 |

部署目标与语言模式的升级没有改动壳层源码（Swift 6 模式下零错误零警告）；之后的 `@Observable` 迁移改了 `ApplicationController.swift`、`ShellViews.swift` 与冒烟代码，其余 6 个文件仍与 11-17 的证据清单一致。测试目标新增 1 项编译期契约测试（`ShellState` 必须是 `Sendable` 且不绑定主线程）。
