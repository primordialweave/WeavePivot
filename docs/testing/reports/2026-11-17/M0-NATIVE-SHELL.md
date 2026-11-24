# M0 — 根工程原生 Xcode 应用壳层实测报告

> **执行日期**：2026-11-17 · **中文整理归档**：2026-11-18
> **阶段门禁结论**：**本地开发构建与启动/退出门禁通过（Pass）**。根目录原生壳层已完成编码、编译、非托管单元测试及真机多轮启动/退出冒烟验证。（注：正式发布签名公证、全局快捷键 `CORE-02` 与完整 VoiceOver 手测在后续 M2–M5 里程碑独立验收。）

---

## 1. 验证范围与输入依据

- **覆盖需求**：`CORE-01` 核心生命周期、系统菜单栏常驻入口、窗口单例复用、应用内菜单快捷键等价操作（`⌘O` / `⌘,` / `⌘Q`）与中英双语即时切换。
- **代码边界**：仅包含纯壳层状态机与原生窗口/菜单适配器，未导入任何 `poc/` 实验代码、业务模块或隐私数据服务。

---

## 2. 实测硬件与编译配置事实

- **测试设备**：MacBook Pro（`Mac16,8`，Apple M4 Pro 12 核，24 GB 内存），架构 `arm64`。
- **系统与工具链**：macOS `27.0.1`（Build `26A434`），Xcode `27.2`（Build `27B52`），Swift `6.4.2` 编译器（M0 工程使用 Swift 5 语言模式）。脱敏环境记录见 [environment.json](m0-shell/environment.json)，源码哈希快照见 [source-sha256.json](m0-shell/source-sha256.json)（基于基准提交 `354bf88`）。
- **工程 Target 结构**：仅含 `WeavePivot` 主应用与无宿主依赖的 `WeavePivotTests`（直接编译纯值类型 `ShellState`，不启动宿主 UI）。
- **M0 临时开发配置说明**：采用 `macOS 14.4` 临时开发基线、Bundle ID `local.weavepivot.development`、`LSUIElement=true`、本地 Ad-hoc 签名、无沙盒；普通 Debug 包仅含 `com.apple.security.get-task-allow=true`。（按 V2.0 定稿 ADR-007/008，M2 阶段将统一升级至 `macOS 26.0+` 与正式签名标识。）

---

## 3. 实际执行命令与验证证据

在仓库根目录执行总控验证脚本并以 **退出码 `0`** 完成：

```bash
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-17/m0-shell
```

内部执行的精确构建与检查结果汇总如下：

| 检查项 / 执行命令 | 实际观测结果 | 归档证据链接 |
|---|---|---|
| Xcode Debug 普通应用编译 | `exit 0`，原生 `.app` 编译成功 | [build.log](m0-shell/build.log) |
| Xcode 非托管单元测试（`TestDerivedData` 隔离） | **12 / 12 通过，0 失败，0 跳过** | [tests.log](m0-shell/tests.log)、[test-summary.json](m0-shell/test-summary.json) |
| `codesign --verify --strict --verbose=2` | `exit 0`，严格签名校验通过 | [signature.log](m0-shell/signature.log) |
| `codesign -d --entitlements - --xml` | `exit 0`；仅含 Debug `get-task-allow` | [entitlements.log](m0-shell/entitlements.log)、[entitlements-summary.json](m0-shell/entitlements-summary.json) |
| `<WeavePivot> --smoke` × 3 轮独立进程启动 | 每轮均 **25 / 25 通过，0 失败，exit 0** | [run-1](m0-shell/native-run-1.jsonl)、[run-2](m0-shell/native-run-2.jsonl)、[run-3](m0-shell/native-run-3.jsonl) |
| `<WeavePivot> --negative-control` 负向对照 | 按预期触发 1 项故意失败并返回 **`exit 1`**，证明失败不会被吞没 | [negative-control.jsonl](m0-shell/negative-control.jsonl) |
| 运行结束后 `pgrep -x WeavePivot` 残留检查 | `exit 1`（**0 个残留进程**，符合预期） | [process-cleanup.log](m0-shell/process-cleanup.log) |

---

## 4. 观测到的原生行为、资源采样与边界说明

- **原生生命周期表现**：被动启动仅创建状态栏图标而不主动弹窗；重复点击「打开」或「设置」均复用同一窗口实例；切换英文与简体中文时菜单与窗口标题免重启实时更新；关闭窗口仅隐藏界面保持常驻；触发退出动作后干净移除状态栏项、关闭所有可见壳层窗口并终止进程。
- **短时资源基线采样**（3 轮独立 Debug 启动 × 每轮 3 个约 `3.0–3.2s` 空闲区间，共 9 组样本，详见 [resource-summary.json](m0-shell/resource-summary.json)）：
  - **进程 CPU 占用**：最小值 `0.0058%`，中位数 **`0.0503%`**，最大值 `1.4571%`
  - **常驻内存（RSS）**：最小值 `91.03 MiB`，中位数 **`91.25 MiB`**，最大值 `91.38 MiB`（含 Debug 模式 SwiftUI 首次运行时缓存）
- **已知验证边界与注意事项**：
  1. 物理鼠标点击菜单栏图标、全局快捷键冲突（`TC-CORE-02`）与真实开启 VoiceOver 屏幕阅读器走查在本轮标为 **未执行（Not Run）**；
  2. 工具链提示 CoreSimulator 版本通知不影响 macOS 原生构建与测试；
  3. 已通过隔离 `AppDerivedData` 与 `TestDerivedData` 解决 Xcode 测试构建注入额外测试权限的问题，并使用 `--xml` 解决 `codesign` 权限树解析问题。
- **隐私与回滚**：全程无网络请求、无第三方依赖、无剪贴板/截图/用户文件读取；如需回滚，直接还原对应提交并清理被忽略的 `.build/` 目录即可。

---

## 5. 证据边界补充（2026-11-19 复审时自 11-17 原始英文报告恢复）

- `TC-CORE-01` 的打开/设置/退出均为 `sendAction` 注入，**不是物理点击**；应用聚焦后的按键分发 **未执行**。语言切换仅为内存态，不是最终偏好持久化。
- VoiceOver 树与顺序、高对比度、深浅色外观与纯键盘视觉走查 **未执行**；无运行截图，未与原型做视觉比对。
- 资源采样为 Debug 构建短采样，不声明预算达标、无泄漏、p95 或 Release 表现；唤醒、GPU、能耗、Instruments、长时运行与启动延迟 **未执行**。
- 工具链提示 CoreSimulator `1171.7.0` 低于 `1174.21.0`（模拟器支持被禁用）及 AppIntents 元数据提取跳过，均原样保留，不声明无警告环境。
- CI 未接入；本地 M0 门禁通过**不构成 M2 或发布授权**。
