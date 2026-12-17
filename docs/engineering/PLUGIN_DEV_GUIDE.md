# 织枢 WeavePivot — 插件开发规范与 `.weaveplugin` 契约指南（V1）

> **权威依据**：[ADR-016](../decisions/DECISIONS.md)、[ADR-022](../decisions/DECISIONS.md)、[PLUGIN_ARCHITECTURE.md](PLUGIN_ARCHITECTURE.md)
> **完整开发手册**：面向外部与内置开发者的端到端教程、全部 16 大扩展点、11 项 Broker、`JadeDeclarativeNode` JSON 规范、JSC / Swift / ExtensionKit 完整代码范例与排错指南，请参阅 **[《织枢插件完全开发手册》](PLUGIN_COMPLETE_DEVELOPER_HANDBOOK.md)**。
> **目标**：确保所有内置原生插件与未来的外部社区扩展（`ExtensionKit` / `JavaScriptCore`）运行在**同一套 `WeavePluginKit` 契约**之上，统一快捷键注册、双层权限审计、液态青玉声明式设置 UI 以及离线优先的市场安全规范。

---

## 1. `.weaveplugin` 目录包规范

外部扩展统一采用单目录包格式（后缀 `.weaveplugin`，严禁符号链接越界）：

```text
MyPlugin.weaveplugin/
├── manifest.json            # 必填：PluginManifest V2 静态清单（上限 256 KB）
├── contributions.json       # 可选：静态贡献声明（侧栏/工具箱/织流/织台/菜单栏/深链/搜索等，供激活前渲染）
├── Localizable.xcstrings    # 推荐：插件隔离简中 + 英文双语词条（由 PluginLocalizer 优先解析）
├── icon-template.pdf        # 可选：固定到 macOS 菜单栏时的单色模板图标
├── index.js                 # tier == "jscScript" 时必填（独立 JSVirtualMachine 离线沙箱）
└── MyExtension.appex/       # tier == "extensionKit" 时必填（EXExtensionPointIdentifier: com.willxue.pw.weavepivot.extension）
```

> 可在「设置 → 插件 → 本地 `.weaveplugin` 包离线检验」中离线校验任意目录包，零代码执行即可获得完整的清单、版本兼容性与能力越权审计报告。

---

## 2. `manifest.json` V2 字段规范

```json
{
  "id": "com.example.text-formatter",
  "displayNameKey": "plugin.formatter.title",
  "summaryKey": "plugin.formatter.summary",
  "iconName": "text",
  "author": "Your Name",
  "category": "utilities",
  "license": "MIT",
  "version": "1.0.0",
  "minKernelVersion": "0.1.0",
  "minMacOSVersion": "26.0.0",
  "tier": "jscScript",
  "trustLevel": "localDeveloper",
  "requiredCapabilities": ["localProcessStatus"],
  "optionalCapabilities": [],
  "activationEvents": ["onCommand:com.example.text-formatter.run"],
  "canDisable": true
}
```

### 硬性校验规则（`PluginPackageValidator`）
1. `id` 必须为合法反向域名（至少两段，仅允许字母、数字、`.`、`-`、`_`）。
2. 外部包**严禁声明 `tier: "builtInCore"`**。
3. `version` / `minKernelVersion` / `minMacOSVersion` 必须为合法三段语义版本号（`major.minor.patch`）。
4. `requiredCapabilities` 与 `optionalCapabilities` 必须在对应 `tier` 允许白名单内，默认**零网络能力（ADR-006）**。
5. 包目录、`manifest.json` 与入口文件严禁为符号链接。

---

## 3. 三元注册契约（快捷键 / 权限 / 设置）

### 3.1 快捷键注册（`ShortcutContributing`）
- Action ID 必须使用**命名空间格式**（`<pluginID>.<actionName>`，如 `com.example.formatter.clean`）。
- **防劫持铁律**：非内置插件的 `defaultKeyCode` / `defaultModifiersRawValue` 推荐设为 `nil`；即便提供建议键位，若与系统保留键或已有快捷键冲突，宿主自动降级为「未设置」，绝不抢占用户键位。
- 插件停用时，宿主 `GlobalShortcutManager` 立即反注册对应系统热键并释放占用（`0.0% CPU`）。

### 3.2 双层权限注册（`PluginCapability` × `OSPermissionKind`）
- **必需能力（`requiredCapabilities`）**：插件激活前提，任一能力被层级策略拒绝则阻断激活。
- **可选能力（`optionalCapabilities`）**：仅当用户开启特定功能（如直贴、系统截图目录监听）时触发，不开启绝不弹系统索权框。
- **系统 TCC 映射**：能力声明自动映射至「设置 → 权限与隐私」信任中心（`pasteboardObserve` → 剪贴板读取、`accessibilityEventPost` → 辅助功能、`screenCapture` → 屏幕录制、`externalFileBookmark` → 文件夹访问、`calendarRead` → 日历、`mediaAutomation` → 自动化）。

