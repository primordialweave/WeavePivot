# POC-NOTCH — 织岛刘海与顶边悬浮窗口隔离实验（M1a）

> **所属里程碑**：M1a · **关联需求**：`ISL-01`、`ISL-02`、`A11Y-01`（及部分 `CORE-01`、`SEC-01`）
> **状态说明**：本 SwiftPM 包为独立技术验证工程，与根目录正式生产工程隔离。自动化测试与内置刘海屏几何贴合已验证；完整多显示器与系统状态真机手工矩阵见 [TEST_CHECKLIST.md](TEST_CHECKLIST.md) 与 [POC-NOTCH 实测报告](../../docs/testing/reports/POC-NOTCH-2026-11-17.md)。

---

## 1. 实验目标与边界

验证仅使用 macOS 公开 API（非激活 `NSPanel` + `SwiftUI` + `NSScreen` 安全区与辅助顶区属性）在真实显示器顶边承载织岛各状态，并验证「后台任务状态与面板可视展示态彻底解耦」。

- **有刘海屏幕**：通过 `NSScreen.auxiliaryTopLeftArea` 与 `auxiliaryTopRightArea` 校验中央摄像头缺口；静默态与悬停态采用 `NotchRestingShape`（纯黑平顶圆底 + 整数外框对齐 + 精确半点内容裁剪）贴合缺口，绝不覆盖两侧系统菜单；展开面板始终处于菜单栏安全区下沿 `8pt` 以下。
- **未知几何或强制降级**：渲染实验性顶部独立胶囊；无效几何则安全跳过绘制。
- **实验编译基线**：本隔离包保留初期验证设定的 `macOS 12.0` 编译下限与临时标识 `local.weavepivot.poc.notch-window`（无沙盒、无团队签名）；正式生产工程在 M2 阶段按 ADR-007 统一采用 `macOS 26.0+`。

---

## 2. 本地运行与自动化验证命令

在仓库根目录执行：

```bash
# 运行纯领域状态机与几何单元测试
swift test --package-path poc/notch-window

# 构建独立 .app 实验包并手动体验
bash poc/notch-window/build.sh
open poc/notch-window/output/NotchWindowPoC.app

# 执行完整可复现自动化证据采集（单元测试 + Release 构建 + 严格签名校验 + 3 轮冒烟采样）
python3 poc/notch-window/verify.py
```

- 手动打开后可通过菜单栏图标切换紧凑/展开态、切换实验性独立胶囊或退出；点击顶部黑条展开面板，按 `Esc` 收起；合成后台任务 2 秒自动完成且支持独立取消；内置合成文本拖放仅校验 `UTType` 而不读取或存储真实用户文件内容。
- `--smoke` 冒烟模式会自动屏蔽真实物理鼠标移动与监听器，防止桌面指针微动与注入事件产生竞态。

---

## 3. 公开 API、权限与回滚说明

- **调用的公开框架**：`AppKit`（`NSApplication`、`NSStatusBar`、`NSPanel`、`NSHostingView`、`NSTrackingArea`、`NSEvent`、`NSScreen`、`NSWorkspace`）、`SwiftUI`、`UniformTypeIdentifiers` 及 Darwin `getrusage` / Mach `task_info`。零第三方依赖。
- **零敏感权限请求**：不请求屏幕录制、辅助功能、输入监控或网络权限；不读取系统剪贴板或用户磁盘文件；诊断日志不含硬件序列号、UUID 或其他前台应用身份信息。
- **回滚方式**：从菜单退出实验应用，直接删除被忽略的 `.build` / `output` 构建产物即可，无需恢复任何系统或用户设置。
