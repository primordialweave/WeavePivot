# macOS 27 原生菜单栏开关（`group.com.apple.controlcenter` / `trackedApplications`）独立 PoC

> **状态**：独立 PoC（**未并入生产代码**，遵循 `AGENTS.md §7`）。  
> **创建日期**：2026-12-15  
> **实测环境**：Apple Silicon (`arm64`) · `macOS 27.2.1 (Build 26B131)`

---

## 1. 研究目标与背景

在 `macOS 27.2.1` 下，敛星当前的 `MBAssessmentModeAssertion`（`ADR-033`）存在两项系统层硬边界：
1. 持有任何 Assessment Mode 断言时，点击顶部时钟无法原生唤起通知中心，必须短暂挂起断言再重放点击；
2. 点击时钟瞬间调用 `SCScreenshotManager.captureImage` 截屏遮罩会触发 `WindowServer StatusIndicator (L=2147483630)` + `ControlCenter` 3 秒 `scr:` 隐私指示器，导致系统图标反而先左移再右移。

2026 年主流同类产品（Thaw 3.0 Native 模式、Bartender 7、MenuBarHider、Tuck）已转向 macOS 27 系统自带的「按应用菜单栏显示开关」数据面：
- 容器目录：`~/Library/Group Containers/group.com.apple.controlcenter`
- 偏好文件：`Library/Preferences/group.com.apple.controlcenter.plist`
- 偏好键：`trackedApplications`（嵌套二进制 plist `Data`，包含应用 `location` 与 `isAllowed` 开关）

本 PoC 严格隔离在 `poc/menubar-native-switches/`（编译产物落 `/tmp/weavepivot-native-switch-poc` 并在退出时清理），用于实机验证：
1. `macOS 27.2.1 (26B131)` 上 `_CFPreferences*WithContainer` 符号是否存在；
2. 无授权基线下三种访问路径的 TCC 行为；
3. 仅通过 `NSOpenPanel` 单目录授权（**无需完整磁盘访问权限、无需录屏权限**）后，Path A（直读文件）、Path B（进程内 `_CFPreferences*WithContainer`）、Path C（子进程 `/usr/bin/defaults export/import`）各自能否读写 `trackedApplications`；
4. 可选的无损单应用开关实测（`--toggle <bundleID>`，切换 3 秒后按原始字节自动恢复）。

---

## 2. 运行方式

### 2.1 无交互只读基线（验证符号存在性与未授权 TCC 边界）

```bash
bash poc/menubar-native-switches/run_poc.sh --baseline
```

### 2.2 单目录 `NSOpenPanel` 交互只读验证（不改写任何数据）

```bash
bash poc/menubar-native-switches/run_poc.sh --interactive
```

弹出 `NSOpenPanel` 并默认定位到 `~/Library/Group Containers/group.com.apple.controlcenter`，点击确认后输出三种读取路径的对比结果与脱敏后的 `trackedApplications` 结构（自动把家目录替换为 `~`）。

### 2.3 无损单应用实时切换验证（自动选目标 + 双路径对比 + 字节级回滚）

```bash
bash poc/menubar-native-switches/run_poc.sh --toggle-auto --hold 3
# 或指定单个 bundleID 与写入方式：
bash poc/menubar-native-switches/run_poc.sh --toggle <bundleID> --method defaults --hold 3
```

会先将原始 `trackedApplications` 字节备份至 `/private/tmp/weavepivot-native-switch-backup.bin`，依次使用 **Path C（纯公开 `/usr/bin/defaults import`）** 与 **Path B（`_CFPreferencesSetValueWithContainer` + `_CFPreferencesSynchronizeWithContainer`）** 翻转目标应用的 `isAllowed` 保持 3 秒，退出时在 `defer` 中按原始字节无损写回并校验 `exactByteMatch=true`。

---

## 3. 实测记录（`macOS 27.2.1 Build 26B131`）

### 3.1 无授权基线（`--baseline`，已实机运行）

