> 原技能正文分域保留（2026-11-30）；当前命令与选路以 [SKILL.md](../SKILL.md) 为准。历史Linux路径保留为证据。


# 调试日志查询与破译（debug-log-investigator）


### 数打印的**对数**，不数字符串出现次数（2026-10-24 实证）

同一句 `printString("creation-skill-fired")` 的字符串在同一份 `.gia` 里会同时出现在**载荷**和
**索引/节点表**中——2026-10-24 实测：`grep -c` 得 **40**，而真实施放只有 **10** 次（4× 重复）。
**判据**：数事件用 `gia_log.py <log> text` 输出的**成对行**（如 `creation-skill-fired` / `v1` 各 10 行），
`grep` 只能用来判断「有没有出现过」。频率 = 对数 / 会话秒数（`f3` 范围），不能拿字符串计数当分母。
## 定位

目标：从游戏落盘的 `Beyond_Debug_Log/*.gia` 调试日志中，**完整还原节点图执行过程**——
普通打印、节点执行顺序、每个节点的输入/输出参数和值、变量读取/赋值/变化、if/循环等控制流、以及每节点"计算的负载"。
同时支持**受控实验驱动**：改实验节点图 → 编译注入 → 用户运行 → 退出落盘 → 相邻日志比对，逐步闭合未知编码规则。

权威知识文档：`docs/game-engine-knowledge/debug-log-format.md`（本技能的全部规则明细，改动必须同步）
证据快照：`~/genshin-ts-evidence/debug-log/format-investigation/raw/`
实验地图：LogFormatLab（1073741881），节点图 1073741825，实体 1077936181，实验源码 `lab/loglab.ts`

## 一句话流程

```
定位最新 .gia → 提取文本日志（验证打印）→ 帧表解码（执行过程）→ 类型码/操作码/节点定义对照 → 与用户面板逐节点核对 → 更新知识文档
```

## 工具链

| 工具 | 作用 |
|---|---|
| `scripts/gia_log.py <日志.gia> text` | 提取 **f22** 文本日志＝**服务端节点图** print（按记录序） |
| `scripts/gia_log.py <日志.gia> lua` | 提取 **f23** 文本日志＝**客户端脚本（Lua）** print/printerr（2026-10-29 新增，详见下节） |
| `scripts/gia_log.py <日志.gia> records` | 记录概览（进程号/会话/实体/**图名**/f21 大小）；`--gil <地图.gil>` 标注图名、`--graph <id>` 过滤 |
| `scripts/gia_log.py <日志.gia> frames` | **f21 帧表**：head/负载/IN/OUT 参数（已按 VarType+ENUM_VALUE 解码，**节点名标注完整嵌套复合链**，如 `复合:A > 复合:B > 节点X`）；`--gil`/`--rec <n>`/`--graph <id>`/`--contains <文本>` 过滤（2026-08-19 升级：wire 列表值直接解码；2026-08-20 升级：head 递归解析全链，不再只显示 2 层） |
| `scripts/gia_log.py <日志.gia> perf` | **性能聚合视图（2026-08-20 新增）**：每记录 帧数/总负载/均负载 + 节点链 TOP（**真实执行性能 = 单次负载 × 次数**，按总负载降序，热点一目了然）；`--compare <日志2.gia>` 输出两次会话逐记录帧数/负载对比（优化前后量化） |
| `scripts/gia_log.py <日志.gia> dump` | 逐帧原始结构 dump（无压缩，精确核对用） |
| `scripts/gia_log.py latest` | 输出日志目录下最新 .gia 路径 |
| `scripts/gia_log.py <日志.gia> records --summary` | **海量日志主视图（2026-08-28 新增）**：按图聚合（条数/f8 范围/f21 总量）+ f3 秒范围，一眼看全 482 条完整游玩日志 |
| `scripts/gia_log.py <日志.gia> ops` | **操作时间线（2026-08-28 新增）**：以客户端记录（f8=2097154）为界聚类记录成一次次操作——每次操作的指令码（自动解码 n114）、客户端帧数、服务端各图响应条数、转动块 f8 集合、是否含结算 |
| `scripts/dump_gil_index.ts <地图.gil>` | 生成图名/节点名索引 JSON（gia_log.py `--gil` 复用；tsx 运行，输出到 /tmp 缓存）。**仅支持 .gil 地图**；编译产物 .gia 验证用项目根 `tools/decode-gia.ts` |
| `scripts/gia_log_flow.py` | **事件线高亮+数据倒查（2026-08-28 新增，双模式）**：控制流节点全显带走向、数据节点折叠、循环重复块自动折叠(×N)、同节点连续机制帧合并(×N)、--trace-node 沿 dataflow 倒查来源链到源头。多分支标注**实际命中 case**（控制值匹配 case 列表→`命中 case[N]`，无匹配→`default`）；双分支标注 **TRUE/FALSE 走向**（按条件值推断，2026-08-30 O-28-09 改进）。`--client`=客户端图模式；缺省=服务端图模式（head 首字节→主图节点、节点链标注来自 gia_log.py） | `<日志> --gil <地图> --rec <n> [--client] [--trace-node <idx>]` |
 | `scripts/gia_log_activity.py` | **活动分布画像（2026-09-03 足球不动点排查沉淀）**：不解码帧，按会话秒聚合每图记录条数/大记录数(>--big)/字节量+体积桶指纹——**记录体积聚类=执行路径指纹**（1KB=空转拍、3-10KB=中拍、30KB+=重计算拍）。一眼回答「计算何时开始/停止/频率多少」，冻结类问题（链活着吗）第一工具 | `<日志> [--graph <id>] [--big 3000] [--gil <地图>]` |
