# server-v14 —— 方块大战 v14 服务端（单房单场）

> 地图保留结算图，另挂大厅 A、转发 B 和时钟 C。当前源码编译出 A/B/C 各 897、348、617 个根节点。C 与[按每次进场计时的结算图](tools/early-exit/README.md)一同使用，个人满足时间后才写胜利。
> **部署时保留扩展**。v10.16 的 B 含[个人存档](tools/guide-archive/README.md)共 397 个节点。v10.17 扩展存档位宽，另加音乐分支，四首示例共 430 个节点。必须与同版 Lua、结算图、C 配套核验。基础图 348 节点不能直接覆盖。
> 当前部署和备份见[交接首节](../docs/HANDOFF-multiplayer-20261205.md)，基础图与存档扩展的复核方法见 [INJECT.md](INJECT.md)。另见[客户端线协议](../docs/room-wire-v14.md)和[减负复盘](../docs/perf-v691.md)。

## 1 文件与职责

| 文件 | 作用 |
|---|---|
| gsts.config.ts | 编译三张业务图，不生成或替换原结算图 `1073741825` |
| src/graph.ts | **A = _GSTS_lobby / 1073741827**：房间指令、邀请三槽和 TTL、PICK、START 排序分队、准备、重开/回厅、END 上报 |
| src/run.ts | **B = _GSTS_run / 1073741826** 读取同一实体上的 12 个路由字段，按 ord 最终座次推导队伍和角色，处理比赛和社交转发、教学 38、昵称请求 39 |
| src/tick.ts | **C = _GSTS_room_tick / 1073741828**：启动 boot 和秒时钟，回收离线玩家、处理超时与阶段推进、计票、快照和出箱广播 |
| src/shared/fields.ts | A/C 的 42 个 `tr14_` 整数，注册在共同的关卡实体 `1094713345`，不作两份镜像。A 只在同名计时器事件中处理私有状态 |
| src/shared/room.ts | 常量、位工具、PICK 写图、arrangePlayers、ord 压缩、邀请槽、桥写入 |
| tools/check-budget.mjs、tools/verify-graph.mjs | 语法、根节点预算、广播完成口、跨图读写和协议断言 |
| tools/room-ir.test.mjs | 直接解释编译 IR，按事件隔离局部变量。不是游戏引擎 |
| tools/prepare-room.mjs、tools/verify-map.mjs | 在隔离副本建图、注册和挂载；只读比对 Save/Temp、IR、GIA 和注入后的图 |
| tools/room-model.test.mjs | **85** 项白盒回归（含预约单机跨过本局、不抢本局/下一局身份） |

## 2 选队、选职责与出箱

- **PICK 不再忽略偏好**：47 PICK 写三张 2bit/玩家 图 modeLo/Hi（票：0 无/1 合作/2 对抗）、teamLo/Hi（0 自动/1 队1/2 队2）、roleLo/Hi（0 自动/1 行动手/2 旋转手）。
- **START 时服务端排序**（arrangePlayers，写 ordLo/ordHi，8 槽×5bit）：
  - 分队：合作全队1；对抗队1=floor(n/2)（n<2 取 n）；teamPref=1 先填队1（满→队2）、teamPref=2 先填队2（满→队1）、auto 补剩余（先队1后队2）；同优先级按玩家号升序（与 room arrangePlayers 非溢出场景一致；溢出/并列以玩家号升序 tie-break）。
  - 队内：相对位 r=0,2,..=行动手（rolePref=1 优先）、r=1,3,..=旋转手（rolePref=2 优先）、奇数尾/1v1=全控；候选优先级 hitPref > auto > 其他偏好；auto 补剩余。
  - **ord 是唯一权威座次**：快照 61 players、兼容桥、B 的 team1/角色、教学 38 全部按 ord；不再假设玩家号升序。
