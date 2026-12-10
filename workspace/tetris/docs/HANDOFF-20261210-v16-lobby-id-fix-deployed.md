# HANDOFF — 2026-12-10 19:3x：移动端「你」落 P5 修复已部署（客户端 v6.83 / A 图 913）

> 状态：**已注入 + 已部署，等真机双端复测**。本地门禁全绿；真机行为未验证。

## 1 这一轮改了什么（唯一功能改动）

`lua/tetris/view_lobby.lua:796-802`：`me.team` 的缺省值从 **恒 0** 改成 **取画版式的同一份数据 `pairsOut[pair].team`**。
- 根因：真实调用方 `scr_lobby.S.model` 只传 `{playerNo,now,recvAt,activePairs}`，**从来不传 `teamOfPair`**
  ⇒ 旧写法 `me.team = (o.teamOfPair and …) or 0` 恒 0 ⇒ solo1v1 两张队卡里只有 team0（P5 蓝队卡）命中
  ⇒ **移动端（P1）也被画到 P5 卡上**，眉标「你的位置」同因显示成蓝队。
- 显式传 `teamOfPair` 仍优先（`tests-lua` 的 assignFor 逐字段对拍依赖这条）。
- 真值回归：日志三字 `SINT=657465867 / seats=4919637 / hi=21692416` → slots 5,5,1,1 / stage=3 / mode=1 / players=2 / version=9，
  落在 `view_lobby_test` ⑫b-7b/7c、`scr_lobby_test` ⑬（走**生产路径**，不传 teamOfPair）。
- 顺带补正：`core_seatwire_test` 的 N1 平票断言按 HEAD 已实现的 **tie-hold** 改（HEAD 该条原本是红的）。

## 2 读数（可复跑）

| 项 | 命令 | 读数 |
|---|---|---|
| L0 | `node qxqy/run-l0.mjs` | 51/51 |
| 流程模型 | `node qxqy/run-l0.mjs flow_sim` | 100/0 |
| 结构断言 | `node examples/tetris-lobby/tools/verify-graph.mjs` | 115/115 |
| 服务端 IR | `--noinject` 编译 | A 913 节点/28 变量、B 590/23 |
| 真机图回读 | `npx tsx tools/list-gil-node-graphs.ts <gil>` | _GSTS_graph 124 / _GSTS_run 590 / _GSTS_lobby **913** |
| 客户端回读 | 地图 `external_lua_file/.../lua/main.lua` | `BUILD_TAG='v6.83 · 12-10 19:32 c84f2e53'`、`MODULE_FP='5b52956a'`、挂载 5 处、Save=Temp 同一份 |
| 出图 | `docs/shots/t2-mp/lobby4-solo-real-{p1,p5}-{pc,mobile}.png` | P1→红队卡、P5→蓝队卡 |

## 3 快照 / 回滚

- 注入前现场：`.scratch/release-v683/1073741834.pre-v683.gil`（sha `7c49db22…`，= 注入前 Save/Temp 同一份）
- 注入后：Save=Temp sha `00d9cc22…`；deploy 后 Save=Temp 同址（CLI 报 `45bd6b5a239b1990`）
- 回滚：把上面那份 `.gil` 拷回 `Beyond_Local_Save_Level/1073741834/1073741834.gil` 与 `Temp/1073741834.gil`。

## 4 真机要看的三件事（用户）

1. **编辑器先重新加载地图**（否则编辑器内存里是旧图，开试玩/保存会覆盖 CLI 写入）；已在跑的试玩必须 **停止 → 重新开始**。
2. 移动端大厅：眉标应是 **「你的位置：红队 · P1」**，「你」徽章应在**红队 P1 卡**上；PC 端应是 **蓝队 · P5**。
3. 若移动端**没有**「你」徽章 / 眉标没有「你的位置」⇒ 移动端没读到身份（A 类：`lobbySelf` 读串），把这一刻截图给我；
   若移动端仍显示 **蓝队 · P5** ⇒ 身份链真的读成了主机号，改「服务端定向推送优先」。

## 5 未验证 / 未做

- 真机双端行为（本轮唯一未验证层）；移动端日志拿不到（硬约束），只能靠屏幕判定。
- `tetris_dbg_*` 三个实验变量仍在地图变量表里（本轮已停止写入，变量本身不删，留作对照）。
- 仍挂着的缺口：B 活跃期（COUNT..RUN）新进场玩家拿不到 `tetris_lobby_me`；`readyPersons` 在 solo 双槽会重复计同一人（solo 不消费该值）。

## 6 追记 20:4x（v6.84）：「大厅又不开」的根因 = selfNo 注入缺 return

真机两次（20:28 / 20:33）都不开厅。日志逐条对照后：

1. **20:28 那局服务端只看到 1 人**：客户端 f23 `lobby vars state=88084481 …` 解出 players=1（A 图 tick 234 次、零 vote/claim/ready），按设计不弹厅。这局是「移动端还没进」。
2. **20:33 那局 2 人但门闩不开**：f22 `lobby-wait-ack` ×1 + 客户端读数里 `waiting=1`、left 冻结在 20 ⇒ 服务端在等全员 ACK；而客户端**一条 `lobby frame` 都没打**（控制器没跑起来）。
3. **根因**：`lua/main.lua` 装配 `selfNo = function() FN.lobbySelf() end`（**缺 return**）⇒ `scr_lobby.S.tick` 第 403 行 `tonumber(selfNo())` 变成 `tonumber()` 无参 ⇒ 抛 `bad argument #1 to 'tonumber'` ⇒ 被 `FN.lobbyTick` 的**裸 pcall 静默吞掉**。后果：大厅屏永不重建、ACK 永不发出、服务端等 60 s 才兜底放行。
4. **复现/验证**（用户要求的「照代码跑真机数值」）：`.scratch/repro-ack.lua` 用 20:33 真值三字（88088577 / 589824 / 554237952）跑真实控制器 ⇒ 修前抛错；修后同帧输出 `send=1 [9(1)]` + `lobby frame v=1 st=1 players=2 wait=1`。
5. **为什么「反复」**（已核实）：这行**从 v2.1（`c1e8569b`）起在提交里就是坏的**（`c1e8569b/a8cc8840/b40c54a6/e76e5d90` 四个提交全部 grep 命中 0 次带 return 的写法）。本会话早先我在**工作树里**修过它，18:26 那局因此正常；但这处修复**从未提交**，随后为排查「你落 P5」执行的 `git checkout HEAD -- lua/main.lua` 恢复把它抹掉 ⇒ v6.83 又把坏版本发了一次。教训：只活在工作树的修复 = 没修。
6. **三处修 + 一条放开**（v6.84，commit `43b6a83f`）：① selfNo 补 `return`；② 控制器防御 `tonumber(selfNo() or 0)`；③ `pcall(LB.S.tick)` 改为把错误打进 f23 的 pcall（前 3 次 `lobby tick err ::`）；④ 等移动端时先按键（`guideStage==1`）不再永久堵死自动开厅。新增 `scr_lobby_test` ⑭ 三条注入契约回归（87 断言）。
7. 部署：客户端 **v6.84 · 12-10 20:39 43b6a83f**、挂载 5 处、Save=Temp 同一份；A/B/结算图 913/590/124 未动。
