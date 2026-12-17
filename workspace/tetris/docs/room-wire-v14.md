# v14 房间线协议与开发者索引

> 状态：当前实现索引（含 2026-12-15 四图服务端源码）；真机行为未验收
> 来源：`lua/tetris/{core_room,scr_room,scr_session,core_arena_wire,scr_arena}.lua`、`server-v14/src/{graph,tick,run}.ts` 与共享常量/字段、模拟回放；不是游戏内行为证据
> 最近校验：2026-12-18
> 适用范围：地图 1073741834、单房单场、`tetris_mp_msg` 的 v14 房间协议；`server-v14` 已写回不等同真机通过

## v9 元素对战扩展

同版客户端共用 v14 的消息类型与四图。房主推进棋盘、生命、技能和时停。观战与玩家镜像只插值特效，不在本地扣血。以下更改覆盖后文的历史位宽与时间。

- 4 分钟为 2400 个十分秒。FULL 和 CLOCK 共用时间字，低 22 位仍为两个 11 位字段，22、23 位分别补剩余时间和上限的最高位。0 代表死斗。结束原因 5 代表生命耗尽。
- 房主开局前用 54 → 70 的标签 693 广播设置。预览字低 5 位场次，5–9 位轮次，10 位死斗，11–25 位修订，26–28 位目标减一。只接纳本局本轮房主递增的修订。目标按生命、消行、控制、伤害、治疗编号 1–5。进入游戏后以子包 13 为准。
- [元素编解码](../lua/tetris/core_element_wire.lua) 复用 32 的 c 低四位和已有全量重同步。所有端须重进同一版。9–13 都在房主产生，镜像只推动画和读数，不重复结算伤害、蔓延或填洞。
- 子包 9 的 d、e 各用低 12 位存生命、7 位存护盾、3 位存盾属性、8 位存超导剩余十分秒。g 低 5 位为草球归属，从第 5、12 位各用 7 位存两盘冻结。0 正常，1–50 是冻结余下的十分秒，51–100 减 50 是再冻减免余下的十分秒。g 的 19–29 位和 c 的第 20 位合成两盘共同生命上限，c 低位的时停、施放者及 f 的种子余数沿用旧含义。冻结状态按阶段变化发包。
- 子包 10 每包 d–g 至多 4 条。每条低 9 位放零起点列和行，接 3 位元素、3 位形态、12 位余下的十分秒。形态 0 常规、1 激化、2 扩散浅印、3 冰晶、4 草原核、5 燃烧。余时 0 精确删除一个槽，仍携带元素和形态。按坐标加元素或产物去重，同格的水雷不覆盖彼此。普通和浅印共用该元素槽。房主存真实量和下一跳，镜像只需时间及形态。按到期时刻判脏。
- 子包 11 每包至多 4 个短效果。反应图标自位 16 存相对 103016 的 5 位偏移，31 表示 103015。21–22 位存同图标分支，23 位归属，24 位后续反应，25–29 位存充能、倍率类型、冻结秒数或飞块数。数值效果低 7 位为类型、阵营与元素，随后 15 位为实际数值，7 位为消耗盾量。飞行事件 25 位标同盘，26–27 位在类型 7 表示飞石、导电、传火、补洞，在类型 1 表示普通或三路草弹。飞石的 28–29 位区分轨迹，类型 1 的第 28 位标记特殊草弹。
- 子包 12 传最多五个追踪目标。子包 13 的 c 第 4–6 位是目标，7–17、18–28 位为消行数。d、e 为两队有效伤害，f、g 各含低 15 位有效治疗与高 15 位实际控制十分秒。开局、实值或冻结阶段变化、终局和 FULL 发送，持续控制期间不逐帧发包。
- END 和 SETTLE 的 c 由低到高为 2 位胜者、3 位原因、2 位棋盘、两队各 10 位生命低位及第 27 位生命标志。任一队超过 1,023 血时，置第 28 位，用原时间字的 26–27、28–29 位分别补生命高位，时间字在 END 是 d，在 SETTLE 是 g。两个末包都可以独立恢复到 4,095。赛后五项以房主的统计和最终生命为准。
- PIECE 的第五格编码保留两个方格同占盒内第一格的非法值。原四格用形状和旋转重建，额外的盒内偏移各 3 位。棋盘固定的污染格用灰色槽 8。所有游戏字仍在 30 位内。
- 复测 `lua53 tests-lua/element_wire_test.lua` 检查满宽、丢包恢复、中途观战、时停、追踪与结算。它只执行客户端的真实收发入口。四图和实际设备另验。

