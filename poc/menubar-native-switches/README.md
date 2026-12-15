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

### 2.3 无损单应用实时切换验证（自动字节级回滚）

```bash
bash poc/menubar-native-switches/run_poc.sh --toggle <bundleID> --method cfprefs --hold 3
```

会先将原始 `trackedApplications` 字节备份至 `/tmp/weavepivot-native-switch-backup.bin`，翻转目标应用的 `isAllowed` 保持 3 秒（可肉眼验证图标显隐耗时及点击时钟 0 闪烁），退出时在 `defer` 中按原始字节无损写回并校验 `exactByteMatch=true`。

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

- **状态**：未执行（Not Run，需要本机桌面手动点击一次 `NSOpenPanel` 授权确认）。
- 实机运行上述命令后，将补充以下结论作为未来是否签发新 ADR 的裁决依据：
  1. 单目录 `NSOpenPanel` 授权是否足以让非沙盒签名应用免 FDA 读写 `trackedApplications`；
  2. Path B（`_CFPreferences*WithContainer`）与 Path C（`/usr/bin/defaults export/import`）在单目录授权下各自成败；
  3. 切换 `isAllowed` 后 `MenuBarAgent` 的实际响应延迟，以及是否完全免除点击时钟闪烁与隐藏系统图标问题。
