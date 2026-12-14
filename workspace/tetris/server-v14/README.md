# server-v14 —— 方块大战 v14 服务端双图（单房单场，task-8 版）

> 写域：server-v14/、.scratch/v14-server/。不提交、不部署、不改公共文件；真实存档未触碰。
> 客户端线协议：lua/tetris/core_room.lua（room）；比赛 payload：core_arena_wire.lua（sync）；社交 53/54→69/70（court）。
> 给 lead 的精确注入命令见 INJECT.md。

## 1 文件与职责

| 文件 | 作用 |
|---|---|
| gsts.config.ts | 编译配置（A/B 两入口；目标图 1073741827/1073741826；skipSafeCheck） |
| src/graph.ts | **A = _GSTS_lobby / 1073741827**：房间权威（在线/活动、邀请 3 槽、唯一场、PICK 三偏好图、START 排序分队、PLAY 60s、RUN、SETTLE 重开/回厅、END 上报、1Hz 快照 60-63、三类独立出箱 66/64/65） |
| src/run.ts | **B = _GSTS_run / 1073741826**：读桥按 **ord 最终座次** 推导 part/team1/角色；比赛包/社交路由过滤 + 教学 38 验收（单机+多人） |
| src/shared/room.ts | 常量、位工具、PICK 写图、arrangePlayers、ord 压缩、邀请槽、桥写入 |
| tools/verify-graph.mjs | IR 结构断言 **129** 条（预算/偏好图/排序/ord/三出箱槽/桥/B 角色/教学） |
| tools/room-model.test.mjs | 语义白盒回归 **77** 条（选队选职责生效、ord、掉线不变位、逐人邀请、出箱不覆盖、B 过滤、教学时机） |

## 2 本轮（task-8）关键变更：选队/选职责生效

- **PICK 不再忽略偏好**：47 PICK 写三张 2bit/玩家 图 modeLo/Hi（票：0 无/1 合作/2 对抗）、teamLo/Hi（0 自动/1 队1/2 队2）、roleLo/Hi（0 自动/1 行动手/2 旋转手）。
- **START 时服务端排序**（arrangePlayers，写 ordLo/ordHi，8 槽×5bit）：
  - 分队：合作全队1；对抗队1=floor(n/2)（n<2 取 n）；teamPref=1 先填队1（满→队2）、teamPref=2 先填队2（满→队1）、auto 补剩余（先队1后队2）；同优先级按玩家号升序（与 room arrangePlayers 非溢出场景一致；溢出/并列以玩家号升序 tie-break）。
  - 队内：相对位 r=0,2,..=行动手（rolePref=1 优先）、r=1,3,..=旋转手（rolePref=2 优先）、奇数尾/1v1=全控；候选优先级 hitPref > auto > 其他偏好；auto 补剩余。
  - **ord 是唯一权威座次**：快照 61 players、A→B 桥、B 的 part/team1/角色、教学 38 全部按 ord；不再假设玩家号升序。
- **掉线/离场不变位**：只移除本人并压缩 ord（保留其余人相对座次），不重排、不重选；队伍/职责按压缩后的 ord 与当前 n 重新推导（与客户端 assignments 同源，保证显示与过滤一致）。
- **RESTART** 不重新排序：保留原 ord，pendingJoin/nextRound 按 pid 升序追加尾部。
- **教学 38 全归 B 图**：单机（soloMask 位 & a=1）→ 成就 7；多人必须在 SETTLE + timeout=0（非断线/人数不足中止）+ c==round + 发送者在 ord 且按 ord 推导的角色匹配 a（1 全控/2 行动/4 旋转）→ 成就 7/8/9；RUN/PLAY 忽略；已完成跳过（query→change）。
- **三类独立出箱槽**：66 REJECT（slot R）、64 INVITE（slot I）、65 INVITE_END（slot E）各存各的，tick k=4/5/6 依次发出；**同拍 66 与 64 不会互相覆盖**（结构断言 oRSend/oISend/oESend 独立；模型 A1 同拍验证）。同类同秒仍可能后者覆盖前者（如两人同秒各发邀请），best-effort；状态以快照为准。
- **3 邀请槽**（4→3 省节点）：id 1..15 客户端生成；槽满/冲突/无目标 → 66 REJECT(45,10)。**请 room 知悉并发上限=3**（单条邀请多目标仍同一记录，不受影响）。
- **B 标记过滤按 ord**：team1=ord 前 n1 项；53 MARK（e==round）→69 仅同队参赛者（排除 sender/观战/对手）；54→70 全体其他在线；40→68；30/31→仅 host；32/33/36/20→参赛+观战；SETTLE 后除 20 外不路由。

## 3 线协议（tetris_mp_msg 10 int；与 room WIRE.md 一致）