**先分清两个数**：房间看 `members`，参赛看 `players`。实机 3740 里同版 60 的 `c=262144` 是两名成员、无人参赛；62 的 `b=641=1+5×128` 是 P1、P5。`players=` 空不代表没人。复跑见[工具索引](REUSE.md)，部署状态见[交接首节](HANDOFF-multiplayer-20261205.md)。

## 1. 先看哪里

| 层 | 入口 | 职责 |
|---|---|---|
| 线格式/纯逻辑 | [core_room.lua](../lua/tetris/core_room.lua) | `M.WIRE`、40–68 编解码、60–63 位布局、`assignments`、`arrangePlayers`、`buildMatch` |
| 房间控制器 | [scr_room.lua](../lua/tetris/scr_room.lua) | 收四包、原子应用、ACK/RESYNC、邀请、投票、HELLO 节流；`poll/send/selfNo/now` 注入，不碰 `game.*` |
| 会话/路由 | [scr_session.lua](../lua/tetris/scr_session.lua) | `tick()` 推进会话，`onPacket()` 分流，PLAY 教学/准备闸与 RUN 比赛屏切换 |
| 纯描述视图 | [view_room.lua](../lua/tetris/view_room.lua) | `V.screen(model, opts)`；热区字符串与 `scr_room.activate(id)` 共用 ID |
| 服务端 A | [graph.ts](../server-v14/src/graph.ts) | 大厅 `_GSTS_lobby` / 1073741827：41–52、20 END 上报、邀请三槽与 TTL |
| 服务端 C | `server-v14/src/tick.ts`（本机四图工作树） | `_GSTS_room_tick` / 1073741828：唯一 boot/1Hz 时钟；回收离线、阶段推进、60–63 与 64–66 出箱 |
| 服务端 B | [run.ts](../server-v14/src/run.ts) | `_GSTS_run` / 1073741826：候选只读关卡实体上的 12 个路由字段；40→68、53/54→69/70、30–36/20 路由、38 成就验收 |
| 共享状态 | [room.ts](../server-v14/src/shared/room.ts)、同目录 `fields.ts`（本机四图工作树） | kind/常量、`arrangePlayers`、邀请槽、桥写入、42 个 `tr14_` 共享整数 |
| 服务端说明 | [README.md](../server-v14/README.md)、[INJECT.md](../server-v14/INJECT.md) | 当前四图范围、部署/回读边界与限制；优先级低于源码 |

四图 = A 大厅 + B 转发 + C 时钟 + 原结算图 `1073741825`。本页服务端依据是 12-15 本机四图工作树，**不是仅检出客户端提交就能构建的发布包**；若缺 C 或 `fields.ts`，不可退回双图推断现役。A/C 共用关卡实体上的 42 个 `tr14_` 整数。已部署旧版 B 从玩家桥还原状态；[减负候选](perf-v691.md)改为直接读同实体字段，保留兼容桥写入。v14 客户端从 60–63 取名单；**自己的身份仍由 [main.lua](../lua/main.lua) 的 `FN.lobbySelf()` 优先读 `tetris_lobby_me`，再回退 `seatSelf()`**。桥布局见 `writeBridge`：`state` 含 matchId[0,5)、round[5,10)、stage[10,13)、mode[13,14)、host[14,19)、timeout[19,21)、soloMask 低 10 位[21,31)；`seats` 存 ord 槽 0–5，`seats_hi` 存 ord 槽 6–7 + specMask + solo 高位。

## 2. 传输与身份（最容易混）

