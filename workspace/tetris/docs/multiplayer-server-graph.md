# 多人大厅服务端节点图 v1（2026-12-07）

> 状态：**已落地真实地图（2026-12-07 18:0x，用户明确批准写地图）**：2 条信号已注册、4 个玩家 int 变量已声明、
> `_GSTS_lobby`（433 节点）已创建并挂到关卡实体 1094713345、GIA 已注入；回读全部通过。
> ⚠ **编辑器内存会忽略磁盘写入**：在编辑器里打开/保存这张图之前先「重新加载地图」，否则编辑器会用旧内存覆盖 CLI 的改动；
> 试玩也要重开一局才会加载新图。每次 CLI 写盘都在 `.gsts/backups/` 留了备份。
> 实现：`examples/tetris-lobby/`（主仓库内）。契约真源：本文 §2 + `docs/multiplayer-server-data.md` §3。
> 客户端 UI：`lua/tetris/view_lobby.lua`（已交付）；客户端解码：`lua/tetris/core_seatwire.lua`。

---

## 1 做什么（与本轮交付的关系）

开局四步（设计 v7 §14）：**VOTE(20s) → SEAT(30s) → READY(60s) → COUNT(3s) → PLAY**。
（2026-12-08 用户口径：投票窗口 15s→20s，且窗口**不等设备** —— 判据改为「开局定一次的投票人集合」`voters`。）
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
| VOTE：投票人集合投完（`votedCount >= voters`）或 20s 到 | SEAT，`mode = pvpVotes > coopVotes ? 1 : 0`（平票/0 票→合作，N1/N2） | — |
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
| L0 结构（IR） | `node examples/tetris-lobby/tools/verify-graph.mjs` | **27/27 PASS**（16 个变量、2 个定时器、4 条写变量都指向循环里的玩家、1 条定向推送、1 个监听、9 个位打包常量、5 类动作分支） |
| 编译 | `--noinject` 对沙箱地图注册表编译 | **448 节点 / 17 变量**（2026-12-09 投票窗口改造后；真机地图仍跑 12-07 注入的 433 节点 / 16 变量，**待重新注入**；单图上限 2000） |
| 注入（沙箱副本） | 注入耗时 54–65 ms；`parse-gil-node-graph` 回读 | `_GSTS_lobby` id=1073741827 **nodes=433**；复合节点 `发送客户端脚本信号 generic=1610612777` / `监听信号 generic=1610612771` 指向本图信号 |
| 可复现 | `tools/sandbox-init.mjs` 从真实存档起全新副本 | 信号注册（显式 id）→ 变量 changed=4 → 建图挂图 → 注入 54ms → verify 27/27 |
| 真机运行（L3 · 单客户端 2026-12-07 19:54） | `.gia` 日志：`gia_log_query.py <log> text --channel f22 --contains lobby` | `_GSTS_lobby` 136 条记录；`lobby-boot` rec217@3s；**`lobby-tick` 65 次 / 3–63 s**（≈1.08 Hz，无丢拍）；`vote-timeout→seat` 2 次 |

**已补（2026-12-07 19:54 单客户端）**：大厅图真在跑、1 Hz 心跳（65 次/60 s）、阶段机在真机时间源下能推进。
**没验证**：变量读写时序（客户端是否读得到）、8 人写变量延迟、信号是否有序/丢帧、多人真实网络、
ACK 重推、两客户端下座位表能否到客机（只能取主机日志）。

## 6 真实地图落地（✅ 2026-12-07 已执行 → 留档为命令清单）

