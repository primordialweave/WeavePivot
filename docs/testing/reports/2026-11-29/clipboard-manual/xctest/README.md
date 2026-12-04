# 11 月 29 日源码回归与 Release 核对

**219 个 XCTest 方法通过，0 失败、0 跳过。** 源码中共有 233 个方法，14 个在运行前被排除。应用目标、无宿主的单测目标、新的双架构 Release 均构建成功。本机为 Mac16,8，Apple M4 Pro，24 GiB，macOS 27.2.1（26B131），Xcode 27.2（27B52）。对应源码提交为 `3da32798f7ff56ff3a1456fd20c1e62bab34f881`。本目录只记录源码回归、产物比对和复验方法，桌面操作结果见上一级报告。

### 测试范围和隔离

[方法计数、排除名单和运行时警告](results.json) 来自 `xcresulttool` 和本轮执行日志。233 个源码方法已逐一与 219 个执行记录和 14 个排除项比对，三者数目闭合。排除项包括 8 个会把窗口排到桌面窗口栈中的画廊/控件方法、4 个启用真实窗口监听或置前取键的织岛方法、1 个在系统注册全局 F19 组合键的方法和 1 个即使用注入写入器也会引用系统常规剪贴板句柄的方法。执行的剪贴板用例使用具名板或注入的写入器。

测试宿主为 Xcode 自带 `xctest`。`TEST_HOST` 和 `BUNDLE_LOADER` 在项目的测试配置中为空。`CFFIXED_USER_HOME` 与 `TMPDIR` 在临时 `.xctestrun` 内指向本轮的隔离目录，测试未启动产品主程序。权限状态、截图输入和直接粘贴的外部应用场景使用相应用例中的替身。Xcode 记录了 3 条 SwiftUI `FocusState` 警告，分别涉及 `JadeControls.swift`、`JadeFoundationLayouts.swift` 和 `JadePresentationComponents.swift`。本轮未以此判断实屏键盘焦点是否正确。

### 指定的 Release 从何而来

- `.build/WeavePivot.app` 是版本 1.0.0（100）的通用包，两架构最低 macOS 26.0、SDK 27.2。`codesign --verify --deep --strict` 通过，签名为 ad hoc 并启用 Hardened Runtime，TeamIdentifier 未设置。未执行 Developer ID / 公证验收。
- 指定包和 `.build/ui-polish-file-icons/ReleaseDerivedData/Build/Products/Release/WeavePivot.app` 的完整文件树相同。原 Release 日志于 11 月 29 日 14:10:04 +08:00 开始；可执行文件修改时间为 14:11:09 +08:00，HEAD 提交于 14:16:50 +08:00。相较 11 月 28 日 `7f74df5`，产品、测试和工程目录共有 82 个文件变化，其中产品目录有 71 个。包括剪贴板 UI、采集与变换、Vision 预热、直接粘贴、金纬宿主和本地化资源等。
- 在新的 DerivedData 按相同 Release 配置重建后，检查得到 arm64 的 37 个和 x86_64 的 35 个文件支持的 Mach-O 节均逐节相同，包括机器码、常量和 Swift 类型描述。`assetutil --info` 的 72 条资源描述逐条相同，目录头仅时间戳不同。两个包各有 8 个文件，其中 Mach-O 完整文件、`Assets.car` 和签名资源清单的整体字节不同。二进制没有已核实的提交戳；不能从其整体 SHA-256 反推提交。[逐节和资源结果](release.json)

### 上一轮未通过的 9 项如何在本轮实屏复验