| `scripts/gia_log_align.py` | **多图合并时间线（2026-09-02 3093 角块打乱十字沉淀）**：输入多份 `frames --graph <id>` dump 文件，提取五类关键事件（MASK 状态机写入 / LOOKUP 查表参数 / PUBLISH 握手发布 / EXEC 信号发码 BigInt / STATE 状态发布 List 负值还原），按 rec 号合并成单表——「规划→发布→执行→回读」多图协作问题一眼锁定回退发生在哪一轮。变量名可配（--mask-var/--lookup-vars/--publish-vars/--state-vars），--types 过滤事件类型 | `gia_log_align.py <dump1.txt> <dump2.txt> ... [--types MASK EXEC]` |

| `scripts/gia_log_pivot.py` | **帧透视表（2026-09-02 足球弹跳链沉淀）**：把 frames dump 中「按变量名序列写值」的复合调用（镜像应用/状态发布类）透视成一行一拍的 TSV 轨迹表——状态机轨迹/冻结类问题第一视图，替代逐记录翻帧；配合离线复现脚本可逐位对照 | `gia_log_pivot.py <dump.txt> --composite <名> --rows <键变量> --cols <列变量,...>` |
| `scripts/gia_log_markers.py` | **f22 标记秒级时间轴（2026-09-03 足球 R3 收口沉淀）**：f22-only 记录（服务端打印/信号应答）frames --rec 无输出属正常——本脚本一次性输出 rec 号 + f3 会话秒 + 命中的打印串（--markers 逗号分隔）+ 可选独立 1-6 位数字串（--digits，任务 epoch/dmm 值），rec 号可与 text 输出对照。踢球链路延迟/冻结窗口量化的第一工具 | `gia_log_markers.py <日志> [--markers fb:tab,fb:ack,fb:wdgate,fb:tear] [--digits] [--limit N]` |

### 多图协作问题查询 playbook（2026-09-02 3093 实证：求解器角块阶段打乱十字）

「规划图→执行图→转动图→状态回读」多图协作类问题（求解器/状态机/队列），五步走：

1. **定位与快照**：`ls -lt 日志目录 | head` 锁定最新 → 快照进**工作区** `.gsts/evidence/<主题>/` + sha256
   （home 目录可能只读；Debug_Log 滚动清理只留 ~28 个，快照要趁早）。
2. **概览**：`records --gil <地图> --summary` 看图分布/规模/秒范围——判断会话覆盖哪些图。
3. **按图 dump（工作区！）**：每图一份 `frames --graph <id> > 文件`（大日志 5 万+ 行必须落文件；
   /tmp 不跨命令持久）。**多图协作问题的 dump 至少含规划图+执行图+状态发布图三份**。
4. **合并对齐**：`gia_log_align.py` 合并成单表（上表）。回退/破坏轮次一眼锁定；注意
   「Integer 显示(空)」可能是有效值 0——定性前与源码表值离线对照。
5. **离线对照三件套**（区分「表错 / 编译错 / 图结构错」三层）：
   - **表数据对照**：日志读到的表值 vs 源码 `*Tables.ts`（python 解析 bigint[] 数组）；
   - **编译产物对照**：`tools/decode-gia.ts` 数 entries/节点/MB 数（新旧 gia 对比，结构变化
     与源码改动一一对应的最轻量核验）；
   - **根因逻辑离线复现**：把假设根因写成代码跑模拟，**逐位复现**日志错误序列 → 根因实锤；
     配套「新逻辑模拟 = 期望序列」双验证（见流程 2.7）。

