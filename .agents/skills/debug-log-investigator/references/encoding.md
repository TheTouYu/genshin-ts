> 原技能正文分域保留（2026-11-30）；当前命令与选路以 [SKILL.md](../SKILL.md) 为准。历史Linux路径保留为证据。

## 已闭合编码规则速查（详情见 debug-log-format.md）


### 服务端日志·定时器事件引脚与日志目录族（2026-09-01 引脚回归复盘实证）

- **When Timer Is Triggered（gid 83）OUT3/OUT4 填充按定时器种类分岔**：OUT3（序列序号）仅
  「延迟列表多槽」定时器触发时携带槽位号；OUT4（循环次数）仅「重复型」定时器携带计数
  （3067 dsp=1..19 实证），非重复定时器**双空**。日志里 `OUT3/4:Integer=` 空显示 ≠ 值 0
  （真 0 会显示 `Integer=0`）——排查「多槽动画全落槽 0」先查消费线接的是哪个引脚
  （详情见 game-engine-knowledge/node-graphs.md 定时器节；修复 c7c263a）。
- **日志目录族**：`Beyond_Performance_Report/*.gia` 与 `Beyond_Debug_Log/*.gia` 同会话号成对，
  但前者**无 f21 记录**（records/frames 解析为空报错属正常）；Debug_Log 会被游戏侧滚动清理
  （2026-09-01 实证只保留最近 ~28 个）——**关键现场日志要当场摘录帧值**，别指望文件还在。

### 服务端日志·「显式写布尔值却被回退」判读门（2026-09-01 bool false 实证）

- **症状**：某分支显式 set 变量=false（如 unlock 分支复位 lock），但运行日志帧显示
  Set Node Graph Variable | IN2:Boolean=1（写入 true）→ 后续逻辑被锁死（如交互无响应）。
- **根因方向（编译器 alreadySetVal 语义）**：编译器产物 value pin 内层 alreadySetVal:false
  会被引擎视为"值未设置"→ 回退该类型默认值（bool 默认 true！）。int/float/string 默认=0/空
  恰好与显式 0/空等价，只有 bool 会暴露差异。
- **判读顺序**：① 确认该分支定时器/信号确实触发（事件记录在）；② 看 Set 帧的 IN2 值是否与
  源码意图相反；③ 若相反 → 回读 .gil 该节点 value pin：enum:0 但内层 alreadySetVal 缺失/0
  = 编译器 bug（参照物：正常形态是 alreadySetVal:true，见 e7fe704 修复）。
- **铁证原则**：运行日志是唯一铁证——.gil 字节显示 0 但日志显示 1，就是"引擎不认该编码形态"，
  不要用"注入没替换/地图被改写"的静态推断替代（2026-09-01 3074 rec58 实证）。

### 日志显示层假象族 + 黄金对照判读门（2026-09-04 魔方 client 竞态复盘实证，3185 vs 3099）

- **显示假象三形态（单份日志误判之源，值本身没错）**：
  - int_list 负值显示为 `[值的uint8, 255×8]`（-1→`255×9`、-2→`254,255×8`、-6→`250,255×8`）——
    **不是 9 个物理元素/残留**，getCorrespondingValueFromList 按真实索引取值正常；
  - 部分 int_list 图变量 Get 帧读出显示 float 垃圾/nan（如 CF_CORNER_POLICY_c2
    `[0.0001508, 9.982e-18, nan…]`），同一帧 getCorrespondingValueFromList 的 IN0 又显示
    hex 字节串——**显示层按不同 wire 形态解码，表内容本身完好**；
  - Integer 空显示可能是有效 0（O-2026-09-04-02 口径）。
- **黄金对照判读门**：显示形态与预期内容矛盾时，**先找一份同链路已成功的日志同字段对照**
  （3099 主线正常还原 vs 3185 病灶），同形态 → 假象/正常（跳过破译），不同形态 → 真异常。
  2026-09-04 实证一次对照杀死 3 个错误假设（DIR 表 72 项/POLICY float 垃圾/solve_seq 255×8），
  比逐帧语义推理快一个数量级。
