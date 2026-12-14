---
name: debug-log-investigator
description: 查询/分析原神 Beyond_Debug_Log 调试日志（.gia）的专用技能。当用户要求"查日志/看日志/解析日志/分析 .gia 日志"、需要还原节点图执行过程（节点执行顺序、输入输出参数、变量读取赋值、控制流分支、循环迭代、负载）、或需要新增受控实验节点图来破译游戏引擎规则（改图→编译→注入→用户运行→落盘→解析）时，必须使用本技能。它给出从日志文件到逐节点执行记录的完整查询流程、已闭合的编码规则速查（VarType/ENUM_VALUE/节点ID/两级帧/负载）、可复用解析脚本，以及每次使用后沉淀新发现的成长机制（新类型码/新节点模式/新脚本/知识文档同步）。任何涉及 Beyond_Debug_Log 文件、节点执行追踪、实验日志比对的任务都先用本技能，哪怕用户没明说"日志"。
---

# 日志分析：先概览，再定点解码

> 最近校验：2026-12-01。默认入口只放高频步骤；编码与案例按问题查参考。
> Authority：[debug-log-format.md](../../../docs/game-engine-knowledge/debug-log-format.md)。

## 动手前四项

1. 明确症状、目标图/设备、操作窗口与现成工件；单点修复按10分钟可试玩规划，先定位决定性帧，新增架构另列成本。
2. 稳定快照按路径、SHA、大小复用；已有全量报告先查覆盖清单，只重解缺少的帧/字段，不重跑同输入全量分析。
3. 正在试玩时只分析已有快照，让用户继续试玩；需要取新日志/操作真机时再走device-playtest-loop。
4. 以真实日志帧值＋读回的真实GIL取证；编译通过、结构在位、运行行为分别报告。

## 高频入口：一次索引，反复查询

Win11的Python统一经仓库包装运行，所有输出放工作区。
只取一次Lua/文本时直接用原gia_log.py lua/text，省去建索引；需要概览和后续多次定位时再用索引。
同一轮已知多个查询条件时，用batch共用一次SHA校验；临时独立查询仍每次检查完整源内容。

~~~powershell
# 首次生成记录/图/秒分布、f22服务端打印、f23客户端Lua与SHA索引；不解码f21帧
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log_query.py <日志快照.gia> prepare --out .gsts/evidence/<主题>/log
# 查Lua或服务端打印：字面子串过滤；完整结果在selected-messages.jsonl
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log_query.py <日志快照.gia> text --out .gsts/evidence/<主题>/log --channel f23 --contains "onstart"
# 帧值取证：沿用原解码器，只读选中记录，保留原rec号；完整结果在frames.txt
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log_query.py <日志快照.gia> frames --out .gsts/evidence/<主题>/log --rec 5651
# 可改按图+会话秒窗口选记录；默认最多5条并显式报告是否截断
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log_query.py <日志快照.gia> frames --out .gsts/evidence/<主题>/log --graph <图ID> --sec 100:105 --max-records 5
# 已知多个检索条件：复制参考计划并修改，各查询输出分到query-01/02等目录
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log_query.py <日志快照.gia> batch --out .gsts/evidence/<主题>/log --queries .agents/skills/debug-log-investigator/references/query-plan.example.json
~~~

- prepare产物：index.json（记录字节偏移/图/秒/文本）、overview.json（全量活动分布）、server.txt、lua.txt。
- 每次先校验日志内容SHA及工具指纹再复用索引；同路径、同大小、同时间戳也不能替代内容校验。
- batch计划字段：command=text/frames、rec=整数或数组、graph=图ID、sec="起:止"、channel=f22/f23/all、contains=文本子串、maxRecords=正数；每批1..20项，SHA只核一次。
- 运行前把完整输出定向落文件；控制台只回计数/耗时/少量样例，再按rec/窗口深入，避免截断后全文重读。
- frames限定记录数是探索保护，不是全程验证；结论若涉及整个窗口，要覆盖该窗口全部候选记录并注明覆盖范围。
- --gil <地图快照.gil>可标节点名，原生Node入口dump_gil_index.mjs读取当前dist构建（缺产物先npm run build）；索引只定位日志，执行流取证继续走真实GIL读取工具。
- f21字节量是活动画像，不是f6计算负载。全节点分析仍需要逐帧解码，索引不会代替它。

## 症状→第一动作→深入路线

| 症状 | 先看什么 | 再做什么 |
|---|---|---|
| Lua没启动/按钮无响应/UI没变化 | f23的build/onstart/监听/错误；按UID/device/canvas识别本机 | 输入→逻辑→渲染逐层缩小；本机日志不证明手机端正常 |
| 图无记录/冻结/忽快忽慢 | overview的每图每秒详情覆盖窗口 | 窗口内定点frames；状态/位置轨迹用pivot；缺详情不能证明未执行 |
| **服务端图首轮/流程"闪一下"/阶段乱跳**（大厅/开局/结算） | **f22 前 30 秒**：boot 之前有没有 tick/阶段迁移；boot 后 tick 是否≈1Hz 顺序单调 | 定点 frames 看该记录的 **timerName 与执行图是否对得上**、图变量是否读到上一局旧值（变量会持久化）；判据见 lua-2d-ui-game-build 模块 24 |
| 跨图信号/队列/握手 | f22标记＋各相关图活动窗口 | 至少覆盖规划/执行/发布图，按rec机器对齐，避免手工配错轮次 |
| 数值不对/重复触发 | 字段分布、写入与读出链 | 原图dataflow核对，必要时逐算子离线复现 |
| 负载/被踢 | 原perf的每秒f6及3/5/10秒连续窗口 | 同类操作比较；完整操作预算与记录条数分开 |
| 无新日志/进图前报错 | 是否已落盘、是否进对地图、现有报错工件 | 核挂载与空图；加载期拒载可能根本无新日志，转真实GIL差分 |