**图结构核验工具速记**（3093 实证，JSON 层勿手搓）：
- `tools/explain-gil-node-graph.ts <map.gil> --graph <id> --depth 2`：MB 节点的 case 列表显示为
  `L ← 字面量 [0,1,2,…]`——**case 数直接数列表长度**（比任何自写解析都快）；default 出边直读。
- `tools/trace-gil-dataflow.ts <map.gil> --graph <id> --node <n> --all-inputs`：值来源链直读
  （用法：--node 指定节点号，必须带 --all-inputs 或 --input，无位置参数形式）。
- decode-gia 的 JSON 只适合数 entries/找声明；**重建控制流邻接别在 JSON 层手搓**（3093 绕路 4 轮），
  直接用上面两个官方工具。

**提取正则坑**：写 sed/awk/grep 提取前**先看 3 行原始输出**确认字段格式（`|` 是帧行分隔符，
正则里未转义会静默不匹配）；负整数解析一律 python BigInt（见「负整数双显示坑」定则）。

### 状态机轨迹/参数区间类排查 playbook（2026-09-02 足球 R2 弹跳链两轮复测沉淀）

「物理/状态机行为不对（卡死/弹跳次数不对/突然冻结/振动不停）」类问题，四步走：

1. **活动分布定死活**：`gia_log_activity.py <日志> --graph <物理图id>`——重计算何时起止、
   空转拍是否持续（拍持续+卡同态=状态机/参数问题；拍停止=链路问题，对照握手/信号排查）。
2. **镜像轨迹透视表（第一视图）**：服务端镜像应用复合每拍按 tick→各变量顺序写值，
   dump 后 `gia_log_pivot.py` 透视成一行一拍表，py/vy/state 全程一屏看尽
   （空值显示=有效值 0）。3101 案例：轨迹表直接暴露 tick9 反弹 0.893 后 Roll→Rest 卡死点。
3. **参数真值读回**：参数当下值以日志为准——客户端图 frames dump 里 grep 参数变量名看
   `OUT0:Float=`。编辑器热调后源码/文档里的定稿值已失真（3103 实证：定稿 e=0.7，
   热调后日志读回 0.8999999761581421）。**勿拿源码默认值代入日志分析**。
4. **逐位复现双验证**：按图源码**逐算子移植**离线脚本（积分次序/阻力方向/dead 判定逐条
   对源码，勿凭直觉写），用读回参数跑——日志序列逐位复现=根因实锤；再扫参数候选值出
   期望序列预测下一轮复测（3103 实测 5/5 反弹值与预测差 <0.005，REST 拍号全中）。
   - **参数区间可达性预判**：离散单拍积分下「可见弹跳」需反弹速度 > g·DT（一拍内回落
     =不可见微弹）——票面验收带（弹跳次数/回高/停稳时长）先做数学可达性检查再进游戏，
     避免把参数不可达当 bug 排查（3101 教训：e=0.7+DT=0.2 数学上限 2 次可见弹跳）。

日志目录（Arch + Wine prefix）：`/home/h/.local/share/anime-game-launcher/prefix/drive_c/users/h/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Debug_Log/`（`/mnt/wingames` 是只读旧镜像，别读错）

> **坑（2026-08-31 足球会话实证，先用后信）**：① `frames --contains <文本>` 过滤**不可靠**
> （3017 会话对 'fly_tick'/'kick_launch'/'Tab' 均命中了不含该文本的记录）——定点检索改用
> 全量 dump 落文件后本地 grep/awk；② /tmp **不跨 bash 命令持久**、JS 模板字符串吃 shell `$`、
> 大段文本内联反引号截断模板——这三个坑在同会话各踩 2~3 次，**写命令前先自查这三点**，不要靠踩坑回忆。

> **脚本位置**：本技能脚本在 `<技能目录>/scripts/` 下（绝对路径 `/home/h/genshin-ts/.agents/skills/debug-log-investigator/scripts/`），**不在** `/home/h/genshin-ts/scripts/`（旧位置）。运行前先 `ls` 确认，或用 `scripts/gia_log.py` 相对本文件目录解析（2026-08-12 复盘：子代理曾 find 3 轮才定位）。

### 踢球链路事件时间轴判读 playbook（2026-09-03 足球 R3 收口实证：选项→任务→ack→镜像量化）

「按键/事件→任务→客户端应用→镜像」链路（踢球延迟、停距、侧旋横偏、冻结窗口）五步走：

1. **标记秒级时间轴（第一工具）**：`gia_log_markers.py <日志> --markers fb:tab,fb:ack,fb:auto1,fb:auto3,fb:auto5,fb:auto7,fb:wdgate,fb:tear,fb:repub --digits`——
   tab→ack 同秒=即时；wdgate（gate 开 ≥4s 无有效回传）与同 epoch 连续 fb:tear（撕裂风暴）是**两族冻结签名**，先列全部窗口再逐窗看帧。
