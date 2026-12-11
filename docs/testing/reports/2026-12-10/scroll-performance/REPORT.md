# 金纬、剪贴板与设计系统滚动性能验收

## 需求与改动

- 金纬对应 `CLP-13/14/15`、`MT-16/17`、`TC-PERF-01`。滚轮沿用 `NSEvent` 输入，位移在已有的按需 `CADisplayLink` 每帧提交一次。挂载范围按卡片间距移动，卡片布局尺寸固定，横移、弧轨角度、钟摆和淡出由叶视图更新。按事件计算的角向和竖向冲量合并给视口附近的卡片。置顶、命中、拖放与已有素材的交互继续使用原入口。 [视口与卡片](../../../../../WeavePivot/WeaveKernel/StageHosts/WeaveWeftView.swift) · [滚轮与命中](../../../../../WeavePivot/WeaveKernel/StageHosts/WeaveWeftHost+PointerAndMonitors.swift)
- 剪贴板和织台对应 `CLIP-01`、`DESK-01`、`TC-CLIP-01/02`、`TC-DESK-01`。Portal 继续优先使用检查器。选中素材和有独立窗口的素材保留行锚点，其余密集行无需挂载额外 AppKit 视图。缩略图读取局限在叶子，图片元信息只由检查器请求，ImageIO 解析移出主线程。织岛按当前展示的素材 ID 接收缩略图更新。 [剪贴板列表](../../../../../WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView+ListAndGrid.swift) · [素材窗生命周期](../../../../../WeavePivot/App/AssetWindowController.swift)
- 设计系统对应 `A11Y-01`、`TC-A11Y-02`、`TC-PERF-01`。青玉外壳作为独立背景，滚动视口自己裁剪内容，底部留出 8 pt 保护原外壳纹样。图标继续复用静帧缓存和悬停、点击、预览状态，每次图标绘制只解析一次光学参数。 [图鉴视口](../../../../../WeavePivot/App/DesignSystemSettingsPage.swift) · [图标渲染](../../../../../WeavePivot/DesignSystem/Jade/JadeIconEngine.swift)

使用 SwiftUI、AppKit、Core Animation、CoreGraphics 与 ImageIO 的公开 API。权限和素材存储沿用现有机制。测试使用进程独立的命名粘贴板及合成素材，自动化控制器使用内存存储。

## 原生窗口滚动对照

Mac16,8（Apple M4 Pro、24 GB），macOS 27.2.1（26B131），Xcode 27.2（27B52）。基线是本轮开工时基于 `a808bcd` 的工作树快照，基准源码相同。两侧以 arm64 Debug、`SWIFT_OPTIMIZATION_LEVEL=-O` 执行原生 `xcodebuild build`，每轮通过 LaunchServices 独立启动。组件和图标两组各交替跑三轮前后对照。

金纬通过 `NSPanel.sendEvent` 接收合成滚轮，单轮移位 800 pt。剪贴板用 95 条合成记录，其中 32 条为 1200 × 900 PNG，首滚和返程分别移动 1,750 pt。设计系统基础组件和图标分别各移动 560 pt、1,550 pt。竖向通过 `NSClipView` 移动真实可见窗口的滚动内容。每段 100 次输入，目标间隔 8.33 ms。每轮校验位移及 60 ms 主线程阻塞对照。 [基准入口](../../../../../WeavePivot/App/MotionBenchmarkHarness.swift)

数值为各轮中位数，单位 ms。累计超预算表示一次滚动中主 RunLoop 忙碌时间超过 8.33 ms 的超出部分之和。

| 场景 | P99 优化前 → 后 | 累计超预算 优化前 → 后 |
| --- | ---: | ---: |
| 金纬横滑 | 11.50 → 11.10 | 74.24 → 76.98 |
| 剪贴板首滚 | 12.62 → 10.66 | 49.27 → 32.61 |
| 剪贴板返程 | 8.38 → 8.78 | 16.84 → 11.29 |
| 基础组件首滚 | 22.92 → 26.41 | 272.89 → 294.85 |
| 基础组件返程 | 22.00 → 21.37 | 319.06 → 317.63 |
| 图标首滚 | 23.56 → 18.71 | 209.24 → 162.62 |
| 图标返程 | 16.05 → 13.16 | 102.19 → 75.97 |

剪贴板和图标图鉴的累计超预算下降。金纬长停顿峰值中位数 22.76 → 18.77 ms，累计时间在不同批次的方向不一致。基础组件首滚在交付批次较慢。活跃栈主要落在 AppKit 布局、SwiftUI 属性图和 Core Animation backing store。实测未达到全局百倍或三条路径的 120 Hz 帧预算。 [原始汇总](../../../../../.build/scroll-performance.pc2I8V/delivery-ab-summary.json) · [图鉴活跃采样](../../../../../.build/scroll-performance.pc2I8V/gallery-sample-active.txt)

## 视觉、可访问性与验收边界

青玉材质的 24 组离屏对照包含浅色、深色、悬停、按压和强制实底。最大单通道差 3/255，强制实底逐像素一致。减少动态效果仍由系统和原有动效节奏设置控制。其降级分支保留，真实系统切换、整窗像素核验、VoiceOver、实体触控板以及显示器呈现帧时为未执行（Not Run）。独立织台和金纬编辑、拖放由功能回归覆盖，本轮滚动基准只量化上述窗口场景。 [材质对照](../../../../../.build/scroll-performance.pc2I8V/gallery-pixel-probe.log)

## 自动化与本地包

- `python3 scripts/check-engineering-standards.py --self-test` 和全检通过，42 条规则零违规。`swift build && swift test` 通过，SwiftPM 86/86。 [静态门禁](../../../../../.build/scroll-performance.pc2I8V/check-delivery.log) · [SwiftPM](../../../../../.build/scroll-performance.pc2I8V/swift-delivery-test.log)
- 专项 `xcodebuild test` 7/7。首轮测试夹具编译发现 Observation 宏的嵌套类型可见性和位图构造参数问题，修复后用 `python3 scripts/verify-app.py --incremental --smoke-trials 1 --isolate-media-tests` 复跑。Debug 原生与隔离媒体 XCTest 合计 714/714，Swift 编译告警 0。最终冒烟 75/75，第三个空闲样本 CPU 0.0116%。 [专项结果](../../../../../.build/scroll-performance.pc2I8V/scroll-regressions.xcresult) · [全量结果](../../../../../.build/scroll-performance.pc2I8V/native-final/test-summary.json) · [测试输入 SHA-256](../../../../../.build/scroll-performance.pc2I8V/native-final/source-sha256.json)
- `python3 scripts/wp.py build-local --arch host` 通过。产物为 `0.1.1 (102)` arm64 Release，包含本机设计系统入口，Mach-O 最低系统 26.0、应用签名、Hardened Runtime、Worker 沙箱与签名要求均已核对。Swift 编译告警 0，Xcode 提示跳过已签名 Worker 的 strip。磁盘新包与此前运行进程的映射 inode 不同，试用需从菜单退出后重开。 [本机包](../../../../../.build/WeavePivot.app)

## 回滚

在仓库根目录运行 `git apply -R .build/scroll-performance.pc2I8V/scroll-optimization.patch`，再用 `python3 scripts/wp.py build-local --arch host` 生成对应试用包。回滚补丁基于本轮开工前的工作树，包含本轮新增的测试及文档。 [变更文件](../../../../../.build/scroll-performance.pc2I8V/changed-files.txt)
