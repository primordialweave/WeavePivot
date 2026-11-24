# PROTO-ISL-01 / 02 — 织岛（Weave Island）模块原型与工程批注单

> **原型编号**：`PROTO-ISL-01`、`PROTO-ISL-02` · **版本归属**：V0.1 Must（阻塞 M2 准入）
> **核心修订**：全状态 **100% 锚定屏幕最顶边与物理刘海无缝一体生长（`NotchIslandShape` 顶肩内凹圆角 + 曜黑青玉渐融材质）**，彻底消除刘海与展开面板之间的纵向断层；仅在无刘海外接屏切换为菜单栏下方独立胶囊。
> **源与导出文件**：
> - 浅色桌面六态刘海融合：`source-island-states-light.html` → `prototype-island-states-light-v2@2x.png`（`1440×860 pt` / `2880×1720 px @2x`）
> - 深色桌面六态刘海融合：`source-island-states-dark.html` → `prototype-island-states-dark-v2@2x.png`（`1440×860 pt` / `2880×1720 px @2x`）
> - 刘海融合 vs 无刘海胶囊降级与无障碍对照：`source-island-fallbacks.html` → `prototype-island-fallbacks-v2@2x.png`（`1440×820 pt` / `2880×1640 px @2x`）

---

## 1. 刘海一体融合几何规格（`NotchIslandShape`）

1. **顶边零间隙锚定**：有刘海屏上，自定义 `NSPanel`（`.borderless` + `.nonactivatingPanel`、`level = .statusBar`）的 `frame.maxY` 恒等于 `screen.frame.maxY`；左右顶角采用半径 `10–12 pt` 的内凹平滑圆肩（Concave Top Ears）贴合屏幕顶框。
2. **中央摄像头避让区（`cameraExclusionRect`）**：顶部正中保留 `gap.width × safeAreaTop`（实测 `185 × 32 pt`）纯黑摄像头硬件避让区，左翼（Left Wing）放置品牌微标/标题，右翼（Right Wing）放置后台进度/快捷指示，多行控件自然排布于 `y > 32 pt` 的一体延伸舱体内。
3. **各状态目标尺寸**：以 `docs/design/WEAVE_ISLAND_SPEC.md` 第 3 节为唯一基准（2026-11-19 裁决），本文件不再复述。原型 HTML 的实际渲染值与基准有小幅出入，属示意误差，不作为实现依据：
   - `awake` `246 × 38`、`compact` `446 × 70`、`result` `456 × 42`、`expanded` 宽 `524`（高随内容）、`error` 宽 `472`（高随内容）。

---

## 2. 材质、键盘焦点序与动效契约

- **曜黑青玉渐融材质**：由于物理刘海恒为纯黑，有刘海屏织岛在浅/深色壁纸下均采用顶部 `#000000` 向深曜青玉液态玻璃（`rgba(11, 23, 20, 0.91)` + 动态背景折射 + 青玉内缘高光）平滑过渡；仅无刘海外接屏 `detachedCapsule` 胶囊随系统切换浅/深色半透玻璃。
- **键盘与 `Esc` 规则**：`Tab` 在双翼及舱内按钮顺序流转；`Esc` 将织岛 `180ms` 平滑缩回物理刘海，**绝不中断 `activeTasks` 后台任务**。