- **掉线/离场不变位**：只移除本人并压缩 ord（保留其余人相对座次），不重排、不重选；队伍/职责按压缩后的 ord 与当前 n 重新推导（与客户端 assignments 同源，保证显示与过滤一致）。
- **RESTART** 不重新排序：保留原 ord，pendingJoin/nextRound 按 pid 升序追加尾部。
- **教学 38 全归 B 图**。单机需命中 soloMask 且 a=1。多人需在 SETTLE、timeout=0、c==round，且发送者在 ord 内，角色匹配 a（1 全控、2 行动、4 旋转）。图仍尝试查询或写入成就 7/8/9。现役地图只保留 2–6，不能靠该分支确认进度已保存，也不要补建旧成就。
- **三类独立出箱槽**：66 REJECT 用单个 pid，64 INVITE、65 INVITE_END 用收件人掩码，零表示无待发消息。每位玩家先收 60–63，再按 66/64/65 顺序处理定向包。所有玩家迭代完成后才清三个目标、更新在线基线并写桥；空房也走完成口。同类同拍仍可能后写覆盖前写，不是可靠队列。
- **3 邀请槽**（4→3 省节点）：id 1..15 客户端生成；槽满/冲突/无目标 → 66 REJECT(45,10)。**请 room 知悉并发上限=3**（单条邀请多目标仍同一记录，不受影响）。
- **B 标记过滤按 ord**：team1=ord 前 n1 项；53 MARK（e==round）→69 仅同队参赛者（排除 sender/观战/对手）；54→70 全体其他在线；40→68；30/31→仅 host；32/33/36/20→参赛+观战；SETTLE 后除 20 外不路由。

## 3 线协议（tetris_mp_msg 10 int；与 room WIRE.md 一致）

基础图使用 C→S 38–52、58、59，S→C 60–68（64/65/66 独立出箱，67 不发），比赛 30–36 与上报 20，社交 53/54→69/70。存档扩展另用 55 读取、56 写入、71 回执。
- 39 请求在线名单。B 检查请求者编号在 1–16 且在场，再逐个读取在场实体的编号和昵称，通过独立信号 `tetris_lobby_name(pid, nickname)` 仅回复请求者。
- 45 INVITE：a=scope(0全房/1指定/2上局/3观战) b=target c=matchId d=kind e=inviteId(1..15)；scope0=创建时在线非发起者；scope2=lastTeamMask∩online−发起者；scope3=观战者−发起者；scope1=指定在线者。
- 46 INVITE_RESP：a=id b=0拒绝/1现在/2本局后/3发起方取消；逐人应答：只从待回应 mask 移除 responder；记录保留到待回应=0/取消/20s 过期；65 定向：b=0/1/2→inviter|responder（c=responder，g=1 清零），b=3→剩余待回应者（c=inviter，g=1）；过期不发 65（本地 TTL；过期后应答→66 REJECT(46,7)）。
- 快照 60-63 位布局不变（见 room core_room）：META.b 含 matchId/round/stage/mode/host/left/timeout；PLAYERS.b/c 为 ord 顺序；AUX.e=myGuideMask（成就 7/8/9）。
- 50 RESTART 仅 SETTLE 全员；51 BACK 在 PLAY/RUN/SETTLE 过半（agree*2>n）→ next tick 解散；RUN 中 host 离开→SETTLE timeout=2、剩余<2→timeout=3；PLAY 剩<2 或无人→解散；PLAY 60s 超时→回厅 timeout=1。
- 64/65/66 等下一拍发送，计划频率为 1 Hz。68 NAME 由 B 即时回复。67 NOTICE 不发。实际延迟要看日志。

## 4 兼容桥（A/C 保留写入；客户端仍用 _me 识别自己）

- tetris_lobby_state = matchId[0,5) round[5,10) stage[10,13) mode[13,14) host[14,19) timeout[19,21) soloMask[0..9]@21..30
- tetris_lobby_seats = ordLo[0..29]（槽 0..5 各 5bit） | solo 位 pid11 @30
- tetris_lobby_seats_hi = ordHi[0..9]（槽 6..7 各 5bit） | specMask[10..25] | solo 位 pid12..16 @26..30
- tetris_lobby_me = 该玩家真实玩家号（getPlayerIdByPlayerGuid，保持 v6.42 语义）
- B 直接读 partMask、nPlayers；仅标记或多人教学验收按需扫一次 ord。n1=合作→n / 对抗→floor(n/2)（n<2 取 n）；team1=ord 前 n1 项；角色按 ord 索引与 n1/m 推导。
- A 收到 58 不重写全员变量；59 只有上拍在线掩码还没有该玩家时才补桥，保证首拍前能读到自己的身份。C 每拍仍全员写桥。

## 5 预算与限制

用户实测旧大厅 **3054/3000**；它只有 1403 个根节点，CLI 外推为 2975。不能用这两个数字判断能否试玩。当前每张业务图设 ≤900 根节点和 ≤100 个图变量的本地防回退线；游戏展开数、负载、时钟广播和多人行为仍需真实重载及新日志确认。START 使用前一拍的模式票数。

排查“空赋值”时先看值引脚是否接线，再看字面量。零是合法值；启动清存档状态、循环内每次重置不能当死写删除。局部常量初值只在事件入口折入 Get；B 先生成收件人，再按包类型选择字段，比赛包和 END 共用一处原样打包。
