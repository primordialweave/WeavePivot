# 织台后续开发计划

2026-12-10 · 维护者已同意按四阶段实施。关联 `DESK-01/02`、`DATA-01`、`FLOW-01/02` 与 `A11Y-01`。

## 产品方向

把织台发展成围绕一件事收集、整理和交付素材的本地工作台。临时拿一张图的人可以随手拖走。准备一次发布的人可以分几次收好截图、文案、链接和 PDF，第二天回来继续用同一组材料。

织岛提供随手收取和拿走的入口，剪贴板与截图历史负责记录，用户主动收入的材料留在织台。织流处理所选材料，按交付配置把成品送回。外部文件默认以引用保存，移除织台记录时保护磁盘原件。普通截图默认进入截图历史与剪贴板，用户点击「收入织台」才增加织台归属。[产品决策](../decisions/DECISIONS.md#L36) · [保留策略](../decisions/DECISIONS.md#L127) · [截图归属](PRD.md#L129)

## 实施追踪

| 阶段 | 已接入的日常操作 | 实现入口 |
|---|---|---|
| 1 · 收发 | 在列表或网格多选，从其中任意一张卡片拖出，普通「复制」也带上整组。一次 Finder 多文件复制形成的书函按成员导出。在织台主窗口接收文件、文字、原始图片和链接。 | [织台收发](../../WeavePivot/Plugins/DeskPlugin/DeskHubView.swift) · [批量交付](../../WeavePivot/Plugins/DeskPlugin/DeskTransferOutput.swift) |
| 2 · 找回 | 正常浏览和关键词检索每页 100 条，可继续加载。联合搜索覆盖织台全库，打开结果可定位旧项。在检视栏设置别名、标签，从类型菜单进入「失效引用」检查和重定位。 | [检索与定位](../../WeavePivot/Plugins/DeskPlugin/DeskStore+Discovery.swift) · [检视栏](../../WeavePivot/Plugins/DeskPlugin/DeskHubView+Discovery.swift) |
| 3 · 工作集 | 选中素材，点织台上方的公文匣图标，用名称新建工作集。以后可追加、排序、移出、整组取用，也可解散。成员关系和顺序保存在织台的本地数据库，解散只清除集合关系。 | [工作集界面](../../WeavePivot/Plugins/DeskPlugin/DeskWorksetsDialog.swift) · [工作集存储](../../WeavePivot/WeaveKernel/Storage/SQLiteAssetRepository+DeskWorksets.swift) |
| 4 · 产物回看 | 从当前选区运行匹配织流。点击完成提示，或从织流历史打开某一次运行，在织台核对输入与已写回的产物，然后选择下一次交付的材料。 | [产物界面](../../WeavePivot/Plugins/DeskPlugin/DeskRunResultsView.swift) · [运行回执](../../WeavePivot/WeaveKernel/FlowEngine/WorkflowOrchestrator+Execution.swift) |

现有 Quick Look、文件引用重定位、异步文件夹导出与织方继续参与上述流程。工作集允许同一素材出现在多个任务中，成员关系独立于剪贴板收藏板和场景织席。织流详情按一次运行展示关系，可表达多张图合成一个 ZIP。只复制或写入外部目录的织流会显示没有写回织台的产物。

## 验收与后续观察

逐项实测、性能取样条件、完整测试结果及回滚方式见[本次验收报告](../testing/reports/2026-12-10/desk-roadmap/REPORT.md)。

- 用一次真实任务观察跨天复用。第一天收入截图和文案，第二天追加 PDF，按保存的顺序打开，再将处理好的图片和原文案一起交付。
- 用自己的目标应用验证实际接收方式。Finder、纯文本编辑器和设计软件会选择不同的素材表示。
- 后续体验走查包括实体外接盘断开、系统 VoiceOver，以及开启减少动态效果和降低透明度后的全流程。
