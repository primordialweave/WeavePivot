# 织枢 WeavePivot — 剪贴板竞品对标与全量功能打磨追踪台账

> **文档状态**：活文档（Living Tracker） · **创建时间**：2026-11-27 · **最后更新**：2026-12-05
> **维护约定**：本轮及后续剪贴板打磨以本文档作为唯一功能对标与进度清单。**每完成一项需求，必须同步更新本文档对应行的状态、落地代码路径、测试/实测结果及底部更新日志。**
> **关联设计**：悬带交互集成方案见 [WEAVE_WEFT_INTERACTION_SPEC.md](../design/WEAVE_WEFT_INTERACTION_SPEC.md)；竞品综述见 [COMPETITIVE_BENCHMARK.md](COMPETITIVE_BENCHMARK.md)；决策基准见 [DECISIONS.md](../decisions/DECISIONS.md)。

---

## 一、进度总览

| 阶段 | 总项数 | 已完成 | 进行中 | 待开发 | 当前状态 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Phase 0：现有底层硬伤止血（必须先修）** | 4 | 4 | 0 | 0 | ✅ 已完成 |
| **Phase 1：P0 核心体验闭环** | 7 | 7 | 0 | 0 | ✅ 已完成 |
| **Phase 2：织岛「金纬」悬带深度集成（借鉴 Tendedero）** | 6 | 6 | 0 | 0 | ✅ 已完成 |
| **Phase 3：P1 效率进阶与差异化超越** | 7 | 7 | 0 | 0 | ✅ 已完成 |
| **Phase 4：P0 缺陷与性能收口（`CLP-P0-01` ~ `CLP-P0-04`）** | 4 | 4 | 0 | 0 | ✅ 已完成 |
| **Phase 5：P1 差异化进阶与收尾（`CLP-P1-01` ~ `CLP-P1-08`）** | 8 | 8 | 0 | 0 | ✅ 已完成 |
| **Phase 6：P2 端侧智能与系统生态（`CLP-P2-01` ~ `CLP-P2-03`）** | 3 | 3 | 0 | 0 | ✅ 已完成 |
| **合计** | **39** | **39** | **0** | **0** | **39 / 39（100.0%）** |

---

## 二、主流 macOS 剪贴板工具横向对标矩阵（2026 基线）

> 对标范围：macOS 26 Tahoe 原生 Spotlight 剪贴板（`⌘Space → ⌘4`）、Maccy（v2.4–2.8 开源极简）、Raycast Clipboard History、CleanClip（v2.3+）、Paste / PastePal、Tendedero（v2.1 顶边悬带）与 **织枢 WeavePivot 当前代码实现**。

| 维度 / 能力 | macOS 26 原生 | Maccy | Raycast | CleanClip | Paste / PastePal | Tendedero | **织枢当前** | **织枢目标（完成后）** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **轻量顶边/极速呼出浮层** | Spotlight | ✅ 轻弹窗 | ✅ 启动器 | ✅ 光标菜单 | ✅ 抽屉 | ✅ 顶边悬绳 | ✅ **双模态：顶边「金纬」悬带（`⇧⌘V`）+ 光标跟随「轻浮窗」（`⌥⇧V`，AX 插入点零弹窗定位 + 鼠标降级）** | ✅ 顶边悬带 + 光标轻浮窗双模态 |
| **回车直贴到前台应用** | ✅ | ✅ (辅助功能) | ✅ (辅助功能) | ✅ (辅助功能) | ✅ (辅助功能) | ❌ 仅复制 | ✅ **可选直贴（零权限默认降级）** | ✅ 可选直贴（零权限默认安全降级） |
| **富文本保真 + 纯文本切换** | ❌ 强制纯文本 | ✅ `⌥⇧⏎` | ✅ Paste as | ✅ 格式预设 | ✅ `⇧⏎` | ✅ 保留样式 | ✅ **双轨保真 + `⇧⏎` 纯文本 + 按目标 App 自动纯文本粘贴** | ✅ 双轨存储 + `⏎` 保真 / `⇧⏎` 纯文本 + 按目标应用策略 |
| **图片内文字本地 OCR 检索** | ❌ | ✅ | ✅ (+二维码) | ✅ | ✅ | ✅ Vision | ✅ **端侧 Vision 单次直出 OCR + 二维码/条码解码与一键复制/打开** | ✅ 端侧 Vision 自动索引 + 一键提字/扫码 |
| **来源 App 图标与按应用筛选** | 基础 | ✅ | ✅ | ✅ 前台自动筛 | ✅ | ❌ | ✅ **真实图标 + 侧栏按来源筛选 + 一键「仅看当前应用」前台自动跟随（SQL 下推）** | ✅ 真实记录 + 图标展示 + 前台应用跟随 |
| **顺序粘贴队列 (Paste Stack)** | ❌ | ❌ | ✅ | ✅ | ✅ | ❌ | ✅ **粘贴栈 2.0（FIFO/LIFO + `⌃⇧V` + 拆分压栈 + 粘贴后自动 `Tab`/`⏎` + 排序条 + 金纬序号珠 + 织岛右翼）** | ✅ 粘贴栈 2.0 + 拆分压栈 + Paste & Press |
| **多选批量合并复制/粘贴** | ❌ | ❌ | ❌ | ⚠️ | ✅ | ✅ 多选拖/拷 | ✅ **主窗/金纬多选合并 + Finder 多文件原子文件组（上限 256）** | ✅ 主窗与金纬均支持多选合并与多文件原子回写 |
| **粘贴前就地编辑 / 常用片段** | ❌ | ❌ | ✅ | ⚠️ | ✅ | ✅ 长按编辑 | ✅ **20 步编辑撤销 + 删除撤销 + 动态模板片段变量（`{{date}}`/`{{clipboard}}`/`{{input:...}}`）+ 别名优先检索** | ✅ 多步编辑撤销 + 删除撤销 + 动态模板变量片段 |
| **内置文本快捷变换** | ❌ | ❌ | ⚠️ 格式 | ⚠️ 预设 | ✅ 50+ | ❌ | ✅ **13 种离线变换（含离线追踪 URL 净化）+ 5 色值格式** | ✅ 清洗/URL 净化/大小写/编码/JSON/Markdown/色值 |
| **智能分组 / 自定义标签 / 别名 / 收藏板** | ❌ 无置顶 | 仅置顶 | 置顶+片段 | 智能列表 | 收藏板 | 绳结左置顶 | ✅ **SQLite v5 自定义收藏板（Pinboards）+ 位掩码智能组 + `json_each` + FTS5 拼音双变体全下推 + 收藏板免清理保护** | ✅ 收藏板 + SQL 全下推智能组/标签/拼音检索 + 灵活留存 |
| **列表直接拖出 & QuickLook** | ⚠️ | ❌ | ⚠️ | ✅ | ✅ | ✅ 全手势 | ✅ **主窗/金纬拖出 + `Space` QuickLook + 悬停放大** | ✅ `onDrag` 跨应用拖出 + `Space` 预览 + 悬停放大 |
| **摘下置顶悬浮对照（贴屏）** | ❌ | ❌ | ❌ | ❌ | ❌ | ✅ Hold | ✅ **青玉贴屏（图片透传/透明度 + 文本划词多窗）** | ✅ 青玉贴屏（图片可透传、文本可划词） |
| **时间轴分段 & 模糊/高亮/自然语言检索** | 基础 | ✅ 模糊/正则 | ✅ | ✅ 正则 | ✅ | 行内过滤 | ✅ **5 段轻时间轴 + 青玉高亮 + 拼音/正则 + 端侧自然语言语义检索（`FoundationModels` + 本地 `NaturalLanguage` 双层离线）** | ✅ 时间分组 + 关键词高亮 + 拼音/正则/端侧自然语言检索 |
| **隐私防护（排除/正则/脱敏/备份）** | 仅定时清空 | ✅ 密码器 | ✅ 加密+排除 | ✅ 正则拦截 | ✅ 应用排除 | ✅ 隐私过滤 | ✅ **雾隐 + 内存 + 图形化排除 + 敏感正则沙盒 + 自动焚毁 + `.weaveclip` AES-256-GCM 离线加密备份导入导出** | ✅ 雾隐 + 内存零落盘 + 密码器预置 + 加密备份迁移 |
| **跨模块协同（截图/暂存/批处理/快捷指令）** | ❌ | ❌ | 扩展 | ❌ | ❌ | 仅截图+剪贴 | ✅ **织岛金纬 × 织台 × 织流 + 规则引擎自动化 + 端侧智能标签/归板推荐 + macOS 快捷指令 `App Intents`（雾隐/敏感词硬防护）** | ✅ 织岛 × 织台 × 织流 × 端侧智能 × 系统快捷指令闭环 |

