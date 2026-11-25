# 织枢 WeavePivot — 早期版本（V0.1 / V0.2）行业对标与全面超越基准

> **文档版本**：V1.0 · **最后更新**：2026-11-25 · **关联基准**：[FEATURE_MATRIX.md](FEATURE_MATRIX.md)、[PRD.md](PRD.md)、[DESIGN_SYSTEM.md](../design/DESIGN_SYSTEM.md)、[DECISIONS.md](../decisions/DECISIONS.md)、[PLUGIN_ARCHITECTURE.md](../engineering/PLUGIN_ARCHITECTURE.md)
> **目标定位**：织枢早期版本不是拼凑功能的工具箱，而是针对 macOS 26+ 的精品桌面效率中枢——每个核心模块均须明确对标行业商业头部与优质开源实现，在**功能闭环、外观材质、动画质感、操作效率与数据主权**五个维度实现全面超越。

---

## 1. 早期版本（V0.1 与 V0.2）功能边界总览

### 1.1 V0.1（MVP · 精品核心闭环）
核心链路：**快捷键 / 顶边唤起织岛 → 剪贴板 / 区域截图 / 拖入采集 → 织台统一暂存与检索 → 粘贴回填或跨应用无损拖出**。

- **CORE-01（Must）**：`LSUIElement` 轻量常驻菜单栏（`20×18 pt` 模板标）、统一液态玻璃侧栏主窗口（仅开放「织台 / 剪贴板 / 截图记录 / 设置」，零空壳占位）、双语实时切换、优雅退出。
- **CORE-02（Must）**：零权限 Carbon 全局热键（`⌥Space` / 备选 `⇧⌘I`、`⇧⌘V`、`⇧⌘6`、`⇧⌘D`）、系统冲突预检（拦截 `⇧⌘3/4/5`、`⌥⌘H` 等）与菜单栏保底。
- **ISL-01 / ISL-02（Must）、ISL-03（Should）**：有刘海屏全状态顶边光学融合（`#000000` 领口 + 深曜青玉 Liquid Glass + 内凹顶肩）+ 无刘海顶部液态胶囊降级；六态确定性转换、正交后台任务微徽标、`Esc` 分层收起不杀任务。
- **CLIP-01 / CLIP-02（Must）、CLIP-03（Should）**：文本/富文本/图片/文件/链接采集、**多表示容错回退**、SHA-256 去重置顶、全文检索、Pin、一键回填；暂停记录（不回溯）、敏感标记拦截、排除应用、30天/500条或「仅内存模式」、一键原子清空。
- **CAP-01（Must）、CAP-02（Could）**：用户主动区域截图（鼠标框选 + `1pt` 键盘微调）、多屏负坐标与 Retina 裁剪、`currentHostOnly` 局部剪贴板保护、液态玻璃预览条（复制/另存为/入台）、权限拒绝与撤回恢复引导；（Could：离线 Vision 中英 OCR 与轻量标注）。
- **DESK-01（Must）、DESK-02（Should）**：统一 `WeaveAsset` 暂存席、网格/列表双视图、分类筛选胶囊与搜索、多选与底部液态玻璃批量栏、外部文件引用保护 + 失联重定位、`NSItemProvider` 跨应用拖出。
- **TASK-01 / DATA-01 / A11Y-01 / DIST-01（Must）**：`TaskEngine` 异步任务底座、系统 `libsqlite3`（FTS5）+ `O_NOFOLLOW` UUID 安全缓存池、全键盘/VoiceOver/四种外观无障碍适配、Developer ID 签名与 Apple 公证。
- **SIG-04 / SIG-05（Must）、SIG-01 / 02 / 03 / 06 / 07（Should）**：玉振水波涟漪与触觉、引力唤岛顶边磁吸（织岛附近 `60pt` + 防抢焦）、墨晕生长、归岛飞线、键盘优先检索、雾隐护盾（`⇧⌘M`）、织结流光。

### 1.2 V0.2（效率跃迁与织流首秀）
- **FLOW-01（Must）**：侧栏与织岛正式解锁「织流」预设工作流（如：截图提取文字并清洗换行、图片批量压缩转格式、选中素材一键打包归档）。
- **CAP-02（Complete）**：离线 Vision OCR 与基础标注（矩形/箭头/荧光笔/马赛克/文字 + 撤销重做）完整交付并与织流串联；青玉贴屏参考窗升级为 Must。
- **ARCH-01（Should）**：安全 ZIP 归档结构预览、防路径穿越/解压炸弹校验解压、常见图片格式（PNG/JPEG/WebP/HEIC）批量无损/有损转换。
- **DOCK-01（Conditional）**：仅在独立 `poc/dock-preview/` 验证公开 API 边界通过后准入的轻量窗口预览与切换面板（绝不注入系统 Dock）。