- 传输仍是 `tetris_mp_msg` 10 个 31 位无符号整数：`from, seq, kind, a, b, c, d, e, f, g`（0..0x7FFFFFFF）。房间动作 `scr_room.send` 自动填 `from=自己、seq 递增`；快照由 C 发 `from=0, seq=0`。
- **成员（member）**：62 快照中的在线玩家项，最多 16 项；`activity` 2 bit：0 在房间、1 单机、2 当前参赛、3 观战。离线者不在 62；房间人数不是参赛人数。
- **参赛者（participant）**：61 中的有序 `players`（`ord`，最多 8，非零、无空洞），是投票、READY/START/RESTART/BACK 的唯一资格集合。`players` 顺序即权威座次，不是玩家号升序的隐含假设。
- **观战者（spectator）**：`specMask` / `activity=3`，可同时在 `pendingJoinMask` 等下一局；不在 `players`，不参与准备/重开/回厅表决。`JOIN` b=1 进入观战；b=0 在 VOTE 加入参赛，在 PLAY/RUN/SETTLE 转观战并记 `pendingJoinMask`。接受邀请、单机预约同理。
- **单机成员**：`activity=1`，可收非阻挡邀请；选择“本局后加入”只写 `pendingJoinMask`，不抢当前局。`START` 并入 `pendingJoinMask`，`RESTART` 再并入 `nextRoundMask`（均按 pid 升序追加到 ord，最多 8）。
- 单场不变式：任一时刻至多一场；42 OPEN 在已有场时回 66 `REJECT(42,1)`，不改当前局。旧轮次靠动作里的 `round` 和快照 `round` 隔离。
- 分组：`stage` 0 无 /1 VOTE /2 PLAY /3 RUN /4 SETTLE；`mode` 0 合作 /1 对抗。合作全在队 1；对抗队 1 为 ord 前 `floor(n/2)` 项（n<2 取 n）。队内每 2 人一组，相对奇数位=行动手、偶数位=旋转手；奇数尾/1v1 为单人全控。离场只压缩 ord，不重排剩余人。

## 3. 快照 60–63：位布局

C 按设计每秒一拍，每拍给每个在线玩家发 60/61/62/63，四包同 `a=version`（`version = version % 255 + 1`，1..255）；没有对局也递增。客户端按版本集齐四包才整体应用。距上次应用不足 5 秒时，环距 `(新版本-旧版本)%255` 必须在 1..127；重复、乱序补齐的旧版本不会改画面或回 ACK。断流满 5 秒允许重新建立版本基线。**同一场、同一轮、同一阶段**的准备截止时间只许提前，不因重复读到 56 而从 55 回跳；新轮另起时钟。真机日志的同秒簇不等于稳定 1Hz，不能由此承诺延迟上限。

### 60 META：`a=version`

`b = meta`：

| 位 | 宽 | 字段 | 值 |
|---|---:|---|---|
| 0..4 | 5 | matchId | 0 无场；1..31（回绕避开 0） |
| 5..9 | 5 | round | VOTE 新场=1；RESTART +1，1..31 回绕避开 0 |
| 10..12 | 3 | stage | 0 NONE /1 VOTE /2 PLAY /3 RUN /4 SETTLE |
| 13 | 1 | mode | 0 合作 /1 对抗 |
| 14..18 | 5 | host | 玩家号 0..16 |
| 19..24 | 6 | left | 秒；PLAY 上限 60；其他阶段按 0/保留语义 |
| 25..26 | 2 | timeout | 0 无 /1 PLAY 超时回厅 /2 房主离开中止 /3 人数不足中止；bit27 未用 |

`c = counts`：coopVotes[0,4)、pvpVotes[4,8)、nPlayers[8,12)、nSpectators[12,17)、nMembers[17,22)、pendingJoinCount[22,26)。投票每项 0..8，快照只是派生计数，动作仍以服务端处理为准。

`d=readyMask`、`e=restartMask`、`f=backMask`、`g=nextRoundMask`，各 16 位位图，bit(pid-1)=1。readyMask 在 PLAY 准备、RUN/SETTLE 保留；restart/back 在 SETTLE 互斥；nextRound 是观战/非参赛者的下一局申请。

### 61 PLAYERS：`a=version`

`b` 存槽 0..5（每项 5 bit，低→高，共 30 bit）；`c` 存槽 6..7（每项 5 bit，低 10 位）；`d..g=0`。解码按 META 的 `nPlayers` 取前 n 项并去尾 0；每个非零值直接是 pid，顺序就是服务端排好的权威座次。**玩家号不需要连续，也不能按位图升序重建座次**。