| 检测项 | 实测结果 | 结论 |
| :--- | :--- | :--- |
| `_CFPreferencesCopyValueWithContainer` | `PRESENT` | 符号存在于 `CoreFoundation.framework` |
| `_CFPreferencesSetValueWithContainer` | `PRESENT` | 符号存在于 `CoreFoundation.framework` |
| `_CFPreferencesSynchronizeWithContainer` | `PRESENT` | 符号存在于 `CoreFoundation.framework` |
| Path A：直读 `group.com.apple.controlcenter.plist` | `Operation not permitted`（无权查看） | macOS 27.2.1 TCC 严格拦截未授权读取 |
| Path B：`_CFPreferencesCopyValueWithContainer` | `nil` | `cfprefsd` 同样校验容器权限，无静默越权 |
| Path C：`/usr/bin/defaults export` | `exitStatus=0`，返回 181 字节空 `<dict/>`（0 keys） | 无授权时静默返回空字典 |

### 3.2 单目录 `NSOpenPanel` 交互实测（`--interactive` / `--toggle`）

1. **对照组 — 选外层父目录 `~/Library/Group Containers`（已实机运行，2026-12-15）**：
   - 选中外层 `~/Library/Group Containers`（`startAccessingSecurityScopedResource == true`）后，Path A / Path B / Path C **全部仍被 TCC 拦截**（`Operation not permitted` / `nil` / 181 字节空 `<dict/>`）。
   - **结论**：macOS 27.2.1 对每个 Group Container 独立实施 TCC 隔离，外层授权不会向下穿透；必须精确选中 `group.com.apple.controlcenter` 子目录本身，并在 `NSOpenPanel` 中直达该目录并配 `NSOpenSavePanelDelegate.panel(_:validate:)` 防止误选父目录（`NSOpenPanel` 会忽略 `nameFieldStringValue`）。

2. **实验组 — 精确选中 `~/Library/Group Containers/group.com.apple.controlcenter`（已实机运行，2026-12-15）**：

| 检测项 | 实测结果（免 FDA、免录屏） | 结论 |
| :--- | :--- | :--- |
| 安全作用域书签（`bookmarkData(.withSecurityScope)`） | **成功**（`780 bytes`，`startAccessingSecurityScopedResource == true`） | 可持久化跨重启复用，无需重复弹窗 |
| Path A：直读 `group.com.apple.controlcenter.plist` | **成功**（plist `5495 bytes`，顶层 2 键：`remoteLiveActivityApplications`, `trackedApplications`，`trackedApplications` 净载荷 `4965 bytes`） | 纯公开 Foundation API 可读 |
| Path B：进程内 `_CFPreferencesCopyValueWithContainer` | **成功**（返回 `4965 bytes`，与 Path A 字节一致） | 私有 SPI 可读 |
| Path C：子进程 `/usr/bin/defaults export` | **成功**（`exitStatus=0`，`7683 bytes` XML，`trackedApplications` 净载荷 `4965 bytes`） | **单目录 `NSOpenPanel` 授权会自动继承给子进程 `/usr/bin/defaults`——完全无需任何私有 API！** |
| `trackedApplications` 二进制结构 | **40 对应用记录（数组 80 项，偶数项为 Key 字典，奇数项为 Value 字典）**；字段：`adhocBinary`, `bundle`, `isAllowed`, `location`, `menuItemLocations` | Swift `PropertyListEncoder` 编码的 `Dictionary<AppKey, AppState>` 交替数组，40 项中 `allowed=40, hidden=0` |

3. **无损实时写入与 `MenuBarAgent` 响应延迟实测（`--toggle-auto --hold 3`，已实机运行，2026-12-15）**：
   - 自动选定运行中第三方应用 `com.yetone.magpie`（pair 0，`isAllowed: true → false → 原字节还原`），同一次单目录 `NSOpenPanel` 授权下串联对比 **Path C（100% 公开 `/usr/bin/defaults import`）** 与 **Path B（`_CFPreferencesSetValueWithContainer` + `_CFPreferencesSynchronizeWithContainer`）**，并以 `MenuBarAgent` 统一日志（`com.apple.ControlCenter:SystemItemMenuBarPreferences` / `com.apple.FrontBoard:Scene` / `com.apple.menubar:analytics`）毫秒级取证：

