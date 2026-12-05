# 11 · 数据迁移兼容性与分级回滚方案（Migration & Rollback）

> **核心底线**：任何版本升级或回滚**绝不破坏既有用户 SQLite 数据、偏好配置或外部用户原始文件**。

## 1. 本地数据与配置前向/后向兼容性

1. **SQLite 资产数据库（`SQLiteAssetRepository`，`currentSchemaVersion = 5`）**：
   - 采用严格递增幂等的 `PRAGMA user_version` 串行迁移链：`v1 → v2（FTS5 与元数据扩展）→ v3（捕获工程与富文本附属）→ v4（smart_group 与 pinyin_index 回填，查询位显式 NULL 占位防列偏移）→ v5（ALTER TABLE assets ADD COLUMN board_ids_json TEXT）`。
   - 所有新增列均采用向后兼容的 `NULL` 默认值增列（`ALTER TABLE ... ADD COLUMN`），零破坏既有表记录与 `ManagedBlobs/` 二进制文件。
   - 若遇到未知损坏或高版本降级异常，存储层捕获错误自动切换 `:memory:` 实例并置 `isStorageDegraded = true` 横幅告警，**绝不静默 `DROP` 或覆盖用户原有 `.sqlite` 文件**。
2. **用户与插件偏好设置（`SettingsStore` / `PluginSettingsStore`）**：
   - `UserSettings`、`IslandPreferences`、`AppearancePreferences` 与 `PortablePreferencesBundle` 的自定义 `init(from:)` 对全部后续演进字段（如 `island`、`appearance`、`clipboardPinboards`、`clipboardPlainTextBundleIDs`、`clipboardPasteQueueAfterKey`、`clipboardOnDeviceIntelligenceEnabled`、`pluginNetworkPermissions`）均使用 `decodeIfPresent` 回退安全默认值；
   - 旧版 `GlobalShortcutAction` 自定义键位自动无损映射至 V2 命名空间 `ShortcutActionID`。

## 2. 分级回滚操作手册

| 场景 | 回滚粒度与执行方式 | 数据与外部文件影响 |
|---|---|---|
| **开发期单阶段回滚（Phase 5 / Phase 6 未提交工作树）** | **严禁整仓 `git checkout -- .`**（保护同分支未提交特性）；按 `HANDOFF.MD` 对应阶段清单删除该阶段新增测试/文档文件，并对修改的源码与 `project.pbxproj` 按 `git diff` 逐文件还原 | Phase 5 与 Phase 6 **零 SQLite schema 变更**（保持 `v5`），回滚零数据迁移副作用 |
| **已提交架构批次级回滚（Phase 3 / Phase 4）** | 在干净工作树对目标提交执行 `git revert <commit-sha>`（如 `c742d52` 或 `88cd6bd`），随后运行 `python3 scripts/check-engineering-standards.py` 与 `xcodebuild test` 验证 | SQLite 仍保持兼容，外部原文件零影响 |
| **终端用户正式版回退上一安装包** | 退出织枢（`⌘Q`），用旧版公证 `WeavePivot.app` 覆盖 `/Applications/WeavePivot.app` 后重开；即使跨 schema 小版本回退触发降级保护，原磁盘库依然完好保留 | `~/Library/Application Support/WeavePivot/` 与用户外部原文件 100% 完好 |
