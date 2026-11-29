# 织枢 WeavePivot V2.0 — 模块化高保真界面原型库

> **版本**：V2.0 正式定稿配套原型 · **最后校核**：2026-11-29 · **目标系统**：macOS 26.0+（Liquid Celadon Glass 液态青玉设计体系）
> **性质声明**：本目录下的 PNG 与 HTML 为**设计规格与交互对照原型（Design Prototypes）**，由本地确定性渲染管线结合独立资产、东方纹样、留白背景及 macOS 原生 SF Symbols 生成，供 M2–M8 原生 SwiftUI/AppKit 开发与评审对照，**不代表生产客户端运行截图**。其中品牌图标已在 2026-11-29 升级至 Brand V3（浅瓷青玉四方云结）；`components/` 下另附 2026-11-28 青玉组件扩展提案静态设计板（关联 `docs/design/COMPONENT_EXPANSION_PROPOSAL.md`）。

---

## 1. 一键打开交互式原型与工程批注总控台

在浏览器（推荐 Safari）中直接打开本地文件：
- **`design/prototypes/index.html`**
  - 支持在左侧快速切换全部 **6 大模块、14 张 `@2x` 高保真界面状态**；
  - 支持右上角一键开启/关闭 **「工程测量批注浮层」**（叠加显示逻辑点尺寸、圆角令牌与架构层级说明）。

---

## 2. 模块化原型分目录导览

| 模块目录 | 原型编号 | 包含的 `@2x` Retina 导出图与工程批注 | 目标版本 / 里程碑 |
|---|---|---|---|
| `island/` | `PROTO-ISL-01`<br/>`PROTO-ISL-02` | `prototype-island-states-light-v2@2x.png`（有刘海六态·浅色）<br/>`prototype-island-states-dark-v2@2x.png`（有刘海六态·深色）<br/>`prototype-island-fallbacks-v2@2x.png`（无刘海胶囊/菜单避让/降低透明度）<br/>配套批注：`island/SPEC.md` | **V0.1 Must（M2）** |
| `desk/` | `PROTO-DESK-01` | `prototype-desk-grid-multiselect-light-v2@2x.png`（主窗口网格与多选浮岛·浅色）<br/>`prototype-desk-grid-dark-v2@2x.png`（主窗口网格与多选浮岛·深色）<br/>`prototype-desk-list-empty-drop-light-v2@2x.png`（列表/竹影空态/拖放/缺失恢复）<br/>配套批注：`desk/SPEC.md` | **V0.1 Must/Should（M4）** |
| `clipboard/` | `PROTO-CLIP-01` | `prototype-clipboard-quickpanel-and-hub-light-v2@2x.png`（`⇧⌘V` 快取窗与主窗口检视）<br/>`prototype-clipboard-privacy-and-dark-v2@2x.png`（暂停横幅/敏感拦截/清空确认·深色）<br/>配套批注：`clipboard/SPEC.md` | **V0.1 Must/Should（M3）** |
| `capture/` | `PROTO-CAP-01`<br/>`PROTO-CAP-02` | `prototype-capture-region-and-preview-v2@2x.png`（`⇧⌘6` 框选器/放大镜/悬浮预览条）<br/>`prototype-capture-permission-and-ocr-v2@2x.png`（权限拒绝恢复卡 + 离线 OCR/标注）<br/>配套批注：`capture/SPEC.md` | **V0.1 Must（M4）**<br/>OCR 为 Could/V0.2 |
| `settings/` | `PROTO-SET-01` | `prototype-settings-privacy-and-shortcuts-light-v2@2x.png`（30天/500条/仅内存/热键冲突）<br/>`prototype-settings-general-and-about-dark-v2@2x.png`（双语/权限诊断/品牌 V2 关于页）<br/>配套批注：`settings/SPEC.md` | **V0.1 Must（M2–M5）** |
| `flow/` | `PROTO-FLOW-01`<br/>`PROTO-ARCH-01`<br/>`PROTO-FLOW-02` | `prototype-flow-presets-and-toolbox-light-v2@2x.png`（V0.2 织流预设与安全解压转换）<br/>`prototype-flow-configurable-editor-dark-v2@2x.png`（V0.3 可配置串行工作流编排器）<br/>配套批注：`flow/SPEC.md` | **V0.2（M6） / V0.3（M7）** |

---

## 3. 离线复现与 SHA-256 校验台账

- 完整导出清单与 SHA-256 摘要见 `design/prototypes/manifest-prototypes.csv`。
- 若修改了 `design/sources/prototypes/` 下的令牌或布局源码，可在仓库根目录执行以下命令离线重新生成全部 `@2x` 原型图与校验清单：
  ```bash
  swift design/sources/prototypes/export-sf-symbols.swift
  python3 design/sources/prototypes/generate_all.py
  ```
