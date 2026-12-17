# 织枢 WeavePivot — 插件完全开发手册（Complete Plugin Developer Handbook）

> **适用版本**：WeavePivot `v1.0+` · `macOS 26.0+` · `Swift 6`
> **权威依据**：[DECISIONS.md（ADR-016 / ADR-022）](../decisions/DECISIONS.md) · [PLUGIN_ARCHITECTURE.md](PLUGIN_ARCHITECTURE.md) · [JADE_UI_STANDARD.md](../design/JADE_UI_STANDARD.md) · [SWIFT_BACKEND_STANDARD.md](SWIFT_BACKEND_STANDARD.md)
> **目标读者**：希望为织枢开发扩展的第三方/社区开发者（`JavaScriptCore` / `ExtensionKit`），以及维护或新增原生内置模块的 Swift 工程师。

---

## 目录

1. [架构全景与三大插件形态](#1-架构全景与三大插件形态)
2. [10 分钟快速上手：从零构建可安装的 `.weaveplugin`（JavaScriptCore）](#2-10-分钟快速上手从零构建可安装的-weavepluginjavascriptcore)
3. [`manifest.json` V2 与能力安全模型（`CapabilityGate` × macOS TCC）](#3-manifestjson-v2-与能力安全模型capabilitygate--macos-tcc)
4. [16 大可执行贡献点全景参考](#4-16-大可执行贡献点全景参考)
5. [11 项能力门控宿主服务（`PluginContextServices`）与事件总线](#5-11-项能力门控宿主服务plugincontextservices与事件总线)
6. [声明式液态青玉 UI 规范（`JadeDeclarativeViewSnapshot`）](#6-声明式液态青玉-ui-规范jadedeclarativeviewsnapshot)
7. [路线 A：`JavaScriptCore` 离线脚本插件完整 API](#7-路线-ajavascriptcore-离线脚本插件完整-api)
8. [路线 B：原生 Swift 内置插件开发规范与组合根接入](#8-路线-b原生-swift-内置插件开发规范与组合根接入)
9. [路线 C：`ExtensionKit` 跨进程 `.appex` 插件骨架与 XPC 协议](#9-路线-cextensionkit-跨进程-appex-插件骨架与-xpc-协议)
10. [系统外部入口：`weavepivot://` 深链与 macOS `AppIntents` 快捷指令](#10-系统外部入口weavepivot-深链与-macos-appintents-快捷指令)
11. [生命周期治理、熔断隔离、安全模式与性能预算](#11-生命周期治理熔断隔离安全模式与性能预算)
12. [测试、49 条全栈门禁与高频踩坑速查](#12-测试49-条全栈门禁与高频踩坑速查)

---

## 1. 架构全景与三大插件形态

织枢采用**微内核 + 能力门控插件化架构（ADR-016 / ADR-022）**。无论内置模块还是外部扩展，都通过同一套纯 `Foundation` 契约层 `WeavePluginKit` 注册到内核 `actor PluginRegistry`，并按统一契约联动**织岛（Island）→ 织台（Desk）→ 织流（Flow）→ 金纬悬带（Weft）→ 工具箱（Toolbox）→ 全局搜索（`⌘K`/`⌘F`）→ 设置中心 → 菜单栏 → `weavepivot://` 与快捷指令**。

```mermaid
flowchart LR
    subgraph Entry["系统与宿主入口"]
        Island["织岛 Island<br/>双翼 / 拖入 / 命令"]
        Hub["主窗口 Hub<br/>侧栏 / 织台 / 织流 / 工具箱 / ⌘K 搜索"]
        Weft["金纬悬带 Weft<br/>右键微变换"]
        OS["外部入口<br/>菜单栏 / 全局热键 / weavepivot:// / AppIntents"]
    end

    subgraph Kernel["WeaveKernel 微内核"]
        Reg["actor PluginRegistry<br/>懒激活 / 超时 / 3次熔断 / 安全模式"]
        Gate["CapabilityGate<br/>分级白名单 + 升级 Diff 强确认"]
        Bus["KernelEventBus<br/>强类型 AsyncStream"]
        Store["PluginDataStore &<br/>PluginSettingsStore & PluginLocalizer"]
    end

    subgraph Runtimes["三层插件执行分级"]
        T1["builtInCore<br/>Swift 6 原生内置插件"]
        T2["extensionKit<br/>独立进程 .appex + JSON XPC"]
        T3["jscScript<br/>独立 JSVirtualMachine 离线沙箱"]
    end

    Entry --> Reg
    Reg <--> Gate
    Reg <--> Bus
    Reg <--> Store
    Reg --> T1
    Reg --> T2
    Reg --> T3
```

### 三层插件执行分级（`PluginTier`）

| 分级 (`tier`) | 运行方式 | 适用场景 | UI 渲染方式 | 安全隔离边界 |
| --- | --- | --- | --- | --- |
| **`jscScript`** | 独立 `JSVirtualMachine` + 串行 `JSCScriptSandboxActor`（纯离线，无 Node / 无 WebView） | 文本处理、格式转换、织流步骤、工具箱微工具、快速社区扩展 | 100% 声明式液态青玉（`JadeDeclarativeViewSnapshot`） | 仅可访问 `weave` 桥接句柄，无文件系统/网络 API，单脚本上限 `1 MB` |
| **`extensionKit`** | macOS `ExtensionFoundation` 独立 OS 进程（`.appex` + JSON-over-XPC） | 重计算、原生框架调用、独立崩溃隔离的第三方签名扩展 | 声明式青玉视图或 `EXHostViewController` 远程宿主场景 | 操作系统级进程沙盒；子进程崩溃仅标记 `.interrupted`，宿主零受影响 |
| **`builtInCore`** | 进程内原生 Swift 6（仅官方核心包可用，外部 `.weaveplugin` 严禁声明） | 织台、剪贴板、截图、织流、工具箱、速记、月令、清音、敛星、知微 10 大官方内置模块 | 原生液态青玉 SwiftUI 组件（须通过 49 条门禁） | 编译期 16 模块 DAG + `CapabilityGate` + `BKD-03` 零跨插件耦合机检 |

### 5 枚官方内置插件参考实现

学习原生 Swift 插件接入时，可直接对照仓库内已完成全量升级的 5 枚官方内置插件：

| 插件 ID | 源码路径 | 核心示范能力 |
| --- | --- | --- |
| `builtin.desk` | `WeavePivot/Plugins/DeskPlugin/DeskPlugin.swift` | `IslandDropHandling`、`SettingsContributing` + `PluginSettingsObserving`、合并文本 Broker、`KernelEventBus` |
| `builtin.clipboard` | `WeavePivot/Plugins/ClipboardPlugin/ClipboardPlugin.swift` | `ShortcutExecuting`、中文拼音 `WorkspaceSearchContributing`、雾隐护盾零泄露、织台→顺贴队列/短语 |
| `builtin.capture` | `WeavePivot/Plugins/CapturePlugin/CapturePlugin.swift` | 13 项声明式设置自订阅、`FlowStepExecuting`、织纬 OCR / 智能打码、`.permissionLink` 权限联动 |
| `builtin.flow` | `WeavePivot/Plugins/FlowPlugin/FlowPlugin.swift` | `MenuBarContributing`（雾隐自动隐藏）、`ContextSuggestionContributing`、串行工作流深链运行 |
| `builtin.archiveConvert` | `WeavePivot/Plugins/ArchiveConvertPlugin/ArchiveConvertPlugin.swift` | 6 个全新可组合 `FlowStepExecuting`（直通 Flow Studio `+ 添加步骤`）、7 项织纬变换、20 工具联邦搜索 |

---

## 2. 10 分钟快速上手：从零构建可安装的 `.weaveplugin`（JavaScriptCore）

无需安装 Xcode 或 Node.js，仅用任意文本编辑器即可创建一个标准 `.weaveplugin` 目录包，并在织枢「**设置 → 插件 → 安装本地 `.weaveplugin` 包**」中离线审包、一键安装、即时使用。

### 2.1 标准目录结构

```text
JadeWordStats.weaveplugin/
├── manifest.json            # 必填：插件元数据、版本与能力声明（≤ 256 KB）
├── contributions.json       # 必填（如需联动界面）：静态声明所有扩展点，供激活前安全渲染
├── Localizable.xcstrings    # 推荐：隔离中英双语词条，由 PluginLocalizer 优先解析
├── icon-template.pdf        # 可选：固定到 macOS 菜单栏时的单色矢量模板图标
└── index.js                 # tier == "jscScript" 时必填（≤ 1 MB，UTF-8）
```

> **安全铁律**：包目录本身以及内部 `manifest.json`、`contributions.json`、`index.js`、`.appex` **严禁为符号链接（symlink）**，否则离线检验阶段会直接以 `symlinkRejected` 拒绝安装。

### 2.2 `manifest.json`

```json
{
  "id": "com.community.wordstats",
  "displayNameKey": "ws.title",
  "summaryKey": "ws.summary",
  "iconName": "text",
  "author": "Community Dev",
  "category": "utilities",
  "license": "MIT",
  "version": "1.0.0",
  "minKernelVersion": "0.1.0",
  "minMacOSVersion": "26.0.0",
  "tier": "jscScript",
  "trustLevel": "localDeveloper",
  "requiredCapabilities": ["localProcessStatus"],
  "optionalCapabilities": [],
  "activationEvents": ["onLaunch"],
  "canDisable": true
}
```

### 2.3 `contributions.json`

只声明你实际用到的贡献点；内核通过 `DynamicContributionDeclaring` 严格按此文件放行入口，未声明的贡献点绝不会出现在宿主界面中。

```json
{
  "sidebarItem": {
    "id": "ws.hub",
    "titleKey": "ws.title",
    "iconName": "text",
    "order": 91
  },
  "flowSteps": [
    {
      "id": "ws.addHeader",
      "titleKey": "ws.flow.addHeader",
      "inputTypeIdentifiers": ["public.utf8-plain-text"],
      "outputTypeIdentifiers": ["public.utf8-plain-text"],
      "iconName": "textClean",
      "parameters": [
        {
          "id": "prefix",
          "titleKey": "ws.param.prefix",
          "control": {
            "text": {
              "placeholderKey": "ws.param.prefixPlaceholder",
              "defaultValue": "[NOTE] ",
              "monospaced": true
            }
          }
        }
      ]
    }
  ],
  "assetTransforms": [
    {
      "id": "ws.upper",
      "pluginID": "com.community.wordstats",
      "titleKey": "ws.transform.upper",
      "iconName": "text",
      "supportedKinds": ["text"],
      "supportedTypeIdentifiers": []
    }
  ],
  "settings": {
    "pluginID": "com.community.wordstats",
    "titleKey": "ws.title",
    "iconName": "text",
    "order": 91,
    "presentation": {
      "declarative": {
        "_0": {
          "schemaVersion": 1,
          "sections": [
            {
              "id": "ws.general",
              "titleKey": "ws.settings.section",
              "fields": [
                {
                  "id": "countSpaces",
                  "titleKey": "ws.settings.countSpaces",
                  "control": { "toggle": { "defaultValue": false } }
                }
              ]
            }
          ]
        }
      }
    }
  },
  "deepLinkActions": ["stats"],
  "mistSafeDeepLinkActions": [],
  "supportsWorkspaceSearch": true,
  "supportsDiagnostics": true
}
```

### 2.4 `Localizable.xcstrings`

```json
{
  "sourceLanguage": "zh-Hans",
  "version": "1.0",
  "strings": {
    "ws.title": {
      "localizations": {
        "zh-Hans": { "stringUnit": { "state": "translated", "value": "青玉字数工坊" } },
        "en": { "stringUnit": { "state": "translated", "value": "Jade Word Stats" } }
      }
    },
    "ws.summary": {
      "localizations": {
        "zh-Hans": { "stringUnit": { "state": "translated", "value": "离线字数统计、织流前缀步骤与织纬大写变换" } },
        "en": { "stringUnit": { "state": "translated", "value": "Offline word stats, Flow prefix step, and Weft uppercase transform" } }
      }
    },
    "ws.flow.addHeader": {
      "localizations": {
        "zh-Hans": { "stringUnit": { "state": "translated", "value": "追加自定义前缀" } },
        "en": { "stringUnit": { "state": "translated", "value": "Prepend Custom Prefix" } }
      }
    },
    "ws.param.prefix": {
      "localizations": {
        "zh-Hans": { "stringUnit": { "state": "translated", "value": "前缀文本" } },
        "en": { "stringUnit": { "state": "translated", "value": "Prefix Text" } }
      }
    },
    "ws.param.prefixPlaceholder": {
      "localizations": {
        "zh-Hans": { "stringUnit": { "state": "translated", "value": "例如：[NOTE] " } },
        "en": { "stringUnit": { "state": "translated", "value": "e.g. [NOTE] " } }
      }
    },
    "ws.transform.upper": {
      "localizations": {
        "zh-Hans": { "stringUnit": { "state": "translated", "value": "转为全大写" } },
        "en": { "stringUnit": { "state": "translated", "value": "Convert to UPPERCASE" } }
      }
    },
    "ws.settings.section": {
      "localizations": {
        "zh-Hans": { "stringUnit": { "state": "translated", "value": "统计偏好" } },
        "en": { "stringUnit": { "state": "translated", "value": "Counting Preferences" } }
      }
    },
    "ws.settings.countSpaces": {
      "localizations": {
        "zh-Hans": { "stringUnit": { "state": "translated", "value": "字符数包含空格" } },
        "en": { "stringUnit": { "state": "translated", "value": "Include Spaces in Character Count" } }
      }
    }
  }
}
```

### 2.5 `index.js`

```javascript
module.exports = {
  activate() {
    weave.log("info", "Jade Word Stats activated");
  },

  deactivate() {
    weave.withdrawWings();
  },

  onSettingChanged(key, value) {
    weave.log("info", "setting changed: " + key + "=" + String(value));
  },

  renderHubView(searchQuery, fields) {
    const sample = (fields && fields.draft) ? String(fields.draft) : "";
    const countSpaces = Boolean(weave.settingGet("countSpaces"));
    const chars = countSpaces ? sample.length : sample.replace(/\s+/g, "").length;
    const words = sample.trim() ? sample.trim().split(/\s+/).length : 0;

    return {
      title: "ws.title",
      subtitle: "ws.summary",
      iconName: "text",
      revision: 1,
      nodes: [
        {
          card: {
            id: "card.input",
            title: "ws.title",
            iconName: "text",
            children: [
              {
                textInput: {
                  id: "in.draft",
                  fieldID: "draft",
                  placeholder: "Enter text to inspect...",
                  value: sample,
                  monospaced: false
                }
              },
              {
                hstack: {
                  id: "row.metrics",
                  spacing: 8,
                  children: [
                    { badge: { id: "b.words", title: "Words: " + words, tone: "jade" } },
                    { badge: { id: "b.chars", title: "Chars: " + chars, tone: "blue" } }
                  ]
                }
              },
              {
                actionButton: {
                  id: "btn.analyze",
                  title: "Refresh Stats",
                  iconName: "check",
                  actionID: "refresh",
                  emphasis: "primary"
                }
              }
            ]
          }
        }
      ]
    };
  },

  handleHubAction(actionID, fields) {
    if (actionID === "refresh") {
      weave.toast("Stats updated", "success");
    }
    return this.renderHubView("", fields);
  },

  executeFlowStep(stepID, inputs, params) {
    if (stepID !== "ws.addHeader") return inputs;
    const prefix = (params && params.prefix) ? String(params.prefix) : "[NOTE] ";
    return inputs.map((item) => ({
      kind: "text",
      text: prefix + (item.text || ""),
      stem: item.stem || "output",
      fileExtension: "txt"
    }));
  },

  applyAssetTransform(transformID, text) {
    if (transformID === "ws.upper") {
      return String(text || "").toUpperCase();
    }
    return String(text || "");
  },

  searchWorkspace(query) {
    if (!query || !"word stats 字数".includes(query.toLowerCase())) return [];
    return [
      {
        id: "ws.hit.open",
        pluginID: "com.community.wordstats",
        title: "Jade Word Stats",
        subtitle: "Open word statistics workbench",
        iconName: "text",
        categoryLabel: "Plugin",
        score: 0.86
      }
    ];
  },

  handleDeepLink(action, params) {
    if (action === "stats") {
      const text = (params && params.text) ? String(params.text) : "";
      return { succeeded: true, message: "chars=" + text.length };
    }
    return { succeeded: false, message: "unsupported" };
  },

  diagnosticMetrics() {
    return { engine: "jsc", status: "healthy" };
  }
};
```

### 2.6 安装、验证与卸载

1. 打开织枢 → **设置 → 插件**，在「**本地 `.weaveplugin` 离线审包与安装**」选择 `JadeWordStats.weaveplugin`。
2. 内核零代码执行完成 `PluginPackageValidator` 校验并生成 `PluginCapabilityDiff` 能力变更审查卡。
3. 确认能力清单后点击安装：包将原子复制至受管目录 `~/Library/Application Support/WeavePivot/InstalledPlugins/<pluginID>.weaveplugin/`，立即加载激活。
4. 在主窗口左侧栏可见「青玉字数工坊」、在织流 Studio `+ 添加步骤` 可见「追加自定义前缀」、在金纬悬带右键可见「转为全大写」、在终端可执行 `open "weavepivot://plugin/com.community.wordstats/stats?text=hello"`。
5. 卸载时系统仅删除受管包目录、该插件设置文件与 `PluginData/<pluginID>/`，**绝不触碰外部用户原文件**。

---

## 3. `manifest.json` V2 与能力安全模型（`CapabilityGate` × macOS TCC）

### 3.1 `manifest.json` 完整字段与校验规则

| 字段 | 类型 | 必填 | 默认值 | `PluginPackageValidator` 硬性规则 |
| --- | --- | --- | --- | --- |
| `id` | `String` | 是 | — | 反向域名格式（至少 2 段，仅允许 `A-Za-z0-9.-_`，不得含空段或 `..`） |
| `displayNameKey` | `String` | 是 | — | 非空本地化 key |
| `summaryKey` | `String?` | 否 | `nil` | 简介本地化 key |
| `iconName` | `String?` | 否 | `nil` | `JadeIconName` 枚举 rawValue |
| `author` | `String` | 否 | `"Community"` | 作者名 |
| `category` | `PluginCategory` | 否 | `"utilities"` | `core` / `productivity` / `capture` / `automation` / `utilities` / `developer` |
| `license` | `String` | 否 | `"MIT"` | 许可证标识 |
| `version` | `String` | 是 | — | 严格三段语义版本 `major.minor.patch` |
| `minKernelVersion` | `String` | 是 | — | 严格三段语义版本，须 `<=` 当前内核版本 |
| `minMacOSVersion` | `String` | 否 | `"26.0.0"` | 严格三段语义版本 |
| `tier` | `PluginTier` | 是 | — | 外部包仅允许 `"jscScript"` 或 `"extensionKit"`；**严禁声明 `"builtInCore"`** |
| `trustLevel` | `PluginTrustLevel` | 否 | `"localDeveloper"` | `builtInCore` / `notarizedExtension` / `localDeveloper` |
| `requiredCapabilities` | `[PluginCapability]` | 否 | `[]` | 必须全部位于所属 `tier` 白名单内，否则激活被拒 |
| `optionalCapabilities` | `[PluginCapability]` | 否 | `[]` | 仅用户主动启用相关功能时按需使用 |
| `activationEvents` | `[String]` | 否 | `["onLaunch"]` | 见第 11 节懒激活语法 |
| `canDisable` | `Bool` | 否 | `true` | 外部包推荐保持 `true` |

### 3.2 11 项细粒度能力与分级白名单矩阵（`CapabilityPolicy.default`）

> 织枢坚持**默认 100% 本地离线（ADR-006）**，`PluginCapability` 刻意不提供任何默认后台联网能力。

| `PluginCapability` rawValue | 对应宿主能力 | 映射 macOS TCC 权限 (`OSPermissionKind`) | `builtInCore` | `extensionKit` | `jscScript` |
| --- | --- | --- | :---: | :---: | :---: |
| `assetStoreReadWrite` | 读写受管素材库与织台 | 无 | ✅ | ✅ | ❌ |
| `pasteboardObserve` | 读取/监听系统剪贴板 | `pasteboardRead`（剪贴板读取） | ✅ | ❌ | ❌ |
| `pasteboardWrite` | 写入系统剪贴板（带自抑制） | 无 | ✅ | ✅ | ❌ |
| `accessibilityEventPost` | 辅助功能事件发送（直贴） | `accessibility`（辅助功能） | ✅ | ❌ | ❌ |
| `screenCapture` | ScreenCaptureKit 屏幕采集 | `screenRecording`（屏幕录制） | ✅ | ❌ | ❌ |
| `localVision` | 离线 Apple Vision OCR / 视觉 | 无 | ✅ | ✅ | ❌ |
| `localTranslation` | 离线本地翻译 | 无 | ✅ | ✅ | ❌ |
| `externalFileBookmark` | 安全作用域外部文件书签 | `folderBookmark`（文件夹访问） | ✅ | ❌ | ❌ |
| `overlayPinWindow` | 青玉贴屏悬浮窗 | 无 | ✅ | ❌ | ❌ |
| `hapticsAndShader` | 触控板触感与 Metal 着色反馈 | 无 | ✅ | ❌ | ❌ |
| `localProcessStatus` | 本地状态感知与脱敏日志 | 无 | ✅ | ✅ | ✅ |

### 3.3 升级能力审查（`PluginCapabilityDiff`）与雾隐护盾（`ADR-009`）

- **能力升级 Diff**：安装新版覆盖旧版时，`ExternalPluginManager.reviewBundle(at:)` 会对比旧版与新版清单；只要出现新增 `requiredCapabilities` / `optionalCapabilities` 或 `trustLevel` 变更，`requiresUserApproval == true`，未经用户二次显式确认调用 `installBundle(..., approvedCapabilities: false)` 将直接抛出 `capabilityApprovalRequired`。
- **雾隐护盾强制守则**：
  1. `WorkspaceSearchContributing.searchWorkspace(query:mistEnabled:)`：当 `mistEnabled == true` 时，**禁止返回任何包含用户剪贴板、素材、工作流名或文件名的命中**（静态工具目录除外）。
  2. `ContextSuggestionContributing`：内核构造 `PluginSuggestionContext` 时已自动在 `mistEnabled == true` 情况下清空 `assets` 与 `latestClipboardText`，插件自身也应先 `guard !context.mistEnabled else { return [] }`。
  3. `DeepLinkContributing`：默认所有深链动作在雾隐开启时均被 `PluginDeepLinkRouter` 拦截（`blockedByMistShield`）；仅当某个动作绝不泄露/操作用户私密数据时，才可将其加入 `mistSafeDeepLinkActions`。
  4. `MenuBarContributing`：若菜单标题包含用户自定义名称（如 `FlowPlugin` 的用户工作流名），须监听 `KernelEvent.mistShieldChanged` 并在雾隐开启时自动隐藏。

---

## 4. 16 大可执行贡献点全景参考

每个扩展点在 Swift 侧对应独立协议（按需组合遵循），在外部 `.weaveplugin` 中对应 `contributions.json` 字段与 JS/XPC 钩子：

| # | `PluginContributionPoint` | Swift 协议（`WeavePluginKit`） | `contributions.json` 字段 | 宿主承载表面 |
| --- | --- | --- | --- | --- |
| 1 | `.hubSidebar` | `HubSidebarContributing` + `HubDeclarativeViewProviding` | `sidebarItem` | 主窗口左侧导航栏 + 声明式青玉工作区 |
| 2 | `.islandWing` | `IslandWingContributing` | `islandWingSlotID` | 织岛左右翼位（经 `IslandWingArbitrator` 仲裁） |
| 3 | `.islandPanel` | `IslandPanelContributing` + `IslandDropHandling` | `acceptedDropTypeIdentifiers`, `islandPanelActions` | 织岛展开面板动作 + 顶部文件拖入拦截（专职插件优先于内置织台） |
| 4 | `.flowStep` | `FlowStepContributing` + `FlowStepExecuting` | `flowSteps` | 织流 Studio `+ 添加步骤` + 动态参数表单 + 串行流水线执行 |
| 5 | `.deskContext` | `DeskContextContributing` + `DeskContextExecuting` | `deskContextActions` | 织台单卡右键菜单 + 批量操作菜单（按 UTType 过滤） |
| 6 | `.quickCommand` | `QuickCommandContributing` + `QuickCommandExecuting` | `quickCommands` | 织岛快速命令检索与触发 |
| 7 | `.shortcuts` | `ShortcutContributing` + `ShortcutExecuting` | `shortcuts` | 全局快捷键注册中心（`GlobalShortcutManager`） |
| 8 | `.settings` | `SettingsContributing` + `PluginSettingsObserving` | `settings` | 设置中心 → 插件专属液态青玉设置页 + 实时变更推送 |
| 9 | `.workspaceSearch` | `WorkspaceSearchContributing` | `supportsWorkspaceSearch: true` | 主窗口右上角搜索框（`⌘K`/`⌘F`）跨插件联邦搜索弹层 |
| 10 | `.toolboxTool` | `ToolboxToolContributing` | `toolboxTools` | 工具箱总览网格卡片 + 点击进入全宽专注声明式工作台 |
| 11 | `.assetTransform` | `AssetTransformContributing` | `assetTransforms` | 金纬悬带（Weft）右键「变换」子菜单（返回文本或新受管资产） |
| 12 | `.contextSuggestion` | `ContextSuggestionContributing` | `supportsContextSuggestions: true` | 织台 / 工具箱 / 织岛非打扰灵犀推荐条 |
| 13 | `.menuBar` | `MenuBarContributing` | `menuBarItems` / `supportsMenuBarPin` | 织枢下拉菜单项。支持勾选、禁用和用户主动固定独立状态项。 |
| 14 | `.clipboardPolicy` | `ClipboardPolicyContributing` | `clipboardPolicy` | 合并至剪贴板本地只读排除应用列表与敏感内容正则规则 |
| 15 | `.diagnostic` | `DiagnosticContributing` | `supportsDiagnostics: true` | 隐私脱敏诊断报告（所有键值经 `LogRedactor` 二次清洗） |
| 16 | `.deepLink` | `DeepLinkContributing` | `deepLinkActions`, `mistSafeDeepLinkActions` | `weavepivot://plugin/<id>/<action>` 与 macOS `AppIntents` 快捷指令 |
| + | 本地化隔离 | `PluginLocalizing` | `Localizable.xcstrings` | 每插件独立简中/英词典，自动回退宿主文案 |

### 关键契约细节速览

1. **快捷键防劫持铁律（`ShortcutContributing` / `ShortcutExecuting`）**：
   - `PluginShortcutDescriptor.id` **必须为命名空间格式**（`<pluginID>.<action>`）。
   - `PluginRegistry.executeShortcut(actionID:)` 按 `descriptor.id` 匹配，因此实现 `executeShortcut(actionID:)` 时务必匹配 `descriptor.id`（内置插件若复用 `GlobalShortcutAction`，须匹配 `action.descriptor.id` 而非 `.rawValue`）。
   - 外部插件推荐将 `defaultKeyCode` / `defaultModifiersRawValue` 置为 `nil`；即便提供建议热键，若与系统保留键（`⇧⌘3/4/5`）或已有热键冲突，宿主将自动降级为「未设置」，绝不抢占用户键位。
2. **设置双轨与 5 种声明式控件（`PluginSettingControl`）**：
   - `.toggle(defaultValue: Bool)`
   - `.segmented(options: [PluginSettingOption], defaultOptionID: String)`
   - `.dropdown(options: [PluginSettingOption], defaultOptionID: String)`
   - `.text(placeholderKey: String, defaultValue: String, monospaced: Bool)`
   - `.permissionLink(permission: OSPermissionKind)`（直达对应 macOS 权限状态与授权入口）
   - 所有配置以原子写隔离存储于 `~/Library/Application Support/WeavePivot/Preferences/Plugins/<sanitizedPluginID>.json`（权限 `0o600`）。
   - 宿主为插件设置页自动附加「固定到菜单栏」和「系统权限」。固定开关由宿主管理。系统权限由清单推导，区分必需与可选权限，打开设置页仅被动读取状态。权限已经在页尾显示时，宿主会合并设置 Schema 中的同项 `.permissionLink`。
3. **织流步骤输入/输出（`PluginFlowItem`）**：
   - 字段：`kind: AssetKind`（`text`/`image`/`file`/`link`）、`data: Data`、`text: String?`、`stem: String`、`fileExtension: String`。
   - `FlowStepDescriptor.parameters` 中声明的 `PluginSettingField` 会自动渲染在织流 Studio 右侧检视面板中，执行时以 `[String: PluginSettingValue]` 传入 `executeFlowStep(stepID:inputs:parameters:)`。

### 固定到 macOS 菜单栏

外部 JavaScriptCore 或 ExtensionKit 插件可在 `contributions.json` 中声明固定能力和静态命令。以下示例对应 `manifest.json` 的 `id` 为 `com.example.text-formatter` 的插件。

```json
{
  "supportsMenuBarPin": true,
  "menuBarItems": [
    {
      "id": "com.example.text-formatter.open",
      "pluginID": "com.example.text-formatter",
      "titleKey": "plugin.formatter.menu.open",
      "isChecked": false,
      "isEnabled": true,
      "order": 10
    }
  ]
}
```

在包内 `Localizable.xcstrings` 提供 `plugin.formatter.menu.open` 的英文和简中词条。每条命令的 `pluginID` 须与已校验的清单 ID 一致。`id` 在插件内保持唯一且稳定，`order` 值较小的命令优先显示。

- **JavaScriptCore** 在 `module.exports` 中实现 `executeMenuBarItem(itemID)`。示例中的 `itemID` 为 `com.example.text-formatter.open`。
- **ExtensionKit** 处理 `ExtensionKitRequestEnvelope` 的 `.executeMenuBarItem`。从 `targetID` 读取命令 ID，返回与请求 ID 对应的 `ExtensionKitResponseEnvelope`。
- **内置 Swift** 通过 `MenuBarContributing.supportsMenuBarPin` 声明支持，可用 `pinnedMenuBarItems` 提供插件休眠时也可展示的命令。默认实现沿用 `menuBarItems`。动态条目依赖活跃状态时，单独声明可在休眠时读取的命令，并用稳定 ID 关联活跃条目。织流是内置参考实现。

外部包可在根目录附带 `icon-template.pdf`。使用单页单色矢量 PDF 和透明背景，文件大小应在 256 KiB 以内。宿主验证文件并以 macOS 模板图像绘制，会为缺失或无效的图标提供替代模板。

固定能力默认关闭。插件声明支持后，「设置 → 插件 → [插件名称]」自动出现「固定到菜单栏」开关。没有自定义设置的插件可省略 `settings`，仍有宿主管理的设置页。用户打开开关后，织枢创建一枚 `NSStatusItem` 并在宿主偏好中保存选择。独立菜单提供「打开插件设置」和「取消固定」。固定与重启恢复仅读取静态数据。点选可用命令时，宿主复核归属和插件状态，再按需激活和执行。该功能无需额外的 macOS 系统权限。

停用、隔离、安全模式或雾隐期间，宿主暂时移除状态项并保留固定选择。取消固定或卸载会清除选择。验证时应覆盖首装默认关闭、固定后显示、从休眠状态首次执行、重启恢复、停用后重新启用、雾隐期间隐藏和菜单内取消固定。

---

## 5. 11 项能力门控宿主服务（`PluginContextServices`）与事件总线

在 `activate(context: PluginContext)` 中，内核通过 `context.services` 注入受能力门控的 Broker 实例。**未声明或未被授权的特权 Broker（`assets`、`pasteboard`、`pinning`）严格为 `nil`**。

| 属性 | 协议类型 | 所需能力 | 主要方法与职责 |
| --- | --- | --- | --- |
| `assets` | `PluginAssetBroker?` | `.assetStoreReadWrite` | `query(_:)`、`upsert(_:)`、`saveTextToDesk(...)`、`saveManagedBlobToDesk(...)`、`readManagedBlob(id:fileExtension:)`、`remove(ids:)` |
| `settings` | `PluginSettingsBroker?` | 无（隔离本插件） | `value(forKey:)`、`allValues()`、`setValue(_:forKey:)`、`changes() -> AsyncStream<PluginSettingChange>` |
| `tasks` | `PluginTaskBroker?` | 无 | `submit(...)`、`run(..., feedbackPolicy:)`（`.none`/`.toast`/`.islandCollect`/`.haptic`）、`cancel(id:)`、`record(id:)` |
| `permissions` | `PluginPermissionBroker?` | 无 | `status(for:)`（被动查询零弹窗）、`requestExplicitAccess(for:)`（仅限用户点击触发）、`openSystemSettings(for:)` |
| `pasteboard` | `PluginPasteboardBroker?` | `.pasteboardObserve` / `.pasteboardWrite` | `readCurrentText()`、`writeText(_:currentHostOnly:)`（带自抑制）、`writePNGImage(_:currentHostOnly:)` |
| `feedback` | `PluginFeedbackBroker?` | 无 | `showToast(message:tone:)`、`announceVoiceOver(_:)`、`performHaptic(_:)`（尊重 Reduce Motion）、`triggerReturnFlight(summary:assetID:)` |
| `wings` | `PluginWingBroker?` | 无 | `submitClaim(_:)`（`PluginWingClaim`，优先级 `error > result > task > ambient`）、`withdrawClaim(id:)`、`withdrawAllClaims()` |
| `pinning` | `PluginPinBroker?` | `.overlayPinWindow` | `pinText(assetID:title:body:)`、`pinImageData(assetID:pngData:)`、`unpin(assetID:)`、`isPinned(assetID:)` |
| `dataDirectory` | `PluginDataDirectoryBroker?` | 无（隔离本插件） | `readFile(relativePath:)`、`writeFile(_:relativePath:)`、`deleteFile(relativePath:)`、`listFiles()`、`removeAllData()` |
| `eventBus` | `PluginEventSubscribing?` | 无 | `events() -> AsyncStream<KernelEvent>` |
| `logger` | `PluginLogger?` | 无 | `log(_ level: PluginLogLevel, _ message: String)`（强制经 `LogRedactor` 脱敏） |

### 隔离数据目录安全契约（`PluginDataStore`）
- 每个插件独占 `~/Library/Application Support/WeavePivot/PluginData/<sanitizedPluginID>/`（目录权限 `0o700`，文件 `0o600`）。
- 底层采用 POSIX 目录文件描述符（`openat` + `O_NOFOLLOW`）配合原子临时文件替换，自动拒绝绝对路径、`..` 路径穿越以及任何符号链接文件，且单文件大小受控。

### 强类型内核事件总线（`KernelEvent`）
内核禁止自由字符串广播，仅暴露以下 10 种强类型事件：
- `.mistShieldChanged(enabled: Bool)`
- `.assetCollected(assetID: UUID, kind: AssetKind, scopes: Set<RetentionScope>)`
- `.assetUpdated(assetID: UUID)`
- `.assetsRemoved(assetIDs: Set<UUID>)`
- `.clipboardPausedChanged(paused: Bool)`
- `.workspaceProfileChanged(profileID: String?)`
- `.frontmostAppChanged(bundleID: String?)`
- `.pluginStateChanged(pluginID: String, isActive: Bool)`
- `.pluginSettingChanged(pluginID: String, key: String, value: PluginSettingValue?)`
- `.safeModeActivated`

> **停用零开销原则**：在 `activate(context:)` 中启动的 `for await event in bus.events()` 任务**必须**保存 `Task` 句柄并在 `deactivate()` 中 `cancel()` + 置 `nil`。

---

## 6. 声明式液态青玉 UI 规范（`JadeDeclarativeViewSnapshot`）

`HubDeclarativeViewProviding` 与 `ToolboxToolContributing` 均返回 `JadeDeclarativeViewSnapshot`，由宿主 `JadeDeclarativeViewRenderer` 使用 100% 原生液态青玉组件渲染（自动满足 WCAG 对比度、浅/深双外观、降低透明度与减少动态效果）。

### 6.1 快照顶层结构（JSON）

```json
{
  "title": "my.page.title",
  "subtitle": "my.page.subtitle",
  "iconName": "toolbox",
  "revision": 1,
  "nodes": [ /* JadeDeclarativeNode 数组 */ ]
}
```

### 6.2 全部 13 种节点（Swift 构造 & JSON 编码对照）

| 节点 | Swift 构造 | JSON 对象格式（`index.js` 直接返回） |
| --- | --- | --- |
| 纵向布局 | `.vstack(id:spacing:children:)` | `{ "vstack": { "id": "v1", "spacing": 10, "children": [...] } }` |
| 横向布局 | `.hstack(id:spacing:children:)` | `{ "hstack": { "id": "h1", "spacing": 8, "children": [...] } }` |
| 分组章节 | `.section(id:title:children:)` | `{ "section": { "id": "s1", "title": "Section Key", "children": [...] } }` |
| L3 卡片 | `.card(id:title:subtitle:iconName:children:)` | `{ "card": { "id": "c1", "title": "Title", "subtitle": null, "iconName": "text", "children": [...] } }` |
| 文本 | `.text(id:content:style:)` | `{ "text": { "id": "t1", "content": "Hello", "style": "body" } }` |
| 键值行 | `.keyValue(id:label:value:monospaced:)` | `{ "keyValue": { "id": "kv1", "label": "SHA-256", "value": "abc...", "monospaced": true } }` |
| 徽标胶囊 | `.badge(id:title:iconName:tone:)` | `{ "badge": { "id": "b1", "title": "Ready", "iconName": "check", "tone": "emerald" } }` |
| 进度条 | `.progress(id:label:fraction:)` | `{ "progress": { "id": "p1", "label": "Progress", "fraction": 0.65 } }` |
| 操作按钮 | `.actionButton(id:title:iconName:actionID:emphasis:)` | `{ "actionButton": { "id": "btn1", "title": "Run", "iconName": "play", "actionID": "run", "emphasis": "primary" } }` |
| 文本输入框 | `.textInput(id:fieldID:label:placeholder:value:monospaced:)` | `{ "textInput": { "id": "in1", "fieldID": "query", "label": "Input", "placeholder": "...", "value": "", "monospaced": true } }` |
| 开关输入 | `.toggleInput(id:fieldID:title:isOn:)` | `{ "toggleInput": { "id": "tg1", "fieldID": "strict", "title": "Strict Mode", "isOn": true } }` |
| 玉雕分隔线 | `.divider(id:)` | `{ "divider": { "id": "d1" } }` |
| 空状态卡片 | `.emptyState(id:iconName:title:subtitle:)` | `{ "emptyState": { "id": "e1", "iconName": "plugins", "title": "No Items", "subtitle": "Drop data to begin" } }` |

### 6.3 枚举取值与常用 `JadeIconName`

- **`style` (`JadeDeclarativeTextStyle`)**：`"title"` · `"sectionHeader"` · `"body"` · `"caption"` · `"code"`
- **`tone` (`JadeDeclarativeTone`)**：`"jade"` · `"emerald"` · `"amber"` · `"blue"` · `"muted"` · `"destructive"`
- **`emphasis` (`JadeDeclarativeButtonEmphasis`)**：`"primary"` · `"soft"` · `"subtle"`
- **常用专属青玉图标 (`iconName`)**：
  - 模块：`desk`、`flow`、`clipboard`、`capture`、`toolbox`、`plugins`、`settings`、`mistVeil`
  - 工具与内容：`text`、`image`、`video`、`code`、`link`、`document`、`archive`、`jsonBraces`、`minifyCode`、`base64`、`regexSparkles`、`textRedact`、`numberHash`、`broom`、`ocr`、`textClean`、`convert`、`qrCode`、`palette`、`clock`、`layoutSplit`、`permissionKey`、`pin`、`queue`、`bookmark`、`play`、`check`、`copy`、`export`
  - 完整 155 枚图标目录见 [.agents/skills/jade-icons/references/catalog-index.md](../../.agents/skills/jade-icons/references/catalog-index.md)；内置 Swift 视图新增功能若无匹配图标，须按 `JUI-15` 通过 `jade-icons` 技能新造图标，严禁跨语义借用或在同组枚举中重复。

---

## 7. 路线 A：`JavaScriptCore` 离线脚本插件完整 API

`JSCPluginRuntime` 为每个活跃脚本插件创建**独立 `JSVirtualMachine`**（停用时整机销毁，0% CPU / 0 VM 内存），通过 `module.exports`（或全局 `WeavePluginEntry`）暴露钩子函数。

### 7.1 全局 `weave` 桥接对象

| 方法 / 属性 | 签名 | 说明 |
| --- | --- | --- |
| `weave.pluginID` | `string` | 当前插件 ID |
| `weave.capabilities` | `string[]` | 已获授权的能力 rawValue 列表 |
| `weave.log(level, message)` | `(level: "info"\|"warning"\|"error", message: string) => void` | 脱敏日志（经 `LogRedactor`） |
| `weave.toast(message, tone)` | `(message: string, tone: "info"\|"success"\|"warning"\|"error") => void` | 液态青玉轻提示（自动尊重雾隐护盾） |
| `weave.submitWing(id, side, priority, label, symbol)` | `(string, "left"\|"right", 1\|2\|3\|4, string, string) => void` | 向织岛左右翼提交状态占翼（`1=ambient, 2=task, 3=result, 4=error`） |
| `weave.withdrawWings()` | `() => void` | 撤回本插件全部织岛翼位占用 |
| `weave.settingGet(key)` | `(key: string) => boolean \| number \| string \| null` | 读取本插件实时设置值（同步读锁保护缓存） |
| `weave.settingSet(key, value)` | `(key: string, value: boolean \| number \| string \| null) => void` | 更新本插件设置并异步原子落盘 |
| `weave.storageWrite(relativePath, text)` | `(relativePath: string, text: string) => void` | 写入隔离 `PluginData/<pluginID>/`（`O_NOFOLLOW` 安全写） |

### 7.2 `module.exports` 支持的全部钩子方法

| 钩子方法 | 参数 | 返回值要求 |
| --- | --- | --- |
| `activate()` | 无 | `void`（抛异常将中止激活并计入熔断计数） |
| `deactivate()` | 无 | `void` |
| `onSettingChanged(key, value)` | `(string, any)` | `void` |
| `handleIslandDrop(fileNames, typeIdentifiers)` | `(string[], string[])` | `string \| null`（织岛反馈摘要） |
| `renderHubView(searchQuery, fieldValues)` | `(string, Record<string, any>)` | `JadeDeclarativeViewSnapshot` 对象 |
| `handleHubAction(actionID, fieldValues)` | `(string, Record<string, any>)` | `JadeDeclarativeViewSnapshot \| null` |
| `executeDeskContextAction(actionID, assetTitles)` | `(string, string[])` | `void` |
| `executeFlowStep(stepID, inputs, params)` | `(string, Array<{kind,text,stem,fileExtension}>, Record<string, any>)` | `Array<{kind,text,stem,fileExtension}>` |
| `executeQuickCommand(commandID)` | `(string)` | `void` |
| `executeShortcut(actionID)` | `(string)` | `void` |
| `searchWorkspace(query)` | `(string)` | `PluginSearchResult[]`（雾隐时内核直接短路返回 `[]`） |
| `openSearchResult(resultID)` | `(string)` | `void` |
| `renderToolboxTool(toolID, fieldValues)` | `(string, Record<string, any>)` | `JadeDeclarativeViewSnapshot` |
| `handleToolboxAction(toolID, actionID, fieldValues)` | `(string, string, Record<string, any>)` | `JadeDeclarativeViewSnapshot \| null` |
| `applyAssetTransform(transformID, text)` | `(string, string)` | `string`（变换后的文本） |
| `executeContextSuggestion(suggestionID)` | `(string)` | `void` |
| `executeMenuBarItem(itemID)` | `(string)` | `void` |
| `diagnosticMetrics()` | 无 | `Record<string, string>`（全部经 `LogRedactor` 脱敏） |
| `handleDeepLink(action, params)` | `(string, Record<string, string>)` | `{ succeeded: boolean, message?: string }` 或 `string` |

> **脚本规范提醒**：
> - 脚本总大小上限 `1 MB`；不支持 `require()` 加载外部模块或 `fetch`/`XMLHttpRequest`（纯离线安全环境）。
> - 使用 `module.exports = { ... }` 或 `exports.fn = ...` 导出即可；如在脚本中自行挂全局变量，请使用 `globalThis.xxx = ...` 而非顶层 `const`。

---

## 8. 路线 B：原生 Swift 内置插件开发规范与组合根接入

内置插件适合深度集成系统原生框架的核心模块，须严格遵守 `BKD-01` / `BKD-02` / `BKD-03` 依赖分层铁律：

1. **目录归属**：放入 `WeavePivot/Plugins/<YourPlugin>/`，**严禁引用任何同级插件目录中的符号（`BKD-03`）**。跨模块导航或状态切换一律通过构造注入的 `*PluginHostActions: Sendable` 结构体回调或 `PluginContextServices` / `KernelEventBus` 完成。
2. **契约实现模板**：

```swift
import Foundation

public struct SamplePluginHostActions: Sendable {
    public var openWorkbench: @MainActor () -> Void
    public var localize: @Sendable (String) -> String

    public init(
        openWorkbench: @escaping @MainActor () -> Void = {},
        localize: @escaping @Sendable (String) -> String = { $0 }
    ) {
        self.openWorkbench = openWorkbench
        self.localize = localize
    }
}

public final class SampleBuiltInPlugin: @unchecked Sendable,
    WeavePlugin,
    FlowStepExecuting,
    AssetTransformContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DeepLinkContributing,
    DiagnosticContributing
{
    public static let pluginID = "builtin.sample"
    public let manifest: PluginManifest
    public let hostActions: SamplePluginHostActions
    private var activeContext: PluginContext?
    private var eventTask: Task<Void, Never>?

    public init(hostActions: SamplePluginHostActions = SamplePluginHostActions()) {
        self.hostActions = hostActions
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "plugin.sample.title",
            summaryKey: "plugin.sample.summary",
            iconName: "flask",
            category: .developer,
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.assetStoreReadWrite],
            activationEvents: [.onCommand("sample.run")],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.assetStoreReadWrite) else { return }
        activeContext = context
        if let bus = context.services?.eventBus {
            eventTask = Task { [weak self] in
                for await event in bus.events() {
                    guard !Task.isCancelled, let self else { break }
                    _ = (self, event)
                }
            }
        }
    }

    public func deactivate() async {
        eventTask?.cancel()
        eventTask = nil
        activeContext = nil
    }

    // 按需实现 FlowStepExecuting / AssetTransformContributing / PluginSettingsObserving / DeepLinkContributing / DiagnosticContributing ...
}
```

3. **宿主组合根接入检查清单**：
   - 在 `WeavePivot/App/PluginServiceBrokers.swift` 添加 `makeSampleHostActions()`（使用 `makeBuiltInPluginLocalize()` 读取线程安全 `PluginLanguageBox`）。
   - 在 `WeavePivot/App/ApplicationController.swift` 中以 `@ObservationIgnored lazy var` 初始化插件（**注意**：Swift 6.2 中若构造体含跨 actor 闭包，须抽离为 `private func make...()` 方法，避免 `@MainActor` `lazy var` 隔离报错）并注册至 `pluginRegistry`。
   - 在 `WeavePivot/App/Settings/PluginSettingsHostView.swift` 的兜底映射中补充 `settingsDescriptor`。
   - 在 `WeavePivot/Resources/Localizable.xcstrings` 中成对补齐 `zh-Hans` 与 `en` 词条。
   - 在 `WeavePivot.xcodeproj/project.pbxproj` 中**成套登记全部 4 处**：`PBXFileReference`、`PBXBuildFile`（App + Test 双目标）、`PBXGroup`、`PBXSourcesBuildPhase`。

---

## 9. 路线 C：`ExtensionKit` 跨进程 `.appex` 插件骨架与 XPC 协议

当第三方插件需要调用原生 Swift/ObjC 框架、Metal/Vision 重算力或需要操作系统级独立崩溃隔离时，使用 `tier: "extensionKit"`。

### 9.1 扩展点标识与 `.appex` `Info.plist`

- **宿主扩展点 ID**：`com.willxue.pw.weavepivot.extension`（常量 `ExtensionKitHostConfig.extensionPointIdentifier`）
- **默认远程视图场景 ID**：`weave.plugin.scene`（常量 `ExtensionKitHostConfig.defaultSceneIdentifier`）

`.weaveplugin` 目录内放置签名后的 `MyWorker.appex`，其 `Contents/Info.plist` 须包含：

```xml
<key>EXAppExtensionAttributes</key>
<dict>
    <key>EXExtensionPointIdentifier</key>
    <string>com.willxue.pw.weavepivot.extension</string>
</dict>
```

### 9.2 离线检视与 macOS 26 发现机制

- 安装前：`ExtensionKitBundleInspector.inspect(bundleURL:)` 零代码加载解析 `.appex/Contents/Info.plist`，校验 `EXExtensionPointIdentifier` 与 `_CodeSignature` 目录。
- 运行时发现：使用 macOS 26 原生 `AppExtensionPoint(identifier:)` + `AppExtensionPoint.Monitor(appExtensionPoint:)`（零弃用 API），并以 `AppExtensionProcess` 启动独立子进程。
- 远程视图承载：`WeavePivot/WeaveKernel/StageHosts/ExtensionKitStagePresenter.swift` 提供 `ExtensionKitStageView`（封装 `EXHostViewController`），与核心 `WeaveKernel/Registry/` 严格隔离以满足 `BKD-02`。

### 9.3 强类型 JSON-over-XPC 信封协议

宿主与子进程之间严禁反序列化任意 Objective-C 对象，所有通信均封装为可编码的 `ExtensionKitRequestEnvelope` / `ExtensionKitResponseEnvelope`：

```json
// ExtensionKitRequestEnvelope
{
  "requestID": "9E2F6B32-...",
  "pluginID": "com.vendor.myext",
  "command": "executeFlowStep",
  "targetID": "step.watermark",
  "payloadJSON": "<Base64 UTF-8 JSON>"
}
```

支持全部 15 个 `ExtensionKitXPCCommand` 动词：`activate`、`deactivate`、`executeCommand`、`executeShortcut`、`executeFlowStep`、`executeDeskAction`、`searchWorkspace`、`renderHubView`、`handleHubAction`、`renderToolboxTool`、`handleToolboxAction`、`applyAssetTransform`、`executeMenuBarItem`、`handleDeepLink`、`diagnosticMetrics`。

### 9.4 崩溃隔离保证

当远程 `.appex` 进程意外终止或 XPC 中断时，`AppExtensionProcess` 回调 `onInterruption`：
1. `ExtensionKitHostPlugin` 立即将内部进程状态置为 `.interrupted`；
2. 宿主 `WeavePivot` 主进程、织岛、织台与其他插件 100% 保持正常响应；
3. 下次调用触发时可按需重连或经 `PluginRegistry` 熔断计数自动隔离。

---

## 10. 系统外部入口：`weavepivot://` 深链与 macOS `AppIntents` 快捷指令

### 10.1 `weavepivot://` URL Scheme 完整路由表

`WeavePivot/Resources/Info.plist` 已正式注册 `weavepivot://`，经 `PluginDeepLinkRouter` 严格校验 Scheme、路径字符白名单（拒绝 `..`）、安全模式、插件启用/熔断态与雾隐护盾。

| URL 路由 | 说明 | 雾隐护盾策略 |
| --- | --- | --- |
| `weavepivot://hub` 或 `weavepivot://hub/desk`（`flow`/`clipboard`/`captures`/`toolbox`） | 打开主窗口并切换指定标签页 | 允许 |
| `weavepivot://settings` | 打开设置窗口 | 允许 |
| `weavepivot://island` | 切换织岛展开/静默 | 允许 |
| `weavepivot://mist?enabled=true\|false` | 开关或切换青玉雾隐护盾 | 允许 |
| `weavepivot://plugin/<pluginID>/<action>?k=v` | 触发指定插件深链动作（若插件未激活且处于允许态，自动按需懒激活） | 默认阻断；仅 `mistSafeDeepLinkActions` 放行 |

### 10.2 5 枚官方内置插件现成可用的深链

| 插件 | 可用深链示例 |
| --- | --- |
| 织台 | `weavepivot://plugin/builtin.desk/open`、`.../open?asset=<uuid>`、`.../paste`（雾隐阻断） |
| 剪贴板 | `weavepivot://plugin/builtin.clipboard/open`、`.../mist?enabled=true`、`.../clearQueue`、`.../pasteNext`（雾隐阻断） |
| 截图 | `weavepivot://plugin/builtin.capture/open`、`.../region`、`.../fullscreen`、`.../repeat`、`.../delayed?seconds=5`、`.../scrolling`、`.../record`、`.../reopenPin` |
| 织流 | `weavepivot://plugin/builtin.flow/open`、`.../preset?id=flow.preset.bundleZip`、`.../run?workflow=<uuid或名称>`（雾隐阻断） |
| 工具箱 | `weavepivot://plugin/builtin.archiveConvert/open`、`.../open?tool=jwt`（支持 `pdf`/`zip`/`ocr`/`rename`/`image`/`cutout`/`stitch`/`exif`/`media`/`json`/`base64`/`jwt`/`redact`/`diff`/`cron`/`hash`/`regex`/`qr`/`color`/`icon` 等别名） |

### 10.3 macOS `AppIntents` 快捷指令

`WeavePivot/App/WeaveAppIntents.swift` 向系统「快捷指令」App 暴露 3 项原生动作（全部复用 `PluginDeepLinkRouter` 与雾隐/安全模式守卫）：
- **`RunWeavePluginActionIntent`**（参数：`pluginID`、`action`、`payload`）：调用任意已启用插件的深链动作并返回文本结果。
- **`OpenWeaveHubIntent`**：打开织枢主工作区。
- **`ToggleWeaveMistIntent`**：切换青玉雾隐护盾并返回当前开关布尔值。

---

## 11. 生命周期治理、熔断隔离、安全模式与性能预算

| 治理机制 | 内核实现与默认值 | 开发者应对要点 |
| --- | --- | --- |
| **懒加载激活事件** (`activationEvents`) | 支持 `onLaunch`、`onCommand:<id>`、`onStageVisible:<stage>`、`onAssetType:<uti>`；启动时仅激活 `onLaunch` 插件，其余按需触发 | 非高频插件勿盲目填 `onLaunch`，减小冷启动开销 |
| **空闲自动休眠** | `PluginRegistry.deactivateIdlePlugins(idleThreshold:)` 自动停用长期未交互的可停用插件 | 停用态必须做到 `0` 定时器、`0` 监听、`0` 线程、`0.0%` CPU |
| **激活超时熔断** | 默认 `defaultActivationTimeoutSeconds = 5.0s`（可配置），超时自动中止并记失败 | `activate()` 切勿做同步大文件 IO 或阻塞主线程 |
| **3 次失败自动隔离** | 单插件连续 `3` 次激活失败自动进入 `.quarantined` 并持久化至 `SettingsStore.pluginFailureRecords`，下次启动自动跳过 | 可在「设置 → 插件」查看故障原因并手动点击解除隔离重新激活 |
| **安全模式启动** | 启动应用时按住 `⌥`（Option）键或命令行传入 `--safe-mode`，仅激活 `canDisable == false` 核心底座，阻断全部外部插件与深链执行 | 用于排查故障插件时的零风险逃生通道 |
| **性能与零开销验收** | 静默空转 CPU 须趋近 `0%`（参考 `--smoke` 第 3 采样实测 `< 0.05%`）；严禁 `TimelineView`、空闲 `Timer`、业务层 `.repeatForever` 与 `Canvas(rendersAsynchronously: true)` | 遵守 [MOTION_STANDARD.md](../design/MOTION_STANDARD.md) |

---

## 12. 测试、49 条全栈门禁与高频踩坑速查

### 12.1 提交前必跑验收命令

```bash
# 1. 49 条全栈工程规范自动化门禁（UI / 内核隔离 / 动效 / 测试卫生 / 双语完整度 / 缺图必生 / 工程同步）
python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py

# 2. 隔离临时 DerivedData 全量单元测试（严禁污染默认 DerivedData）
TMP_DD=$(mktemp -d /tmp/weavepivot-test.XXXXXX)
xcodebuild test -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -derivedDataPath "$TMP_DD" CODE_SIGNING_ALLOWED=NO
rm -rf "$TMP_DD"

# 3. 隔离 Debug 冒烟测试（62 项全链路 + 空转 CPU 采样）
APP_DD=$(mktemp -d /tmp/weavepivot-smoke.XXXXXX)
xcodebuild build -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -derivedDataPath "$APP_DD" CODE_SIGNING_ALLOWED=NO
"$APP_DD/Build/Products/Debug/WeavePivot.app/Contents/MacOS/WeavePivot" --smoke
rm -rf "$APP_DD"

# 4. 打包最新 Universal Release（arm64 + x86_64，稳定签名 + LaunchServices 去重）
python3 scripts/wp.py build-local
```

### 12.2 测试卫生红线（`TST-01` / `TST-02`）
- **严禁触碰 `NSPasteboard.general`**：所有剪贴板测试须使用 `NSPasteboard.withUniqueName()`（结束时 `releaseGlobally()`）或注入 `MockPluginPasteboardBroker`。
- **严禁裸调 `NSWindow.close()`**：如测试创建离屏窗口，须先设 `isReleasedWhenClosed = false` 并使用 `orderOut(nil)`。
- **必测雾隐护盾负例**：凡涉及用户素材/剪贴板/工作流名的搜索、建议、菜单栏、深链，均须补充 `mistEnabled == true` 下的零泄露断言。
- 可直接参考仓库完整测试样板：
  - [PluginEcosystemFullTests.swift](../../Tests/Unit/PluginEcosystemFullTests.swift)（涵盖外部 `.weaveplugin` JSC 实跑、ExtensionKit 离线检视与崩溃隔离、能力升级 Diff、`O_NOFOLLOW`、`JadeDeclarativeViewRenderer` 离屏渲染）
  - [BuiltInPluginUpgradesTests.swift](../../Tests/Unit/BuiltInPluginUpgradesTests.swift)（涵盖全部 5 枚内置插件与 Flow Studio 串联插件步骤）

### 12.3 高频踩坑速查表

| 现象 / 问题 | 根因 | 正确做法 |
| --- | --- | --- |
| JSC 插件导出方法调用时始终找不到或返回空 | ES6 顶层 `const __weavePlugin = ...` 不挂载到 `globalThis` | 使用标准 `module.exports = { ... }`；内部全局变量挂载到 `globalThis` |
| `PluginRegistry.executeShortcut` 返回 `false` | `GlobalShortcutAction.descriptor.id` 是带命名空间的 `namespacedID`，不是 `.rawValue` | 在 `executeShortcut(actionID:)` 中按 `descriptor.id` 匹配 |
| 静态门禁报 `[BKD-03]` 跨插件耦合 | 在 `Plugins/A/` 中引用了 `Plugins/B/` 定义的类型或常量 | 共享模型上移至 `WeavePluginKit/` 或 `WeaveServices/`，交互经 `*PluginHostActions` 或 `KernelEventBus` |
| Swift 6.2 `@MainActor` 类 `lazy var` 报 `default argument cannot be both main actor-isolated and actor-isolated` | `lazy var` 属性默认值表达式内含跨 `actor` 调用 | 将构造表达式抽离到 `private func make...()` 方法 |
| 手改 `project.pbxproj` 后 `plutil -lint` 报 `OK` 但新文件未参与编译 | 漏写了 `PBXFileReference`，`plutil` 不校验悬空 UUID | 新文件必须同时登记 `PBXFileReference`、`PBXBuildFile`、`PBXGroup`、`PBXSourcesBuildPhase` 四处 |
| 离线审包报 `symlinkRejected` | `.weaveplugin` 目录或内部入口文件为符号链接 | 使用真实文件副本打包，避免软链接 |
| 插件内 `@Sendable` 本地化闭包触发 `@MainActor` 隔离错误 | 直接捕获了 `@MainActor` 的 `ApplicationController.state.language` | 通过锁保护的 `PluginLanguageBox` 读取当前语言并调用 `ShellL10n.text` |

---

## 13. 联网能力、声明式域名白名单与 Keychain 密钥托管（`ADR-026`）

> 织枢坚守 `ADR-006`「默认 100% 本地离线」隐私基线。自 `ADR-026` 起，插件可按需声明有限联网能力，但**所有插件安装后默认处于完全离线态**，只有用户在「设置 → 插件 → 对应插件 → 联网权限」中**手动开启并勾选域名**后，请求才经由宿主唯一审计代理 `PluginNetworkGateway` 放行。

### 13.1 在 `manifest.json` 中声明 `networkOutbound` 与 `networkPolicy`

```json
{
  "id": "com.example.translator",
  "displayNameKey": "translator.title",
  "version": "1.0.0",
  "minKernelVersion": "0.1.0",
  "tier": "jscScript",
  "requiredCapabilities": ["networkOutbound"],
  "networkPolicy": {
    "domains": [
      { "host": "api.example.com", "reasonKey": "translator.net.reason" }
    ],
    "allowLocalhost": false,
    "allowUserCustomEndpoints": true
  },
  "canDisable": true
}
```

- **零通配符铁律**：`domains[].host` 严禁包含 `*`（如 `*` / `*.example.com`）、协议头、路径、裸 IP 或单段内网主机名，离线校验 `PluginManifest.validate()` 会直接拒绝。
- **升级域名扩散重审**：插件升级时若 `networkPolicy.domains` 新增域名，`PluginCapabilityDiff.addedNetworkDomains` 会强制触发升级审阅弹窗，并要求用户显式授权。

### 13.2 Keychain 密钥控件（`.secret`）与宿主侧 `{{secret:<key>}}` 注入

在声明式设置 Schema 中使用 `.secret(placeholderKey:)` 采集 API Key / Token：

```json
{
  "id": "api_key",
  "titleKey": "translator.apiKey",
  "control": { "secret": { "placeholderKey": "translator.apiKey.placeholder" } }
}
```

- 密钥写入 macOS Keychain（`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`，按插件命名空间隔离，绝不落盘到 `Preferences/Plugins/<pluginID>.json`）。
- 插件**无法直接读取明文密钥**；仅可在授权 HTTP 请求头中使用占位符 `Authorization: Bearer {{secret:api_key}}`。宿主 `PluginNetworkGateway` 仅在目标 URL 通过域名白名单、HTTPS 与反 SSRF 校验后，才在宿主侧实时替换并发送。

### 13.3 JavaScriptCore 插件联网与密钥 Bridge API

`WeaveJSCWorker` 独立子进程本身零联网、零 Keychain 访问权限；脚本调用均经由 stdio RPC 交由宿主 `PluginNetworkGateway` 审计代理执行：

```javascript
module.exports = {
  executeQuickCommand(id) {
    if (!weave.isNetworkEnabled()) {
      weave.toast("请在插件设置中手动开启联网权限", "warning");
      return;
    }
    if (!weave.hasSecret("api_key")) {
      weave.toast("请先在插件设置中配置 API Key", "warning");
      return;
    }
    const res = weave.fetch({
      url: "https://api.example.com/v1/translate",
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Authorization": "Bearer {{secret:api_key}}"
      },
      body: JSON.stringify({ text: "Hello WeavePivot" }),
      timeoutSeconds: 10
    });
    if (!res.ok) {
      weave.log("warning", "fetch blocked/failed: " + res.code);
      return;
    }
    weave.log("info", "status=" + res.status + " host=" + res.finalHost);
  }
};
```

### 13.4 宿主强制安全护栏一览

1. **默认离线 + 一键撤销**：未开启或撤销授权立即拒绝新请求并取消所有在途连接；禁用插件或卸载插件同步清空内存态、授权记录与 Keychain 密钥。
2. **强制 HTTPS & 反 SSRF**：拒绝 `http://`（除非插件声明且用户勾选 `allowLocalhost` 访问 `localhost`/`127.0.0.1`/`::1`）；拦截全部私网/保留 IPv4 & IPv6（含 `169.254.169.254` 云元数据、`10/8`、`172.16/12`、`192.168/16`、`::ffff:` 映射地址与 DNS Rebinding 解析结果）。
3. **防 302 跳转逃逸**：每次重定向都会重新校验目标主机与反 SSRF，且跨主机重定向自动剥离 `Authorization` / `Cookie`。
4. **零持久化 Ephemeral 会话 + 配额**：单请求体 `≤ 1 MB`、单响应体 `≤ 5 MB`、超时上限 `15s`、滑动速率 `≤ 30 req/min`。
5. **雾隐护盾 / 安全模式 / 前台触发**：开启雾隐护盾自动暂停联网（可按插件独立配置）；`⌥` 安全模式强阻断所有联网；默认 `foregroundOnly = true` 阻断 `activate()` 静默后台外联。
6. **脱敏审计日志与全局一键撤权**：内存中仅保留最近 `20` 条「时间 + 方法 + 域名 + 状态码/拦截原因 + 耗时」，绝不记录 URL Path/Query、请求头或请求/响应体；在「设置 → 权限与隐私」可全局检视全部联网插件并一键撤销全部联网授权。
7. **OS 级进程沙盒与 `ExtensionKit` 对称代理**：`WeaveJSCWorker` 携带独立 `WeaveJSCWorker.entitlements`（仅 `com.apple.security.app-sandbox` 与 `com.apple.security.cs.allow-jit`，零 `network.client` 与文件系统权限），从 macOS 内核层封死脚本子进程直连外网；`ExtensionKitHostPlugin` 通过 `ExtensionKitHostCallbackRequest`（`.networkFetch` / `.hasSecret` / `.isNetworkEnabled`）共享同一 `PluginNetworkGateway` 与 `PluginSecretStore`。

### 13.5 官方参考示范插件与 `weave-plugin` 开发者 CLI

- **可安装全能力参考插件（晴岚 · Qinglan Weather v2.0.0）**：仓库内 [examples/weave-weather.weaveplugin](../../examples/weave-weather.weaveplugin) 提供完整的全栈参考实现——包含四尺寸动态天象 `weatherDeck` 织岛微件（`1×1` / `2×1` / `1×2` / `2×2`）与独立舱观象台、静默/活跃织岛侧翼、独立矢量菜单栏图标（`icon-template.pdf` + `supportsMenuBarPin`，左键直开实时浮窗 / 右键命令菜单）、主窗观象台、离线工具箱体感换算、双织流步骤、织台右键与金纬转换、织岛拖放、全局检索、`mistSafeDeepLinkActions` 深链、`ADR-026` 可选联网（Open-Meteo + 自定义端点）与钥匙串 `{{secret:api_key}}` 宿主侧注入，可在「设置 → 插件 → 安装本地插件包」中直接安装体验。
- **零依赖开发者 CLI**（[scripts/weave-plugin.py](../../scripts/weave-plugin.py)）：

```bash
# 创建新插件骨架（可选附带 ADR-026 联网 + Keychain 凭据与织岛微件）
python3 scripts/weave-plugin.py init com.example.mytool --network --island-widget

# 离线审校清单、能力、域名白名单（拒绝 * 通配符）、软链接与双语目录
python3 scripts/weave-plugin.py validate examples/weave-weather.weaveplugin

# 校验并打包无软链接分发压缩包
python3 scripts/weave-plugin.py pack examples/weave-weather.weaveplugin -o /tmp/weave-weather.weaveplugin.zip

# 生成 ExtensionKit `.appex` 跨进程插件模板
python3 scripts/weave-plugin.py init com.example.myext --tier extensionKit --network
```

---

## 14. 双向 `ExtensionKit` XPC 实连接与 Ed25519 签名离线插件目录（`ADR-026` Phase 3）

### 14.1 双向 `NSXPCConnection` 纯 `Data` 协议

`WeavePivot/WeaveKernel/Registry/ExtensionKitPluginHost.swift` 通过两个纯 UTF-8 JSON `Data` 接口在宿主与 `.appex` 进程间双向通信，避免任何任意 `NSSecureCoding` ObjC 对象反序列化面：

- **宿主 → 扩展（`WeaveExtensionRemoteXPCProtocol`）**：`performRequest(_ envelopeData: Data, reply:)` 传输 `ExtensionKitRequestEnvelope` / `ExtensionKitResponseEnvelope`（内置超时保护与意外断开自动置 `.interrupted`）。
- **扩展 → 宿主（`WeaveExtensionHostCallbackXPCProtocol`）**：`performHostCallback(_ callbackData: Data, reply:)` 传输 `ExtensionKitHostCallbackRequest` / `ExtensionKitHostCallbackResponse`（`.networkFetch` / `.hasSecret` / `.isNetworkEnabled`），复核 `pluginID` 并统一经由宿主 `PluginNetworkGateway` 与 `PluginSecretStore` 代发。

### 14.2 离线 Ed25519 签名目录与递归 SHA-256 包完整性校验

- **零静默拉取**：织枢永不在后台自动联网下载目录索引；用户可在「设置 → 插件 → 发现」中离线添加受信任 Ed25519 公钥并导入本地 `.json` 签名目录，冷启动加载时自动重验签名防止磁盘篡改。
- **确定性包哈希**：`PluginBundleDigest.computeSHA256(bundleURL:)` 与 `python3 scripts/weave-plugin.py hash` 采用完全一致的字节流格式（按 UTF-8 字典序遍历全部普通文件、跳过 `.DS_Store`、拒绝符号链接），安装已收录插件时若检测到哪怕 1 字节篡改，`ExternalPluginManager` 会直接以 `catalogIntegrityMismatch` 硬拦截。

```bash
# 1. 计算插件包规范递归 SHA-256
python3 scripts/weave-plugin.py hash examples/weave-weather.weaveplugin

# 2. 生成 Ed25519 签名密钥对（私钥 0600 妥善保管，公钥 JSON 可分发给用户）
python3 scripts/weave-plugin.py keygen --out-dir /tmp/weave-keys --key-id my-org-2026 --label "My Org"

# 3. 签发离线插件目录 JSON
python3 scripts/weave-plugin.py catalog-sign \
  --catalog-id org.example.catalog \
  --title "Example Verified Catalog" \
  --key-id my-org-2026 \
  --private-key /tmp/weave-keys/my-org-2026.private.pem \
  --bundles examples/weave-weather.weaveplugin \
  -o /tmp/example-catalog.json

# 4. 离线验签目录 JSON
python3 scripts/weave-plugin.py catalog-verify /tmp/example-catalog.json --trusted-key /tmp/weave-keys/my-org-2026.trusted-key.json
```