kind 分区：C→S 38/40-52/58/59；S→C 60-68（64/65/66 独立出箱，67 不发）；比赛 30-36+上报 20；社交 53/54→69/70。
- 45 INVITE：a=scope(0全房/1指定/2上局/3观战) b=target c=matchId d=kind e=inviteId(1..15)；scope0=创建时在线非发起者；scope2=lastTeamMask∩online−发起者；scope3=观战者−发起者；scope1=指定在线者。
- 46 INVITE_RESP：a=id b=0拒绝/1现在/2本局后/3发起方取消；逐人应答：只从待回应 mask 移除 responder；记录保留到待回应=0/取消/20s 过期；65 定向：b=0/1/2→inviter|responder（c=responder，g=1 清零），b=3→剩余待回应者（c=inviter，g=1）；过期不发 65（本地 TTL；过期后应答→66 REJECT(46,7)）。
- 快照 60-63 位布局不变（见 room core_room）：META.b 含 matchId/round/stage/mode/host/left/timeout；PLAYERS.b/c 为 ord 顺序；AUX.e=myGuideMask（成就 7/8/9）。
- 50 RESTART 仅 SETTLE 全员；51 BACK 在 PLAY/RUN/SETTLE 过半（agree*2>n）→ next tick 解散；RUN 中 host 离开→SETTLE timeout=2、剩余<2→timeout=3；PLAY 剩<2 或无人→解散；PLAY 60s 超时→回厅 timeout=1。
- 响应时延：64/65/66 下一拍 1Hz 发（≤1s）；68 NAME 由 B 即时；67 NOTICE 不发。

## 4 桥（A→B，复用 4 个现役玩家变量；客户端 v14 不读）

- tetris_lobby_state = matchId[0,5) round[5,10) stage[10,13) mode[13,14) host[14,19) timeout[19,21) soloMask[0..9]@21..30
- tetris_lobby_seats = ordLo[0..29]（槽 0..5 各 5bit） | solo 位 pid11 @30
- tetris_lobby_seats_hi = ordHi[0..9]（槽 6..7 各 5bit） | specMask[10..25] | solo 位 pid12..16 @26..30
- tetris_lobby_me = 该玩家真实玩家号（getPlayerIdByPlayerGuid，保持 v6.42 语义）
- B 解码：partMask=ord 非零项；n=ord 非零项数；n1=合作→n / 对抗→floor(n/2)（n<2 取 n）；team1=ord 前 n1 项；角色按 ord 索引与 n1/m 推导。

## 5 节点/负载（本轮实测）

- **A：IR 根节点 1991（<2000），变量 133，信号实例 2（1 monitor + 1 send）**
- **B：IR 根节点 502（<2000），变量 37，信号实例 2（1 monitor + 1 send）**
- 估算（现役经验≈+311/信号实例）：A≈2613，B≈1124。**B 安全；A 仍高于 2000 展开红线但低于曾观测编辑器 3000 上限**——A 由 2315 压到 1991（教学迁 B、PICK/排序压缩、3 邀请槽、出箱紧凑字段、handler 状态句柄缓存、移除 67/print）。再降需减功能/加第三图/新信号，需 lead 裁决。
- 负载：A 1Hz tick：在线扫描 1 + 16 pid 循环 + 8 槽 ord 打包 + 每在线玩家 7 包（4 快照 + ≤3 出箱）；B 纯事件（桥读 1 loop + ord 2×8 槽 + 转发 1 send）。无 0.06s 轮询/无限循环。

## 6 验证命令与结果

    cd 仓库根
    GSTS_BEYOND_LOCAL_ROOT=workspace/tetris/.scratch/v14-server/candidate/BeyondLocal \
      node dist/src/cli/gsts.js --config workspace/tetris/server-v14/gsts.config.ts --noinject
    node workspace/tetris/server-v14/tools/verify-graph.mjs      # 129/129 PASS
    node workspace/tetris/server-v14/tools/room-model.test.mjs   # 77/77 PASS
    GSTS_BEYOND_LOCAL_ROOT=workspace/tetris/.scratch/v14-server/candidate/BeyondLocal \
      node dist/src/cli/gsts.js --config workspace/tetris/server-v14/gsts.config.ts  # 候选注入

实测：编译 exit0 两 GIA；候选注入 ok2 fail0（run 95ms / graph 68ms）；候选回读 _GSTS_run/_GSTS_lobby 挂 1094713345；GIA decode _GSTS_lobby 1991 / _GSTS_run 502；真实存档 sha256 f745491e… 未变（候选 c646df3a…；以最新一次注入后为准）。

## 7 未验证/局限

- 行为层未验证（无真机/编辑器运行）；需真机 f22 前 30s（room-boot/room-tick 1Hz/run-end-ok）+ v14 §5 8 人两轮验收。
- A 展开估算≈2613；真实编辑器计数待确认。
- 同类出箱同秒可覆盖（两条 64 同秒）；跨类 66/64/65 不覆盖。
- START 的 mode 用上一拍 tick 票数（若 PICK 与 START 同拍可能少计最后一票）。
- 邀请并发上限 3；from=自报 pid+在线校验；无 ACK 重推。
- 排序与 room arrangePlayers 正常/溢出场景一致；同偏好并列按玩家号升序（room 按原列表顺序）。
