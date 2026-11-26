# M8（V1.0 旗舰稳定性、1,200+ 条检索性能、自愈与无障碍/Hardened Release 收官）实测报告

> **报告日期**：2026-11-26 · **关联需求**：`DATA-01`（V1.0 Maintain/Harden）、`CLIP-01`/`DESK-02`（V1.0 Harden）、`A11Y-01`（**V1.0 Complete**）、`DIST-01`（**V1.0 Complete**）  
> **前置本地提交**：M7 分批提交 `b55e485` → `c01ee1c` → `ff36ed1`（分支 `codex/poc-notch-window`，未推送）；**M8 增量当前保持未提交（Uncommitted）**  
> **硬件与系统基线**：MacBook Pro（`Mac16,8`，Apple M4 Pro，24 GB 内存），macOS `27.2.1`（`26B131`），Xcode `27.2`（`27B52`），Swift `6.4.2`。

---

## 1. 阶段交付摘要

1. **大库（`1,200+` 条）检索性能与索引调优（`DATA-01` / `CLIP-01` / `DESK-02`）**：
   - [SQLiteAssetRepository.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/Storage/SQLiteAssetRepository.swift)：新增复合索引 `idx_assets_kind_order`、基于 `SQL GROUP BY` 的轻量 `summaryCounts(scope:)`（零正文解码），并对纯 ASCII 字母数字查询走纯 `assets_fts MATCH`（消除全表 `LOWER(...) LIKE` 扫描，保留中文与符号子串 `LIKE` 回退）；实测 `1,200` 条混合库写入与双向检索整组 4 项单测合计 **`0.244s`**。
   - [ClipboardStore.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/ClipboardPlugin/ClipboardStore.swift)：`reload()` 改用 `summaryCounts` 统计各类型徽标并限制 `recentClipboard` / `desk` 检索索引加载上限（`60` 条），列表加载上限 `500` 条。
2. **Schema 版本治理、崩溃自愈与缩略图原子回收（`DATA-01` / `ADR-009`）**：
   - `SQLiteAssetRepository` 新增 `PRAGMA user_version = 1`（`schemaVersion()`）及 `verifyAndHealIndex()`（执行 `PRAGMA quick_check(1)` + FTS5 计数与 `integrity-check` 校验，发现失步时事务重建 `assets_fts`）。
   - [ThumbnailService.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveServices/ThumbnailService.swift) 新增防符号链接（`lstat` `S_IFREG`）磁盘清理 `removeThumbnails(for:pixelSizes:)`、`reconcileOrphanedThumbnails(keeping:pixelSizes:)` 与 `purgeAllThumbnails()`，并在 `ClipboardStore.remove(_:)`、`clearClipboardHistory()`、`DeskStore.removeAssets(ids:)` 及冷启动 `ApplicationController.performStartupSelfHeal()` 中贯通；外部用户源文件 100% 完好保留。
3. **无障碍完善与节流播报（`A11Y-01` V1.0 Complete）**：
   - 新增 [VoiceOverAnnouncer.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveServices/VoiceOverAnnouncer.swift)（`1.2s` 最小间隔防刷屏节流，VoiceOver 未开启时零开销跳过）；补齐 [FlowHubView.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/FlowPlugin/FlowHubView.swift) `⌘R` 运行快捷键与多处纯图标按钮中文/英文双语 `.accessibilityLabel`。
