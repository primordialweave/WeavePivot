# 织枢 WeavePivot — 仓库目录结构与微内核插件边界契约 V2.1 正式定稿

> **文档版本**：V2.1 正式定稿（升级微内核与一切皆插件布局） · **最后更新**：2026-11-18 · **维护责任**：工程组
> **关联架构**：详见 [ARCHITECTURE.md](ARCHITECTURE.md) 与 [PLUGIN_ARCHITECTURE.md](PLUGIN_ARCHITECTURE.md)。

---

## 1. 标准仓库目录树（Microkernel + Plugins Canonical Layout）

```text
WeavePivot/ (仓库根目录)
├── README.md                             # [已落地] 项目总览、架构摘要与文档导航地图
├── AGENTS.md                             # [已落地] AI 协作开发强制行为契约
├── HANDOFF.MD                            # [已落地] 跨阶段工程交接与真实踩坑台账
├── verify-m0.py                          # [已落地] M0 原生壳层自动化编译/测试/签名校验脚本
├── WeavePivot.xcodeproj/                 # [已落地] 根原生 Xcode 工程与共享 Scheme
├── WeavePivot/                           # 正式生产应用源码根
│   ├── App/                              # [已落地] 应用入口、内置插件注册装配与启动引导
│   ├── WeavePluginKit/                   # [M2 创建] 纯插件契约层（零内核私有依赖）
│   │   ├── PluginManifest.swift          # 插件元数据、版本与细粒度能力枚举
│   │   ├── WeavePlugin.swift             # 生命周期协议与六大舞台贡献点 Trait 协议
│   │   └── AssetAndFlowModels.swift      # 跨插件流通的统一 WeaveAsset 与织流算子契约
│   ├── WeaveKernel/                      # [M2–M3 创建] 织枢微内核宿主（不含具体工具业务）
│   │   ├── StageHosts/                   # 三大空间舞台：IslandStageHost / HubStageHost / OverlayStageHost
│   │   ├── Registry/                     # PluginRegistry、零开销启停调度与能耗治理器
│   │   ├── Security/                     # CapabilityGate 权限门禁与「雾隐隐私护盾」全局状态
│   │   ├── Storage/                      # SQLite/SwiftData 索引库与 POSIX 安全 UUID Blob 缓存池
│   │   └── FlowEngine/                   # 基于 UTType 自动匹配串联插件算子的异步管道引擎
│   ├── DesignSystem/                     # [M2 创建] 液态青玉视觉底座与插件统一 UI 组件库
│   │   ├── Tokens/                       # 色彩、字阶、同心圆角与标准动效令牌
│   │   ├── Shaders/                      # Metal 着色器（玉振水波涟漪、刘海边缘织结流光）
│   │   └── Components/                   # NotchIslandShape、GlassEffect 封装与 12 大标准组件
│   ├── Plugins/                          # [M2–M6 按里程碑渐进创建] 一切业务功能皆为独立插件
│   │   ├── DeskPlugin/                   # [M4/V0.1] 织台暂存席、顶边磁吸与游离织囊插件
│   │   ├── ClipboardPlugin/              # [M3/V0.1] 剪贴板历史、多表示回退、iPhone 连携与固定短语插件
│   │   ├── CapturePlugin/                # [M4/V0.1] 区域截图与（Could/V0.2）青玉贴屏插件
│   │   ├── VisionOCRPlugin/              # [V0.1 Could / V0.2] 端侧离线 Vision 识字插件
│   │   ├── ArchiveConvertPlugin/         # [M6/V0.2] 安全 ZIP 预览解压与 ImageIO 格式转换插件
│   │   └── ExtensionBridge/              # [M7/V0.3+] ExtensionKit 与 JavaScriptCore 外部扩展宿主桥
│   └── Resources/
│       ├── Localizable.xcstrings         # [已落地] 中英双语字符串目录
│       └── Assets.xcassets/              # [M2 创建] 品牌 AppIcon、20×18pt 菜单栏模板与专属图标
├── Tests/
│   ├── Unit/                             # [已落地] 微内核状态机、几何、权限门禁与插件纯逻辑测试
│   ├── Integration/                      # [M3–M4 创建] 插件热插拔、零开销停用、存储事务与多表示集成测试
│   └── UI/                               # [M4–M5 创建] 键盘焦点、无障碍与降低透明度回归测试
├── poc/                                  # [已落地] 独立技术可行性实验区（严禁生产工程直接 import）
│   ├── notch-window/                     # [已落地] M1a 刘海几何与状态机实验
│   ├── clipboard/                        # [已落地] M1b 命名粘贴板与安全缓存实验
│   └── screen-capture/                   # [已落地] M1c ScreenCaptureKit 裁剪实验
├── design/                               # [已落地] 品牌 V2、Batch 01/02 源资产与 14 张 @2x 模块化原型库
│   ├── prototypes/{island,desk,clipboard,capture,flow,settings,plugins}/
│   ├── assets/{branding,icons,patterns,textures,backgrounds,animations}/
│   └── sources/{branding,batch01,batch02,prototypes,legacy-concepts}/
└── docs/                                 # [已落地] V2.1 正式定稿全中文产品、设计、微内核架构与测试文档库
```

---

## 2. 插件化模块单向依赖铁律（严防插件间私相授受）

1. **`WeavePluginKit` 处于依赖最底层**：仅导入 `Foundation`、`SwiftUI`（纯视图协议）与 `UniformTypeIdentifiers`，严禁导入 `WeaveKernel` 或任何具体插件。
2. **各 `Plugins/*` 之间 100% 物理隔离**：**严禁 `ClipboardPlugin` 直接 `import DeskPlugin` 或 `VisionOCRPlugin`**！一切跨插件协同（例如「截图送入织台」、「选中织台图片调用 OCR」、「织流串联截图→OCR→翻译」）必须且只能通过 `PluginContext` 向 `WeaveKernel` 投递 `WeaveAsset` 或触发标准 `UTType` 动作完成！
3. **`WeaveKernel` 不反向依赖具体业务插件**：微内核只认识 `any WeavePlugin` 及六大贡献点协议；仅由最顶层组合根 `App/ApplicationController` 负责在启动时将内置插件实例注册进 `PluginRegistry`。
4. **`poc/*` 隔离红线不变**：实验验证成熟的算法须按微内核契约重构进入 `WeaveKernel` 或对应 `Plugins/*` 目录，并补齐单元测试。

---

## 3. PoC 晋升六步法（2026-11-19 自 V1.2 契约恢复，`ARCHITECTURE.md` 第 6 节引用）

`poc/*` 代码进入正式工程前必须逐项满足：
1. 具备写明设备型号、系统版本与局限的真机证据；
2. 公开 API 与权限策略已被接受，降级方案已获批准；
3. 纯逻辑有单元测试，平台适配器有集成测试；
4. 夹具内无密钥、用户内容、真实截图或隐私路径；
5. 经评审的逻辑按本契约重构迁入对应模块，PoC 原样保留为历史证据；
6. 同步更新架构文档、ADR、测试矩阵与发布范围。
