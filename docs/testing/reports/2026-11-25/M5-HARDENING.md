# M5 Stage 1（V0.1 完整性、离线配置持久化、安全加固与发布流水线）实测报告

- **日期**：2026-11-25
- **分支 / 基线**：`codex/poc-notch-window`（M2/M3/M4 已分别本地提交为 `f33e784`、`9224ab5`、`c6779c7`；本次 M5 增量改动留在工作区等待审阅后提交）
- **实测环境**：MacBook Pro（`Mac16,8`，Apple M4 Pro，24 GB 内存），`macOS 27.2.1`（`26B131`），`Xcode 27.2`，`Swift 6.4.2`
- **关联需求与用例**：`CORE-01`、`CORE-02`、`CLIP-02`、`CAP-01`、`DESK-02`、`DATA-01`、`A11Y-01`、`DIST-01`；`TC-CORE-01/02`、`TC-CLIP-05`、`TC-DATA-01`、`TC-DESK-04`、`TC-SEC-01/02`、`TC-A11Y-01`、`TC-DIST-01`

---

## 1. 交付内容清单

1. **离线偏好设置与自定义快捷键持久化（`CORE-01` / `CORE-02` / `CLIP-02`）**：
   - 新增 [SettingsStore.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/Storage/SettingsStore.swift)：`PersistedPreferences` 与 `SettingsStore`（`.persistent` 原子写入 `~/Library/Application Support/WeavePivot/Preferences/settings.json`，目录 `0o700` / 文件 `0o600`；`--smoke` 与单测使用零落盘 `.ephemeral`），自动对保留天数与条数配额做合法范围裁剪。
   - 更新 [IslandStageHost.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/StageHosts/IslandStageHost.swift)：新增可观察 `shortcutStatuses`、`applyCustomShortcuts(_:)`、`rebindShortcut(_:for:)` 与 `resetShortcutsToDefaults()`；隔离模式下注入 `NoOpShortcutRegistrar`，在不注册系统 Carbon 热键的前提下保持完整冲突校验闭环。
   - 更新 [ClipboardStore.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/ClipboardPlugin/ClipboardStore.swift)：新增 `applySettings(_:)` 实时更新排除应用清单、仅内存模式与 `enforceRetention`。

2. **安全边界校验与日志脱敏（`DATA-01` / `TC-SEC-01/02`）**：
   - 新增 [SecurityGuards.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/Security/SecurityGuards.swift)：`PathSafetyGuard`（基于 `lstat`/`stat` 拦截非文件 URL、循环/断裂符号链接与越界路径）与 `LogRedactor`（抹除 `/Users/<name>` 前缀并截断超长载荷）。
   - 已将上述校验接入 [DeskStore.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/DeskPlugin/DeskStore.swift) 与 [CapturePlugin.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/CapturePlugin.swift)。

3. **V0.1 侧栏完整性、设置分栏与全键盘控制（`CORE-01` / `CAP-01` / `TC-DESK-04`）**：
   - 新增 [CaptureHubView.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/CaptureHubView.swift)：展示屏幕录制权限状态标签、快捷截图入口（`⇧⌘6`）及织台内截图条目，无 V0.2 OCR/标注半成品暴露。
   - 更新 [CaptureGeometry.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/CaptureGeometry.swift) 与 [CaptureOverlayWindows.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/CaptureOverlayWindows.swift)：新增 `CaptureSelectionGeometry.nudged(rect:dx:dy:within:)`，框选界面支持方向键 1pt / `Shift` 10pt 微调与回车确认。
   - 更新 [DeskHubView.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/DeskPlugin/DeskHubView.swift)：接入 `⌘A` 全选、`Esc` 清空选择、`Delete` 唤起非破坏确认浮窗。
   - 更新 [ShellViews.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ShellViews.swift)、[ShellWindowController.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ShellWindowController.swift)、[ApplicationController.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ApplicationController.swift)、[Localizable.xcstrings](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Resources/Localizable.xcstrings) 与 [ShellSmokeHarness.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ShellSmokeHarness.swift)：补齐 `captures` 侧栏、通用/剪贴板/快捷键三栏设置（含实时交互录键与冲突提示）、启动恢复偏好与 40 项冒烟检查。

