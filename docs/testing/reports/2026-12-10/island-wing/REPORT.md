# 织岛左右翼与紧凑搜索栏验收

2026-12-10，Apple M4 Pro MacBook Pro（Mac16,8），macOS 27.2.1（26B131），Xcode 27.2（27B52）。关联 `ISL-01/02/03`、`A11Y-01` 与 ADR-030。基线为 `a808bcd` 加上这次修复开工时已有的工作区改动。

## 左翼悟空和右翼状态

只要顶领显露，悟空就占据左翼。此前经典与金箍禅意模式在移出指针时会撤掉头像，旧的品牌徽记随即露出来。修复让顶领和头像共用同一块布局区域，指针进入和移出只更新交互反馈。完全收起时，独立栖位由伴侣模式和自动隐藏设置决定。[现行织岛规格](../../../../design/WEAVE_ISLAND_SPEC.md)

| 验收场景 | 观察 |
|---|---|
| 紧凑和完整展开后移出指针，关联 `TC-ISL-01/02` | 同一内屏几何下，基线和修复后各取 28 张隔离原生窗口截图。修复前能复现经典、金箍禅意两种模式换成品牌图标。修复后两种模式在两个展开级别均保留悟空。另在普通动效下移动系统指针，早、中、晚三个采样时段均可见头像。 |
| 雾隐、后台任务、粘贴队列与插件实况，关联 `ISL-03` | 启用雾隐时右翼显示雾隐。7 项任务在悟空模式显示三个金点与数字 7。再启用 3 项粘贴队列，宽度允许时三种状态可并排显示。雾隐过滤插件标题和读数。多个状态占用右翼时，完整展开仍有枢台、货架、动态三个直接切舱入口。 |
| 无刘海屏布局，关联 `TC-ISL-03` | 用模拟无刘海几何检查 7 种布局，覆盖静默实况、紧凑、搜索、拖放、两种结果及异常。检查头像边界、状态栏、搜索与拖放目标的相对位置。 |
| 辅助功能和耗时，关联 `TC-A11Y-02`、`TC-PERF-01` | 辅助功能树确认三种伴侣模式移出指针后，头像与状态位于摄像头两侧。按实例开启减少动态效果和降低透明度后检查静态画面。所有状态撤去后物理模型结束逐帧请求。三轮 Debug 冒烟的第三个约 3 秒空闲采样分别为进程 CPU 0.014%、0.017%、0.012%。 |

![经典模式移出指针、雾隐与任务位置的原生窗口前后对照](collar-comparison.png)

实拍夹具展示生产 `IslandStageView`，采用内屏实际的 1512 × 982 pt、2× 与 185 × 32 pt 摄像头避让区。截图按独立窗口编号取得。常规动效及状态叠加另有 11 个样本。**未执行（Not Run）** 包括物理外接屏热插拔、系统 VoiceOver 真人朗读、120 Hz 逐帧呈现、整机能耗、Intel 和最低 macOS 26.0 实机运行。

## 第二张截图的红框

从收起态按默认的 `⌥Space` 可进入图中的轻量展开搜索态。搜索框右侧依次有剪贴板、截图、织台三个快捷按钮。红框圈住最后一个按钮和状态副岛所在的边缘。

| 从左到右 | 显示条件与操作 |
|---|---|
| 「织台」叠层图标与金色短线 | 轻量展开时，该快捷按钮固定使用强调样式，底部绘制 8 × 2 pt 金线。点击打开或置前织枢主窗口。[按钮与快捷动作](../../../../../WeavePivot/WeaveKernel/StageHosts/IslandCompartmentViews.swift) |
| 灰色竖胶囊 | 状态副岛出现时，玻璃材质在主岛右缘绘制一个宽 14 pt 的过渡锚点，供副岛出现和收回时使用。锚点不接收点击。开启降低透明度、增强对比度或使用「纯曜玄黑」时省略锚点。[玻璃材质](../../../../../WeavePivot/DesignSystem/Components/IslandOpticalEffects.swift) |
| 外侧圆钮 | 状态副岛有独立的点击动作。图中显示雾隐，点击打开织岛的「枢台」。运行中的任务和粘贴队列优先使用此位置，分别打开「动态」和「货架」。完整展开时副岛收起。[显示条件与点击动作](../../../../../WeavePivot/WeaveKernel/StageHosts/IslandStageHost+PreviewAndAmbient.swift) |