---

## 三、全量待实现功能与进度追踪清单

状态约定：`[ ]` 待开发 · `[~]` 进行中 · `[x]` 已完成 · `[-]` 经裁决暂缓/取消。

### Phase 0：现有底层硬伤止血（对应当前代码真实缺陷）

| ID | 状态 | 任务项 | 现有问题与根因定位 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CLP-01` | `[x]` | **修复来源 App（`sourceBundleID`）采集丢失** | [PasteboardBroker.swift](../../WeavePivot/WeaveServices/PasteboardBroker.swift) 此前硬编码传 `nil` | 已注入可测 `frontmostBundleIDProvider`，常规采集与 Continuity 异步补采均写入真实 `sourceBundleID`；检视栏解析友好应用名；单测 `testSourceBundleIDCapturedAndDefaultPasswordManagersExcluded` 通过 | `PasteboardBroker.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift`, `DeskHubView.swift` |
| `CLP-02` | `[x]` | **重构富文本（RTF / HTML）双轨存储与保真写回** | 此前 RTF/HTML 只存 Blob 丢纯文本，无法搜索且写回吐源码 | `WeaveAsset` 新增伴生 `plainText`（复用 SQLite `inline_text` 零 schema 破坏）；RTF 本地 `NSAttributedString` 提取、HTML 纯 Swift 零联网清洗；FTS5/CJK 可搜；回填同时写入 `.rtf`/`.html` + `.string`（链接双写 `.URL` + `.string`）；支持 `⇧⏎` / `⇧⌘1..9` / 检视栏与右键「复制纯文本」；单测通过 | `AssetAndFlowModels.swift`, `PasteboardBroker.swift`, `SQLiteAssetRepository.swift`, `ClipboardStore.swift`, `DeskStore.swift`, `ClipboardHubView.swift` |
| `CLP-03` | `[x]` | **修复非 PNG 图片写回 UTI 与多格式兼容** | 此前写回一律声明 `.png` | 按真实扩展名写回 `.png` / `.tiff` / `public.heic` / `public.jpeg` / `org.webmproject.webp` / `com.compuserve.gif`，并为 HEIC/WebP/JPEG 自动附加 PNG 兼容副表示；单测 `testImageWriteBackPreservesNativeTIFFAndHEICUTIs` 通过 | `PasteboardBroker.swift`, `StorageAndClipboardTests.swift` |
| `CLP-04` | `[x]` | **预置密码管理器默认排除名单 + 补全中英本地化** | 此前默认排除列表为空，相对时间与暂停态硬编码英文 | `UserSettings.defaultExcludedClipboardBundleIDs` 默认预置 Apple 密码、钥匙串访问、1Password 7/8、Bitwarden、KeePassXC、Dashlane、LastPass、Enpass（9 项）；补齐 7 条中英双语键并接入全部 Hub 与织岛翼部刷新；单测通过 | `AssetAndFlowModels.swift`, `ClipboardStore.swift`, `ApplicationController.swift`, `Localizable.xcstrings`, `ClipboardHubView.swift`, `DeskHubView.swift`, `CaptureHubView.swift` |

### Phase 1：P0 核心体验闭环（成为日常主力剪贴板）

| ID | 状态 | 任务项 | 核心能力说明 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CLP-05` | `[x]` | **来源 App 图标展示与按来源筛选** | `SourceAppMetadataResolver` 缓存应用图标与友好名；`AssetQuery.sourceBundleID` 与 SQLite `distinctSourceBundleIDs` 驱动侧栏来源应用快筛与行/检视栏真实应用图标 | 缓存零阻塞、未安装应用优雅回退；单测 `testSourceAppFilteringDistinctCountsAndResolverCache` 通过 | `ClipboardAssistServices.swift`, `SQLiteAssetRepository.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift` |
| `CLP-06` | `[x]` | **剪贴板图片本地离线 OCR 提字与「搜图内字」** | 复用 `AppleVisionOCRService`，活态应用后台限流串行队列离线识字并持久化至 `assets.inline_text` + `assets_fts`；检视栏与右键支持一键提取/复制已识别文字 | 纯本地 Vision 零联网、搜图内中文/英文直接命中；单测 `testClipboardImageOfflineOCRIndexingAndSearch` 通过 | `ClipboardStore.swift`, `SQLiteAssetRepository.swift`, `ClipboardHubView.swift`, `ClipboardPlugin.swift` |
| `CLP-07` | `[x]` | **富元信息检视与颜色多格式工具** | 检视区呈现文本字数/行数统计、图片头信息像素尺寸 `W × H · FORMAT`（零整图解码）；颜色解析扩充 `#RGB/#RRGGBB/#RRGGBBAA/rgb()/rgba()` 并提供 `HEX/RGB/HSL/SwiftUI/CSS` 一键复制胶囊 | 信息克制紧凑；单测 `testRichColorFormatsTextStatsImageMetadataAndTextTransforms` 通过 | `AssetContextDetector.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift` |
| `CLP-08` | `[x]` | **文本就地编辑 & 手动新建常用片段（Snippet）** | 工具栏 `+` 新建置顶片段；文本条目支持就地编辑、另存新条与单步撤销（同步更新 FTS5 与内容指纹、安全处理指纹碰撞与旧富文本 Blob 回收） | 索引同步、支持撤销；单测 `testSnippetCreationInPlaceEditUndoAndTransforms` 通过 | `SQLiteAssetRepository.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift` |
| `CLP-09` | `[x]` | **内置轻量文本变换工具栏** | `TextTransformKind` 内置 12 种纯 Foundation 离线变换（去空白/合并换行/大小写/驼峰/URL 编解码/Base64 编解码/JSON 美化压缩/清除 Markdown） | 检视区与右键一键调用并复制；单测通过 | `AssetContextDetector.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift` |
| `CLP-10` | `[x]` | **剪贴板条目直接 `onDrag` 拖出 & `Space` QuickLook 预览** | `ClipboardDragProviderFactory` 插件隔离实现列表卡片直接 `onDrag` 跨应用拖出；`ClipboardQuickLookController` 支持列表按 `Space` 或点预览唤起原生 `QLPreviewPanel`（清理临时文件绝不伤及外部原件） | 原文件零破坏；单测 `testDragProviderAndQuickLookStagingAreNonDestructive` 通过 | `ClipboardAssistServices.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift` |
| `CLP-11` | `[x]` | **可选「辅助功能直贴到前台应用」能力** | `DirectPasteService` 默认关闭（零权限可用）；设置 → 剪贴板提供显式开关、实时辅助功能状态胶囊与一键授权入口；未授权自动安全回退为仅复制 | 零卡死、零强索权限；单测 `testDirectPasteServiceRespectsOptInAndGracefullyFallsBackWithoutPermission` 通过 | `ClipboardAssistServices.swift`, `AssetAndFlowModels.swift`, `ClipboardStore.swift`, `ShellViews.swift`, `ApplicationController.swift` |

