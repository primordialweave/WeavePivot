# POC-FUSION — 织岛全状态顶边融合与三项标志性体验隔离实验

> **关联需求**：`ISL-01`、`ISL-02`、`SIG-01`、`SIG-02`、`SIG-03`（`TC-ISL-01..06`、`TC-SIG-01..03`）· **关联决策**：ADR-004、ADR-012、ADR-015、ADR-017、ADR-019
> **状态说明**：独立 SwiftPM 实验包，与根目录正式工程隔离，正式模块不得引用。注入级自动化已通过；真机手工项见 [TEST_CHECKLIST.md](TEST_CHECKLIST.md)，结论见 [POC-FUSION 实测报告](../../docs/testing/reports/2026-11-21/POC-FUSION.md) 与 [掉帧实测报告](../../docs/testing/reports/2026-11-22/POC-FUSION-HITCHES.md)。

---

## 1. 实验要回答的问题

`poc/notch-window` 只验证了「静默黑条贴合刘海 + 刘海下方独立面板」。本实验验证 ADR-004 V2.0 与 ADR-017 的做法是否成立：

1. 一块固定尺寸的透明 `NSPanel` 顶边贴屏幕顶边，六个状态只改内部轮廓，窗口 `frame` 不变。
2. 按指针是否落在织岛可视轮廓内切换 `ignoresMouseEvents`，透明区域的点击穿透到下方。
3. 展开态盖住刘海两侧菜单栏多宽。
4. 墨晕生长、归岛飞线、键盘优先检索能否只用公开 API 做出来，代价多大。

内容全部是合成样例。不读剪贴板、不截屏、不读用户文件、不联网、不申请任何权限。

---

## 2. 运行

在仓库根目录执行：

```bash
swift test --package-path poc/island-fusion
```

```bash
bash poc/island-fusion/build.sh
```

```bash
python3 poc/island-fusion/verify.py --evidence-dir docs/testing/reports/2026-11-21/poc-fusion
```

`verify.py` 约 5 分钟。其中帧探针阶段约 3 分钟，织岛会在刘海处反复开合；期间鼠标可穿透，不占用键盘。

用 Instruments 量真实晚到的帧（约 11 分钟，同样会反复开合；需要 Xcode 自带的 `xctrace`）：

```bash
python3 poc/island-fusion/hitches.py --evidence-dir docs/testing/reports/2026-11-22/poc-fusion-hitches
```

它先录一组人为植入 `60 ms` 卡顿的对照，对照没被完整找出来就以非零退出。原始录制留在 `output/hitches/`，里面有全屏显示事件和其他进程名，不归档。跑之前先退出手工实例。

手工体验。在仓库根目录用 `open` 启动，和用户双击走同一条路径；从终端直接执行二进制会拿到更多性能核，卡顿比真实情况少（见[掉帧实测报告](../../docs/testing/reports/2026-11-22/POC-FUSION-HITCHES.md)第 3 节）：

```bash
mkdir -p poc/island-fusion/output/manual
```

```bash
open -n -a "$PWD/poc/island-fusion/output/IslandFusionPoC.app" --stdout "$PWD/poc/island-fusion/output/manual/manual.jsonl" --args --hotkey
```

每次状态变化记一行 JSON 到 `output/manual/manual.jsonl`。菜单栏图标提供检索、模拟截图、模拟被动剪贴板记录、模拟失败、雾隐、无刘海胶囊、减少动态效果、墨晕慢放 ×5 与退出。验证完从菜单退出，进程不会自己结束。

| 参数 | 作用 |
|---|---|
| `--hotkey` | 注册 `⌥Space`。不加则只能从菜单唤起检索 |
| `--detached` | 在有刘海屏上强制使用无刘海胶囊 |
| `--reduce-motion` / `--reduce-transparency` | 只在本实验内模拟对应系统设置 |
| `--bloom-ms <毫秒>` | 墨晕时长，默认 `120` |
| `--lang zh\|en` | 固定界面语言 |
| `--smoke` | 注入式原生自检，不读真实指针 |
| `--negative-control` | 与 `--smoke` 同用，植入一项必然失败的检查，确认失败能传到退出码 |
| `--render <目录>` | 离屏渲染各状态为 PNG 并做像素检查 |
| `--frame-probe` | 重放真实动画，记录主线程每轮占用时长 |
| `--outline-only` | 与 `--frame-probe` 同用，只画轮廓不画内容，作对照 |
| `--probe-delay <秒>` | 与 `--frame-probe` 同用，第一次过渡前静置多久，默认 `0.5`。录制时用它留出挂接时间和一段静置基线 |
| `--probe-stall-ms <毫秒>` | 与 `--frame-probe` 同用，在每次「轻量 → 展开」开头阻塞主线程这么久。只给 `hitches.py` 做对照，其余测量一律为 `0` |
| `--idle-probe <秒>` | 静置测指针采样的开销，只读指针位置 |
| `--async-ink` | **已知会崩溃，仅供复现**：把墨晕画布放到主线程外栅格化 |

`--render` 产出的是实验视图在合成背景上的离屏渲染，不是桌面运行截图。

---

## 3. 结构

| 位置 | 内容 |
|---|---|
| `Sources/FusionDomain` | 无界面依赖：屏幕顶边几何与固定画布、状态规则、检索、墨晕与飞线参数 |
| `Sources/IslandFusionPoC` | 面板、指针采样、视图、飞线覆盖窗、热键、自检、离屏渲染、探针 |
| `Tests/FusionDomainTests` | 24 项纯逻辑单测 |
| `verify.py` | 一键复验：单测、构建、签名、自检、负向对照、离屏渲染、主线程探针 |
| `hitches.py` | 用 `xctrace` 录制并解析晚到的帧 |

---

## 4. 公开 API、权限与回滚

- **框架**：`AppKit`（`NSPanel`、`NSHostingView`、`NSScreen`、`NSEvent`、`NSWorkspace`、`NSStatusBar`）、`SwiftUI`（`Canvas`、`KeyframeAnimator`、`ImageRenderer`）、`Carbon.HIToolbox`（`RegisterEventHotKey`、`TISCopyCurrentKeyboardInputSource`）、`CoreGraphics`（`CGWindowListCopyWindowInfo`，只读窗口层级与几何，不读标题与像素）、`QuartzCore`、`os`（`OSSignposter`，帧探针用固定名称标记每次过渡）、Mach（`task_info`、`task_policy_get`，帧探针只读本进程的 CPU 时间与任务角色）。零第三方依赖。`libproc.h` 自称私有接口，没有使用。
- **权限**：不请求屏幕录制、辅助功能、输入监控或网络。全局监听只监听鼠标按下，用于判断岛外点击；不监听键盘。
- **窗口层级**：面板在 `statusWindow + 1`，飞线覆盖窗低一级。不注入、不替换系统菜单栏。
- **回滚**：从菜单退出，删除 `.build` 与 `output` 即可，不改任何系统或用户设置。
