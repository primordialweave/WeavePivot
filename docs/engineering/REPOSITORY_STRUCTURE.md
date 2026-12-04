# 织枢 WeavePivot — 仓库目录结构与微内核插件边界契约 V2.2 正式定稿

> **文档版本**：V2.2 正式定稿（同步 M0–M8 落地布局、Brand V3 与 `design/` 统一结构） · **最后更新**：2026-11-29 · **维护责任**：工程组  
> **关联架构**：详见 [ARCHITECTURE.md](ARCHITECTURE.md) 与 [PLUGIN_ARCHITECTURE.md](PLUGIN_ARCHITECTURE.md)。

---

## 1. 当前仓库目录树（Microkernel + Plugins Canonical Layout）

```text
WeavePivot/ (仓库根目录)
├── README.md                             # 项目总览、实测基线与全仓文档导航地图
├── AGENTS.md                             # AI 协作研发强制行为契约
├── HANDOFF.MD                            # 跨阶段工程交接、决策演进与踩坑台账
├── verify-m0.py                          # 原生壳层自动化基线门禁、编译、单测、签名与冒烟脚本
├── scripts/
│   └── package-release.sh                # Universal (arm64+x86_64) Hardened Release 构建/签名/公证脚本
├── WeavePivot.xcodeproj/                 # 根原生 Xcode 工程（macOS 26.0+ / Swift 6）
├── WeavePivot/                           # 正式生产应用源码根（118 份 Swift 源文件）
│   ├── App/                              # 应用组合根、菜单栏、主窗、青玉组件图鉴与冒烟底座
│   │   └── Settings/                     # 8 分区模块化设置界面与声明式插件设置渲染宿主（7 files，ADR-022）
│   ├── WeavePluginKit/                   # 纯插件契约层（零内核/具体插件依赖：清单、协议、Asset/Flow 模型）
│   ├── WeaveKernel/                      # 织枢微内核宿主（不含具体工具业务）
│   │   ├── StageHosts/                   # 织岛舞台、金纬（Weave Weft）悬带、游离织囊、贴屏浮窗与飞线（13 files）
│   │   ├── Registry/                     # PluginRegistry 与零开销插件启停调度
│   │   ├── Security/                     # CapabilityGate 权限门禁、雾隐护盾与安全诊断
│   │   ├── Shortcuts/                    # 全局热键注册（Carbon）与冲突检测
│   │   ├── Storage/                      # 原生 libsqlite3 FTS5 索引库（v2 schema）与 POSIX O_NOFOLLOW Blob 池
│   │   └── FlowEngine/                   # TaskEngine 异步任务引擎、预设执行、可配置编排器与规则建议（7 files）
│   ├── WeaveServices/                    # 平台基础设施适配器（粘贴板多表示、截图、OCR、缩略图、指针、触感等，11 files）
│   ├── DesignSystem/                     # 液态青玉视觉底座与插件统一 UI 组件库
│   │   ├── Tokens/                       # 双外观色彩（WCAG AA）、间距、同心圆角、字阶与动效令牌（5 files）
│   │   ├── Jade/                         # 玉材光学表面、交互控件与 122 枚代码驱动动态玉器图标体系（14 files）
│   │   ├── Icons/                        # 30 项系统 SF Symbols 安全回退映射与 8 枚专属功能图标封装
│   │   ├── Shaders/                      # 玉振水波与流光金线动效（含无 MetalToolchain 优雅回退）
│   │   └── Components/                   # NotchIslandShape、Liquid Glass 容器、12 大标准组件与图鉴共享件（16 files）
│   ├── Plugins/                          # 一切业务功能皆为物理隔离插件
│   │   ├── DeskPlugin/                   # 织台暂存席、网格/列表双视图、批量浮岛与跨应用拖放
│   │   ├── ClipboardPlugin/              # 剪贴板中枢、富文本双轨、OCR 搜图字、粘贴队列、智能分组与隐私拦截
│   │   ├── CapturePlugin/                # 多屏区域截图（⇧⌘6）、液态玻璃快览条、轻量标注与权限恢复
│   │   ├── FlowPlugin/                   # 织流预设执行（V0.2）与可配置串行工作流编排工坊（V0.3）
│   │   └── ArchiveConvertPlugin/         # 工具箱：安全 ZIP 预览解压（纯 zlib）与非破坏图片格式转换
│   └── Resources/
│       ├── Localizable.xcstrings         # 中英双语本地化字符串目录
│       └── Assets.xcassets/              # Brand V3 浅瓷青玉 AppIcon、20×18pt 菜单栏模板、主标、字标、专属图标与精选空态素材
├── Tests/
│   └── Unit/                             # 21 份非托管单元/契约测试套件（213 项测试）
├── poc/                                  # 独立技术可行性实验区（严禁生产工程直接 import，留存历史证据）
│   ├── notch-window/                     # M1a 刘海几何与状态机实验
│   ├── clipboard/                        # M1b 命名粘贴板与安全缓存实验
│   ├── screen-capture/                   # M1c ScreenCaptureKit 裁剪实验
│   ├── island-fusion/                    # 织岛顶边融合与掉帧实测实验
│   ├── drag-magnet/                      # 顶边文件拖近防抢焦实验
│   └── jade-workspace/                   # 青玉工作台视觉探索实验
├── design/                               # Brand V3 统一设计资产库、单一 manifest.csv 与 14 张 @2x 模块化原型库
│   ├── README.md
│   ├── assets/{branding,icons,patterns,textures,backgrounds}/
│   ├── prototypes/{island,desk,clipboard,capture,settings,flow,components}/
│   └── sources/{branding,icons,patterns,textures,prototypes}/
├── docs/                                 # 全中文产品、设计、微内核架构、决策（ADR-001~022）、插件开发规范（PLUGIN_DEV_GUIDE.md）与测试证据库
│   ├── decisions/
│   ├── product/
│   ├── design/
│   ├── engineering/
│   └── testing/{*.md,reports/}
└── .agents/skills/jade-icons/            # 仓库级动态青玉图标协作技能与校验脚本
```

