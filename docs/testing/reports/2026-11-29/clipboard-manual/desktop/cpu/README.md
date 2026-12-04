# MT-26 · Release 静默 CPU · 2026-11-29

在 Apple M4 Pro（Mac16,8）、macOS 27.2.1 (26B131) 上以 arm64 运行 `.build/WeavePivot.app`，可执行文件 SHA-256 为 `7f6014b50a4abd2015450fcf832c917aeece4d4cbf21cdafc94c1f5a09ca5110`。三轮独立启动，每次使用空白临时配置，静置 30 秒后再连续测 30 秒，每秒读取独占测试进程累计的用户态和系统态 CPU 时间。三轮平均占用均低于 0.5%，其中一个 CPU 核心占满计作 100%。

| 轮次 | 采样时长（秒） | CPU 时间（秒） | 平均 CPU |
| --- | ---: | ---: | ---: |
| 1 | 30.005344 | 0.049100 | 0.163637% |
| 2 | 30.005946 | 0.045812 | 0.152677% |
| 3 | 30.005211 | 0.047829 | 0.159404% |

最小值 0.152677%，中位数 0.159404%，最大值 0.163637%。11 月 28 日同机同口径的三轮中位数为 0.095404%。本轮 CPU 时基换算为 125/3，采样器自测 0.350000 秒，对比换算累计值 0.350012 秒。已从原始 93 个读数核算三轮占用，并确认测量结束时三次创建的测试进程均已退出。[逐秒记录](samples.jsonl) · [完整精度汇总](summary.json) · [时钟校准](calibration.json) · [11 月 28 日对照](../../../../2026-11-28/clipboard-manual/desktop/cpu/summary.json)

## 复跑

复用 11 月 28 日归档的两个采样源文件，从仓库根目录执行。先从菜单退出正在使用的织枢，并保持桌面静置约三分钟。采样器只终止自身启动的子进程。[采样方法和脚本](../../../../2026-11-28/clipboard-manual/desktop/cpu/README.md)

```sh
qa_cpu_source=docs/testing/reports/2026-11-28/clipboard-manual/desktop/cpu
qa_cpu_output=$(mktemp -d)
cp "$qa_cpu_source/measure.py" "$qa_cpu_source/cpu_sample.c" "$qa_cpu_output/"
python3 "$qa_cpu_output/measure.py" "$PWD/.build/WeavePivot.app/Contents/MacOS/WeavePivot"
echo "$qa_cpu_output"
```
