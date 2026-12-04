# 织枢 WeavePivot — 测试编写与中英双语强制标准（Testing & L10n Standard）

> **文档状态**：正式强制标准（V1.0） · **最后更新**：2026-11-29
> **上位权威**：[AGENTS.md](../../AGENTS.md) · [TEST_PLAN.md](TEST_PLAN.md) · [HANDOFF.MD](../../HANDOFF.MD)
> **自动化门禁**：[scripts/check-engineering-standards.py](../../scripts/check-engineering-standards.py)（`TST-01..02`、`L10N-01..03`）与 `EngineeringStandardsComplianceTests`

---

## 1. 四层工程诚实汇报纪律

任何任务交付报告必须严格区分以下四个事实层级，**严禁越级宣称**：

1. **已编写代码**：精确列出变更文件与关联需求 ID / `TC-*`。
2. **已编译通过**：注明配置（Debug / Universal Release）、架构切片（`arm64` / `x86_64`）与 Swift 编译器警告数（要求 `0`）。
3. **自动化测试已通过**：写明实际执行的 `xcodebuild test`、`--smoke`、静态门禁脚本及离屏渲染核验的确切数字（通过/失败/跳过/耗时/空转 CPU）。
4. **真机物理桌面已验证**：仅当真实人类在物理屏幕完成目视/实体键鼠/TCC 弹窗操作后方可声明；未执行项一律如实标为 **未执行（Not Run）**。

---

## 2. 单元测试与 AppKit 宿主测试六大铁律

1. **严禁测试触碰用户真实 `NSPasteboard.general`（`TST-01`）**：
   - 所有剪贴板读写与监听测试必须构造独立命名粘贴板 `NSPasteboard(name: .init("com.willxue.pw.weavepivot.test.\(UUID().uuidString)"))`，绝不读取或污染开发机剪贴板。
2. **严禁对默认 `NSWindow` 直接调用 `window.close()`（`TST-02`）**：
   - AppKit `NSWindow.isReleasedWhenClosed` 默认值为 **`true`**；在 `XCTest` 中调用 `window.close()` 会与 ARC / `XCTMemoryChecker` 发生二次释放崩溃（`EXC_BAD_ACCESS` in `objc_release`）。
   - 凡在测试中创建 `NSWindow`（非已自设 `isReleasedWhenClosed = false` 的专用子类），必须复用 `makeHostWindow`，显式设置 `window.isReleasedWhenClosed = false` 并使用 `defer { window.orderOut(nil) }`。
3. **测试与开发包 `DerivedData` 物理隔离**：
   - `xcodebuild test` 会向宿主副本注入调试/测试权限；运行测试必须使用独立 `-derivedDataPath`（如 `.build/.../TestDerivedData`），与开发包 `AppDerivedData`、发布包 `ReleaseDerivedData` 彻底隔离。
4. **Swift 6 异步断言提值规范**：
   - 严禁在 `XCTAssertEqual(await ...)` / `XCTUnwrap(await ...)` 等 autoclosure 参数内直接写 `await`；须先 `let value = await ...` 再断言。
5. **测试夹具零真实隐私与独立临时目录**：
   - 所有文件/SQLite/配置测试必须在 `FileManager.default.temporaryDirectory` 创建唯一 UUID 子目录并在 `defer` 中清理；测试文本与样例图片不得包含真实个人隐私数据。
6. **测试宿主须显式初始化 `NSApplication.shared`**：
   - 离屏窗口/无障碍树遍历测试在构造 `NSHostingController` / `NSWindow` 前必须调用 `_ = NSApplication.shared`。

---

## 3. 原生 `--smoke`、离屏截图与本地试用包更新铁律

1. **`--smoke` 仅在 `#if DEBUG` 下编译，严禁对 Release `.app` 执行 `--smoke`**：
   - Release 二进制不含 `--smoke` 退出钩子，直接执行会作为常驻交互应用挂起不退。Release 产物应使用 `lipo -archs`、`codesign --verify --deep --strict --verbose=2`、`shasum -a 256`、`nm`/`plutil` 包内校验与真人重启验证。
