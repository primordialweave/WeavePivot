# 开关雾隐后的织岛双翼回收

2026-12-11，Apple M4 Pro MacBook Pro（Mac16,8），macOS 27.2.1（26B131），Xcode 27.2（27B52）。内屏 1512 × 982 pt、2×，刘海避让区 185 × 32 pt。关联 `ISL-01/02/03`、`SIG-06`、`A11Y-01`，覆盖 `TC-ISL-01/02`、`TC-SIG-06` 和 `TC-A11Y-02` 的相关场景。

## 屏幕上实际发生的变化

旧版将雾隐开关和粘贴队列的启用开关都算作静默实况。清空队列后，队列可以保持启用，关闭雾隐也无法释放这部分宽度。另一个入口是金纬。它和普通悬停都需要双翼，但领口高度不同。关闭金纬时仅比较“是否有双翼”会漏掉这次布局切换。

| 原生窗口工况 | 修复前黑色机身 | 修复后黑色机身 |
|---|---|---|
| 鼠标在岛外，无任务，开启雾隐 | 314 × 32 pt | 185 × 32 pt |
| 雾隐开启，从轻量搜索按 Esc 或从完整展开上推收起 | 314 × 32 pt | 185 × 32 pt |
| 队列已启用且有 0 项，开启再关闭雾隐 | 314 × 32 pt | 185 × 32 pt |
| 雾隐开启，两项后台任务运行，随后全部完成 | 完成后仍是 314 × 32 pt | 运行时 314 × 32 pt，完成后 185 × 32 pt |
| 指针还在刘海内时关闭金纬 | 停留在金纬的 354 × 32 pt | 切换为悬停的 354 × 38 pt |
| 上一场景再将指针移出 | 185 × 32 pt | 185 × 32 pt |

![雾隐、空队列与金纬收起时的原生窗口实拍](mist-collapse-before-after.png)

两版均以独立 profile 加载生产 Debug 动态库和真实 `IslandPanel`。每版 90 个采样，其中 86 张按窗口编号截取，另 4 个隐藏于屏幕共享的采样仅记录几何。普通动效与减少动态效果均覆盖上述场景。夹具通过生产的面板取消动作、手势处理和金纬显隐回调送入合成事件。程序记录固定面板的几何，另按黑色像素实测人眼看到的轮廓。

另用隔离配置初始化 `ApplicationController(automated: true)`，通过实际快捷动作、金纬的 `reveal/dismiss` 回调和剪贴板队列订阅核对了 13 个状态，13/13 通过。从真实队列移除末项后，队列仍启用，织岛回到 185 × 32 pt，待插件刷新后也保持收起。这一组验证应用入口之间的数据传递，窗口像素由上面的原生窗口测试取得。[应用入口实测](../../../../../.build/island-mist-collapse-integration/checks.json)

在真实贴顶位置，用独立窗口完全遮住织岛，在遮挡期间改变队列或关闭金纬，然后只撤掉遮盖。首次可见采样及随后 1.5 秒、2.5 秒的采样均出现正确轮廓。挂入三项队列时为 314 × 32 pt，排空后为 185 × 32 pt。前后实拍与这组复验使用同一版代码。[逐场景测量及原始证据](../../../../../.build/island-mist-collapse-qa/README.md)

另一次将夹具移到内屏中部的普通动效测试，在增加队列后 620 ms 仍读到旧帧，当次未记录遮挡状态。独立的从未显示的窗口也能读到延迟更新的原生玻璃画面。真实贴顶窗口连续三轮和遮挡后被动显露的测试均通过。单凭用户截图无法判断当时的队列条数或指针位置。

**未执行（Not Run）** 包括真人触控板、物理外接无刘海屏、VoiceOver 朗读、120 Hz 逐帧跟踪与最低 macOS 26.0 实机。上表是原生窗口层验收。未在用户运行中的应用上切换雾隐或操作剪贴板。

## 变更与权限