4. **隐私脱敏诊断与 `1.0.0` Hardened Release 打包就绪（`DIST-01` V1.0 Complete）**：
   - 新增 [DiagnosticReportBuilder.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/Security/DiagnosticReportBuilder.swift)，并在 [ShellViews.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ShellViews.swift) 关于页接入「复制脱敏诊断摘要」（零路径/标题/正文）。
   - 根工程 `MARKETING_VERSION = 1.0.0`、`CURRENT_PROJECT_VERSION = 100` 及 5 枚内置核心插件版本统一为 `1.0.0`；Release 目标开启 `ENABLE_HARDENED_RUNTIME = YES` 与 `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO`（消除 `get-task-allow` 调试权限残留）；[package-release.sh](file:///Users/willxue/will/primordialweave/WeavePivot/scripts/package-release.sh) 升级检查 `1.0.0`、`LSUIElement == true`、Hardened Runtime 标志、零调试权限及 `.zip` + `.sha256` 生成。

---

## 2. 实测验证结果（最后一次代码与工程配置修改后）

1. **`python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-26/m8-v10-flagship/after`**：退出码 `0`
   - `build.log: exit=0`、`tests.log: exit=0`、`signature.log: exit=0`、`entitlements.log: exit=0`
   - **单元测试（`WeavePivotTests.xctest`）**：**`Executed 88 tests, with 0 failures (0 unexpected) in 1.921 (1.942) seconds`**（`All tests` `1.943s`，含 `M8V10ReleaseReadinessTests` 4 组测试 `0.244s`）
   - **原生冒烟（`native-run-{1,2,3}.jsonl`）**：3 次独立启动均 **`{"failed": 0, "passed": 51, "skipped": 0, "total": 51}`**（新增 `v10-bundle-short-version`、`v10-plugins-unified-version`、`v10-redacted-diagnostics-clean`），负向对照 `exit=1` 正常
   - **资源基准（3 轮 9 样本，`resource-summary.json`）**：进程 CPU 占率 min `0.0068%` / median **`0.0557%`** / max `1.2859%`；RSS `149192704–178012160` bytes（约 `142.3–169.8 MiB`，中位 `173539328` bytes）
2. **`CREATE_ZIP=1 ./scripts/package-release.sh`**：`PKG_EXIT=0`，`** BUILD SUCCEEDED **`
   - 双架构 `x86_64 arm64`，均 `minos 26.0`
   - Release Entitlements 校验纯净（不含 `com.apple.security.get-task-allow`），Hardened Runtime（`flags=0x10002(adhoc,runtime)`）生效，`codesign --verify --deep --strict` 通过
   - 归档产物 `.build/m0/WeavePivot-Release.zip` SHA-256：`c2109f218c091b0a285561eff9d9b0745dcc30d4b5a1420a21de2011fd4f3655`
3. **编译警告、TCC 与隐私扫描**：
   - Debug / Tests / Release 全路径 **`ALL_SWIFT_WARNINGS=0`**；
   - 2 分钟内 `/usr/bin/log` TCC 检索 **0** 条授权记录；
   - `pgrep -fl WeavePivot` 无 `--smoke` 残留进程；
   - `grep -rn "/Users/" WeavePivot Tests` 仅命中 [SecurityGuards.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/Security/SecurityGuards.swift#L63) 脱敏正则。

---

## 3. 未执行（Not Run）与一键回滚

- **未执行（Not Run）**：
  - 真机 GUI 全键盘 Tab 流转、VoiceOver 真实读屏声音与焦点顺序走查、`Instruments` 实机能耗/内存轨迹录制；
  - `DOCK-01`（Conditional）独立 PoC、`EXT-01`（V1.x 范围）及开发者个人 Developer ID 证书重签与 Apple Notarization 线上提交。
- **一键回滚 M8（保留 M7 提交 `ff36ed1`）**：
  ```bash
  git restore --staged . && git checkout -- WeavePivot Tests WeavePivot.xcodeproj scripts/package-release.sh HANDOFF.MD docs/engineering/EXECUTION_CHECKLIST.md docs/engineering/M0_NATIVE_BASELINE.md docs/engineering/RELEASE_DISTRIBUTION.md
  git clean -fd WeavePivot/WeaveServices/VoiceOverAnnouncer.swift WeavePivot/WeaveKernel/Security/DiagnosticReportBuilder.swift Tests/Unit/M8V10ReleaseReadinessTests.swift docs/testing/reports/2026-11-26/M8-V10-RELEASE-READINESS.md docs/testing/reports/2026-11-26/m8-v10-flagship
  ```
