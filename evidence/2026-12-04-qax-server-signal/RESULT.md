# task-1 结果：C-SERVER-SIGNAL 最小服务端图（sendSignalToClientScript → 客户端 qax_pong）

日期：2026-12-04 18:10（宿主 E:/h/genshin-ts；游戏仓库 C:/Users/Administrator/Desktop/gf-wt/lua 只读参考）
任务板：task-1（owner=server-signal）。状态：**离线全绿**（编译 / decode wire / 候选注入链 / 回读验证）；
**活图未写、真机未跑**（按约束留给 Lead 在安全窗口与试玩里做）。

## 1. 一句话结论

为测试床 1073741852 产出最小服务端图 fixture（`tests/qax_server_signal/`）：图 id **1073741825**
（该图 root10 图数=0，宿主 `nextGraphId()` 分配）、11 节点、挂在关卡实体 **1094713345**，
包含两条客户端可观察的路径：

1. `whenEntityIsCreated` → `sendSignalToClientScript(qax_pong, 玩家, 1111)`（启动路径）；
2. `onSignal(qax_ping)` → `sendSignalToClientScript(qax_pong, 玩家, value+1)`（客户端回环路径，抗注册时序竞态）。

编译产物 GIA 4,208 B；decode 显示发送节点 genericId=`1610612738`（= qax_pong 注册表 clientScriptId）、
signalVersion=**3**（注册表条目版本，不是写死 5）、pins cpi 6/7/4；监听节点 genericId=`1610612742`
（= qax_ping monitorId）、cpi 13/44。候选链最终产物 sha `f8e81ff6…`，活图 sha 前后均为 `d2c59126…`（未写）。

## 2. 交付物（新增文件；唯一改动的既有文件见 §6）

```
tests/qax_server_signal/
  README.md                          runbook：preflight→编译→decode→候选链→写活图→回滚→真机判据
  gsts.config.ts                     独立编译配置（inject 指向 1073741852，只读注册表）
  src/graph.ts                       最小服务端图（GRAPH_ID=1073741825）
  tools/preflight.mts                只读 preflight（sha/图数/下一步 id/信号 schema；ok=false 即停）
  tools/inject-candidate.mts         候选注入（injectGilFile outPath；CLI 没有 --output 注入）
  client/server-signal-snippet.lua   客户端 handler + deferred 断言片段（Lead 集成进 qianxing/lua/tests）

evidence/2026-12-04-qax-server-signal/
  RESULT.md                          本文件
  README.md                          证据索引
  raw/compile.log                    编译日志（--noinject）
  raw/graph.gia + graph.dec.json     编译产物 + decode 输出
  raw/wire-table.md                  decode wire 核对表（逐节点 pin）
  raw/preflight-live.json            活图 preflight 读数
  raw/sha-chain.txt                  候选链 + 活图 sha 链
  raw/diff-step0-step3.json          活图副本 → 候选成品 的图/复合 diff
  raw/mounts-step3.txt               候选成品挂载调查（entity 1094713345 → graph 1073741825）
  raw/graph-read-step3.txt           候选成品从 GIL 侧回读（11 节点、信号 pin）
  raw/signals-step3.txt              候选成品信号注册表未变
  raw/candidate-1073741852-qax-server-signal.gil   候选成品（= step3，446,915 B）
```

## 3. 关键数字 / 证据链

- 活图：sha256 `d2c591266eff7cf6cb58fc38dbea51f76bf69e829b46370868c937b24b8a09ad`，445,133 B，root10 图数 **0**
  → 空闲服务端图 id **1073741825**（`nextGraphId`=DEFAULT_GRAPH_ID，preflight 读回，不猜）。
- 注册表（preflight 从 GIL 读，含 signalVersion）：
  - qax_ping send/monitor/server/clientScript = 1610612741/1610612742/1610612743/1610612737，version **3**，[value:int]
  - qax_pong send/monitor/server/clientScript = 1610612744/1610612745/1610612746/1610612738，version **3**，[value:int]
- 编译：`node bin/gsts.mjs -c tests/qax_server_signal/gsts.config.ts --noinject` → exit 0，
  `[ok] .../graph.gia (id=1073741825)`；GIA 4,208 B，sha `1bc9a9966c89efa2894867e22643cf0334752d959de0fac3160ef37526333f47`
  （build#1 = 候选链 step2 实际注入的那份，已存 `raw/graph.gia`；重编会变字节，见 §7.7）。
- decode：`tools/decode-gia.ts` → 11 节点；root.graph.relatedIds 含两套三件套 6 个 id；accessories=6（三件套 ×2）。
- 候选链 sha 链（全部在 .scratch/qax-server-signal/work/）：
  | step | bytes | sha256 |
  | --- | --- | --- |
  | step0 活图副本 | 445,133 | d2c591266eff7cf6cb58fc38dbea51f76bf69e829b46370868c937b24b8a09ad |
  | step1 空图占位 | 445,192 | 52c519b4aa63fafa9cd7ddc7d9345ec2f41fea0f961764b10cc33db5f4886791 |
  | step2 注入 GIA | 446,898 | ecbe9e98b82561937b39f3b001c997d0303cc9cbba375f12779d614f6fcc7dd5 |
  | step3 挂关卡实体 | 446,915 | f8e81ff64aed5d4390b2486d4d226907afafec6a05d512c61809cb78326d60a8 |
  | 活图（链后） | 445,133 | d2c59126…（未变） |