### Phase 2：织岛「金纬」悬带深度集成（详见 [WEAVE_WEFT_INTERACTION_SPEC.md](../design/WEAVE_WEFT_INTERACTION_SPEC.md)）

| ID | 状态 | 任务项 | 核心能力说明 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CLP-12` | `[x]` | **织岛静默态「流光金线」边框与低功耗护栏** | 落地 ADR-021：`DormantGoldRimStyle` 三档（默认 `.pulseOnEvent` 微金触光：1 pt 静态微金细边 + 新素材/光标靠近 1.2s 流光扫过，静止零定时器；可选 `.ambientFlow` ≤18fps 缓流；`.hidden` 纯黑隐匿）；刘海顶缝 `y ≤ 1.5` 保持 `#000000`；全屏 / 低电量 / Reduce Motion 自动静止 | 实测空闲 CPU 降至 `0.015%`；单测 `testUserSettingsPhase2GoldRimAndWeftDefaultsAndLegacyDecoding` 与 `testIslandSurfaceAndRippleViewModifiersInstantiateCleanlyWithoutMetalToolchain` 通过 | `DECISIONS.md` (ADR-021), `AssetAndFlowModels.swift`, `NotchIslandShape.swift`, `IslandStageHost.swift`, `IslandStageView.swift`, `ShellViews.swift` |
| `CLP-13` | `[x]` | **悬停织岛抽丝展线 → 「金纬」悬带与物理摆动引擎** | 悬停织岛经防抖展成顶部微弧金丝悬索（`WeaveWeftPanel` 非抢焦无边面板 + `GoldenWeftCordView` 横向抽丝动画）；4 类卡片（截图琉璃框/宣纸便笺/链接标牌/文件玉牌）配阻尼入场摆动、新素材微风摇曳、动态空白区鼠标穿透（`cardHitRectsInWindow`）、240ms 移离归岛与全屏自动避让（`WeaveWeftFullScreenDetector`）；支持三档尺寸预设 | 完整适配 Reduce Motion / Reduce Transparency；多屏跟随指针屏；单测 `testWeaveWeftLayoutCatenaryKnotScrollAndAspectFitting` 通过 | `WeaveWeftModels.swift`, `WeaveWeftHost.swift`, `WeaveWeftView.swift`, `IslandStageHost.swift`, `ApplicationController.swift` |
| `CLP-14` | `[x]` | **「织结」分界（结左置顶 / 结右滚动流转）+ 归线飞落** | 置顶条目配鎏金墨玉扣锚定「同心织结（`WeaveKnotView`）」左侧，常规条目配素青玉扣在结右按最新靠右横向滚动流转；去重合并剪贴板与织台截图；新截图/复制触发织岛流光与金纬微风摇曳；双指横滑过织结与屏边柔和淡出并禁用越界点击 | 零 `ClipboardPlugin` 反向耦合；单测 `testWeaveWeftLayoutCatenaryKnotScrollAndAspectFitting` 与 `testWeaveWeftCatalogOrdersPinnedLeftNewestRightAndRespectsOCRAndMistShield` 通过 | `WeaveWeftModels.swift`, `WeaveWeftView.swift`, `ApplicationController.swift` |
| `CLP-15` | `[x]` | **「金纬」完整手势矩阵 + `⌘Z` 撤销 + `⇧` 多选** | 单击复制/直贴、`⌥`单击纯文本、双击打开链接/Finder/QuickLook/主窗、长按行内编辑文本或 OCR 提图字、`⇧`单击多选合并复制、`Space` QuickLook、`⌫` 摘下（外部文件仅隐藏绝不删除原件、置顶先取消置顶）、`⌘Z` 撤销、悬停居中放大（`WeaveWeftZoomPanel`）、`onDrag` 拖出、外部文件拖入挂线、右键系统分享与复制路径 | 全部手势与键盘事件零冲突；原文件零破坏；单测 `testWeaveWeftHostMultiSelectUndoInlineEditAndExternalFileSafety` 通过 | `WeaveWeftHost.swift`, `WeaveWeftView.swift`, `ApplicationController.swift` |
| `CLP-16` | `[x]` | **`⇧⌘V` 金纬行内极速检索（含截图 OCR 命中过滤）** | 按 `⇧⌘V` 直接展开金纬与下方青玉搜索胶囊（按需获取键盘焦点，退出立即释放）；同步检索正文、链接、来源 BundleID 与图片 Vision OCR 文本；`⏎` 复制/直贴、`⇧⏎` 纯文本、`⌘1..9` 速取；遵循雾隐护盾红线不泄露隐私正文 | 雾隐开启时不索引原文/OCR；单测 `testWeaveWeftCatalogOrdersPinnedLeftNewestRightAndRespectsOCRAndMistShield` 与 `testWeaveWeftHostMultiSelectUndoInlineEditAndExternalFileSafety` 通过 | `WeaveWeftModels.swift`, `WeaveWeftHost.swift`, `WeaveWeftView.swift`, `IslandStageHost.swift` |
| `CLP-17` | `[x]` | **「青玉贴屏（Hold）」摘笺常驻桌面对照** | 升级 `JadePinnedWindow` 同时支持图片（滚轮调透明度 + 点击穿透锁）与可选中复制文本便笺，并新增多窗管理器 `JadePinOverlayManager`；金纬右键「青玉贴屏」摘下后原位保留半透明去饱和虚影，再次点击或关闭浮窗即归线 | 融合 ADR-018 #4 与 Tendedero Hold；支持同时置顶多张不抢焦；单测 `testJadePinOverlayManagerSupportsImageAndSelectableTextHold` 通过 | `JadePinWindow.swift`, `WeaveWeftHost.swift`, `WeaveWeftView.swift`, `ApplicationController.swift` |