### 62 MEMBERS：`a=version`

`b,c,d,e` 共 4×31 bit，实际用每字低 28 bit；每 4 项放进一个字，每项 7 bit = pid 低 5 位 | activity 高 2 位（entry = pid | activity<<5）。项的排列是 tick 枚举 1..16 并按在线顺序收集，等价 pid 升序；有效项数由 META 的 `nMembers` 给出（不是固定 16）。`f,g=0`。观战/单机/房间状态从 activity 判断，**不要拿 62 推导参赛队员**。

### 63 AUX：`a=version`

`b=pendingJoinMask`（16 位“本局后加入”）；`c=lastTeamMask`（16 位上局/上轮参赛者，解散时写入）；`d=flags`（bit0=stage≥PLAY，即本场已进入准备/正式阶段）；`e=myGuideMask`（按收件人不同，3 位：1 全控 /2 行动手 /4 旋转手，C 仍查询已移除的成就 7/8/9，不保证跨局持久化）；`f=g=0`。

## 4. 40 / 58 / 59 与名字、回执、重同步

- **40 HELLO（C→S）**：`a..g` 各 3 字节，按低字节优先拼成 21 字节 UTF-8 名字；`from=发送者 pid`。B 收到后立即改发 **68 NAME** 给其他在线者（`from=该 pid, seq=0, a..g` 原样），不落库、不占快照、不因阶段停止。客户端非空名字按节流发送（8s 心跳、名字变化、发现未知成员时限频请求）；缺省显示 `P<pid>`。
  **v6.90 客户端源码**：无昵称且无缓存时不发 40，仍显示 `P<pid>`；真名迟到时补发。主页房间按钮改走 `scr_session.openRoom()`，不进旧版单人预览。无需改变服务端名单协议。
- **58 ACK（C→S）**：`a=已应用的 version`。客户端每应用一个新 version 回一次 ACK（重复版本不重复 ACK）。旧图无业务分支却走全员写桥；候选 A/B 直接跳过。ACK 不清 64/65/66 待发槽，不是载入闸，也不是可靠送达确认。
- **59 RESYNC_REQ（C→S）**：`a=0`。客户端超过 1.5s 未应用新快照才发，且两次发送至少隔 2s（另有限流/启动路径）。候选仅当发送者尚不在上拍在线掩码时补写玩家身份桥；不单播快照，不清出箱，仍等 C 下一个 1Hz tick 重发完整 60–63。缺四包之一时客户端不会用残包更新状态。

## 5. 其他事件契约

### 64 / 65 / 66（C 的定向出箱，下一拍发送）

- **64 INVITE**：`from=发起者, seq=0, a=inviteId(1..15), b=发起者 pid, c=invite kind(0 本场/1 上局/2 观战), d=matchId, e=ttl=20, f=scope(0 全房/1 指定/2 上局队友/3 观战者), g=scope==1 ? targetPid : 0`。`45` 由客户端生成 `e=inviteId`，A 三并发槽（id 冲突/槽满/无目标 → `66 REJECT(45,10)`），单条多目标共用一 id/一记录。scope0 是创建时所有在线非发起者，可能包含已在场玩家，由客户端忽略指向本场的邀请。
- **65 INVITE_END**：`from=0, a=inviteId, b=1 拒绝/2 接受/3 取消, c=byPid, g=1 表示该收件人的待回应清零/记录清空`。逐人应答只从 `invTgt` 去掉 responder；`b=1/2` 只发 `inviter | responder`，其他目标保留自己的邀请；`b=3` 只发剩余待回应者。过期清槽但**不发 65**，客户端按 `64.e` 本地过期；过期后应答回 `66 REJECT(46,7)`。`b=0/4` 是旧草案残余，当前服务端不发。
- **66 REJECT**：`from=0, seq=0, a=被拒 kind, b=reason, c=matchId, d=0`。主要 reason：1 SECOND_MATCH、2 NO_MATCH、3 BAD_STAGE、4 NOT_HOST、5 FULL、6 NOT_JOINABLE、7 INVITE_NOT_FOUND、8 INVITE_EXPIRED、9 NO_TARGET、10 NOT_ALLOWED、11 PLAYERS_MIN。当前邀请过期槽为 7（不是 8）。
- 64/65/66 是三类独立槽，同拍互不覆盖；同类同拍仍可能后写覆盖前写，属于 best-effort，不是队列。状态必须等 60–63 校正。
- **67 NOTICE 当前不发**。客户端保留旧解码分支兼容，但提示改由快照迁移（回厅/重开/进入 PLAY）、`timeout`、65、66 推导；不要再依赖 67。

