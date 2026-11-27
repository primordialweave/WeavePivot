# 织枢青玉界面原型

以 `design/` 根目录的七张新原型图为布局参考。SwiftUI 原生窗口使用合成演示数据，可通过左侧导航逐页查看。

```sh
poc/jade-workspace/build.sh
open poc/jade-workspace/.build/JadeWorkspace.app
swift test --package-path poc/jade-workspace
```

| 页面 | 对照重点 |
| --- | --- |
| 织台 | 双卡青玉壳（左展示列表/网格 + 右详情检视）与底部悬浮批量操作栏 |
| 剪贴板 | 类型与智能分组、按日期分段的历史、内容检视 |
| 截图编辑 | 左工具栏、选框与注解画布、样式参数和底部胶片条 |
| 文件管理 | 位置与标签、五列卡片、预览与详情 |
| 织流 | 流程库、竖排节点与连接、节点参数 |
| 工具箱 | 分类工具卡、快捷入口和最近使用 |
| 设置 | 分类导航、主题卡、外观控件和实时样例预览 |

七个页面共用 158 pt 宽的青玉侧栏，侧栏距窗口左、上、下边缘均为 8 pt；正文区全部对齐文件页的统一多栏网格（`JadeLayout`：三栏页统一左栏 `15.6%` / 中栏自适应 / 右栏 `26.4%`，两栏页最右栏统一 `26.4%`，栏间距 `10 pt`）。系统红黄绿按钮位于侧栏顶部，织枢标识和页面入口排在下方，设置固定在底部。通知、帮助、关于与搜索位于标题栏右侧。`⌘F` 或 `⌘K` 聚焦当前页搜索，`Esc` 清空输入。默认窗口尺寸为 1380 × 840 pt（最小 1020 × 620 pt），窄窗下详情内容按比例适配。

用户提供的青玉山水图按比例铺满窗口。自定义组件库拆分为 `JadeComponents.swift`（墨色、字阶与动效）、`Components/{JadeMaterials,JadeSurfaces,JadeControls,JadeDisplayComponents}.swift` 与参考 `kubai-icons` 分层动态架构自研的「液态玉器动态图标系统」`Components/{JadeIconEngine,JadeIconSystem,JadeIconPathsCore,JadeIconPathsContent,JadeIconPathsTools}.swift`（详见 [ICON_SYSTEM.md](ICON_SYSTEM.md)）：以 9 种传统玉石材质（羊脂白玉、冰种青玉、帝王绿翡翠、晴水蓝玉、黄沁蜜玉、芙蓉粉玉、春彩紫玉、朱砂红玉、玄墨玉）驱动统一的 3D 蛋面玉石渲染层、macOS 26 原生 `glassEffect` / `GlassEffectContainer` 悬浮层，以及 91 枚融合中国传统器物意象的三层液态玻璃 × 玉石动态矢量图标（后片玉胎 + 羊脂白玉内容 + 前片半透明液态玉玻璃 + `.destinationOut` 外描边 + `460 ms` `cubic-bezier(0.22, 1, 0.36, 1)` 悬停形变与父容器 `.jadeHoverTrigger()` 联动，零 `SF Symbols` 残留），并在设置页支持 5 种主玉材质全应用实时切换。降低透明度或提高对比度时，山水背景、液态玻璃与雕玉高光自动切换为高对比实底；减少动态效果时关闭弹簧形变与图标悬停插值。

布局和交互使用合成数据。文件、系统剪贴板、截图、工作流执行和系统偏好均使用原型演示状态。部分参考计数按原图保留。主应用的生产模块独立运行。
