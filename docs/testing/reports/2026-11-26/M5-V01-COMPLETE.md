# 织枢 WeavePivot — M5 Stage 3：V0.1 G2/G3/G4 规格对齐与完整度收官实测报告

> **测试日期**：2026-11-26 · **分支**：`codex/poc-notch-window`（基线提交 `c6779c7`，本轮含 M5 Stage 1–3 未提交增量）  
> **测试环境**：Apple MacBook Pro（`Mac16,8` / Apple M4 Pro / 24 GB），`macOS 27.2.1`（`26B131`），`Xcode 27.2`，`Swift 6.4.2`  
> **证据目录**：`docs/testing/reports/2026-11-26/m5-v01-complete/after/`

---

## 1. 本阶段交付摘要与需求映射

| 模块 | 关联规格 / ADR / 用例 ID | 完成内容 |
|---|---|---|
| 游离织囊（Floating Pouch） | `ADR-018 #2` | 新增 [FloatingPouchHost.swift](../../../../WeavePivot/WeaveKernel/StageHosts/FloatingPouchHost.swift) 并接入 [IslandStageHost.swift](../../../../WeavePivot/WeaveKernel/StageHosts/IslandStageHost.swift)：拖拽文件快速左右晃动（0.50s 内 3 次 ≥22pt 反转且屏蔽纵向拖动）自动在指针旁安全区唤起 88×88 pt 液态玻璃悬停投递球，投放即触发青玉飞线至织台，松手 0.22s、`Esc` 或进入顶边磁吸区自动收起。 |
| 区域截图标注与无鼠标微调 | `PROTO-CAP-01/02`、`CAP-02`、`TC-CAP-04` | 新增 [CaptureAnnotationEditor.swift](../../../../WeavePivot/Plugins/CapturePlugin/CaptureAnnotationEditor.swift)，升级 [CaptureGeometry.swift](../../../../WeavePivot/Plugins/CapturePlugin/CaptureGeometry.swift)、[CaptureOverlayWindows.swift](../../../../WeavePivot/Plugins/CapturePlugin/CaptureOverlayWindows.swift) 与 [CapturePlugin.swift](../../../../WeavePivot/Plugins/CapturePlugin/CapturePlugin.swift)：选区压暗 0.46、`#67D0B1` 2pt 边框与 8 控制柄、`pt · px` 标尺；无选区方向键生成居中 320×200 pt 选区，`Option` 1pt / 默认 10pt，`Shift` 缩放宽高，`Return` 确认；快览条新增「标注…」按钮、`⌘C`/`⌘S`/`Return` 快捷键，标注窗提供矩形/箭头/马赛克/文字 + 色板 + 撤销/重做；粘贴板写回切换至 `.currentHostOnly`。 |
| 织台 Hub 对齐与零拷贝控制 | `PROTO-DESK-01`、`DESK-01/02` | 更新 [ShellWindowController.swift](../../../../WeavePivot/App/ShellWindowController.swift) 主窗口至 `1280×800`（最小 `1024×640`）；更新 [DeskStore.swift](../../../../WeavePivot/Plugins/DeskPlugin/DeskStore.swift)、[DeskHubView.swift](../../../../WeavePivot/Plugins/DeskPlugin/DeskHubView.swift) 与 [WeaveContentCards.swift](../../../../WeavePivot/DesignSystem/Components/WeaveContentCards.swift)：支持 `⌘F` 聚焦搜索、`Space` 开关快速预览（含「在访达中显示」）、外部引用 `0B 零拷贝` 标签与缺失源文件虚线预警框、批量「移除（保留原件）」以及 `deskCopyExternalFilesOnImport` 受管副本拷贝选项。 |
| 插件热开关与品牌 V2 关于页 | `ADR-016 #2`、`PROTO-SET-01` | 导入 Brand V2 资产（`brand-weavepivot-mark-primary`、`brand-weavepivot-seal-vermilion`、`brand-weavepivot-wordmark-zh/en`）；[SettingsStore.swift](../../../../WeavePivot/WeaveKernel/Storage/SettingsStore.swift) 增加 `disabledPluginIDs`（向后兼容旧版 JSON）；[ApplicationController.swift](../../../../WeavePivot/App/ApplicationController.swift)、[ShellMenuController.swift](../../../../WeavePivot/App/ShellMenuController.swift) 与 [ShellViews.swift](../../../../WeavePivot/App/ShellViews.swift) 支持侧栏 `220..250` 宽度、插件设置页即时启停 `ClipboardPlugin` / `CapturePlugin`（停用即刻停止 `PasteboardBroker` 轮询并隐藏对应侧栏/菜单入口）及「关于」页展示双语字标与朱砂印章。 |

