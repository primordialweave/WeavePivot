# `MB-P4-03` 菜单栏图标紧凑间距（`NSStatusItemSpacing` / `NSStatusItemSelectionPadding`）独立 PoC 验证报告

> **状态**：独立 PoC 已完成实机验证，**未并入生产代码**（遵循 `AGENTS.md §7` 与 `docs/product/MENUBAR_ROADMAP_TRACKER.md`）。  
> **验证日期**：2026-12-13  
> **实测环境**：Apple Silicon (`arm64`) · `macOS 27.2.1 (Build 26B131)` · `MacOSX.sdk`

---

## 1. 验证目标与范围

评估通过 `NSGlobalDomain` 偏好键 `NSStatusItemSpacing` 与 `NSStatusItemSelectionPadding` 调整顶部菜单栏图标间距的可行性、公开 API 合规性、生效条件与一键恢复安全性，为维护者是否签发新 ADR 提供实机数据依据。

本实验严格隔离于 `poc/menubar-spacing/`，编译产物仅落 `/tmp/weavepivot-menubar-spacing-probe` 并在脚本退出时清理，不触碰任何生产 target，也不终止或重启用户的任何系统/第三方进程。

---

## 2. 复现步骤

```bash
bash poc/menubar-spacing/run_poc.sh
```

脚本内置 `EXIT trap`，无论是否发生异常都会把 `NSStatusItemSpacing` 与 `NSStatusItemSelectionPadding` 精确还原为实验前状态（未设置则 `defaults delete -g`）。

---

## 3. 实测结果

### 3.1 公开 SDK 头文件核查

```bash
SDK=$(xcrun --show-sdk-path)
grep -rn "NSStatusItemSpacing\|NSStatusItemSelectionPadding" "$SDK/System/Library/Frameworks/AppKit.framework/Headers/"
# 输出：NOT_IN_PUBLIC_APPKIT_HEADERS
```

- **结论**：`NSStatusItemSpacing` 与 `NSStatusItemSelectionPadding` **均不在公开 AppKit SDK 头文件中**，属于未公开的 `NSGlobalDomain` 全局私有偏好键。

### 3.2 `macOS 27.2.1 (26B131)` 实机读写、生效与恢复测量

| 阶段 | `NSStatusItemSpacing` | `NSStatusItemSelectionPadding` | 探针进程 `"WP1"` 窗口/按钮宽 | 探针进程 `"WP2"` 窗口/按钮宽 | 结果说明 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `[1/3]` 基线（初始未设置） | `unset` | `unset` | `37 pt` / `37 pt` | `39 pt` / `39 pt` | 确认本机默认无该两项全局键 |
| `[2/3]` 写入紧凑值后冷启动新探针 | `6`（`defaults read -g` 读回 `6`） | `4`（`defaults read -g` 读回 `4`） | `37 pt` / `37 pt` | `39 pt` / `39 pt` | 写入可持久化，但新启动的 `NSStatusItem` 窗口与按钮宽度在未重启系统菜单栏宿主/未重登录前**无即时收紧** |
| `[3/3]` 执行 `defaults delete -g` 还原 | `unset`（验证已移除） | `unset`（验证已移除） | `37 pt` / `37 pt` | `39 pt` / `39 pt` | 键完全删除，零残留，基线 100% 还原 |

### 3.3 生效条件与全局副作用评估

1. **非即时生效**：仅写入 `NSGlobalDomain` 无法让已运行应用或当前会话内的系统菜单栏宿主立即重排；要令 `MenuBarAgent` / `ControlCenter` 与所有已运行进程重新读取，通常需要注销重登录或强制重启系统菜单栏进程（风险高，且会短暂中断系统状态栏）。
2. **全系统全局污染**：`NSGlobalDomain` 变更会影响用户机上所有第三方与应用内置菜单栏项（不仅限于织枢），可能造成窄图标点击热区过小、macOS 大版本更新后行为失效或回退。
3. **恢复路径清晰但依赖手动/重登录**：`defaults delete -g NSStatusItemSpacing && defaults delete -g NSStatusItemSelectionPadding` 可无损清除偏好键，但视觉恢复同样依赖进程重启或重新登录。

---

## 4. 架构与合规裁决建议（供维护者审批）

**建议结论：不批准并入生产主干（Keep Out of Production / Do Not Ship）。**

核心依据：
1. **公开 API 红线（`AGENTS.md §3`）**：两项偏好键均未出现在公开 AppKit 头文件中，且通过全局域修改系统级菜单栏排版超出了「仅限公开 API、不干扰系统菜单栏全局状态」的稳健边界。
2. **收益与风险不对称**：`macOS 27.2.1 (26B131)` 实测无法做到无感热更新，强推重启/重登录体验割裂；而敛星已通过**三态分组（`MB-P1-01`）+ 宽屏/刘海屏自适应方案（`MB-P2-01`）+ 顶部悬停/滚动临时展开（`MB-P3-02`）+ 系统控制中心只读引导（`MB-P4-02`）**完整解决了窄屏图标拥挤问题。
3. **如未来确需保留实验室入口**：须先签署专项 ADR，且严禁在应用内静默写入或强杀 `ControlCenter`，仅可作为用户显式确认的离线命令参考并配对一键清除命令。
