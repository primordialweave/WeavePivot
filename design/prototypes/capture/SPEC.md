# PROTO-CAP-01 / 02 — 区域截图与采集（Weave Capture）工程批注单

> **原型编号**：`PROTO-CAP-01`（V0.1 Must，阻塞 M4 准入）、`PROTO-CAP-02`（V0.1 Could / V0.2 Complete）
> **关联需求与测试**：`CAP-01`、`CAP-02` · 对应 `TC-CAP-01..04`
> **源与导出文件**：
> - 区域框选与悬浮预览动作条：`source-capture-region-and-preview.html` → `prototype-capture-region-and-preview-v2@2x.png`（`1440×840 pt` / `2880×1680 px @2x`）
> - 权限拒绝/撤回引导卡与离线 OCR/标注：`source-capture-permission-and-ocr.html` → `prototype-capture-permission-and-ocr-v2@2x.png`（`1440×820 pt` / `2880×1640 px @2x`）

---

## 1. 框选器与悬浮预览条尺寸交互契约

1. **选区遮罩与实时角标**：
   - 背景半透明暗化层 `rgba(10, 18, 16, 0.46)`；选区边框 `2 pt` 温润青玉（`#67D0B1`）配四角与四边中点共 8 枚拖拽控制手柄；
   - 左上角等宽数字尺寸标牌同步显示**逻辑点尺寸（pt）**与乘上当前显示器 `pointPixelScale` 后的**真实输出像素尺寸（px）**；右下角附像素级放大镜准星。
2. **全键盘无鼠标框选支持（`TC-A11Y-01`）**：
   - 方向键按 `10 pt` 平移选区；`Shift + 方向键`调整宽高；按住 `Option` 切换为 `1 pt` 精细步进；`Return` 确认捕获；`Esc` 立即关闭遮罩且零内存/文件残留。
3. **截图后液态玻璃悬浮动作条**：
   - 采用 `GlassEffectContainer` 胶囊造型，紧贴选区下沿 `14 pt`（若靠近屏幕底边则自动翻折至选区上方或内侧安全位置）；
   - 默认主按钮（`Return`）为**「收入织台」**（配专属模板图标 `wp-icon-capture-to-desk`），同时提供 `⌘C` 复制（`currentHostOnly` 仅本机）与 `⌘S` 原子另存为 PNG。

---

## 2. 屏幕录制权限恢复卡片（`PermissionExplainer` · `TC-CAP-02`）

- 触发时机：`CGPreflightScreenCaptureAccess()` 返回 `false` 或运行中权限被撤回导致捕获失败时展示（绝不在应用冷启动时静默弹窗）。
- 必备要素：① 清晰说明单帧按需裁剪用途；② 承诺 100% 本地内存处理零上传；③ 提供「打开系统设置 → 隐私与安全性」、「已授权，重新检测」与 `Esc` 取消按钮。
