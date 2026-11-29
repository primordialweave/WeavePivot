# 织枢 WeavePivot — 研发里程碑与迭代实施计划 V2.0 正式定稿

> **文档版本**：V2.1 正式定稿 · **最后更新**：2026-11-29 · **目标平台**：macOS 26.0+（Swift 6 + SwiftUI + AppKit + Liquid Glass）
> **状态校准**：M0–M8 全部核心工程模块、剪贴板与织岛「金纬」24/24、青玉组件图鉴与 Brand V3 品牌资产升级均已落地并通过 213/213 单元测试与 56/56 冒烟校验；项目当前处于 **「实机手工回归缺陷收口 → VoiceOver/Instruments/多机型验收 → Developer ID 签名与 Apple 公证发布」** 阶段。

---

## 1. 总体研发策略

拒绝一次性堆砌庞杂半成品，采用**「架构定稿 → 原型精修 → 垂直切片渐进交付」**的精品工程路径：
1. 先在 V0.1 将「**织岛唤起 → 剪贴板/区域截图采集 → 织台统一暂存与拖出**」核心闭环打磨至商业级原生品质；
2. 再于 V0.2 引入面向用户的「织流预设工作流」与「归档解压/图片转换」；
3. 最后在 V0.3 演进为「可配置串行工作流编排器」，并于 V1.0 完成旗舰级稳定性与商业化公证分发。

---

## 2. 里程碑全景路线与准出门禁（M0 ～ M7）

```mermaid
flowchart LR
    M0["M0 原生壳层基线<br/>(本地已跑通)"] --> M1["M1 三大技术 PoC<br/>(核心已验证)"]
    M1 --> P["原型深化阶段<br/>(完善独立标注原型)"]
    P --> M2["M2 液态青玉底座与织岛"]
    M1 --> M3["M3 剪贴板与本地存储"]
    M2 --> M4["M4 区域截图与织台闭环"]
    M3 --> M4
    M4 --> M5["M5 V0.1 稳定化与公证 Beta"]
    M5 --> M6["M6 V0.2 织流预设与工具箱"]
    M6 --> M7["M7 V0.3 可配置工作流"]
```

| 里程碑 | 阶段名称 | 核心交付物（Deliverables） | 阻塞准出门禁（Exit Gate） |
|---|---|---|---|
| **M0** | **决策与原生壳层基线** | 根 `WeavePivot.xcodeproj`、菜单栏入口、窗口复用、双语切换、ADR-001～015 正式定稿 | 真机编译通过 + 12 项单元测试与冒烟退出零残留（**本地基线已通过**） |
| **M1** | **核心平台可行性探路** | `poc/notch-window`、`poc/clipboard`、`poc/screen-capture` 独立实验与实测报告 | R1–R4 核心机制跑通，明确刘海整数外框遮罩与粘贴板多表示回退方案（**自动化与刘海对齐已就绪**） |
| **M1.5** | **模块化界面原型完善** | 基于 V2.0 液态青玉规范拆分制作 `design/prototypes/` 下织岛、织台、剪贴板、截图、设置独立原型 | 消除早期概念图历史偏差，明确尺寸、焦点顺序与空/错状态标注 |
| **M2** | **液态青玉底座与织岛正式化** | 工程升级至 `macOS 26.0+`；落地 `DesignSystem`（语义令牌、Liquid Glass 容器、12 组件、品牌菜单栏模板）；建立 `WeavePluginKit/` 最小契约与 `WeaveKernel/StageHosts/` 织岛舞台，正式实现织岛与全局快捷键 `CORE-02` | `TC-CORE-01/02` 与 `TC-ISL-01..06` 通过；深浅色、降低透明度与减少动态效果实机达标；零焦点窃取 |
| **M3** | **统一领域存储与剪贴板中枢** | `WeavePluginKit/` 素材模型与 `WeaveKernel/Storage/`（SQLite/SwiftData + UUID 安全缓存池）；正式实现多表示容错回退粘贴板监听、30天/500条保留、仅内存模式、暂停与一键清空；落地 `Plugins/ClipboardPlugin` | `TC-CLIP-01..05` 与 `TC-DATA-01` 通过；暂停零采集且恢复不回溯；清空不伤外部原件 |
| **M4** | **区域截图与织台完整闭环** | 正式实现 `Plugins/CapturePlugin`（多屏/Retina 框选、液态玻璃预览条、权限恢复引导、可选 OCR）与 `Plugins/DeskPlugin`（统一侧栏主窗口、网格/列表、多选浮岛、`NSItemProvider` 拖入拖出） | `TC-CAP-01..03` 与 `TC-DESK-01..04` 通过；跑通「剪贴板/截图 → 织台 → 跨应用拖出」全链路 |
| **M5** | **V0.1 稳定打磨与公证发布** | 多显示器/全屏/睡眠唤醒回归、全键盘与 VoiceOver 走查、Instruments 功耗内存调优、Developer ID 签名与 Apple 公证安装包 | 全部 V0.1 **Must** 用例 100% 通过，零 Blocker/Critical 缺陷，公证安装无拦截 |
| **M6** | **V0.2 织流预设与工具箱** | 侧栏解锁「织流」预设（截图提取文字清洗、批量转图、素材归档）、安全 ZIP 预览解压、条件准入 `POC-DOCK` | V0.2 专项安全测试（防解压穿越/解压炸弹）与端到端预设流程通过 |
| **M7** | **V0.3 可配置串行工作流** | 可配置工作流编排器、参数校验、中断取消、失败重试与运行历史记录 | 复杂异常中断下状态可恢复、幂等安全 |

