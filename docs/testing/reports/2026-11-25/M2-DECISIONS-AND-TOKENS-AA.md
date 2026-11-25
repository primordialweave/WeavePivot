# M2 裁决落地与 WCAG AA 令牌修复实测报告

> **执行日期**：2026-11-25（20:15–20:24 CST） · **关联需求与决策**：`ADR-003`、`ADR-016`、`ADR-017`、`ADR-018`、`ADR-019`、`ADR-020`、`A11Y-01`、`CORE-02`、`DATA-01`、`SIG-01..07` · **关联用例**：`TC-CORE-02`、`TC-SIG-05`、`TC-A11Y-02`（纯值对比度/降级规则单测；真机视觉与按键交互未执行）
> **结论**：全部 7 组 M2/M3 待裁决项按维护者拍板方案正式写入 `DECISIONS.md` 及下游规格，浅色正文 3 处 WCAG AA 对比度缺口归零（48/48 组合全部 ≥ 4.5:1），`radius.lg = 24 pt` 与 `jadeGlassTint` 实色替代及 `⌥⌘H` 冲突拦截已同步落地代码与测试。**`verify-m0.py` 全量通过（42/42 非托管单测 + 3×27 冒烟 + 负向对照），Debug/Release 双架构 0 Swift 警告**。改动已提交至本地分支 `codex/poc-notch-window`（未推送）。

---

## 1. 变更范围

- **文档裁决与竞品对标**：
  - `docs/decisions/DECISIONS.md`（更新 ADR-003 / 016 / 017 / 018 / 019 裁决补充，新增 **ADR-020** 锁定原生 `libsqlite3` + FTS5）
  - `docs/design/DESIGN_SYSTEM.md`（浅色 `text.secondary = #4F6966`、`jade.deep = #29705E`、`radius.lg = 24 pt`、`motion.collapse` 减少动态效果 `80 ms` 线性淡出、玻璃层仅降低透明度降级规则）
  - `docs/design/WEAVE_ISLAND_SPEC.md`（第 5 节状态转换表并入 `SIG-02/03/05` 5 行规则）
  - `docs/engineering/TEST_PLAN.md`（`TC-SIG-05` 限定织岛附近水平区、`public.file-url` 与未碰面板 `Esc` 收回时机）
  - `docs/product/FEATURE_MATRIX.md`、`docs/engineering/PLUGIN_ARCHITECTURE.md`、`docs/engineering/ARCHITECTURE.md`
  - `docs/product/COMPETITIVE_BENCHMARK.md`（新：V0.1 / V0.2 全功能行业头部与开源对标、超越基准与 MIT/GPL 合规红线）
- **生产代码与单测**：
  - `WeavePivot/DesignSystem/Tokens/WeaveColorTokens.swift`（浅色 `#4F6966` / `#29705E`、`jadeGlassTint` 在 `.increased` 下转为 `surfacePanelSubtle`、新增 `glassSurfaceFallback(reduceTransparency:contrast:)`）
  - `WeavePivot/DesignSystem/Tokens/WeaveMetricTokens.swift`（`WeaveRadius.lg` 锁定 `24 pt`）
  - `WeavePivot/DesignSystem/Tokens/WeaveTokenBridge.swift`（新增 `glassFallbackNSColor(_:contrast:reduceTransparency:)`）
  - `WeavePivot/WeaveKernel/Shortcuts/GlobalShortcutModels.swift`（新增系统 `⌥⌘H` `.hideOthers` 冲突检测）
  - `Tests/Unit/DesignTokenTests.swift`（移除 3 处 `known` 缺口列表，改为全 48 组 WCAG AA ≥ 4.5 断言，新增 `testReduceTransparencyOnlyDegradesGlassWithoutForcingHighContrast`）
  - `Tests/Unit/GlobalShortcutTests.swift`（验证 `⌥⌘H` 拦截与 `SIG-06` 默认键 `⇧⌘M` 无系统冲突）

---

## 2. 实测硬件、命令与结果

- **实测环境**：MacBook Pro（`Mac16,8`，Apple M4 Pro，24 GB），macOS `27.2.1`（`26B131`），Xcode `27.2`（`27B52`），Swift `6.4.2`。全部文件哈希见 [after/source-sha256.json](m2-decisions-tokens-aa/after/source-sha256.json)。

```bash
rm -rf .build/m0/AppDerivedData .build/m0/TestDerivedData .build/m0/ReleaseDerivedData docs/testing/reports/2026-11-25/m2-decisions-tokens-aa
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m2-decisions-tokens-aa/after
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Release -derivedDataPath .build/m0/ReleaseDerivedData build
xcrun vtool -show-build .build/m0/ReleaseDerivedData/Build/Products/Release/WeavePivot.app/Contents/MacOS/WeavePivot
```

| 检查项 | 结果 | 证据 |
|---|---|---|
| Debug 干净构建（Swift 6 / `minos 26.0`） | `exit 0`，**0 Swift 编译器警告** | [build.log](m2-decisions-tokens-aa/after/build.log)、[adr-007-baseline.json](m2-decisions-tokens-aa/after/adr-007-baseline.json) |
| Release 干净构建（`arm64` + `x86_64`） | `exit 0`，**0 Swift 警告**，双架构均为 `minos 26.0` / `sdk 27.2` | 命令行实测输出（临时构建产物已清理） |
| 非托管单元测试 | **42 / 42**（原有 41 + 新增 `Reduce Transparency` 隔离测试 1） | [test-summary.json](m2-decisions-tokens-aa/after/test-summary.json)、[tests.log](m2-decisions-tokens-aa/after/tests.log) |
| 冒烟 × 3、负向对照、签名、权限 | 每轮 **27 / 27**；负向对照 `exit 1`；`codesign --verify --strict` 通过；仅含 `get-task-allow` | [native-run-1.jsonl](m2-decisions-tokens-aa/after/native-run-1.jsonl)、[entitlements-summary.json](m2-decisions-tokens-aa/after/entitlements-summary.json) |
| 隐私与残留进程校验 | 证据中 `/Users/`、用户名与主机名命中 **0** 处（排除已定稿 Bundle ID）；残留进程 **0** | 命令行实测输出 |

---

## 3. 未执行与证据边界（Not Run）

- 真实界面组件与品牌图标目视验收、浅/深色/降低透明度/增加对比度真机开关、VoiceOver、物理按键热键与 `macOS 26.x` 实机运行：**未执行（Not Run）**。
- 已知缺口 G1 同第 8 节报告。

---

## 4. 一键回滚方法（如有后续提交须从新到旧撤销）

```bash
git revert --no-edit "$(git log --diff-filter=A --format=%H -- docs/testing/reports/2026-11-25/M2-DECISIONS-AND-TOKENS-AA.md)"
rm -rf .build/m0/AppDerivedData .build/m0/TestDerivedData
```
