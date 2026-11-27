# 织枢 WeavePivot — 剪贴板竞品对标与全量功能打磨追踪台账

> **文档状态**：活文档（Living Tracker） · **创建时间**：2026-11-27 · **最后更新**：2026-11-27
> **维护约定**：本轮及后续剪贴板打磨以本文档作为唯一功能对标与进度清单。**每完成一项需求，必须同步更新本文档对应行的状态、落地代码路径、测试/实测结果及底部更新日志。**
> **关联设计**：悬带交互集成方案见 [WEAVE_WEFT_INTERACTION_SPEC.md](../design/WEAVE_WEFT_INTERACTION_SPEC.md)；竞品综述见 [COMPETITIVE_BENCHMARK.md](COMPETITIVE_BENCHMARK.md)；决策基准见 [DECISIONS.md](../decisions/DECISIONS.md)。

---

## 一、进度总览

| 阶段 | 总项数 | 已完成 | 进行中 | 待开发 | 当前状态 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Phase 0：现有底层硬伤止血（必须先修）** | 4 | 4 | 0 | 0 | ✅ 已完成 |
| **Phase 1：P0 核心体验闭环** | 7 | 7 | 0 | 0 | ✅ 已完成 |
| **Phase 2：织岛「金纬」悬带深度集成（借鉴 Tendedero）** | 6 | 6 | 0 | 0 | ✅ 已完成 |
| **Phase 3：P1 效率进阶与差异化超越** | 7 | 0 | 0 | 7 | 待开工 |
| **合计** | **24** | **17** | **0** | **7** | **17 / 24（70.8%）** |

---

## 二、主流 macOS 剪贴板工具横向对标矩阵（2026 基线）

> 对标范围：macOS 26 Tahoe 原生 Spotlight 剪贴板（`⌘Space → ⌘4`）、Maccy（v2.4–2.8 开源极简）、Raycast Clipboard History、CleanClip（v2.3+）、Paste / PastePal、Tendedero（v2.1 顶边悬带）与 **织枢 WeavePivot 当前代码实现**。

