# 织台四阶段开发验收

2026-12-10，Apple M4 Pro / Mac16,8，24 GiB，macOS 27.2.1（26B131），Xcode 27.2（27B52），Swift 6.4.2。基线为 `main` 的 `a808bcd` 加上任务开始时已有的工作区改动。完整本地证据目录为 `.build/desk-roadmap-20261210-160522/`，下文简称证据目录。38 份本次变动的源码、测试和字符串目录有独立的文件摘要。[文件清单与 SHA-256](source-sha256.json)

## 桌面与组件验收

| 场景 | 实际验证方式与结果 |
|---|---|
| 列表多选拖到 Finder，`TC-DESK-02/03` | 隔离的生产 `DeskHubView` 窗口中实际选中三份文件，从中间一行拖往 Finder 临时文件夹。接收三份，SHA-256 逐一相同，原件与原选区均保留。记录在证据目录的 `desktop/finder-transfer.json`。 |
| Finder 反向拖入，`TC-DESK-01` | 首次实屏复测发现 Finder 的三份 TXT 被当作正文。修正后从 Finder 一次拖入三份 TXT 和一张 PNG，三份文件和一项图片都保留外部引用。SwiftUI 提供的内容表示由原生拖放板上的文件 URL 校正。修复前后对照见 `desktop/finder-inbound-before-fix.json` 和 `desktop/finder-inbound-native.json`。专项回归另覆盖一次 257 份文件和不支持的表示。 |
| 混合素材跨进程收发，`TC-DESK-01/02/04` | 从独立 AppKit 源窗口验证多表示，再从真实 Chrome 本地测试页选中文字、拖锚点和图片。织台全选后拖到另一进程，接收端按画布顺序收到文字、图片、链接，文本和 URL 逐字正确，164 字节 PNG 与源图哈希相同。ego lite 的测试窗口未接到桌面拖动事件，浏览器复验使用独立 Chrome 临时配置。见 `desktop/browser-roundtrip.json`、`desktop/browser-inbound-final.json`、`desktop/received-mixed.json`。 |
| 工作集完整操作，`DESK-02 / DATA-01` | 在真实窗口从所选三项创建工作集，输入名称，移动第一项，返回后通过系统辅助功能树中的工作集行重新打开。点击「在织台取用」后选中三项，顺序为链接、图片、文本。见 `desktop/workset-result.json`。另用持久化旧库夹具验证关闭再打开、跨集合复用、解散、并发追加及非织台素材整批拒绝。 |
| 大库、别名和失效引用，`TC-DESK-04 / TC-DATA-02` | Xcode 用例覆盖多页去重、1,020 项有序定位、1,201 项全选、从其他页面查词中片段并打开旧项、保留检索正文、并发改名冲突和迟到的文件可达性检查。合成引用重定位后可再次查询。 |
| 织流交付，`FLOW-01/02 / DESK-02` | 通过生产控制器两次运行同一织方，实际点击两个完成提示，分别看到各自的原稿与成品。完成时前台应用和键盘焦点保持，第一轮点击「在织台选中」后只选中对应产物。雾隐关闭第二轮详情，解除后经生产历史处理函数打开第一轮。见 `flow-ui/run1/result.json` 及同目录五张窗口截图。Xcode 回归另覆盖错误来源、重复 ID、未写回、失败、跳过、产物移除，以及右键两种交付方式的输入顺序。 |
| 无障碍与雾隐，`TC-A11Y-01/02 / TC-SIG-06`（部分） | 实屏检查工作集名称及操作按钮在系统辅助功能树中可访问，键盘输入名称，网格支持 ⌘A。AppKit 窗口回归覆盖重新打开工作集后的取用和雾隐立即关闭对话框。 |

**未执行（Not Run）** 包括人手使用 VoiceOver 完成全流程、工作集与产物页在系统「减少动态效果 / 降低透明度」下的逐屏目验、物理外接盘断开与重连、真实业务数据的跨天试用、Intel 实机和最低 macOS 26.0 实机运行。

## 性能

在三次独立 Debug 进程中各建本地持久化库，包含 1,000 条短文本和 200 个文件引用。删除其中 100 个临时文件，核对检出的失效项。计时范围为仓库就绪后的数据层操作，系统文件缓存按系统默认管理。

| 中位数 | 读首批 100 条 | 追加 100 条 | 加载其余十页 | 织台搜索最旧项 | 联合搜索 | 打开远端页结果 | 检查 200 个引用 |
|---|---:|---:|---:|---:|---:|---:|---:|
| 毫秒 | 1.590 | 0.559 | 6.239 | 0.308 | 0.533 | 0.140 | 4.425 |