- diff（step0→step3）：graphs `added=[1073741825 _GSTS_qax_server_signal nodeCount=11]`、removed/changed 空；
  composites 8→8 unchanged。信号注册表 2 条 id 全同。
- 挂载：`target=1094713345 kind=entity graphs=1073741825`（entity 层才是执行层；关卡实体游戏开始自动创建）。

## 4. 复现命令（最短路径）

```bash
cd /e/h/genshin-ts
node_modules/.bin/tsx tests/qax_server_signal/tools/preflight.mts                       # 只读预检（ok:true 才继续）
node bin/gsts.mjs -c tests/qax_server_signal/gsts.config.ts --noinject                  # 编译
node_modules/.bin/tsx tools/decode-gia.ts .scratch/qax-server-signal/dist/graph.gia \
  -o .scratch/qax-server-signal/dist/graph.dec.json                                     # decode 核对
# 候选链（不写活图）：cp → assets:node-graphs create --output → inject-candidate.mts → assets:mounts attach --output
# 完整逐条命令见 tests/qax_server_signal/README.md §4，写活图与回滚见 §5。
```

## 5. 真机验收判据（Lead 发起）

- 服务端日志：`qax-server-signal-armed` ×1（图在跑 + whenEntityIsCreated 命中）、
  `qax-server-signal-pong`（收到客户端 qax_ping）。
- 客户端日志：handler 收到 `qax_pong` 且 `params[1]`：启动路径 1111；ping 回环路径 **42**（硬判据）。
- 转 supported 最低证据：客户端至少收到一次 qax_pong（优先 42）且服务端对应 marker 出现。

## 6. 宿主仓库改动说明（必须知会）

- **只改了 1 个既有文件**：`gsts.test.config.ts` 追加 1 行排除（与 `tests/client_script_signal` 同款约定），
  否则 `npm test` 会用主配置（inject 1073741848）编译本 fixture，因那里没有 qax_pong 注册而失败：
  ```diff
     '!./tests/client_script_signal/**/*.ts',
  +  // 独立 fixture：同样靠目标地图（1073741852）的信号注册表编译（见 tests/qax_server_signal/）
  +  '!./tests/qax_server_signal/**/*.ts',
  ```
  验证：fast-glob 模拟主配置 entries，改前命中 `tests/qax_server_signal/{gsts.config.ts,src/graph.ts}` 2 文件
  （238 命中），改后 0 命中（236 命中）。
- 其余全部是**新增文件**；未 git checkout/stash/commit/reset，未写活图 1073741852.gil，未改 game-forge 仓库。
- `.scratch/qax-server-signal/`（编译产物 + 候选链工作目录 + 生成 wire 表的小脚本）未入库。

## 7. 风险 / 未验证（同 README §8）

1. 客户端注册时序竞态 → 已用 ping 回环兜底，但**两条路径都还没真机跑过**。
2. client→server 的 **Lua** 形态（`game.ServerSignal('qax_ping')` → 服务端 `监听信号`）未真机实证
   （此前只有客户端图 20008 发信号的先例）；本图同时验它。若只出现 armed 不出现 pong，先查这条。
3. 目标玩家 = `EntityType.Player` 列表[0]，单人未验证多人。
4. 写活图链未在真图执行（按约束）；注入用与 CLI 相同的 `injectGilFile`，仅目标路径不同。
5. 写活图后 sha 不保证等于候选 `f8e81ff6…`，判据用结构（图/挂载/信号/composites）而不是 sha。
6. GIA 能否被编辑器加载未验；建议 Lead 写图后先在编辑器里打开该图核对节点显示。
7. **GIA 构建不是字节可复现**：同源重编只有节点 position 抖动（`gia_gen/basic.ts:194` 的 `Math.random()*10`），
   decode 结构相同但 sha 变。候选链 sha 表只在复用同一份 `.gia` 时成立；判据用结构/回读，不用 GIA sha。
   证据：`raw/gia-nondeterminism.txt`（build#1 1bc9a996… / build#2 7d2e1b7f…）。

## 8. 下一步建议（Lead）

1. 安全窗口写活图（README §5 四条命令 + maps:resync），写后按结构判据核对；
2. 在 qianxing/lua/tests 集成客户端片段（B/C 两条 case），或先用 D 的独立探针脚本跑一轮真机；
3. 一次试玩同时覆盖 C-SERVER-SIGNAL 与其他前提能力（C-TEXTMAP/C-ANIMATION/C-GLOBAL-VAR）；
4. 若 pong 回环不通，分诊顺序：客户端是否真的发 ping（客户端日志）→ 服务端是否收到（`armed` 之外是否
   出现 `pong` marker）→ 信号注册表 serverId/clientScriptId 是否被编辑器重写。
