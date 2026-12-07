# 多人大厅服务端节点图 v1（2026-12-07）

> 状态：**源码 + 结构验证完成，真实地图未落地**（信号未注册、玩家变量未声明、图未创建/未注入——都是写
> `.gil` 的破坏性操作，需用户确认）。
> 实现：`examples/tetris-lobby/`（主仓库内）。契约真源：本文 §2 + `docs/multiplayer-server-data.md` §3。
> 客户端 UI：`lua/tetris/view_lobby.lua`（已交付）；客户端解码：`lua/tetris/core_seatwire.lua`。

---

## 1 做什么（与本轮交付的关系）

开局四步（设计 v7 §14）：**VOTE(15s) → SEAT(30s) → READY(60s) → COUNT(3s) → PLAY**。
服务端图负责：

1. 进关 3 秒后起 **1 Hz 心跳**，每拍：
   - 用 `getListOfPlayerEntitiesOnTheField()` 数人数、算 `activePairs = ceil(人数/2)`；
   - 跑阶段机（见 §5）与倒计时；
   - 把 3 个 wire int + 1 个身份 int 写进**每个玩家实体**的自定义变量；
   - 用「发送客户端脚本信号」把 `tetris_lobby_push(version, stage)` **定向**推给每个玩家的客户端脚本。
2. 收客户端动作 `tetris_lobby_action(kind, arg, seat)`，改状态（版本号 +1）。

为什么是这个形态：客户端**拿不到**玩家列表/人数/进入事件；`PlayerSelf` 读自定义变量在真机读不到
（v6.42 否定）⇒ 身份与状态只能服务端按人写、按人推。这条通道由 v6.42/v6.43 的 `tetris_seat` 真机验证过。

## 2 客户端可见的数据（4 个 int，写在每个玩家实体上）

| 变量名 | 位宽 | 内容 | 读法 |
|---|---|---|---|
| `tetris_lobby_state` | 31 | stage/mode/票数/人数/准备位/倒计时/版本（位布局 = `core_seatwire.M.BITS.state`） | `GetGlobalCustomVariableValue(PlayerSelf, …)` |
| `tetris_lobby_seats` | 25 | 槽 1–4 + stage + version + half=0 | 同上 |
| `tetris_lobby_seats_hi` | 25 | 槽 5–8 + stage + version + half=1 | 同上 |
| `tetris_lobby_me` | — | 本机玩家的**引擎玩家序号**（v1 当作逻辑玩家号用，见 §7 偏差 a） | 同上 |

客户端栅栏：`core_seatwire.sameFrame(sint, lo, hi)`（三份 version/stage 一致才组装）；
`core_seatwire.decode()` 拆成 `{stage, mode, votes, players, ready, left, pairs, slots}`，
`view_lobby.model()` 直接吃这个结构；自己的座位/队友用 `core_seatwire.assignFor(frame, me, teamOfPair)` 本地推。

**倒计时**只进 `secondsLeft`（6 位），**不进 version**（5 位会 30 秒回绕）；客户端按本地时间走表、每拍用
`secondsLeft` 校正（契约 §4.3）。

## 3 客户端动作（一条带参信号）

`tetris_lobby_action(kind, arg, seat)`：`seat` = 发送者自报的引擎玩家序号（服务端用
`getPlayerGuidByPlayerId` + `queryEntityByGuid` 还原实体——v6.40 已证「自身」实体参数在服务端解析不出玩家）。

| kind | arg | 含义 | 生效阶段 |
|---|---|---|---|
| 1 | 0=合作 1=对抗 | 投票（可改票：先减旧票再记新票） | VOTE |
| 2 | 1..8 | 认领座位（槽序：奇=旋转手、偶=行动手；先到先得，占了的槽拒绝） | SEAT |
| 3 | 1..4 | 准备开关（每对一个就绪位，两人任一人可开关） | READY |
| 5 | — | 房主强制开始 → 直接进 COUNT | SEAT/READY |
| 9 | version | ACK（v1 只打点 `lobby-ack`，不做重推） | 任意 |

服务端回执用 print 打点（不进 Beyond 日志，需要时由客户端 ACK 反推）：`lobby-vote` / `lobby-claim` /
`lobby-claim-busy` / `lobby-ready-on|off` / `lobby-force-start` / `lobby->seat|ready|count|play` /
`lobby-vote-timeout` / `lobby-tick`。

## 4 阶段机（与 `core_seatwire.next` 的 N1–N6 对齐）

| 换段条件 | 去向 | 重置 |
|---|---|---|
| VOTE：全场投完（`votedCount >= players`）或 15s 到 | SEAT，`mode = pvpVotes > coopVotes ? 1 : 0`（平票/0 票→合作，N1/N2） | — |
| SEAT：`seatsFilled >= activePairs*2` | READY | — |
| SEAT：30s 没坐齐 | 回 VOTE | 票数/投票记忆清零；**座位保留** |
| READY：`readyCount >= activePairs` | COUNT（3s） | — |
| READY：60s 没全准备 | 回 VOTE（N6） | 票数/投票记忆/准备位清零 |
| COUNT：3s 到 | PLAY | — |
| 动作 kind=5（房主强制开始） | COUNT（3s） | — |

`activePairs` 按**本局实际人数**算（4 人=2 对），不写死 4——否则 4 人局永远进不了 READY（契约 §5 的坑）。

## 5 验证证据（本轮做到哪一层）

