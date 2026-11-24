# POC-CLIP — M1b 剪贴板监听与安全缓存验证报告

> **执行日期**：2026-11-17 · **中文整理归档**：2026-11-18
> **总体结论**：**隔离实验自动化验证通过；全系统跨应用综合门禁待 M3 闭环（Not Verified Overall）**。命名粘贴板解析、自适应观察器、隐私门禁与跨进程安全缓存已在真机完成实测；通用系统剪贴板跨应用粘贴与生产数据库保留配额将在 M3 正式桌面模块验收。

---

## 1. 验证范围与测试环境

- **关联需求**：`CLIP-01`、`CLIP-02`、可选 `CLIP-03` 及自有缓存部分的 `DATA-01`、`SEC-01`。
- **实测环境**：MacBook Pro（`Mac16,8`，M4 Pro 12 核，24 GB）；macOS `27.0.1`（Build `26A434`）；Xcode `27.2`（Build `27B52`）；Swift `6.4.2`。脱敏环境见 [environment.json](poc-clipboard/environment.json)，源码哈希见 [source-sha256.json](poc-clipboard/source-sha256.json)（基于基准提交 `757bb76`）。
- **隐私隔离边界**：所有自动化测试均通过 `NSPasteboard.withUniqueName()` 获取独立命名粘贴板（实测 `accessBehavior` 为 `alwaysAllow`），全程未触碰用户真实的 `NSPasteboard.general` 系统剪贴板，未更改任何系统隐私开关。

---

## 2. 执行命令与实际测试结果

从仓库根目录运行验证脚本并以 **退出码 `0`** 完成：

```bash
python3 poc/clipboard/verify.py --evidence-dir docs/testing/reports/2026-11-17/poc-clipboard
```

| 执行命令 / 验证阶段 | 实际结果 | 归档证据链接 |
|---|---|---|
| `swift test`（3 个测试 Target） | **61 项 XCTest 全部通过（0 失败 / 0 跳过）**：Domain 24、Storage 19、Platform 18 | [tests.log](poc-clipboard/tests.log)、[test-summary.json](poc-clipboard/test-summary.json) |
| `swift build -c release` | `exit 0`，原生 CLI 编译成功 | [release-build.log](poc-clipboard/release-build.log) |
| `codesign --verify --strict --verbose=2` | `exit 0`，严格签名验证通过 | [signature.log](poc-clipboard/signature.log) |
| `ClipboardPoC --self-test` × 3 轮独立进程 | 每轮均 **38 / 38 通过，0 失败，exit 0** | [run-1](poc-clipboard/native-run-1.jsonl)、[run-2](poc-clipboard/native-run-2.jsonl)、[run-3](poc-clipboard/native-run-3.jsonl) |
| 独立 3 进程缓存测试（写入 → 清空 → 重启查空） | 写入生成 2 个 Blob + 索引，清空后移除，第三进程读取确认空态，均 `exit 0` | [write](poc-clipboard/cache-process-write.jsonl)、[clear](poc-clipboard/cache-process-clear.jsonl)、[empty](poc-clipboard/cache-process-empty.jsonl) |

**覆盖场景明细**：Unicode/多行文本读写、关键词检索、类型化字节指纹去重、暂停前阻断载荷读取、恢复与清空时重置 `changeCount` 防止回溯补采、PNG/TIFF 解析与跨命名板写回、URL 与文件引用类型、原始富文本（RTF/HTML）保留、敏感标记前置拦截、超大输入拒绝、突发复制最新项采集、缓存摘要完整性核验、缓存目录外合成哨兵原文件保留验证及观察器释放防泄漏验证。

---

## 3. 短时资源基线采样

3 轮独立自检进程，每轮采样 3 段约 `4.07–4.27s` 空闲区间（共 9 组样本；空闲后退避至 `1.6s` 轮询，每段仅 2–3 次轻量计数检查且 **0 次正文读取**，详见 [performance-summary.json](poc-clipboard/performance-summary.json)）：

| 指标 | 最小值 | 中位数 | 最大值 |
|---|---:|---:|---:|
| 进程 CPU 占用率 | `0.0074%` | **`0.0211%`** | `0.0254%` |
| 常驻内存（RSS） | `17.59 MiB` | **`27.78 MiB`** | `27.91 MiB` |
| 内核任务中断唤醒（次/秒） | `0.703` | **`0.725`** | `0.982` |
| 平台空闲唤醒（次/秒） | `0` | **`0`** | `0` |

---

## 4. 关键技术沉淀与待修复缺口说明

1. **已修复的富文本合成陷阱**：首轮曾出现 1 项 RTF 测试失败（保留于 [initial-rich-format-failure.log](poc-clipboard/initial-rich-format-failure.log)），原因为 AppKit 为 RTF 声明了合成纯文本类型但读取返回 `nil`；调整为优先读取原始 RTF/HTML 字节后全部通过。
2. **后续复审发现的多表示回退缺口（待 M3 晋升时修复）**：见根目录 `HANDOFF.MD` 第 2 节——当前 `PasteboardReader` 遇到首个候选表示为空字节（如 0 字节 PNG + 有效 TIFF）时会跳过整条记录；M3 正式实现必须按候选顺序向后回退读取合法表示。
3. **安全与回滚**：全程零真实用户剪贴数据落盘或上传；如需回滚可还原对应提交并删除被忽略的构建产物。

---

## 5. 逐用例证据边界（2026-11-19 复审时自 11-17 原始英文报告恢复）

| 测试用例 | 结果与证据边界 |
|---|---|
| `TC-CLIP-01` | 命名板文本/历史/搜索/删除/复制子项通过；通用剪贴板与跨应用粘贴 **未执行** |
| `TC-CLIP-02` | 合成 PNG/TIFF 字节复制、URL/文件类型通过；**多表示回退为已复现缺陷（未修复）**；真实应用、色彩配置、文件权限过期 **未执行** |
| `TC-CLIP-03` | Fake 与命名板暂停/读取门禁、合成来源排除通过；真实应用来源排除 **未执行**（读取器来源恒为未知，前台应用不等于复制来源；`Concealed`/`Transient` 是自愿约定，不是自动密码保护） |
| `TC-CLIP-04` | 自有合成缓存加载/清空与独立进程空态重启通过；产品持久化、迁移、崩溃与断电 **未执行** |
| `TC-CLIP-05` | 类型化字节去重、单条/批量/历史上限与突发取最新通过；两次轮询之间的全部中间项**无法保证采集** |
| `TC-SEC-01` | 合成来源/日志/缓存边界审查通过；真实用户与崩溃产物审计 **未执行** |
| 无障碍 / 分发 | 产品界面、VoiceOver、键盘权限路径、公证 **未执行** |

- **性能数据限定**：内核唤醒计数包含测试宿主自身开销，不全部归因于剪贴板轮询；9 组短采样不声明 p95 或性能达标，Instruments Energy/Allocations 与长时运行 **未执行**。
- **评审状态**：维护者评审待定；R3 在通用隐私、跨应用与来源归因上仍开放；本报告不构成 M3 晋升授权。
