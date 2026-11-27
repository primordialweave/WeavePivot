# 青玉组件图鉴验收记录

**验收源码** `04b1cdc`，分支 `codex/poc-notch-window`。从主窗口进入「设置 → 设计系统 → 组件」，或用 `⌘,` 打开独立设置窗口。五个分类中的控件可直接操作。场景组合用选择器或左右箭头切换；原来的 16 种字段与读数位于「表单联动预览」。

## 范围与证据

关联 `CORE-01`、`CORE-02`、`A11Y-01`，以及本地演示涉及的 `CLIP-01/02`、`DESK-01/02`、`CAP-01/02` 和 `TASK-01`。关联验证切片为 `TC-CORE-01/02`、`TC-CLIP-01`、`TC-DESK-01/02`、`TC-CAP-02/04`、`TC-A11Y-01/02`。本阶段验收对象为图鉴、共享组件与示例状态。业务页接入等待维护者确认。

| 范围 | 本轮直接核验 |
|---|---|
| 基础 · 动作与输入 | 原生窗口滚动 AX 树 **12/12 组**。包含四种按钮、图标动作、拆分菜单、链接、开关、三态复选、单选、稳定 ID 选择器、编辑、精确数值、标签及色样。忙碌按钮保持 81 × 34 pt；部分选中只影响当前范围，方向键跳过禁用项；两个同名候选用 ↓、回车选中第二个稳定 ID。 |
| 基础 · 导航与布局 | **8/8 组**。包含侧栏与页签、批量栏、响应式表单、可折叠组、可排序列表、详情与徽标、分栏检查器、路径与树。排序保留原选区；紧凑批量栏中的主操作可以直接点击，其他命令可从“更多”进入。 |
| 提示 | **4/4 组**。工具帮助、格式说明、字段校验及按需帮助气泡。无效规则聚焦错误字段，修正后可以提交。 |
| 反馈 | **7/7 组**。就地回执与轻提示、可撤销反馈、持续状态条、进度与加载占位、持久错误与重试、空／无结果／源缺失、权限恢复。重复操作只保留最新回执；收起反馈条后可从工具按钮撤销；覆盖取消、重跑、换位置与重检。 |
| 弹窗与浮层 | **7/7 组**。菜单和右键菜单、锚定选择、快速预览、编辑表单、破坏性确认、阻断警示、模拟文件及系统权限面板。空格开关预览，编辑器可输入空格和换行，嵌套帮助用两次 Esc 分层返回；清空确认初始焦点为取消。 |
| 场景组合 | **12/12 个**从正式设置路由依次打开并渲染。可校验输入、标签编辑、拖入目标、雾隐预览、可搜索选择、文件位置、快捷键录制、可操作提示条、精确数值、缩略图带、标注工具、图片输出参数。 |
| 已有图鉴 | **16/16** 个字段、**99/99** 个令牌、**110/110** 项图标与标识、**9/9** 种玉材及 **9/9** 个光学字段。复测图标样式、令牌搜索及明暗／高对比值。 |

场景中的普通编辑与输入法组字、去重和两步退格使用真实 AppKit 文本编辑器验证。拖入目标用公开拖放回调和私有命名拖拽板验证混合类型拒绝、拖离复位、两项接收及松手提交；键盘选择走同一接收逻辑。雾隐覆盖图片、标题及 AX 名称，临时查看只揭示单项。预览图像和可访问范围均实测为 692 × 142 pt。标注的四种工具连接实际绘制文档并支持撤销与重做；质量参数只在支持有损压缩时出现。位置选择可取消保留原值，录制器可拒绝占用组合、接受新按键及用 Esc 取消。文件预览还提供可选的重新定位动作；取消后仍显示缺失，选用合成文件后恢复就绪，雾隐及临时查看均隐藏该恢复入口。

## 构建与原生验证

设备为 MacBook Pro `Mac16,8`（arm64），macOS 27.2.1（26B131），Xcode 27.2（27B52）。以下命令从仓库根目录执行，`D=.build/component-library`。