以最终 Debug 构建重复拍摄普通玻璃下的雾隐状态。两次锚点区的 1,568 个像素逐通道相同。灰块中心 RGB 为 `(80,81,82)`，同一位置在降低透明度时为 `(9,9,11)`，在「纯曜玄黑」时为 `(10,10,12)`。三种雾隐画面中外侧圆钮的位置相同。无活动状态时灰块和圆钮都收起。三个控件的对应实现也已与开工快照逐一核对。

![轻量展开时普通玻璃、降低透明度、无活动状态与纯曜玄黑的同位置对照](anchor-comparison.png)

## 构建、权限与回滚

双翼修复涉及 `WeaveKernel/StageHosts/` 下的 `IslandBlackGoldBentoViews.swift`、`IslandCompartmentViews.swift`、`IslandGeometry.swift`、`IslandStageView.swift`、`IslandWingStatusView.swift` 和 `IslandWukongStageOverlay.swift`。新增回归文件为 `Tests/Unit/IslandStageTests+CollarStatus.swift` 和 `IslandStageTests+DetachedCompanion.swift`。对应文档为 `DECISIONS.md`、`WEAVE_ISLAND_SPEC.md`、`HANDOFF.MD` 及本报告。

界面沿用公开的 SwiftUI 布局、Canvas、Liquid Glass 和 AppKit 窗口 API。应用此次权限增量为零。测试用合成素材、隔离配置和命名拖放板，窗口截图只取测试窗口。右翼所用的状态来自本地宿主，雾隐期间仅提供允许展示的状态与计数。

| 实际命令 | 结果 |
|---|---|
| `python3 scripts/check-engineering-standards.py --self-test`、`python3 scripts/check-engineering-standards.py` | 自检通过，42 条规则扫描 390 个 Swift 文件及项目和文案，0 违规。接续时已重跑。 |
| `swift build`、`swift test` | 构建成功，86/86 项通过。接续时已重跑。 |
| `xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO test` | 全量 719/719，0 失败、0 跳过。运行时另指定独立 DerivedData 和结果包。接续时以 `xcresulttool` 重新读取 `Final.xcresult`。 |
| Debug 可执行文件 `--smoke` | 每轮使用独立的 `CFFIXED_USER_HOME`。3 轮各 75/75，退出码均为 0。 |
| `python3 scripts/wp.py build-local`、`codesign --verify --deep --strict .build/WeavePivot.app` | 本地 Release 含 arm64、x86_64，签名校验通过。接续时复核架构、签名与主程序 SHA-256。 |

397 份已记录的源码、测试、字符串、Metal 与 plist 文件摘要与最终构建记录相符。原生窗口夹具所用 Debug 动态库与全量 XCTest 的产物摘要相同。本地 Release 主程序 SHA-256 为 `b26ebc9349098c3d43da168967ed7424d62eb591900a1ed890f2acabcc156cc3`。

本机保留了[完整运行记录](../../../../../.build/island-wing-fix-20261210-212149)与[窗口截图、测量和夹具](../../../../../.build/island-wing-qa)。需要撤回此轮源码、测试及规格改动时，在仓库根目录执行下列命令。补丁按开工时的工作树制作。已在独立副本上反向应用并逐文件比对，11 份文件均恢复至开工状态。随后正向重放也与交付内容逐字节一致。

```sh
git apply -R .build/island-wing-fix-20261210-212149/island-wing.patch
```

需要重新生成试用包时执行 `python3 scripts/wp.py build-local`。修复前的本地试用包备份在运行记录目录的 `previous-bundle/`。
