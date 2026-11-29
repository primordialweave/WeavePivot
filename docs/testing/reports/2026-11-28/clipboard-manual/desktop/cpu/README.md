# MT-26 · Release 静默 CPU

2026-11-28 在 Apple M4 Pro、macOS 27.2.1 (26B131)、arm64 上运行计划指定的 `.build/WeavePivot.app`。每轮独立启动，使用空白的临时用户目录，保持应用默认配置，先静置 30 秒，再连续采样 30 秒。按一个 CPU 核心为 100% 计算，三轮平均值均低于计划的 0.5% 门槛。

| 轮次 | 实际采样时长（秒） | 用户态 + 系统态 CPU 时间（秒） | 平均 CPU |
| --- | ---: | ---: | ---: |
| 1 | 30.004161 | 0.028458 | 0.094846% |
| 2 | 30.003058 | 0.028624 | 0.095404% |
| 3 | 30.005735 | 0.029347 | 0.097803% |

最小值为 0.094846%，中位数为 0.095404%，最大值为 0.097803%。通过 `proc_pidinfo(PROC_PIDTASKINFO)` 每秒读取目标进程的累计用户态和系统态时间，每轮保留起点和终点在内的 31 个样本。用 Mach 时基将首尾差换算为秒，再除以单调时钟测得的墙钟时长。本机时基为 125/3，采样器运行前用自身进程 CPU 时钟交叉校准。发布程序的 SHA-256 在逐秒记录首行。[逐秒记录](samples.jsonl) · [完整精度汇总](summary.json) · [校准结果](calibration.json)

## 复跑

从仓库根目录运行以下命令。需要 macOS、Python 3、Xcode 命令行工具和已构建的 Release 应用。先通过应用菜单退出正在使用的织枢，三轮测量时让桌面静置。每轮结束后，脚本只终止该轮由它启动的进程。新证据保存在命令最后输出的临时目录。

```sh
qa_cpu_source=docs/testing/reports/2026-11-28/clipboard-manual/desktop/cpu
qa_cpu_output=$(mktemp -d)
cp "$qa_cpu_source/measure.py" "$qa_cpu_source/cpu_sample.c" "$qa_cpu_output/"
python3 "$qa_cpu_output/measure.py" "$PWD/.build/WeavePivot.app/Contents/MacOS/WeavePivot"
echo "$qa_cpu_output"
```