| 维度 / 能力 | macOS 26 原生 | Maccy | Raycast | CleanClip | Paste / PastePal | Tendedero | **织枢当前** | **织枢目标（完成后）** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **轻量顶边/极速呼出浮层** | Spotlight | ✅ 轻弹窗 | ✅ 启动器 | ✅ 光标菜单 | ✅ 抽屉 | ✅ 顶边悬绳 | ✅ **悬停展开「金纬」+ `⇧⌘V` 行内检索 + 静默金线** | ✅ 悬停展开「金纬」+ `⇧⌘V` 直达搜索 |
| **回车直贴到前台应用** | ✅ | ✅ (辅助功能) | ✅ (辅助功能) | ✅ (辅助功能) | ✅ (辅助功能) | ❌ 仅复制 | ✅ **可选直贴（零权限默认降级）** | ✅ 可选直贴（零权限默认安全降级） |
| **富文本保真 + 纯文本切换** | ❌ 强制纯文本 | ✅ `⌥⇧⏎` | ✅ Paste as | ✅ 格式预设 | ✅ `⇧⏎` | ✅ 保留样式 | ✅ **双轨保真 + `⇧⏎` 纯文本** | ✅ 双轨存储 + `⏎` 保真 / `⇧⏎` 纯文本 |
| **图片内文字本地 OCR 检索** | ❌ | ✅ | ✅ (+二维码) | ✅ | ✅ | ✅ Vision | ✅ **端侧 Vision 自动索引 + 一键提字** | ✅ 端侧 Vision 自动索引 + 一键提字 |
| **来源 App 图标与按应用筛选** | 基础 | ✅ | ✅ | ✅ 前台自动筛 | ✅ | ❌ | ✅ **真实图标 + 侧栏按来源筛选** | ✅ 真实记录 + 图标展示 + 按来源筛选 |
| **顺序粘贴队列 (Paste Stack)** | ❌ | ❌ | ✅ | ✅ | ✅ | ❌ | ❌ | ✅ 队列模式 + 金纬序号珠/织岛双翼进度 |
| **多选批量合并复制/粘贴** | ❌ | ❌ | ❌ | ⚠️ | ✅ | ✅ 多选拖/拷 | ⚠️ **金纬已支持 `⇧` 多选合并复制**（主窗待 CLP-19） | ✅ 主窗与金纬均支持多选合并/批处理 |
| **粘贴前就地编辑 / 常用片段** | ❌ | ❌ | ✅ | ⚠️ | ✅ | ✅ 长按编辑 | ✅ **主窗/金纬均支持就地编辑 + 撤销 + 新建片段** | ✅ 就地编辑 + 手动新建常用片段 |
| **内置文本快捷变换** | ❌ | ❌ | ⚠️ 格式 | ⚠️ 预设 | ✅ 50+ | ❌ | ✅ **12 种离线变换 + 5 色值格式** | ✅ 清洗/大小写/编码/JSON/Markdown/色值 |
| **智能分组 / 自定义标签 / 别名** | ❌ 无置顶 | 仅置顶 | 置顶+片段 | 智能列表 | 收藏板 | 绳结左置顶 | ⚠️ **金纬织结左置顶 + 主窗置顶/4类型** | ✅ 智能组 + `JadeTagPill` 标签 + 别名 |
| **列表直接拖出 & QuickLook** | ⚠️ | ❌ | ⚠️ | ✅ | ✅ | ✅ 全手势 | ✅ **主窗/金纬拖出 + `Space` QuickLook + 悬停放大** | ✅ `onDrag` 跨应用拖出 + `Space` 预览 + 悬停放大 |
| **摘下置顶悬浮对照（贴屏）** | ❌ | ❌ | ❌ | ❌ | ❌ | ✅ Hold | ✅ **青玉贴屏（图片透传/透明度 + 文本划词多窗）** | ✅ 青玉贴屏（图片可透传、文本可划词） |
| **时间轴分段 & 模糊/高亮检索** | 基础 | ✅ 模糊/正则 | ✅ | ✅ 正则 | ✅ | 行内过滤 | 仅平铺列表 | ✅ 时间分组 + 关键词高亮 + 拼音/正则 |
| **隐私防护（排除/正则/脱敏）** | 仅定时清空 | ✅ 密码器 | ✅ 加密+排除 | ✅ 正则拦截 | ✅ 应用排除 | ✅ 隐私过滤 | ✅ **雾隐+内存+预置密码器排除**（缺正则） | ✅ 雾隐 + 内存零落盘 + 密码器预置 + 正则拦截 |
| **跨模块协同（截图/暂存/批处理）** | ❌ | ❌ | 扩展 | ❌ | ❌ | 仅截图+剪贴 | ✅ 岛/台/流 | ✅ 织岛金纬 × 织台 × 织流一体化闭环 |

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
| `CLP-18` | `[ ]` | **顺序粘贴队列（Paste Stack / Queue）× 金纬/织岛联动** | 开启队列后连续复制按 FIFO/LIFO 入队；金纬挂 `① ② ③` 序号珠，织岛双翼显示剩余进度；按队列热键依次吐出下一项 | 支持切换 FIFO/LIFO、跳过/重排/清空；无辅助功能权限时每次按热键顺序回填下一项不卡死 | `ClipboardPasteQueue.swift`, `IslandStageView.swift` |
| `CLP-19` | `[ ]` | **多选批量合并粘贴（Merge Copy / Paste）** | 主窗与金纬多选多条文本后支持按「换行 / 逗号 / 空格 / 自定义分隔符」合并为单条复制，或批量收入织台/送入织流 | 多选交互符合 macOS 原生 `⌘`/`⇧` 习惯 | `ClipboardStore.swift`, `ClipboardHubView.swift` |
| `CLP-20` | `[ ]` | **智能动态分组 + 自定义 `JadeTagPill` 标签与条目别名** | 侧栏增加智能分组（代码 / 颜色 / 链接 / 邮箱 / 今日）；支持给条目打自定义标签、设人类可读别名备注（如「生产只读库密码提示」），并支持按标签/别名检索 | SQLite schema 平滑升级（`user_version` 迁移）且兼容旧库 | `SQLiteAssetRepository.swift`, `ClipboardHubView.swift` |
| `CLP-21` | `[ ]` | **时间轴分组 + 搜索词高亮 + 拼音/正则检索** | 列表按「今天 / 昨天 / 本周 / 更早」轻分段；命中搜索词柔和青玉高亮；支持开关正则搜索与中文拼音首字母检索 | 搜索防抖与大列表滚动保持 60fps+ | `ClipboardHubView.swift`, `SQLiteAssetRepository.swift` |
| `CLP-22` | `[ ]` | **图形化排除应用选择器 + 敏感内容正则自动忽略** | 设置页支持直接从 `/Applications` 或运行中应用点选加入排除列表；内置并可自定义敏感正则规则（如 RSA 私钥、`sk-` API Key），命中即跳过不落盘 | 规则预编译零主线程卡顿；提供安全测试沙盒验证规则 | `PasteboardBroker.swift`, `ShellViews.swift` |
| `CLP-23` | `[ ]` | **精细自动清理与按类型采集开关** | 支持像 Tendedero 一样分别开关是否记录「文本 / 图片 / 链接 / 文件 / 通用剪贴板」；支持「临时条目短时自动焚毁（如 15 分钟）」 | 开关实时生效且持久化于 `SettingsStore` | `UserSettings`, `PasteboardBroker.swift`, `ShellViews.swift` |
| `CLP-24` | `[ ]` | **系统原生截图接管（可选）与桌面零杂乱联动** | 可选开启「截图直挂金纬」模式（与织枢区域截图 `⇧⌘6` 及可选监听系统截图目录协同），退出或关闭时完整恢复用户原系统设置 | 绝不破坏用户既有截图配置；与织台素材统一去重不重复占用磁盘 | `CapturePlugin`, `WeaveWeftCoordinator` |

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
| 2026-11-27 | `CLP-12` ~ `CLP-17` | 完成 Phase 2 织岛「金纬（Weave Weft）」悬带全量 6 项深度集成：ADR-021 静默流光金线三档与全屏/低电量护栏、顶部微弧悬索与玉扣阻尼摆动引擎、同心织结左置顶/右流转分界、完整手势/多选/`⌘Z` 撤销/悬停放大/拖放、`⇧⌘V` 行内检索（含图内 OCR 与雾隐保护）及多窗图片+划词文本「青玉贴屏」 | Xcode 117/117 单测全绿 + 53/53 原生 `--smoke` 通过（空转 CPU `0.015%`）+ Universal Release（`x86_64`+`arm64`）构建与 `codesign` 通过 + 0 Swift 编译警告 | 待入库 |