- **对照日志哪里找**：Debug_Log 滚动清理只留 ~28 个，正常会话日志要靠 evidence 归档——先查
  `examples/*/.gsts/evidence/*.gia`（如魔方主线 `examples/rubik-3x3/.gsts/evidence/3099-postfix-fullrun.gia`），
  或当前日志目录里较早的、已知行为正常的会话号。
- **适用范围**：List/变量"看起来损坏/残留/错乱"类判读；不适用于执行序列值本身（op 参数 IN/OUT
  的 Integer 显示负值用 uint64/uint8 双显示规则，见「负整数双显示坑」）。

### 竞态判定 playbook：定时器等待 vs 事件到达（2026-09-04 魔方 client 版角块振荡实证）

适用：「规划器按旧状态重算/重复发宏/状态回退振荡」类问题，链路含**固定定时器等待异步完成**
（doneTick 等宏尾步发布、emitTick 等动画完成）。四步走：

1. **构造时间轴**：dump 两侧 frames 落文件（触发侧=执行器/定时器图，被等侧=发布/动画图），
   提取关键事件 rec 号对齐成单表（发送 op 序列 / 定时器触发 / 状态发布）。
2. **竞态窗口判据**：**比对「触发重算的事件 rec 号」与「被等待的最后一条发布 rec 号」先后**——
   重算事件（如 op5）早于被等发布（如 solver_cp 更新）到达 = 竞态实锤（rec 序=真实时间序铁证；
   2026-09-04 实证：doneTick op5@rec2837 早于宏尾步发布@rec3107，规划器读十字尾旧状态重发宏）。
3. **离线重放终审**：表驱动模拟（同表同语义，负码=3 次正转）与日志逐位对照——逐位一致=执行层
   正确，偏差只能来自「状态快照时机」→ 调查重定向到时序；模拟结论也需两个独立脚本对拍
   （单脚本表解析 bug 曾误导一轮）。
4. **修复口径**：定时器容差必须 > 链路物理最坏耗时（跨端往返=任务发布→客户端 15Hz 拍→分片回传
   →收齐→动画→unlock→发布，实测 ~0.9-1.1s）；快模式系数会把容差打折到竞态区——受物理链路
   约束的等待定时器不参与折扣（solver.ts fixed 化，commit 92d1f69）。
   根治方向=事件驱动（被等事件发完成信号驱动推进），容差放大只是止血。
5. **可复用脚本（抄走即用）**：`examples/rubik-3x3-client/.gsts/evidence/3185-fullrun/` 下——
   `replay-3185*.mjs`（表驱动重放：从日志铁证状态逐轮查表+应用，对照发布轨迹找首个偏差轮）、
   `brute-force-3185.mjs`（执行语义候选穷举：24 种序列/次数组合 vs 实测终态）、
   `verify-table.mjs`（离线核对查表链 idx→chunk→p→宏）、`log-cp-co.txt`（67 条发布轨迹
   提取产物）。改表名/起点状态即可复用到其它"规划器读旧状态"类问题；模拟结论需两个独立
   脚本对拍（单脚本表解析 bug 曾误导一轮）。



### 客户端日志（2026-08-28 魔方-客户端优化版本会话 2979 实证，完整细节见 debug-log-format.md）

- **识别**：records 里 graph=客户端图 ID（如 1082130436）、f8=**2097154(0x200002)**（20002/20010
  角色技能图族）或 **4194308(0x400006) 族**（20008 造物技能图族）、无 f22 文本——一次技能实例
  释放 = 一条大记录（整体旋转 1438 帧 101KB）。客户端图打印不落服务器日志。**f8 多实例分化**
  （3090 会话 5 造物实证）：f8=基值+技能实例偏移（4194312..4194316 ↔ 造物实体
  1082130437..441 一一对应，按实例创建序 +1）——单实例恒定、多实例可当**实例区分标记**。