---

## 2. 自动化实测结果（Observed）

| 检查项目 | 执行命令 | 实测结果 | 备注 |
|---|---|---|---|
| Debug & XCTest 增量/全量编译 | `python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-26/m5-v01-complete/after` | **Pass**（`build.log: exit=0`） | **0 Swift 编译警告**；`adr-007-baseline.json` 验证通过（`26.0` + Swift `6.0`） |
| 非托管单元测试全集 | 同上（`tests.log: exit=0`） | **76/76 Passed**（`0.565s`，0 failed / 0 skipped） | 含新增 [M5CompleteV01Tests.swift](../../../../Tests/Unit/M5CompleteV01Tests.swift) 4 项单测 |
| 原生自动化冒烟（3 轮） | 同上（`native-run-1..3.jsonl`） | **3 × 44/44 Passed**（`exit=0`） | 新增 `plugin-disable-stops-clipboard-broker-and-reenables` 与 `brand-about-assets-bundled` |
| 负对照冒烟 | `WeavePivot --smoke --negative-control` | **Expected exit=1** | 确认断言失败可正确穿透退出码 |
| 签名与权限检查 | `signature.log` / `entitlements.log` | **exit=0** | 本地 Ad-hoc 签名与纯净权限白名单符合基线 |
| 空载性能基线（冒烟第 3 段空闲采样） | `native-run-1..3.jsonl` | CPU **`0.024% / 0.046% / 0.017%`**（中位 `0.024%`）；RSS **`162–167 MB`** | 无常驻后台高耗问题 |
| Release 双架构通用包构建 | `./scripts/package-release.sh` | **PKG_EXIT=0**（`arm64` + `x86_64`，双架构均 `minos 26.0`） | `codesign --verify` 通过，**0 Swift 编译警告** |
| 系统 TCC 与进程/路径隐私扫描 | `/usr/bin/log` / `pgrep -fl WeavePivot` / `grep -rn "/Users/" WeavePivot Tests` | 0 TCC 授权弹窗；0 残留 `--smoke` 进程；仅 `SecurityGuards.swift:63` 正则定义命中 | 全离线隐私边界无泄漏 |

---

## 3. 未执行项目与已知边界（Not Run）

- **未执行（Not Run）**：
  1. **真机桌面物理交互**：跨应用拖文件左右晃动召唤 `FloatingPouchHost` `88×88` 悬停投递球、`⇧⌘6` 实机屏捕与多显示器坐标框选/箭头缩放、标注窗口鼠绘/压感笔与马赛克导出、`1280×800` 主窗口下 `⌘F`/`Space`/「在访达中显示」、插件开关与「关于」页朱砂印章及中英字标在真机浅深色与降低透明度/减少动态效果下的视觉走查。
  2. **长期真实环境验证**：`Instruments` 真实能耗/帧率长期录制、完整 VoiceOver 键盘读屏全路径认证、真实 Developer ID 证书与 `notarytool` Apple 公证提交。

---

## 4. 一键回滚方式

本轮所有改动均以工作区增量保存（**未提交**）。若需回滚 M5 Stage 1–3 全部增量至提交 `c6779c7`，只需停止正在运行的测试应用并清理新增未跟踪文件及工作区修改（或分模块仅保留目标文件）。
