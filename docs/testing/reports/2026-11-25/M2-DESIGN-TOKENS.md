# M2 第三刀 — `DesignSystem/Tokens/` 语义令牌实测报告

> **执行日期**：2026-11-25（13:05–14:37 CST） · **关联**：ADR-003（令牌收敛、WCAG AA）、ADR-012（动效时长）、ADR-015（刘海纯黑）、`A11Y-01`（仅令牌层）、`AST-CTRL-01` 的前置
> **结论**：`DESIGN_SYSTEM.md` 第 2.1、4、5、7 节的色彩、字阶、间距、圆角、动效令牌已落成纯值类型，附一个 AppKit / SwiftUI 颜色桥接。**单测 25/25，`verify-m0.py` 通过**（冒烟 3×27）。**还没有任何界面使用这些令牌**，壳层外观未变。规格自身有 3 处正文对比度不到 AA、4 处写法不定，待裁决（第 5 节）。改动与本报告在同一次提交里入库，未推送。

---

## 1. 范围

| 文件 | 内容 |
|---|---|
| `WeavePivot/DesignSystem/Tokens/WeaveColorTokens.swift`（新） | 18 个颜色令牌在浅色、深色及各自「增加对比度」下的取值；WCAG 相对亮度与对比度计算。只依赖 Foundation |
| `WeavePivot/DesignSystem/Tokens/WeaveMetricTokens.swift`（新） | 间距 6 级、圆角 4 级、字阶 7 级、动效 5 项。无依赖 |
| `WeavePivot/DesignSystem/Tokens/WeaveTokenBridge.swift`（新） | `nsColor` / `color`：随绘制外观与系统「增加对比度」设置取值 |
| `Tests/Unit/DesignTokenTests.swift`（新） | 12 项单测 |
| `WeavePivot.xcodeproj/project.pbxproj` | 登记上述 4 个文件；3 个令牌文件同时编进应用与测试两个目标 |
| `docs/engineering/EXECUTION_CHECKLIST.md`、`M0_NATIVE_BASELINE.md`、`ARCHITECTURE.md`、`HANDOFF.MD` | 台账、测试数、进度与踩坑记录 |

- **没有做**：字体与动画的平台桥接、`WeaveIcons`、任何组件、Liquid Glass 封装。壳层视图没有改，仍用系统默认颜色。
- **没有做品牌图标**：`ASSET_GUIDELINES.md` 第 5 节要求资产合入前做深浅色与辅助功能下的真机检查，我看不到屏幕，留给维护者在场时做。
- 令牌文件和 `ShellState.swift` 一样被两个目标各编一遍，上一份报告的已知缺口 G1 对它们同样成立。

---

## 2. 实测硬件、命令与结果

MacBook Pro（`Mac16,8`，M4 Pro，24 GB），macOS `27.2.1`（`26B131`），Xcode `27.2`，Swift `6.4.2`。取证时的源码是 `7a6c901` 加当时还没有提交的两刀改动（`environment.json` 的 `uncommittedSourceChanges` 为 `true`），数字对应 [after/source-sha256.json](m2-design-tokens/after/source-sha256.json)；随后入库的源码与该清单逐个一致。测试时系统「增加对比度」为关闭。

```bash
bash docs/testing/reports/2026-11-25/m2-design-tokens/supplementary-checks/run.sh              # 退出码 0
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m2-design-tokens/after    # 退出码 0，14:37 结束
```

| 检查项 | 结果 | 证据 |
|---|---|---|
| Debug 构建（干净） | `exit 0`，Swift 编译器 0 错误 0 警告 | [build.log](m2-design-tokens/after/build.log) |
| 非托管单元测试 | **25 / 25**（原有 13 + 新增 12） | [test-summary.json](m2-design-tokens/after/test-summary.json) |
| 冒烟 × 3、负向对照、签名、权限、基线门禁 | 每轮 27 / 27；`exit 1`；与上一刀相同 | [console.log](m2-design-tokens/after/console.log) |
| 负向对照 8 步 | 全部符合预期 | [output.log](m2-design-tokens/supplementary-checks/output.log) |

没有单独取「改动前对照」：这一刀只新增文件，上一刀的 `after/`（同日、同系统、13 项测试、3×27 冒烟）就是对照。

### 新增单测覆盖什么

- 对比度算法对照公开参考值（黑白 `21`，`#767676` 对白 `4.54`）。
- 令牌名唯一、共 18 个；刘海表面在四种组合下都是不透明纯黑（ADR-015）；没有令牌等于已废弃的 `#27E684`；只有玻璃微染是半透明。
- 正文类令牌在三种表面、四种组合下的对比度：不到 `4.5` 的组合必须**恰好**等于已知的 3 处（第 5 节），多一处少一处都失败。
- 间距、圆角、字阶的数值与次序；动效时长等于 ADR-012 的五个数。
- 桥接：固定颜色等于令牌值；动态颜色在浅色与深色绘制外观下各自取对。

