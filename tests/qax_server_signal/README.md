# 服务端图 → 客户端脚本信号（`sendSignalToClientScript` → 客户端 QAX `qax_pong`）fixture

状态（2026-12-04 18:10）：**编译 / decode wire / 候选注入链全绿**；真图未写、真机未跑（由 Lead 在安全窗口执行）。
用途：把 QAX 能力台账里 C-SERVER-SIGNAL 从 `partial` 抬到 `supported` —— 让客户端 Lua 的
`script:RegisterServerSignalHandler('qax_pong', cb)` 收到**真实服务端节点图**发来的回调。

本目录包含：

| 文件 | 作用 |
| --- | --- |
| `src/graph.ts` | 最小服务端图：whenEntityIsCreated 发 qax_pong(1111) + 监听 qax_ping 回 qax_pong(value+1) |
| `gsts.config.ts` | 独立编译配置（inject 只用于**读**地图 1073741852 的信号注册表；运行时一律 `--noinject`） |
| `tools/preflight.mts` | 只读 preflight：地图 sha / root10 图数 / 分配图 id / 信号注册表 schema |
| `tools/inject-candidate.mts` | 候选注入薄封装：`injectGilFile({gilPath, outPath})`（CLI 无 outPath 选项） |
| `client/server-signal-snippet.lua` | 客户端 handler 注册 + deferred 断言片段（供 Lead 集成进 `qianxing/lua/tests`，本任务不改游戏仓库） |

## 0. 读回事实（依据，不是猜）

- 目标地图：`C:/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741852/1073741852.gil`
  - sha256 `d2c591266eff7cf6cb58fc38dbea51f76bf69e829b46370868c937b24b8a09ad`，445,133 B（2026-12-04 18:08 复核，仍未被写）
  - root10 节点图数 = 0 → 宿主分配器 `nextGraphId()` 返回 `DEFAULT_GRAPH_ID = 1073741825`
- 信号注册表（`assets:signals inspect --map-id 1073741852`，`signalVersion` 由 preflight 从条目 f6 读出）：

  | 信号 | send | monitor | server | clientScript | signalVersion | params |
  | --- | --- | --- | --- | --- | --- | --- |
  | qax_ping | 1610612741 | 1610612742 | 1610612743 | 1610612737 | 3 | [value:int] |
  | qax_pong | 1610612744 | 1610612745 | 1610612746 | 1610612738 | 3 | [value:int] |

- 服务端图挂载宿主：关卡实体 `1094713345`（root5 实体，def 10003004「关卡实体」，游戏开始自动创建）。
  真机先例：`examples/football/src-zaowu/zaowu-server.ts`（同样图 id 1073741825、同样挂关卡实体）在
  2026-10-24 试玩日志里打出 `zaowu-listener-armed` ×1 → `whenEntityIsCreated` 在关卡实体挂载后**启动即打**。

## 1. 只读 preflight（每次动手前先跑）

```bash
cd /e/h/genshin-ts
node_modules/.bin/tsx tests/qax_server_signal/tools/preflight.mts
```

期望（节选）：`"sha256": "d2c59126…"`、`"graphCount": 0`、`"nextServerGraphId": 1073741825`、
`"signals.qax_pong": {"clientScriptId":1610612738,"signalVersion":3,"params":["value:int"]}`、`"ok": true`。

判据：`ok=false` 就停。最常见原因是地图被编辑器差分/试玩保存后新增了服务端图 →
`nextServerGraphId` 变了；改 `src/graph.ts` 的 `GRAPH_ID` 一行重编即可（**不许猜 id**）。

## 2. 编译（`--noinject`，只读地图）

```bash
cd /e/h/genshin-ts
node bin/gsts.mjs -c tests/qax_server_signal/gsts.config.ts --noinject
```

期望结尾：`[ok] .scratch/qax-server-signal/dist/graph.gia (id=1073741825)`、`[warn] --noinject 已启用，跳过注入`。
产物：`.scratch/qax-server-signal/dist/{graph.gs.ts,graph.json,graph.gia}`（4,208 B）。

## 3. decode 核对 wire

