# 织枢 WeavePivot — 全仓中英术语表与用语一致性强制标准（Terminology Standard）

> **文档状态**：正式强制标准（V1.0） · **最后更新**：2026-12-15
> **上位权威**：[AGENTS.md](../../AGENTS.md) · [DECISIONS.md](../decisions/DECISIONS.md) · [EASTERN_TERMINOLOGY.md](EASTERN_TERMINOLOGY.md) · [TESTING_AND_L10N_STANDARD.md](../engineering/TESTING_AND_L10N_STANDARD.md)
> **双语真源**：`WeavePivot/Resources/*.xcstrings`（`Localizable` / `Plugins` / `Settings` / `Toolbox` / `Gallery` / `InfoPlist`）
> **自动化门禁**：[scripts/check-engineering-standards.py](../../scripts/check-engineering-standards.py)（`L10N-04` 直接读取本文档第 6 节的机检规则真源）与 `EngineeringStandardsComplianceTests`
>
> **核心原则**：在完整保留东方传统命名（[EASTERN_TERMINOLOGY.md](EASTERN_TERMINOLOGY.md)）的前提下，全应用遵循 **「一义一词、说人话、贴合 macOS 原生习惯」**，禁止同一含义在菜单、按钮、设置、提示与插件文案中混用多种近义表达。

---

## 1. 品牌与核心模块术语

东方意象出处与器物细节见配套辞典 [EASTERN_TERMINOLOGY.md](EASTERN_TERMINOLOGY.md)；本表锁定全界面必须统一的展示称谓：

| 语义概念 | 简体中文规范词 | 英文规范词 | 严禁混用的漂移词 | 使用边界 |
|---|---|---|---|---|
| 产品名 | **织枢** | WeavePivot | WP（对用户缩写） | 品牌全称「织枢 WeavePivot」，界面内简称「织枢」 |
| 顶边感知中枢 | **织岛** | Weave Island | 灵动岛、刘海岛 | 屏幕顶边交互中枢，内分枢台 / 货架 / 动态 |
| 悬垂快取索 | **金纬** | Golden Weft / Weft | 晾衣绳、结绳、玉弦、Clothesline | ADR-021 正式定名；窄位可用「金纬」/ `Weft` |
| 统一素材工作席 | **织台** | Weave Desk / Desk | 素材台、暂存台、工作台 | 主窗口素材承载与跨应用拖放席面 |
| 串行处理流转 | **织流** | Weave Flow / Flow | 工作流、Workflow | 统一所有标题、说明、日志与按钮；英文仅 `settings.capture.workflowSection`（截图后动作区）豁免 |
| 织流编辑器 | **织流工坊** | Flow Studio | 编排工坊、织流编排工坊、Workflow Studio | 主窗口/快捷动作进入的织流编辑工作区 |
| 织岛拖放执行槽 | **织岛拖放槽** | Island Drop Dock | 拖放槽位、织岛槽 | 固定于织岛的可拖入执行织流快捷槽（最多 3 个） |
| 场景切换预设 | **工作区预设 / 场景织席** | Workspace Profiles | — | 顶层栏目称「工作区预设」，设计/东方叙事域称「场景织席」 |
| 五大东方内置插件 | **月令 / 清音 / 玉笺 / 敛星 / 知微** | Yueling / Qingyin / Yujian / Lianxing / Zhiwei | 正在播放微件、日历微件 | 中文简称二字，英文保持简明音义并存 |

---

## 2. 东方特色功能与工艺专名