| 计划项 | 复验时应保留的实屏证据 |
|---|---|
| MT-02 / CLP-02 | 从富文本编辑器复制合成彩色加粗链接，查行内 RTF 徽标。原样与纯文本两次回填到不同的空白接收点，回读剪贴板类型及接收端富文本属性。另记录带纯文本兄弟的浏览器 HTML 在新版中的实际判定。 |
| MT-06 / CLP-06 | 在首次启动立即复制与预热后各用一张内容唯一的图。以剪贴板写入为起点，记录 2 秒和首次搜索命中的时间、识别文本与手动提取结果。 |
| MT-10 / CLP-11 | 让外部文稿中的插入点获取焦点，唤回主窗并回车，记录目标 PID、前台 app 和外部正文。区分关闭直贴、权限已授和权限未授的证据。 |
| MT-11 / CLP-19 | 主窗用 ⌘ 点选三项，逐个回读四种分隔输出；核对「送入织流」中英文按钮和收到的项目数。 |
| MT-13 / CLP-21 | 对同一条「织枢剪贴板」分别搜「织枢」、`zs`、`zhishu`，保存行内真实高亮对照；再测合法和非法正则。 |
| MT-14 / CLP-12 | 使一个外部应用进入系统原生全屏，移开后再悬停刘海，确认没有金纬误弹；回到普通桌面复核金线三种模式与纯黑顶缝。 |
| MT-15 / CLP-13 | 10 条测试素材中置顶 2 条。以 1440 pt 宽面板为基准，取左侧 `(24,75)`、`(100,75)` 与右侧 `(1420,75)` 透明对照点，记录窗口 alpha 及底层实际鼠标点击计数。不同尺寸按透明区实测定位。 |
| MT-17 / CLP-15 | 外部编辑器保持前台，仅悬停卡片后按 Space，核对 Quick Look 是否打开及外部正文有无插入空格。移开后复核焦点恢复；试外部文件的摘下、撤销与内容哈希。 |
| MT-21 / CLP-16、21 | 指针离开选中项，开启雾隐，核对正文、精确字数/行数/字节数，以及原文、拼音和 OCR 搜索结果。另试单卡临时窥视与离开复原。 |

上一轮 MT-20 是部分验证，右键菜单、两张真实贴屏、虚影恢复和图钉穿透解除可结合 MT-17 的桌面手势一起观测。对应正式用例包括 TC-CLIP-01～04、TC-ISL-01/02/05、TC-SIG-03/06 和 TC-A11Y-01/02。

### 重放命令

在该提交的仓库根目录执行，使用新的临时目录。以下命令生成临时 XCTest 配置，不修改工程、系统权限或原 Release。

```zsh
evidence="$PWD/docs/testing/reports/2026-11-29/clipboard-manual/xctest"
work=$(mktemp -d "${TMPDIR:-/tmp}/weave-clipboard-nov29.XXXXXX")
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$work/Debug" -jobs 3 build-for-testing

python3 - "$work" "$evidence/results.json" <<'PY'
import json, plistlib, sys
from pathlib import Path
base = Path(sys.argv[1])
private = base / "runner"
(private / "tmp").mkdir(parents=True, mode=0o700)
(private / "Library/Application Support").mkdir(parents=True, mode=0o700)
products = base / "Debug/Build/Products"
source = next(products.glob("*.xctestrun"))
profile = plistlib.loads(source.read_bytes())
target = profile["WeavePivotTests"]
target["EnvironmentVariables"].update(CFFIXED_USER_HOME=str(private), TMPDIR=str(private/"tmp")+"/")
target["SkipTestIdentifiers"] = json.loads(Path(sys.argv[2]).read_bytes())["excludedBeforeRun"]
(products / "isolated.xctestrun").write_bytes(plistlib.dumps(profile))
PY

xcodebuild -xctestrun "$work/Debug/Build/Products/isolated.xctestrun" \
  -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO \
  -resultBundlePath "$work/Clipboard.xcresult" test-without-building
xcrun xcresulttool get test-results summary --path "$work/Clipboard.xcresult"

xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Release \
  'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO -derivedDataPath "$work/Release" -jobs 3 build
fresh="$work/Release/Build/Products/Release/WeavePivot.app"
codesign --verify --deep --strict --verbose=2 .build/WeavePivot.app
codesign -dv --verbose=4 .build/WeavePivot.app
codesign --verify --deep --strict --verbose=2 "$fresh"
xcrun vtool -show-build .build/WeavePivot.app/Contents/MacOS/WeavePivot
diff -qr .build/WeavePivot.app .build/ui-polish-file-icons/ReleaseDerivedData/Build/Products/Release/WeavePivot.app
python3 "$evidence/compare-release.py" .build/WeavePivot.app "$fresh"
```

本轮原始 `Clipboard.xcresult`、两份独立构建和日志保存在执行机的临时目录，名称为 `weave-clipboard-nov29.Yndn3I`；仓库只保留去除用户路径和设备标识的摘要、对照工具及复验方法。移除本目录即可撤回这组资料。
