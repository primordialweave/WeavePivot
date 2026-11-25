# 织枢 WeavePivot — Release 构建、签名公证与干净安装卸载指南（`DIST-01` / ADR-008）

> **适用版本**：V0.1 Beta 及正式版（`macOS 26.0+` Universal Binary `arm64 + x86_64`）  
> **安全红线**：仓库严禁内置证书、密钥或团队凭据；公证流程必须通过本地钥匙串 Profile 在维护者构建机运行。

---

## 1. 本地无凭据验证构建（当前默认 Ad-hoc）

在不持有 Developer ID 证书时，可使用脚本执行双架构 Release 构建与代码签名完整性校验：

```bash
chmod +x scripts/package-release.sh
./scripts/package-release.sh
```

脚本将校验：
1. 生成 `.build/m0/ReleaseDerivedData/Build/Products/Release/WeavePivot.app`；
2. `lipo -info` 包含 `x86_64` 与 `arm64`；
3. `otool -l` 两个架构的 `minos` 均为 `26.0`；
4. `codesign --verify --deep --strict` 通过，无 Test Entitlements 污染。

---

## 2. Developer ID 签名与 Apple 公证（Notarization）

发布外发安装包前，在维护者本机一次性存储公证钥匙串凭据，随后传入环境变量执行完整公证：

```bash
# 仅首次在本机钥匙串保存凭据（不入库）
xcrun notarytool store-credentials "WeavePivot-Notary" \
  --apple-id "<APPLE_ID>" \
  --team-id "<TEAM_ID>" \
  --password "<APP_SPECIFIC_PASSWORD>"

# 签名 + 打包 + 公证 + 装订 + Gatekeeper 验收
DEVELOPER_ID_SIGNING_IDENTITY="Developer ID Application: <Your Name> (<TEAM_ID>)" \
CREATE_ZIP=1 \
NOTARY_KEYCHAIN_PROFILE="WeavePivot-Notary" \
./scripts/package-release.sh
```

验收命令：`spctl --assess --type execute --verbose=2 <app_path>` 必须输出 `accepted`。

---

## 3. 安装与干净卸载说明

- **安装**：将公证后的 `WeavePivot.app` 拖入 `/Applications/` 即可。应用默认 100% 本地离线运行，不安装常驻守护进程（`LaunchAgent`/`LaunchDaemon`），也不自动注入开机启动。
- **干净卸载**：
  1. 在菜单栏选择 **退出织枢（`⌘Q`）**；
  2. 将 `/Applications/WeavePivot.app` 移至废纸篓；
  3. 如需同时清除本地历史数据库、受管缓存与偏好文件，删除 `~/Library/Application Support/WeavePivot/`（此操作**绝不会**触碰用户桌面/文档中保留的外部原始文件）。
