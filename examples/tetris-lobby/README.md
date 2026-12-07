# examples/tetris-lobby —— 多人大厅服务端节点图（v1）

> 目标地图：hl **1073741834**「方块大战」。本图负责开局四步（投票 → 分配位置 → 准备 → 3 秒倒计时）
> 的服务端状态机与 1 Hz 广播。客户端 UIS 由 `workspace/tetris/lua/tetris/view_lobby.lua` 负责。
> 契约真源：`workspace/tetris/docs/multiplayer-server-data.md`（三个 int 的位布局）；
> 实现状态与真机前待办：`workspace/tetris/docs/multiplayer-server-graph.md`。

## 目录

| 文件 | 作用 |
|---|---|
| `gsts.config.ts` | 编译配置 + 玩家模板自定义变量声明（`assets.customVariables`） |
| `src/graph.ts` | 图本体：boot/tick 定时器、阶段机、四类客户端动作、位打包、定向推送 |
| `src/resources/signals.ts` | 地图里已注册的 6 条信号定义（由 CLI 从地图自动提取，含本图用的 2 条） |
| `tools/sandbox-init.mjs` | 在**工程内地图副本**上准备全部前置条件（信号/变量/节点图），不碰真实存档 |
| `tools/verify-graph.mjs` | 读 IR 的 27 条结构断言（变量表/定时器/写变量目标/信号接线/位打包常量/动作分支） |

## 在真实地图上落地（✅ 2026-12-07 已由用户批准并执行；下面是留档命令）

按顺序执行，每步都会备份：

```bash
cd E:/h/genshin-ts

# 1) 注册两条信号（显式给 4 个 id：本图自动分配会报 "must be distinct positive safe integers"，
#    根因未查；先 inspect 取本图占用的最大 id，再 +100 起分配）
node dist/src/cli/gsts.js assets:signals inspect --map-id 1073741834
node dist/src/cli/gsts.js assets:signals register --map-id 1073741834 --write \
  --name tetris_lobby_action --param kind:int --param arg:int --param seat:int \
  --send-id <A> --monitor-id <A+1> --server-id <A+2> --client-script-id <A+3>
node dist/src/cli/gsts.js assets:signals register --map-id 1073741834 --write \
  --name tetris_lobby_push --param version:int --param stage:int \
  --send-id <B> --monitor-id <B+1> --server-id <B+2> --client-script-id <B+3>

# 2) 玩家模板 1086324737 上声明 4 个 int 自定义变量
node dist/src/cli/gsts.js assets:custom-variables --config examples/tetris-lobby/gsts.config.ts --write

# 3) 创建节点图并挂到关卡实体 1094713345（记下输出的 graphId，回填 config 与 graph.ts）
node dist/src/cli/gsts.js assets:node-graphs create --map-id 1073741834 --write --name _GSTS_lobby
node dist/src/cli/gsts.js assets:mounts attach 1094713345 --graph <graphId> --entity --write

# 4) 编译 + 注入（批量模式按 GIA 内 graph id 找目标图）
node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts
node examples/tetris-lobby/tools/verify-graph.mjs
```

## 先在沙箱副本上验证（**推荐**，不碰真实存档）

```bash
# 准备副本：拷 .gil + 注册信号 + 声明变量 + 建图挂图（幂等）
node examples/tetris-lobby/tools/sandbox-init.mjs
# 编译+注入到副本，并做结构断言
GSTS_BEYOND_LOCAL_ROOT=workspace/tetris/.scratch/lobby-graph/BeyondLocal \
  node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts
node examples/tetris-lobby/tools/verify-graph.mjs
```

2026-12-07 实测：从真实存档起一个**全新副本** → 注册信号（显式 id）→ 变量 changed=4 →
建图 1073741827 并挂上关卡实体 → 注入 54 ms → 回读 `_GSTS_lobby` nodes=433 →`verify 27/27`。

## 编译产物确定性（实测口径）

- **IR（`dist/graph.json`）逐字节确定**：同地图注册表连续两次编译 sha256 相同。
- **GIA 字节不确定**：连续两次编译 sha 不同，但 decode 后差异**只有节点画布坐标 x/y**（布局随机抖动），
  结构（节点/连线/信号/变量）完全一致。⇒ 结构断言一律读 IR；需要 GIA 级证据时做 decode 比对，不比字节。

## 图的设计要点（细节见 graph.ts 头注释）

- 15 个图变量保存大厅状态；每拍把 3 个 wire int（state/seats/seats_hi）+ 1 个身份 int（me）
  写进**每个玩家实体**，再用「发送客户端脚本信号」定向推 `tetris_lobby_push(version, stage)`。
- 版本号 5 位回绕；倒计时**不进**版本，只有状态变化才 +1（客户端可做版本栅栏）。
- 客户端动作一条带参信号 `tetris_lobby_action(kind, arg, seat)`：投票/认领座位/准备开关/强制开始/ACK。
- 三处有意的 v1 偏差见 graph.ts 头注释（逻辑号=引擎序号、不写 assign、随机分配客户端做）。