- `IslandStageHost+PreviewAndAmbient.swift` 统一非空粘贴队列的条件，让静默实况只取运行任务、有内容的队列或可见插件实况。金纬每次真正显隐时按目标状态重算轮廓与命中区，生产监听模式下关闭金纬会取此刻的鼠标位置。
- `IslandStageHost+WidgetsAndShelf.swift` 在雾隐变化时重新核对静默布局。`IslandWingStatusView.swift` 复用队列条件。雾隐继续在已显露的右翼提示，并先于插件内容执行隐私过滤。`IslandStageHost+EventPipeline.swift` 也会在状态机收到首项任务或最后一项任务结束时更新静默布局。[织岛宿主](../../../../../WeavePivot/WeaveKernel/StageHosts)
- `IslandStageTests+CollarStatus.swift` 新增雾隐与空队列、金纬退出、末项任务结束三个回归。`IslandStageTests+WukongAndRake.swift` 为既有摆动用例固定了三张卡片的更新时间。规格与踩坑记录分别在 `WEAVE_ISLAND_SPEC.md` 和 `HANDOFF.MD`。[回归用例](../../../../../Tests/Unit/IslandStageTests+CollarStatus.swift) · [交互规格](../../../../design/WEAVE_ISLAND_SPEC.md)
- 采用已有 SwiftUI 过渡与公开 AppKit `NSEvent.mouseLocation`、`NSScreen` 和 `NSPanel`。布局更新由现有事件触发，新增定时器、后台监听与 TCC 权限均为零。修复不读取素材或写入用户记录。测试使用自有窗口、命名拖放板和合成数据。

## 验证与回滚

在旧代码上先运行两项新增回归，两项均失败，分别暴露了静默宽度和金纬收起后的几何错误。修复后这两项与另外三项相关断言组全部通过。

首次全量 XCTest 为 721/722。失败的摆动用例假设第二张卡始终排在中间。在修复前的动态库上固定三个更新时间为 1、2、2，实际顺序为 A、C、B，得到与失败完全相同的摆动幅度。改为 1、2、3 后，两侧相同。已修正测试夹具并保留原来的产品断言。[排序对照](../../../../../.build/island-mist-collapse-20261211-kvmmq332/wind-fixture-proof.log)

| 最终检查 | 实测结果 |
|---|---|
| 工程规范 | 自检通过，42 条规则扫描 390 份 Swift 文件及项目与字符串目录，0 违规。 |
| SwiftPM | 构建成功，86/86 通过。 |
| XCTest | 完整运行 722/722，0 失败、0 跳过。专项运行 5/5 通过。最终测试应用与实拍用的 Debug 动态库 SHA-256 相同。[最终 XCTest 汇总](../../../../../.build/island-mist-collapse-20261211-kvmmq332/final-summary.json) |
| 原生冒烟和空闲开销 | 分别以全新的 `CFFIXED_USER_HOME` 运行 Debug 应用 `--smoke`，三轮各 75/75，退出码均为 0。每轮第三个约 3 秒的空闲采样中，进程 CPU 依次为 0.0157%、0.0123%、0.0066%。 |
| 本地 Release | `.build/WeavePivot.app` 的主程序及 Worker 均包含 arm64 与 x86_64，严格签名校验通过。主程序 SHA-256 为 `c5af1bbdc29fc85da921dc0df7fc0ca87552b35938a37c7981994782b821e7e1`。 |

执行记录位于[本次构建目录](../../../../../.build/island-mist-collapse-20261211-kvmmq332)。以下命令从仓库根目录运行。Xcode 验收另外指定了独立的 DerivedData 与 xcresult 路径。

```sh
python3 scripts/check-engineering-standards.py --self-test
python3 scripts/check-engineering-standards.py
swift build
swift test
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO test
python3 scripts/wp.py build-local
codesign --verify --deep --strict .build/WeavePivot.app
```

要撤回本次源码、测试和规格改动，在仓库根目录反向应用基于任务开始时工作树的补丁。已在独立副本上逐字节验证 8 个文件的反向恢复和正向重放。构建目录内的 `previous-bundle/` 保留了本次替换前的试用包。可以用 `python3 scripts/wp.py build-local` 从恢复后的源码重建。

```sh
git apply -R .build/island-mist-collapse-20261211-kvmmq332/mist-collapse.patch
```
