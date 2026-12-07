# 织枢 WeavePivot — GitHub 研发协作、自动发版与官网直连接入指南

> **适用仓库**：`https://github.com/primordialweave/WeavePivot`
>
> **分发策略**：遵循 `ADR-008`（默认无 Apple Developer 账号社区直发，GitHub Releases + 官网直链；保留 Developer ID + Notarization 无缝升级接口）。

---

## 1. 日常需求、缺陷与 PR 协作闭环

### 1.1 用 GitHub Issues 驱动需求与缺陷
仓库已在 `.github/ISSUE_TEMPLATE/` 配置 3 套结构化表单并关闭空白 Issue：

| 表单 | 触发场景 | 自动标签 | 关键信息 |
| --- | --- | --- | --- |
| `feature_request.yml` | 新功能 / 交互改进 | `enhancement`, `triage` | 所属模块、目标里程碑（V0.1–V1.0）、验收标准、隐私/公开 API 红线自查 |
| `bug_report.yml` | 缺陷 / 崩溃 / 性能回退 | `bug`, `triage` | 版本号、macOS 版本、芯片架构、刘海/多屏形态、复现步骤、脱敏日志 |
| `engineering_task.yml` | 工具链 / 重构 / 技术债 | `chore` | 影响范围、门禁与文档完成标准 |

**推荐 Milestones**：在 GitHub 仓库中建立 `V0.1`、`V0.2`、`V0.3`、`V1.0` 与 `Backlog` 里程碑，Issue 评审通过后绑定里程碑与标签（`feat` / `bug` / `perf` / `security` / `ui` / `docs` / `chore`），合入 PR 时即可被 `.github/release.yml` 自动归类进 Release Notes。

### 1.2 分支与 PR 合并规范
1. **分支命名**：从 `main` 拉取语义化短分支，例如 `feat/clipboard-filter`、`fix/notch-half-point`、`chore/release-pipeline`。
2. **开发期快验证**：
   ```bash
   python3 scripts/wp.py verify --quick
   ```
3. **提 PR 前全量本地验收**：
   ```bash
   python3 scripts/wp.py verify --full --smoke-trials 1
   ```
4. **PR 模板与合入**：
   - 自动加载 `.github/pull_request_template.md`，关联 `Closes #<issue>` 并如实填报未执行项（Not Run）；
   - CI（`.github/workflows/ci.yml`）自动跑完 `standards-and-tooling`（Ubuntu 快速失败）与 `macos-build-and-test`（`macos-26` 全量单测 + Smoke + Release 门禁）；
   - 推荐开启 `main` 分支保护（禁止直接 push、要求 CI 两项检查全绿、采用 **Squash and merge** 保持线性提交历史）。

---

## 2. 一键发版流程（Tag 驱动自动构建与发布）

### 2.1 正式版与预发布版（Pre-release）发版步骤
1. 在 `main` 或发版分支统一更新 Xcode 版本号与构建号（同时校验 4 处 `project.pbxproj` 配置与 `plutil -lint`）：
   ```bash
   python3 scripts/wp.py version --set 1.0.1 --bump-build
   ```
2. 提交并合入 `main`：
   ```bash
   git commit -am "chore(release): bump version to 1.0.1"
   ```
3. 在 `main` 最新提交上打 SemVer Tag 并推送：
   - 正式版（会更新 `/releases/latest/` 固定下载直链）：
     ```bash
     git tag -a v1.0.1 -m "Release v1.0.1"
     git push origin v1.0.1
     ```
   - 预发布版（如 `v1.0.1-rc.1` / `v1.0.1-beta.1`，自动标记 GitHub `Pre-release`，**不会**覆盖官网 `/releases/latest/` 正式下载链接）：
     ```bash
     git tag -a v1.0.1-rc.1 -m "Pre-release v1.0.1-rc.1"
     git push origin v1.0.1-rc.1
     ```
