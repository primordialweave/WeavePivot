# 织枢 WeavePivot — Release 构建、签名公证与干净安装卸载指南（`DIST-01` / ADR-008）

> **当前版本**：`0.1.0`（`macOS 26.0+` Universal Binary `arm64 + x86_64`，Release 启用 Hardened Runtime；每次发版由 `python3 scripts/wp.py version` 统一同步 4 处 Xcode 配置）
>
> **安全与许可红线**：仓库严禁内置证书、密钥或团队凭据；公证流程必须通过本地钥匙串 Profile 在维护者构建机运行；`.dmg` 与 `.zip` 分发包自动随附 `LICENSE`（`GPL-3.0-only`）、`NOTICE` 与 `THIRD_PARTY_NOTICES.md`。
>
> **GitHub 自动发版与官网对接**：详见 [GITHUB_WORKFLOW.md](GITHUB_WORKFLOW.md) 与 [.github/workflows/release.yml](../../.github/workflows/release.yml)。

---

## 1. 社区直发打包（无 Apple Developer 账号，默认 Ad-hoc + Hardened Runtime）

当前通过 GitHub Releases（推送 `vX.Y.Z` Tag 触发 `.github/workflows/release.yml`）与官网稳定直链分发 Universal（`arm64 + x86_64`）版本，无需 Apple Developer 账号即可完成全自动双架构构建、Hardened Runtime、`WeaveJSCWorker` 沙盒校验与 `.dmg` / `.zip` / `SHA256SUMS.txt` / `latest.json` / `RELEASE_NOTES_APPENDIX.md` 生成：

```bash
# 查看或统一更新 Xcode 4 处 MARKETING_VERSION / CURRENT_PROJECT_VERSION
python3 scripts/wp.py version
python3 scripts/wp.py version --set 1.0.1 --bump-build

# 本地执行社区直发完整打包
python3 scripts/wp.py package --dmg --zip --stable-alias --output-dir .build/release
```

脚本将校验：
1. 生成 `.build/m0/ReleaseDerivedData/Build/Products/Release/WeavePivot.app`（及 `--dmg`/`--zip` 下的 `WeavePivot-<tag>-universal.{dmg,zip}`、`SHA256SUMS.txt`、`latest.json`）；
2. `lipo -archs` 对 `WeavePivot` 与 `WeaveJSCWorker` 均包含 `x86_64` 与 `arm64`；
3. `xcrun vtool -show-build` 两个架构的 `minos` 均为 `26.0`；
4. `Info.plist` 内 `CFBundleShortVersionString` 合法且 `LSUIElement == true`；
5. `codesign -dv --verbose=4` 启用 Hardened Runtime（Ad-hoc 下为 `flags=0x10002(adhoc,runtime)`，Developer ID 下为 `0x10000(runtime)`），主程序与 `WeaveJSCWorker` **绝不含** `com.apple.security.get-task-allow`，且 `WeaveJSCWorker` 强制启用 `com.apple.security.app-sandbox = true`；
6. `codesign --verify --deep --strict` 通过。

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

验收命令：`spctl --assess --type execute --verbose=2 <app_path>` 必须输出 `accepted`。

---

## 3. 安装与干净卸载说明

- **安装**：将公证后的 `WeavePivot.app` 拖入 `/Applications/` 即可。应用默认 100% 本地离线运行，不安装常驻守护进程（`LaunchAgent`/`LaunchDaemon`），也不自动注入开机启动。
- **干净卸载**：
  1. 在菜单栏选择 **退出织枢（`⌘Q`）**；
  2. 将 `/Applications/WeavePivot.app` 移至废纸篓；
  3. 如需同时清除本地历史数据库、受管缓存与偏好文件，删除 `~/Library/Application Support/WeavePivot/`（此操作**绝不会**触碰用户桌面/文档中保留的外部原始文件）。
