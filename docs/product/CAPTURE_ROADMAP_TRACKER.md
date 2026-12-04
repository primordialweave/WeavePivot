# 织枢 WeavePivot — 截图插件竞品对标与全量打磨追踪台账

> **文档状态**：活文档（Living Tracker） · **创建时间**：2026-11-30 · **最后更新**：2026-11-30
> **维护约定**：本轮及后续截图插件（`builtin.capture`）全面打磨以本文档作为唯一功能对标与进度清单。**每完成一项需求，必须同步更新本文档对应行的状态、落地代码路径、测试/实测结果及底部更新日志。**
> **关联基准**：[COMPETITIVE_BENCHMARK.md](COMPETITIVE_BENCHMARK.md) · [CLIPBOARD_ROADMAP_TRACKER.md](CLIPBOARD_ROADMAP_TRACKER.md) · [DECISIONS.md](../decisions/DECISIONS.md) · [JADE_UI_STANDARD.md](../design/JADE_UI_STANDARD.md) · [MOTION_STANDARD.md](../design/MOTION_STANDARD.md) · [SWIFT_BACKEND_STANDARD.md](../engineering/SWIFT_BACKEND_STANDARD.md)

---

## 一、已拍板产品与架构决策（2026-11-30 维护者确认）

1. **交互主路径默认体验**：`⇧⌘6` 按下瞬间 GPU 冻屏，框选松手后默认**停驻选区 + 贴底液态青玉微工具条原地直接标注（PixPin / macshot 一步流）**，支持设置内一键切换为「松手弹出可堆叠拖出 Quick Access 浮卡」或「松手直挂金纬」。
2. **轻录屏边界**：Phase 0–2 聚焦静态截图全闭环打磨至行业标杆；「轻量区域 MP4 / GIF 快录（点击波纹 + 快捷键回显 + 基础首尾裁剪）」作为 Phase 3 独立子里程碑推进，**不做**重型非线性视频剪辑器。
3. **跨屏框选与权限边界**：
   - `WP-09` 跨双屏/混合 DPI 框选升级为**自动跨屏拼接合成**；
   - 滚动长图与元素吸附坚持**零辅助功能权限默认可用**（手动滚动 + 基于画面梯度的视觉边缘磁吸），用户主动授权辅助功能后按需增强（自动滚动 + AX 控件树级精准吸附），绝不静默弹窗索权。
4. **隐私与工程底线**：100% 本地离线零第三方依赖、零私有 API、空闲 0% CPU；所有标注/裁切/装裱/脱敏采用非破坏性图层工程持久化，对外复制/拖出/金纬预览永远输出渲染成图（严防脱敏前原图泄露）。

---

## 二、进度总览

| 阶段 | 总项数 | 已完成 | 进行中 | 待开发 | 当前状态 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Phase 0：底层止血与架构奠基** | 5 | 5 | 0 | 0 | ✅ 已完成 |
| **Phase 1：核心捕获与标注跃迁** | 7 | 7 | 0 | 0 | ✅ 已完成 |
| **Phase 2：差异化惊艳王牌（脱敏 / 宋瓷装裱 / 滚动 / 贴屏 2.0 / 精密仪器）** | 6 | 6 | 0 | 0 | ✅ 已完成 |
| **Phase 3：生态协同放大器 & 轻量动态捕手（MP4 / GIF）** | 4 | 4 | 0 | 0 | ✅ 已完成 |
| **合计** | **22** | **22** | **0** | **0** | **22 / 22（100.0%）** |

---

## 三、2026 主流商业与开源截图产品横向对标矩阵

> 对标范围：CleanShot X v5.0.4、Shottr v1.10、PixPin v3.2、Xnapper v1.18、ScreenFloat 2.3、macshot v4.4（GPL-3.0 仅参照 UX）、Capso（MIT）及 MacScreenShot（MIT）。

