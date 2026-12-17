# 11 · 数据迁移兼容性与分级回滚方案（Migration & Rollback）

> **更新日期**：2026-12-16 · **核心底线**：任何版本升级或回滚**绝不破坏既有用户 SQLite 数据、偏好配置或外部用户原始文件**。

## 1. 本地数据与配置前向/后向兼容性

1. **SQLite 资产数据库（`SQLiteAssetRepository`，`currentSchemaVersion = 8`）**：
   - 采用严格递增幂等的 `PRAGMA user_version` 串行原子迁移链（`BEGIN IMMEDIATE ... COMMIT` 包裹，`beforeCommit` 异常触发原子回滚保持原版本不脏写）：
     - `v1 → v2`（`custom_alias`, `tags_json`）
     - `v2 → v3`（`capture_project_json`, `original_blob_id`, `original_blob_ext` 非破坏性截图标注工程）
     - `v3 → v4`（`bundled_file_paths_json`, `qr_payloads_json`, `smart_group_mask`, `pinyin_search` 及 `idx_assets_scope_smart` 索引并一次性回填）
     - `v4 → v5`（`board_ids_json` 自定义钉板成员）
     - `v5 → v6`（HTML 文本与首批源码文件 `smart_group_mask.code` 回填）
     - `v6 → v7`（扩展源码语言注册表 `SourceCodeLanguage` 识别与智能分组位回填）
     - `v7 → v8`（对齐 `assets_fts.rowid` 与 `assets.rowid` 并提供 `realignFTSRowidsStatic`，将 FTS 更新/删除从 `O(N)` 全表扫描降至 `O(log N)` B-Tree 查找）
   - 阶段 2 起冷启动 `ManagedBlobStore.openAsync` 与 `SQLiteAssetRepository.openAsync` 全程在后台 `Task.detached(priority: .utility)` 执行，主线程引导期间的读写经 `drainInFlightWrites()` 两阶段无损合入，并在挂载前后精确区分按条件清空（如 `.unpinned`，保留冷启动期已钉选条目）与全清（`.all`）。
   - 所有新增列均采用向后兼容的 `NULL` / `0` 默认值增列（`ALTER TABLE ... ADD COLUMN`），零破坏既有表记录与 `ManagedBlobs/` 二进制文件；若遇到未知损坏或高版本降级异常，存储层通过 `degradeToMemoryOnly` 自动切换 `:memory:` 实例并置 `isStorageDegraded = true` 横幅告警，**绝不静默 `DROP` 或覆盖用户原有 `.sqlite` 文件**。
2. **用户与插件偏好设置（`SettingsStore` / `PluginSettingsStore`）**：
   - `UserSettings`、`IslandPreferences`、`AppearancePreferences` 与 `PortablePreferencesBundle` 的自定义 `init(from:)` 对全部后续演进字段均使用 `decodeIfPresent` 回退安全默认值；
   - 旧版 `GlobalShortcutAction` 自定义键位自动无损映射至 V2 命名空间 `ShortcutActionID`；
   - 阶段 3 将遗留 `UserDefaults.standard` 键（`WeavePivot.DeveloperMode`、`WeavePivot.Toolbox.FavoriteToolIDs`）单向懒迁移入 `SettingsStore` / `PluginSettingsStore`，测试实例默认 `legacyDefaults: nil` 零污染宿主机偏好。

## 2. 分级回滚操作手册

| 场景 | 回滚粒度与执行方式 | 数据与外部文件影响 |
|---|---|---|
| **阶段 3 局部或整阶段回滚（`a4607dc..HEAD`）** | 严禁篡改 `c07186e..a4607dc` 已完成历史；单波撤回可执行 `git revert <commit-sha>` 或 `git reset --soft HEAD~1`（逐笔撤回 Commit 5 / `TD-06` `d076600` / Wave 2 `ab2a2ea` / Wave 1B `aa0f7f5` / Wave 1A `8636cb0`）；整阶段无损撤回可执行 `git reset --soft a4607dc` 并核验 `scripts/check-engineering-standards.py` | 阶段 3 **零 SQLite schema 变更**（保持 `v7`），`UserDefaults` 兼容迁移可读旧键，外部用户原文件零影响 |
| **已提交阶段批次级回滚（阶段 1 / 阶段 2）** | 在干净工作树对目标提交执行 `git revert <commit-sha>` 或回退至目标里程碑基线，随后运行 `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py` 与 `swift build` 验证 | SQLite 保持幂等前向兼容，外部原文件与 `/tmp/weavepivot-pre-m1-backup/` 零触碰 |
| **终端用户正式版回退上一安装包** | 退出织枢（`⌘Q`），用旧版公证 `WeavePivot.app` 覆盖 `/Applications/WeavePivot.app` 后重开；即使跨 schema 小版本回退触发降级保护，原磁盘库依然完好保留 | `~/Library/Application Support/WeavePivot/` 与用户外部原文件 100% 完好 |