```bash
cd /e/h/genshin-ts
node_modules/.bin/tsx tools/decode-gia.ts \
  .scratch/qax-server-signal/dist/graph.gia -o .scratch/qax-server-signal/dist/graph.dec.json
```

核对点（完整表见 `evidence/2026-12-04-qax-server-signal/raw/wire-table.md`）：

| 检查 | 期望 |
| --- | --- |
| 发送节点 genericId | `1610612738` = qax_pong 的 **clientScriptId**（不是写死 1610612737/38） |
| 发送节点 signalVersion | `3` = 注册表条目版本（同一地图另一信号同样 3；fixture 注释里的 5 只适用于那张地图） |
| 发送节点 pins | `cpi=6` 目标玩家（entity，连线来自 Player 列表）／`cpi=7` int 参数／`cpi=4` 字面量信号名 "qax_pong" |
| 监听节点 genericId | `1610612742` = qax_ping 的 monitorId；`cpi=13` OutFlow、`cpi=44` 字面量 "qax_ping" |
| root.graph.relatedIds | 含 1610612744/2745/2738 与 1610612741/2742/2737（注册表写入的两套三件套） |
| accessories | 6 条 = send/monitor/server 三件套 ×2；第四份「发送客户端脚本信号」定义由注册期写进地图，编译器不发 |

## 4. 候选注入链（**不写活图**，全部 `.scratch` 候选）

```bash
cd /e/h/genshin-ts
mkdir -p .scratch/qax-server-signal/work

# step0：活图只读副本（sha 必须 = d2c59126…）
cp "/c/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741852/1073741852.gil" \
   .scratch/qax-server-signal/work/step0-live.gil

# step1：建空图占位（注入前置；root10 wrapper + root6 folder 条目），自动分配 id
node bin/gsts.mjs assets:node-graphs create \
  --gil .scratch/qax-server-signal/work/step0-live.gil \
  --output .scratch/qax-server-signal/work/step1-graph.gil \
  --name _GSTS_qax_server_signal
# 期望：graphId=1073741825 name=_GSTS_qax_server_signal type=20000(服务端图) sourceSha256=d2c59126… candidateSha256=52c519b4…

# step2：注入 GIA 到候选（injectGilFile 的 outPath 路径；--out 必须不存在）
node_modules/.bin/tsx tests/qax_server_signal/tools/inject-candidate.mts \
  --gil .scratch/qax-server-signal/work/step1-graph.gil \
  --gia .scratch/qax-server-signal/dist/graph.gia \
  --target 1073741825 \
  --out .scratch/qax-server-signal/work/step2-injected.gil

# step3：挂到关卡实体（entity 层才是执行层）
node bin/gsts.mjs assets:mounts attach 1094713345 --graph 1073741825 \
  --gil .scratch/qax-server-signal/work/step2-injected.gil \
  --output .scratch/qax-server-signal/work/step3-mounted.gil

# 验证
node_modules/.bin/tsx tools/list-gil-node-graphs.ts .scratch/qax-server-signal/work/step3-mounted.gil
node bin/gsts.mjs assets:mounts list --gil .scratch/qax-server-signal/work/step3-mounted.gil
node bin/gsts.mjs assets:signals inspect --gil .scratch/qax-server-signal/work/step3-mounted.gil
node_modules/.bin/tsx tools/diff-gil-files.ts \
  .scratch/qax-server-signal/work/step0-live.gil .scratch/qax-server-signal/work/step3-mounted.gil
```

sha 链（2026-12-04 18:08 实测；原始读数 `evidence/2026-12-04-qax-server-signal/raw/sha-chain.txt`）：

| step | 文件 | bytes | sha256 |
| --- | --- | --- | --- |
| 0 | step0-live.gil | 445,133 | `d2c591266eff7cf6cb58fc38dbea51f76bf69e829b46370868c937b24b8a09ad` |
| 1 | step1-graph.gil | 445,192 | `52c519b4aa63fafa9cd7ddc7d9345ec2f41fea0f961764b10cc33db5f4886791` |
| 2 | step2-injected.gil | 446,898 | `ecbe9e98b82561937b39f3b001c997d0303cc9cbba375f12779d614f6fcc7dd5` |
| 3 | step3-mounted.gil | 446,915 | `f8e81ff64aed5d4390b2486d4d226907afafec6a05d512c61809cb78326d60a8` |
| — | 活图（链后复核） | 445,133 | `d2c59126…`（未变） |