| 能力域 | 关键能力 | CleanShot X | Shottr | PixPin | Xnapper | ScreenFloat 2 | macshot | **织枢目标** |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **捕获体验** | <50ms GPU 冻屏（留住悬停菜单/Tooltip） | ✅ | ✅ | ✅ | ⚠️ | ✅ | ✅ | **✅** |
| | 独立窗口透明圆角捕获 + 零权限视觉边缘磁吸 | 窗口 | 窗口+`A` | 窗口+AX | 窗口 | 窗口 | 窗口+视觉 | **✅ 双模** |
| | 10× 放大镜 + 8 柄活体选区 + 比例锁 + 重拍上次 | ✅ | ⚠️ | ✅ | ❌ | ✅ | ✅ | **✅** |
| | 框选后原地液态青玉浮条直接标注（一步流） | ❌ | ❌ | ✅ | ❌ | ❌ | ✅ | **✅ 默认** |
| | 跨双屏/混合 DPI 无缝拼接（解决 `WP-09`） | ✅ | ⚠️ | ✅ | ❌ | ❌ | ✅ | **✅** |
| **滚动长图** | 纵向 + 横向零辅助功能滚动拼接 + 首尾修剪 | ✅ | 仅纵 | ✅ | ❌ | ❌ | ✅ | **✅** |
| **专业标注** | 12+ 矢量工具 + **全生命周期非破坏性重编辑** | ✅ | 局部 | 局部 | 基础 | ✅ | ✅ | **✅** |
| | 裁切 + **折叠裁剪（Fold Cut 挖除中间缝合）** | 仅裁切 | 仅裁切 | 仅裁切 | ❌ | ✅ | 仅裁切 | **✅** |
| **隐私脱敏** | 实色/安全马赛克/模糊/无痕擦除 + **共享正则自动 PII/人脸脱敏** | 无自动 | 仅擦除 | 局部 | 4 类 | 人脸/数据 | ✅ | **✅ 共享剪贴板规则** |
| **装裱美化** | 自动居中均衡 + 宋瓷/宣纸/竹影/九玉/壁纸采色 + 社媒比例 | ✅ | 基础 | ❌ | ✅ | ❌ | ✅ | **✅ 东方宋瓷独家** |
| **精密仪器** | 像素标尺测距 + OKLCH 取色 + WCAG/APCA 对比度 | 仅色盘 | ✅ | 仅取色 | ❌ | 仅取色 | 标尺+取色 | **✅ 全套** |
| **识别智能** | 视觉划选 OCR + 断行清洗 + 二维码 + 离线翻译 + 前景抠图 | OCR+QR | OCR+QR | 全(译Pro) | OCR | OCR+QR | 全 | **✅ 100% 离线** |
| **贴屏与浮卡** | 可堆叠直拖 Quick Access + **青玉贴屏 2.0（Live Text / 折签 / 卷帘）** | 浮卡强 | 弱 | 贴屏强 | ❌ | 贴屏强 | 基础 | **✅ 两者兼备** |
| **生态协同** | **织岛归岛飞线 × 顶边金纬 × 织台 × 织流统一闭环** | ❌ | ❌ | ❌ | ❌ | 仅库 | 仅库 | **✅ 降维独家** |

---

## 四、全量待实现功能与进度追踪清单

状态约定：`[ ]` 待开发 · `[~]` 进行中 · `[x]` 已完成 · `[-]` 经裁决暂缓/取消。

### Phase 0：底层止血与架构奠基（消除硬伤、打牢非破坏性底座）