```bash
cd <hostRoot>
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

### 6.1 实际执行记录（2026-12-07）

| 步骤 | 结果 |
|---|---|
| 注册 tetris_lobby_action(kind,arg,seat) | send/monitor/server/clientScript = 1610612770/1/2/3 |
| 注册 tetris_lobby_push(version,stage) | 1610612774/5/6/7 |
| 玩家模板 1086324737 声明 4 个 int 变量 | changed=4（tetris_lobby_state/seats/seats_hi/me，读回已确认） |
| 创建节点图 _GSTS_lobby | graphId=1073741827（type 20000 服务端图） |
| 挂到关卡实体 1094713345 | graphs=1073741825(_GSTS_graph),1073741827(_GSTS_lobby) |
| 编译+注入 | 55ms；回读 _GSTS_lobby **433 节点 / 16 变量**；旧图 _GSTS_graph 124 节点未受影响 |
| 备份 | Save_Level/.gsts/backups/1073741834.gil.2026-12-07T10-05-*.bak（4 份） |

**真机验收（2026-12-07 19:54，单客户端）✅**：`lobby-boot` rec217@3s + `lobby-tick` 65 次覆盖 3–63 s（≈1.08 Hz，无丢拍），阶段机 `vote-timeout→seat` 实际推进。
注意 **服务端图 print 走 .gia f22**（f23 是客户端 Lua）。**仍剩**：多人两客户端（只能取主机日志）+ 1 Hz 写变量/信号时序实测。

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
   进 PLAY 后切对局屏（T3）。✅ 2026-12-08 真机验收通过（见 HANDOFF §1.9）。
3. 真机 L3：1 Hz 时序、8 人写变量、信号有序性（契约 O1/O2/O5）。

> **2026-12-08 复核（推翻旧风险 b）**：客户端 `GetGlobalCustomVariableValue(PlayerSelf, …)` **实测可读**——
> 补声明后 `a=81797121` 解包得到 stage/players/left/version 全对。旧结论「真机读不到、要退回定向 ASSIGN」**作废**。
> 前置条件：变量必须同时声明在玩家模板 `4.1.8.11.1` 与 9 个玩家实体 `5.1.7.11.1`；
> `assets:custom-variables --config`（target=player）的实例同步**恒 0 命中**，只能逐实体 `--entity <id> --vars` 写，
> 且该命令不同步 Temp（写完要 deploy / 手工拷 Save→Temp）。

---

## 10 独立复核与修复（2026-12-07 收口前）

一个**只读复核代理**（独立上下文）用 `.scratch/review/*.lua` 逐条造反例，结论：**graph.ts 2 条阻断级**、
view_lobby 1 条重要语义错、settle 操作带与 core_fx_run 无阻断问题。已全部修复并补回归断言：

| # | 问题（复核发现） | 修复 |
|---|---|---|
| **B1** | SEAT→READY 判据用了 `seatsFilled >= activePairs*2`（**已占槽数**），两人各占**不同对**的旋转手槽也会达标 ⇒ 没有完整对就进 COUNT/PLAY | 新增图变量 `fullPairs`：每拍扫 8 槽数"两个槽都>0"的对数；SEAT 分支改为 `fullPairs >= activePairs`。`verify-graph` 加 B1 回归守卫（断言比较的是 fullPairs） |
| **B2** | `activePairs = ceil(n/2)`：奇数人时 need=2·ceil(n/2)>n，永远坐不满 ⇒ SEAT 30s 超时回 VOTE 死循环（200 拍模拟无一次 READY） | 改 `activePairs = clamp(floor(n/2), 1, 4)`；落单者由客户端 `assignFor` 自动判观战（N5） |
| I1 | 认领座位无三界：同人连点两槽 / 引擎序号≥16 左移串槽 / 2 人局能坐对3对4 的空槽 | 加三重守卫：`arg ≤ activePairs*2`、`seat & 15` 且拒绝 0、扫 8 槽拒绝"该玩家已占别的槽" |
| I2 | 准备开关 arg 允许 1..4：4 人局（2 对）空对 bit 也进 readyCount ⇒ 真实对无人准备也进 COUNT（且与客户端显示不一致） | arg 上限改 `activePairs`（v1 不校验"seat 属于该对"——身份本可自报，见 I4） |
| I3 | 强制开始 SEAT 阶段也能发、未坐满就进 PLAY | 只允许 `stage == READY`（N6 语义）；房主判定 O3 仍是未决 |
| I4 | 动作身份=客户端自报 seat，可伪造多票 | 引擎拿不到发送者实体是固有限制（v6.40 已证）；v1 只按 voteMap 去重（同 seat 改票净零），不做限速/防伪 —— 列 open item |
| I5 | view_lobby 观战判定="不在座位表里" ⇒ **VOTE 第一拍座位表全 0，全员被判观战**、投票提示整块消失 | 规则改为：显式 `o.spectator` 优先；否则只有 `stage ≥ SEAT 且座位表至少一人` 才判落单观战。补 ⑤-6..⑨ 四条回归 |
| I6 | view_lobby 队伍对数算进空对（4 人 2v2 显示"蓝 2 对/红 2 对"）；缺省队伍写死前两对蓝 | 只统计 `i ≤ activePairs`；缺省队伍按 active 平分（前 ceil(active/2) 对蓝）。补 ⑥-9/⑩ |
| 建议 | settleMP `cardH<400` 内容溢出卡底/压操作带 | `ch` 夹到 ≥400（更矮等于重新排版，另一张卡的事） |
| 建议 | settleMP `opts.alpha` 只淡标题、不是整层淡入 | 头注释写明；要整层淡入请在 view 层外做 |
| 建议 | 操作带"净距 8px"相对卡面、相对描边只有 4px | 注释写清口径 |
| 建议 | core_fx_run 的 spawn/despawn 回调没 pcall；稀疏节点表静默 0 key；两窗口同 key 会互删 | spawn/despawn 加 pcall（抛错记 dropped 不穿透）；keyList 加稀疏守卫；新增**跨窗口 key 重叠守卫**（新窗拒收，旧窗不受污染）。补 7 条回归 |
| 建议 | aura 底光 plate 层经 R.spawn 落在 HUD 之上 | 不改 view_fx：这是 `R.spawn` 运行期追加的固有层序限制；接线时把底光并入整屏 apply（已列 HANDOFF open item） |

复核后的数字：graph **433 节点 / 16 变量**，`verify-graph` **27/27**；`view_lobby_test` **92 断言**；
`fx_run_test` **72 断言**；L0 **45/45**；10 张相关出图重跑**逐字节不变**（证明修复只在逻辑层、没动视觉）。


---

## 11 v1.1（2026-12-09 T14）

- 产物：`examples/tetris-lobby/src/graph.ts` v1.1，编译后 **880 节点 / 21 图变量**（预算 2000），
  `verify-graph` **31/31**；沙箱注入 80ms 后回读 880 节点。
- 新信号 `tetris_mp_msg`（10 int）：沙箱副本已注册（id 1610612877–1610612880）；
  **真实地图尚未注册**（需用户授权，命令见 HANDOFF §1.14.6）。
- 规则/位布局改动见 `docs/multiplayer-server-data.md` §10 与 `multiplayer-rules-v1.md` §14.8；
  白盒规格 = `tests-lua/mp_server_model.lua` + `tests-lua/mp_flow_sim_test.lua`（46 断言）。
- 26/27/28 号复核问题（B1/B2/I1–I6）在 v1.1 里保持修好；新增：逐人就绪按人、SEAT 自动补齐、
  PLAY 准备闸、RUN/SETTLE、<4 人强制合作、中继转发。
- ⚠ 已知编译链限制：`monitorSignal` 的事件级出参（signalSourceEntity 等）当前未物化 pin，
  身份仍走「客户端自报 seat + 服务端反查校验」；客户端 seat 改从 tetris_lobby_me 读。
