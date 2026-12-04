# 金纬原生面板复测 · 2026-11-29

被测源码为 `3da32798f7ff56ff3a1456fd20c1e62bab34f881`。在 Mac16,8、Apple M4 Pro、macOS 27.2.1 (26B131)、Xcode 27.2 (27B52) 上重新构建 Debug，复用 11 月 28 日的 35 个面板断言，34 个通过。两处旧透明区命中缺陷的回归断言本次均通过，剩余 1 个失败涉及搜索快捷键。独立渲染的像素断言 8/8 通过。[逐断言记录](results.jsonl) · [像素结果](pixels.json) · [11 月 28 日对照](../../../2026-11-28/clipboard-manual/component-evidence/offscreen/results.jsonl)

| 手工用例 | 此次可直接观察到的结果 |
| --- | --- |
| MT-14、MT-26 | 注入刘海几何后，顶部 408/408 个采样像素均为不透明纯黑。金光峰值有可见变化，注入「减少动态效果」后与静态图逐像素一致。注入无刘海屏几何后，生成 120 × 28 pt 胶囊；「降低透明度」使内部采样点的 alpha 从 234 变为 255。 |
| MT-15 | 1440 pt 悬带、10 条含 2 条置顶时，在旧缺陷坐标 (24,75)、(100,75) 和对照点 (1420,75) 均测得 alpha=0、面板忽略鼠标。另以十张文本卡每隔 4 pt 从空白处进入 13,642 个位置，4,097 个完全透明点中有 0 个接受鼠标。本轮测得移出后 **165 ms** 进入收起状态，11 月 28 日为 253 ms。手工计划和专项规格仍写约 240 ms，当前 HANDOFF 已记录退场延时调整至 160 ms。 |
| MT-16 | 水平滚轮事件使流转区位移 295 pt。两张置顶卡渲染在织结左侧，两张选中卡显示绿色勾章。 |
| MT-17 | 在仅有一张卡的悬带中，给窗口传入命中卡片的坐标后，面板可取得键盘焦点，且不能成为主窗口。对面板定向派发 Space 后收到 1 次预览回调。移至卡片外会释放键盘资格；摘下最后一张后立即失去键盘资格。直接发给面板的 ⌘Z 可恢复该卡。外部应用实际收到下一次实体 ⌘Z 与否仍需前台交互验证。合成外部文件摘下及撤销后字节逐一相同。 |
| MT-18、MT-20 | 在专用命名剪贴板放入合成文件 URL，产品 NSView 的拖入方法接收成功。两张原生贴屏浮窗均创建，原卡残影 ID 同步；滚轮使图片透明度由 1.00 降至 0.64，向两窗分别派发 Esc 后残影全部清除。 |
| MT-19 | 正文、拼音 `zs` 与预置 OCR 文本 `4280` 各自命中对应条目。回车、⇧回车及两层 Esc 路由通过。旧探针连续派发 ⌘1…9，仅触发 8 次复制。独立重开、逐个排名测试发现：⌘1…7 首次复制；⌘8、⌘9 首次只平移 522 pt，第二次才复制对应条目并收起。当前工程单测显式要求屏外目标使用两次按键。按原手工计划的一键口径，这两项存在差异。 |

全部面板均未显示，探针只向自己的窗口发送事件。焦点资格、窗口是否忽略鼠标及回调均为真实 AppKit 状态。底层应用是否实际收到点击、外部应用焦点、实体双指手感、Finder 实际接收拖放、全屏避让、悬停居中放大与系统级无障碍切换需要桌面测试。所用素材均为本地产生的测试文本、图片和文件。[独立坐标与快捷键记录](focus.jsonl) · [复测驱动](FocusProbe.swift)

## 复跑

从仓库根目录执行。所需工具为 Xcode、Python 3 和 Pillow。脚本在临时目录生成窗口位图与原始记录。

```sh
qa_island_ref=docs/testing/reports/2026-11-28/clipboard-manual/component-evidence/offscreen
qa_island_current=docs/testing/reports/2026-11-29/clipboard-manual/island
qa_island_dir=$(mktemp -d)
cp "$qa_island_ref"/{Probe.swift,DropFixture.h,DropFixture.m,run.sh,pixels.py} "$qa_island_dir/"
cp "$qa_island_current/FocusProbe.swift" "$qa_island_dir/"
xcodebuild build -quiet -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$qa_island_dir/DerivedData" CODE_SIGNING_ALLOWED=NO
zsh "$qa_island_dir/run.sh"
python3 "$qa_island_dir/pixels.py" > "$qa_island_dir/pixels.json"
qa_island_prod="$qa_island_dir/DerivedData/Build/Products/Debug"
qa_island_lib="$qa_island_prod/WeavePivot.app/Contents/MacOS"
xcrun swiftc -parse-as-library -target arm64-apple-macos26 -I "$qa_island_prod" "$qa_island_dir/FocusProbe.swift" \
  "$qa_island_lib/WeavePivot.debug.dylib" -Xlinker -rpath -Xlinker "$qa_island_lib" -o "$qa_island_dir/FocusProbe"
"$qa_island_dir/FocusProbe" > "$qa_island_dir/focus.jsonl"
```
