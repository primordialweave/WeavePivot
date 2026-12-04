# 织枢 WeavePivot — 工具箱重构与能力扩展追踪台账（Toolbox Roadmap Tracker）

> **文档状态**：活文档（Living Tracker） · **创建时间**：2026-12-01 · **最后更新**：2026-12-02
> **维护约定**：工具箱（`builtin.archiveConvert`）重构与全阶段工具扩充以本文档作为唯一进度清单。**每完成一项需求，必须同步更新对应行的状态、落地代码路径、测试/实测结果及底部变更日志。**
> **关联基准**：[PRODUCT_VISION.md](PRODUCT_VISION.md) · [FEATURE_MATRIX.md](FEATURE_MATRIX.md) · [DECISIONS.md](../decisions/DECISIONS.md) · [JADE_UI_STANDARD.md](../design/JADE_UI_STANDARD.md) · [SWIFT_BACKEND_STANDARD.md](../engineering/SWIFT_BACKEND_STANDARD.md) · [MOTION_STANDARD.md](../design/MOTION_STANDARD.md)

---

## 一、已拍板产品与架构决策（2026-12-01 维护者确认）

1. **页面形态锁定为「形态 B：总览网格 → 点入全宽专注工作台」**：
   - 总览首页在统一 `.jadeSurface(.shell, radius: 21)` 内按四大工坊（文档与归档 / 图像与媒体 / 开发与数据 / 视觉与识码）呈现清爽玉卡网格，支持顶部分类胶囊筛选、常用收藏置顶、右上角统一搜索栏（`⌘F`/`⌘K` 中英 + 拼音瞬时过滤）与轻量任务历史弹层；
   - 点击工具进入全宽专注工作台，顶部固定面包屑返回条（支持 `Esc` 返回）、同页快捷切工具下拉与一键从剪贴板/织台喂入入口；
   - 严守「让布局自己说话」，移除冗余营销副标题与旧版右侧重复按钮栏。
2. **工具准入四条铁律**：
   - **素材流转闭环**：统一支持拖拽文件 / 剪贴板填入 / 从织台选取输入，统一产出「复制 / 收入织台 / 导出本地 / 青玉贴屏」；
   - **100% 本地离线零依赖**：全部基于 Apple 原生框架（`PDFKit` / `ImageIO` / `CoreImage` / `Vision` / `AVFoundation` / `CryptoKit` / `zlib` / `Foundation`），零静默联网、零第三方库、空闲 0% CPU；
   - **非破坏性原文件保护**：绝不静默覆盖或删除用户外部原件；
   - **微内核零跨插件耦合（ADR-016 / `BKD-03`）**：全部纯计算引擎沉淀至 `WeaveServices/`，与剪贴板/织台/青玉贴屏的联动经 `App/` 组合根闭包桥接注入，消除原有 `ToolboxHubView → ClipboardStore` 历史耦合。
3. **灵犀自动感知（隐私护栏）**：
   - 打开工具箱总览时，在未开启雾隐护盾前提下自动识别当前剪贴板内容（JWT / JSON / HEX·RGB·OKLCH 色值 / URL / 图片 / ZIP 文件），顶部浮现单行灵犀直达胶囊一键跳转并自动填入；雾隐护盾开启时严格静默隐藏，零侧信道泄露。

---

## 二、进度总览

| 阶段 | 总项数 | 已完成 | 进行中 | 待开发 | 当前状态 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Phase 1：形态 B 架构重构 + 12 大高频离线工坊** | 13 | 13 | 0 | 0 | ✅ 已完成 |
| **Phase 2：高频生产力深化（Diff / 时间 / 校验 / 重命名 / EXIF / 正则）** | 6 | 6 | 0 | 0 | ✅ 已完成 |
| **Phase 3：轻量音视频 & 图标资产切片** | 2 | 2 | 0 | 0 | ✅ 已完成 |
| **合计** | **21** | **21** | **0** | **0** | **21 / 21** |

---

## 三、全量功能追踪清单

状态约定：`[ ]` 待开发 · `[~]` 进行中 · `[x]` 已完成 · `[-]` 经裁决暂缓/取消。

### Phase 1：形态 B 架构重构 + 12 大核心离线工具

