## 变更摘要（Summary）
<!-- 简明说明本 PR 解决什么问题、采用什么方案 -->

- **关联 Issue / 需求 ID**：Closes #
- **涉及模块**：<!-- 例如：WeaveIsland / WeaveDesk / WeaveKernel / scripts / docs -->

## 工程与安全检查（AGENTS.md §3 & §6）
- [ ] 仅使用公开 macOS API，无第三方未审批依赖、无静默后台联网
- [ ] 不破坏外部用户原始文件；日志与测试夹具不含个人隐私数据或本机路径
- [ ] 涉及 UI 文案已同步 `WeavePivot/Resources/*.xcstrings`（简中 + 英文）；新增图标已走 `.agents/skills/jade-icons`
- [ ] 已在根目录 `CHANGELOG.md` 的 `## [Unreleased]`（或发版版本章节）同步维护中英双语变更说明，并通过 `python3 scripts/wp.py changelog`
- [ ] 若踩到新坑或变更关键基线，已更新 `HANDOFF.MD`

## 验证记录（Verification）
<!-- 如实记录实际执行的命令与结果；未执行的项必须明确标注「未执行（Not Run）」 -->

- [ ] `python3 scripts/wp.py check --self-test`（49 条全栈规范门禁）
- [ ] `python3 scripts/wp.py verify --quick`（SwiftPM 16 模块 DAG + 3 个 ObjC Helper + CLI 自测，0 警告）
- [ ] `python3 scripts/verify-app.py --smoke-trials 1`（Xcode 构建、XCTest、Entitlements、Native Smoke）
- [ ] **未执行项（Not Run）**：<!-- 如无请写「无」，否则如实列出 -->

## 实测环境与回滚（Environment & Rollback）
- **实测机型 / macOS / Xcode**：<!-- 例如 MacBook Pro (arm64) / macOS 26.x / Xcode 26.x -->
- **回滚方式**：`git revert <commit_sha>`