### 3.3 双轨设置注册（`SettingsContributing`）
- **轨道 A（声明式 `PluginSettingsSchema`，所有外部扩展强制）**：
  - 支持控件：`.toggle`、`.segmented`、`.dropdown`、`.text`、`.permissionLink`。
  - 宿主使用 100% 原生液态青玉（Jade）组件自动渲染，自动获得中英双语、无障碍、降低透明度与减少动态效果适配。
  - 配置隔离存储在 `~/Library/Application Support/WeavePivot/Preferences/Plugins/<pluginID>.json`（`0o600` 原子写），卸载时可安全清除且永不触碰外部用户原文件。
- **轨道 B（`.builtInCustom`）**：仅限官方内置核心插件（如剪贴板正则沙盒、应用选择器），必须 100% 遵守 [JADE_UI_STANDARD.md](../design/JADE_UI_STANDARD.md)（自定义组件、表面层级、控件限宽与 `scripts/check-jade-ui-standard.py` 机检门禁）。
- 每个插件设置页均由宿主在页尾显示「固定到菜单栏」和「系统权限」。系统权限从清单推导，打开页面只查询状态。没有系统权限时显示「无需系统权限」。
- 只有支持固定的插件会显示可操作的开关，默认关闭。支持固定但没有自定义配置项的插件会获得宿主管理的设置页，可省略 `settings`。

### 3.4 固定到 macOS 菜单栏（`MenuBarContributing`）

第三方插件在 `contributions.json` 中设置 `supportsMenuBarPin: true`，并在 `menuBarItems` 中提供静态命令。旧包省略该字段时按 `false` 处理。每条命令的 `pluginID` 必须与 `manifest.json` 的 `id` 一致。使用稳定的命令 `id` 和双语 `titleKey`。

