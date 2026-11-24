# PROTO-SET-01 — 偏好设置与品牌关于页（Settings & About）工程批注单

> **原型编号**：`PROTO-SET-01` · **版本归属**：V0.1 Must（贯穿 M2–M5）
> **关联需求与测试**：`CORE-01`、`CORE-02`、`CLIP-02`、`DATA-01`、`A11Y-01`、`ADR-008/009/010` · 对应 `TC-CORE-01/02`、`TC-CLIP-04`
> **源与导出文件**：
> - 隐私存储策略与全局热键冲突（浅色）：`source-settings-privacy-and-shortcuts.html` → `prototype-settings-privacy-and-shortcuts-light-v2@2x.png`（`1440×820 pt` / `2880×1640 px @2x`）
> - 通用语言、无障碍与品牌 V2 关于页（深色）：`source-settings-general-and-about.html` → `prototype-settings-general-and-about-dark-v2@2x.png`（`1440×800 pt` / `2880×1600 px @2x`）

---

## 1. 表单项与 `UserSettings` 领域字段映射

| 界面设置项 | 对应领域字段 | 出厂默认值（依据 ADR-009 / CORE-02） |
|---|---|---|
| 仅内存无痕模式开关 | `clipboardMemoryOnlyMode` | `false`（开启后零写盘，退出即销毁） |
| 剪贴板默认保留时长 | `clipboardMaxAgeDays` | `30` 天（可选 1 / 7 / 30 / 90 天） |
| 剪贴板保留条数与单条上限 | `clipboardMaxCount` / `clipboardMaxSinglePayloadBytes` | `500` 条 · 单条 `≤ 10 MB`（总缓存池软上限 `512 MB`） |
| 敏感标记拦截与排除应用列表 | `skipConcealedTypes` / `excludedBundleIdentifiers` | 开启自动跳过密码标记；支持添加启发式排除应用并附诚实边界说明 |
| 全局快捷键组 | `hotkeys` | 织岛 `⌥Space`、剪贴板 `⇧⌘V`、区域截图 `⇧⌘6`、主窗口 `⇧⌘D` |
| 织岛目标屏幕策略 | `islandDisplayPolicy` | `.pointerScreen`（跟随鼠标所在屏幕） |
| 界面语言 | `language` | `.system`（支持免重启切换简体中文 / English） |
| 外部文件拖入织台方式 | `deskImportCopyByDefault` | `false`（默认建立非破坏性 Bookmark 引用） |

---

## 2. 品牌关于页（About）资产接入规范

- 采用品牌 V2 已交付的 `brand-weavepivot-mark-primary` 立体青玉双环标志、转曲中英字标及独立朱砂印 `brand-weavepivot-seal-vermilion`（朱砂印独立置于字标右侧，不参与中轴偏移计算），严禁在安装包内附带第三方字体二进制文件。