### 53 / 54 → 69 / 70（B 图）

- **v6.94 分工提醒**：53 仅在 RUN 复用无效列 `b=0`，`a=盘、c=动作（1–7 左、右、软降、直落、旋转、暂存、技能）、d=场号×32+轮次、e=轮次`。69 保留 `a=发送人、b=盘、c=0、d=动作、e=场轮戳`。服务端只过滤到同队，客户端还要校验同组、搭档、盘、当前职责和场轮；发送间隔 1.2s，接收间隔 0.8s。不送入落点或实际输入，不额外发 54。双方需同版。
- **v6.94 表决**：用完整 60–63 的两种赞成掩码推导请求，无新增包。首次可见的赞成者署名（同拍多人无法还原点击顺序），进度刷新不重复响铃。确认沿用 50/51 目标 1；稍后只收起本地卡，不投反对票。阶段/轮次切换、撤票、投过票、离场都要重新校验。
- C→S **53 MARK**：`a=board, b=col, c=row, d=group, e=round`。仅 PLAY/RUN 且是参赛者、`e==round` 时路由；只发给**同队其他参赛者**（不含自己、观战、对手）。B 输出 **69**：`a=原发送者, b=board, c=col, d=row, e=group, f=g=0`。
- C→S **54 EMOTE**：B 输出 **70** 给除发送者外的所有在线者；`a=原发送者, b=原 a, c=原 b, d..g=0`。当前实现不按阶段或队伍限制 54 的转发。
- **v6.93 时长预览**：房主切换后用 54 的 `a=693` 区分普通表情，`b=场号 | 轮次<<5 | 无尽位<<10 | 修订号<<11`。房间层只接收 70 中 `b=693`、`from=a=本场房主`、场轮一致且修订号递增的 VOTE/PLAY 预览；换场或更换房主恢复限时。切换后在阶段/人数变化及每 4 秒快照时补发，RUN 停止。其余 69/70 仍归比赛层。服务端只转发，预览不决定胜负。

### 30–36 / 20 / 38（比赛与引导）

- **v6.93 无尽**：以主机 FULL/CLOCK 的 `limit=0` 为准，未收到完整状态前不把空时钟当无尽。GROUP 保留原低位，`f[18..24]`、`f[25..29]` 分别为分数、行数高位；36 的 `g[20..24]`、`g[25..29]` 为两队行数高位。20/36 的比分和十分秒耗时、RESULT 耗时使用独立 30 位字，不再共用倒计时 11 位上限。所有端须用同版。

