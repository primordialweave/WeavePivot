# 08 · 分层自动化测试策略（Testing Strategy）

> **更新日期**：2026-12-16 · **关联规范**：[TEST_PLAN.md](../engineering/TEST_PLAN.md) · [TESTING_AND_L10N_STANDARD.md](../engineering/TESTING_AND_L10N_STANDARD.md)

## 1. 五层验证金字塔（`0.2.0` 实装）

| 层级 | 载体与命令 | 当前规模 | 核心验证目标与隔离保证 |
|---|---|---|---|
| **L1 · 静态契约与工具自检** | `scripts/check-engineering-standards.py`（含 `--self-test`） + `scripts/weave-plugin.py --self-test` | **49 条规则** / 485 份 Swift 文件 | 零 UI 越界导入、零跨插件耦合（`BKD-03 = 0`）、零违规原生控件、10 份 `.xcstrings` 中英 100% 对齐、`Package.swift` / Xcode 目标与 ObjC Helper 同步（`PRJ-01`）、领域命名与卫生（`PRJ-03`）、零内嵌三方字体、零本机隐私路径/密钥泄漏、CLI 密钥与防穿越自检 |
| **L2 · 编译期模块 DAG 与无头核心单测** | `swift build` & `swift build -c release` & `swift test`（`Package.swift`） | **16 个模块 + 3 个 ObjC Helper** / `WeaveCoreTests`（**16 套件 / 140 项**） | 严格单向无环依赖、Debug/Release 条件编译切面零符号遗漏、Swift 6 严格并发零警告、纯内核与插件契约毫秒级无头验证 |
| **L3 · 隔离单元与并发/迁移测试** | `xcodebuild test`（`WeavePivot.xctestplan` Default；`Tests/Core` + `Tests/Unit`，`TEST_HOST = ""`） | **61 个套件 / 977 项测试**（`Tests/Core` 140 + `Tests/Unit` 837） | 100% 离线确定性：使用独立命名 `NSPasteboard`、临时沙箱目录与 `.ephemeral` Keychain；覆盖状态机、SQLite `v1→v8` 迁移、离池 `VACUUM` 并发、`WeaveJSCWorker` 沙盒 IPC、XPC 双向信封、DNS IP 钉扎、WCAG AAA 对比度、下载四层来源核验、AI Agent 本地审批与 `1,250` 条大库检索 |
| **L4 · 覆盖率与 Thread Sanitizer 专项** | `python3 scripts/wp.py verify --full --test-plan coverage\|tsan`（对应 `WeavePivot-Coverage.xctestplan` / `WeavePivot-TSan.xctestplan`） | 独立 Test Plan 按需执行 | 校验 `KernelEventBus`、`TaskEngine`、`SingleShotGate`、`SQLiteAssetRepository` 与插件状态锁零数据竞争，避免默认 `⌘U` 触发慢速 TSan |
| **L5 · 原生包冒烟与签名门禁** | `python3 scripts/wp.py verify --full` + `scripts/verify-app.py` + `python3 scripts/wp.py package` | 原生 `--smoke` + `--negative-control` + Universal 双二进制验签 | 真实 App Bundle 启动、仅内存零污染模式、10 大内置插件注册、织岛/金纬/设置双语实时重绘、独立空闲 CPU 采样、0 Swift 编译警告、Hardened Runtime 与 `WeaveJSCWorker` App Sandbox 核验 |

## 2. 新增代码测试准入铁律

1. 任何跨阶段重构、安全修复、插件能力扩展或存储 schema 变更，必须同步提交按业务域命名的专项回归测试（遵守 `PRJ-03` 稳定业务域命名规范，大套件按同目录 `extension <TestCase>` 拆分）。
2. 严禁测试触碰 `NSPasteboard.general`、用户真实 `~/Library/Application Support/WeavePivot/`、真实登录钥匙串或外网服务器（`TST-01..02`）。
3. 凡需人工视觉判读、物理多屏热插拔、VoiceOver 朗读或 Apple 公证服务器交互的项目，未在对应硬件/凭据环境实跑前一律诚实标注为 **未执行（Not Run）**。
