# M2 品牌运行时资产接入与 `DesignSystem/Components/` 12 大原生组件实测报告

> **执行日期**：2026-11-25（20:34–20:40 CST） · **关联需求与决策**：`CORE-01`、`A11Y-01`、`AST-ICON-01`、`AST-MENU-01`、`AST-ICON-02`（V0.1 4 枚）、`AST-CTRL-01`、`SIG-06`（`MistShieldMask`）、ADR-003、ADR-010、ADR-012、ADR-014、ADR-015 · **关联用例**：`TC-CORE-01`（菜单栏模板与资产打包自动化部分；真机目视未执行）
> **结论**：创建运行时资产目录 `WeavePivot/Resources/Assets.xcassets/` 并接入品牌 V2 `AppIcon`、`20×18 pt` 菜单栏模板及 V0.1 4 枚专属图标；在 `WeavePivot/DesignSystem/Components/` 落地 macOS 26 原生 Liquid Glass 分层封装及 `DESIGN_SYSTEM.md` 第 8 节全部 12 大原生 SwiftUI 组件。**`verify-m0.py` 全量通过（48/48 非托管单测 + 3×29 冒烟 + 负向对照），Debug/Test/Release 均 0 Swift 编译器警告，TCC 权限查询 0 次**。真机浅/深色/降低透明度/增加对比度目视审查 **未执行（Not Run）**；本批新开发改动 **尚未提交（Uncommitted）**。

---

## 1. 变更范围

- **运行时资产与菜单栏模板**：
  - `WeavePivot/Resources/Assets.xcassets/`（新：`Contents.json`、`AppIcon.appiconset` 10 槽位、`icon-weavepivot-menu-bar-template.imageset` 1×/2×/3× 模板、V0.1 4 枚专属模板图标 `wp-icon-island-hub` / `wp-icon-weave-desk` / `wp-icon-quick-collect` / `wp-icon-capture-to-desk`；遵循 ADR-014 未打包 V0.2 织流图标）
  - `WeavePivot/App/ShellMenuController.swift`（改：优先加载 `icon-weavepivot-menu-bar-template` 并锁定 `20×18 pt` Template 渲染，保留 SF Symbol 兜底）
  - `WeavePivot/App/ShellSmokeHarness.swift`（改：新增 `status-brand-template-metrics` 与 `v01-feature-icons-bundled` 2 项真实运行时资产校验，冒烟由 27 项增至 29 项）
- **`DesignSystem/Components/`（Liquid Glass 分层 + 12 大原生组件）**：
  - `WeavePivot/DesignSystem/Components/WeaveGlassSurface.swift`（新：`.weaveGlassSurface` 基于 macOS 26 `Glass.regular` / `.glassEffect` + 降低透明度/高对比降级、`WeaveGlassGroup` 基于 `GlassEffectContainer`、`.weaveSolidCard` 第 2 层实底容器）
  - `WeavePivot/DesignSystem/Components/WeaveControls.swift`（新：`JadeButton`、`StatusBadge` 图标+文字双编码、`FilterChipBar`）
  - `WeavePivot/DesignSystem/Components/WeaveSearchAndBatch.swift`（新：`WeaveSearchDebouncer` 150ms 防抖器、`WeaveSearchField`、`BatchActionBar`）
  - `WeavePivot/DesignSystem/Components/WeaveContentCards.swift`（新：`MistShieldMask` 固定槽位防长度泄露掩码、`AssetTile`、`ClipRow`）
  - `WeavePivot/DesignSystem/Components/WeaveIslandAndTaskComponents.swift`（新：`IslandActionTile`、`TaskProgressRow` + `TaskProgressDisplayModel`）
  - `WeavePivot/DesignSystem/Components/WeaveGuidanceComponents.swift`（新：`EmptyStateView`、`PermissionExplainer`、`ConfirmSheet`）
