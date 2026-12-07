# 08 · 分层自动化测试策略（Testing Strategy）

> **关联规范**：[TEST_PLAN.md](../engineering/TEST_PLAN.md) · [TESTING_AND_L10N_STANDARD.md](../engineering/TESTING_AND_L10N_STANDARD.md)

## 1. 五层验证金字塔（Post-Phase 6 实装）

| 层级 | 载体与命令 | 当前规模 | 核心验证目标与隔离保证 |
|---|---|---|---|
| **L1 · 静态契约与工具自检** | `scripts/check-engineering-standards.py`（含 `--self-test`） + `scripts/weave-plugin.py --self-test` | **35 条规则** / 264+ 文件 | 零 UI 越界导入、零跨插件耦合（`BKD-03 = 0`）、零违规原生控件、中英 100% 对齐、`project.pbxproj` 目标同步、零内嵌三方字体、零本机隐私路径/密钥泄漏、CLI 密钥与防穿越自检 |
| **L2 · 编译期模块 DAG** | `swift build` & `swift build -c release`（`Package.swift`） | **5 个核心模块** | 严格单向无环依赖、Debug/Release 条件编译切面零符号遗漏、Swift 6 严格并发零警告 |
| **L3 · 隔离单元与并发/迁移测试** | `xcodebuild test`（`Tests/Unit/*.swift`，`TEST_HOST = ""`） | **32 个套件 / 494+ 项测试** | 100% 离线确定性：使用独立命名 `NSPasteboard`、临时沙箱目录与 `.ephemeral` Keychain；覆盖状态机、SQLite `v1→v7` 迁移、离池 `VACUUM` 并发、`WeaveJSCWorker` 沙盒 IPC、XPC 双向信封、DNS IP 钉扎、WCAG AAA 对比度与 `1,250` 条大库检索 |
| **L4 · Thread Sanitizer 并发专项** | `xcodebuild -enableThreadSanitizer YES -only-testing:WeavePivotTests/Phase4ConcurrencyAndLifecycleTests test` | **8 项并发压力用例** | 校验 `KernelEventBus`、`TaskEngine`、`SingleShotGate`、`SQLiteAssetRepository` 与插件状态锁零数据竞争 |
| **L5 · 原生包冒烟与签名门禁** | `python3 scripts/wp.py verify` + `scripts/verify-app.py` + `python3 scripts/wp.py package` | **74 项冒烟检查** + Universal 双二进制验签 | 真实 App Bundle 启动、仅内存零污染模式、8 插件注册、织岛/金纬/设置双语实时重绘、独立空闲 CPU 采样、0 Swift 编译警告、Hardened Runtime 与 `WeaveJSCWorker` App Sandbox 核验 |

## 2. 新增代码测试准入铁律

1. 任何跨阶段重构、安全修复或存储 schema 变更，必须同步提交专项回归测试（如 `Phase3ArchitectureAndSecurityTests`、`Phase4ConcurrencyAndLifecycleTests`、`Phase5DesignSystemAndPolishTests`、`Phase6AcceptanceAndCompatibilityTests`）。
2. 严禁测试触碰 `NSPasteboard.general`、用户真实 `~/Library/Application Support/WeavePivot/`、真实登录钥匙串或外网服务器（`TST-01..03`）。
3. 凡需人工视觉判读、物理多屏热插拔、VoiceOver 朗读或 Apple 公证服务器交互的项目，未在对应硬件/凭据环境实跑前一律诚实标注为 **未执行（Not Run）**。