### Phase 3：P1 效率进阶与差异化超越

| ID | 状态 | 任务项 | 核心能力说明 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CLP-18` | `[x]` | **顺序粘贴队列（Paste Stack / Queue）× 金纬/织岛联动** | 纯值类型状态机 `ClipboardPasteQueue` 支持 `FIFO/LIFO` 切换、跳过、重排与清空；新增全局热键 `⌃⇧V`（`.pasteQueueNext`）顺序吐出下一项；金纬卡片挂暖金 `① ② ③` 序号珠，织岛右翼显示实时剩余队列计数；无辅助功能权限自动降级写回粘贴板零卡死 | 完整联动主窗队列横幅、金纬与织岛双翼；单测 `testPasteQueueFIFOLIFOSkipOrdinalsAndZeroPermissionFallback` 与 `GlobalShortcutTests` 通过 | `ClipboardPhase3Engines.swift`, `GlobalShortcutModels.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift`, `WeaveWeftHost.swift`, `WeaveWeftView.swift`, `ApplicationController.swift` |
| `CLP-19` | `[x]` | **多选批量合并粘贴（Merge Copy / Paste）** | 主窗支持原生 `⌘`-单击多选与 `⇧`-单击区间连选，底部浮现青玉批量操作栏，支持按「换行 / 逗号 / 空格 / 自定义分隔符」合并复制、批量加入粘贴队列、批量收入织台、批量送入织流与批量删除；金纬右键同步提供 3 种分隔符合并菜单 | 原文件零破坏；单测 `testBatchMergeWithSeparatorsAndBulkOperations` 通过 | `ClipboardPhase3Engines.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift`, `WeaveWeftHost.swift`, `WeaveWeftView.swift`, `ShellViews.swift` |
| `CLP-20` | `[x]` | **智能动态分组 + 自定义 `JadeTagPill` 标签与条目别名** | 侧栏新增 5 个智能动态分组（今日 / 代码 / 颜色 / 链接 / 邮箱）与标签过滤区；检视栏支持行内编辑条目别名与增删 `JadeTagPill` 自定义标签；SQLite 平滑升级 `user_version` `1 → 2`（幂等追加 `custom_alias` / `tags_json` 列并同步 `assets_fts`） | 实测真实旧版 v1 SQLite 磁盘库零丢失升级至 v2；单测 `testSmartGroupsCustomAliasTagsAndSQLiteV1ToV2Migration` 通过 | `AssetAndFlowModels.swift`, `SQLiteAssetRepository.swift`, `ClipboardPhase3Engines.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift` |
| `CLP-21` | `[x]` | **时间轴分组 + 搜索词高亮 + 拼音/正则检索** | 列表按「已置顶 / 今天 / 昨天 / 本周 / 更早」轻分段；命中搜索词自动施加柔和青玉高亮（雾隐态严格禁用高亮）；内置基于 `CFStringTransform` + `NSCache` 缓存的中文拼音首字母/全拼检索与工具栏正则检索开关（非法正则零崩溃） | 金纬行内检索同步受益于拼音与别名匹配；单测 `testTimelineGroupingPinyinRegexSearchAndSearchHighlighting` 通过 | `ClipboardPhase3Engines.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift`, `WeaveWeftModels.swift` |
| `CLP-22` | `[x]` | **图形化排除应用选择器 + 敏感内容正则自动忽略** | `InstalledAppScanner` 扫描运行中应用与 `/Applications` 并在设置页提供带真实图标与搜索过滤的图形化排除选择器；`SensitiveContentFilter` 预编译 4 类内置密钥正则（PEM 私钥、`sk-/pk_` API Key、GitHub/AWS Token、JWT）+ 自定义正则规则，命中即在入库前拦截；设置页内置实时「测试沙盒」 | 零主线程编译抖动；单测 `testSensitiveContentRegexFilterCapturePolicyAndEphemeralBurn` 通过 | `ClipboardPhase3Engines.swift`, `PasteboardBroker.swift`, `AssetAndFlowModels.swift`, `ClipboardStore.swift`, `ShellViews.swift` |
| `CLP-23` | `[x]` | **精细自动清理与按类型采集开关** | `UserSettings` 与 `PasteboardBroker` 落地按类型开关（文本 / 图片 / 链接 / 文件 / 通用剪贴板 `com.apple.is-remote-clipboard`）；新增临时条目短时自动焚毁（关闭 / 5 / 15 / 30 / 60 分钟），仅清理未置顶纯剪贴板条目，严格保护置顶项、织台资产与外部原文件（关闭态零定时器开销） | 实时生效并持久化于 `SettingsStore`；单测 `testSensitiveContentRegexFilterCapturePolicyAndEphemeralBurn` 通过 | `AssetAndFlowModels.swift`, `PasteboardBroker.swift`, `SQLiteAssetRepository.swift`, `ClipboardStore.swift`, `ShellViews.swift` |
| `CLP-24` | `[x]` | **系统原生截图接管（可选）与桌面零杂乱联动** | 新增两项可选开关：① `⇧⌘6` 区域截图直挂金纬与织台并自动复制；② 基于零轮询 `DispatchSource` 的 `SystemScreenshotWatcher` 监听系统截图目录（只读系统偏好绝不篡改用户原生设置），按 SHA-256 与织台/剪贴板统一去重不重复占盘，退出时完整释放监听句柄且绝不删改用户原文件 | 100% 公开 API 非破坏性接入；单测 `testSystemScreenshotWatcherDetectsDeduplicatesAndPreservesOriginalFile` 通过 | `ClipboardPhase3Engines.swift`, `CapturePlugin.swift`, `ClipboardStore.swift`, `ApplicationController.swift`, `ShellViews.swift` |

### Phase 4：P0 缺陷与性能收口（对标主力级商业剪贴板硬核补齐）

| ID | 状态 | 任务项 | 核心能力说明 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CLP-P0-01` | `[x]` | **Finder 多文件原子文件组（上限 256）** | `PasteboardBroker` 将单次 Finder 复制的多文件聚合为 1 条含 `bundledFilePaths` 的 `.file` 资产，回写时原子写入全部现存文件 URL（纯文本回写与复制路径以 `\n` 拼接），原生 `QLPreviewPanel` 支持多文件翻页预览，主窗与检视栏展示文件计数徽章与折叠文件列表，绝不删改用户原文件 | 20 文件聚合入库、原子回写、多文件 Quick Look 与原文件零损伤均通过单测 `testMultiFileBundleCoalescingWriteBackQuickLookAndOriginalFileSafety` | `AssetAndFlowModels.swift`, `SQLiteAssetRepository.swift`, `PasteboardBroker.swift`, `ClipboardAssistServices.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift`, `WeaveWeftHost.swift` |
| `CLP-P0-02` | `[x]` | **SQLite v4 FTS5 / 拼音 / 智能组 / 标签全下推 + 扩展保留上限** | SQLite schema 幂等升级 `v3 → v4` 并回填 `smart_group_mask`、`pinyin_search`（含首字母/全拼后缀与 `ü → u/v` 双变体）、`bundled_file_paths_json`、`qr_payloads_json`；`ClipboardStore.reload()` 与 `reloadHistory()` / `searchRetainedAssets()` 将智能组聚合、标签（`json_each`）与标准/拼音检索全部下推 SQLite（纯 ASCII/拼音走纯 FTS5 `O(log N)`）；留存上限扩充至 `[1, 7, 30, 90, 365, 永久]` 与 `[100, 200, 500, 1000, 5000, 不限]`（默认维持 ADR-009 `30天/500条`） | v1/v2/v3 旧库平滑升 v4、FTS5 拼音/标点/`json_each`/位掩码聚合与永久/不限留存均通过单测 | `AssetAndFlowModels.swift`, `AssetContextDetector.swift`, `SQLiteAssetRepository.swift`, `ClipboardPhase3Engines.swift`, `ClipboardStore.swift`, `PluginSettingsHostView.swift` |
| `CLP-P0-03` | `[x]` | **粘贴后置顶 + 可选通用剪贴板接力同步** | 新增两项默认关闭的可选偏好：`clipboardMoveToTopOnPaste`（复制/直贴成功后刷新 `updated_at` 置顶该条）与 `clipboardAllowUniversalHandoffOnCopy`（允许非外部文件且 `≤ 2 MB` 的条目写回时不加 `.currentHostOnly`，超大二进制与本地文件 URL 仍强制本机隔离） | 设置页显式开关与策略边界通过单测 `testMoveToTopOnPasteAndUniversalHandoffPolicy` | `AssetAndFlowModels.swift`, `SQLiteAssetRepository.swift`, `ClipboardStore.swift`, `PluginSettingsHostView.swift`, `Localizable.xcstrings` |
| `CLP-P0-04` | `[x]` | **20 步编辑撤销 + 删除撤销 + 队列排序条 + 离线二维码/条码识别** | 文本编辑撤销升为 20 步栈；新增 `≤ 10 MB` 限额删除撤销栈（工具栏统一撤销按钮 + 列表 `⌘Z`，雾隐/清空/内存模式/停服即刻清空）；粘贴队列横幅新增前移/后移/移出排序条；`AppleVisionOCRService` 单次 `VNImageRequestHandler` 并行执行 `VNRecognizeTextRequest` 与 `VNDetectBarcodesRequest`，持久化 `detectedQRPayloads` 至 SQLite/FTS5，并在主窗/检视栏/金纬右键提供一键复制与打开链接（雾隐严格隐藏） | 多步编辑撤销、Blob 完好删除恢复、雾隐即清、FIFO/LIFO 队列调序与离线二维码入库检索通过单测 | `VisionOCRService.swift`, `SQLiteAssetRepository.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift`, `WeaveWeftModels.swift`, `WeaveWeftHost.swift`, `Localizable.xcstrings` |

