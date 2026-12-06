# 截图与录屏完成去向、长截图复制修复 · 2026-12-06

## 需求与范围

续接聊天「今天改了很多代码，你帮我跑一下全量测试」最后的明确需求：所有截图和录屏操作完成后默认到剪贴板与截图历史，修复长截图完成后点击复制没有进入剪贴板的问题。原聊天早先的全量测试已完成，后续修复中断在四个红色回归用例之后。

关联 `CAP-01 / CAP-02 / CLIP-01 / CLIP-02 / DESK-01 / DATA-01`，以及 `CAP-P1-06 / CAP-P3-01 / CAP-P3-04` 的现有实现；自动化覆盖 `TC-CAP-01 / TC-CLIP-02 / TC-CLIP-04 / TC-DATA-01` 的部分行为，不代表整项真人用例通过。

HEAD 为 `c07186e333282615805ace171aa3fd8bdf52c9d7`，工作树原有修改保留。原任务基线 `.build/capture-completion-20261206-102325/`；当前续跑证据 `.build/capture-completion-resume-20261206/`。

## 最终行为

- 区域、窗口、全屏、长截图及 inline 完成动作默认写本机剪贴板，并保存截图历史与剪贴板历史；明确收入织台时额外增加织台归属。既有用户主动配置的自动挂金纬行为仍保留。
- MP4、GIF、录屏裁剪和对比 GIF 走统一媒体发布，保留原始媒体类型与字节。历史通知不再重复写剪贴板。
- 长截图快捷卡与关闭全部面板接收非激活时的首次鼠标点击。复制失败显示中英错误，复制按钮保留卡片供重试；媒体复制失败仍保存可取回的历史。
- 完成结果捕获独立原图、渲染图、标注、仓储与生命周期代次；开始下一次截图不取消已经完成的保存，不把下一张图的标注混入旧结果。停用插件取消待执行发布，并抑制迟到的 UI 通知与复制。
- 剪贴板仅内存模式仍将剪贴板归属留在独立内存库；截图历史沿用主动持久化规则。清空剪贴板不会删除截图历史仍持有的原始媒体。

## 实际测试与构建

| 检查 | 结果 | 本地证据 |
|---|---|---|
| 原聊天修复前 4 个新回归 | 失败，exit 65；证明旧实现缺口 | `.build/capture-completion-20261206-102325/BeforeFix.xcresult` |
| 续跑首轮截图回归 | 68/69；旧泄漏断言仍错误假设完成后无历史 | `CaptureRegression.xcresult`、`capture-regression.log` |
| 最终完整 XCTest | **516/516，0 失败、0 跳过、0 预期失败**；用例执行 90.733 秒，含构建 137.90 秒 | `FullTests.xcresult`、`full-tests.log`、`xcresult-summary.json` |
| 截图套件 | 70/70，包含在上述 516 中 | `TaskCaptureDeskTests` |
| 应用层真实接线 | 生产图像/媒体 writer、独立内存剪贴板、列表刷新、复制一次及清理边界通过 | `BuiltInPluginUpgradesTests.testApplicationCaptureCallbacksCopyOnceAndRefreshIndependentHistories` |
| 工程规范与自测 | 35 条规则、264 Swift 文件、工程与双语资源，0 违规；负向自测/插件 CLI 自测通过 | `quick.log`、`standards-final.log` |
| 五模块 SwiftPM | Debug 编译通过、0 Swift 编译警告 | `quick.log` |
| 原生 Debug 应用与签名 | 构建、主包签名、最低系统与 worker 沙盒校验通过 | `native/` |
| 原生冒烟 | **74/74 × 3 轮**，各 exit 0 | `native/native-run-1..3.jsonl` |
| 负向控制 | 故意失败 1 项并 exit 1，符合预期 | `native/negative-control.jsonl` |
| 本地 Universal Release | 通过，arm64 + x86_64、最低 macOS 26.0、Hardened Runtime、worker 沙盒、安装后深度验签通过；0 Swift 编译警告，193.20 秒 | `local-release-build.log` |