织枢在用户打开开关后为该插件创建一枚原生菜单栏图标，并保存用户选择。显示图标与菜单时读取静态声明。用户点选可用命令时才按需激活插件，再调用现有的 `executeMenuBarItem`。插件包可附带一页单色 `icon-template.pdf`，上限 256 KiB。图标缺失或无效时使用织枢提供的模板。固定图标无需额外系统权限。 [完整示例](PLUGIN_COMPLETE_DEVELOPER_HANDBOOK.md#固定到-macos-菜单栏)

---

## 4. 离线优先插件市场、完整联动机制与治理预算

- **零静默后台联网（ADR-006）**：市场索引仅在用户显式点击浏览/刷新时拉取，安装与升级前必须通过 `PluginCapabilityDiff` 能力变更透明审查卡二次确认。
- **全舞台联动契约（`WeavePluginKit`）**：
  - **能力门禁服务句柄（`PluginContextServices`）**：按清单声明的能力注入 `assets`、`settings`（含 `changes()` 流）、`tasks`（含标题与完成反馈策略）、`permissions`、`pasteboard`、`feedback`、`wings`、`pinning`、`dataDirectory`（`O_NOFOLLOW`）、`eventBus`（`KernelEvent`）与脱敏 `logger`。
  - **可执行贡献点**：`FlowStepExecuting`（接入织流编排器与动态参数面板）、`DeskContextExecuting`（织台右键/批量菜单）、`HubDeclarativeViewProviding`（主窗口动态侧栏页，宿主以 `JadeDeclarativeViewRenderer` 渲染）、`WorkspaceSearchContributing`（右上角 `⌘K`/`⌘F` 跨插件联合搜索）、`ToolboxToolContributing`（工具箱微工具卡片与专注工作台）、`AssetTransformContributing`（金纬悬带右键微变换）、`ContextSuggestionContributing`（统一灵犀上下文梭）、`MenuBarContributing`（动态状态栏菜单）、`ClipboardPolicyContributing`（只读隐私过滤规则）、`DiagnosticContributing`（脱敏诊断指标）、`DeepLinkContributing`（`weavepivot://plugin/<id>/<action>` 与 `AppIntents` 快捷指令，受雾隐护盾与安全模式拦截）。
- **零开销停用与按需激活（ADR-016）**：停用状态必须保持 `0` 定时器、`0` 观察器、`0` 系统热键；支持 `activateLaunchPlugins()` + `activateForEvent(_:)` 懒激活及 `deactivateIdlePlugins(idleThreshold:)` 空闲回收。
- **故障熔断、隔离与安全模式**：激活超时熔断、单插件连续 3 次启动失败自动进入 `.quarantined` 隔离名单（可在「设置 → 插件」人工解除），按住 `⌥`（或 `--safe-mode`）启动进入安全模式，仅加载内核与不可停用底座。

---

## 5. 织岛插件多尺寸微件契约（`ADR-025` Step 3 + WidgetKit 风格多族适配）

外部 `.weaveplugin`（`jscScript` 与 `extensionKit`）均可通过 `contributions.json` 声明 `islandWidgets` 正式接入织岛枢台 `4 × 2` Bento 网格、编辑态织岛下方双层插件微件画廊、顶翼独立插件舱室（上限 4 枚）与可选静默双翼/卫星玉珠实况，无需任何 AppKit/SwiftUI 代码。

> **无标题栏卡片原则（Chromeless Tiles）**：织岛 Bento 微件卡片默认**不再绘制外框图标与微件名称栏**（`displayNameKey` 与 `iconName` 仅用于辅助功能、下方画廊卡片标注与设置列表），让微件内容本身按尺寸族自适应排布并填满卡片空间。

```json
{
  "islandWidgets": [
    {
      "id": "com.example.pomodoro.timer",
      "displayNameKey": "pomodoro.widget.title",
      "iconName": "clock",
      "supportedSizes": ["small1x1", "wide2x1", "tall1x2", "canvas2x2"],
      "defaultSize": "wide2x1",
      "familySpecs": {
        "small1x1": { "summaryKey": "pomodoro.family.small", "supportsPreview": true },
        "wide2x1": { "summaryKey": "pomodoro.family.wide", "supportsPreview": true },
        "tall1x2": { "summaryKey": "pomodoro.family.tall", "supportsPreview": true },
        "canvas2x2": { "summaryKey": "pomodoro.family.canvas", "supportsPreview": true }
      },
      "placement": "both",
      "supportsDormantLiveWing": true,
      "preferredCompartmentWidth": 468,
      "preferredCompartmentHeight": 208
    }
  ]
}
```

### 四尺寸族参考画布（对标 Apple WidgetKit Family）
- `small1x1`（`1×1`，约 `148 × 96 pt`）：单焦点核心指标/状态（推荐 1 个 `metric` 节点或 1 个紧凑动作簇）。
- `wide2x1`（`2×1`，约 `308 × 96 pt`）：双栏横排（左主指标/封面 + 右操作或 2 条精选摘要）。
- `tall1x2`（`1×2`，约 `156 × 200 pt`）：纵向信息流（顶部指标 + `divider` + 3–4 行清单 + 底部动作）。
- `canvas2x2`（`2×2`，约 `316 × 200 pt`）：完整操作画布（头区概览 + `grid(columns: 2)` 或完整控制/输入区）。

### JSC 导出方法 / ExtensionKit XPC 命令
- **`renderIslandWidget(widgetID, size, isCompartment, fieldValues, context)`**：返回 `JadeDeclarativeViewSnapshot` JSON；
  - `size` 取值 `"small1x1" | "wide2x1" | "tall1x2" | "canvas2x2"`；
  - `context`（第 5 参，旧 2–4 参插件完全向后兼容）：`{ "family": size, "mode": "live" | "preview", "isCompartment": boolean, "fieldValues": { ... } }`；当 `context.mode === "preview"`（织岛下方编辑画廊渲染尺寸缩略图）时，推荐在无数据、未授权或离线状态下返回**代表性示例快照**，保证用户切换 `1×1 / 2×1 / 1×2 / 2×2` 时所见即所得且零联网开销。
- **`handleIslandWidgetAction(actionID, widgetID, size, isCompartment, fieldValues)`**：处理按钮点击、开关切换（`toggle:<fieldID>`）与输入框回车提交（`submit:<fieldID>`），返回更新后的 `JadeDeclarativeViewSnapshot` JSON 或 `null`。
- **`islandLiveWingSnapshot(widgetID)`**（可选，需 `supportsDormantLiveWing: true`）：返回 `IslandWidgetLiveWingSnapshot` JSON 或 `null`。

### 声明式布局节点（推荐用于多尺寸微件）
除 `card`、`hstack`、`vstack`、`text`、`badge`、`keyValue`、`actionButton`、`textField`、`toggle`、`divider`、`progress` 外，微件新增 3 类布局原语：
- **`metric`**：`{ "metric": { "id": "...", "value": "22.5°C", "label": "Shanghai", "detail": "Clear", "iconName": "sunHorizon", "tone": "jade" } }` — 紧凑大字指标块，适配 `1×1` / `1×2` 主视觉。
- **`grid`**：`{ "grid": { "id": "...", "columns": 2, "spacing": 6, "children": [...] } }` — 固定多列网格（自动钳制 `1...4` 列），适配 `2×1` / `2×2` 动作或参数矩阵。
- **`spacer`**：`{ "spacer": { "id": "..." } }` — 弹性留白，配合 `hstack` / `vstack` 做两端对齐。

### 安全与性能护栏
1. **防伪造约束**：外部包 `islandWidgets[].id` 严禁以保留前缀 `"builtin."` 开头；宿主自动将 `pluginID` 重写为清单真实 `manifest.id`，`familySpecs` 仅保留声明于 `supportedSizes` 中的键，独立舱宽高钳制在 `380...580 × 124...252 pt`。
2. **双翼优先级限幅**：外部微件的静默双翼 `priority` 由内核钳制在 `0...19`，绝不抢占高优内建任务/剪贴板队列或日程临近提醒（`25`），且在雾隐护盾开启时自动隐藏。
3. **零轮询与多语言隔离**：严禁在插件脚本中做后台轮询；`mode == "preview"` 严禁触发 `weave.fetch`；所有展示文案均通过插件自身 `Localizable.xcstrings`（`PluginLocalizer`）优先解析。
