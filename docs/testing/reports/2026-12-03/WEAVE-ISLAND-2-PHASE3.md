# Weave Island 2.0（Phase 1–3）工程验证报告

- **日期**：2026-12-03
- **关联决策与需求**：`ADR-024`、`ISL-01 ~ ISL-06`、`SIG-01 ~ SIG-07`、`JUI-01 ~ JUI-15`、`MOT-01 ~ MOT-05`、`BKD-01 ~ BKD-07`
- **测试硬件与系统**：Apple Silicon `Mac16,8` · `arm64` · `macOS 27.2.1 (26B131)` · `Xcode 27.2 (27B52)`（部署基线 `macOS 26.0`）

---

## 1. Phase 3 交付范围核对

1. **GPU CoreAnimation「游龙玉丝（`IslandJadeBorderBeamLayerView`）」**：
   - 文件：`WeavePivot/DesignSystem/Components/IslandOpticalEffects.swift`、`WeavePivot/WeaveKernel/StageHosts/IslandStageView.swift`
   - 机制：沿 `NotchIslandShape.openRimPath(topClipY: 1.5)` 曲率边界驱动双层 `CAShapeLayer`（外晕柔光 + 锐利玉丝核心）`CAAnimationGroup`（`strokeStart`/`strokeEnd`），纯 WindowServer GPU 合成；零 `Timer`、零 `TimelineView`、零 `.repeatForever`；任务归零后立即 `removeAnimation` 并隐藏（`0.00%` 空转开销）；支持 9 种 `JadeMaterial` 玉石色与 `reduceMotion` / 降低透明度静态退化。
2. **macOS 26 原生 `GlassEffectContainer` + `glassEffectID` 卫星玉珠分合（`IslandLiquidSatelliteOverlay`）**：
   - 文件：`WeavePivot/DesignSystem/Components/IslandOpticalEffects.swift`、`WeavePivot/WeaveKernel/StageHosts/IslandGeometry.swift`、`WeavePivot/WeaveKernel/StageHosts/IslandPanel.swift`、`WeavePivot/WeaveKernel/StageHosts/IslandStageHost.swift`
   - 机制：所有 `.glassEffect(.regular, in:)` 与 `GlassEffectContainer(spacing: 18)` 统一收口于 `DesignSystem/Components/`（严守 `JUI-13` 且绝不调用 `.tint(...)` 防 `cacheDisplay` 空白）；卫星珠位于主岛右侧 `10 pt`（`28 × 28 pt`），按优先级展示 `.activeTask > .pasteQueue > .mistActive`，点击直达对应舱室（`.activity`/`.shelf`/`.hub`），展开时自动融合归位且由 `IslandLayout.satelliteOrbRect` 严守边界防裁切。
   - 设置页「顶边真岛实时预览」新增「试播任务流光（`Test Task Beam`）」按钮，采用可取消 Swift `Task` + 代次令牌（`MOT-03`）在真实顶边刘海上试播 3.6 秒玉丝流光与卫星玉珠。
3. **`WorkspaceProfile` / `CustomWorkspaceProfile` ↔ 织岛无损联动**：
   - 文件：`WeavePivot/WeavePluginKit/AssetAndFlowModels.swift`、`WeavePivot/WeaveKernel/Storage/SettingsStore.swift`、`WeavePivot/App/ApplicationController.swift`、`WeavePivot/App/ApplicationController+PluginEcosystem.swift`、`WeavePivot/App/Settings/PluginsAndMarketplaceSettingsView.swift`
   - 机制：内置「专注演示」自动联动 `.minimalFocus` + 录屏隐身（`NSWindow.sharingType = .none`），「视觉采集」联动 `.powerCollector`，「极客研发」联动 `.minimalFocus`；`PersistedPreferences.islandPreferencesBeforeProfileOverride` 自动快照用户原个性化配置，切回「全能织枢」或无联动自定义场景时 100% 无损恢复（同时通过 `syncPanelSharingType` 绕过 macOS 26/27 AppKit `sharingType = .none` 单向锁存）；自定义场景保存行支持下拉选择关联织岛情景，全部旧版 JSON 100% 向后兼容。

---

## 2. 自动化构建、门禁、测试与性能结果