| ID | 状态 | 工坊分类 | 工具 / 模块名称 | 核心能力与原生实现 | 关联文件 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `TBX-P1-00` | `[x]` | 架构底座 | **形态 B 总览网格 + 专注工作台 + 灵犀直达** | 统一 `.shell(21)` 总览网格（分类胶囊、常用收藏、拼音搜索、轻量任务弹层、剪贴板灵犀直达）→ 全宽专注工作台（面包屑返回、快捷切工具、织台选择器），消除 `ToolboxHubView → ClipboardStore` 跨插件耦合 | `ToolboxHubView.swift`, `ArchiveConvertPlugin.swift`, `ShellViews.swift`, `ApplicationController.swift` |
| `TBX-P1-01` | `[x]` | 文档与归档 | **PDF 随手工具箱** | 原生 `PDFKit`：多 PDF 合并与缩略图页面重排/90°旋转/删页/可选压缩、按页码范围或逐页拆分、多图转 PDF、PDF 逐页渲染为 PNG/JPEG | `ToolboxDocumentServices.swift`, `ToolboxDocumentWorkbenches.swift` |
| `TBX-P1-02` | `[x]` | 文档与归档 | **安全 ZIP 双向工具** | 保留防炸弹/防路径穿越/防符号链接预览解压；补齐多文件/文件夹安全打包 ZIP（默认自动剔除 `.DS_Store` / `__MACOSX` / `._*`） | `SafeZipArchiveService.swift`, `ToolboxDocumentServices.swift`, `ToolboxDocumentWorkbenches.swift` |
| `TBX-P1-03` | `[x]` | 文档与归档 | **批量离线 OCR 与表格提取** | 拖入多图或扫描 PDF（或从织台选图），离线 Vision 多语言识字 + `OCRTextCleaner` 断行清洗 + 多列 TSV / Markdown 表格提取 | `ToolboxDocumentServices.swift`, `ToolboxDocumentWorkbenches.swift` |
| `TBX-P1-04` | `[x]` | 图像与媒体 | **图片转换与压缩（增强）** | PNG/JPEG/HEIC/TIFF、最大边缩放、去元数据、质量滑块；新增从织台选图、按目标体积上限（200KB–2MB）自动压缩、前后体积对比统计 | `ImageConversionService.swift`, `ToolboxDocumentServices.swift`, `ToolboxDocumentWorkbenches.swift` |
| `TBX-P1-05` | `[x]` | 图像与媒体 | **AI 批量抠图去背景** | 离线 `VNGenerateForegroundInstanceMaskRequest` 主体提取，支持透明 PNG / 纯白 / 宣纸 / 青瓷 / 玄墨底色，棋盘格透明预览 + 批量入织台/导出 | `ToolboxDocumentServices.swift`, `ToolboxDocumentWorkbenches.swift` |
| `TBX-P1-06` | `[x]` | 图像与媒体 | **多图拼接（横 / 纵 / 宫格）** | 支持拖拽/织台选多图排序、纵向长图 / 横向长图 / 2×2 / 3×3 宫格、间距/圆角/底色实时预览，一键复制/入织台/导出/青玉贴屏 | `ToolboxDocumentServices.swift`, `ToolboxDocumentWorkbenches.swift` |
| `TBX-P1-07` | `[x]` | 开发与数据 | **JSON / Plist / YAML / CSV 格式化与互转** | 实时语法校验与错误定位、美化/压缩/Key 排序/转义去转义、JSON ↔ XML Plist ↔ YAML ↔ CSV 互转，支持拖入二进制/XML Plist 文件 | `ToolboxDevAndVisualServices.swift`, `ToolboxDevVisualWorkbenches.swift` |
| `TBX-P1-08` | `[x]` | 开发与数据 | **万能编解码器** | Base64 / Base64URL / URL / Unicode `\u` / HTML 实体双向编解码；新增「图片 ↔ Data URI」互转与实时预览入织台 | `ToolboxDevAndVisualServices.swift`, `ToolboxDevVisualWorkbenches.swift` |
| `TBX-P1-09` | `[x]` | 开发与数据 | **JWT 离线解析器** | 100% 本地解码 Header / Payload，自动换算 `iat`/`nbf`/`exp` 本地时间与剩余有效期/过期徽章，支持本地 `CryptoKit` HS256/384/512 验签 | `ToolboxDevAndVisualServices.swift`, `ToolboxDevVisualWorkbenches.swift` |
| `TBX-P1-10` | `[x]` | 开发与数据 | **日志与文本隐私脱敏（雾隐洗稿）** | 复用 `SensitiveContentFilter` + 用户自定义敏感正则 + 邮箱/手机/IPv4/Luhn 银行卡/JWT 检测，3 种替换风格与分类命中统计，安全发稿给同事/AI | `ToolboxDevAndVisualServices.swift`, `ToolboxDevVisualWorkbenches.swift` |
| `TBX-P1-11` | `[x]` | 视觉与识码 | **二维码 / 条形码生成与离线解码** | `CIQRCodeGenerator` / `CICode128BarcodeGenerator`（文本/URL/Wi-Fi 模板、容错等级 L/M/Q/H、玉石前景色、复制/入织台/青玉贴屏）；`VNDetectBarcodesRequest` 离线解码 | `ToolboxDevAndVisualServices.swift`, `ToolboxDevVisualWorkbenches.swift` |
| `TBX-P1-12` | `[x]` | 视觉与识码 | **色彩工坊（OKLCH + 对比度仪）** | HEX/RGB/HSL/OKLCH 输入 + 原生 `NSColorSampler` 屏幕吸管 + 九玉快选；6 格式一键复制 + WCAG 2.2 / APCA `Lc` 实时对比度仪 + OKLCH 9 级明度色阶 | `ToolboxDevAndVisualServices.swift`, `ToolboxDevVisualWorkbenches.swift` |