### 负向对照

P1 现状全过。N1 把桥接的深色判断写反、N2 让桥接忽略对比度设置、N3 把刘海表面改成深灰、N4 调浅次要文字（新增一处不达标）、N5 调深次要文字（已知不达标消失）、N6 把收起时长改成 `200 ms`、N7 用上荧光绿：每一步都只有对应的那一项测试失败。

---

## 3. 一个被测试拦下的错误

桥接的第一版按外观名判断「增加对比度」（`bestMatch(from:)` 匹配 `accessibilityHighContrast*`）。测试 21 处失败。探针实测：系统设置关闭时，`NSAppearance(named: .accessibilityHighContrastAqua)` 得到的外观自报名字是普通的 `NSAppearanceNameAqua`，高对比度名字根本匹配不上。现在改为读公开属性 `NSWorkspace.accessibilityDisplayShouldIncreaseContrast`。

---

## 4. 未执行与证据边界

- **「增加对比度」打开时的真实表现：未执行。** 我不改系统设置。固定取值的四种组合有单测；动态颜色只在设置关闭的这台机器上验证了浅色与深色。打开设置后界面会不会即时重画，没有验证。
- **「降低透明度」：未实现也未验证**（见第 5 节第 4 项）。
- **目视：未执行。** 没有界面使用令牌，也就没有可看的画面；没有与原型比色。
- **字阶与动效只有数值**，没有接到 `Font` 与 `Animation`，实际渲染未验证。
- **SwiftUI 的 `color` 属性：没有测试。** 单测只走 `nsColor`。提交前另量了一次单测的行覆盖率：三个令牌文件 114 / 115 行被执行，没被执行的就是 `Color(nsColor:)` 那一行。
- 在 `macOS 26.x` 上运行、VoiceOver、Release 产物：未执行。

---

## 5. 待维护者裁决（按 `AGENTS.md` 第 7 节；令牌已按 `DESIGN_SYSTEM.md` 原值实现，没有擅自改数）

**规格冲突：ADR-003 要求四种外观下满足 WCAG AA，`DESIGN_SYSTEM.md` 2.1 的浅色取值有 3 处正文对比度不到 `4.5`。**

| 文字令牌 | 表面 | 浅色对比度 |
|---|---|---|
| `color.text.secondary` `#607B78` | `color.surface.canvas` `#F7FAF8` | `4.34` |
| `color.text.secondary` `#607B78` | `color.surface.panelSubtle` `#E6F2EE` | `3.98` |
| `color.jade.deep` `#2F7E6A` | `color.surface.panelSubtle` `#E6F2EE` | `4.24` |

深色与两种增加对比度下全部达标（最低 `5.95`）。在用到这三种组合的界面动工之前需要定：改色值，还是限定这两个令牌不用于这些表面的小字。

我另外算了一组数，规格没有明确要求，仅供参考：状态色、聚焦环、主色在浅色表面上作为图标或边线的对比度在 `1.6–3.0` 之间（非文字元素的常见门槛是 `3`）。规格已要求状态必须同时带图标与文字。

**写法不定的 4 处**（我各取了一种不改变数值的表示法，没有替规格作选择）：

1. `radius.lg` 写作 `22–24 pt`。令牌存的是区间，用哪个值由组件定。
2. `motion.collapse` 的减少动态效果写作「瞬时隐藏或 `80 ms` 淡出」。令牌存 `80` 作为上限。
3. `color.jade.glassTint` 的兜底写作「不透明实色替代」，没有给色值。令牌在增加对比度下沿用标准值。
4. 兜底列的标题是「降低透明度/高对比兜底」。我只把它用于「增加对比度」；「降低透明度」时实色文字与表面是否也要换成这一列，规格没有说。

---

## 6. 公开 API、权限与数据处理

- **API**：`NSColor(name:dynamicProvider:)`、`NSAppearance.bestMatch(from:)`、`NSWorkspace.accessibilityDisplayShouldIncreaseContrast`、`NSColor.keyboardFocusIndicatorColor`、`Color(nsColor:)`，均为公开接口。
- **权限**：无变化。读取「增加对比度」设置不需要授权。
- **数据**：无网络、无第三方依赖、无用户数据。新证据目录检索用户名、主目录路径与主机名均为 0 处。

---

## 7. 回滚

这一刀在一次提交里，父提交是正式 Bundle ID 与 `@Observable` 那一次：

```bash
git revert --no-edit "$(git log --diff-filter=A --format=%H -- docs/testing/reports/2026-11-25/M2-DESIGN-TOKENS.md)"
```

```bash
rm -rf .build/m0/AppDerivedData .build/m0/TestDerivedData
```

撤销后的源码与上一刀验证过的清单（[m2-bundle-observable/after/source-sha256.json](m2-bundle-observable/after/source-sha256.json)）逐个一致。
