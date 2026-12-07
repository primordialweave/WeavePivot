# 14 · 长期架构防腐与治理规范（Architecture Governance）

> **设计哲学**：凡能由编译器、静态扫描器或自动化测试拦截的架构规则，绝不仅依赖开发者自觉遵守。

## 1. 十二项常态化架构治理机制

1. **模块单向依赖编译期熔断**：每次改动核心代码必须运行 `swift build && swift build -c release`；任何违反 `L0 → L1 → L2a → L3` 或 `L2b → L0` 的反向引用直接编译失败。
2. **32 条全栈静态规范门禁（`scripts/check-engineering-standards.py`）**：覆盖 `JUI-01..15`（五层表面、禁用原生回退控件、控件限宽、212 枚青玉图标唯一性）、`BKD-01..07`（零 UI 越界导入、`BKD-03 = 0` 零跨插件耦合、零未审网络/私有 API/裸 `print`）、`MOT-01..05`（零空闲定时器与功耗护栏）、`TST-01..03`（测试零触碰系统通用剪贴板与裸 `close()`）及 `L10N-01..02`（中英 100% 齐备与零悬空 key）。
3. **持续集成流水线（`.github/workflows/ci.yml`）**：对 `main` 与开发分支自动串行执行 40 条规范扫描（`python3 scripts/wp.py check --self-test`） → `wp.py --self-test` & `wp.py plugin --self-test` → `wp.py verify --quick --clean`（6 模块 DAG） → `verify-app.py` → `wp.py package` 双架构签名与权限核验。
4. **Xcode Target 与 `Package.swift` 同步纪律**：新增非 `@main` 生产 `.swift` 文件必须同时注册至 `WeavePivot` 与 `WeavePivotTests`（确保测试覆盖零盲区），并用 `plutil -lint WeavePivot.xcodeproj/project.pbxproj` 校验语法（含 `+` 文件名必须加双引号）。
5. **Release 净荷防膨胀纪律**：新增图鉴、演示场景或调试面板必须置于 `#if DEBUG || WEAVE_DEV_UI` 内；每次发版核验 Universal 主二进制体积不得无故突破 `100 MiB` 警戒线。
6. **第三方依赖零容忍门禁**：未经书面技术对比、离线隐私评估并写入 `DECISIONS.md` 新 ADR，严禁在 `Package.swift` 或 `.xcodeproj` 引入任何外部包、遥测 SDK 或后台守护进程。
7. **ADR 变更先行制度**：涉及系统兼容下限、数据保留策略、TCC 权限、网络出口或视觉令牌语义的变更，必须先在 `docs/decisions/DECISIONS.md` 签发 ADR，再修改实现与下游文档。
8. **数据契约前向/后向兼容铁律**：`SQLiteAssetRepository` 新增字段必须递增 `currentSchemaVersion` 并编写从 `v1` 起的升级单测；`Codable` 配置结构新增属性必须使用 `decodeIfPresent` 提供安全默认值。
9. **安全与隐私红线复核**：凡触及 `WeaveKernel/Network/`、`WeaveKernel/Security/`、`WeaveJSCWorker/` 或 `scripts/weave-plugin.py` 的变更，必须复验反 SSRF、DNS IP 钉扎、雾隐熔断、`0o600` 权限与 `LogRedactor` 脱敏。
10. **性能基准看护**：保持 `Phase6AcceptanceAndCompatibilityTests` 中的 `1,250` 条大库检索与孤儿对账耗时断言，以及 `--smoke` 空闲 CPU 采样记录。
11. **技术债透明登记**：新发现但暂缓的工程折中必须同步登记至 [03-technical-debt-register.md](03-technical-debt-register.md)，严禁遗留无记录的 `TODO` 临时补丁。
12. **踩坑记忆沉淀（`HANDOFF.MD`）**：每次开工前先读 `HANDOFF.MD` 规避历史陷阱，收工前将新发现的编译器、SwiftUI、SQLite 或系统 API 边界写入本轮记录。