- **⚠ 详情日志按图动态开关：未开详情的图 = 该时段零记录，缺席 ≠ 未执行**（2026-09-02 足球 1908
  实证：日志 3087 会话 121 条全服务端记录、零客户端记录，但 16 组 fb:ack 信号回传证明 20008 图
  持续执行；2026-09-03 魔方 1914 双向实证：3155 会话 visual 832 **零记录**但 ack 写入 + rbv_go
  信号到达 turn 的行为铁证存在 → 3156 会话玩家全开详情后同一链路 832 现形 36 条收包记录）。
  **范围不限客户端**：服务端图同样按图开关（3155 开了 835/443 没开 832；缺席只能说明该图详情
  未开，不能当"未执行"证据）。详情日志是玩家启动游戏时可选开启、运行中可动态增删观察图的
  操作；判读前先问清/确认本次会话开了哪些图。判读顺序：先看服务端 onSignal/f22 间接证据；
  仍需某图帧时让用户**只开目标图**补跑一轮（服务端图 f22 关详情也有效不开；同链触发图同频
  纯重复不开；旧高频 loop 图勿开=洪泛风险）。条数÷会话秒数=客户端图执行频率。
- **客户端帧**：head = **图内节点序号 varint**（n=114→head=0x72；≥128 多字节如 130→8201），不是动态帧 ID；
  **无 f6 负载**（load 恒 None）；IN/OUT 参数结构与服务端相同。节点名映射：head→nodes[i].index→
  generic_id→client_node_metadata.ts displayName（gil-node-graph-reading 技能 Step 2.8）。
- **新枚举**（DTC 数字族，服务端复合 impl 也出现）：801=IntToFlt、805=BoolToInt、807=FltToInt
  （字符串族 802/806/808 的平行族）；807+801 连用 = 四舍五入取整。
- **类型码 20** = 单位状态配置 `{f8:[...], f1:1, f16:状态ID varint}`：状态 1077936131 显示
  `20=[8,1,16,131,128,128,130,4]`。
- **客户端「获取自定义变量」帧判据（2026-08-30 3007/3008 受控差分实证）**：变量存在（预注册）=
  `head=04: IN0:Entity=玩家 | IN1:String=变量名 | OUT0:Integer=值`，值流入下游信号参数
  （`IN1:Integer=值`）；**变量不存在（服务端动态创建）= 同节点只有 IN0/IN1、无 OUT 行**，
  下游信号参数 `IN1:None=?`，服务端 monitor 不触发。客户端记录 f21 大小突变（同图
  134B↔156B）+ head=04 有无 OUT 行 = 变量跨端可见性一眼判据（详见 debug-log-format.md）。
- **跨端铁证链**：玩家按钮→字典(按钮ID→指令码)→Set"指令"→When Custom Variable Changes→
  Cast Specified Skill Instance(技能实例ID 10000001)→客户端图整链(发信号)→服务器 26 块各自动画。
  指令编码：x=整体旋转(层3/轴(1,0,0)/+90°)、D=面旋转(层1/中心(0,-1,0)/轴(0,-1,0)/-90°)。
- **事件线视图（`gia_log_flow.py`）**：一条记录=一次技能释放的完整事件线；数据链折叠行=纯数据节点；
  循环体×N=重复块自动折叠；`--trace-node` 沿 dataflow 倒查输入来源链到源头（获取局部变量自动跳到写回它的设置局部变量继续倒查）。

### 完整游玩日志（2026-08-28 会话 2980 实证，480+ 条记录/7 图/5 次操作，f8 语义修正）

- **f8 = 记录相关实体的实体索引**（推翻旧"级别(2/3)"说）：魔方块-旋转 26 条记录 f8=5..30 ↔ 客户端
  遍历实体列表 IN1=[5..30] ↔ 监听信号 OUT0:Entity=f8 逐条对应；玩家-界面恒 f8=3（该实体索引 3）。
  客户端记录 f8=**2097154(0x200002)** 恒值 = 客户端图标记。
- **f3 = 会话内已过秒数**（perf 秒桶依据，全部记录共用同一时间轴）；f10=8=组件定义 ID 8（结算合法=5）。
- **`ops` 操作时间线**：5 次操作 D@25s/L@31s/x@74s/D@93s/L@111s；面旋转 9 块转动、整体旋转 26 块全动、
  第 5 次 L 后触发结算合法（还原通关）。**选中状态图的 f8 集合 = 转动块集合**（运动中魔方块数计数）。
