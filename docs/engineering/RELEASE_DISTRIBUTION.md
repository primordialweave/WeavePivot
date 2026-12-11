# 织枢 WeavePivot — Release 构建、签名公证与干净安装卸载指南（`DIST-01` / ADR-008）

> **版本与平台**：运行 `python3 scripts/wp.py version` 查看 Xcode 配置的当前版本。最低系统为 `macOS 26.0`，Release 启用 Hardened Runtime。
>
> **安全与许可红线**：仓库严禁内置证书、密钥或团队凭据；公证流程必须通过本地钥匙串 Profile 在维护者构建机运行；`.dmg` 与 `.zip` 分发包自动随附 `LICENSE`（`GPL-3.0-only`）、`NOTICE` 与 `THIRD_PARTY_NOTICES.md`。
>
> **GitHub 自动发版与官网对接**：详见 [GITHUB_WORKFLOW.md](GITHUB_WORKFLOW.md) 与 [.github/workflows/release.yml](../../.github/workflows/release.yml)。

---

## 1. 社区直发打包（无 Apple Developer 账号，默认 Ad-hoc + Hardened Runtime）

通过 GitHub Releases 与官网分发 macOS 安装包。Release 一次构建 Universal（`arm64 + x86_64`），再分别导出通用、Apple 芯片和 Intel 芯片 DMG。ZIP 仍提供通用版。

```bash
# 查看或统一更新 Xcode 4 处 MARKETING_VERSION / CURRENT_PROJECT_VERSION
python3 scripts/wp.py version
python3 scripts/wp.py version --set 1.0.1 --bump-build

# 本地执行社区直发完整打包
python3 scripts/wp.py package --dmg --zip --stable-alias --output-dir .build/release
```

- `--dmg` 生成 `WeavePivot-universal.dmg`、`WeavePivot-arm64.dmg` 和 `WeavePivot-x86_64.dmg`。Apple 芯片可选 `arm64`，Intel 芯片可选 `x86_64`。通用包可在两类芯片上运行。
- `--zip` 生成带版本号的通用 ZIP。`--stable-alias` 额外生成 `WeavePivot-universal.zip`。`latest.json` 标注各包的 `architecture`，下载链接固定到具体版本 Tag。`SHA256SUMS.txt` 覆盖所有安装包和 ZIP 别名。
- 每个 DMG 以只读方式挂载验收。包内 `WeavePivot` 和 `WeaveJSCWorker` 需具有对应的精确架构集合以及 macOS `26.0` 部署下限。脚本同时校验安装链接、许可证、版本、Hardened Runtime、Worker 沙盒及严格签名。
- 打开 DMG 后，将左侧织枢图标拖到右侧 Applications 即可安装。Finder 使用静态窗口背景，悟空脚下的金箍棒和向右光迹始终可见。Finder 的公开接口不向背景提供文件拖动事件。

### 首次运行说明（无 Apple 公证时的 macOS Gatekeeper 放行）

由于社区直发包采用 Ad-hoc 签名（无 Apple Developer ID 公证），用户从浏览器下载后首次打开可能收到 macOS「无法验证开发者 / 已损坏」拦截。用户可在验证 `SHA256SUMS.txt` 后按以下任一方式放行：

1. 将 `WeavePivot.app` 拖入 `/Applications/`；
2. 方式 A：**系统设置 → 隐私与安全性 → 安全性 → 仍要打开**；
3. 方式 B（终端一键移除下载隔离属性）：
   ```bash
   xattr -dr com.apple.quarantine /Applications/WeavePivot.app
   ```

---

## 2. 可选升级路径：Developer ID 签名与 Apple 公证（Notarization）

未来若接入 Apple Developer ID 证书，在发布机一次性配置公证钥匙串凭据后，传入环境变量与 `--distribution` 即可无缝切换至公证流水线（无需改动打包代码）：

```bash
# 仅首次在本机钥匙串保存凭据（不入库）
xcrun notarytool store-credentials "WeavePivot-Notary" \
  --apple-id "<APPLE_ID>" \
  --team-id "<TEAM_ID>" \
  --password "<APP_SPECIFIC_PASSWORD>"

# 签名 + 打包 + 公证 + 装订 + Gatekeeper 验收
DEVELOPER_ID_SIGNING_IDENTITY="Developer ID Application: <Your Name> (<TEAM_ID>)" \
NOTARY_KEYCHAIN_PROFILE="WeavePivot-Notary" \
python3 scripts/wp.py package --dmg --zip --distribution
```

Developer ID 模式逐项签名、公证、装订并验收三个镜像，解包后的应用需通过 `spctl --assess --type execute --verbose=2 <app_path>`。ZIP 中的通用应用一并装订与验收。

---

## 3. 安装与干净卸载说明

- **安装**：将公证后的 `WeavePivot.app` 拖入 `/Applications/` 即可。应用默认 100% 本地离线运行，不安装常驻守护进程（`LaunchAgent`/`LaunchDaemon`），也不自动注入开机启动。
- **干净卸载**：
  1. 在菜单栏选择 **退出织枢（`⌘Q`）**；
  2. 将 `/Applications/WeavePivot.app` 移至废纸篓；
  3. 如需同时清除本地历史数据库、受管缓存与偏好文件，删除 `~/Library/Application Support/WeavePivot/`（此操作**绝不会**触碰用户桌面/文档中保留的外部原始文件）。

## 4. 应用内更新

「设置 → 关于 → 检查更新」获取官方 GitHub Releases 的稳定版。发现新版本后显示发布说明，选择「下载」开始获取对应芯片的 DMG。「后台下载」收起窗口，回到「关于」可查看进度。通用设置中的「自动检查更新」默认关闭，打开后在启动时及运行期间每 24 小时检查一次，发现新版本时在屏幕右下角提醒。

更新器核对下载大小和 SHA-256。运行中的应用具有 Developer ID 签名且位于可写的 `/Applications` 或 `~/Applications` 时，下载后的应用须通过同发布者签名、公证、版本及架构检查，随后替换并重新打开。社区包和本地开发签名包在验证摘要后提供「打开安装包」，由用户在 Finder 完成替换。