| 检查项 | 实际执行命令 | 结果 | 关键指标 |
|---|---|---|---|
| 工程文件与空白检查 | `plutil -lint WeavePivot.xcodeproj/project.pbxproj && git diff --check` | **PASS** | `OK`，0 尾随空白 |
| 全栈 32 条工程门禁 | `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py` | **PASS** | **0 违规**（192 个 Swift 文件 + `Localizable.xcstrings`，32 条规则全绿） |
| 专属青玉图标验收 | `.agents/skills/jade-icons/scripts/verify_jade_icons.sh` | **PASS** | `10 / 10`（156 枚含 `.weaveIsland` 浅/深 `@2x` 图鉴目视通过） |
| 全量 Debug 单元测试 | 隔离临时 DerivedData `xcodebuild test` | **PASS** | **`351 / 351`**（0 失败，53.62 s；`IslandStageTests` **51/51**） |
| Debug 原生 `--smoke` | 隔离 Debug `WeavePivot --smoke` + 离屏视觉证明 | **PASS** | **`66 / 66`**（0 失败，0 跳过；空转第 3 样本 CPU **`0.0076%`**） |
| Universal Release 打包签名 | `bash scripts/build-local-app.sh` | **PASS** | `arm64 + x86_64`，**0 Swift 警告**，Apple Development 稳定非 `cdhash` DR + Hardened Runtime，LaunchServices `Active registrations: 1`，SHA-256 `9f69edfd05e685546538502d03b1484b096407606cb8ae55063c897470b27638` |
| Instruments `Hitches` 轻量实测 | `open -n -a .build/WeavePivot.app --args --safe-mode` + `xcrun xctrace record --instrument 'Hitches' --instrument 'Core Animation Commits' --attach <pid> --time-limit 6s` | **PASS** | Trace 体积 `20 MB`，**`0` 个 Hitches**，实机空闲 CPU **`0.0%`**，稳定 RSS **`188.9 MiB`** |

### 离屏视觉核验（已逐张目视确认）
- `island-phase3-beam-satellite-dark.png`：`.obsidianGlass` 与 `.celadonLustre` 下纯黑刘海领口、贴合曲率的 `JadeBorderBeam` 轮廓流光与右侧无染色 `GlassEffectContainer` 卫星玉珠（`⚡ 2`）均无裁切、无 `cacheDisplay` 空白。
- `settings-island-{light-zh,dark-zh,dark-opaque-zh,dark-en}.png`：顶边预览三键（试播玉振水波 / 试播归岛飞线 / 试播任务流光）、3 材质缩略卡、9 快捷磁贴与 `< / >` 排序控件在中英浅/深/降低透明度下均零原始键名、零截断。
- `settings-plugins-phase3-dark-zh.png`：场景织席卡内自定义场景名 + 织岛情景下拉框 + 保存按钮单行平衡对齐。

---

## 3. 真机手工验收清单（当前标记：**未执行 / Not Run**）

待维护者退出旧进程并启动新版 `.build/WeavePivot.app` 后逐项真机实测：
- [ ] **顶边实时预览 + 试播动效**：进入设置 →「织岛」，依次切换 6 态顶边预览锁，并点击「试播玉振水波 / 试播归岛飞线 / 试播任务流光」，确认 120 Hz 流体质感、曲率游龙玉丝与右侧卫星玉珠液态分合顺滑无跳帧。
- [ ] **卫星玉珠点击直达与合并**：触发多步织流任务后观察顶边右侧卫星玉珠弹出，点击卫星珠直达「动态」舱室并观察卫星珠液态融入展开主岛。
- [ ] **场景织席联动与恢复**：在侧栏/插件设置切换「专注演示」，确认织岛切为纯墨防误触且在系统截图/屏幕共享中不可见；切回「全能织枢」后确认恢复原织岛外观与截图可见性。
- [ ] **外接无刘海屏 & 全屏视频**：外接屏实测悬空胶囊 / 顶边玉丝 / 贴顶刘海及左/中/右停靠；全屏播放视频确认防误触策略生效。
- [ ] **无障碍与多架构基线**：系统级 Reduce Motion / Reduce Transparency / Increase Contrast 实时切换、VoiceOver 全键盘朗读、`macOS 26.0` 基线及 Intel `x86_64` 实机运行。