| 语义概念 | 简体中文规范词 | 英文规范词 | 严禁混用的漂移词 | 语义区分说明 |
|---|---|---|---|---|
| 全局可逆隐私隐匿 | **雾隐护盾**（窄位简称「**雾隐**」） | Mist Shield | 雾隐隐私遮罩、雾隐遮罩、隐私遮罩、迷雾护盾、隐私马赛克模式 | 与不可逆截图「安全马赛克」区分 |
| 桌面置顶悬浮贴屏 | **青玉贴屏** | Pin to Screen / Jade Pin | 悬浮贴屏、青玉贴屏置顶、置顶贴屏、屏幕贴图 | 动词动作或功能名统一称「青玉贴屏」 |
| 截图自动敏感脱敏 | **自动脱敏** | Smart Offline Redact / Auto-Redact | 一键脱敏 | 脱敏工艺四选一：安全马赛克 / 高斯模糊 / **墨玉遮条** / **玉痕无痕擦** |
| 脱敏实心遮挡工艺 | **墨玉遮条** | Obsidian Bar | 涂黑遮盖、Solid Redact | 对应图标 `JadeIconName.solidRedact` |
| 脱敏无痕消除工艺 | **玉痕无痕擦** | Seamless Erase | 玉痕无痕擦除 | 短名 5 字，不加尾部「除」字 |
| 文本密钥/PII 脱敏 | **雾隐洗稿** | Sanitize Secrets & PII | — | 工具箱文本隐私清洗工具专名 |
| 图片元数据清除 | **隐私洗白 / EXIF 洗白** | EXIF Scrub / Scrub EXIF | — | 清除 EXIF / GPS 元数据工艺 |
| 离线 OCR 识别 | **离线识字**（窄位「**识字**」） | Offline OCR / Extract Text (OCR) | 文字提取、提取文字、光学字符识别 | 强调 100% 本机 Vision 离线执行 |
| 本机大模型能力 | **端侧智能** | On-Device Intelligence | 端侧灵智 | 对应图标 `JadeIconName.aiSpark` |
| 深/浅双主题名 | **青玉·浅色 / 玄墨·深色** | Celadon Light / Obsidian Dark | 暗黑模式、暗色模式、纯黑主题 | 系统跟随态称「跟随系统 / System」 |

---

## 3. macOS 系统与界面构件规范词

严格对齐 macOS 简体中文 / 英文系统惯例，不在中文文案中夹杂生硬英文技术词：

| 概念 | 简体中文规范词 | 英文规范词 | 严禁混用 | 补充边界 |
|---|---|---|---|---|
| 顶部菜单条 | **菜单栏** | Menu Bar | 顶栏、系统栏 | 敛星管理的对象统一称「菜单栏图标」 |
| 桌面小部件 | **小组件** | Widget | 微件 | 涵盖织岛 Bento 小组件与各模块小组件 |
| 文件管理器 | **访达** | Finder | Finder（出现在中文文案中） | 中文文案统一写「在访达中显示」「访达」 |
| 磁盘目录（面向用户） | **文件夹** | Folder | 打开目录、目标目录、扫描目录、导出目录、系统目录、子目录 | 仅东方/功能专名「**目录守望**」「**守望目录**」保留「目录」 |
| 系统剪贴区 | **剪贴板** | Clipboard | 粘贴板、剪贴簿、pasteboard | 英文面向用户一律用 `clipboard`，不用 AppKit 内部词 `pasteboard` |
| 键盘组合键 | **快捷键** | Shortcut | 热键、hotkey / hot key | 遵循 Apple HIG |
| 应用配置页 | **设置** | Settings | 偏好设置、Preferences | 遵循 macOS 13+ 系统命名 |
| 扩展能力单元 | **插件** | Plugin | 外挂、加载项 | 内置插件与外部插件统称「插件」 |
| 系统权限名称 | **屏幕录制权限** / **辅助功能权限** | Screen Recording / Accessibility | 录屏权限、截屏权限、无障碍权限、辅助权限 | 与 macOS「系统设置 → 隐私与安全性」条目逐字对齐 |
| 轻提示反馈 | **提示** | Toast / Alert | Toast（出现在中文文案中） | 英文中 `Toast` 可保留；中文统一译为「提示」 |
| AI 编程助手 / 代理 | **智能体** / **AI 编程助手** | AI Agent / AI Coding Assistant | Agent（出现在中文文案中） | 中文界面禁止裸露英文 `Agent` |

---

## 4. 高频操作动词与状态词统一表