| 命令 | 结果 |
|---|---|
| `xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath "$D/Debug" -parallel-testing-enabled NO -resultBundlePath "$D/Acceptance.xcresult" test` | **141 通过，0 失败，0 跳过**。包括窗口路由、受控编辑、选择与边界、雾隐、快捷键冲突、回执去重及安全确认。 |
| `"$D/Debug/Build/Products/Debug/WeavePivot.app/Contents/MacOS/WeavePivot" --smoke` | **53 通过，0 失败，0 跳过**。 |
| `xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Release -destination 'generic/platform=macOS' -derivedDataPath "$D/ReleaseDerivedData" 'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO build` | **BUILD SUCCEEDED**。本轮 Debug / Release 均为 0 Swift 编译警告。 |
| `codesign --verify --deep --strict --verbose=2 .build/WeavePivot.app`、`lipo -archs .build/WeavePivot.app/Contents/MacOS/WeavePivot` | 本地构建通过签名校验，含 `x86_64 arm64`。 |
| `python3 "$D/proof-runner/compile.py" "$D/Debug" "$D/evidence"` | 使用相同 Debug 对象及应用资源，隔离宿主驱动实际设置入口、点击、键盘、滚动和窗口渲染。两个入口、中英默认／最小窗口、强制实底回退及终止动画事务的预览均通过。编译产物中 328 个本轮 `gallery.*` 标识及 201 个既有图鉴标识，两种语言的值全部匹配。 |

本机证据在 `.build/component-library/`。全量测试结果为 `Acceptance.xcresult`，原生运行日志为 `verified-window.log`。分组验证记录位于 `evidence/foundation/current-native.log`、`evidence/presentations/final-live.log`、`evidence/presentations/additional-states.log`、`asset-proof/native-checks.log`、`asset-proof/window-checks.log`、`asset-proof/relocate/native-checks.log`。整窗截图在 `evidence/`。

**验证边界**　已核验 AX 树、键盘交互、应用内高对比与实底／减少动效回退渲染。人工 VoiceOver 朗读、实际切换系统级辅助功能开关、物理鼠标跨应用拖放、系统拼音候选窗实操、Intel 与 macOS 26.0 实机验收为 **未执行（Not Run）**。xcresult 保留既有织台 `DeskHubView.swift` 的 FocusState 运行时提示。

## 实现与提交

开工前五次本地提交记录了旧概念图归档（`dbc988b`）、剪贴板 Phase 3（`63513df`）、首版图鉴（`330699d`）、青玉样式修整（`99801db`）及完整提案与设计板（`f2ffef4`）。此后的八次代码提交为 `352b249`、`d03d508`、`6f3187a`、`fa8fe47`、`1221df3`、`80ba830`、`10e832a`、`04b1cdc`。

- 图鉴入口与路由在 `WeavePivot/App/DesignSystemSettingsPage.swift` 和 `GalleryComponentLibrary.swift`。场景分别位于 `GalleryDesktopExamples.swift`、`GalleryAssetScenesView.swift`、`GalleryFoundation{View,Navigation,Scenes}.swift`、`GalleryPresentation{Hints,Feedback,Overlays}.swift`。
- 共用组件新增 `DesignSystem/Components/JadeDesktopFields.swift`、`JadeFoundation{Controls,Layouts}.swift`、`JadePresentationComponents.swift`、`JadeAsset{TagEditor,DropTarget,Preview,EditingControls}.swift`。兼容扩展位于 `WeaveSearchAndBatch.swift`、`WeaveGuidanceComponents.swift`、`WeaveIslandAndTaskComponents.swift`、`DesignSystem/Jade/JadeControls.swift` 与 `JadeDisplayComponents.swift`。
- 工程和双语资源为 `WeavePivot.xcodeproj/project.pbxproj`、`WeavePivot/Resources/Localizable.xcstrings`。测试为 `Tests/Unit/Gallery{DesktopField,Asset,Foundation,Presentation}Tests.swift`、`Tests/Unit/JadeDesignSystemAndIconsTests.swift`。完整代码清单可运行 `git diff --name-only f2ffef4..04b1cdc`。
- 使用公开 SwiftUI 的布局、焦点、Canvas、菜单、popover 与 sheet，AppKit 的 `NSTextField`、`NSTextView`、窗口内 `NSEvent` 监听与 `NSDraggingDestination`，以及已有的本地标注文档和图片参数模型。图鉴操作只改临时样例；文件、授权、复制、清空和导出示例无需访问用户素材、系统通用剪贴板或全局热键注册。与 `f2ffef4` 比较，业务插件、内核、服务、业务设置页面调用点无推广改动。

**回滚**　本机执行 `.build/component-library/rollback.command` 将创建独立回滚提交并原子换回此前的 `.build/WeavePivot.app`。此前五个基线提交保留。仅需从源码还原此阶段时，可在干净工作区运行 `git revert --no-commit f2ffef4..04b1cdc`，核对后提交并重新构建。