六个 PoC 在原聊天已执行 **185/185**，见同日 `full-suite-031630/REPORT.md`。本次核对该报告对应的 116 个 PoC 文件 SHA-256，0 处变化，因此复用原证据，未重复执行；不把它们计入本次新跑的 516。

本次完整 XCTest 期间所有生产源码与测试文件无变化。之后仅修正了对比 GIF 成功提示的中英目的地文案（织台 → 截图历史），重新通过双语静态门禁；本地 Release 包含该文案。

### 新增回归

1. `testLegacyCaptureCopyWritesNamedPasteboardAndPreservesCaptureAfterHistoryClear`
2. `testScrollingQuickAccessCopySurvivesNextCaptureAndRestoresClipboardHistory`
3. `testTrimmedRecordingUsesBothHistoriesAndCopiesOriginalGIFBytes`
4. `testGeneratedAnimationsDefaultToBothHistoriesAndNativeClipboard`
5. `testQuickAccessCopyFailureKeepsCardAndRetryPublishesBothHistories`
6. `testShutdownCancelsQueuedCompletedCapturePublication`
7. `testGeneratedMediaKeepsMemoryOnlyClipboardOwnershipOutOfCaptureDatabase`
8. `testRecordingCopyFailureKeepsHistoryAndSuccessfulRetryClearsError`
9. `testApplicationCaptureCallbacksCopyOnceAndRefreshIndependentHistories`
10. `testQuickAccessCardAndCloseAllPanelsAcceptFirstMouseWhileInactive`

旧 `testCaptureCollectionFailurePreservesPreviewForRetry` 现在先证明默认归档存在，再核对失败收集不增加 Blob 占用且原字节完好；没有删除或放宽泄漏检查。

### 实际命令

从仓库根目录执行；每条完整 argv、退出码和耗时分别存于同名 JSON。

```sh
bash scripts/verify-all.sh --quick
python3 scripts/check-engineering-standards.py
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/capture-completion-20261206-102325/TestDerivedData \
  -parallel-testing-enabled NO -jobs 4 \
  -resultBundlePath .build/capture-completion-resume-20261206/FullTests.xcresult \
  test CODE_SIGNING_ALLOWED=NO
xcrun xcresulttool get test-results summary \
  --path .build/capture-completion-resume-20261206/FullTests.xcresult --format json
python3 scripts/verify-app.py --skip-tests --smoke-trials 3 \
  --evidence-dir .build/capture-completion-resume-20261206/native
bash scripts/build-local-app.sh
git diff --check
```

`verify-app.py --skip-tests` 仅复用上方已经完成的完整 XCTest；它生成的 environment 中临时测试路径并非本次测试证据，准确路径是 `FullTests.xcresult`。

## 警告、性能与实机边界

- 环境：MacBook Pro `Mac16,8`、Apple M4 Pro、24 GB、macOS 27.2.1（26B131）、Xcode 27.2（27B52）、Apple Swift 6.4.2；测试运行架构 arm64。
- 最终 XCTest、Debug 应用与 Universal Release 均 0 Swift 编译警告。Release 另有一条已签名 helper 跳过 strip 的构建提示，最终深度签名验证通过。xcresult 仍登记 **3 条既有 FocusState 运行时告警**，位于 `JadeControls.swift:105/776`；没有将它们冒充已解决或无害。
- Debug 冒烟每轮第三次空闲 CPU 为 **0.01081% / 0.04841% / 0.00570%**；九次整体采样 CPU 中位数 0.12538%，最大 4.65190%。第三样本符合 `<0.1%` 的 Debug 门禁，仍不是 Release 常驻能耗或 Instruments 发布性能验收。
- 独立代码复审未发现本次新增阻断问题。数据库事务若在停用之前已提交，不会反向删除已保存历史；停用会取消尚未完成的任务并抑制迟到通知和复制。

