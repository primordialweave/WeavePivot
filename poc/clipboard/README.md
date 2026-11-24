# POC-CLIP — 剪贴板监听与安全缓存隔离实验（M1b）

> **所属里程碑**：M1b · **关联需求**：`CLIP-01`、`CLIP-02`、`CLIP-03` 及受管缓存部分的 `DATA-01`
> **状态说明**：本命令行与平台实验包已在真机通过全部自动化自检（详见 [POC-CLIP 实测报告](../../docs/testing/reports/2026-11-17/POC-CLIP.md)）；真实跨应用 `NSPasteboard.general` 粘贴与系统隐私提示交互待在 M3 正式桌面模块中验收。

---

## 1. 快速运行与可复现验证命令

在仓库根目录执行：

```bash
# 运行全部 61 项领域、存储与平台单元测试
swift test --package-path poc/clipboard

# 执行完整自动化构建、签名校验、3 轮原生命名板自检与 3 阶段跨进程缓存验证
python3 poc/clipboard/verify.py
```

默认证据日志输出至被忽略的 `output/evidence/`（可通过 `--evidence-dir <目录>` 指定归档目录）。

---

## 2. 实验范围、公开 API 与安全边界

- **严格隔离系统剪贴板**：所有自动化自检 100% 使用 `NSPasteboard.withUniqueName()` 创建唯一命名粘贴板与固定合成夹具，**绝不读取或覆盖用户真实的 `NSPasteboard.general` 系统剪贴板**。
- **调用的公开框架**：`AppKit`（`NSPasteboard` / `NSPasteboardItem` / `changeCount` / `accessBehavior`）、`ImageIO`、`CryptoKit`（SHA-256）、Swift Concurrency、`FileManager` + POSIX（`openat` / `O_NOFOLLOW` / `renameat` / `unlinkat`）及 Darwin/Mach 资源采样接口。零第三方依赖、零联网、零 TCC 修改。
- **实验行为规则**：
  - 表示解析顺序：本地文件引用 → PNG/TIFF 图像 → 网页 URL → 原始 RTF/HTML（避免合成纯文本空值陷阱） → UTF-8 纯文本；（注：M1b 复审发现单表示为空时未继续回退后续表示的缺口，已在 `HANDOFF.MD` 与 ADR-013 中登记并于 M3 正式实现修复）。
  - 暂停与清空：暂停立即阻断正文读取；恢复与清空同步重设 `changeCount` 基准，防止回溯补采；检测到 `Concealed` / `Transient` 敏感约定标记时跳过读取。
  - 自适应退避计时器：`0.1s–1.6s` 动态倍增退避，有新复制时重置，空闲时零载荷读取。
  - 实验配额参数（仅限本 PoC，正式产品默认配额以 ADR-009 的 30天/500条/≤10MB 为准）：内存历史 100 条 / 单条 4 MiB / 总计 16 MiB；受管缓存单块 8 MiB / 总计 32 MiB。
- **安全缓存验证**：`OwnedClipCache` 仅操作 UUID 命名的普通文件与元数据索引，通过目录文件描述符与 `O_NOFOLLOW` 防止路径穿越、符号链接与硬链接攻击，外部哨兵文件在执行清空后 100% 完好保留。
