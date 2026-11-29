# 剪贴板与金纬的组件和离屏证据

2026-11-28，源代码版本为 `7f74df5c227369202a0995d12401511e8c81adbc`。测试机为 MacBook Pro（Mac16,8，Apple M4 Pro，24 GiB），macOS 27.2.1（26B131）、Xcode 27.2（27B52）。本目录的数字统计断言、测试方法和采样点。同一 MT 可有多次观察，26 项真人计划的判定见上级报告。

| 证据与运行条件 | 本次观察 |
|---|---|
| [无宿主 XCTest 汇总](xctest/summary-clean.json)、[逐项输出](xctest/passed-tests.txt) | 40 个方法通过，0 失败、0 跳过。剪贴板与存储 21、织岛 17、雾隐占位长度与贴屏各 1。 |
| [原生组件驱动](native/Native.swift)、[输出](native/native.log) | 42/42。使用独立 SQLite、命名 NSPasteboard、离屏 NSTextView 和真实本地 Vision。覆盖富文本回填、4 种图像字节与解码尺寸、筛选与恢复、雾隐、外部文件保护、别名/标签重开及内存模式。来源应用 ID 由驱动提供。 |
| [定时检索与组织操作](native/Supplement.swift)、[输出](native/more.log) | 16 项断言中 12 项通过、4 项未达。图文检索在 2.108 秒未命中，15.422 秒内命中。拼音检索两次都返回记录，标题着色范围均为 0。照抄计划的双反斜线正则会放行。 |
| [五分钟计时](native/Burn.swift)、[输出](native/burn.log) | 设置 5 分钟后，0 秒和 271 秒时普通、置顶、已入织台记录均可读。336 秒时普通记录消失，置顶和织台记录仍在。驱动在这三次查询之间等待真实时间。 |
| [变换](native/Transforms.swift)、[离屏反馈](native/Feedback.swift)、[三进程切换](native/Restarts.swift)及[分组输出](native/transforms-restarts.log) | 新增 28/28。12 种变换的中文、英文标签和命名板输出均正确，另有 5 项适用性检查通过。未显示的检视器执行「全部大写」后，命名板得到 `WEAVEPIVOT HELLO`，视图在 1.274 秒时计算出「已复制」反馈，2/2。三个独立 OS 进程验证内存模式与恢复持久化，9/9。 |
| [独立复测](xctest/Supplement.swift)、[8 项断言](xctest/supplement.json)、[正则对照](xctest/regex-sandbox.json) | 8 项中 6 项通过、2 项拼音高亮未达。普通字面查找着色 1 段，`zs`、`zhishu` 各 0 段。顺序粘贴由产品轮询采集并由另一命名板句柄读取；重复截图由真实目录事件送入，独立核验 SHA-256。正则对照复现了单、双反斜线的不同结果。 |
| [离屏面板探针](offscreen/Probe.swift)、[逐项输出](offscreen/results.jsonl)、[像素采样](offscreen/pixels.json) | 35 项断言中 33 项通过、2 项未达；像素检查 8/8。真实 NSPanel 接收定向 NSEvent，模拟 NSDraggingInfo 使用命名板。窗口始终未显示在桌面，未向其他应用发送事件。 |

### 观察边界

- **MT-08** 的反馈测试在临时的产品视图源文件副本上增加 `onAppear` 观察点，获取实际检视器菜单中的命令闭包并执行。探针验证了本地化反馈分支的执行与粘贴板内容，未执行实体菜单点击或测量屏上反馈出现时间。[观察点与运行脚本](native/run-feedback.sh)
- **MT-24** 三个驱动进程共享临时数据目录。进程一写入持久记录、切到内存并写入会话记录。进程二读取内存模式并得到空历史，在该目录的 4 个普通文件中逐字节搜索未发现会话标记，恢复持久化后能读取先前的持久记录。进程三核对切换前后的两条持久记录。此过程没有检查系统临时文件、系统日志或交换空间。
- **MT-06** 使用同一张 [1080 × 360 合成 OCR 输入图](native/OCR-synthetic.png)。主动提取链路耗时 16.368 秒；另一次自动索引查询见 `more.log`。两组单次计时均无法给出跨设备的延迟分布。
- **MT-09、MT-10、MT-22 和 MT-25** 的组件结果覆盖数据在服务边界的读写。系统受权后的切换焦点、第三方窗口收取拖放、系统全局热键和原生截图界面需由实屏记录判定。`native.log` 保留了一条 AppKit 沙箱扩展提示，随后的 NSItemProvider、原件字节、inode、mtime 断言通过。
- **MT-15** 在离屏 1440 pt 宽面板取样，`(24,75)` 和 `(100,75)` 的像素 alpha 均为 0，此时 `ignoresMouseEvents=false`。右侧对照点 `(1420,75)` 为 true。图上十字由脚本叠加；灰色是呈现透明度的底板。底层真实应用有无收到鼠标事件依实屏证据判定。[透明区位置图](offscreen/weft-hit-annotated.png)
- **MT-14 ～ MT-21 和 MT-26** 的布局与视觉证据来自实际 SwiftUI/AppKit 视图的离屏栅格。离屏测试没有测量触控板手感或 CPU，外屏几何、全屏检查旁路、减少动态效果与降低透明度参数由驱动提供。静态 刘海 顶缝取样 408/408 为纯黑且不透明。[悬带状态取样](offscreen/contact-sheet.jpg)
- **MT-23** 在正则输入框应键入 `SECRET-\d{4}`。计划代码段中的 `SECRET-\\d{4}` 有两个反斜线，实际不能匹配 `SECRET-2026`。两条内置假样本均被拦截，普通中文对照被放行。[正则驱动](xctest/RegexSandbox.swift)