独立采样进程的 RSS 从 12.28–12.30 MiB 到最后一个采样点的 19.03–19.06 MiB。完整窗口绘制、连续内存峰值和实体断盘延迟未测。方法、复跑程序和三次原始结果在证据目录的 `discovery-perf/`。

## 代码、权限与数据

- **织台。** `Plugins/DeskPlugin/` 下的 `DeskStore.swift`、`DeskPlugin.swift`、`DeskHubView.swift`、`DeskHubView+InspectorAndSheets.swift` 及新增的 Discovery、Transfer、Worksets、RunResults 文件接入生产入口。两份资源目录补了中英文案。[织台插件](../../../../../WeavePivot/Plugins/DeskPlugin)
- **仓储。** `SQLiteAssetRepository+DeskWorksets`、`+DeskDiscovery`、`+Queries`、`+UpdatesAndProjects`、`+SchemaAndMigrations` 实现有序成员、索引查找、分页、条件更新与旧库兼容。在现有 v7 素材库增加两张关系表，写入在事务中完成。移出集合只改关系，移出织台会移除集合引用，磁盘外部原件不受影响。[仓储](../../../../../WeavePivot/WeaveKernel/Storage)
- **宿主与织流。** `ApplicationController`、`+PluginWiring`、`+FlowAndStageSync`、`ShellViews`、`FlowHubView` 及检视栏、`FlowPresetRunner`、`WorkflowOrchestrator` 及其执行和模型文件将有序选区和单次运行回执接到工坊、完成提示和历史。`JadeToastPresenter` 支持非激活完成提示中的操作，`JadeModal` 同步窗口的辅助功能设置。[织流引擎](../../../../../WeavePivot/WeaveKernel/FlowEngine)
- **系统交互。** 使用公开的 AppKit 拖放、`NSPasteboard`、`NSItemProvider`、`UTType`、ImageIO、SwiftUI 与系统 SQLite。批量复制沿用宿主的本机写板和自写过滤。用户发起的拖放和工作集操作均在本机处理，不新增 TCC 权限、网络服务或后台轮询。隔离夹具只使用合成的内容与临时目录。
- **新增测试。** `Tests/Core/DeskWorksetTests.swift`、`Tests/Unit/DeskTransferTests.swift`、`DeskDiscoveryTests.swift`、`DeskFlowResultsTests.swift`、`JadeDesignSystemAndIconsTests+DeskWorksets.swift`。[工作集持久化测试](../../../../../Tests/Core/DeskWorksetTests.swift) · [应用层测试](../../../../../Tests/Unit)
- **并发边界。** 另一个应用实例移除工作集的最后一个成员后，点击「在织台取用」会清除旧选区并保留对话框。用两个连接到同一数据库的仓储验证了上一组选中素材不会被意外交付。

## 复跑与回滚

| 检查 | 结果 | 证据目录内文件 |
|---|---|---|
| 工程门禁 | 自测通过，42 条规则扫描 385 个 Swift 文件及工程、文案，0 违规 | `standards-self.log`、`standards.log` |
| SwiftPM | 全部模块编译通过，0 个 Swift 编译警告。86/86 项核心测试通过 | `swift-final-build.log`、`swift-final-test.log` |
| Xcode | 708/708 项通过，0 失败、0 跳过、0 预期失败。含本次新增的 15 项应用侧回归，核心测试另有 3 项工作集回归 | `Full2.xcresult`、`full-final-summary.json`、`xcode-full2.log` |
| 原生冒烟 | 隔离配置逐次启动 Debug 应用，3 轮均为 75/75，进程均返回 0 | `smoke-final/run-1.log` 至 `run-3.log` |
| 本地 Release | Universal 主应用和 Worker 架构、最低系统、Hardened Runtime 与签名校验通过。另执行 `codesign --verify --deep --strict` | `local-release-final.log`、`release-proof.json` |

本地版本为 0.1.1。主二进制 SHA-256 为 `846d7197c31f440e32f0b4730f60d1853c844ed0452b82532d5f7ff466dc8dfa`。本次未提交公证或公开发布版本。

在仓库根目录运行以下验收命令。实际运行的 Xcode 命令另指定了证据目录内的 DerivedData 与 xcresult 路径。

```sh
python3 scripts/check-engineering-standards.py --self-test
python3 scripts/check-engineering-standards.py
swift build
swift test
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO test
python3 scripts/wp.py build-local
```

源代码回滚使用 `git apply -R .build/desk-roadmap-20261210-160522/changes.patch`。补丁基于开工前的工作树快照，包含本次新增文件和本次对既有文件的改动。试用包为 `.build/WeavePivot.app`，原试用包备份在证据目录的 `previous-bundle/`。旧版本可以打开现有 v7 素材库，不需要清理数据库或用户文件。
