# POC-MAGNET — 顶边磁吸（`SIG-05`）拖拽感知隔离实验

> **关联需求**：`SIG-05`（`TC-SIG-05`） · **关联决策**：ADR-018（2026-11-24 裁决保持 V0.1 Must）、ADR-004、ADR-017
> **状态说明**：**已于 2026-11-24 收口。** 独立 SwiftPM 实验包，与根目录正式工程隔离，正式模块不得引用。结论与边界见 [POC-MAGNET 实测报告](../../docs/testing/reports/2026-11-24/POC-MAGNET.md)，真机手工项见 [TEST_CHECKLIST.md](TEST_CHECKLIST.md)。

---

## 1. 实验要回答的问题

ADR-018 要求「拖拽文件距顶边 `60pt` 时织岛提前微张迎接」。拖拽发生在别的应用里，织岛既不是拖拽源也还不是拖拽目标，所以要先回答：

1. 不申请任何权限、只用公开 API，能否知道别的应用里开始了一次文件拖拽。
2. 指针进入顶边 `60 pt` 时，贴顶面板能否张开而不抢焦点。
3. 张开后的面板能否接住这次拖放。
4. 文本拖拽、拖窗口、点菜单栏这些情况能否不误触发。

内容全部是合成样例。不读剪贴板与拖拽内容、不截屏、不读用户文件、不联网、不申请任何权限。

---

## 2. 做法

只读三样东西：

| 读什么 | 公开接口 |
|---|---|
| 主键是否按下 | `NSEvent.pressedMouseButtons` |
| 指针位置 | `NSEvent.mouseLocation` |
| 拖拽粘贴板的变更计数 | `NSPasteboard(name: .drag).changeCount` |

规则：

- 主键按下期间变更计数变了，说明有拖拽开始。拖拽粘贴板在拖拽结束后**不会清空**，所以「里面有文件」不能当依据，只认「这次按下期间变过」。
- 变了之后只看一次类型名里有没有 `public.file-url`。不读任何条目的内容。
- 是文件且指针进入顶边 `60 pt`：面板张开并开始接收拖放。退到 `84 pt` 之外或松手：收回。
- 松手时轮询比系统的投放回调先到（真实拖放实测约早 `1 ms`）。指针在面板上松手的，面板再等最多 `500 ms`，免得把已经放下的文件拒掉。
- 碰过面板的拖拽结束时系统会通知面板，收到就立即收回，不等松开鼠标。
- 接住投放会让本应用变成前台应用（真实拖放实测）。靠近时记下当时的前台应用，拖拽结束后请它回到前台。只在这次激活确实由拖放引起时才这样做。真实拖放上生效过 1 次；但激活可能发生在悬停期间、松手之前，这一段交还管不到。
- 针对悬停期间的激活有三种办法，用 `--remedy=` 选：`A` 拖拽结束后交还（默认，第 2 轮用的）；`B` 一被激活就立即交还，一次拖拽最多 3 次；`C` 文件拖近时把应用的激活策略改为禁止激活，拖拽结束 `1.5 s` 后改回。第 3 轮真实拖放各 3 次：`B` 把活动时间压到约 `57 ms`，`C` 一次都没有被激活，都没有丢投放。实验应用和正式应用同为 `LSUIElement` 辅助应用，但实验应用没有普通窗口；主窗口开着时的表现没有测过。办法 `C` 的代码不看本应用是否已在前台，晋升时要加这个判断。

空闲时每秒读 8 次，主键按下后每秒 60 次。`84 pt`、`500 ms` 与判定「激活由拖放引起」的 `1.5 s` 窗口都是实验取的起点，不是规格。

---

## 3. 运行

在仓库根目录执行：

```bash
swift test --package-path poc/drag-magnet
```

```bash
python3 poc/drag-magnet/verify.py --evidence-dir docs/testing/reports/2026-11-24/poc-drag-magnet
```

`verify.py` 约 1 分钟，面板不会张开到能看见的程度，也不动指针。

手工验证用 `open` 启动，和用户双击走同一条路径（要加参数时在命令末尾追加 `--args <参数>`）：

```bash
mkdir -p poc/drag-magnet/output/manual
```

```bash
open -n -a "$PWD/poc/drag-magnet/output/DragMagnetPoC.app" --stdout "$PWD/poc/drag-magnet/output/manual/manual.jsonl"
```

菜单栏会多一个向上箭头图标，里面只有「退出」。进程不会自己结束。

| 参数 | 作用 |
|---|---|
| `--island-zone` | 只在织岛宽度（屏幕中线左右各 `230 pt`）内响应。默认是整条顶边，这是 ADR-018 的字面读法 |
| `--no-handback` | 投放后不交还前台，用来对比 |
| `--remedy=ABC` | 每次拖近轮换一种办法，轮廓上显示当前的字母。也可以只写一个，例如 `--remedy=C` |
| `--smoke` | 注入式原生自检，不读真实指针与真实拖拽粘贴板的内容 |
| `--negative-control` | 与 `--smoke` 同用，植入一项必然失败的检查，确认失败能传到退出码 |

张开时画的是一块占位轮廓，不是设计规格里的织岛。本实验只验证感知与接收。

---

## 4. 结构

| 位置 | 内容 |
|---|---|
| `Sources/MagnetDomain` | 无界面依赖：顶边带几何、拖拽靠近判定、交还前台的判定、采样频率 |
| `Sources/DragMagnetPoC` | 贴顶面板、拖放目标、轮询、全局鼠标监听（只作对照）、自检 |
| `Tests/MagnetDomainTests` | 22 项纯逻辑单测 |
| `verify.py` | 一键复验：单测、构建、签名、自检 3 次、负向对照 |

---

## 5. 公开 API、权限与回滚

- **框架**：`AppKit`（`NSPanel`、`NSPasteboard`、`NSEvent`、`NSDraggingDestination`、`NSScreen`、`NSStatusBar`、`NSFilePromiseReceiver` 的类型名、`NSWorkspace` 的前台应用进程号、`yieldActivation(to:)`、`NSRunningApplication.activate(from:options:)` 与 `NSApplication.setActivationPolicy(_:)`）、`CoreGraphics`（`CGPreflightListenEventAccess`，只查询不触发提示）。零第三方依赖。
- **权限**：不请求辅助功能、输入监控、屏幕录制或网络。全局监听只监听鼠标按下、拖动、松开，不监听键盘。
- **拖放**：接到拖放后以「拷贝」应答，但不读取、不移动、不打开任何文件，只记录条目数与是否含文件类型。
- **日志**：每条带启动以来的毫秒数；只含事件名、距离、布尔值、计数与耗时，不含文件名、路径、应用名与进程号。
- **回滚**：从菜单退出，删除 `.build` 与 `output`。不改任何系统或用户设置；办法 `C` 改的是本进程自己的激活策略，进程退出即失效。
