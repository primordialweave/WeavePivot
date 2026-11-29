# 织岛模拟真人验收 · 2026-11-28

按 [织岛真人实测验收计划](../../../ISLAND_MANUAL_TEST_PLAN.md) 在原生 macOS 桌面操作 Release，通过系统鼠标、键盘和辅助功能事件驱动实际界面。以下判定以实测操作为准。窗口截图记录合成后的软件像素，实体刘海贴合观感、触控板惯性与触感、VoiceOver 朗读单列。

## 环境与产物

- MacBook Pro `Mac16,8`，Apple M4 Pro，macOS **27.2.1（26B131）**，Xcode **27.2（27B52）**。单块内置刘海屏，**1512 × 982 pt @2×**，安全区 **32 pt**，刘海软件坐标宽 **185 pt**。
- 指定产物 `.build/WeavePivot.app`，可执行文件架构 `x86_64 arm64`，SHA-256 `5b1b1a69f8890bd25378b2eb3e91bcb3a16b56617a7f1a12fef1d07b098eb386`。`codesign --verify --deep --strict --verbose=2` 返回 `valid on disk` 与 `satisfies its Designated Requirement`。
- 结束旧实例后，使用 `/usr/bin/open -g --env CFFIXED_USER_HOME=<测试目录> --env HOME=<测试目录> --stdout <日志> --stderr <日志> .build/WeavePivot.app` 经 LaunchServices 启动。测试进程的父进程为 `launchd`，应用实际创建了隔离的 SQLite 数据库。启动后只有织岛浮层，主窗按需打开。
- 通过原生 UI 使用合成中文、链接、图片、代码以及临时目录中的 `sample.txt`、`sample.png`、`sample.pdf`。测试目录用于替代桌面夹具目录，避免在既有桌面留下素材。全程使用现有系统授权。应用内区域截图触发时显示「屏幕录制权限 · 待授权」。

## 逐项结果

**通过 2 项，未通过 2 项，部分验证 18 项，未执行 1 项。**