- **v6.92 两端要一起更新**。PIECE 和 GHOST 的 `c[9..16]` 按原槽各 2 位记录左墙偏移；解码横坐标是旧字段的 `x-偏移`，并按还原后的锚点判变化。竖 I 的包围盒可到 −1，格子仍在第 1 列。PIECE 不满四项、各投影和活动块同 x 且 y 在 1..31 时可置 `c[17]`，在 `g` 按原槽各 5 位捎带 y（0 无投影）；活动块自身仍按掩码紧排。其他情况单独发 GHOST。不能依靠旧客户端理解新增位。
- **行与全量同步**：普通 ROW 用 22 位分片；FULL 的 ROWX（子型 8）按列号从低到高，将每格 4 位拆入 `d..g` 四个 30 位字，每包至多 `floor(120/(4×列数))` 行。不要把整行塞进 32 位整数。33 先建临时盘，保留上一次完整画面；仅在序号连续、收到 SYNC_DONE 时替换。结束标志重复一次且同序号，缺口则丢临时盘重请。全量默认每拍最多 3 包，正常增量不加令牌桶；开局首请后宽限 5 秒，静默 7 秒、全量跨度 12 秒兜底。5 秒成簇只是回放工况，不是网络保证。
- **跨阶段**：准备末段同场同轮同主机的早到状态可先缓存；正常结算同轮允许收尾。主机先发 36 再报 20，镜像收到 20 在先也只结算一次，不把中止或旧轮的包当新比赛。
- 本地多人表现候选仅复用已有状态包空位：`GROUP.g[20..22]` 是第二预览，低 20 位保留两名玩家的 PID 且只有低位参与该字判脏。`ROW.c[12..15]` 按本盘 slot 1–4 标记锁定前后 **PIECE 字完全相同** 的情况；低 12 位行头和 d–g 行数据不变。旧端按掩码忽略高位，旧包高位为零。只在本就要发的行包上附带，不为特效另发或推迟包，也不重试；全量重建、丢包时不保证补放。普通锁定立即按原有姿态推算，不等待行包。镜像受阻预检只供本地反馈，不改变发给主机的输入和主机裁决。
- 比赛 kind 30/31 只在 RUN 且 matchId/round 匹配时路由给 host（30 限参赛者，31 允许观战者）；32/33/36 仅 host 发给参赛者+观战者（排除 host）；20 END 只认 host 且当前 matchId/round。A 仅首次 RUN→SETTLE 接收 20；B 在 RUN 或 SETTLE 转发 20 给其他参赛者+观战者。20 字段原样转发：`a=matchId,b=round,c=winner|reason<<2|board<<5,d=reason,e=score1,f=score2,g=at10`。
- 38 GUIDE_DONE 归 B：单机（soloMask 命中且 `a=1`）尝试记成就 7；多人必须 SETTLE、`timeout=0`、仍在参赛 ord、`c==round` 且按 ord 推导的角色 `a` 匹配（1 全控/2 行动/4 旋转）才尝试记 7/8/9。RUN/PLAY 或旧轮次忽略。38 不中继。**这是图的请求，不代表地图有这些成就。**

### 关键动作速查

| kind | 字段要点 | 服务端判据 |
|---|---|---|
| 41 ACTIVITY | a=0 房间 /1 单机 | 只改 soloMask；已在参赛/观战者不会被标单机 |
| 42 OPEN | a=mode 0/1 | 已有场 → REJECT(42,1)，不改状态；成功建 VOTE 场，host=发起者 |
| 43 JOIN | a=matchId(0=当前), b=0 参赛/1 观战 | VOTE 的 b=0 才入 ord；其他阶段 b=0 → 观战+pendingJoin |
| 44 LEAVE | a=matchId(0=当前) | 只登记 leaveMask，下一拍离场；退出房间回主页（含个人结算退出）等快照确认再解锁单机。队员转观战先 44，确认移出后再 43 b=1；不是全队 51 |
| 45 INVITE / 46 RESP | 45 `a=scope,b=targetPid,c=matchId,d=kind,e=inviteId`；46 `a=inviteId,b=0/1/2/3,c=matchId` | 逐人应答；取消 b=3 仅发起者；邀请 20s TTL |
| 47 PICK | a=matchId,b=modeVote(0/1/2无),c=teamPref,d=rolePref,e=round | 仅 VOTE 参赛者；三者均写入，START 时 arrangePlayers |
| 48 READY | a=matchId,b=1/0,c=round | 仅 PLAY 参赛者；全员就绪立即 RUN，否则 60s 倒计时 |
| 49 START | a=matchId,b=1,c=round | 仅 VOTE host；并 pendingJoin 后人数≥2 才定 mode、排序、进 PLAY(60s)。有票时对抗严格多才选对抗，平票合作；无票沿用 OPEN。不足 2 不迁移且当前 A 图不回 REJECT(49,11) |
| 50 RESTART | a=matchId,b=1/0,c=round | 仅 SETTLE 参赛者，全员同意；round+1、追加 pendingJoin+nextRound、回 PLAY(60s) |
| 51 BACK | a=matchId,b=1/0,c=round | PLAY/RUN/SETTLE 参赛者；同意数×2>n 后下一拍解散回厅；清 restart，lastTeamMask=原参赛掩码 |
| 52 NEXT_ROUND | a=1/0,b=matchId(0/当前),c=round | 非参赛者且当前轮可登记；下一轮 RESTART 并入 |

