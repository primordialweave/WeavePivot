# 织枢 WeavePivot — AI 协同研发指南 V2.0 正式定稿

> **文档版本**：V2.2 正式定稿 · **最后更新**：2026-12-16 · **配套主契约**：根目录 [AGENTS.md](../../AGENTS.md)
> **目标**：为参与织枢研发的工程师与 AI 编程代理（Antigravity / Codex / Claude Code 等）提供标准化、可审计、零平台幻觉的实战操作手册。

---

## 1. 开工前必读顺序（Mandatory Reading Order）

每次接手新任务切片前，必须按顺序审阅当前上下文相关的权威文档，严禁凭空猜测或虚构不存在的 API：
1. 根目录 [AGENTS.md](../../AGENTS.md) 与 [HANDOFF.MD](../../HANDOFF.MD)（了解行为红线与历史踩坑记录）
2. [DECISIONS.md](../decisions/DECISIONS.md)（掌握已冻结的 ADR-001～038 核心决策）
3. [PRODUCT_VISION.md](../product/PRODUCT_VISION.md) → [FEATURE_MATRIX.md](../product/FEATURE_MATRIX.md) → [PRD.md](../product/PRD.md)
4. [DESIGN_SYSTEM.md](../design/DESIGN_SYSTEM.md) → [JADE_UI_STANDARD.md](../design/JADE_UI_STANDARD.md) → [MOTION_STANDARD.md](../design/MOTION_STANDARD.md) → [INTERACTION_SPEC.md](../design/INTERACTION_SPEC.md) → [WEAVE_ISLAND_SPEC.md](../design/WEAVE_ISLAND_SPEC.md) → [ASSET_INVENTORY.md](../design/ASSET_INVENTORY.md)
5. [ARCHITECTURE.md](ARCHITECTURE.md) → [SWIFT_BACKEND_STANDARD.md](SWIFT_BACKEND_STANDARD.md) → [REPOSITORY_STRUCTURE.md](REPOSITORY_STRUCTURE.md) → [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md) → [TEST_PLAN.md](TEST_PLAN.md) → [TESTING_AND_L10N_STANDARD.md](TESTING_AND_L10N_STANDARD.md)

---

## 2. 九步标准研发循环（Agent Execution Cycle）

1. **盘点现场**：检查 `git status` 与现有代码，100% 保护用户的未提交工作成果；
2. **明确边界**：输出本次切片关联的需求 ID（`CORE/ISL/CLIP/CAP/DESK/DATA/A11Y`）、测试用例编号（`TC-*`）、Must/Should 等级与明确的非目标（Non-Goals）；
3. **风险预审**：识别涉及的 **macOS 26.0+** 公开 API、TCC 权限触发点与外部原文件安全边界；
4. **最小纵切实现**：使用 Swift 6 + SwiftUI + AppKit 原生编写，严格遵循微内核与插件的单向依赖（`REPOSITORY_STRUCTURE.md` 第 2 节）与液态青玉（Liquid Celadon Glass）令牌；
5. **补齐自动化测试**：为纯状态机/领域规则编写非托管单元测试，为基础设施适配器编写 Fake 契约测试；
6. **真机编译验证**：在真实 macOS + Xcode 环境下执行构建与测试，保存准确命令与退出码（若运行在非 macOS 环境，必须如实声明未编译运行）；
7. **视觉与无障碍自检**：核查浅色/深色、「降低透明度」、「减少动态效果」、键盘焦点环与 VoiceOver 标签；
8. **四层事实汇报**：严格区分汇报「已编写代码 / 已编译通过 / 自动化测试已通过 / 真机物理交互已验证」，未跑项一律标为 **未执行（Not Run）**；
9. **同步交接记录**：若发现新的平台坑点或经维护者批准的设计微调，同步更新 `HANDOFF.MD` 或 `DECISIONS.md`。

---

## 3. macOS 26+ 与液态青玉编码十大铁律

