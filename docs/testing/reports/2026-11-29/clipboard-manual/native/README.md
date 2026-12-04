# 2026-11-29 剪贴板原生组件实测

在 Mac16,8、Apple M4 Pro、macOS 27.2.1（26B131）、Xcode 27.2（27B52）上，从干净提交 `3da32798f7ff56ff3a1456fd20c1e62bab34f881` 另建 arm64 Debug 产物。构建返回 0（`** BUILD SUCCEEDED **`）。链接供探针调用的 `WeavePivot.debug.dylib` SHA-256 为 `4d1c6bb9fee632709392cf2b7b0c8f4ba97e6a450dfccb1fce47c8d9bf764e6b`。

| 检查组 | 通过 / 执行 | 实测证据 |
|---|---:|---|
| MT-01～06、08～10、12～13、21、23～24 涉及的原生读写、筛选与存储子步骤 | 42 / 42 | [native.log](native.log) |
| MT-06 首图、同进程第二张与另一进程先预热 25 秒再复制 | 5 / 6 | [进程启动时复制](timing-launch.log)、[预热后复制](timing-prewarmed.log) |
| MT-06、11、13、22、23、25 的后台采集、标题、过滤、队列和文件事件 | 14 / 16 | [supplement.log](supplement.log) |
| MT-08 真实命名板的 12 种转换、双语菜单与适用条件 | 17 / 17 | [transforms.log](transforms.log) |
| MT-08 挂载离屏检视菜单后调用原命令闭包，观察到「已复制」回执 | 2 / 2 | [feedback.log](feedback.log) |
| MT-24 持久化与内存设置切换、三个进程重开及文件扫描 | 9 / 9 | [restarts.log](restarts.log) |
| MT-24 持久化仓库的五分钟真实计时 | 3 / 3 | [burn.log](burn.log) |
| **合计** | **92 / 95** | 组件断言独立计数。两次失败涉及首张图片 OCR 延迟，另一次涉及文档正则。 |

## 与 11 月 28 日的差异

- **MT-06** 新进程启用真实后台轮询与 Vision，按产品时序在启动后约 0.8 秒调用预热。立即复制首张 1080 × 360 PNG 后，0.170 秒采集入库，1.005 和 2.013 秒均未命中，15.001 秒首次可搜。再复制一张同尺寸、不同数字的图，0.984 秒采集、1.055 秒首次命中。在另一个新进程中，同样启动预热后先等待 25 秒再复制首张，0.211 秒可搜，1.020 和 2.022 秒都能命中。三张图片均正确回填中文与数字。样本间隔约 20 毫秒；这些时间含轮询、OCR、入库和搜索结果发布，未清除操作系统 Vision 缓存。昨天首个后台结果为 15.422 秒。[本次启动日志](timing-launch.log) · [预热日志](timing-prewarmed.log)
- **MT-13** 标题「织枢剪贴板」的直接中文、`zs`、`zhishu` 三种查询均命中，产品标题均生成 1 段高亮。昨天后两种查询各有 0 段。合法和非法正则也分别复核。[标题](supplement.log) · [匹配](native.log)
- **MT-23** 文档写法 `SECRET-\\d{4}` 含两个字面反斜杠，不能拦截 `SECRET-2026`。实际写入单反斜杠 `SECRET-\d{4}` 后同一合成输入被拦截。内置假 API Key 与 PEM 头也被拦截，普通文本获准采集。[文档写法](supplement.log) · [单反斜杠与阳性、阴性对照](native.log)
- **MT-24** 第 270 秒三个条目仍在，第 335 秒普通记录已自动消失，置顶与织台条目仍在。三次不同进程另证实仅内存模式保留设置、临时内容消失，切回持久化后旧记录可恢复。四个隔离应用数据文件内均未找到会话测试词。[计时](burn.log) · [进程记录](restarts.log)
- **MT-25** 显式开启系统截图监听后，真实 DispatchSource 收到两个目录事件，同内容只入库一次、同时归属织台与历史，原文件字节完整。停止后第三个文件未触发采集。直接照跑昨天未启用设置的旧组件驱动，目录回调仍到达 2 次，存储层按新设置拒绝入库（0 条）。该对照单列，不计入上表。系统截图快捷键和截图框选属桌面实测范围。[显式开启](supplement.log) · [关闭时的旧驱动对照](watcher-disabled-control.log)

## 复跑与范围

在当前仓库执行 `sh docs/testing/reports/2026-11-29/clipboard-manual/native/replay.sh`。脚本创建新的临时目录，重新构建、逐组编译并保留原始日志。有断言未满足时最终退出码为 1。完整 Xcode 和 Swift 命令见[复跑脚本](replay.sh)。MT-25 重用昨天驱动时按计划补上截图监听开关，唯一新增的时点探针在 [OCRTiming.swift](OCRTiming.swift)。

使用 AppKit 独立命名的 `NSPasteboard`、离屏 `NSTextView` 与 `NSHostingView`、ImageIO、Vision、SQLite、文件目录 DispatchSource。所有图片、文本、来源标识及外部文件均为合成测试输入，存储位于临时目录；未采集通用剪贴板或用户桌面，未打开对外窗口，未变更辅助功能、录屏权限或系统网络设置。CLI 的四种格式解码、预览 URL 与 provider 验证均不涉及笔记、微信或 Finder 的实际收件界面。MT-08 的额外反馈观测使用临时视图副本上的只读挂载探针。产品代码与系统设置无回滚项，临时目录可单独删除。

Xcode 在 macOS 构建中附带报告 CoreSimulator 组件版本不匹配及 AppIntents 无框架依赖而跳过元数据提取。Swift 5 模式编译旧的跨进程测试驱动时有一条异步上下文遍历目录的兼容警告。外部文件 URL 交接时 AppKit 输出一次 `sandbox_extension_consume failed: 1`，命名板读回、文件字节、inode、修改时间与删除记录后的校验均通过。
