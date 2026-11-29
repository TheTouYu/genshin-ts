---
name: context-loss-recovery
description: >
  Recover essential context after context compression, session truncation, or apparent memory loss.
  Use this skill whenever the user says "你失忆了", "上下文压缩", "防失忆", "恢复上下文", "看看上一个会话",
  "之前我们聊到哪", "你忘了", "防止细节丢失", or when a checkpoint/compaction notice appears and you must continue a long-running task.
  It tells you how to locate the latest DSH session for this project, read the last user messages and assistant conclusions,
  then fetch only what is needed—without blindly re-searching the whole repository.
  Pay special attention to recovering fine-grained details: exact IDs, hashes, paths, commands, parameter shapes, and user wording.
---

# 上下文恢复：先认任务，再读最小证据

> 最近校验：2026-11-30。细节与历史案例见 [完整流程](references/full-workflow.md)。

## 30秒恢复入口

1. 优先使用本会话原始用户消息，明确当前线、目标、已授权范围与未闭事项；摘要只是定位线索。
2. 交接文件明确时先读交接，并核对其中列出的 manifest、最新提交和当前工件；已有路径直接使用。
3. 已核对过的技能和未变化源码，恢复后读取相关章节/差异即可；仅在证据冲突或引用丢失时重读全文。
4. 需要补历史时先筛标题和时间，认出任务再读全部真实用户消息；开头、中间裁决和最后断点都保留。
5. 输出当前目标/本线/上一轮完成/精确值与路径/下一步/待确认/用户未满足诉求。

## 本机存储分流

| 会话来源 | 位置与操作 |
|---|---|
| Codex桌面 | ~/.codex/sessions/YYYY/MM/DD/rollout-*-<会话ID>.jsonl；只解析 UserMessage 或 role=user，过滤注入；文件已知直接读取 |
| DSH | ~/.dsh/sessions/<工作区桶>/<会话目录>/session.v4.jsonl.zstd；用 dsh-session-history 的scan按标题筛，再dialog/show |
| DSH格式变体 | session-UUID与裸UUID都认；v4/v3/v0文件名都保留；按工具解析，不手写只认一种glob |

Codex耗时/调用复盘直接用：
~~~powershell
node scripts/session-cost-report.mjs <rollout.jsonl> <输出前缀> [阶段边界.json]
~~~
需要用户消息全文时直接解析该文件，输出用户侧；避免打印session_meta的base_instructions或全量工具内容。

## 必须恢复的细节

- 用户原话、指路与验收标准，逐项标已满足/未满足。
- mapId/nodeGraphId/配置ID、SHA、字节数、绝对路径、有效命令、参数顺序和wire形态。
- 当前授权边界、禁止回退的用户已验结果、其他线修改与共享资源占用。
- 当前源SHA与候选SHA、真实写回状态、结构层与行为层的证据区别。

## 按需深挖

| 缺口 | 完整流程定位 |
|---|---|
| 找不到上轮或认不出任务 | Core recovery loop §1，标题＋时间＋形态清单 |
| 当前会话刚压缩 | §2，同会话用户消息和压缩前工具证据 |
| 用户说漏细节、原意恢复不全 | 用户诉求与指路恢复，全部用户消息 |
| 交接/压缩前落盘 | Detail-safe handoff checklist |

当前会话足够就继续干活；只有影响下一动作的信息缺失时才补查。文件/git/真实数据与摘要冲突时，以可核对的工件为准并记录修正。
