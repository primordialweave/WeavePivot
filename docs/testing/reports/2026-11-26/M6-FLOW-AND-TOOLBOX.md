# 织枢 WeavePivot — M6 实测报告：V0.2 织流预设（FLOW-01）、安全归档与图片转换（ARCH-01）及场景织席

> **测试日期**：2026-11-26 · **分支**：`codex/poc-notch-window`（基线提交 `c3ccef7`，本轮 M6 增量暂未提交）  
> **测试环境**：Apple MacBook Pro（`Mac16,8` / Apple M4 Pro / 24 GB），`macOS 27.2.1`（`26B131`），`Xcode 27.2`，`Swift 6.4.2`  
> **证据目录**：`docs/testing/reports/2026-11-26/m6-flow-archive/after/`

---

## 1. 本阶段交付摘要与需求映射

| 模块 / 需求 | 关联 ADR / 用例 | 完成内容与架构隔离 |
|---|---|---|
| `AST-ICON-02` V0.2 专属图标 | `DESIGN_SYSTEM.md` | 将 `design/assets/icons/feature/WeavePivotFeatureIcons.xcassets/` 余下 4 枚图标（`wp-icon-weave-flow`、`wp-icon-clipboard-to-flow`、`wp-icon-flow-presets`、`wp-icon-flow-results`）接入 `Assets.xcassets`，8 枚 `WeaveFeatureIcon` 全部经冒烟运行时加载校验通过。 |
| 安全 ZIP 与 ImageIO 转换服务 | `ARCH-01`、`DATA-01`、`AGENTS.md` | 新增 [SafeZipArchiveService.swift](../../../../WeavePivot/WeaveServices/SafeZipArchiveService.swift)（纯 Swift 6 + 系统原生 `zlib` + `-lz`，支持中心目录预检、路径穿越 `../`/绝对路径/驱动器盘符拦截、UNIX 符号链接 `0o120000` 拦截、压缩比与解码流上限拦截及重名目录安全保留）与 [ImageConversionService.swift](../../../../WeavePivot/WeaveServices/ImageConversionService.swift)（`ImageIO` 零破坏批量转码与高画质长边缩放，支持 WebP 解码入台与 `PNG`/`JPEG`/`HEIC`/`TIFF` 编码；macOS 系统 `CGImageDestination` 不含 WebP 编码器已显式规避）。 |
| 织流引擎与断行清洗 | `FLOW-01`、`TASK-01` | 新增 [OCRTextCleaner.swift](../../../../WeavePivot/WeaveKernel/FlowEngine/OCRTextCleaner.swift)（保留段落/列表/缩进代码块，合并中英文硬换行与英文连字符断词）与 [FlowPresetRunner.swift](../../../../WeavePivot/WeaveKernel/FlowEngine/FlowPresetRunner.swift)（三大预设：区域截图/图像 `Vision OCR` + 清洗 + `.currentHostOnly` 剪贴板；批量转图；选中素材打包 `.zip`；内置零插件耦合的 `AssetPayloadReader`）。 |
| 织流与工具箱独立插件 | `PROTO-FLOW-01`、`PROTO-ARCH-01` | 新增 [FlowPlugin.swift](../../../../WeavePivot/Plugins/FlowPlugin/FlowPlugin.swift) + [FlowHubView.swift](../../../../WeavePivot/Plugins/FlowPlugin/FlowHubView.swift) 与 [ArchiveConvertPlugin.swift](../../../../WeavePivot/Plugins/ArchiveConvertPlugin/ArchiveConvertPlugin.swift) + [ToolboxHubView.swift](../../../../WeavePivot/Plugins/ArchiveConvertPlugin/ToolboxHubView.swift)；主窗口侧栏接入「织流」与「工具箱」，织台批量栏接入「送入织流」（[DeskHubView.swift](../../../../WeavePivot/Plugins/DeskPlugin/DeskHubView.swift)）。 |
| 场景织席（`WorkspaceProfiles`） | `ADR-018 #7`、`ADR-016` | 在 [SettingsStore.swift](../../../../WeavePivot/WeaveKernel/Storage/SettingsStore.swift)、[ApplicationController.swift](../../../../WeavePivot/App/ApplicationController.swift) 与 [ShellViews.swift](../../../../WeavePivot/App/ShellViews.swift) 新增「全能默认 / 编码研发席 / 视觉采集席 / 专注演示席」一键场景切换，即时协同插件热启停与雾隐护盾；按 `FEATURE_MATRIX.md` 条件准入门禁，`DOCK-01` 因尚无 `poc/dock-preview/` 验证未在生产界面暴露。 |

---

## 2. 自动化实测结果（Observed）

| 检查项目 | 执行命令 | 实测结果 | 备注 |
|---|---|---|---|
| Debug & XCTest 编译 | `python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-26/m6-flow-archive/after` | **Pass**（`build.log: exit=0`） | **0 Swift 编译警告**；`adr-007-baseline.json` 通过 |
| 非托管单元测试全集 | 同上（`tests.log: exit=0`） | **80/80 Passed**（`0.604s`，0 failed / 0 skipped） | 含新增 [M6FlowAndArchiveTests.swift](../../../../Tests/Unit/M6FlowAndArchiveTests.swift) 4 项安全与端到端单测 |
| 原生自动化冒烟（3 轮） | 同上（`native-run-1..3.jsonl`） | **3 × 46/46 Passed**（`exit=0`） | 5 核心插件全部激活 + 8 枚专属图标加载 + 场景织席切换验证 |
| 负对照冒烟 | `WeavePivot --smoke --negative-control` | **Expected exit=1** | 断言失败正确返回非零退出码 |
| 签名与权限白名单检查 | `signature.log` / `entitlements.log` | **exit=0** | 本地 Ad-hoc 签名与权限基线无新增项 |
| 空载性能基线（冒烟第 3 段空闲采样） | `native-run-1..3.jsonl` | CPU **`0.061% / 0.055% / 0.009%`**（中位 `0.055%`）；RSS **`159–171 MB`** | 无空闲轮询上涨 |
| Release 双架构通用包构建 | `./scripts/package-release.sh` | **PKG_EXIT=0**（`arm64` + `x86_64`，双架构 `minos 26.0`） | `codesign --verify` 通过，**0 Swift 编译警告** |
| 系统 TCC 与进程/路径隐私扫描 | `/usr/bin/log` / `pgrep -fl WeavePivot` / `grep -rn "/Users/" WeavePivot Tests` | 0 TCC 授权弹窗；0 残留 `--smoke` 进程；仅 `SecurityGuards.swift:63` 正则命中 | 全离线与脱敏规范保持完整 |

---

## 3. 未执行项目与已知边界（Not Run）

- **未执行（Not Run）**：
  1. 真机交互验证：织台多选「送入织流」跳转体验、真机截图输入经 `Vision OCR` + 断行清洗全链路、Finder 拖拽真实 ZIP 与多图文件至「工具箱」安全预检及目录解压、以及 `ShellSettingsView` 插件标签页中 4 种场景织席在浅/深色、降低透明度与 VoiceOver 下的界面视觉与焦距走查。
  2. `DOCK-01`（窗口辅助预览）独立 `poc/dock-preview/` 可行性实验、长期 `Instruments` 能耗录制及 Developer ID + `notarytool` 官方公证提交通道。

---

## 4. 一键回滚方式

M5 三批成果已安全提交至本地仓库（`77ad2af`、`596e421`、`c3ccef7`），本轮 M6 全部增量尚未提交。如需回退 M6 至 `c3ccef7`，停掉运行中的应用实例后执行工作区恢复并删除新增未跟踪文件即可。