4. `.github/workflows/release.yml` 自动执行：
   - **Preflight（Ubuntu）**：校验 Tag 与 `MARKETING_VERSION` 完全一致 + 40 条静态门禁 + CLI 自测（版本不匹配立刻秒级失败，不浪费 macOS Runner）；
   - **Build & Release（macOS 26）**：SwiftPM 14 模块 DAG（6 核心 + 8 插件）清理编译（0 警告）+ `swift test` 无头核心单测 → 全量 XCTest（Default Test Plan）与 Native Smoke → `wp.py package --dmg --zip --stable-alias` 构建 Universal（`arm64 + x86_64`）并校验 Hardened Runtime + `WeaveJSCWorker` App Sandbox → 自动合成 `.github/release.yml` 分类更新日志与双语安装/SHA-256/Gatekeeper 放行说明 → 通过内置 `gh release create` 发布 GitHub Release（零第三方 Action 依赖）。

### 2.2 手动发版演练（Draft Release）
在 GitHub → **Actions** → **WeavePivot Release** → **Run workflow** 中填入与当前 `MARKETING_VERSION` 匹配的 Tag（例如 `v1.0.0`），保持默认 `draft = true`，即可完整演练构建、上传产物并生成草稿 Release，确认无误后再公开。

---

## 3. GitHub Release 产物清单与官网直连对接

每次正式版发布后，GitHub Release 固定包含以下文件：

| 产物文件名 | 用途 |
| --- | --- |
| `WeavePivot-vX.Y.Z-universal.dmg`（及 `.sha256`） | 带版本号的推荐安装镜像（内含 `/Applications` 拖拽快捷方式） |
| `WeavePivot-vX.Y.Z-universal.zip`（及 `.sha256`） | 带版本号的压缩包 |
| `WeavePivot-universal.dmg`（及 `.sha256`） | **无版本号稳定别名**，供官网按钮免改代码永久直连 |
| `WeavePivot-universal.zip`（及 `.sha256`） | 无版本号稳定别名 |
| `SHA256SUMS.txt` | 全产物 SHA-256 校验总表 |
| `latest.json` | 官网前端静态版本元数据（版本号、发布时间、架构、签名模式、体积、SHA-256） |

### 3.1 官网零改动下载按钮（永久固定链接）
官网下载主按钮直接指向 GitHub Releases 稳定别名，每次发正式版自动生效，无需重新部署官网：

- **DMG 永久直链**：`https://github.com/primordialweave/WeavePivot/releases/latest/download/WeavePivot-universal.dmg`
- **ZIP 永久直链**：`https://github.com/primordialweave/WeavePivot/releases/latest/download/WeavePivot-universal.zip`
- **最新元数据 JSON**：`https://github.com/primordialweave/WeavePivot/releases/latest/download/latest.json`
- **全部历史版本页**：`https://github.com/primordialweave/WeavePivot/releases`

### 3.2 官网前端动态读取版本号与 SHA-256（示例）
```js
const LATEST_JSON =
  "https://github.com/primordialweave/WeavePivot/releases/latest/download/latest.json";

async function hydrateDownloadSection() {
  const res = await fetch(LATEST_JSON, { cache: "no-cache" });
  if (!res.ok) return;
  const data = await res.json();
  const dmg = data.artifacts.find((item) => item.kind === "dmg");
  // 示例字段：
  // data.version ("1.0.0"), data.minMacOS ("26.0"), data.signingMode ("adhoc-hardened")
  // dmg.downloadUrl, dmg.sizeBytes, dmg.sha256
  console.log("Latest WeavePivot:", data.version, dmg?.sha256);
}
```

> **提示**：若官网部署在 Cloudflare Pages / Vercel 等静态托管且需要避免国内网络或浏览器跨域重定向延迟，可在官网构建或边缘函数中定时镜像 `latest.json` 与 `.dmg`；应用本体严禁静默轮询该地址，仅允许用户手动点击「检查更新」时触发（见 `ADR-008`）。