### Phase 2：高频生产力深化（已完成）

| ID | 状态 | 工坊分类 | 工具名称 | 核心能力与原生实现 | 关联文件 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `TBX-P2-01` | `[x]` | 开发与数据 | **文本差异对比（Text Diff）** | 基于 Swift 标准库 `CollectionDifference`，支持一键对比剪贴板最近两条（雾隐零泄露）、行级/词级高亮、忽略空白/大小写、JSON 预处理排序再对比与 Unified Patch 复制 | `ToolboxPhase2Services.swift`, `ToolboxPhase2DevWorkbenches.swift` |
| `TBX-P2-02` | `[x]` | 开发与数据 | **时间戳 & Cron 表达式换算** | Unix 秒/毫秒/微秒/纳秒 ↔ ISO 8601 / RFC 2822 ↔ 7 大常用时区对照；5 段 Cron 与 `@daily` 等宏的中英语义解释及未来 5 次精确触发预览（支持 Local/UTC） | `ToolboxPhase2Services.swift`, `ToolboxPhase2DevWorkbenches.swift` |
| `TBX-P2-03` | `[x]` | 开发与数据 | **文件校验和 & 安全随机生成** | `CryptoKit` 1MB 分块流式计算文件/文本 SHA-256/512/384/SHA-1/MD5 与预期校验和自动比对；`SecRandomCopyBytes` 生成 UUID v4、RFC 9562 UUID v7、高熵密码（带熵值估算）与 Hex/Base64URL 密钥 | `ToolboxPhase2Services.swift`, `ToolboxPhase2DevWorkbenches.swift` |
| `TBX-P2-04` | `[x]` | 开发与数据 | **正则表达式实验室** | `NSRegularExpression` 实时匹配、`i/m/s` 标志、捕获组明细表与 `$1/$2` 替换预览，支持一键保存为织枢剪贴板/截图自定义敏感脱敏正则（零跨插件耦合桥接） | `ToolboxPhase2Services.swift`, `ToolboxPhase2DevWorkbenches.swift`, `ApplicationController.swift` |
| `TBX-P2-05` | `[x]` | 文档与归档 | **批量文件重命名** | 查找/正则替换、前后缀、自动补零序号、文件修改/今日日期、6 种大小写规范，左右对照实时预览与重名/非法字符冲突拦截；默认安全复制导出不改原件，显式原地重命名采用两阶段临时名并支持一键撤销 | `ToolboxPhase2Services.swift`, `ToolboxPhase23MediaFileWorkbenches.swift` |
| `TBX-P2-06` | `[x]` | 图像与媒体 | **图片 EXIF / GPS 检视与洗白** | `CGImageSource` 全量解析 GPS 坐标/机型/镜头/拍摄时间/软件标签，突出标注含 GPS 定位照片；洗白剥离 EXIF/GPS/TIFF/IPTC 同时自动按 EXIF 方向角（含 6 号竖拍）归一化像素方向，支持批量入织台或导出 | `ToolboxPhase2Services.swift`, `ToolboxPhase23MediaFileWorkbenches.swift` |