| 对比维度 | Path C：`/usr/bin/defaults import`（**纯公开 CLI，零私有 API**） | Path B：`_CFPreferences*WithContainer`（CoreFoundation SPI） |
| :--- | :--- | :--- |
| 所需权限 | 仅单目录 `NSOpenPanel`（`group.com.apple.controlcenter`）；**免 FDA、免录屏** | 仅单目录 `NSOpenPanel`；**免 FDA、免录屏** |
| 写入耗时（`isAllowed = false`） | **`107.7 ms`**（`synced=true`，`cfprefsd` 立即回读 `false`） | **`3.79 ms`**（`synced=true`，`cfprefsd` 立即回读 `false`） |
| `MenuBarAgent` 隐藏生效 | **即时自动感知**（`Preferences: changed 'trackedApplications'` → **`+12 ms`** 后 `trailingItems.count: 12 → 11`，随后卸载目标 `FBWorkspaceScene`） | **即时自动感知**（`Preferences: changed 'trackedApplications'` → **`+10 ms`** 后 `trailingItems.count: 12 → 11`，随后卸载目标 `FBWorkspaceScene`） |
| 原始字节写回与恢复 | **`162.1 ms`**，`exactByteMatch=true`；**`+23 ms`** 重建并激活 `FBWorkspaceScene`，**`+41 ms`** 后 `trailingItems.count: 11 → 12` | **`2.77 ms`**，`exactByteMatch=true`；**`+20 ms`** 重建并激活 `FBWorkspaceScene`，**`+66 ms`** 后 `trailingItems.count: 11 → 12` |
| 是否需重启 `ControlCenter`/`MenuBarAgent` | **否（零重启）** | **否（零重启）** |

   - **额外架构发现**：macOS 27 下第三方菜单栏图标由 `MenuBarAgent` 通过 FrontBoard `FBWorkspaceScene`（`com.apple.appkit.status-items:*`）托管渲染，未授予录屏权限的进程调用 `CGWindowListCopyWindowInfo` 看不到这些状态栏窗口（`count=0`），这与本 PoC 的「零录屏权限」目标一致；而 `MenuBarAgent` 原生实时监听 `trackedApplications` 变更，无需 Assessment Mode 断言，因此**天然具备「按应用精细显隐」且对顶部时钟/通知中心/控制中心点击 0 干扰、0 闪烁、0 紫点**。

---

## 4. 架构可行性总结（供新 ADR 评审）

- **结论**：**纯公开工具链方案（`NSOpenPanel` 单目录安全作用域书签 + `/usr/bin/defaults export/import`）在 `macOS 27.2.1 (26B131)` 上已 100% 闭环验证可行**。
- **对比现有 `ADR-033`（`MBAssessmentModeAssertion`）的核心优势**：
  1. **零私有 API**：连 `_CFPreferences*WithContainer`、`MenuBarClientCore` 都可完全不用；
  2. **零录屏、零完整磁盘访问（FDA）、零紫点**：仅一次单目录 `NSOpenPanel` 授权并持久化 780 B 安全作用域书签；
  3. **时钟 / 通知中心 100% 原生无感**：不再持有 Assessment Mode 断言，彻底摆脱点击时钟时的挂起重放、系统图标左移或任何闪动；
  4. **真正按应用精细隐藏**：从“隐藏全部第三方应用”升级为“逐应用开关 + 分组一键折叠/展开”，且单次切换端到端仅 `~120 ms`（写入 `~108 ms` + `MenuBarAgent` 生效 `12 ms`）。
- **需在生产 ADR 中设计的防护边界**：
  1. **防外部并发写覆盖**：每次写入前必须先 `defaults export` 读最新 `trackedApplications`，仅修改本应用管理的条目 `isAllowed`，绝不用陈旧全量快照覆盖用户在「系统设置 → 菜单栏」中刚刚调整的开关；
  2. **异常退出/停用自动恢复**：持久化记录「被敛星临时折叠前的用户原始 `isAllowed` 基线」，支持应用退出、插件卸载或一键恢复原状；
  3. **子进程有界执行与容错**：`defaults export/import` 必须经有界超时看门狗执行，且针对未授权/书签失效提供降级引导（与现存 `ADR-033` 模式平滑切换或共存）。