| 动作/状态 | 简体中文规范词 | 英文规范词 | 严禁混用 | 语义边界说明 |
|---|---|---|---|---|
| 固定条目（剪贴板/织台/金纬） | **固定 / 取消固定 / 已固定 / 未固定** | Pin / Unpin / Pinned / Unpinned | 置顶条目、取消置顶、已置顶、未置顶、置顶到 | 「置顶」仅保留用于 **窗口层级**（「窗口置顶」）与敛星 **星标置顶** |
| 剪贴板可复用文本 | **常用短语** | Snippets | 快捷短语、快捷片段、片段模板、文本片段 | 设置、主视图与空态统一使用「常用短语」 |
| 复制动作 | **复制**（按对象写「复制图片 / 复制路径 / 复制链接」） | Copy | 拷贝 | 遵循 macOS 简中通用动词「复制」 |
| 图像与折叠剪裁 | **裁剪** | Crop / Fold-Cut | 裁切 | 含区域裁剪、折叠裁剪、裁剪接缝 |
| 截图与录屏功能名 | **区域截图 / 窗口截图 / 滚动长图 / 区域录屏** | Region Capture / Window Capture / Scrolling Capture / Region Recording | 选区截图、截取区域、截屏区域、滚屏截图、滚动截屏、长截屏、录屏区域、屏幕录影、录影 | 保持四类采集模式命名齐整 |
| 拖拽操作 | **拖拽 / 拖放** | Drag / Drag & Drop | 拖曳 | 全仓统一简体规范词 |
| 移除 vs 删除 | **移除**（引用/列表项）/ **删除**（受管副本） | Remove / Delete | 删去 | 严格区分非破坏性「移除」与受管数据「删除」，绝不误导用户 |

---

## 5. 文案撰写与双语自检清单

1. **先查两表再落键**：新增或修改任何 `.xcstrings` 词条前，先核对本标准与 [EASTERN_TERMINOLOGY.md](EASTERN_TERMINOLOGY.md)；同时保持 `JadeIconName.displayName` 与 `Localizable.xcstrings` 一致。
2. **一义一词，克制次级文案**：遵循 UI 铁律，避免在清晰布局上堆砌解释性副标题；按钮用 2–4 字简明动宾短语。
3. **规则变更即刻生效**：若团队确立新的规范替代词，直接追加至下文第 6 节的 JSON 规则真源块，执行 `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py` 即可全仓自动拦截。
4. **豁免最小化**：仅当某个 key 属于明确的语义例外（如英文 `settings.capture.workflowSection`）时，才可在对应规则中声明精确的 `allowKeys` 白名单，严禁整表豁免。

---

## 6. 自动化机检规则真源（`L10N-04` Machine-Readable SSOT）

> 本节 JSON 块由 [scripts/check-engineering-standards.py](../../scripts/check-engineering-standards.py)（规则 `L10N-04`）与 `EngineeringStandardsComplianceTests` 在每次检查时直接解析，针对 `WeavePivot/Resources/*.xcstrings` 全量词条执行正则校验。**请勿破坏起止注释标记或 JSON 语法。**