1. **系统基线**：正式工程目标锁定 `macOS 26.0+`；调用 macOS 27.0 新增 API（如 `NSGlassEffectView.effectIsInteractive`）时必须包裹 `#available(macOS 27.0, *)`。
2. **Liquid Glass 分层**：仅对悬浮导航侧栏、顶部筛选胶囊条、底部批量操作岛、织岛展开面板与截图预览工具条使用 `GlassEffectContainer` + `glassEffect`；密集素材网格与列表必须使用语义实底表面，**严禁玻璃叠玻璃**。
3. **刘海纯黑禁区**：织岛在有刘海屏幕处于 `dormant` / `awake` 时，必须使用 `#000000` 纯黑实底填充 `NotchRestingShape`（整数外框 + 精确半点内容裁剪），**严禁对贴合刘海区使用透明折射玻璃**。
4. **淘汰旧概念图偏差**：严禁使用 `#27E684` 荧光绿；默认区域截图热键采用 `⇧⌘6`（避开系统 `⇧⌘5`）；V0.1 主窗口侧栏绝不暴露 V0.2 才上线的「织流 / 工具箱」空壳入口。
5. **展示与任务正交**：按下 `Esc` 收起织岛绝不能取消正在运行的后台任务；后台任务完成绝不能抢占前台应用焦点。
6. **多表示容错回退**：剪贴板读取器遇到空字节或损坏的首选表示时，必须继续遍历同一 `NSPasteboardItem` 的后续候选表示。
7. **原文件零破坏**：删除条目或清空历史仅删除织枢自有索引、UUID Blob 与缩略图，绝不触碰外部引用的用户源文件。
8. **零隐私入日志**：任何 `Logger`、`print`、测试报告或错误信息严禁输出用户剪贴板文本、图像内容、OCR 文本或带个人身份的完整路径。
9. **零捆绑字体文件**：界面统一使用系统 PingFang SC / SF Pro / SF Mono；品牌字标仅加载已转曲矢量 SVG/PNG。
10. **测试构建隔离**：普通开发包与测试宿主构建须隔离 `DerivedData`，严禁携带测试注入权限发布。
11. **全栈工程标准机检红线（49 条规则）**：编写任何 Swift 代码前必查 [JADE_UI_STANDARD.md](../design/JADE_UI_STANDARD.md)、[MOTION_STANDARD.md](../design/MOTION_STANDARD.md)、[SWIFT_BACKEND_STANDARD.md](SWIFT_BACKEND_STANDARD.md) 与 [TESTING_AND_L10N_STANDARD.md](TESTING_AND_L10N_STANDARD.md)；交付前必须运行 `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py` 并通过 `xcodebuild test` 内置合规单测（0 违规）。

---

## 4. 可复用研发提示词模板（Prompt Templates）

### 模板 A：功能模块垂直切片开发
```text
请先按 AGENTS.md 顺序阅读 V2.0 正式定稿文档与 HANDOFF.MD。
本次任务仅实现里程碑 [M2/M3/M4] 中的需求 [填写需求ID，如 ISL-01/02] 最小可运行垂直切片：
1. 编码前先列出受影响文件、使用的 macOS 26+ 公开 API、权限影响及关联的 TC-* 测试用例；
2. 严格遵守 `WeavePluginKit` ← `WeaveKernel` ← `Plugins/*` 的单向依赖、插件之间互不导入，以及液态青玉令牌；
3. 补齐非托管单元测试及深浅色/降低透明度/减少动态效果/键盘/VoiceOver 支持；
4. 运行真机编译与测试，按四层事实标准汇报命令、结果、未执行项与回滚方法。
```

### 模板 B：界面原型对照与视觉走查
```text
请对照 docs/design/DESIGN_SYSTEM.md 与对应批准的模块原型，审查当前运行态界面的：
1. Liquid Glass 分层是否合规（有无玻璃叠玻璃、刘海静默区是否纯黑无裂缝/无半点凸出）；
2. 色彩令牌、字阶、同心圆角、间距与中英文截断表现；
3. 开启「降低透明度」、「减少动态效果」与纯键盘 Tab 导航时的实际表现；
请给出最小化修复方案并重新验证，严禁用生成概念图代替真实运行截图。
```

---

## 5. 提交与 PR 交付报告标准模板

每次任务交付或提交 PR 必须包含以下结构化清单：
- **目标与关联需求 ID**：（如 `M2 · CORE-02, ISL-01, ISL-02`）
- **变更文件列表**：（精确相对路径）
- **调用的公开 API 与权限影响**：
- **实际执行的构建与测试命令及结果**：（区分单元测试、原生冒烟与未执行的真机手工项 `Not Run`）
- **测试硬件与系统版本**：
- **无障碍与隐私安全自检结论**：（键盘、VoiceOver、降低透明度、原文件保护、日志脱敏）
- **已知局限与一键回滚方式**：