---

## 2. 逐功能行业头部对标与全面超越矩阵（V0.1 + V0.2）

| 模块 / 需求 | 商业头部标杆 | 优质开源参考（许可证） | 功能维度超越点 | 外观、动画与操作性超越点 |
|---|---|---|---|---|
| **核心壳层与热键**<br/>`CORE-01/02` | **Raycast**<br/>**Bartender** | **sindresorhus/KeyboardShortcuts**（MIT） | 出厂即规避 `⇧⌘3/4/5`、`⌥⌘H` 等系统保留键；零权限 Carbon 热键与菜单栏保底双通路；主窗口严格隔离 V0.2 未完成入口，零空壳弹窗。 | 原生 `NavigationSplitView` 悬浮液态青玉侧栏 + 系统原生 PingFang SC/SF Pro 排版，无需登录账号、零 Electron 内存膨胀、热键冲突即时内联提示。 |
| **织岛与标志体验**<br/>`ISL-01..03`<br/>`SIG-01..05/07` | **Alcove**（动效标杆，依赖私有 API）<br/>**NotchNook**（小组件托盘）<br/>**Droppy** | **cyclop**（MIT，Swift 6 零依赖固定画布/动态穿透/自适应采样）<br/>**DynamicNotchKit**（MIT）<br/>**DynamicLanding**（MIT）<br/>**boring.notch**（GPL-3.0，仅看思路）<br/>**SuperIsland**（声明式视图树） | 100% 公开 API 达成全状态顶边光学融合；静默态零遮挡、零轮询；展示态与 `activeTasks` 正交解耦，按 `Esc` 不杀后台任务；内建键盘优先跨插件检索（`SIG-03`）。 | 刘海领口 `#000000` 纯黑消隐 + 整数外框半点遮罩（无 `1pt` 顶缝或 `0.5pt` 凸出）；120Hz 可打断弹簧（ADR-012）+ 墨晕生长 + 玉振水波触觉 + 归岛飞线 + 织结流光；无刘海屏自动降级顶部液态胶囊。 |
| **剪贴板与雾隐**<br/>`CLIP-01..03`<br/>`SIG-06` | **Paste**（卡片瀑布视觉，强制年费订阅+云同步争议）<br/>**Raycast Clipboard**（键盘极速检索，长保留需 Pro） | **Maccy**（MIT，原生轻量、数字快选、无格式粘贴、敏感标记清理） | 免费本地永久闭环，无强制订阅或强制 iCloud 上传；**多表示容错回退**（修补首格式空字节丢条目痛点）；支持 iPhone 连续互通 `6s` 异步图像流；`SQLite FTS5` 秒级检索 + `:memory:` 无痕模式 + 暂停不回溯。 | 兼具 **Maccy 的毫秒键控速度** 与 **超越 Paste 的液态青玉卡片/快取双视图**；全浅深色与高对比下 WCAG AA ≥ `5.12`；独创 **`⇧⌘M` 雾隐护盾**（遮罩隐藏字符长度 + 悬停单条临时窥视），公开场合防社死。 |
| **区域截图与 OCR**<br/>`CAP-01/02` | **CleanShot X**（Quick Access 预览条、标注与云订阅）<br/>**Shottr**（极速原生 + 放大镜准星） | **FreeShot**（MIT，AppKit + ScreenCaptureKit + Vision + Carbon 零依赖）<br/>**Shotty**（MIT，图片+文件双表示粘贴板）<br/>**OpenShot** / **DodoShot** / **Lenscap**（MIT） | 多屏负坐标与混合 DPI（1x/2x）像素级裁剪；默认写 `currentHostOnly` 避免大图阻塞通用剪贴板；屏幕录制权限拒绝与运行中撤回均有中文恢复引导、绝不产黑图；V0.2 离线 Vision OCR + 标注与织流直通。 | 鼠标框选 + `1pt` 方向键微调精准到像素；截完弹出 **Liquid Glass 预览条**，点击「收入织台」触发 **青玉归岛飞线（`SIG-02`）** 无缝汇入统一素材库，无需在截图目录与桌面间翻找临时文件。 |
| **织台与拖放中枢**<br/>`DESK-01/02` | **Dropover**（轻晃唤囊 + 临时架）<br/>**Yoink**（侧边磁吸架） | **OpenYoink**（MIT，菜单栏常驻 + 顶部岛与暂存架共享状态） | 打破剪贴板、截图、文件、链接四大工具孤岛（统一 `WeaveAsset`）；外部文件默认非破坏性 Bookmark 引用（零双倍占地、清空绝不误删原件），支持失联文件一键重定位。 | 顶边磁吸（`SIG-05` 仅限织岛附近水平区，临时禁止激活 + 立即交还防抢焦）+ 主窗口网格/列表双视图与 **底部 Liquid Glass 多选浮岛**；`NSItemProvider` 原生跨应用多选拖出，零视觉拥挤与零焦点窃取。 |
| **微内核与数据底座**<br/>`DATA-01` / `TASK-01`<br/>`ADR-016` / `ADR-020` | **Raycast**（扩展统一渲染）<br/>Apple 系统原生 HIG 标准 | **cyclop**（零开销停用）<br/>**SuperIsland**（声明式树，仅借鉴思路） | 首版起「`WeavePluginKit` + `WeaveKernel` + `WeaveServices`」微内核架构，内置与未来扩展同契约，禁用插件立即归零后台开销（`0.0% CPU`）；`libsqlite3` FTS5 + POSIX `O_NOFOLLOW` 防穿越缓存 + 孤儿对账。 | 严格执行 ADR-015 **液态玻璃三层分离**（绝不玻璃叠玻璃）；全部文案支持中英双语、全键盘 Tab 环、VoiceOver、「减少动态效果」与「降低透明度」精确退化。 |
| **V0.2 织流与工具**<br/>`FLOW-01` / `ARCH-01`<br/>青玉贴屏 / `DOCK-01` | **Clop**（拖拽/剪贴板瞬时优化）<br/>**Keka**（归档解压）<br/>**ImageOptim**（无损压缩）<br/>**AltTab**（窗口切换） | **Clop**（GPL-3.0，仅参考 UX）<br/>**ImageOptim**（GPL-2.0，仅参考思路）<br/>**Keka**（GPL-3.0，仅参考思路）<br/>**AltTab**（GPL-3.0，仅参考思路） | 织流 presets 直接串联已有织台/截图/剪贴板动作（`UTType` 算子组合），免去在截图、OCR、压缩、归档四个独立 App 间来回导出；ZIP 解压前置安全结构预览与路径穿越/解压炸弹拦截；青玉贴屏支持滚轮调透明度与点击穿透描图。 | 拖放与批量转换统一在液态青玉卡片流内完成，复用织岛正交进度微徽标与 `SIG-07` 织结流光（不弹粗糙模态进度框）；`DOCK-01` 严守公开 API 条件准入，绝不注入系统 Dock。 |