2. **原生 `--smoke` 退出码必须来自 RunLoop 正常返回**：
   - 冒烟收尾不可调用 `NSApplication.terminate`（会绕过 `main` 返回值掩盖失败），须停止并唤醒 RunLoop 返回真实退出码。
3. **离屏像素比较必须留噪声余量并使用原始采样**：
   - 渐变抖动与字形抗锯齿会产生 ±1 通道差，比对允许 ±2 容差；读取纯黑领口（`#000000`）必须用 `getPixel` 原始采样，避免 `colorAt().usingColorSpace` 引入非零偏移。
4. **不透明降级分支必须同步离屏验证**：
   - 原生 `accessibilityReduceTransparency` 环境值只读，离屏截图须同时覆盖普通材质与 `.environment(\.jadeForceOpaqueFallback, true)`（英文 + 降级模式）双分支。
5. **替换 `.build/WeavePivot.app` 必须使用原子目录交换且不强杀用户进程**：
   - 采用 `ditto → .new → mv 原子替换 → rm -rf .old` 更新 `.build/WeavePivot.app`；若检测到已有运行中 PID，不得擅自 `kill`，在交付报告中提醒维护者从菜单栏退出（`⌘Q`）后重开，并通过 `lsof -p <PID> -d txt` 或 `shasum` 确认磁盘产物一致。

---

## 4. 中英双语本地化强制标准（`L10N-01`～`L10N-03`）

1. **单一真源（`WeavePivot/Resources/Localizable.xcstrings`）**：
   - 所有面向用户的标题、按钮、菜单项、提示、错误、Toast 与无障碍标签必须通过 `Localizable.xcstrings` 提供 **简体中文（`zh-Hans`）** 与 **英文（`en`）** 双语词条；
   - **严禁在 `Localizable.xcstrings` 中留空或漏译任一语言（`L10N-01`）**。
2. **零悬空本地化键（`L10N-02`）**：
   - 代码中通过 `controller.text("...")`、`host.text("...")`、`localize("...")`、`text("...")` 静态引用的每一个字符串键，必须在 `Localizable.xcstrings` 中真实存在，防止界面裸露原始 key（如 `settings.foo.bar`）。
3. **禁止在生产界面中硬编码中文文案（`L10N-03`）**：
   - 业务视图中不得直接写死面向用户的 `Text("中文...")`（仅语言专名 `"简体中文"`、模型调试描述或 `DesignSystem/` 材质内部展示名除外）。
4. **双语弹性与简洁文案**：
   - 按钮采用简洁动宾短语（如 `复制 / Copy Only`、`直接粘贴 / Direct Paste`），避免在有限宽度的分段控件或下拉触发器中因英文过长出现省略号截断；
   - 严禁向应用包内捆绑第三方 `.ttf`/`.otf`/`.ttc` 字体文件，统一使用系统原生 `PingFang SC` / `SF Pro` / `SF Mono`。

---

## 5. 自动化门禁清单

运行 `python3 scripts/check-engineering-standards.py` 与 `EngineeringStandardsComplianceTests` 自动校验：

- `TST-01`：`Tests/` 下零 `NSPasteboard.general` 引用；
- `TST-02`：`Tests/` 下创建裸 `NSWindow(` 并调用 `.close()` 时必须显式配置 `isReleasedWhenClosed = false`；
- `L10N-01`：`Localizable.xcstrings` 全部词条均具备非空 `zh-Hans` 与 `en` 译文；
- `L10N-02`：全仓生产代码中静态引用的本地化 key 100% 存在于 `Localizable.xcstrings`；
- `L10N-03`：`WeavePivot/App/` 与 `WeavePivot/Plugins/` 中禁止硬编码面向用户的 `Text("...中文...")`（`"简体中文"` 等显式语言专名除外）。
