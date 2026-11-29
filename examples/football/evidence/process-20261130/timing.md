# 会话耗时账本

> doc-type: R · status: active · updated: 2026-11-30
> 状态：已验证的时间记录；阶段边界为人工分类，非因果结论。
> 来源：Codex JSONL item_completed / tool calls / task_complete。

remainingMs is unassigned model/orchestration time, not measured thinking; machineMs unions outer tool calls and async command lifetimes; overlapping intervals count once; compaction can overlap a background command. Nonzero exits may be expected no-match. Historical command output may be truncated.

| 阶段 | 墙钟秒 | 工具与后台命令并集秒 | 命令并集秒（包含于前列） | 压缩秒 | 未归属秒 | 命令/非零/命令截断/外层截断 |
|---|---:|---:|---:|---:|---:|---|
| turn-1 | 2381.42 | 805.34 | 329.86 | 188.60 | 1387.48 | 113/13/1/25 |
| turn-2 | 445.13 | 152.28 | 65.75 | 0.00 | 292.86 | 18/5/1/2 |
| 交接恢复、规则与身份取证 | 356.19 | 158.80 | 48.19 | 0.00 | 197.39 | 38/1/1/5 |
| 全量日志分析与协议探索 | 348.25 | 159.43 | 127.27 | 99.02 | 89.80 | 15/3/0/1 |
| 恢复、生产修复与隔离编译 | 512.92 | 160.39 | 70.17 | 0.00 | 352.53 | 16/1/0/6 |
| 回放工具、验证及修正 | 602.28 | 193.37 | 64.97 | 0.00 | 408.92 | 27/4/0/10 |
| 候选交付、文档、压缩恢复与提交 | 561.77 | 133.35 | 19.27 | 89.58 | 338.85 | 17/4/0/3 |
| 确认后复查与真实部署 | 39.40 | 15.32 | 10.90 | 0.00 | 24.07 | 3/1/1/1 |
| 部署后的八处状态同步与提交 | 225.63 | 58.50 | 12.29 | 0.00 | 167.13 | 7/1/0/0 |
| 精确提交异常返工与最终回复 | 180.11 | 78.45 | 42.56 | 0.00 | 101.66 | 8/3/0/1 |

阶段与整轮是两种视图，不相加。命令并集不再加到工具并集；压缩与后台命令可能重叠。命令截断与外层截断是两种载体，可能指向同一次输出，也不相加。