<!-- L10N-04-RULES-START -->
```json
{
  "version": 1,
  "rules": [
    {
      "id": "zh-workflow-drift",
      "lang": "zh-Hans",
      "pattern": "工作流",
      "canonical": "织流",
      "reason": "统一产品概念为「织流」，不再与「工作流」混用"
    },
    {
      "id": "zh-flow-studio-drift",
      "lang": "zh-Hans",
      "pattern": "(?:织流编排工坊|(?<!织流)编排工坊)",
      "canonical": "织流工坊",
      "reason": "统一织流编辑器名称为「织流工坊」"
    },
    {
      "id": "zh-weft-deprecated",
      "lang": "zh-Hans",
      "pattern": "(?:晾衣绳|结绳|玉弦)",
      "canonical": "金纬",
      "reason": "ADR-021 已正式定名为「金纬」，禁用历史弃用词"
    },
    {
      "id": "zh-island-drift",
      "lang": "zh-Hans",
      "pattern": "(?:灵动岛|刘海岛)",
      "canonical": "织岛",
      "reason": "统一顶边交互中枢名称为「织岛」"
    },
    {
      "id": "zh-desk-drift",
      "lang": "zh-Hans",
      "pattern": "(?:素材台|暂存台|工作台)",
      "canonical": "织台",
      "reason": "统一素材承载工作席名称为「织台」"
    },
    {
      "id": "en-weft-deprecated",
      "lang": "en",
      "pattern": "\\b(?:clothesline|tendedero|jinwei|wuyin|baya)\\b",
      "ignoreCase": true,
      "canonical": "Golden Weft / Mist Shield",
      "reason": "禁止使用已弃用比喻或汉语拼音生硬音译"
    },
    {
      "id": "zh-mist-shield-drift",
      "lang": "zh-Hans",
      "pattern": "(?:雾隐隐私遮罩|隐私遮罩|雾隐遮罩|迷雾护盾|隐私马赛克模式)",
      "canonical": "雾隐护盾",
      "reason": "统一全局可逆隐私隐匿名称为「雾隐护盾」（窄位可简称「雾隐」）"
    },
    {
      "id": "zh-pin-screen-drift",
      "lang": "zh-Hans",
      "pattern": "(?:悬浮贴屏|青玉贴屏置顶|置顶贴屏|屏幕贴图)",
      "canonical": "青玉贴屏",
      "reason": "统一桌面悬浮置顶贴屏名称为「青玉贴屏」"
    },
    {
      "id": "zh-obsidian-bar-drift",
      "lang": "zh-Hans",
      "pattern": "涂黑遮盖",
      "canonical": "墨玉遮条",
      "reason": "统一脱敏实心遮挡工艺名为「墨玉遮条」"
    },
    {
      "id": "en-obsidian-bar-drift",
      "lang": "en",
      "pattern": "\\bSolid Redact\\b",
      "ignoreCase": true,
      "canonical": "Obsidian Bar",
      "reason": "统一脱敏实心遮挡英文工艺名为 Obsidian Bar"
    },
    {
      "id": "zh-seamless-erase-drift",
      "lang": "zh-Hans",
      "pattern": "玉痕无痕擦除",
      "canonical": "玉痕无痕擦",
      "reason": "统一无痕消除工艺短名为「玉痕无痕擦」"
    },
    {
      "id": "zh-on-device-ai-drift",
      "lang": "zh-Hans",
      "pattern": "端侧灵智",
      "canonical": "端侧智能",
      "reason": "统一本机大模型能力名称为「端侧智能」"
    },
    {
      "id": "zh-dark-mode-drift",
      "lang": "zh-Hans",
      "pattern": "(?:暗黑模式|暗色模式|纯黑主题)",
      "canonical": "玄墨·深色 / 深色",
      "reason": "统一深色外观命名为「玄墨·深色」或系统「深色」"
    },
    {
      "id": "zh-widget-drift",
      "lang": "zh-Hans",
      "pattern": "微件",
      "canonical": "小组件",
      "reason": "遵循 macOS 中文系统术语，统一使用「小组件」"
    },
    {
      "id": "zh-finder-drift",
      "lang": "zh-Hans",
      "pattern": "(?<![A-Za-z])Finder(?![A-Za-z])",
      "canonical": "访达",
      "reason": "中文界面统一使用 macOS 中文系统译名「访达」"
    },
    {
      "id": "zh-directory-ui-drift",
      "lang": "zh-Hans",
      "pattern": "(?:打开目录|目标目录|扫描目录|导出目录|系统目录|子目录)",
      "canonical": "文件夹",
      "reason": "面向用户的路径概念统一为「文件夹」（仅「目录守望 / 守望目录」保留专名）"
    },
    {
      "id": "zh-top-bar-drift",
      "lang": "zh-Hans",
      "pattern": "(?:顶栏|系统栏)",
      "canonical": "菜单栏",
      "reason": "macOS 顶部状态条统一称「菜单栏」"
    },
    {
      "id": "zh-pasteboard-drift",
      "lang": "zh-Hans",
      "pattern": "(?:粘贴板|剪贴簿)",
      "canonical": "剪贴板",
      "reason": "统一系统剪贴区译名为「剪贴板」"
    },
    {
      "id": "zh-hotkey-drift",
      "lang": "zh-Hans",
      "pattern": "热键",
      "canonical": "快捷键",
      "reason": "遵循 macOS HIG，统一键盘组合键译名为「快捷键」"
    },
    {
      "id": "zh-settings-drift",
      "lang": "zh-Hans",
      "pattern": "偏好设置",
      "canonical": "设置",
      "reason": "遵循 macOS 13+ 规范，统一称「设置」"
    },
    {
      "id": "zh-plugin-rename-drift",
      "lang": "zh-Hans",
      "pattern": "(?:外挂|加载项)",
      "canonical": "插件",
      "reason": "统一扩展能力单元译名为「插件」"
    },
    {
      "id": "zh-permission-screen-drift",
      "lang": "zh-Hans",
      "pattern": "(?:录屏权限|截屏权限)",
      "canonical": "屏幕录制权限",
      "reason": "与 macOS 系统设置条目名「屏幕录制权限」保持一致"
    },
    {
      "id": "zh-permission-a11y-drift",
      "lang": "zh-Hans",
      "pattern": "(?:无障碍权限|辅助权限)",
      "canonical": "辅助功能权限",
      "reason": "与 macOS 系统设置条目名「辅助功能权限」保持一致"
    },
    {
      "id": "zh-toast-word-drift",
      "lang": "zh-Hans",
      "pattern": "(?<![A-Za-z])Toast(?![A-Za-z])",
      "canonical": "提示",
      "reason": "中文界面禁止裸露英文技术术语 Toast"
    },
    {
      "id": "zh-agent-word-drift",
      "lang": "zh-Hans",
      "pattern": "(?<![A-Za-z])Agent(?![A-Za-z])",
      "canonical": "智能体 / AI 编程助手",
      "reason": "中文界面统一使用「智能体」，不裸露英文 Agent"
    },
    {
      "id": "zh-pin-verb-drift",
      "lang": "zh-Hans",
      "pattern": "(?:取消置顶|未置顶|已置顶|置顶条目|置顶到)",
      "canonical": "固定 / 取消固定 / 已固定 / 未固定",
      "reason": "条目固定统一使用「固定」；「置顶」仅保留用于窗口层级与敛星「星标置顶」"
    },
    {
      "id": "zh-snippet-drift",
      "lang": "zh-Hans",
      "pattern": "(?:快捷短语|快捷片段|片段模板|文本片段)",
      "canonical": "常用短语",
      "reason": "剪贴板可复用文本统一称「常用短语」"
    },
    {
      "id": "zh-crop-drift",
      "lang": "zh-Hans",
      "pattern": "裁切",
      "canonical": "裁剪",
      "reason": "图像与折叠剪裁统一使用「裁剪」"
    },
    {
      "id": "zh-copy-kaobei-drift",
      "lang": "zh-Hans",
      "pattern": "拷贝",
      "canonical": "复制",
      "reason": "遵循 macOS 简体中文界面惯例，统一使用「复制」"
    },
    {
      "id": "zh-redact-action-drift",
      "lang": "zh-Hans",
      "pattern": "一键脱敏",
      "canonical": "自动脱敏",
      "reason": "统一截图敏感信息自动遮蔽入口名为「自动脱敏」"
    },
    {
      "id": "zh-capture-names-drift",
      "lang": "zh-Hans",
      "pattern": "(?:选区截图|截取区域|截屏区域|滚屏截图|滚动截屏|长截屏|录屏区域|屏幕录影|录影)",
      "canonical": "区域截图 / 滚动长图 / 区域录屏",
      "reason": "统一四大屏幕采集模式标准名称"
    },
    {
      "id": "zh-ocr-drift",
      "lang": "zh-Hans",
      "pattern": "(?:文字提取|提取文字|光学字符识别)",
      "canonical": "离线识字 / 识字",
      "reason": "统一本机 Vision 文本识别名称为「离线识字」"
    },
    {
      "id": "en-pasteboard-drift",
      "lang": "en",
      "pattern": "\\bpasteboard\\b",
      "ignoreCase": true,
      "canonical": "clipboard",
      "reason": "面向用户的英文文案统一使用 clipboard，不用 AppKit 内部术语 pasteboard"
    },
    {
      "id": "en-hotkey-drift",
      "lang": "en",
      "pattern": "\\bhot\\s*keys?\\b",
      "ignoreCase": true,
      "canonical": "shortcut(s)",
      "reason": "遵循 macOS HIG，英文统一使用 shortcut"
    },
    {
      "id": "en-preferences-drift",
      "lang": "en",
      "pattern": "\\bPreferences\\b",
      "canonical": "Settings",
      "reason": "遵循 macOS 13+ HIG，英文统一使用 Settings"
    },
    {
      "id": "en-flow-drift",
      "lang": "en",
      "pattern": "\\b(?:Workflow Studio|workflows?)\\b",
      "ignoreCase": true,
      "canonical": "Flow / Flow Studio",
      "reason": "英文统一使用 Flow / Flow Studio 对应「织流 / 织流工坊」",
      "allowKeys": [
        "settings.capture.workflowSection"
      ]
    }
  ]
}
```
<!-- L10N-04-RULES-END -->