---

## 3. 开源参考合规红线（开发实施必守）

1. **零私自引入第三方包**：遵守 `AGENTS.md` 第 3 节，V0.1 核心（包括 `Carbon` 热键、`libsqlite3` FTS5、`ScreenCaptureKit`、`Vision`、`ImageIO`、`NotchIslandShape`、`PointerSampler`）优先以 Apple 系统原生框架自研实现；未写入 `DECISIONS.md` 严禁添加外部 SPM 依赖。
2. **MIT 开源项目**（`Maccy`、`cyclop`、`DynamicNotchKit`、`DynamicLanding`、`FreeShot`、`Shotty`、`OpenShot`、`DodoShot`、`Lenscap`、`OpenYoink`、`KeyboardShortcuts`）：可深入阅读其架构、事件时序、公开 API 组合与测试策略并借鉴工程模式。
3. **GPL-2.0 / GPL-3.0 开源项目**（`boring.notch`、`Atoll`、`Clop`、`ImageOptim`、`Keka`、`AltTab`）：**仅限作为产品交互、动效节奏与 UX 体验参照，严禁复制、直译或衍生其任何源代码**。

---

## 4. 「全面超越」量化验收准绳（进入 UI/插件研发门禁）

1. **外观保真**：严格遵守 ADR-015 三层分离（刘海领口 `#000000`、悬浮控制层 Liquid Glass、内容画布清晰实底零玻璃叠玻璃）；全表面 WCAG AA 对比度达标（正文 ≥ `4.5:1`，现已全表 ≥ `5.12:1`）。
2. **动画质感**：全过渡采用 ADR-012 可打断弹簧（`150/220/280/180/600 ms`），空闲状态下 **0 个常驻循环动画**，120Hz ProMotion 实机通过 `xctrace` 帧管线验收，并完整适配 Reduce Motion。
3. **操作效率与零打扰**：高频任务（唤岛检索、区域截图、剪贴回填、织台多选拖出）100% 键盘可达；后台入库、任务完成与顶边磁吸悬停期间 **前台应用与键盘焦点零抢占**；删除/清空 **零外部原件误删**。
4. **隐私与诚实**：零账号绑定、零默认联网、零隐藏权限探测；未在真机实测的交互项一律按 `TEST_PLAN.md` 标注为 **未执行（Not Run）**。