| 层 | 证据 | 数字 |
|---|---|---|
| L0 结构（IR） | `node examples/tetris-lobby/tools/verify-graph.mjs` | **26/26 PASS**（15 个变量、2 个定时器、4 条写变量都指向循环里的玩家、1 条定向推送、1 个监听、9 个位打包常量、5 类动作分支） |
| 编译 | `--noinject` 对沙箱地图注册表编译 | 339 节点 / 15 变量（真机单图上限 2000） |
| 注入（沙箱副本） | 注入耗时 54–65 ms；`parse-gil-node-graph` 回读 | `_GSTS_lobby` id=1073741827 **nodes=339**；复合节点 `发送客户端脚本信号 generic=1610612777` / `监听信号 generic=1610612771` 指向本图信号 |
| 可复现 | `tools/sandbox-init.mjs` 从真实存档起全新副本 | 信号注册（显式 id）→ 变量 changed=4 → 建图挂图 → 注入 54ms → verify 26/26 |

**没验证**：真机行为（1 Hz 下变量读写时序、8 人写变量延迟、信号是否有序/丢帧）、多人真实网络、
ACK 重推、阶段机在真机时间源下的边界（1s 定时器抖动）。

## 6 真实地图落地（待用户确认；每步 CLI 都会自动备份）

```bash
cd E:/h/genshin-ts
node dist/src/cli/gsts.js assets:signals inspect --map-id 1073741834        # 看现有 id，取 max+100 起分配
node dist/src/cli/gsts.js assets:signals register --map-id 1073741834 --write \
  --name tetris_lobby_action --param kind:int --param arg:int --param seat:int \
  --send-id <A> --monitor-id <A+1> --server-id <A+2> --client-script-id <A+3>
node dist/src/cli/gsts.js assets:signals register --map-id 1073741834 --write \
  --name tetris_lobby_push --param version:int --param stage:int \
  --send-id <B> --monitor-id <B+1> --server-id <B+2> --client-script-id <B+3>
node dist/src/cli/gsts.js assets:custom-variables --config examples/tetris-lobby/gsts.config.ts --write
node dist/src/cli/gsts.js assets:node-graphs create --map-id 1073741834 --write --name _GSTS_lobby
node dist/src/cli/gsts.js assets:mounts attach 1094713345 --graph <graphId> --entity --write
# 回填 examples/tetris-lobby/gsts.config.ts 的 nodeGraphId 与 src/graph.ts 的 id
node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts
node examples/tetris-lobby/tools/verify-graph.mjs
```

## 7 v1 的三处有意偏差（要用户/后续轮次确认）

| # | 偏差 | 理由 | 代价/后续 |
|---|---|---|---|
| a | **逻辑玩家号 = 引擎玩家序号**（契约 §1 说服务端自编 1..8） | 沿用 `tetris_seat` 已验证取值，省掉"新玩家编号分配"的扫表逻辑 | 座位槽 4 位 ⇒ 引擎序号必须 ≤15（实测样例 5/1 满足）；真机确认序号范围后可收紧 |
| b | **不写 `tetris_assign`**：客户端用广播座位表 + `tetris_lobby_me` 本地推 | 少一个变量、少 8 次定向写；`core_seatwire.assignFor` 就是干这个的 | 客户端要能读到 `seats`/`seats_hi`（v1 走 PlayerSelf 读，真机若读不到则退回定向 ASSIGN） |
| c | **随机座位由客户端挑空槽**（服务端只裁决先到先得） | 服务端无 RNG 需求；N3/N4 语义不变 | 客户端可作弊（合作场景可接受）；真机若要服务端随机再补 |

其它 v1 已知缺口（不阻塞演示，但真机前要评估）：
- 无 ACK 重推（kind=9 只打点）：丢一帧最多等 1 秒下一拍。
- 无"一人只能占一槽"守卫：客户端 UI 禁止重复认领；服务端只挡"槽已被占"。
- 无房主判定（kind=5 任何人在 SEAT/READY 都能发）：契约 O3 未定，建议=最早进场者。
- 掉线腾槽未做（轮询发现缺席 → 腾槽 + version+1）：v1 只写座位表，未清空离场者槽位。

## 8 工具链坑（本轮实测，写图的人会再遇到）

1. `assets:signals register` **自动 id 分配在本图失败**（报 "must be distinct positive safe integers"，
   疑似 occupiedIds 含非安全整数 → `Math.max` 为 NaN）。**显式给 4 个 id** 即成功。
2. **批量注入忽略 `config.inject.nodeGraphId`**：按 GIA 内 `g.server({id})` 找目标图
   ⇒ `graph.ts` 的 id 必须是地图里真实 id（沙箱 1073741827）。
3. **注入会把目标图改名成 IR 里的 `graph.name`**（不给 name 时变成入口默认名 `_GSTS_graph`，
   与本图已有的真结算图同名）⇒ `g.server({ name: '_GSTS_lobby' })` 必须显式写。
4. **GIA 字节不确定**（连续两次编译 sha 不同），decode 后差异**只有画布坐标 x/y**；
   IR 逐字节确定。⇒ 结构断言读 IR，不比 GIA 字节。
5. 编译前需要地图注册表里有这 2 条信号，否则报 "signal is not registered in target map"；
   用沙箱副本 + `GSTS_BEYOND_LOCAL_ROOT` 可在不碰真实存档的前提下编译。

## 9 下一步

1. 用户确认后按 §6 在真实地图落地 → 编译/注入/verify。
2. 客户端接线：`main.lua` 读 4 个变量 → `sameFrame` → `decode` → `view_lobby.model/screen` 渲染；
   进 PLAY 后切对局屏（T3）。
3. 真机 L3：1 Hz 时序、8 人写变量、信号有序性（契约 O1/O2/O5）。
