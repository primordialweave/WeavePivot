# PROTO-DESK-01 — 织枢主窗口与织台（Weave Desk）工程批注单

> **原型编号**：`PROTO-DESK-01` · **版本归属**：V0.1 Must / Should（阻塞 M4 准入）
> **关联需求与测试**：`CORE-01`、`DESK-01`、`DESK-02`、`DATA-01`、`ADR-014`、`ADR-015` · 对应 `TC-DESK-01..04`、`TC-DATA-02`
> **源与导出文件**：
> - 浅色主窗口网格与多选：`source-desk-grid-multiselect-light.html` → `prototype-desk-grid-multiselect-light-v2@2x.png`（`1440×880 pt` / `2880×1760 px @2x`）
> - 深色主窗口网格与多选：`source-desk-grid-dark.html` → `prototype-desk-grid-dark-v2@2x.png`（`1440×880 pt` / `2880×1760 px @2x`）
> - 列表视图、竹影空状态与拖放/缺失态：`source-desk-list-empty-drop.html` → `prototype-desk-list-empty-drop-light-v2@2x.png`（`1440×840 pt` / `2880×1680 px @2x`）

---

## 1. 窗口栅格与 Liquid Glass 分层规格

- **主窗口尺寸**：推荐默认 `1280 × 800 pt`，最小限制 `1024 × 640 pt`，窗口外圆角遵循 macOS 26 标准同心圆角。
- **第 1 层（Liquid Glass 悬浮控制层）**：
  - 左侧 `NavigationSplitView` 悬浮侧栏：宽 `236–240 pt`，V0.1 严格仅渲染「织台 / 剪贴板 / 截图记录 / 偏好设置」四项真实入口；
  - 顶部筛选与搜索胶囊条：`GlassEffectContainer(spacing: 12)` 承载分类胶囊与 `WeaveSearchField`（响应 `⌘F` 与 `⌘K`）；
  - 底部多选批量操作浮岛（`BatchActionBar`）：仅在选中数 `≥ 1` 时自底向上轻柔浮现，宽随内容自适应（`max-content`），距底边 `16 pt`。
- **第 2/3 层（高可读实底画布与空状态肌理）**：
  - 内容区背景固定使用 `color.surface.canvas`（浅色 `#F7FAF8` / 深色 `#111716`），网格间距 `16 pt`，外边距 `20–24 pt`；
  - `AssetTile` 卡片固定使用实底 `color.surface.card`、圆角 `16 pt`（内嵌缩略图圆角 `10 pt`），**严禁在卡片上叠加 `glassEffect`**；
  - 空状态叠加 Batch 02 `background-bamboo-*-window` 留白插画与 `pattern-ruyi-cloud`，正文严格落在左侧 `x = 8%–56%` 高对比安全区。

---

## 2. 交互、拖放与键盘焦点序

1. **Tab 区域流转顺序**：`① 左侧导航栏` → `② 顶部分类筛选胶囊组` → `③ 搜索框（⌘F 直达）` → `④ 网格/列表视图切换器` → `⑤ 素材卡片区（方向键导航、Space 预览、⌘A 全选、Shift 连选）` → `⑥ 底部批量操作浮岛`。
2. **非破坏性原件保护视觉契约**：
   - 外部文件拖入卡片显式标记「外部文件引用 · 0 字节拷贝」；
   - 当原文件移动或外接盘拔出时，卡片切换为虚线琥珀色边框（`missingExternalFile`），提供「重新定位文件…」与「移除引用」两个非破坏性按钮；
   - 批量栏红色移除按钮文案明确标注「移出织台（保留原文件）」。
