# 07 · 开发与编码强制规范索引（Development Standards）

> **单一真源原则**：织枢已在 `docs/design/` 与 `docs/engineering/` 建立完整分域规范并由 `scripts/check-engineering-standards.py` 强制机检。本文汇总核心契约与查阅入口，不重复抄写细则。

## 1. 四大强制工程标准权威入口

1. **青玉 UI、五层表面与缺图必生标准**：[JADE_UI_STANDARD.md](../design/JADE_UI_STANDARD.md)（机检规则 `JUI-01 ～ JUI-15`）
   - 业务视图严禁回退原生 `Divider()`、`ProgressView()`、`DisclosureGroup`、`Picker`、`Slider`、`.alert`、`.help`、`Image(systemName:)` 或无青玉样式的 `Toggle`；
   - 严格遵循 `L0 物理刘海 (#000000) → L1 .floatingGlass → L2 .shell(20–22) → L3 .card(15–18) → L4 .inset(9–15)` 表面嵌套；
   - 宽容器内 `JadeDropdown` 与 `JadeSegmentedControl` 必须显式限宽；缺图标必须通过 `.agents/skills/jade-icons` 生成并跑过 `python3 scripts/wp.py icons`（`verify_jade_icons.py`）。
2. **动效、帧率与空闲零功耗标准**：[MOTION_STANDARD.md](../design/MOTION_STANDARD.md)（机检规则 `MOT-01 ～ MOT-05`）
   - 严禁 `Canvas(rendersAsynchronously: true)`、`TimelineView`、空闲常驻 `Timer` 或业务层 `.repeatForever`；一切动效必须响应 `accessibilityReduceMotion`。
3. **Swift 6 内核并发、存储与 TCC 权限标准**：[SWIFT_BACKEND_STANDARD.md](../engineering/SWIFT_BACKEND_STANDARD.md)（机检规则 `BKD-01 ～ BKD-07`）
   - `WeavePluginKit` 与非 `StageHosts` 内核零 UI 导入；`BKD-03 = 0` 零跨插件耦合；零私有 API、零未审批联网、零裸 `print()`；
   - 先校验完整载荷再调用 `NSPasteboard.prepareForNewContents`；外部用户原文件 100% 非破坏性保护；错误写日志前必过 `LogRedactor.redact(...)`。
4. **测试隔离与中英双语对齐标准**：[TESTING_AND_L10N_STANDARD.md](../engineering/TESTING_AND_L10N_STANDARD.md)（机检规则 `TST-01 ～ TST-03`、`L10N-01 ～ L10N-02`）
   - 单测严禁触碰 `NSPasteboard.general`、真实登录钥匙串或裸调 `NSWindow.close()`；
   - `Localizable.xcstrings` 简中与英文 100% 齐备且零悬空引用，外部插件自有文案统一走 `localizedPluginText(..., pluginID:)`。

## 2. 本地交付前必跑四联门禁

```bash
python3 scripts/check-engineering-standards.py
python3 scripts/weave-plugin.py --self-test
swift build && swift build -c release
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -destination 'platform=macOS,arch=arm64' test
```
