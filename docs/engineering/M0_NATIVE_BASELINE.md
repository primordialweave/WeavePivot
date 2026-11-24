# 织枢 WeavePivot — M0 原生应用壳层开发基线说明

> **文档版本**：V2.0 正式定稿 · **最后更新**：2026-11-18 · **实测报告**：[M0-NATIVE-SHELL.md](../testing/reports/2026-11-17/M0-NATIVE-SHELL.md)

---

## 1. 当前 M0 基线范围

仓库根目录下的 `WeavePivot.xcodeproj` 已构建最小可复现的 SwiftUI + AppKit 原生应用壳层：
- 包含系统菜单栏常驻状态项、唯一可复用的主窗口壳层（Hub）、偏好设置窗口（Settings）与安全退出（Quit）；
- 内部状态由纯值类型状态机 `ShellState`（位于 `WeavePivot/App/ShellState.swift`）驱动，不耦合任何 `poc/` 实验代码、剪贴板监听、屏幕捕获或本地隐私存储服务。

---

## 2. 本地编译、运行与自动化验证命令

在仓库根目录下可直接执行：

```bash
# 1. 编译普通 Debug 开发包
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/m0/AppDerivedData build

# 2. 手动启动应用壳层体验菜单栏与双语切换
open .build/m0/AppDerivedData/Build/Products/Debug/WeavePivot.app

# 3. 执行完整自动化构建 + 非托管单元测试 + 签名权限检查 + 3 轮冒烟验证
python3 verify-m0.py
```

---

## 3. 交互行为与验证机制说明

1. **窗口与菜单行为**：启动后仅在系统菜单栏生成图标，不主动弹窗抢焦；点击菜单打开主窗口或设置窗口时自动复用同一实例；关闭窗口仅隐藏界面并保持菜单栏常驻，执行「退出（`⌘Q`）」则干净销毁所有可见壳层窗口、移除状态栏项并终止进程。
2. **多语言即时生效**：设置窗口支持切换「跟随系统 / English / 简体中文」，菜单栏与窗口标题无需重启即刻刷新（M0 阶段仅保存在进程内存中，M3 起接入正式偏好持久化）。
3. **测试产物严格隔离**：Xcode 在构建测试包时可能注入测试专用权限（Testing Entitlements）；`verify-m0.py` 将普通应用构建于 `AppDerivedData`、非托管单元测试构建于独立的 `TestDerivedData`，并对普通应用执行严格的 `codesign --xml` 权限白名单校验，杜绝将测试包当作正式开发包验收。
4. **负向对照防误判**：自动化冒烟在 Debug 模式下注入原生 Selector 校验，并专门运行 `--negative-control` 确保当断言失败时进程必然返回退出码 `1`，防止 `NSApplication.terminate` 吞掉错误码造成假通过。

---

## 4. 向 V2.0 定稿配置（M2 阶段）的迁移说明

当前 M0 工程内暂存的 `MACOSX_DEPLOYMENT_TARGET = 14.4`、`local.weavepivot.development` Bundle ID 与本地 Ad-hoc 签名仅为 M0 阶段未冻结 ADR 前的临时开发配置。
随着 **ADR-007（最低支持 macOS 26.0+ 及 Liquid Glass）** 与 **ADR-008（Developer ID 独立分发）** 在 V2.0 正式拍板定稿，进入 M2 开发切片时将统一把部署目标上调至 **`26.0`** 并切换正式 Bundle ID 与品牌菜单栏模板图标。