---

## 2. 插件化模块单向依赖铁律（严防插件间私相授受）

1. **`WeavePluginKit` 处于依赖最底层**：仅导入 `Foundation`、`SwiftUI`（纯视图协议）与 `UniformTypeIdentifiers`，严禁导入 `WeaveKernel` 或任何具体插件。
2. **各 `Plugins/*` 之间 100% 物理隔离**：**严禁 `ClipboardPlugin` 直接 `import DeskPlugin` 或 `CapturePlugin`**！一切跨插件协同（例如「截图送入织台」、「选中剪贴板条目送入织流」）必须且只能通过 `PluginContext` / 宿主协调回调向 `WeaveKernel` 投递 `WeaveAsset` 或触发标准 `UTType` 动作完成！
3. **`WeaveKernel` 不反向依赖具体业务插件**：微内核只认识 `any WeavePlugin` 及贡献点协议；仅由最顶层组合根 `App/ApplicationController` 负责在启动时将内置插件实例注册进 `PluginRegistry`。
4. **`poc/*` 隔离红线不变**：实验验证成熟的算法须按微内核契约重构进入 `WeaveKernel`、`WeaveServices` 或对应 `Plugins/*` 目录，并补齐单元测试。

---

## 3. PoC 晋升六步法（`ARCHITECTURE.md` 第 6 节引用）

`poc/*` 代码进入正式工程前必须逐项满足：
1. 具备写明设备型号、系统版本与局限的真机证据；
2. 公开 API 与权限策略已被接受，降级方案已获批准；
3. 纯逻辑有单元测试，平台适配器有集成测试；
4. 夹具内无密钥、用户内容、真实截图或隐私路径；
5. 经评审的逻辑按本契约重构迁入对应模块，PoC 原样保留为历史证据；
6. 同步更新架构文档、ADR、测试矩阵与发布范围。