## 公开 API、权限与数据安全

使用已有公开 AppKit `NSPasteboard` / `NSPasteboardItem`、`NSHostingView.acceptsFirstMouse(for:)`、`NSSavePanel`，ImageIO、Swift Task 与现有 SQLite/Blob 存储；采集仍使用既有 ScreenCaptureKit/AVFoundation。未新增依赖、联网、后台服务或系统权限，未改外部原件删除逻辑。默认目的地变更来自维护者在原聊天的明确要求。

**测试隔离事件必须保留**：首轮 69 项中两条旧测试未注入 writer，新默认自动复制使它们可能写入合成图片到系统剪贴板。本轮没有事前备份，因此未读取或尝试恢复未知个人内容。随后已补齐所有测试中 `CaptureCoordinator` 构造的隔离 writer，最终完整 516 项及应用接线回归使用命名粘贴板或空写入器。不能声称整个首轮从未触碰真实剪贴板。

## 未执行（Not Run）

- 真人物理桌面首次点击、真实长页面采集与系统权限授权/拒绝/撤回、第三方软件实际粘贴 GIF/MP4、Finder 或聊天附件兼容。
- 系统级 VoiceOver、减少动态效果/降低透明度/高对比的人工切换；完整 XCTest 包含已有离屏与组件降级检查，不能替代真人验收。
- 外接多屏、物理刘海与混合 DPI、macOS 26.0 最低系统、Intel 真机运行。Universal x86_64 仅为编译与产物校验。
- TSan/ASan、数据库提交边界专门压力测试、Release 性能/能耗、Developer ID 公证、正式发布。

## 文件与回滚

本任务（含原聊天已落地部分）的文件清单：

- `Tests/Unit/BuiltInPluginUpgradesTests.swift`
- `Tests/Unit/M5HardeningAndSecurityTests.swift`
- `Tests/Unit/Phase4ConcurrencyAndLifecycleTests.swift`
- `Tests/Unit/TaskCaptureDeskTests.swift`
- `WeavePivot/App/ApplicationController+PluginWiring.swift`
- `WeavePivot/App/ApplicationController.swift`
- `WeavePivot/App/PluginServiceBrokers.swift`
- `WeavePivot/Plugins/CapturePlugin/CaptureCoordinator+CaptureAndInlineStage.swift`
- `WeavePivot/Plugins/CapturePlugin/CaptureCoordinator+ProjectsAndScrolling.swift`
- `WeavePivot/Plugins/CapturePlugin/CaptureCoordinator+WindowHelpers.swift`
- `WeavePivot/Plugins/CapturePlugin/CaptureCoordinator.swift`
- `WeavePivot/Plugins/CapturePlugin/CaptureQuickAccessPanel.swift`
- `WeavePivot/Resources/Localizable.xcstrings`
- `docs/product/PRD.md`
- `HANDOFF.MD`
- `docs/testing/reports/2026-12-06/capture-completion/REPORT.md`

本任务补丁相对原聊天开始时的快照生成，保留此前全部未提交工作；只回滚本次源码、测试与文档：

```sh
git apply -R .build/capture-completion-resume-20261206/capture-completion.patch
bash scripts/build-local-app.sh
```

反向补丁已通过 `git apply --reverse --check` 校验。构建产物不是源码补丁的一部分，回滚后需按上方命令重新构建。本次没有提交、推送或发布。

## 本地试用包

- 已原子更新 `.build/WeavePivot.app`（Universal Release，`WEAVE_DEV_UI=1`，本机 Apple Development 签名），安装后深度验签 exit 0，LaunchServices 唯一主注册指向该包。
- 主二进制 SHA-256：`93683a223aecc9dd51f74fdbb927bf09002b9ebf5ca8048f972d004d2b4f8be0`。
- 旧进程 PID 92988 在构建完成时仍运行，本轮未强行终止；从菜单栏退出织枢再重新打开此包，才会加载新版。