- **服务端块响应链（一对一，gia_log_flow 服务端模式）**：监听信号(客户端 n115 的 8 参数) →
  Query If Entity Has Unit Status(类型码20, 命中=1) → Double Branch → List Iteration Loop
  （Assembly List [位置,向前向量,向上向量] ×3 → Get Custom Variable → 3D Vector Rotation →
  复合:三维向量取整(807/801) → Set Custom Variable 写回）→ 魔方动画=1 检查 → Direction Vector to Rotation →
  取整 → Add Basic Target-Oriented Rotation-Based Motion Device(时长=信号 Float)。
- **新节点**：When Unit Status Changes(300)、When Global Timer Is Triggered(315)、When Tab Is Selected(307)、
  Multiple Branches(3)、Activate/Disable Tab(306)、Set Player to Activate/Follow Control Motion Device(839/837)、
  List Iteration Loop(509)=服务端版有限循环（0d 系列帧）、Get/Set Local Variable(18/19，服务端图局部变量槽)。
- **类型码 25/26**：局内存档结构体链（1_chip_1/2）出现 `25=[...]`（列表元素=结构体原始字节）与 `26=`
  （结构体值）；配合 拆分结构体/修改结构体 复合（1610612796/1610612797）。内部字段待解析（O-10）。
- **按钮字典映射（日志实测精确值）**：F=1073741937、B=1073741938、**L=1073741870**、R=1073741936、
  U=1073741939、D=1073741940、x/y/z=1073743064/3065/3066（修正 PKC claim 中 L 值）。
- **玩家-界面也监听客户端信号**（每次操作 +1 条 1 帧记录：复合:监听信号 8 参数）。

### 容器与记录
- 文件前 8 字节 = 两个 big-endian 长度（`文件大小-4`、`文件大小-8`），之后是连续 protobuf 记录
- **日志在内存累积，退出游戏才落盘**；文件名时间 = 会话开始时间
- 记录字段：f1=进程号 f2=会话ID f4=时间 f5=UID f6=用户名 f7={f1=1,f2=节点图ID} f8=级别(2/3) f9=实体ID f10={f2=组件定义ID} f21=执行帧 f22=文本日志

### 参数类型码 = VarType（**值字段号 = 类型码 + 10**）
| 码 | 类型 | 值字段 | 编码 |
|---|---|---|---|
| 1 | Entity | f11 | varint（2=实体索引） |
| 2 | GUID | f12 | varint（实体 ID） |
| 3 | Integer | f13 | varint（循环 i） |
| 4 | Boolean | f14 | `0801`=true（面板"是"），空=false |
| 5 | Float | f15 | **wire5 fixed32**（float 直接 4 字节） |
| 6 | String | f16 | `{f1='文本'}` |
| 12 | Vector | f22 | 3×float |
| 14 | EnumItem | f24 | varint（ENUM_VALUE） |
| 16 | LocalVariable | f26 | varint（18=循环体/19=当前循环值） |
| 8 | — | f18 | varint |
| 11 | — | f21 | 待解 |
| 18 | VariableSnapshot | f28 | varint |
| 21 | — | f31 | 待解 |

- **Vector 值**解码为 `(x, y, z)`（缺省分量补 0）
- **EnumItem 常用值**：`1100`=完全跟随 `1101`=跟随位置 `1102`=跟随旋转；`1200`=相对 `1201`=世界（668 跟随设备的坐标系/跟随类型）

- 参数序号从 0 开始，**序号 0 的 f1 字段省略不编码**
- 整数变量在帧内编码为 float（类型5）；循环迭代变量是 Integer（类型3）
- 变量初始值**不在**日志里（只记录执行帧）
- **负整数双显示坑（2026-08-27 2931 实锤）**：同一负值在日志不同字段显示不同——`Integer` 字段显示 uint64
  无符号（如 -2 = `18446744073709551614`），`List` 元素字段显示 uint8（如 -2 = `254`）。**解析脚本必须用
  BigInt 处理**：`if (v > 9223372036854775807n) signed = Number(v - 18446744073709551616n)`；`Number()`
  直接转 uint64 会丢精度（`18446744073709551614 → 0`）导致误判为 0/moveId 丢失。切勿把 List 里的
  254/255/253 当独立值——它们是 -2/-1/-3 的 uint8 显示。
  - **awk 同样丢精度（2026-09-02 3093 二次踩中，升为定则）**：awk 的 `v+0` 对 uint64 同样丢精度
    （`18446744073709551615+0-18446744073709551616 → 0`，把 -1 算成 0）。**负整数解析一律
    python BigInt，禁 awk/JS Number 数值运算**——技能警告读过不等于写命令时自查过，写提取
    命令前默念本条。