### Phase 5：P1 差异化进阶与收尾（超越商业竞品的单机离线完整闭环）

| ID | 状态 | 任务项 | 核心能力说明 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CLP-P1-01` | `[x]` | **自定义收藏板（Pinboards）+ SQLite v5 持久化 + 金纬快切** | `ClipboardPinboard` 持久化于 `UserSettings.clipboardPinboards`；`WeaveAsset.boardIDs` 落盘 SQLite schema **v5**（`board_ids_json TEXT`，幂等 `v4 → v5` 迁移、`json_each` 下推过滤与 `boardCounts(scope:)` 聚合）；归属收藏板的条目受滚动留存清理与自动焚毁保护；主窗侧栏支持收藏板增改删、右键归入/移出，金纬搜索栏旁新增紧凑收藏板胶囊并支持 `Tab`/`⇧Tab` 轮切（雾隐态隐藏） | v4→v5 迁移、收藏板防清理保护、删除板同步清引用与金纬过滤通过单测 `testCustomPinboardsSQLiteV4ToV5MigrationRetentionProtectionAndWeftFilter` | `AssetAndFlowModels.swift`, `SQLiteAssetRepository.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift`, `WeaveWeftModels.swift`, `WeaveWeftHost.swift`, `WeaveWeftView.swift`, `ApplicationController.swift` |
| `CLP-P1-02` | `[x]` | **动态片段模板变量展开 + 交互填槽 + 别名优先排序** | 纯 Foundation `ClipboardSnippetTemplateEngine` 支持 `{{date}}`/`{{time}}`/`{{datetime}}`/`{{iso8601}}`/`{{uuid}}`/`{{clipboard}}`/`{{input:Label}}`/`{{input:Label\|Default}}`（未知占位符原样保留）；新建/编辑片段提供变量快捷插入条与 `{{}}` 徽章；复制/直贴自动展开，含 `{{input:...}}` 时弹出青玉实时预览填槽面板；右键支持「复制原始模板」；雾隐护盾下脱敏 `{{clipboard}}` 并禁用自动展开；`ClipboardStore` 与 `WeaveWeftCatalog` 对精确/前缀 `customAlias` 命中提权排序 | 动态变量渲染、交互填槽、雾隐脱敏与别名排序提权通过单测 `testDynamicSnippetTemplateExpansionInteractiveFieldsMistRedactionAndAliasPriority` | `AssetContextDetector.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift`, `WeaveWeftModels.swift`, `WeaveWeftHost.swift`, `ApplicationController.swift` |
| `CLP-P1-03` | `[x]` | **剪贴板 → 织流自动化规则引擎（ReDoS 保护 + 防回环）** | 新增 `ClipboardAutomationRule` / `ClipboardRuleAction`（加标签 / 归入收藏板 / 置顶 / 离线文本变换 / 触发织流）与纯引擎 `ClipboardAutomationRuleEngine`（限制 32 KB 正则输入、复用 `ClipboardAdvancedMatcher` ReDoS 防护、非法正则安全跳过、雾隐开启时严格停用）；`ClipboardStore.ingest` 仅对外来采集执行一次防自激回环；`ApplicationController` 解耦桥接织流执行（零跨插件耦合 `BKD-03 = 0`）；设置页提供总开关、规则列表与新建规则表单 | 外部采集命中执行、非法/恶意正则安全隔离、雾隐禁跑与解耦织流回调通过单测 `testClipboardAutomationRulesIngestExecutionMistGuardAndInvalidRegexSafety` | `AssetAndFlowModels.swift`, `ClipboardPhase3Engines.swift`, `ClipboardStore.swift`, `ApplicationController.swift`, `PluginSettingsHostView.swift` |
| `CLP-P1-04` | `[x]` | **离线追踪 URL 净化变换 + 按目标 App 自动纯文本粘贴** | 新增 `TextTransformKind.cleanTrackingURL`（第 13 种离线变换，复用专属 `JadeIconName.link` 并同步暴露于 `clipboard.flow.textTransform` 织流步骤），100% 本地剥离 `utm_*`/`fbclid`/`gclid`/`spm_id_from`/`vd_source`/`si` 等追踪参数并完整保留业务查询参数与 `#fragment`；新增 `UserSettings.clipboardPlainTextBundleIDs`，在设置页支持按应用勾选目标 App，`ClipboardStore` 与 `WeaveWeftHost` 自动对命中目标应用切换为纯文本粘贴（显式 `⇧` 手势优先） | 追踪参数净化保真与目标 App 自动纯文本策略及显式覆盖通过单测 `testCleanTrackingURLTransformAndPerTargetAppPlainTextPasteOverride` 与 13 图标唯一性单测 | `AssetAndFlowModels.swift`, `AssetContextDetector.swift`, `ClipboardPlugin.swift`, `ClipboardStore.swift`, `WeaveWeftHost.swift`, `PluginSettingsHostView.swift`, `JadeDesignSystemAndIconsTests.swift` |
| `CLP-P1-05` | `[x]` | **粘贴栈 2.0（拆分压栈 + 粘贴后自动 `Tab`/`⏎`）** | 新增 `ClipboardTextSplitter`（支持换行 `\r\n`/`\n`/`\r`、制表符 TSV、中英文逗号 `,`/`，`，去空段并封顶 128 段）、`ClipboardStore.splitAndEnqueue`（雾隐禁拆）与右键「拆分压入粘贴队列」子菜单；新增 `PasteQueueAfterKey`（`none`/`tab`/`returnKey`，默认 `none` 持久化于 `UserSettings.clipboardPasteQueueAfterKey`），主窗队列横幅提供一键轮切胶囊；`DirectPasteService` 在直贴 `⌘V` 成功后按选项延迟补发一次公开 `CGEvent` `Tab`/`Return`（无辅助功能权限零阻塞优雅降级） | 分段上限、雾隐拦截、Tab/Return 补发与无权限零补发降级通过单测 `testPasteStack2SplitEnqueueAndFollowUpKeyPressWithZeroPermissionFallback` | `AssetAndFlowModels.swift`, `ClipboardPhase3Engines.swift`, `ClipboardAssistServices.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift`, `ApplicationController.swift` |
| `CLP-P1-06` | `[x]` | **`.weaveclip` 离线加密备份导入/导出（AES-256-GCM + PBKDF2）** | 新增 100% 离线零依赖 `ClipboardBackupService`：采用 `PBKDF2-HMAC-SHA256`（200,000 次迭代 + 32 字节 CSPRNG 盐）+ `AES-256-GCM`（魔数/迭代数/盐绑定为 AAD 防篡改）；导出自动跳过外部本地文件引用、受雾隐阻断、写盘采用 `O_NOFOLLOW` 临时文件 + `0o600` + `fsync` 原子替换（绝不 `chmod` 用户父目录）；导入强制校验体积上限（64 MB）/条目上限（10,000）/软链拒接，复用 `SensitiveContentFilter` 二次清洗，按指纹去重并无损合并收藏板与置顶态；设置页提供 `JadeSheetContainer` 加密导出/导入弹窗 | 完整往返、错密码/字节篡改认证失败、软链拒接、雾隐阻断、敏感正则清洗与去重合并通过单测 `testEncryptedWeaveClipBackupRoundTripWrongPasswordTamperSymlinkMistAndSensitiveFilter` | `ClipboardBackupService.swift`, `ClipboardStore.swift`, `PluginSettingsHostView.swift`, `Localizable.xcstrings` |
| `CLP-P1-07` | `[x]` | **光标跟随「轻浮窗」（Caret / Cursor Quick Menu，`⌥⇧V`）** | 新增全局快捷键 `.clipboardQuickMenu`（默认 `⌥⇧V`，归属 `builtin.clipboard`）；新增非抢焦 `L1 .floatingGlass` `ClipboardQuickMenuHost` / `ClipboardQuickMenuView`：已授辅助功能时通过公开 `AXUIElement` 只读解析文本插入点坐标（严格零弹窗），未授权或无插入点时自动无缝降级至鼠标指针位置并做屏边翻转/夹紧；支持即时搜索、别名优先、`↑↓`/`⏎`/`⇧⏎`/`1..8`/`⌘1..8`/`Tab` 切收藏板/`⎋` 退场、雾隐定长脱敏及与金纬/织岛互斥 | 坐标翻转夹紧、零权限降级、别名排序、收藏板轮切、键盘直选与雾隐保护通过单测 `testCaretQuickMenuGeometryFallbackCatalogKeyboardAndMistShield` 与 `GlobalShortcutTests` | `GlobalShortcutModels.swift`, `ClipboardQuickMenuHost.swift`, `ClipboardPlugin.swift`, `IslandStageHost.swift`, `PluginServiceBrokers.swift`, `ApplicationController.swift` |
| `CLP-P1-08` | `[x]` | **一键「仅看当前应用」前台应用跟随快筛** | `ApplicationController` 监听 `NSWorkspace.didActivateApplicationNotification`（排除自身 Bundle ID）实时同步最近外部前台应用至 `ClipboardStore` 与 `ClipboardQuickMenuHost`；主窗工具栏与轻浮窗顶部提供一键 `.sourceApp` 切换开关，开启后将 `effectiveSourceBundleID` 直接下推 SQLite `AssetQuery.sourceBundleID`；开启雾隐护盾时立即清空 `followFrontmostApp` 杜绝存在性侧信道 | 前台动态切应用 SQL 下推、自身忽略与雾隐清零通过单测 `testFollowFrontmostAppSQLitePushdownAndMistShieldClearing` | `ClipboardStore.swift`, `ClipboardHubView.swift`, `ClipboardQuickMenuHost.swift`, `ApplicationController.swift` |

