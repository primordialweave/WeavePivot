# 织枢 WeavePivot

> **以织为枢 · 事随心成** —— 专为 **macOS 26+** 打造的原生「液态青玉（Liquid Celadon Glass）」桌面效率与素材流转中枢。

织枢（WeavePivot）由 **Primordial Weave（原初织界）** 倾力打造，基于 **Swift 6 + SwiftUI + AppKit** 原生构建，围绕 **「织岛（感知入口） → 织台（统一承载） → 织流（串行处理）」** 三维一体模型，将分散的剪贴板历史、区域截图、文件暂存与工作流处理编织为自然、低打扰、100% 本地隐私可控的连续体验。

---

## 当前项目状态

- **规格与视觉定稿（V2.0 正式定稿）**：全仓库产品、设计、交互、架构、测试与决策（ADR-001～019）已完成全中文深度定稿并消除历史冲突；锁定 **macOS 26.0+** 原生 **Liquid Glass** 分层渲染与 **Developer ID 独立公证分发** 路线。
- **设计源资产与模块化原型库（`design/`）**：已交付品牌素材 V2、第一批专属功能图标与东方纹样、第二批无缝材质与留白界面背景，并完成全套 **6 大模块、14 张 `@2x` Retina 高保真界面原型**（见 [原型导览](design/prototypes/README.md) 与交互式工作台 `design/prototypes/index.html`）。
- **原生工程与技术探路**：根工程 `WeavePivot.xcodeproj` 已通过 M0 原生生命周期壳层验证；`poc/notch-window`、`poc/clipboard`、`poc/screen-capture` 三大隔离可行性实验已完成编译、自动化测试与刘海像素级贴合攻关。

---

## 核心产品演进路线图

| 版本 | 阶段定位 | 核心能力范围 |
|---|---|---|
| **V0.1（MVP）** | **精品核心闭环** | 菜单栏与无冲突全局快捷键、**织岛**全状态交互（刘海光学黑融合 + 展开态液态青玉玻璃 + 无刘海胶囊降级）、**剪贴板中枢**（文本/富文本/图片/文件/链接，30天/500条持久化与仅内存模式，多表示容错回退，暂停与敏感保护）、**区域截图**（多屏精确裁剪、液态玻璃预览条、权限恢复；离线 OCR 与标注为可选增强）、**织台**（统一侧栏工作区、网格/列表、多选浮岛、`NSItemProvider` 无损拖放）。 |
| **V0.2** | **效率扩展与织流首秀** | 面向用户的 **织流（Weave Flow）预设工作流**（截图提取文字清洗、图片批量转换、素材归档）、安全 **ZIP 预览与解压**、图片格式转换，以及经独立公开 API 验证后的轻量窗口预览辅助。 |
| **V0.3** | **可配置自动化** | **可配置串行工作流编排器**（步骤编排、参数校验、中断取消、失败重试与运行历史）及可选轻量规则触发。 |
| **V1.0+** | **旗舰成熟版** | 全场景性能功耗标杆调优、全量无障碍深度认证、商业级公证分发与端侧隐私扩展生态。 |

---

## 全套正式定稿文档导航

| 领域分类 | 核心权威文档 |
|---|---|
| **治理与决策** | [架构与产品决策记录 ADR（DECISIONS.md）](docs/decisions/DECISIONS.md) · [AI 协作研发契约（AGENTS.md）](AGENTS.md) · [工程交接与踩坑台账（HANDOFF.MD）](HANDOFF.MD) |
| **产品定义** | [产品愿景与战略（PRODUCT_VISION.md）](docs/product/PRODUCT_VISION.md) · [功能矩阵与路线图（FEATURE_MATRIX.md）](docs/product/FEATURE_MATRIX.md) · [产品需求规格说明书（PRD.md）](docs/product/PRD.md) |
| **设计与交互** | [设计系统与液态青玉规范（DESIGN_SYSTEM.md）](docs/design/DESIGN_SYSTEM.md) · [全局交互规范（INTERACTION_SPEC.md）](docs/design/INTERACTION_SPEC.md) · [织岛专项规格（WEAVE_ISLAND_SPEC.md）](docs/design/WEAVE_ISLAND_SPEC.md) · [视觉资产规范（ASSET_GUIDELINES.md）](docs/design/ASSET_GUIDELINES.md) · [视觉资产与原型总清单（ASSET_INVENTORY.md）](docs/design/ASSET_INVENTORY.md) |
| **工程与架构** | [系统技术架构（ARCHITECTURE.md）](docs/engineering/ARCHITECTURE.md) · [仓库目录契约（REPOSITORY_STRUCTURE.md）](docs/engineering/REPOSITORY_STRUCTURE.md) · [技术可行性评估（TECHNICAL_FEASIBILITY.md）](docs/engineering/TECHNICAL_FEASIBILITY.md) · [研发迭代计划（DEVELOPMENT_PLAN.md）](docs/engineering/DEVELOPMENT_PLAN.md) · [里程碑核查单（EXECUTION_CHECKLIST.md）](docs/engineering/EXECUTION_CHECKLIST.md) · [测试计划（TEST_PLAN.md）](docs/engineering/TEST_PLAN.md) · [AI 协同研发指南（AI_DEVELOPMENT_GUIDE.md）](docs/engineering/AI_DEVELOPMENT_GUIDE.md) |
| **基线与实测证据** | [M0 原生壳层说明](docs/engineering/M0_NATIVE_BASELINE.md) · [M0 实测报告](docs/testing/reports/2026-11-17/M0-NATIVE-SHELL.md) · [POC-NOTCH 报告](docs/testing/reports/POC-NOTCH-2026-11-17.md) · [POC-CLIP 报告](docs/testing/reports/2026-11-17/POC-CLIP.md) · [POC-CAP 报告](docs/testing/reports/2026-11-17/POC-CAP.md) · [POC-FUSION 报告](docs/testing/reports/2026-11-21/POC-FUSION.md) · [POC-FUSION 掉帧实测](docs/testing/reports/2026-11-22/POC-FUSION-HITCHES.md) · [POC-MAGNET 报告](docs/testing/reports/2026-11-24/POC-MAGNET.md) |

---

## 快速体验当前本地工程基线

```bash
# 运行根工程 M0 原生壳层完整验证（编译 + 非托管单元测试 + 签名检查 + 冒烟测试）
python3 verify-m0.py

# 分别体验三大隔离技术实验包
swift test --package-path poc/notch-window
swift test --package-path poc/clipboard
swift test --package-path poc/screen-capture
```

继续任何设计与编码工作前，请务必先阅读 [AGENTS.md](AGENTS.md) 与 [HANDOFF.MD](HANDOFF.MD)。