### Phase 3：轻量音视频与图标资产进阶（已完成）

| ID | 状态 | 工坊分类 | 工具名称 | 核心能力与原生实现 | 关联文件 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `TBX-P3-01` | `[x]` | 图像与媒体 | **轻量音视频转码 & 视频转 GIF** | 原生 `AVFoundation` + `ImageIO`：首尾起止裁剪、`.mov/.mp4` 压缩（H.264/HEVC 1080p/720p/Medium，可选移除音轨）、视频转循环 GIF（帧率/宽控，上限 240 帧防爆内存，支持入织台/导出）、提取 M4A 音频 | `ToolboxPhase3Services.swift`, `ToolboxPhase23MediaFileWorkbenches.swift` |
| `TBX-P3-02` | `[x]` | 视觉与识码 | **App 图标与多倍图切片** | 纯 Swift 无子进程封装原生二进制 `.icns`（`icp4`–`ic14`）+ `.appiconset/Contents.json`、`@1x/@2x/@3x` + `.imageset`、Web Favicon（含纯 Swift 多分辨率二进制 `favicon.ico` + `site.webmanifest` + HTML `<link>` 片段），可选正方形裁切/macOS 圆角蒙版及文件夹/ZIP/织台导出 | `ToolboxPhase3Services.swift`, `ToolboxPhase23MediaFileWorkbenches.swift` |

---

## 四、变更更新日志

| 日期 | 项 ID | 变更摘要 | 验证结果 |
| :--- | :--- | :--- | :--- |
| 2026-12-01 | — | 维护者确认工具范围与「形态 B（总览网格 → 全宽专注工作台）」重构方案，正式建档 21 项追踪台账并启动 Phase 1 | 文档落盘 |
| 2026-12-02 | `TBX-P1-00..12` | 完成 Phase 1 全部 13 项：形态 B 总览网格 + 全宽专注工作台 + 收藏/拼音搜索/灵犀直达（雾隐零泄露）+ 12 大原生离线工具引擎与 UI，消除 `ToolboxHubView → ClipboardStore` 跨插件耦合，补齐 160 条中英词条与 12 项单测 | 31 项工程门禁 0 违规；`xcodebuild test` **301 / 301**（0 警告）；`--smoke` **62 / 62**（空转 CPU `0.071%`）；15 张离屏视觉样图（浅/深/降低透明度 + 全部 12 工作台）目视复检通过；Universal Release SHA-256 `675c38fcf841aa0694bdf2d83fe0c3222894f20db45bd950b9da8b6c6deabcc8` |
| 2026-12-02 | `TBX-P2-01..06`, `TBX-P3-01..02` | 完成 Phase 2 与 Phase 3 全部 8 大原生离线工具（Text Diff / 时间戳 & Cron / 流式校验和 & CSPRNG / 正则实验室 / 批量重命名 / EXIF·GPS 洗白 / 轻音视频 MP4·GIF·M4A / 纯 Swift 二进制 `.icns`·`.ico`·`@1x–3x` 切片），工具箱扩充至 20 项完整工坊（21 / 21 全部交付）；补齐 151 条中英词条与 10 项全链路单测 | 31 项工程门禁 0 违规（170 Swift + 1,685 词条）；`xcodebuild test` **311 / 311**（0 警告）；`--smoke` **62 / 62**（空转 CPU `0.035%`）；11 张 Phase 2 & 3 离屏视觉样图（20 工具浅/深/降低透明度总览 + 8 个新工作台）目视复检通过；Universal Release SHA-256 `fb58b34f058d7cffe54fbe68b7e3e584a764a39f3135ec6abba28df015f046d8` |