4. **集成/压力/安全测试与分发流水线（`TC-DATA-01` / `TC-CLIP-05` / `DIST-01`）**：
   - 新增 [M5HardeningAndSecurityTests.swift](file:///Users/willxue/will/primordialweave/WeavePivot/Tests/Unit/M5HardeningAndSecurityTests.swift)：覆盖 SQLite 关闭重开持久化、孤儿 Blob 对账、500 条 FTS5 写入与检索耗时、超 10MB 载荷拒收、`SettingsStore` `0o600` 持久化、选区微调钳位及循环符号链接/路径脱敏校验。
   - 新增 [package-release.sh](file:///Users/willxue/will/primordialweave/WeavePivot/scripts/package-release.sh) 与 [RELEASE_DISTRIBUTION.md](file:///Users/willxue/will/primordialweave/WeavePivot/docs/engineering/RELEASE_DISTRIBUTION.md)。

---

## 2. 自动化实测输出

1. **基线门禁、调试构建、单元测试与 3 轮冒烟**：
   - 命令：`python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m5-hardening/after` → **`exit=0`**
   - `build.log`：`exit=0`，**0** 条编译警告。
   - `tests.log`：`exit=0`，**69/69** 项单元测试通过（`M5HardeningAndSecurityTests` 4/4 在 `0.046s` 内通过；全套 69 项 `0.494s`），**0** 条编译警告。
   - 3 轮 `--smoke`：全部 **`40/40` Pass**（0 failed，0 skipped）；空载采样 CPU 为 `1.21%` → **`0.046%`** → **`0.036%`**，常驻内存约 **`159 MB`**（`166,936,576` 字节）。
   - 负向对照：预期 **`exit=1`**。

2. **Release 分发脚本验收（`./scripts/package-release.sh`）**：
   - 结果：`exit=0`，**0** 条 Swift 编译器警告。
   - `lipo -info`：`x86_64 arm64` 双架构齐备。
   - `otool -l`：两个架构 `minos` 均为 `26.0`。
   - `codesign --verify --deep --strict --verbose=2`：`valid on disk`、`satisfies its Designated Requirement`（当前 Ad-hoc 签名）。

3. **安全与残留核查**：
   - `grep -rn "/Users/" WeavePivot Tests`：仅匹配 [SecurityGuards.swift#L63](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/Security/SecurityGuards.swift#L63) 中用于脱敏检测的正则表达式字面量，业务代码与测试夹具 **0** 硬编码用户路径。
   - `pgrep -fl WeavePivot`：0 残留 `--smoke` 进程（仅存先前提起的交互调试实例 `PID 67017`）。
   - `/usr/bin/log show --last 3m ... "weavepivot"`：与 M4 相同，观测到 `--smoke` 启动期系统 `WindowServer` 与 `ManagedTCCDefaults` 被动预检日志，无阻塞性弹窗且全部正常结束。

---

## 3. 未执行（Not Run）的真机物理验收清单

以下真机项目在本阶段自动化运行中保持 **未执行（Not Run）**：
1. 有刘海 MacBook Pro 与外接 4K/2K 混合 DPI 显示器热插拔、Spaces、全屏应用避让与台前调度实机走查（`TC-ISL-01..05`）。
2. `Instruments`（Time Profiler / Allocations / Energy Log）长时采集报告。
3. 真实物理键盘遍历、VoiceOver 朗读顺序及「降低透明度 / 减少动态效果 / 增加对比度」实机逐屏核验（`TC-A11Y-01/02`）。
4. 持真实 Developer ID 证书与 Apple 公证钥匙串 Profile 运行 `./scripts/package-release.sh` 并完成 `notarytool` / `spctl` 验收（`TC-DIST-01`）。