---

## 3. 工作准备就绪（DoR）与完成定义（DoD）

### 3.1 任务就绪标准（Definition of Ready）
每个开发切片（Issue / 任务卡）开工前必须明确：① 关联的需求 ID（如 `ISL-02`）与测试用例编号（如 `TC-ISL-02`）；② 对应的模块设计原型或明确状态表；③ 涉及的公开 macOS API 与系统权限边界；④ 受影响的文件路径与回滚方案。

### 3.2 任务完成定义（Definition of Done）
1. 在 `macOS 26.0+` 目标配置下零错误编译通过，无新增未解释编译警告；
2. 纯逻辑具备非托管单元测试，平台适配器具备 Fake 契约测试或实机验证日志；
3. 权限未授、被拒、撤回及外部文件丢失场景均有用户友好的中文恢复界面，零静默失败；
4. 完整支持中英双语本地化、全键盘操作、VoiceOver 标签、深浅色、「降低透明度」与「减少动态效果」；
5. 诊断日志零隐私泄露，删除逻辑零外部源文件破坏；
6. 提交运行态真实截图（涉及 UI 改动时）及准确测试结果，未执行的真机项如实标记为 **未执行（Not Run）**。

---

## 4. 当前收口与下一阶段推进序列（V1.0 实机收尾 → V1.x）

> 注：原 M1.5–M8 工程实现十项序列已全部落地（详见 [EXECUTION_CHECKLIST.md](EXECUTION_CHECKLIST.md)）。当前优先级聚焦以下实机验证与发布收口项：

1. **剪贴板与金纬实机回归清零**：对照 [CLIPBOARD_MANUAL_TEST_PLAN.md](../testing/CLIPBOARD_MANUAL_TEST_PLAN.md) 与 [2026-11-28 实机报告](../testing/reports/2026-11-28/clipboard-manual/REPORT.md)，修复已定位的实机未通过与部分验证条目并复测。
2. **织岛真机体验闭环**：对照 [ISLAND_MANUAL_TEST_PLAN.md](../testing/ISLAND_MANUAL_TEST_PLAN.md) 与 [2026-11-28 织岛验收报告](../testing/reports/2026-11-28/island-manual/REPORT.md)，完成实体刘海贴合观感、触控板惯性、跨应用物理拖放与多显示器/全屏回归。
3. **青玉组件业务页推广**：经维护者确认后，将 [COMPONENT_EXPANSION_PROPOSAL.md](../design/COMPONENT_EXPANSION_PROPOSAL.md) 已在图鉴验收的共享组件渐进替换到剪贴板、织台、截图、织流与设置业务页。
4. **全量无障碍与性能实测**：在实机上执行人工 VoiceOver 朗读、系统级「降低透明度 / 减少动态效果 / 增加对比度」切换、Instruments 功耗内存剖析，以及 macOS 26.0 与 Intel 机型矩阵验证。
5. **Developer ID 签名与 Apple 公证分发（`DIST-01`）**：按 [RELEASE_DISTRIBUTION.md](RELEASE_DISTRIBUTION.md) 在维护者构建机执行正式签名、公证、装订与 `spctl --assess` 验收。
6. **V1.x 远期评估项**：仅在独立 `poc/dock-preview/` 实证可行后评估 `DOCK-01`；按 ADR-016 推进 `EXT-01`（ExtensionKit / JavaScriptCore 外部扩展宿主桥）。