- **「Integer 空 vs 0」显示语义未闭合（2026-09-02 3093 观察，O-2026-09-04-02）**：`Get OUT0:Integer=`（空）
  可能是**有效值 0**（实证：p=0 的表项读出显示空，离线源码对照确认非空值）；`Set IN2:Integer=`（空）
  写入后 DTC int→str 显示 "0"。与下文 OUT3/OUT4 判读门「空 ≠ 0」三种表现并存、上下文相关——
  **判读时不要单凭空/0 显示定性，必须与源码表值/期望值离线对照**。

### 操作码（ENUM_VALUE）
| 值 | 含义 | 值 | 含义 |
|---|---|---|---|
| 100-104 | == < <= > >= | 300-308 | + - * / % ^ max min log |
| 200-203 | AND OR XOR NOT | 802/806/808 | IntToStr / BoolToStr / FltToStr |

### 节点 ID ↔ 日志特征（node_pin_records.ts）
| 节点 | ID | 日志特征 |
|---|---|---|
| When Entity Is Created | 71 | 单帧；OUT0=Entity=2、OUT1=GUID=实体ID |
| Print String | 1 | 单帧；IN0=String |
| Double Branch（if） | 2 | 单帧；IN0=Boolean（true=真分支） |
| Finite Loop | 5 | 0d 系列多帧（见下） |
| Get Node Graph Variable | 337 | 两级帧 `{N.04子,N.03主}`；IN0=Entity上下文 IN1=变量名 |
| Set Node Graph Variable | 323 | 两级帧；IN0=Entity IN1=变量名 IN2=值 IN3=Boolean=1 IN4=Boolean=''（是否触发事件=否） |
| Addition | 200 | 单帧；IN0+IN1+IN2=EnumItem 300 → OUT |
| Data Type Conversion | 180 | 单帧；IN0=值+IN1=EnumItem 806/808 → OUT=String |

### 两级帧与负载
- 帧 ID = `{主帧号,子记录号}` 字节对；get/set = `{N.04子}` 先 + `{N.03主}` 后；print/str/add/事件/分支 = 单级
- **帧主帧号 = 图内节点序号**（对 GIL 图索引逐号对应）；**复合内帧（两字节 head）= impl 图节点序号**（`复合:名称 > 节点名` 自动标注）
- **f6 = "计算的负载"**：get/set 面板负载 = 04+03 两帧 f6 之和；循环面板负载 = 0d 全部帧 f6 之和（不含循环体内节点帧）

### finite_loop 帧模式（for i=0;i<3 → 起始0 终点2，比较 <=）
```
每轮: 0d03(进循环体) → [0d12/0d11 仅首轮] → 0d04(读当前值) → 0d05(值传递) → 0d09(NOT) → 0d08(i<=终点) → 0d0a(AND) → 0d0d(判断true继续/false跳出) → 循环体节点(0e print等)
迭代: 0d04(读值) → 0d07(i+1, 300) → 0d0c(写回当前值) → 0d04(再读)
跳出: 比较 false → 走循环完成分支（如 0f print done）
```

### 2026-08-13/14 魔方 P4 新增实证（节点级）