| ID | 状态 | 任务项 | 现有问题与核心设计 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CAP-P0-01` | `[x]` | **GPU 瞬间冻屏引擎（Freeze-Frame）** | 原实现无冻屏且松手后 `sleep(30ms)`，悬停菜单/Tooltip 全丢。改为按热键并发抓取全部显示器静态底图并以 `CALayer` 呈现冻屏背景，选区确认直接从冻屏底图亚毫秒无损裁剪（无权限降级及 headless 测试保持 `ScreenRegionCapturing` 协议注入） | 冻屏零 `30ms` 延迟，保留悬停态，`Esc`/取消立即释放底图内存零泄漏，单测 `testFrozenSnapshotCapturesDirectlyResolvesSourceAppAndReleasesOnCancel` 通过 | `CaptureBroker.swift`, `CaptureGeometry.swift`, `CaptureOverlayWindows.swift`, `CapturePlugin.swift` |
| `CAP-P0-02` | `[x]` | **跨双屏/混合 DPI 无缝拼接（解决 `WP-09`）** | 原 `resolveRegion` 只取面积最大单屏并丢弃副屏内容。新增 `CaptureCompositionPlan`（每屏切片 + 目标合成像素坐标）与纯 CoreGraphics 跨屏合成器，统一按目标最大缩放倍率（如 `2×`）无缝拼接混合 DPI（`1×/2×`）与负坐标副屏 | 跨双屏拖框完整保留两屏画面、坐标零偏移、像素预算守卫生效，单测 `testCrossDisplayCompositionPlanAndMixedDPIStitching` 全绿 | `CaptureGeometry.swift`, `CaptureBroker.swift`, `CaptureOverlayWindows.swift`, `CapturePlugin.swift` |
| `CAP-P0-03` | `[x]` | **非破坏性图层模型 `CaptureAnnotationDocument` + SQLite v3 工程持久化** | 原标注每画一笔主线程全图重光栅化、对象不可选中重编辑、提交后永不可逆。重构图层模型支持对象选中/拖拽移动/8柄缩放/改色/改字/撤销重做/JSON 编解码；SQLite 幂等迁移 `v2 → v3`（新增 `capture_project_json`、`original_blob_id`、`original_blob_ext`），对外始终输出含标注/打码的渲染 Blob，删除与孤儿对账同步回收原图与渲染双 Blob | 原图永不丢失、历史截图重开可继续挪动标注或还原原图、v1/v2 老库无损升级 v3、孤儿对账与原子删除双 Blob 零残留，单测 `testNonDestructiveAnnotationDocumentHitTestTransformUndoJSONAndMosaicSignature` 与 `testSQLiteV2ToV3MigrationAndNonDestructiveCaptureProjectLifecycle` 全绿 | `CaptureAnnotationEditor.swift`, `SQLiteAssetRepository.swift`, `ThumbnailService.swift`, `CapturePlugin.swift`, `DeskStore.swift` |
| `CAP-P0-04` | `[x]` | **主窗 `CaptureHubView` 真非破坏性精修工作台** | 原左栏 5 枚工具为空壳假按钮、画布仅显示低清缩略图。彻底接入全分辨率底图 + 矢量图层实时交互画布 `CaptureVectorAnnotationCanvas`（马赛克缓存隔离、矢量 120Hz 叠加）：支持选择/移动/8柄缩放/删除标注、绘制矩形/箭头/马赛克/文字、颜色切换、撤销/重做、保存回库与一键还原原图 | 左栏每个工具 100% 真实可用、缩放平滑、改完保存自动刷新缩略图与金纬/织台、31 条工程规范 0 违规 | `CaptureHubView.swift`, `CaptureAnnotationEditor.swift`, `DeskStore.swift`, `ShellViews.swift`, `ApplicationController.swift` |
| `CAP-P0-05` | `[x]` | **输出管线升级（格式/质量/1x/sRGB）与来源 App 归属** | 原仅支持裸 PNG 且 `sourceBundleID` 写死为织枢自身。接入 `CaptureOutputOptions` 支持 PNG/JPEG/HEIC、1x De-Retinize、去元数据、sRGB 嵌入与光标显隐（接入设置 → 截图）；捕获时通过 `CGWindowListCopyWindowInfo` 识别选区中心顶层真实来源应用 `sourceBundleID` 并展示于检视栏（雾隐态脱敏） | 单测 `testCaptureOutputOptionsEncodesFormatsDownscales1xAndEmbedsSRGB` 与来源归属测试全绿，离屏核验 `settings-capture-zh.png` 通过 | `CaptureBroker.swift`, `CaptureGeometry.swift`, `CapturePlugin.swift`, `CaptureHubView.swift`, `ApplicationController.swift` |

### Phase 1：核心捕获与标注跃迁（全面追平并超越 CleanShot X / Shottr / PixPin）

| ID | 状态 | 任务项 | 核心能力说明 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CAP-P1-01` | `[x]` | **智能窗口独立吸附 + 视觉边缘磁吸** | 悬停高亮窗口并通过 `SCContentFilter(desktopIndependentWindow:)` 提取带透明圆角与干净阴影的独立窗口（含半遮挡）；拖框开启基于画面梯度的零权限视觉边缘磁吸（`⌥` 临时释放）；授权辅助功能后按需升级为 AX 控件树吸附 | 单击窗口干净无背景杂物；零辅助功能权限下边缘磁吸可用且 120Hz 无卡顿；单测 `testVisualEdgeSnapEngineWindowSnappingAspectLockAndFilenameFormatter` 与 `testMultiModeCaptureWindowCaptureRepeatLastFullscreenAndQuickAccessStackCap` 通过 | `CaptureSmartSnapEngine.swift`, `CaptureBroker.swift`, `CaptureOverlayWindows.swift`, `CapturePlugin.swift` |
| `CAP-P1-02` | `[x]` | **10× 像素放大镜 + 十字辅助线 + 8 柄活体选区 + 多模式捕获** | 冻屏选区配备 10× 放大镜像素网格与坐标（`C` 键一键取色）；松手后停驻活体 8 柄选区（可拖边角、拖内部或按 `Space` 平移、`R` 切 1:1/4:3/16:9/3:4）；补齐全屏、重复上次区域、延时自拍（3/5/10s）与纯净隐藏桌面图标（不修改 Finder 偏好） | 所有 8 柄与比例锁零偏差；延时倒计时采用可取消 `Task.sleep` 可 `Esc` 中断；单测全绿 | `CaptureOverlayWindows.swift`, `CaptureSmartSnapEngine.swift`, `CaptureInlineAnnotationBar.swift`, `CaptureBroker.swift`, `CapturePlugin.swift` |
| `CAP-P1-03` | `[x]` | **框选原地液态青玉标注条（默认一步流）** | 选区松手后紧贴底边浮现液态青玉工具条，原地直接画箭头/框/椭圆/画笔/荧光笔/序号/马赛克/模糊/聚光灯/放大镜/文字/折叠裁剪，`⏎` 或 `⌘C` 直接成图复制；设置内可切「原地标注 / 浮卡预览 / 直挂金纬」 | 选区 → 标注 → 复制 3 步直达零切窗；符合 ADR-015/JUI 31 条全检 0 违规 | `CaptureInlineAnnotationBar.swift`, `CaptureOverlayWindows.swift`, `CapturePlugin.swift` |
| `CAP-P1-04` | `[x]` | **12+ 专业可重编辑矢量标注工具** | 扩充曲线/经典/实心/双向箭头、矩形/椭圆（描边/填充/圆角/手绘）、直线、平滑画笔、荧光笔、自动递增序号标（`①②③` + 指示尾）、聚光灯、放大镜特写、高斯模糊、马赛克、原地富文本；支持曲线控制柄、对齐吸附参考线、`⌥` 拖克隆 | 全部 12 种工具进入非破坏性图层可二次编辑、JSON v2 往返与渲染单测 `testPro12ToolsVectorDocumentHitTestCurvedArrowCloneStepCounterAndRender` 全绿 | `CaptureAnnotationEditor.swift`, `CaptureHubView.swift`, `GalleryAssetScenesView.swift` |
| `CAP-P1-05` | `[x]` | **裁切 + 旋转翻转 + 折叠裁剪（Fold Cut）** | 支持非破坏性自由/比例裁切、90° 顺时针旋转、水平/垂直翻转，以及**折叠裁剪（挖除中间水平或垂直条带并以青玉波纹/宣纸撕边/细虚线无缝拼合）** | 非破坏性可完整撤销与还原原图；单测 `testNonDestructiveCanvasTransformCropRotateFlipAndFoldCut` 全绿 | `CaptureAnnotationEditor.swift`, `CaptureHubView.swift`, `CaptureInlineAnnotationBar.swift` |
| `CAP-P1-06` | `[x]` | **可堆叠液态青玉 Quick Access 浮卡 + 零落盘直拖** | 重构旧 `540×324` 笨重弹窗为右下角可堆叠液态青玉轻卡（上限 5 张），内置原生 `NSFilePromiseProvider` 直接拖拽缩略图到微信/Slack/Figma/Finder、悬停快捷动作、可配置自动收起（悬停暂停）与一键全部关闭 | 连续 6 张自动封顶 5 张、线程安全文件承诺回调、单测全绿 | `CaptureQuickAccessPanel.swift`, `CapturePlugin.swift` |
| `CAP-P1-07` | `[x]` | **完整截图偏好设置 & 全局快捷键矩阵** | 升级 `设置 → 截图`（截后默认模式、视觉磁吸、10× 放大镜、纯净桌面、延时秒数、输出格式/质量、1× 降采、sRGB、光标、浮卡自动收起、快门音效、导出命名模板）；新增 3 组防冲突热键（重复上次 `⌥⇧⌘6` / 全屏 `⌃⇧⌘6` / 延时 `⌥⇧⌘7`）及菜单栏入口 | 全部 4 组热键归属 `builtin.capture`，停用插件即刻释放，符合 ADR-022 与 `--smoke` 校验 | `CapturePlugin.swift`, `GlobalShortcutModels.swift`, `IslandStageHost.swift`, `ApplicationController.swift`, `ShellMenuController.swift`, `Localizable.xcstrings` |

