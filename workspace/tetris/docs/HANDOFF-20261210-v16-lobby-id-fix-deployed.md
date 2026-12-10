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