- **循环内执行**：finite_loop 循环体帧 head 复用（每轮相同 head），可配合 --rec 按轮核对 8 块迭代。
- **Query Dictionary Value by Key（1158）**：IN0=字典 raw（Get Node Graph Variable 输出 27 型），IN1=key，OUT0=值。**字典未填充时 OUT0 显示 `13=0.0`（空/默认值）**——排障时先看 OUT0 类型码 13。
- **Get Corresponding Value From List（128）**：**下标 0-based**——IN1=1 取第 2 个元素；越界返回空实体（Entity= 空）。1..N 遍历习惯会导致最后一块空（P4 实证）。
- **罗德里格斯链（旋转轴转换）**：3 段 zoom/subtraction/cross 组合；核对关键中间值（v·c、u×v·s、u·(u·v)）。
- **rotation 输出（Get Entity Location and Rotation 的 OUT1）**：欧拉角（YXZ 内旋）；**组合旋转后可用矩阵反推验证轴语义**（2026-08-13 实证：匀速旋转 axis 为局部轴，M_new = M·R_local）。
- **复合 head 前缀 = 调用栈（2026-08-14 #12 实证）**：head=320702 读作「宿主节点 0x32(50)=turn_block 调用 → impl 节点 7=velocity 复合 → velocity impl 节点 2」。turn_block 内 impl 序号：3202 doubleBranch / 3203 spin_block / 3204 store / 3205 运动器(84) / 3206 turn_check / 3207 velocity。用 grep -o "head=32[0-9a-f][0-9a-f]" | sort | uniq -c 即可得到复合内各节点执行计数——**链尾普通 exec 节点计数为 0 即断链信号**。
- **复合内 exec 链断链诊断（2026-08-14 #12 闭环）**
- **capture 路由缺失诊断（2026-08-14 #17 闭环）**：现象 = 编辑器复合参数显示 NaN/0（如 orbit_point 的
  c/s）+ 游戏加载失败（节点参数类型错误）。根因 = 复合输入（capture）传给子复合调用参数时，
  capture 占位值 toIRLiteral 返回 null → 序列化丢 capture 标记 → 参数丢失。
  检查链：① IR 子复合调用参数是否带 capture: true（而非 null 占位）② GIA compositePins 是否有
  outer InParam → 子复合调用 InParam 路由 ③ 调用点（子复合）capture 参数物理 pin 不落盘（编辑器规则）。
  修复后判据：日志 turn_check getList IN1 有值（0/1）、velocity 链数值正确。
  方法论教训：规则未闭合前不要在生产代码里猜语义——先让用户在编辑器做最小差分（10 秒）学真实 wire。
：现象 = 复合内全部节点有帧但链尾普通节点（如运动器）零帧 → done outflow 不触发 → 宿主链零帧 → 锁/后续逻辑不响应。根因两段：① core.ts connect 对 composite call 返回对象（仅 __markerNodeId 无 id）用 sourceRef.id → IR implEdges 源 "undefined" → materialize 静默丢边；② 即使 IR 边正确，普通 exec 节点缺物理 InFlow pin。修复后日志判据：链尾节点出现帧（m1 head=3205 4 帧）+ 宿主链恢复（head=34/36/3a/3f 等）+ 定时器写入 __gsts_timeout_N_index。

### 2026-08-14 复合定时器链新增实证（#19/#20 闭环）

- **事件回调中 capture 惰性重求值（#19）**：现象 = 定时器触发帧存在（When Timer → 分发帧）
  但后续动作零帧。根因 = 复合输入 capture 在**事件回调（延迟执行路径）**中不是调用时快照，
  引擎沿数据链追回宿主数据源（2690 rec7：注册时 i=1→DTC OUT="1"，触发时重求值=0→"0"，
  Equal(timerName,"0") 失败）。检查链：① 回调里是否用了 capture 派生值做匹配
  ② 帧序列是否出现"主图 Finite Loop 帧混入事件回调"（追源证据）
  ③ 事件载荷字段（timerName/timerSequenceId/eventSourceEntity）是否可用。
  修复判据：回调改用事件载荷 + 字面量（case 内 i 字面量），触发后动作帧出现。
- **impl 内部 exec 边 → 复合调用零内部帧（#20）**：现象 = 事件触发 → MB 匹配 → 复合调用帧
  出现，但被调复合 impl 零帧。根因 = 复合调用节点缺物理 InFlow pin（buildCompositeCallPins
  只生成显式声明的 flow pin；impl 内部 exec 边目标的 InFlow 不在 boundaryPins 收集范围）。
  检查链：① read 复合 impl 图（gil-node-graph-reading）核对 MB 分支 → 子复合调用边是否
  存在 ② 被调复合接口 inflows 是否非空（**混合复合被误判为纯事件复合 → inflows=[] →
  注入器裁剪调用点引脚 → 分支边丢失，#20c**）。
  修复判据：读图自检执行流条数 = MB 分支数 + 后续链数（dispatch 应为 5 条），
  被调复合 inflows 非空。