判据：
- ⚠️ **GIA 字节不可复现**：节点自动布局带 `Math.random()*10` 抖动（`src/thirdparty/.../gia_gen/basic.ts:194`），
  同一源码重编 GIA sha 会变、decode 只有 position 不同（实测见 `evidence/2026-12-04-qax-server-signal/raw/gia-nondeterminism.txt`）。
  所以 step2/step3 的 sha 只在复用同一份 `.gia` 时成立；判据用 decode/回读结构，不用 GIA sha。
- step1 的 `graphId` 必须等于 `src/graph.ts` 的 `GRAPH_ID`，否则停下重编；
- step3 的 `list-gil-node-graphs` = 1 张图 `1073741825 _GSTS_qax_server_signal`，`nodeCount=11`；
- `assets:mounts list` = `target=1094713345 kind=entity graphs=1073741825`，且其它实体挂载不变；
- `assets:signals inspect` 仍是 2 个信号、id 全同；
- `diff-gil-files`：graphs `added=[1073741825]`、`removed/changed=[]`；composites `8→8 unchanged`。

候选成品已另存：`evidence/2026-12-04-qax-server-signal/raw/candidate-1073741852-qax-server-signal.gil`
（= step3，sha `f8e81ff6…`，可直接给编辑器/GIA 工具复核，不需要碰活图）。

## 5. 写活图（**只由 Lead 在编辑器差分安全窗口执行**）

> 写入活图会改 `1073741852.gil`；本任务按约束没有执行这一步。下面是可复现步骤与回滚。

```bash
cd /e/h/genshin-ts
MAP="/c/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741852/1073741852.gil"
BAK=.scratch/qax-server-signal/work/live-before-apply.gil

# 0) preflight 断言 + 手工备份（双保险）
node_modules/.bin/tsx tests/qax_server_signal/tools/preflight.mts    # ok:true 才继续
cp "$MAP" "$BAK" && sha256sum "$BAK"                                 # 必须 d2c59126…

# 1) 建空图占位（--write：自动备份到 <Save_Level>/.gsts/backups/1073741852.gil.<ts>.bak + Temp 同步）
node bin/gsts.mjs assets:node-graphs create --gil "$MAP" --write --name _GSTS_qax_server_signal

# 2) 注入 GIA（单文件模式，自动按 %APPDATA%\genshin-ts\backups\110170759\1073741852\<epoch>.gil 备份）
node bin/gsts.mjs .scratch/qax-server-signal/dist/graph.gia -c tests/qax_server_signal/gsts.config.ts

# 3) 挂关卡实体（--write：备份 + Temp 同步）
node bin/gsts.mjs assets:mounts attach 1094713345 --graph 1073741825 --gil "$MAP" --write

# 4) 同步 Temp + 让编辑器重新读盘
node bin/gsts.mjs maps:resync --map-id 1073741852

# 5) 写后核对
sha256sum "$MAP"                                                     # 应 = step3 的字节等价结果（见下注）
node bin/gsts.mjs assets:mounts list --map-id 1073741852
node bin/gsts.mjs assets:signals inspect --map-id 1073741852
```

注：写活图的 sha 不一定等于 step3 的 `f8e81ff6…`（每次 `create` 的 root6 folder 条目 /
`--write` 时 Temp 同步链路的元数据时间戳可能不同）；**判据用结构而不是 sha**：图 1 张、id 1073741825、
名字 `_GSTS_qax_server_signal`、11 节点、挂在 1094713345、信号表不变、composites 8 不变。

回滚（任选其一，然后 `maps:resync`）：