### 复跑

在该提交的仓库根目录，用 zsh 运行下列命令。需 Apple Silicon Mac、Xcode 和 Python 3（像素分析使用 Pillow，本次 11.3.0）。应用目标的 Swift 语言模式为 6。临时组件驱动曾分别使用 Swift 5 和 6 模式，具体参数见命令。重跑会为合成数据和构建产物创建新的临时目录。

```zsh
archive="$PWD/docs/testing/reports/2026-11-28/clipboard-manual/component-evidence"
work=$(mktemp -d "${TMPDIR:-/tmp}/weave-clipboard-replay.XXXXXX")
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$work/test-build" \
  -resultBundlePath "$work/Clipboard.xcresult" -parallel-testing-enabled NO -jobs 4 \
  -only-testing:WeavePivotTests/StorageAndClipboardTests \
  -only-testing:WeavePivotTests/IslandStageTests \
  -only-testing:WeavePivotTests/DesignSystemComponentsTests/testMistShieldMaskNeverLeaksTextLength \
  -only-testing:WeavePivotTests/M5SignatureFeaturesTests/testJadePinOpacityModelOCRTaskAndReturnFlightRegionForwarding test
xcrun xcresulttool get test-results summary --path "$work/Clipboard.xcresult"
```

原生与离屏驱动使用同版本 Debug 动态库。独立 XCTest 补充驱动链接上一步的 Debug 库。所有业务数据目录都是本次新建的子目录。

```zsh
mkdir "$work/native" "$work/offscreen" "$work/independent"
cp "$archive/native/"*.swift "$archive/native/"*.sh "$work/native/"
cp "$archive/offscreen/"*.swift "$archive/offscreen/"*.h "$archive/offscreen/"*.m \
  "$archive/offscreen/run.sh" "$archive/offscreen/pixels.py" "$work/offscreen/"

xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$work/native/DerivedData" \
  ENABLE_TESTABILITY=YES ENABLE_DEBUG_DYLIB=YES CODE_SIGNING_ALLOWED=NO build
mkdir "$work/native/data" "$work/native/more-data" "$work/native/burn-data" "$work/native/restart-data"
for probe in Native Supplement Burn Transforms Restarts; do sh "$work/native/compile.sh" "$probe"; done
"$work/native/Native" "$work/native/data"
"$work/native/Burn" "$work/native/burn-data"
"$work/native/Transforms" "$work/native/DerivedData/Build/Products/Debug/WeavePivot.app/Contents/Resources"
for phase in write restart recheck; do "$work/native/Restarts" "$work/native/restart-data" "$phase"; done
sh "$work/native/run-feedback.sh" "$PWD"
"$work/native/Supplement" "$work/native/more-data" "$work/native/data/OCR-synthetic.png"
```

本轮 `native/Supplement` 检出 4 项未达，以退出码 1 返回。运行 `Native` 后目录中的 PNG 供自动 OCR 复测使用。`Burn` 要等待约 5 分 36 秒。归档时用原构建的 Debug 库和新建的空目录重放 `Transforms`、`Restarts`、`run-feedback.sh`，结果仍为 17/17、9/9、2/2。复跑时反馈分支在 1.373 秒被观察到。`Restarts.swift` 在 Swift 5 模式编译，枚举临时目录时会得到一条 Swift 6 异步上下文兼容性警告。

```zsh
product="$work/test-build/Build/Products/Debug"
bin="$product/WeavePivot.app/Contents/MacOS"
xcrun swiftc -swift-version 6 -parse-as-library -I "$product" -Xlinker -rpath -Xlinker "$bin" \
  "$bin/WeavePivot.debug.dylib" "$archive/xctest/Supplement.swift" -o "$work/independent/Probe"
"$work/independent/Probe" "$work/independent"
xcrun swiftc -swift-version 6 -I "$product" -Xlinker -rpath -Xlinker "$bin" \
  "$bin/WeavePivot.debug.dylib" "$archive/xctest/RegexSandbox.swift" -o "$work/independent/RegexSandbox"
"$work/independent/RegexSandbox"

ln -s "$work/native/DerivedData" "$work/offscreen/DerivedData"
zsh "$work/offscreen/run.sh"
python3 "$work/offscreen/pixels.py" > "$work/offscreen/pixels.json"
cat "$work/offscreen/results.jsonl" "$work/offscreen/pixels.json"
```

本次离屏脚本按断言写出 JSONL，进程退出码不代表全部通过。运行脚本会在临时目录生成所有中间帧。归档保留与本轮判定相关的标注图和拼图；完整截图可通过脚本重建。