| 用例 | 结果 | 实测与剩余覆盖 |
| --- | --- | --- |
| 01 · `ISL-01 / TC-ISL-01` | 部分验证 | 静默不透明轮廓 **185 × 32 pt**，窗口顶边为 0。最上三行物理缺口对应的样本像素均为实黑。暖金半透明描边延伸至轮廓之外。明暗壁纸、硬件圆角观感、双侧系统菜单完整点击基线未验证。[静默像素](evidence/01-dormant-window.png) |
| 02 · `CLP-12 / ADR-021 / MT-14` | 部分验证 | 实测默认暖金轮廓、指针靠近脉冲、缓流帧变化和纯黑模式隐去金边。逐帧完整扫光、复制触发与区域截图归岛后的脉冲待验证。[靠近触发后的帧](evidence/02-pulse-verified-2.png) |
| 03 · `ISL-02 / TC-ISL-02` | 部分验证 | 金纬悬停开启时，离开后返回快点 **5/5** 聚焦搜索。悬停可展金纬，在金纬打开时点击物理刘海会切回织岛。关闭设置后，快点、微醒后点击也可唤起。一次静默雾隐双翼检查中，右侧取样点唤起，左侧取样点未唤起。左右翼点击未形成稳定复现。[快点焦点记录](evidence/03-fast-five.txt) |
| 04 · `ISL-03 / CLP-18 / SIG-06` | 部分验证 | 雾隐状态的静默不透明轮廓 **299 × 32 pt**，下方只有金线及淡晕。粘贴队列观察到计数变化。未建立两项及以上队列、真实持续后台任务和完整收尾样本。[雾隐双翼](evidence/04-mist-wing.png) |
| 05 · `CORE-02 / ISL-02 / SIG-01 / TC-SIG-01` | 部分验证 | 在独立的原生编辑窗口前台，连续 5 次热键唤起与收起均保持原应用在前台。展开截图中中央 **185 × 32 pt** 全部为实黑，机身承接深色材质。动画流畅度和动态折射观感尚未完成验收。[热键记录](evidence/05-toggle.txt) · [展开帧](evidence/05-compact-glass.png) |
| 06 · `SIG-03 / TC-SIG-03` | 通过 | 以当前已启用的微信拼音输入法，用按键组成 `zhi'shu`。上、下键保持组字，Return 提交「之书」并展开检索且保持焦点，另一轮 Esc 清空组字并保留织岛。输入「织枢」、下键、Return 后，系统剪贴板内容与命中的合成原文相同。[输入法记录](evidence/06-ime-real.txt) · [回填核对](evidence/06-search-exec.txt) |
| 07 · `ISL-02 / TC-ISL-02` | 部分验证 | 第一次 Esc 清空搜索，第二次收回。点击肩部保留面板，点击岛外收起。收起后 `≤180 ms` 恢复两侧菜单响应的时间界限未测。[状态记录](evidence/07-collapse.txt) |
| 08 · `ISL-02` 与三舱规格 | 部分验证 | 鼠标成功切换枢台、货架、动态。实体双指横滑、惯性、竖向防误切、搜索态手势禁用和触感未执行。[动态舱](evidence/08-activity.png) |
| 09 · `ISL-02 / CORE-01` | 部分验证 | 五条合成历史时显示计数 5 与四条最近预览，溢出入口切货架。「剪贴板」切到金纬，「粘贴入台」显示结果，「织台」打开主窗。「截图」进入应用授权门禁，选区未执行。[枢台](evidence/09-hub.png) · [截图入口](evidence/09-capture-tile-permission.txt) |
| 10 · `DESK-02 / DATA-01 / TC-DESK-03` | 部分验证 | 单击卡片后系统剪贴板校验通过。右键青玉菜单有五项并位于织岛之上，已操作置顶。实体横滑、外拖 `.copy`、回环拒绝与其余菜单动作完成状态未全测。[复制结果](evidence/10-card-copy.txt) · [菜单](evidence/18-jade-menu.png) |
| 11 · `ISL-03 / CLP-18 / SIG-07 / TC-ISL-06` | 部分验证 | 动态舱显示队列，`⌃⇧V` 后计数从 1 到 0。回读未取得预期的第一条合成文本，该轮队列快照只有 1 项。双项 FIFO、实际任务进度、Esc 后续跑与取消未得到完整桌面证据。[队列界面](evidence/11-activity-queue-filled.txt) |
| 12 · `SIG-05 / TC-SIG-05` | 部分验证 | 一轮 Finder 拖拽进入顶边范围后，左区投放显示「已收入织台」。右区复测显示「已挂上金纬」。原文件按路径、大小与 SHA-256 复核。分界 `±6 pt` 迟滞、触感和水波未定量验证。[左区结果](evidence/12-finder-verified-released.txt) · [右区结果](evidence/12-right-retry-released.txt) |
| 13 · `SIG-05 / TC-SIG-05` | 部分验证 | 主窗关闭时，右区成功投放。Finder 在约 0.17 s 间隔采样与松手后均为前台。主窗在后台时，两轮 Finder 拖拽均观测到文件 URL 和鼠标键按下，均未观察到入台提示。成功投放后的即刻键入及短于采样间隔的前台瞬态待验证。[关闭主窗时的投放采样](evidence/12-right-retry-timing.txt) · [后台主窗复测](evidence/13-background-retry-holding.txt) |
| 14 · `SIG-05 / TC-SIG-05` | 未通过 | 同一笔有效 Finder 拖拽中，屏幕左远端 `(60,31)` 未出现坞，进入中央 `(756,49)` 后出现。随后保持按住移至 `(670,222)` 至少 0.45 s，坞仍有两区。继续移到 `(1400,45)` 远端仍存在。计划要求移出顶边 `84 pt` 自动收回。纯文本与 Esc 两条取消分支待测。[带时点路径](evidence/14-bounds.txt) |
| 15 · `SIG-02 / SIG-04 / MT-25` | 部分验证 | `⇧⌘6` 正常到达权限门禁，区域选取、截图飞线与结果按钮链路未执行。其他收集入口已观察到结果条。飞线时长、鼠标穿透、持续悬停与移开计时未测。[应用授权提示](evidence/15-screen-permission.png) |
| 16 · `SIG-05` | 部分验证 | 有效文件拖拽在屏幕中部左右摇晃后，窗口列表记录到 **88 × 88 pt** 游离织囊。复测将指针移入浮囊并松手，出现「已收入织台」。结果条文件名与通过 Finder 定位的测试文件名不同，本轮只证实浮囊出现及收件提示，实际入库文件的对应关系、屏幕边界与飞线待核。[织囊截图](evidence/16-pouch-88pt.png) · [复测读数](evidence/16-pouch-retry.txt) |
| 17 · `CLP-13 / MT-15` 与互斥规格 | 通过 | 悬停展金纬后，下方只保留金纬，织岛为静默轮廓。按 `⌥Space` 改为织岛，按 `⇧⌘V` 改为金纬。另一次从金纬开着的状态拖 Finder 文件到顶边，金纬让位并出现拖放坞，左区成功收件。[切换记录](evidence/17-mutual.txt) · [拖放时窗层](evidence/17-drag-with-weft-holding.txt) |
| 18 · `UI-ZERO-LEAK` | 未通过 | 货架右键菜单显示在 **WindowServer 层级 101**，织岛层为 **26**。分别移动到雾隐、设置、粘贴入台按钮，补发按钮内鼠标移动并等待，三处均未观察到独立提示浮层。[悬停观测](evidence/18-tooltip-gradual.txt) · [正常菜单窗口](evidence/18-jade-menu.png) |
| 19 · `SIG-06 / TC-SIG-06 / MT-21` | 部分验证 | 雾隐时，枢台和货架的卡片标题换成固定占位，未见字节长度副标题、预览图与来源。相同搜索词的命中只显示类型、占位与时间，关闭后恢复合成原文。右键「查看」及新素材结果条的完整脱敏路径待核。[雾隐货架](evidence/19-mist-shelf.png) · [搜索脱敏](evidence/19-mist-search.txt) |
| 20 · `ISL-01 / TC-ISL-03 / TC-ISL-04` | 未执行 | 实机只连接内置刘海屏。独立胶囊、跨屏飞线与外接热插拔未执行（Not Run）。 |
| 21 · `TC-ISL-05` | 部分验证 | 原生编辑窗口进入全屏，系统报告 `AXFullScreen=true`，窗口为 1512 × 949 pt。全屏内悬停无金纬，`⌥Space` 唤起和 Esc 收起均留在原全屏应用。全天候金线帧暂停与不同桌面 Spaces 左右切换待测。[全屏状态](evidence/21-fullscreen.txt) |
| 22 · `A11Y-01 / TC-A11Y-02` | 部分验证 | 实际逐项启用降低透明度、增强对比度和减弱动态效果并唤起织岛，读取对应系统标志。各项随后恢复初值。观察了展开画面，降低透明度轮捕捉到收集结果。完整动效禁用与 VoiceOver 朗读未执行。[开关与恢复](evidence/22-system-steps.txt) · [降低透明度截图](evidence/22-reduce-transparency-expanded.png) |
| 23 · `TC-PERF-01 / MT-26` | 部分验证 | 各档先静置 30 s，再取 31 个逐秒进程样本。微金触光 **0.102% CPU、175.9 MiB RSS**，全天候低频缓流 **3.322% CPU、174.6 MiB RSS**。退出测试实例后 `pgrep -x WeavePivot` 无结果。电源为 AC，低电量与休眠恢复未执行。[退出证据](evidence/23-process-exit.txt) · [微金触光样本](evidence/23-idle-微金触光.txt) · [缓流样本](evidence/23-idle-全天候低频缓流.txt) |