## 6. 源码与测试指路

- 在线名单不等于加入房间。会话独立维护打开/最小化/已加入；最小化不发 LEAVE，也不开放单机。42 打开后等快照确认自己是房主才发首次 47；所有人可预选对抗队伍和分工，合作不分两队，偏好不是锁位。VOTE 观众改参赛要看 61 的新身份，不能凭仍在观战就确认。等待期重复点击不重发。
- 客户端：`scr_session.onPacket` 先分出 70 的时长预览，再把普通 69/70 交给比赛层；其余 `>=60` 交 `scr_room.onPacket`；比赛包交给当前 activeRound 的 `net`。`syncStage` 按 matchId/round 切 PLAY/RUN/SETTLE，旧轮不串场。
- 服务端：`graph.ts` 处理 41–52、20，59 的特例见 §4；`tick.ts` 是唯一广播口并按 60/61/62/63 原子快照构造；`run.ts` 是唯一中继口。`room.ts/fields.ts` 是位布局与共享字段真源。
- 房间与协议测试：`tests-lua/room_v14_test.lua`（含模拟 server、D5 空昵称/ACK/RESYNC、D2 逐人邀请、D7 排序与三槽）、`tests-lua/arena_v14_test.lua`、`tests-lua/sync_v14_test.lua`、`tests-lua/court_v14_test.lua`、`tests-lua/session_view_test.lua`。L0 入口 `node qxqy/run-l0.mjs`，可加子串如 `room`；只跑指向性用例即可。
- 服务端回归：`server-v14/tools/room-model.test.mjs`（85 项模型边界）、`room-helpers.test.mjs`、`invite-slots.test.mjs`、`room-ir.test.mjs`（解释编译 IR，含 ACK 不清待发槽）、`verify-graph.mjs`、`verify-map.mjs`。图结构/IR 通过不等于引擎真实时钟或真机行为。
- 自动化桥接/出图：`node qxqy/v14-entry.mjs --dock` 从主页点进房间；`--multi` 从配置好的比赛状态开始，不能替代入口测试。`v14-readback.mjs` 是回读工具，`v14-achievements.mjs` 处理成就规格，不属于模拟器回放。

## 7. 与草稿/正式文档的差异（以源码为准）

- `.scratch/v14-room/WIRE.md` 前 6 节是提议稿：其中“67 NOTICE 广播”“邀请 4 槽”“RUN 阶段 LEAVE 可拒绝/离开”“BACK 仅 SETTLE 全员”等已被后续实现覆盖；读 §7–§9 和上面的索引。与当前源码仍有细小出入：`49 START` 人数不足时当前 A 图只合并 pending 并停在 VOTE，不发 §7.13 的 `REJECT(49,11)`；`45` 空目标也走 `REJECT(45,10)`，`NO_TARGET(9)` 此路径未用；`47 PICK` 额外校验 `e=round`。`META.timeout[25,27)` 是两位半开区间（值域 0..3），bit27 未用。
- `.scratch/v14-room/API.md` 的旧段落仍有“邀请并发上限 4”“取消广播 65”“793 passed / L0 65/66”等过时口径；最新小节与 `scr_room.lua` 是 3 条上限、65 定向到剩余待回应者、客户端生成 1..15 号。`scr_room.lua` 个别旧注释仍写“上限 4”或 `b=4` 服务器分配 id，保留作兼容代码路径，实际 wire 以 `inviteTarget`/`onPacket` 为准。
- [玩法规则](multiplayer-rules-v1.md)和[单场修订](room-v14-20261214.md)不是字段字典。旧稿的双图说明只适用于当时部署。2026-12-15 用户确认普通成就限 5 条，2–6 已用满，超限的 7–9 已手动移除；不能补回或挪用原有成就。
- `scr_room.lua` 的 `65 b=4 SENT` 与 `bindOutgoing` 当前服务端不发送，属于兼容旧 server 分配 id 的死路径；新实现不要据此等待 `SENT`，也不要把 `id=nil` 当正常邀请状态。