### Phase 2：差异化惊艳王牌（构建「全面且独一无二」的护城河）

| ID | 状态 | 任务项 | 核心能力说明 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CAP-P2-01` | `[x]` | **青玉雾隐 · 离线自动脱敏（Jade Smart Redact）** | 打通剪贴板 `SensitiveContentFilter`（PEM/API Key/JWT/自定义敏感正则）+ Vision 字符级 OCR 边界框 + 邮箱/电话/IPv4/Luhn 银行卡 + `VNDetectFaceRectanglesRequest`（人脸）；提供 4 种遮蔽工艺：**墨玉实色遮条 / 安全随机马赛克 / 高斯模糊 / 玉痕无痕擦除** | 100% 离线零联网、支持检视栏逐条勾选放行、导出像素不可逆；单测 `testSmartRedactEngineDetectsSecretsPIIAndAppliesIrreversibleCrafts` 全绿 | `CaptureSmartRedactEngine.swift`, `CaptureAnnotationEditor.swift`, `CaptureHubView.swift`, `CapturePlugin.swift`, `ApplicationController.swift` |
| `CAP-P2-02` | `[x]` | **宋瓷宣纸装裱阁（Jade Gallery Frame Studio）** | Auto-Balance 智能边缘均衡居中 + 8 款东方/自适应底色（宋瓷青釉/宣纸水墨/竹影/玄墨金边/帝王绿翡翠/朱砂绢/晴水蓝玉/壁纸采色）+ 圆角/多层投影/6 种社媒比例（Auto·16:9·4:3·1:1·小红书 3:4·16:10）/窗口外框（无/极简 macOS/青玉边框）/可选朱砂印落款（`织`）；全非破坏性一键换装与撤销 | 全非破坏性随时换装无损重导出、JSON 往返持久化；单测 `testSongPorcelainGalleryFrameStudioAutoBalancePresetsAndUndo` 全绿 | `CaptureGalleryFrameEngine.swift`, `CaptureAnnotationEditor.swift`, `CaptureHubView.swift` |
| `CAP-P2-03` | `[x]` | **纵横滚动长图引擎（Scrolling Capture）** | `SCStream` 选区抓帧 + `VNTranslationalImageRegistrationRequest` 硬件亚像素配准 + strip-SAD 校验 + 吸顶栏去重 + 首尾修剪 + 内存软上限，零辅助功能权限支持纵向/横向手动滚动实时拼接与液态青玉侧边微缩实时预览 HUD；仅在 `AXIsProcessTrusted()` 时可选开启自动滚动；新增 `⌃⌥⌘6` 全局热键与菜单入口 | 纵向/横向拼接无缝、吸顶栏去重、超预算软停与首尾修剪生效；单测 `testScrollingStitcherVerticalHorizontalStickyHeaderAndMemoryCap` 全绿 | `CaptureScrollingEngine.swift`, `CapturePlugin.swift`, `CaptureHubView.swift`, `GlobalShortcutModels.swift`, `ShellMenuController.swift` |
| `CAP-P2-04` | `[x]` | **青玉贴屏 2.0（Live Reference Pin）** | 在 `JadePinnedWindow` 上集成 `VisionKit` `ImageAnalysisOverlayView` Live Text（贴图直接划选文字/点链接/扫二维码）；升级滚轮缩放（`0.35×–3.0×`）、`⌥+滚轮` 调透明度、屏幕左右边缘自动折成 `8–10pt` 青玉微签、`Space` 原地唤起标注、`⌥+点击` HEX/OKLCH 吸管取色、`⌘+拖拽` `NSFilePromiseProvider` 直拖与一键恢复最近关闭贴屏栈 | 保留穿透锁定逃逸控制条，贴边折签与恢复栈可靠；单测 `testJadePinning2ZoomEdgeFoldAndReopenLastClosed` 全绿 | `JadePinWindow.swift`, `CapturePlugin.swift`, `CaptureHubView.swift`, `ShellViews.swift`, `ApplicationController.swift` |
| `CAP-P2-05` | `[x]` | **精准识别闭环（视觉 OCR + 清洗 + 二维码 + 离线翻译 + 前景抠图）** | 画布内块级 OCR + 默认接入共享 `OCRTextCleaner` 去除多余断行 + 多列 TSV 表格结构提取 + `VNDetectBarcodesRequest` 二维码/Wi-Fi/URL 分类直达动作 + Apple 原生离线 `.translationPresentation` 译文弹窗 + `VNGenerateForegroundInstanceMaskRequest` 一键前景去背景透明 PNG 抠图入织台与剪贴板 | 100% 端侧离线零网络；单测 `testVisionIntelligenceTableTSVExtractionAndBarcodeClassification` 全绿 | `CaptureVisionIntelligence.swift`, `CapturePlugin.swift`, `CaptureHubView.swift` |
| `CAP-P2-06` | `[x]` | **开发者与设计师精密仪器（标尺 / OKLCH / 对比度）** | 扩展共享 `AssetContextDetector` 支持 `ColorFormatOption.oklch` 与 `WeaveOKLCH`；主窗精修台新增吸管（`⇧` 9×9 最深字像素）与 WCAG 2.2 / APCA W3 (`Lc`) 实时对比度仪，以及四向自动探测 UI 边缘的像素标尺（可一键烙印为尺寸标注） | 像素测距、OKLCH 换算与 WCAG/APCA 对比度精度 100% 验证；单测 `testPrecisionInstrumentsOKLCHWCAGAPCAAndFourWayPixelRuler` 全绿 | `CapturePrecisionInstruments.swift`, `AssetContextDetector.swift`, `CaptureAnnotationEditor.swift`, `CaptureHubView.swift` |

### Phase 3：跨模块生态放大器 & 轻量动态捕手

| ID | 状态 | 任务项 | 核心能力说明 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CAP-P3-01` | `[x]` | **多图画布合成 & 像素卷帘对比（Diff Curtain）** | `CaptureAnnotationDocument` 新增非破坏性 `compositeImages` 多图合成层（支持从剪贴板粘贴或本地选图插入、命中/拖拽/8柄缩放/撤销重做/JSON 往返）；青玉贴屏升级 `.diffComparison` 双图左右滑动青玉卷帘对比 + 半透明叠图对比，支持原生 `ImageIO` 一键导出双帧/青玉卷帘对比 GIF 入织台 | 合成图层全非破坏性可移可删，Diff Curtain 渲染与双模式 GIF 导出经 `testMultiImageNonDestructiveCompositionDiffCurtainAndAnimatedGIFExport` 验证全绿 | `CaptureDiffCurtainEngine.swift`, `CaptureAnnotationEditor.swift`, `JadePinWindow.swift`, `CapturePlugin.swift`, `CaptureHubView.swift` |
| `CAP-P3-02` | `[x]` | **截图历史全库智搜 & 金纬/织岛深度联动** | 截图存库及保存编辑后后台低优先级静默建立离线 OCR + 二维码 + 来源应用 `SQLite FTS5` 索引（对脱敏后渲染图重建索引，绝不泄露脱敏前敏感字）；主窗 `CaptureHubView` 与 `⇧⌘V` 金纬支持按图内字/二维码/来源 App/标签/拼音检索并严守雾隐零泄露红线；从金纬打开历史截图直接跳转精修台还原活体矢量图层 | `CaptureHistorySearchFilter` + FTS5 检索及雾隐零侧信道泄露经 `testCaptureHistorySmartSearchOCRQRSourceAppPinyinAndMistZeroLeak` 全绿 | `CaptureVisionIntelligence.swift`, `CapturePlugin.swift`, `CaptureHubView.swift`, `ApplicationController.swift`, `ShellViews.swift` |
| `CAP-P3-03` | `[x]` | **截图 × 织流（Weave Flow）专属算子** | 新增零跨插件耦合内核服务 `CaptureFlowImageService`（多图横/纵拼接 + 原生 `CGPDFContext` 多页 PDF 导出）与 `CaptureFlowOperatorProviding` 协议桥；在 `WorkflowModels`/`WorkflowOrchestrator`/`FlowHubView` 开放「智能脱敏」「套用宋瓷装裱」「多图横/纵拼接」「导出多页 PDF」4 大算子，同时 `CapturePlugin` 声明 `FlowStepContributing` | 4 大算子全链路串联执行及多页 PDF 校验经 `testCaptureFlowOperatorsSmartRedactGalleryFrameStitchAndMultiPagePDF` 全绿，零跨插件耦合 | `CaptureFlowImageService.swift`, `WorkflowModels.swift`, `WorkflowOrchestrator.swift`, `FlowHubView.swift`, `CapturePlugin.swift`, `ApplicationController.swift` |
| `CAP-P3-04` | `[x]` | **轻量区域快录（MP4 / GIF，纯原生）** | 新增纯原生 `ScreenCaptureKit` + `AVAssetWriter` MP4 / `ImageIO` GIF 快录引擎：区域/窗口录制、可选系统音频开关、鼠标青玉点击波纹、快捷键气泡回显（零静默索权，全局按键仅在 `AXIsProcessTrusted()` 时启用且屏蔽纯明文打字）、`Task.sleep` 驱动液态青玉录制浮窗 HUD（空闲 0% CPU）、原生 MP4/GIF 首尾裁剪与第 6 组防冲突热键 `⌃⇧⌘7` | 零常驻轮询开销、点击波纹/快捷键隐私守卫/GIF 首尾裁剪与 6 组热键防冲突经 `testQuickRecorderOverlaysClickRipplesKeystrokesAndGIFHeadTailTrimmer` 全绿 | `CaptureQuickRecorderEngine.swift`, `CapturePlugin.swift`, `CaptureHubView.swift`, `GlobalShortcutModels.swift`, `ShellMenuController.swift`, `ApplicationController.swift` |