## 回归与系统状态

- 独立 Debug 构建并运行 **23 项** macOS arm64 XCTest，**23 通过、0 失败、0 跳过**，`xcodebuild test` 退出码 0，测试 0.089 s，含编译约 34.3 s。Xcode 有 AppIntents 元数据提示和 CoreSimulator 版本提示。测试参数与 XCResult 摘要见附件。[构建与测试命令](evidence/xctest-command.txt) · [结果摘要](evidence/xctest-summary.json)
- 用到的公开 API 包含 AppKit 的 `NSWorkspace`、`NSPasteboard`、`NSScreen`，辅助功能的 `AXUIElement`，Core Graphics 的 `CGEvent` 和 WindowServer 窗口列表。空闲 CPU 用校准过的 `proc_pidinfo(PROC_PIDTASKINFO)` 进程用户态与内核态时间差除以单调时钟时间，通过 `ps -o rss` 读取内存。应用内捕捉的授权提示属于 ScreenCaptureKit 流程。
- 持久化证据仅存合成素材截图、测试窗口数值和用例结果。TCC 权限保持原状态。源码级回滚范围是删除本报告目录和移除本轮 `HANDOFF.MD` 追加条目。
- 原始剪贴板恢复后逐条验证所有 MIME 表示与字节一致。三份合成外部文件路径、大小与 SHA-256 在结束时核对一致。测试退出后恢复常用织枢主窗、原前台 Chrome 与指针位置，最终只有常用织枢实例。三项系统无障碍标志回到测前值。[外部文件校验](evidence/fixture-verification.txt)