### Phase 6：P2 端侧智能与系统生态（100% 本地离线 · 零外联）

| ID | 状态 | 任务项 | 核心能力说明 | 验收标准 | 关联文件 / 落地记录 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `CLP-P2-01` | `[x]` | **剪贴板专用 macOS 快捷指令（`App Intents`）** | 在 `WeaveAppIntents.swift` 新增 `WeavePinboardEntity` / `WeavePinboardEntityQuery`、`GetLatestClipboardIntent`、`SearchClipboardHistoryIntent`（支持自然语言与收藏板筛选）、`SaveClipboardSnippetIntent` 与离线 `CleanTrackingURLIntent`，并在 `WeavePivotShortcuts` 注册快捷短语；全部读写 Intent 严格强制安全模式、插件启用态、雾隐护盾硬熔断与 `SensitiveContentFilter` 密钥清洗 | 安全条目读取、自然语言搜索、收藏板归档、离线链接净化、密钥拒入/跳过与雾隐全阻断通过单测 `testClipboardAppIntentsHonorsPinboardsNaturalLanguageSensitiveFilterAndMistShield` | `WeaveAppIntents.swift`, `ClipboardStore.swift` |
| `CLP-P2-02` | `[x]` | **端侧 `FoundationModels` + 本地 `NaturalLanguage` 自然语言语义检索** | 新增 [ClipboardIntelligenceService.swift](../../WeavePivot/WeaveServices/ClipboardIntelligenceService.swift)（双层 100% 离线架构：支持 Apple Intelligence 且开启开关时使用 `@Generable` `LanguageModelSession` 结构化解析，其余 Mac 自动降级至基于 `NaturalLanguage` 的中英双语时间/来源 App/类型/智能组/关键词确定性解析器）；新增 `ClipboardSearchMode.naturalLanguage` 与工具栏切换按钮、意图标签条，并将解析结果直接下推 SQLite（支持如「昨天在 Safari 复制的链接」上下时间边界过滤） | 中英双语解析、`yesterday` 上下时间边界 SQLite 过滤、Mock 端侧模型路径与雾隐清零通过单测 `testOnDeviceNaturalLanguageSearchParsingSQLitePushdownAndMockModelPath` | `AssetAndFlowModels.swift`, `ClipboardPhase3Engines.swift`, `ClipboardIntelligenceService.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift` |
| `CLP-P2-03` | `[x]` | **端侧按需智能标签、收藏板与别名建议 + 诚实引擎状态展示** | 检视栏新增按需触发的 `.lightbulbHint` 智能推荐按钮（零后台轮询，先过 `SensitiveContentFilter` 绝不将密钥送入端侧模型，雾隐硬熔断），输出 1–3 个一键添加标签、最匹配收藏板归入胶囊与可选短别名；设置页新增「端侧离线智能」配置卡片，实时诚实展示当前引擎状态（Apple Intelligence 端侧模型就绪 vs 本地离线语义引擎及具体原因） | 代码/链接/色值分类、收藏板亲和度、密钥零建议、雾隐阻断与状态诚实性通过单测 `testOnDeviceSmartTagAndPinboardSuggestionMistGuardAndSensitiveRedaction` | `ClipboardIntelligenceService.swift`, `ClipboardStore.swift`, `ClipboardHubView.swift`, `PluginSettingsHostView.swift`, `Localizable.xcstrings` |