- **本地化、工程与单测**：
  - `WeavePivot/Resources/Localizable.xcstrings`（改：新增 11 条组件通用中英双语词条）
  - `Tests/Unit/DesignSystemComponentsTests.swift`（新：6 项单测覆盖 `MistShieldMask` 长度不可区分性、150ms 搜索防抖、7 类 `StatusBadge` 双编码、任务进度裁剪与按钮状态、权限与雾隐窥视状态、12 组件实例化）
  - `WeavePivot.xcodeproj/project.pbxproj`（改：登记 `Assets.xcassets`、`ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`、6 个组件源文件及单测）

---

## 2. 实测硬件、命令与结果

- **实测环境**：MacBook Pro（`Mac16,8`，Apple M4 Pro，24 GB），macOS `27.2.1`（`26B131`），Xcode `27.2`（`27B52`），Swift `6.4.2`。取证时基于提交 `298d1ae` 加本批未提交改动，源码哈希见 [after/source-sha256.json](m2-assets-and-components/after/source-sha256.json)。

```bash
rm -rf .build/m0/AppDerivedData .build/m0/TestDerivedData docs/testing/reports/2026-11-25/m2-assets-and-components
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m2-assets-and-components/after
```

| 检查项 | 结果 | 证据 |
|---|---|---|
| Debug 干净构建（Swift 6 / `minos 26.0`） | `exit 0`，**0 Swift 编译器警告** | [build.log](m2-assets-and-components/after/build.log)、[adr-007-baseline.json](m2-assets-and-components/after/adr-007-baseline.json) |
| Release 干净构建（`arm64` + `x86_64`，上一轮同份生产源码） | `exit 0`，**0 Swift 警告**，产物含 `AppIcon.icns` 与 `Assets.car`，双架构 `minos 26.0` | 命令行实测输出（临时 Release 目录已清理） |
| 非托管单元测试 | **48 / 48**（原有 42 + 新增 6 项组件单测） | [test-summary.json](m2-assets-and-components/after/test-summary.json)、[tests.log](m2-assets-and-components/after/tests.log) |
| 冒烟 × 3、负向对照、签名、权限 | 每轮 **29 / 29**（含 `status-brand-template-metrics`、`v01-feature-icons-bundled`）；负向对照 `exit 1`；`codesign --verify --strict` 通过 | [native-run-1.jsonl](m2-assets-and-components/after/native-run-1.jsonl)、[entitlements-summary.json](m2-assets-and-components/after/entitlements-summary.json) |
| TCC 与残留进程校验 | TCC 相关条目 **0**（上一轮含相同二进制行为实测）；残留进程 **0** | 命令行实测输出 |

---

## 3. 未执行与证据边界（Not Run）

- **真机目视验收（`ASSET_GUIDELINES.md` §5、`DESIGN_SYSTEM.md` §9）：未执行（Not Run）。** 菜单栏 `20×18 pt` 模板图标、`AppIcon` 以及 12 大组件在「浅色 / 深色 / 降低透明度 / 增加对比度」下的真实屏幕渲染尚未由人眼目视核对。可在本地运行：
  `open .build/m0/AppDerivedData/Build/Products/Debug/WeavePivot.app`
- **VoiceOver 物理焦点走查、物理键鼠点击、`macOS 26.x` 实机运行：未执行（Not Run）。**

---

## 4. 一键回滚方法（当前未提交）

```bash
git checkout -- WeavePivot.xcodeproj/project.pbxproj WeavePivot/App/ShellMenuController.swift \
  WeavePivot/App/ShellSmokeHarness.swift WeavePivot/Resources/Localizable.xcstrings \
  HANDOFF.MD docs/engineering/EXECUTION_CHECKLIST.md docs/engineering/M0_NATIVE_BASELINE.md docs/engineering/ARCHITECTURE.md
rm -rf WeavePivot/Resources/Assets.xcassets \
  WeavePivot/DesignSystem/Components \
  Tests/Unit/DesignSystemComponentsTests.swift \
  docs/testing/reports/2026-11-25/M2-ASSETS-AND-COMPONENTS.md \
  docs/testing/reports/2026-11-25/m2-assets-and-components \
  .build/m0/AppDerivedData .build/m0/TestDerivedData
```
