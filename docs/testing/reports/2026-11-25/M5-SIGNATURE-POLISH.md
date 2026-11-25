# M5 Stage 2（V0.1 缩略图预览、离线 OCR、青玉贴屏与上下文微动作）实测报告

- **日期**：2026-11-25
- **分支 / 基线**：`codex/poc-notch-window`（基线本地提交 `c6779c7` 之上包含未提交的 M5 Stage 1 + Stage 2 全量增量）
- **实测环境**：MacBook Pro（`Mac16,8`，Apple M4 Pro，24 GB 内存），`macOS 27.2.1`（`26B131`），`Xcode 27.2`，`Swift 6.4.2`
- **关联需求与用例**：`DESK-01`、`CLIP-01`、`CAP-02`（离线 OCR）、`SIG-02`（实坐标归岛飞线）、`ADR-018 #4/#5`；`TC-DESK-01`、`TC-CLIP-01`、`TC-CAP-04`、`TC-SIG-02`、`TC-DIST-01`

---

## 1. 交付内容清单

1. **ImageIO 异步缩略图流水线与卡片质感修复**：
   - 新增 [ThumbnailService.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveServices/ThumbnailService.swift)：`actor ThumbnailService` 使用 `CGImageSourceCreateThumbnailAtIndex` 将图片异步下采样至 `<= 320px`，配合 128 条有界 LRU 内存缓存与 `~/Library/Caches/WeavePivot/Thumbnails/` 可选磁盘缓存（`--smoke` 走零落盘 `.memoryOnly`），外部路径接入 `PathSafetyGuard`。
   - 更新 [WeaveContentCards.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/DesignSystem/Components/WeaveContentCards.swift)：为 `AssetTile` 与 `ClipRow` 接入实时图片缩略图预览、雾隐遮罩下的实色隐私保护 veil、选中高亮边框、`⌘1…⌘9` 快捷键角标及上下文色块点。
   - 修复 [DeskHubView.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/DeskPlugin/DeskHubView.swift) 与 [CaptureHubView.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/CaptureHubView.swift) 中静态卡片误设 `isDragSource: true` 导致整体发灰（`0.65` 透明度）的视觉缺陷。

2. **本地离线 Vision OCR、青玉贴屏（Jade Pinning）与实坐标归岛飞线**：
   - 新增 [VisionOCRService.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveServices/VisionOCRService.swift)：基于 Apple `Vision` 框架 `VNRecognizeTextRequest`（`zh-Hans` / `zh-Hant` / `en-US`）的 100% 本地可取消 OCR 服务。
   - 新增 [JadePinWindow.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/JadePinWindow.swift)：包含 `JadePinOpacityModel`（滚轮调节透明度钳位 `0.25...1.0`）与置顶无边框 `JadePinnedWindow`（支持拖拽移动、鼠标穿透锁定、青玉描边与 `Esc` 关闭）。
   - 更新 [CaptureOverlayWindows.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/CaptureOverlayWindows.swift) 与 [CapturePlugin.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/CapturePlugin/CapturePlugin.swift)：截图预览浮条与「截图记录」右键菜单接入 **提字（OCR）**（经 `TaskEngine` 调度并支持织岛反馈）与 **贴屏（Pin）**（支持插件停用 `deactivate()` 一并销毁）；`onAssetCollected` 透传精确屏幕坐标 `CaptureRegion` 给 `ApplicationController`，触发 `SIG-02` 真坐标归岛飞线。

3. **灵犀上下文微动作与剪贴板极速键控**：
   - 新增 [AssetContextDetector.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/FlowEngine/AssetContextDetector.swift)：纯离线识别 `#RGB/#RRGGBB` 十六进制色值（生成 SwiftUI `Color(...)` 片段）、合法 JSON（`JSONSerialization` 格式化）与 `http`/`https` 网页链接。
   - 更新 [ClipboardHubView.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView.swift) 与 [ClipboardStore.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/ClipboardPlugin/ClipboardStore.swift)：补齐 `↑`/`↓` 选中 + `Return` 复制回填 + `⌘1…⌘9` 极速复制与单条上下文微动作入口。
   - 同步更新 [ApplicationController.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ApplicationController.swift)、[ShellViews.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ShellViews.swift)、[Localizable.xcstrings](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Resources/Localizable.xcstrings)、[ShellSmokeHarness.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ShellSmokeHarness.swift)（42 项）及 [project.pbxproj](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot.xcodeproj/project.pbxproj)。

---

## 2. 自动化实测输出

1. **基线门禁、调试构建、单元测试与 3 轮冒烟**：
   - 命令：`python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-25/m5-signature-polish/after` → **`exit=0`**
   - `build.log`：`exit=0`，**0** 条编译警告。
   - `tests.log`：`exit=0`，**72/72** 项单元测试全部通过（含 [M5SignatureFeaturesTests.swift](file:///Users/willxue/will/primordialweave/WeavePivot/Tests/Unit/M5SignatureFeaturesTests.swift) 3 项新增 + 全套共 72 项，耗时 `0.694s`），**0** 条编译警告。
   - 3 轮 `--smoke`：全部 **`42/42` Pass**（0 failed，0 skipped）；空载采样 CPU 为 `1.28%` → **`0.066%`** → **`0.029%`**，常驻内存约 **`148 MB`**（`155,025,408` 字节）。
   - 负向对照：预期 **`exit=1`**。

2. **Release 分发校验（`./scripts/package-release.sh`）**：
   - 结果：`exit=0`，**0** 条 Swift 编译器警告；`lipo -info` 为 `x86_64 arm64`，`otool -l` 双架构均为 `minos 26.0`，`codesign --verify --deep --strict` 输出 `valid on disk`、`satisfies its Designated Requirement`。

3. **安全与残留**：
   - `grep -rn "/Users/" WeavePivot Tests`：仅匹配 [SecurityGuards.swift#L63](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/Security/SecurityGuards.swift#L63) 的脱敏正则字面量。
   - `pgrep -fl WeavePivot`：0 残留 `--smoke` 进程（仅存先前打开的交互实例 `PID 86329`）。

---

## 3. 未执行（Not Run）的真机物理项
1. `AppleVisionOCRService` 在实机中文/英文混排截图上的真实识别准确率与取消体感。
2. `JadePinnedWindow` 实机置顶参考窗拖拽、触控板双指滚轮调透明度与鼠标穿透点击下方窗口。
3. 织台、截图记录与剪贴板卡片加载高分辨率 Retina 截图/外置大图时的真实视觉与雾隐遮罩交互、`SIG-02` 真坐标飞线轨迹、`Instruments` 与 `VoiceOver` 全流程走查及 Apple 公证上传。