2. **text 对照**：`gia_log.py text` 拿完整 f22 流（含 e5 对账 mm 值等未列串），rec 号与步骤 1 对齐。
3. **两图 frames dump 落文件**：服务端镜像应用复合（如 fb_mirror_apply）+ 客户端计算图各一份（大日志必须落文件再分析）。
4. **镜像轨迹透视表**：`gia_log_pivot.py --composite fb_mirror_apply --rows fb_ball_tick --cols fb_ball_px,...,fb_ball_state frames.txt > t.csv`——
   一行一拍轨迹；停距=同段末帧 px−踢出帧 px；横偏=x 目标处对相邻两帧插值 z。
5. **pivot 输出坑（本轮实证，必看）**：引擎**零值分量省略**（Vector=(0,1.85,0) 的 x/z OUT 显示空、px=0 的行整格空）——
   用 awk 数空格列**必错位**，一律 python csv 按 header 解析；**列空≠无值，是 0**。

## 客户端脚本（Lua）日志：走 f23，不是 f22（2026-10-29 实证，地图 1073741827）

**两条通道，字段不同**：

| 通道 | 记录字段 | 取法 |
|---|---|---|
| 服务端节点图 `print` | **f22** | `gia_log.py <log> text` |
| **客户端脚本 Lua `print` / `printerr`** | **f23**（`{f2: 文本}`） | `gia_log.py <log> lua` |

⇒ **`text` 里没看到前缀行不能证明 Lua 没跑**——先跑 `lua` 子命令（曾出现 text 1 行、lua 31 行，误判「脚本从未执行」）。
**f23 也取不到时（v6.5x 实测）**：客户端 print 会以普通 UTF-8 串散落在 `.gia` 里；用 Python 提取连续可打印串
（含 `guide`/`skill`/`textlayer`/`screen=` 前缀）即可还原执行序列与状态机。
画布与布局真值也在里面：`screen=game ui layout w=2013 h=899 mobile=false dual=true`——排布局 bug 先拿这一行，别拿模拟器尺寸推。

**官方口径（`research/千星知识图谱/learn-lua71/` 两篇）**：

1. `print(...)` 写普通级别日志、`printerr(...)` 写错误级别日志（都不阻断运行）；
   `game.PrintClientUITree()` 把**当前客户端控件树**按父子层级写入日志——查「控件在不在/叫什么」的第一工具。
2. 教程第 8 节「日志功能」：**要先在日志面板里勾选「客户端脚本」**才会记录；勾选后运行期报错可双击查看。
3. **本地日志 `ErrorLog.txt`**：与客户端脚本**储存路径一致**
   （`…/Beyond_Local_Save_Level/<mapId>/external_lua_file/`），**只在正常日志报告不了的错误**（如循环调用卡死）时才创建。

**判据**：一轮真机试玩后先 `gia_log.py <log> lua`；
`[]` 空输出＝脚本没跑或被日志面板挡了；有 `onstart` 无 `listen ok`＝注册到一半就抛错（Lua 无 try/catch，一句抛错整段中断）。


### 多人试玩的本地客户端日志边界（2026-11-25用户确认）

俄罗斯方块PC+手机多人试玩中，用户明确确认“多人试玩的时候，的确没有其他玩家的日志”。
本地5份日志审计中，含Lua的四份只有本机UID、KeyboardAndMouse/mobile=false及PC画布标记，
没有远端手机启动/渲染记录。该现象适用于本次试玩链路，不外推所有模式/版本。
排查跨端问题必须先按UID、device、canvas、build分辨数据来源；本机正常日志不证明远端渲染正常。
缺少远端记录时使用对应设备可获得的日志或用户同屏截图/真机确认，不能凭“多人会话”假设日志已汇总。

### 足球 B 包与球权回放

足球独立工程从 `E:/h/teyvat-football` 的 `examples/football/CURRENT.md` 定位现役入口。用 `node scripts/py.mjs examples/football/scripts/dribble_audit.py <log> <workspace-output>` 提取客户端实际发包，完整结果落独立证据目录。
stateV2 席位在 `128*seat` 高位，先剥高位再判断设备 64、重置 16、交互 32。设备、带球模式和瞬时事件分别统计，交互与 mode 5 可以同包。旧包没有席位，不把推演席位当作线上已传字段。
同一日志可能含多局。只有 Lua onstart 或明确会话边界可重置去重状态，单次 tick 下降不能自行认作新局。缺少通道保持未知，不能记为零。
租约超时需要合成精确时钟或节点变量详情核验，秒级日志不能证明 500ms 边界。结构规模、离线执行节点次数、真机负载分开报告。

