# POC-CAP — M1c 原生区域截图与像素裁剪验证报告

> **执行日期**：2026-11-17 · **中文整理归档**：2026-11-18
> **总体结论**：**自进程真实截图裁剪自动化验证通过；全桌面交互与权限撤回矩阵待 M4 闭环（Not Verified Overall）**。已在真机通过 `ScreenCaptureKit` 自进程合成窗口捕获、2× 四象限精确像素裁剪、PNG 编码复制与原子保存验证；真实跨屏框选与 TCC 拒绝/撤回手工流程见 [TEST_CHECKLIST.md](../../../../poc/screen-capture/TEST_CHECKLIST.md)。

---

## 1. 验证环境与安全隐私边界

- **关联需求**：`CAP-01`（对应 `TEST_PLAN.md` 中 `TC-CAP-01..03`）。
- **实测环境**：MacBook Pro（`Mac16,8`，M4 Pro，24 GB），macOS `27.0.1`（Build `26A434`），Xcode `27.2`（Build `27B52`），内置 `1512×982 pt`（`2×`）刘海显示屏。脱敏环境见 [environment.json](poc-capture/environment.json)，源码哈希见 [source-sha256.json](poc-capture/source-sha256.json)（基于基准提交 `0fc4d8e`）。
- **自动化自进程隔离机制**：采用公开 `SCShareableContent.currentProcess` 与 `SCScreenshotManager.captureImage`，强制匹配本进程创建的 `128×96 pt` 无边框白/黑/红/蓝四象限合成窗口精确 `windowID` 与自身 `PID`（不回退捕获桌面或其他窗口）；自动运行期间未请求或修改系统 TCC 权限，未采集或上传任何真实桌面画面。

---

## 2. 执行命令与实际测试结果

从仓库根目录运行验证脚本并以 **退出码 `0`** 完成：

```bash
python3 poc/screen-capture/verify.py --evidence-dir docs/testing/reports/2026-11-17/poc-capture
```

| 执行命令 / 验证项 | 实际观测结果 | 归档证据链接 |
|---|---|---|
| `swift test` | **30 项 XCTest 全部通过（0 失败 / 0 跳过）**：几何 17 项、会话 13 项 | [tests.log](poc-capture/tests.log)、[test-summary.json](poc-capture/test-summary.json) |
| `bash build.sh`（含 Release 构建） | `exit 0`，生成原生 `ScreenCapturePoC.app` | [release-build.log](poc-capture/release-build.log) |
| `codesign --verify --strict --verbose=2` | `exit 0`，严格签名校验通过 | [signature.log](poc-capture/signature.log) |
| `ScreenCapturePoC --self-test` × 3 轮独立启动 | 每轮均 **20 / 20 通过，0 失败，exit 0** | [run-1](poc-capture/native-run-1.jsonl)、[run-2](poc-capture/native-run-2.jsonl)、[run-3](poc-capture/native-run-3.jsonl) |
| `ScreenCapturePoC --negative-control` 负向对照 | 按预期返回 **`exit 1`**（1 项故意失败且未捕获任何图像） | [harness-negative-control.jsonl](poc-capture/harness-negative-control.jsonl) |
| 运行后 `pgrep -x ScreenCapturePoC` 进程检查 | `exit 1`（**0 个残留进程**，符合预期） | [process-cleanup.log](poc-capture/process-cleanup.log) |

---

## 3. 真实像素裁剪、耗时观测与关键收获

1. **像素比例与方向校验**：`128×96 pt` 合成窗口经 `ScreenCaptureKit` 捕获为 **`256×192 px`**（`pointPixelScale = 2`）；由 AppKit 点选区换算出的四个顶左像素裁剪区（如左上白区 `32×24 pt` → **`64×48 px`**）均通过尺寸、主色及 PNG 命名粘贴板/临时文件原子读写往返校验，证实 Y 轴翻转换算与 2× 缩放精确无误。
2. **捕获延迟基线**：3 轮独立真实 API 截图耗时范围为 `0.10038s–0.10444s`，中位数 **`0.10290s`**（见 [capture-summary.json](poc-capture/capture-summary.json)）。
3. **跨模块几何回归修复**：开发本实验期间发现 `CGRect.width/.height` 会自动标准化负原始尺寸，随即同步修复了 `poc/notch-window` 的显示器校验逻辑并完成独立 34 项单元测试验证。
4. **隐私与回滚**：所有合成 PNG 与临时目录在测试结束时立即清除，日志仅保留布尔状态、尺寸与耗时；如需回滚可直接还原对应提交。

---

## 4. 逐用例证据边界（2026-11-19 复审时自 11-17 原始英文报告恢复）

| 测试用例 | 结果与证据边界 |
|---|---|
| `TC-CAP-01` | 纯取消/过期代次与自进程窗口裁剪、PNG 导出通过；真实桌面框选、`Esc`、通用剪贴板复制与 Finder 保存 **未执行** |
| `TC-CAP-02` | 合成未授权状态与「不自动索权」守卫通过；预检仅观测到 `true`，真实未授权/拒绝/授权/撤回/重启恢复 **未执行** |
| `TC-CAP-03` | 合成正负原点、反向/小数拖拽、溢出与像素预算通过，自有 2× 夹具裁剪通过；真实混合 DPI、外接屏插拔、跨屏与边缘裁剪 **未执行** |
| `TC-A11Y-01/02` | 键盘框选器与本地化控件已实现；纯键盘、VoiceOver、对比度、减少动态效果、降低透明度 **未执行** |
| 系统与分发 | 全屏/Spaces/台前调度/睡眠唤醒、公证 **未执行** |
| 安全与数据 | 仅合成自进程图像；强杀/崩溃后的临时文件残留恢复 **未执行** |

- **耗时数据限定**：`0.103s` 中位数只覆盖 3 张小图的「内容查询 + 配置 + 截图返回」，不含裁剪/编码/写盘，不代表桌面延迟、大图性能或已批准预算；64M 像素上限是实验护栏而非发布预算。
- **评审状态**：维护者评审待定；R4 在桌面交互、权限与混合 DPI 上仍开放；本报告不构成 M4 晋升授权。