---

## 五、变更更新日志（每完成一项追加一条）

| 日期 | 完成项 ID | 变更摘要 | 验证结果 | Commit |
| :--- | :--- | :--- | :--- | :--- |
| 2026-11-30 | — | 完成 2026 商业/开源竞品深度调研与维护者 4 项决策定稿，正式落盘 22 项截图打磨追踪台账 | 文档落盘 | — |
| 2026-11-30 | `CAP-P0-01` ~ `CAP-P0-05` | 完成 Phase 0 全部 5 项底层止血与架构奠基：并发 GPU 冻屏引擎、跨双屏混合 DPI 无缝拼接（`WP-09`）、非破坏性矢量图层与 SQLite `v2 → v3` 原图+工程 JSON 双 Blob 持久化、`CaptureHubView` 真非破坏性精修工作台、`CaptureOutputOptions`（PNG/JPEG/HEIC/1×/sRGB/光标）与来源 App 归属 | 31 条规范门禁 0 违规；Xcode `266/266` 单测通过（0 Swift 警告）；Debug `--smoke` `63/63` 通过（空转 CPU `0.0145%`）；Universal Release（`x86_64 arm64`）与 `codesign` 通过 | 待入库 |
| 2026-11-30 | `CAP-P1-01` ~ `CAP-P1-07` | 完成 Phase 1 全部 7 项核心捕获与标注跃迁：独立窗口透明圆角捕获 + 零权限亮度梯度视觉磁吸 + 按需 AX 控件吸附；10× 像素放大镜 + `C` 取色 + 8 柄活体选区 + `R` 比例锁 + `Space` 平移 + 全屏/重复上次/延时自拍/纯净桌面；默认一步流原地液态青玉标注条；12 种可二次编辑矢量/像素标注工具（含 4 样式曲线箭头、递增序号、高斯模糊、聚光灯、放大镜、`⌥` 克隆、对齐吸附）；非破坏性裁切/旋转/翻转/折叠裁剪（Fold Cut）；右下角可堆叠 Quick Access 浮卡（`NSFilePromiseProvider` 零落盘直拖）；完整设置面板与 4 组防冲突热键矩阵 | 31 条规范门禁 0 违规（151 Swift 文件 + 1,260 双语词条）；Debug `271/271` 单测通过（0 Swift 警告）；`--smoke` `62/62` 通过；`scripts/build-local-app.sh` Universal Release 稳定证书签名 & LaunchServices 唯一注册通过 | 待入库 |
| 2026-11-30 | `CAP-P2-01` ~ `CAP-P2-06` | 完成 Phase 2 全部 6 项差异化惊艳王牌：青玉雾隐离线自动脱敏（复用 `SensitiveContentFilter` + Vision 字符框 + 邮箱/电话/IPv4/Luhn 卡号 + 人脸检测 + 4 工艺不可逆遮蔽）；宋瓷宣纸装裱阁（Auto-Balance + 8 款东方/壁纸自适应底色 + 6 种社媒比例 + 3 种窗口外框 + 朱砂印落款，全非破坏性）；纵横滚动长图引擎（零辅助功能手动纵横滚动配准 + 吸顶栏去重 + 首尾修剪 + 内存软上限 + 液态青玉实时预览 HUD + `⌃⌥⌘6`）；青玉贴屏 2.0（`VisionKit` Live Text + 滚轮缩放 + `⌥` 滚轮透明度 + 贴边青玉微签 + `⌥` 吸管 + `Space` 精修 + `⌘` 拖出 + 恢复最近关闭）；精准视觉识别闭环（`OCRTextCleaner` 断行清洗 + TSV 表格提取 + 二维码/Wi-Fi/URL 识别 + Apple 原生离线 `.translationPresentation` + `VNGenerateForegroundInstanceMaskRequest` 一键前景抠图）；开发者与设计师精密仪器（OKLCH + WCAG 2.2 / APCA W3 对比度 + `⇧` 最深字像素吸管 + 四向边缘像素标尺与一键烙印） | 31 条规范门禁 0 违规（156 Swift 文件 + `1,321` 双语词条）；Debug `277/277` 单测通过（0 Swift 警告，含 6 项 Phase 2 专项单测）；`--smoke` `62/62` 通过（空转 CPU `0.031%`）；`scripts/build-local-app.sh` Universal Release 稳定证书签名 & LaunchServices 唯一注册通过 | 待入库 |
| 2026-11-30 | `CAP-P3-01` ~ `CAP-P3-04` | 完成 Phase 3 全部 4 项生态协同与轻量动态捕手（总账 **`22 / 22 · 100%`** 全量达标）：多图非破坏性画布合成（粘贴/选图叠层、8柄缩放、撤销/JSON）+ 青玉贴屏像素卷帘/叠图对比与双帧/卷帘对比 GIF 导出；截图后台静默 OCR/QR/来源应用 FTS5 索引（脱敏后重建防泄露）、雾隐零泄露全库智搜与金纬一键回弹活体图层精修；零跨插件耦合的截图 × 织流 4 大专属算子（智能脱敏 / 宋瓷装裱 / 多图横纵拼接 / 多页 PDF）；纯原生 `ScreenCaptureKit` + `AVAssetWriter` / `ImageIO` 轻量区域 MP4/GIF 快录（点击波纹、隐私守卫快捷键气泡、浮窗 HUD、MP4/GIF 首尾裁剪与 `⌃⇧⌘7` 热键） | 31 条规范门禁 0 违规（159 Swift 文件 + `1,350` 双语词条）；Debug `281/281` 单测通过（0 Swift 警告，含 4 项 Phase 3 全链路专项单测）；`--smoke` `62/62` 通过（空转 CPU `0.019%`）；`scripts/build-local-app.sh` Universal Release 稳定证书签名 & LaunchServices 唯一注册通过 | 待入库 |