```bash
# A. 手工备份（最稳）
cp .scratch/qax-server-signal/work/live-before-apply.gil "$MAP"
node bin/gsts.mjs maps:resync --map-id 1073741852

# B. 编辑器 Save_Level 侧自动备份（assets CLI --write 产出）
ls "/c/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/.gsts/backups/" | grep 1073741852
# 选写入前的时间戳 .bak 拷回 $MAP

# C. gsts 注入前自动备份（%APPDATA%）
ls "/c/Users/Administrator/AppData/Roaming/genshin-ts/backups/110170759/1073741852/"   # 若本次注入触发了备份
```

## 6. 真机验收判据（Lead 发起试玩）

服务端日志（`.gia` 里的 printString 会出现）：
- `qax-server-signal-armed` ×1 —— 关卡实体创建时；出现即证明图在跑、`whenEntityIsCreated` 命中；
- `qax-server-signal-pong` —— 收到客户端 qax_ping 时；出现即证明 client→server 方向通、回环已发。

客户端日志（`[qax-srv-sig]` / suite 的 `[qax-test]`）：
- `recv name=qax_pong value=1111` —— 启动路径（可能因客户端 handler 尚未注册而错过，**不作为硬判据**）；
- `recv name=qax_pong value=42` —— ping 回环路径（客户端已注册 handler 后主动 ping 触发，**硬判据**）。

C-SERVER-SIGNAL 转 supported 的最低证据：客户端 handler 至少收到一次 `qax_pong` 且
`params[1] == 42`（或 1111），且服务端日志出现对应 marker。若只有 `armed` 没有 `pong`：
说明客户端没发 qax_ping，或 client→server 的 Lua `game.ServerSignal` 没有进服务端图 monitor（另行分诊）。

## 7. 客户端 Lua 片段

见 `client/server-signal-snippet.lua`：
- A) 探针表 + handler（chunk global，做法同 `qax_invoke_hits`）；
- B) 可替换 `qianxing/lua/tests/api-suite-behavior2.lua:1273` 的
  `Script.method.RegisterServerSignalHandler`（原实现只验「注册不报错」，不验回调）；
- C) 独立 `ServerSignal.callback.pong` deferred case（推荐，不依赖 case 顺序）；
- D) 独立探针脚本（第一轮真机最省事的验证方式）。

## 8. 风险 / 未验证（诚实清单）

1. **客户端注册时序**：`whenEntityIsCreated` 在关卡实体「启动即打」有真机先例，但那一刻客户端 UI 脚本
   是否已跑完 `RegisterServerSignalHandler` 未证 → 所以加了 ping 回环路径兜底。
2. **client→server 的 Lua 形态未真机实证**：`game.ServerSignal('qax_ping'):AddInt/SendSignal` 是否被服务端图的
   `监听信号` 节点收到，此前只有客户端图（20008）发信号的先例（football zaowu 链）。本图同时验这条。
3. **目标玩家取法**：`getSpecifiedTypeOfEntitiesOnTheField(EntityType.Player)` + 取第 0 个，单人 OK；
   多人/分屏未验证（引擎按玩家过滤时可能需要按 entity 匹配）。
4. **signalVersion**：本图 3 来自注册表条目；**不要**照抄 fixture 注释里的 5（那是另一张地图的注册版本）。
5. **写活图链未在真图执行**（按任务约束）；step 2 用的是与 CLI 相同的 `injectGilFile`，只是目标路径不同。
6. **GIA 可被编辑器加载**尚未在真机确认；候选 `.gil` 可先拿编辑器打开核对（打开前确认编辑器没有正在编辑这张图，
   避免编辑器内存覆盖）。

## 9. 相关脚本 / 命令速查

```bash
# 只读：预检
node_modules/.bin/tsx tests/qax_server_signal/tools/preflight.mts
# 编译
node bin/gsts.mjs -c tests/qax_server_signal/gsts.config.ts --noinject
# 解码
node_modules/.bin/tsx tools/decode-gia.ts .scratch/qax-server-signal/dist/graph.gia -o .scratch/qax-server-signal/dist/graph.dec.json
# 从 GIL 侧回读图
node bin/gsts.mjs assets:node-graphs read --gil .scratch/qax-server-signal/work/step3-mounted.gil --graph 1073741825
# 信号注册表
node bin/gsts.mjs assets:signals inspect --map-id 1073741852
```