---

## 四、明确不做清单（隐私红线与第一性原理边界）

以下特性经评估**刻意不纳入**，避免违背 [AGENTS.md](../../AGENTS.md) 与 [PRODUCT_VISION.md](PRODUCT_VISION.md)：
- ❌ **自动联网抓取链接网页标题 / Favicon / OpenGraph 预览**：严禁未经用户显式触发外传本地剪贴板 URL；链接卡片只做 100% 本地 URL 结构解析（域名、路径、Query 拆解）。
- ❌ **未评审的默认云端 / iCloud 剪贴板同步**：织枢默认 100% 本地离线，跨端同步需未来单独提交加密方案 ADR。
- ❌ **常驻全局键盘监听缩写自动展开（Text Expansion）**：需要高侵入性 Input Monitoring 权限，与织枢克制隐私定位冲突。

---

## 五、变更更新日志（每完成一项追加一条）

| 日期 | 完成项 ID | 变更摘要 | 验证结果 | Commit |
| :--- | :--- | :--- | :--- | :--- |
| 2026-11-27 | — | 初始化剪贴板竞品对标矩阵与 24 项全量打磨台账 | 文档落盘 | — |
| 2026-11-27 | `CLP-01` ~ `CLP-04` | 完成 Phase 0 全部 4 项底层修补：真实 `sourceBundleID` 采集与应用名解析、RTF/HTML 双轨存储检索与保真/纯文本写回（`⇧⏎`/`⇧⌘1..9`）、非 PNG 图片真实 UTI 与 HEIC 兼容副表示写回、9 款密码管理器默认排除名单与中英相对时间/暂停态本地化 | Xcode 106/106 单测全绿 + 53/53 原生 `--smoke` 通过 + 0 Swift 编译警告 | `d6de275` |
| 2026-11-27 | `CLP-05` ~ `CLP-11` | 完成 Phase 1 全部 7 项 P0 核心闭环：来源应用图标缓存与侧栏筛选、剪贴板图片本地 Vision OCR 自动索引与一键提字、文本/图片富元信息与 5 格式色值复制、新建片段/就地编辑/单步撤销、12 种离线文本变换、列表 `onDrag` 拖出与 `Space` 原生 QuickLook、可选辅助功能直贴（默认关闭、零权限降级） | Xcode 112/112 单测全绿 + 53/53 原生 `--smoke` 通过 + Universal Release 构建与 `codesign` 通过 + 0 Swift 编译警告 | `d6de275` |
| 2026-11-27 | `CLP-12` ~ `CLP-17` | 完成 Phase 2 织岛「金纬（Weave Weft）」悬带全量 6 项深度集成：ADR-021 静默流光金线三档与全屏/低电量护栏、顶部微弧悬索与玉扣阻尼摆动引擎、同心织结左置顶/右流转分界、完整手势/多选/`⌘Z` 撤销/悬停放大/拖放、`⇧⌘V` 行内检索（含图内 OCR 与雾隐保护）及多窗图片+划词文本「青玉贴屏」 | Xcode 117/117 单测全绿 + 53/53 原生 `--smoke` 通过（空转 CPU `0.015%`）+ Universal Release（`x86_64`+`arm64`）构建与 `codesign` 通过 + 0 Swift 编译警告 | `4fa21ba` |
| 2026-11-27 | `CLP-18` ~ `CLP-24` | 完成 Phase 3 全部 7 项 P1 效率进阶与差异化超越（总进度 24/24）：顺序粘贴队列（FIFO/LIFO + `⌃⇧V` + 金纬序号珠 + 织岛右翼）、主窗/金纬多选批量合并与织台/织流联动、5 智能动态分组 + `JadeTagPill` 自定义标签/别名 + SQLite `v1 → v2` 幂等迁移、5 段轻时间轴 + 青玉高亮 + 拼音/正则检索、图形化排除应用选择器 + 敏感内容正则拦截与实时沙盒、按类型采集开关与短时自动焚毁、`⇧⌘6` 截图直挂金纬与 `DispatchSource` 零轮询系统截图去重监听 | Xcode 123/123 单测全绿 + 53/53 原生 `--smoke` 通过（空转 CPU `0.0044%`）+ Universal Release（`x86_64`+`arm64`）构建与 `codesign` 通过 + 0 Swift 编译警告 | 待入库 |
| 2026-11-29 | `CLP-02/05/06/11/16/18/21/22/23` | 安全回填与结果反馈、全库检索、可见采集与权限状态、一次跳过和确认式时间／来源清理、默认粘贴格式、可选网页 HTML 与图片 OCR、三组剪贴板设置 | 245/245 XCTest、60/60 原生冒烟、双架构 Release 构建和本机签名验证通过。中英设置离屏渲染通过，真人首次授权、VoiceOver 与跨应用逐项验收未执行 | 待入库 |
| 2026-12-04 | `CLP-P0-01` ~ `CLP-P0-04` | 完成剪贴板 P0 缺陷与性能收口：Finder 多文件原子文件组（上限 256 + 多文件回写/QuickLook）、SQLite v4 幂等迁移与 FTS5/拼音(`u`/`v`双变体)/`json_each`/智能组位掩码全下推、扩展留存上限（含 365天/永久、5000条/不限）、粘贴后置顶与可选接力同步、20 步编辑撤销与 10 MB 限额删除撤销（`⌘Z`）、粘贴队列排序条、离线 Vision OCR+二维码/条码单次并行识别与检索 | 32 条规范门禁 0 违规 + 426/426 XCTest 全绿 + Universal Release (`arm64`+`x86_64`) 0 Swift 警告且 `codesign --verify --deep --strict` 通过；隔离 `--smoke` 73/74（1 项既有无关织岛媒体/日程检查未通过，空闲 CPU `0.008%`） | 待入库 |
| 2026-12-05 | `CLP-P1-01` ~ `CLP-P1-04` | 完成剪贴板 P1 差异化进阶（总进度 32/32）：自定义收藏板（Pinboards）与 SQLite v5 幂等迁移/防清理保护/金纬 `Tab` 快切、动态片段模板变量展开（含交互填槽实时预览/雾隐脱敏/别名检索提权）、剪贴板 → 织流自动化规则引擎（ReDoS 保护/防回环/雾隐停用/零跨插件耦合）、第 13 种离线追踪 URL 净化变换（含织流步骤暴露）与按目标 App 自动纯文本粘贴策略；补齐 30 组中英双语键 | 32 条规范门禁 0 违规 + `swift build` 五模块通过 + 437/437 XCTest 全绿（0 编译警告、0 SwiftUI 运行时警告）+ Universal Release (`arm64`+`x86_64`) 0 Swift 警告且 `codesign --verify --deep --strict` 通过；隔离 `--smoke` 73/74（1 项既有无关织岛媒体/日程检查未通过，空闲 CPU `0.0087%`） | 待入库 |
| 2026-12-05 | `CLP-P1-05` ~ `CLP-P1-08` | 完成剪贴板 P1 全量收尾（总进度 36/36）：粘贴栈 2.0（多行/TSV/中英文逗号拆分压栈上限 128 + 可选粘贴后自动补发 `Tab`/`Return` 与零权限优雅降级）、`.weaveclip` AES-256-GCM + PBKDF2 离线加密备份导入导出（AAD 绑定/软链拒接/敏感正则清洗/去重合并收藏板）、光标跟随「轻浮窗」（`⌥⇧V`、`L1 .floatingGlass`、AX 插入点零弹窗定位 + 鼠标降级、全键盘操控与金纬/织岛互斥）及一键「仅看当前应用」前台应用跟随快筛（SQLite 下推 + 雾隐清零）；补齐 33 组中英双语键 | 32 条规范门禁 0 违规（214 个 Swift 文件）+ `swift build` 五模块通过 + 441/441 XCTest 全绿（0 Swift 编译警告、0 SwiftUI 运行时警告）+ Universal Release (`arm64`+`x86_64`) 0 Swift 警告且 `codesign --verify --deep --strict` 通过；隔离 `--smoke` 73/74（1 项既有无关织岛媒体/日程检查未通过，空闲 CPU `0.015%`） | 待入库 |
| 2026-12-05 | `CLP-P2-01` ~ `CLP-P2-03` | 完成剪贴板 P2 端侧智能与系统生态（总进度 39/39）：补齐 macOS 快捷指令 `App Intents`（`WeavePinboardEntity` / 最新安全条目 / 自然语言检索 / 存片段 / 离线追踪 URL 净化，全链路雾隐+敏感正则防护）；落地双层 100% 离线端侧智能引擎（`FoundationModels` `@Generable` + `NaturalLanguage` 本地确定性语义解析与分类器），支持自然语言离线检索、检视栏按需智能标签/收藏板/别名推荐及设置页诚实引擎状态展示；补齐 15 组中英双语键 | 32 条规范门禁 0 违规（215 个 Swift 文件）+ `swift build` 五模块通过 + 444/444 XCTest 全绿（0 Swift 编译警告、0 SwiftUI 运行时警告）+ Universal Release (`arm64`+`x86_64`) 0 Swift 警告且 `codesign --verify --deep --strict` 通过；隔离 `--smoke` 73/74（1 项既有无关织岛媒体/日程检查未通过，空闲 CPU `0.031%`） | 待入库 |
