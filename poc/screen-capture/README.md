# POC-CAP — 区域截图与精确像素裁剪隔离实验（M1c）

> **所属里程碑**：M1c · **关联需求**：`CAP-01`（对应测试用例 `TC-CAP-01..03`）
> **状态说明**：自进程合成窗口真实 `ScreenCaptureKit` 截图、2× 四象限像素裁剪、PNG 编码复制与原子保存及纯坐标单元测试均已在真机通过（详见 [POC-CAP 实测报告](../../docs/testing/reports/2026-11-17/POC-CAP.md)）；真实桌面跨屏框选与权限撤回恢复流程见 [TEST_CHECKLIST.md](TEST_CHECKLIST.md)。

---

## 1. 本地运行与自动化验证命令

在仓库根目录执行：

```bash
# 运行全部 30 项坐标换算与截图会话单元测试
swift test --package-path poc/screen-capture

# 构建独立原生 .app 实验包并手动体验框选器
bash poc/screen-capture/build.sh
open poc/screen-capture/output/ScreenCapturePoC.app

# 执行完整自动化自检（单元测试 + Release 构建签名校验 + 3 轮自进程截图裁剪 + 负向对照验证）
python3 poc/screen-capture/verify.py
```

---

## 2. 手动演示与自动化安全边界

### 2.1 手动区域框选体验
- 点击「选择区域」前先通过 `CGPreflightScreenCaptureAccess()` 检查授权；未授权时展示明确权限引导与「请求权限 / 打开系统设置 / 重试」按钮，绝不自动篡改系统 TCC 配置。
- 单屏框选器同时支持鼠标拖拽与键盘控制（方向键移动、`Shift + 方向键`调整大小、`Option` 切换 `1pt` 微调、`Return` 确认、`Esc` 立即取消）。
- 仅在用户显式点击「复制」时将 PNG 写入通用剪贴板（附加 `currentHostOnly` 避免大图无意触发跨设备同步）；点击「保存」通过 `NSSavePanel` 原子写入用户选定路径；取消则立即释放内存预览。

### 2.2 自动化自检边界（`--self-test`）
- 自动化模式禁用桌面读取与手动操作，仅创建本进程专属 `128×96 pt` 无边框白/黑/红/蓝四象限合成窗口，并通过公开 `SCShareableContent.currentProcess`（严格校验精确 `windowNumber` 与自身 `PID`）调用 `SCScreenshotManager.captureImage` 捕获 `256×192 px` 图像。
- 对真实 `CGImage` 执行顶左像素坐标裁剪并核验四象限尺寸与主色，随后写入独立命名粘贴板与临时文件校验并立即清理，**全程零真实桌面截图采集、零隐私图片上传、零日志敏感路径残留**。

---

## 3. 坐标换算与框架约束要点

- AppKit 全局左下角点坐标换算公式：`x = minX - display.minX`，`y = display.maxY - maxY`（完整支持负原点副屏与反向拖拽框选）；像素边界对最小边向下取整、最大边向上取整，拒绝 `NaN`/`Infinity`、零面积、越界及 `>64M` 像素异常分配。
- 仅依赖 Apple 原生公开框架：`AppKit`、`SwiftUI`、`CoreGraphics`、`ScreenCaptureKit`、`UniformTypeIdentifiers`；正式产品工程在 M2–M4 按 ADR-007 统一以 `macOS 26.0+` 构建。
