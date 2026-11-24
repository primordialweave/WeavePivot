# PROTO-FLOW-01 / ARCH-01 / FLOW-02 — 织流与工具箱（V0.2–V0.3 演进蓝图）工程批注单

> **原型编号**：`PROTO-FLOW-01`、`PROTO-ARCH-01`（V0.2 Must/Should，M6 准入）；`PROTO-FLOW-02`（V0.3 Must，M7 准入）
> **关联需求**：`FLOW-01`、`ARCH-01`、`FLOW-02`（依据 ADR-005 / ADR-014：**不属于 V0.1 MVP 范围，严禁在 V0.1 构建中提前暴露空壳入口**）
> **源与导出文件**：
> - V0.2 织流预设中心与安全解压/图片转换：`source-flow-presets-and-toolbox.html` → `prototype-flow-presets-and-toolbox-light-v2@2x.png`（`1440×860 pt` / `2880×1720 px @2x`）
> - V0.3 可配置串行工作流编排器（深色）：`source-flow-configurable-editor.html` → `prototype-flow-configurable-editor-dark-v2@2x.png`（`1440×780 pt` / `2880×1560 px @2x`）

---

## 1. V0.2 与 V0.3 演进边界契约

1. **V0.2 侧栏原地解锁**：在保持主窗口 `240 pt` 悬浮液态玻璃侧栏结构不变的前提下，点亮「织流（`wp-icon-weave-flow`）」与「工具箱」两项导航。
2. **三大首发预设工作流（`FLOW-01`）**：
   - 预设 1：`区域截图` → `Vision 离线 OCR` → `合并多余断行清洗` → `写回剪贴板并预览`；
   - 预设 2：`选中织台图片` → `ImageIO 批量格式转换与尺寸规整（只读原件）`；
   - 预设 3：`选中多项织台素材` → `汇总生成标准 .zip 归档包`。
3. **安全归档解压护栏（`ARCH-01`）**：执行解压前强制校验是否存在路径穿越（`../`）、指向外部的符号链接劫持以及异常高膨胀比（解压炸弹防护），并在界面显式展示安全预检通过状态。
4. **V0.3 串行编排器（`FLOW-02`）**：支持步骤增删排序、单步参数检查器、协作式取消（`Task.isCancelled`）与失败步骤独立重试。
