# 织枢 · 液态玉器动态图标系统规范（Liquid-Glass Jade Dynamic Icon System V2.0）

> 适用于 `poc/jade-workspace/` 原生 SwiftUI 视觉原型；参考 [`kubai087/kubai-icons`](https://github.com/kubai087/kubai-icons) 的分层动态构造哲学与动效曲线，以 **100% 原生 Swift 6 + SwiftUI `Canvas`（Metal 加速）** 实现，融合**「液态玻璃（Liquid Glass） × 温润玉石（Carved Jade） × 中国传统器物美学（Song Dynasty Craft）」**。

---

## 一、核心设计哲学：三层液态玉器构型

摒弃单薄的平面线框图标，每一枚图标都按真实玉器与液态玻璃的物理层次自后向前叠放（遵循 Kubai 分层原则，避免接缝双描边）：

1. **后片玉胎（`.backJade`）**：温润实体玉石渐变（玉冠 `crown` → 玉体 `body` → 倒角深边 `deepEdge`），平底器物带 `1.35` 单位底部玉厚带（Bottom Bevel Band）；内置偏下径向次表面透光晕（玉肉「水头」）与顶部湿润抛光内发光，并向底面投射柔和的彩色环境落影（阴影固定在旋转变换外层，确保主光恒从上方来）。
2. **中间内容层（`.ivory`）**：温润羊脂白玉片 / 宣纸（`#FCFEFD → #EFF8F4`），嵌于后片玉胎与前片液态玉玻璃之间（如书匣中的宣纸卷、手札纸页、日晷表盘、博古架内格），被容器包裹时不加黑边。
3. **前片液态玉玻璃（`.frontGlass`）**：半透明冰种液态玻璃釉层（顶部 `0.86` → 中段 `0.74` 折射透底 → 底部 `0.92` 次表面反光），让后方的白玉宣纸与玉胎隐约透光折射；叠加斜向 `45°` 玻璃折射高光带、顶部 `0.90` 单位锐利亮白折射刃，并以独立上圆角（`1.6–2.0`）错开后片轮廓，让前后遮挡一目了然。
4. **外描边工艺（Outside Stroke）**：参照 `kubai-icons` 的外描边遮罩原理，在 SwiftUI `GraphicsContext` 内先绘制 `2×` 线宽再用 `.destinationOut` 镂空内部，确保描边 **100% 落在轮廓外侧**：既保持玉体饱满面积不被挤压，也杜绝半透明液态玻璃填充被内侧描边弄脏。
5. **点睛朱砂印（`.cinnabarSeal`）**：在卷轴、书签、织台、盘长结、编钟舌、腰佩绳眼等东方器物节点点缀极克制的朱砂红玉印，收束画面视觉重心。

---

## 二、标准画布、网格与光学尺度

- **逻辑画布**：`31 × 29`（居中 `(15.5, 12.5)`，外留 `1.5` 单位安全边距，确保外描边与落影绝不裁切）。
- **四大视觉基准框（Keylines）**：圆 Ø `23`、方 `20.6`、横 `23 × 18.4`、竖 `18.4 × 23`；主圆角 `KR = 2.2`（加 `1.0` 外描边后观感圆角 `3.2`），内容圆角 `CR = 1.2`。
- **三种光学渲染形态（`JadeIconStyle`）**：
  - `.relief`（全彩液态玉器）：完整三层玉胎/白玉/液态玻璃 + 彩色落影 + 动态形变；用于 `JadeGlyph` 白玉光托、侧栏激活项、设置分类、工具箱卡片与织流节点。
  - `.duoJade`（轻盈玉玻）：保留完整三层玉质与液态玻璃构造，落影收敛至轻盈级，适配 `15–20 pt` 导航与列表项。
  - `.engraved`（阴刻高对比单色）：用于深色/高饱和翡翠按钮内部（白字/深墨单色）及极小方向箭头，保留完整悬停动效。
- **无障碍自适应**：
  - **降低透明度 / 提高对比度**：自动退化为高对比实色玉胎与纯白内容，关闭玻璃折射光带与投影，外轮廓保持清晰。
  - **减少动态效果（Reduce Motion）**：自动关闭插值动画，状态即时到位。

---

## 三、物理悬停动效引擎（Kubai-Inspired Native SwiftUI）

- **时间曲线**：`cubic-bezier(0.22, 1.0, 0.36, 1.0)`，时长 `460 ms`，支持任意时刻**中途折返无跳帧**。
- **零空转开销**：采用 SwiftUI `Animatable`（`JadeAnimatedIconCanvas`）逐帧驱动 `progress ∈ [0, 1]`，静止时 **0% 额外 CPU / 零常驻定时器**，仅在悬停触发的 `460 ms` 内渲染。
- **父容器悬停联动（`.jadeHoverTrigger()`）**：对标 Kubai 的 `trigger="parent"`，通过 `@Environment(\.jadeIconHovered)` 让按钮、侧栏入口、工具箱卡片、织流节点、文件卡片与剪贴板记录在悬停时自动唤醒子图标的器物动效。
- **阻尼收束**：编钟（`bell`）、腰佩（`tag`）、拂尘（`broom`）等往复动作采用 `(1 - t) * sin(kπt)` 阻尼振荡函数，起止速度平滑归零。

---

## 四、91 枚中国传统玉器意象与动态目录

### A. 核心模块（8）
| 图标 | 名称 | 中国传统玉器意象与悬停动效 | 默认材质 |
| --- | --- | --- | --- |
| `brand` | 织枢 | 双环织枢玉结 · 悬停合扣并点亮朱砂印心 | 随主玉 |
| `desk` | 织台 | 三叠如意玉案 · 悬停三层舒展露白玉卷 | 随主玉 |
| `flow` | 织流 | 玉珠连环织流 · 悬停玉珠沿丝线错移 | 随主玉 |
| `clipboard` | 剪贴板 | 如意玉夹手札 · 悬停如意夹微抬、宣纸落笔批钩 | 随主玉 |
| `capture` | 截图 | 回纹窗棂取景 · 悬停窗角向内定焦、镜头珠收束 | 随主玉 |
| `files` | 文件 | 青玉书匣卷夹 · 悬停液态玻璃前扉掀开、红印宣纸升起 | 随主玉 |
| `toolbox` | 工具箱 | 百宝青玉匣 · 悬停如意提手与盒盖轻掀露内托 | 随主玉 |
| `settings` | 设置 | 宋式梅花玉璧 · 悬停八瓣玉璧旋转 45°（顶光恒定） | 随主玉 |

### B. 高频操作（32）
`bell`（青玉编钟 · 阻尼轻摆）、`help`（玉璧问津）、`profile`（玉佩人影）、`search`（玉柄观镜 · 移览卷面）、`eye`（青玉明眸 · 眨眸凝视）、`sortFilter`（青玉漏筛）、`sortOrder`（阴阳双矢）、`grid`（四格博古架 · 右上玉格浮起）、`list`（竹玉简条）、`columns`（三扇玉屏风 · 舒展）、`copy`（双叠玉简 · 错出）、`moveFolder`（青玉书匣加印）、`export`（玉盘升云）、`openExternal`（破窗展卷）、`pin` / `pinFilled`（玉簪定针 / 朱玉定针）、`star` / `starFilled`（海棠玉星 · 旋绽 72°）、`trash`（青玉鼎簏 · 掀盖露笺）、`more`（三珠玉串）、`plus`（双交玉条 · 旋 90°）、`check` / `checkCircle`（玉钩 / 玉璧勾印）、`play`（玉圭启行）、`undo` / `redo`（回纹返步 / 进步）、`refresh`（双弧玉环 · 旋 180°）、`arrowLeft` / `arrowRight` / `chevronRight` / `chevronDown`（玉镞指路）、`expand`（展卷四方）。

### C. 内容与文件（19）
`text`（雕版字帖）、`image`（青绿山水画 · 双画展扇）、`video`（走马影匣 · 广角开镜）、`code`（紫玉符码）、`link`（双环玉扣 · 紧扣）、`document`（玉签折页 · 翻角露朱印）、`archive`（封缄蜜玉匣）、`unarchive`（启封蜜玉匣）、`tag`（青玉腰佩 · 轻晃）、`clock`（玉璧日晷 · 10:08 推进 25 分钟并展玻璃扇面）、`desktop`（玉屏画案）、`download`（落玉入盘）、`music`（芙蓉玉磬）、`book`（线装古籍 · 翻页）、`workBag`（玉扣公文匣）、`palette`（青玉砚盘 · 四玉色珠涌动）、`flask`（青瓷梅瓶 · 玉液涌泡）、`numberHash`（井田玉印）、`sketchGem`（琢玉宝钻）。

### D. 织流与工具箱（15）
`ocr`（窗棂拓字 · 液态玻璃扫光条纵扫）、`textClean`（玉简理行 · 星拭齐行）、`convert`（太极流转 · 旋 180°）、`split`（玉屏分卷 · 单页分双栏）、`compressImage`（缩卷聚玉）、`crop`（雕窗裁框）、`eyedropper`（玉露滴管 · 凝滴）、`jsonBraces`（花括玉印）、`regexSparkles`（灵犀星芒）、`base64`（玉码方印）、`broom`（玉柄拂尘 · 阻尼轻拂）、`power`（玉环启枢）、`command`（盘长中国结 · 旋 90°）、`bolt`（蜜玉雷纹）、`laptop`（折屏玉案）。

### E. 系统与设置（8）
`sliders`（玉算调珠 · 三珠拨动）、`layoutSplit`（双扉玉窗）、`cloudSync`（祥云流转 · 云升箭起）、`shield`（玉盾护符 · 落印成钩）、`info`（玉璧铭文）、`globe`（浑仪玉球 · 经纬旋动）、`sunHorizon`（山岚旭日 · 初升）、`bookmark`（朱玉流苏签 · 垂穗绽星）。

### F. 标注工具（9）
`cursor`（玉羽指针）、`rectShape`（雕窗方框）、`ovalShape`（玉环椭镜）、`arrowDiagonal`（飞羽玉矢）、`pencil`（狼毫玉管笔 · 运墨画线）、`stepBadge`（玉珠序号）、`mosaic`（冰裂青瓷纹 · 流光）、`highlighter`（朱砂蜜玉笔 · 抹亮）、`sticker`（雕玉花贴 · 翘角旋花）。

---

## 五、源码结构与核验方式

- `Components/JadeIconEngine.swift`：`31 × 29` 几何引擎、`JadeIconLayer` 声明式图层与 Metal 加速渲染器（外描边 `.destinationOut`、次表面玉光、液态玻璃折射、无障碍实底降级）。
- `Components/JadeIconSystem.swift`：91 枚语义目录、传统器物动效说明、九玉种映射、`.jadeHoverTrigger()` 与 `Animatable` 动态视图 `JadeIcon`。
- `Components/JadeIconPathsCore.swift` / `JadeIconPathsContent.swift` / `JadeIconPathsTools.swift`：全量 91 枚动态玉器蓝图。
- 自动化自检：`JADE_RENDER_PROOF_DIR="$PWD/.build/jade-dynamic-icons-proof" swift test --package-path poc/jade-workspace` 会校验全部 91 枚图标在 `0% / 50% / 100%` 三帧均有有效几何，并生成 91 枚全览图鉴 `icon-system-atlas.png` 与 16 枚代表性图标 `0% → 35% → 70% → 100%` 动效关键帧自检表 `icon-motion-frames.png`。