## 最常误判的证据边界

- **先对齐时间窗**。对每个图和通道分别列第一条、最后一条、记录数、有效载荷数。客户端 f21 停止后服务端 f22 仍可能继续。比较收发需同一窗口内按 tick 配对、去重，分清物理拍数与节流后的发包数。
- **查开关抖动时按包分组**。在同图相邻收包标记间统计开关与事件共现，抽一组前、中、后包核对客户端同拍实体、变量输出和发送参数。缺读值与整数默认零分开统计。标记共现不能证明屏幕效果。
- **复用大日志**。在索引之外缓存筛选后的必要字段，键包含源 SHA、解码器指纹和提取规则版本。统计逻辑变化只重算汇总，源或字段变化再解码。地图核验仍读实际文件。

- f22=服务端节点打印；f23=客户端Lua。text没命中Lua前缀时先查f23。
- **timer 事件按实体广播**：同实体多张图会互相收到对方的定时器事件；frames 里 timerName 与图 ID"对不上"
  可能不是解析错，而是跨图派发——先核对是不是同名/别的图的 timer，再判"图跑错"。
- **图变量跨会话持久化**：新一局首拍读到上一局的旧值（座位/阶段/计数）是正常现象，不是日志错位；
  判断"是否新局"看 boot 记录，不要看变量初值。
- 参数报错还查帧内f7诊断值（frames显示diagnostic_f7）；无f22/f23错误文字不等于无节点异常。3539的GUID=0查询出现2200001，保留原码并核实实参，不泛化错误码含义。
- f3是整秒，不是逐帧时间戳；按实际详情开窗的完整秒算频率，不能外推窗口外或声称屏幕FPS。
- 同文件多次试玩先用onstart/实体创建/tick重置划局，再在各局内部统计；同时保存启动边界与tick连续性证据。
- f6缺失标“不可用”并保留缺失计数；实际存在的0与未记录字段分别汇总。
- 数事件用记录/帧或成对打印语义；保留重复字符串，原始文件字符串出现次数不等于事件次数。
- 空/0/None/nan 依字段与上下文判断（对照黄金会话），不能统一当缺值或补 0；同次执行内重复位置/时钟读取也可能变化，复算用实际读取值。
- uint64负整数转换用Python精确整数；JSON中的大整数不要交给JS Number/awk做数值推理。
- 先全局时间线后关键帧；新frames探索默认5条，报告要区分抽取范围与全部覆盖。
- 原frames --contains有历史误命中记录；新text --contains只筛f22/f23字面文本，帧仍落文件后筛。

## 数值异常取证（NaN / 冻结 /「完全不动」）

- **先划局**（tick 回退切局）；**日志第一拍已坏 = 事后才开日志**，要抓**转变点**，别断言「进图即坏」。
- 一条命令：`scan_nan_sessions.mjs <decoded-root>`（列各局 NaN 区间 + 转变点 + 产生帧）；判 NaN 看原始 `=nan`，
  `Number.isFinite` 会把 NaN 当缺值丢掉。产生者判据：`EnumItem=17xx`+OUT=NaN+输入有限（三角函数非独立节点名）。
- 细节与案例：[diagnosis.md](references/diagnosis.md)「数值异常取证」。

## 专用工具按需选

以下均位于本技能scripts/，统一用node scripts/py.mjs调用。

| 工具 | 用途 |
|---|---|
| gia_log.py records/text/lua/frames | 兼容旧命令、对照旧输出；会整份加载日志 |
| gia_log.py perf --sec N / --compare before.gia | f6负载、同操作前后量化；全量解码成本另计 |
| gia_log_flow.py --gil map.gil --rec N [--client] [--trace-node N] | 事件执行线＋数据来源倒查 |
| gia_log_activity.py / gia_log_markers.py | 旧活动分布与f22标记工具；新索引已有粗粒度活动/文本 |
| gia_log_pivot.py / gia_log_align.py / gia_log_event_mark.py | 状态透视、多图合并、逐记录事件标记 |

## 按需参考与维护

| 缺口 | 参考 |
|---|---|
| 多图协作、状态机、踢球链、Lua/多人边界与工具参数 | [workflows.md](references/workflows.md) |
| 多局全量审计、镜像提交/运动复算、混读与回放边界 | [3543报告与复现入口](../../../examples/football/evidence/session-3543-20261130/REPORT.md) |
| VarType/ENUM_VALUE、head/复合链、显示假象、空/0与负整数 | [encoding.md](references/encoding.md) |
| 玩法调试0.4/0.5、死链、负载、受控实验、根因双验证 | [diagnosis.md](references/diagnosis.md) |

新规则更新Authority对应小节和解析器/回归；历史案例补参考，默认入口保持≤150行/10KB。
受控实验涉及真实写回时沿用本轮授权与安全门；固定实验地图ID只作历史线索，实际目标确认后再操作。
回归：node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/tests/test_gia_log_query.py。
性能与真实样本对照：scripts/tests/benchmark_gia_log_query.py（路径相对本技能）；先列全量样本清单，再运行。