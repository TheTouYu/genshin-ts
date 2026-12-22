# server-v14 服务端图部署与回读记录

> 当前地图 1073741834（UID 110170759）的构建、备份、存档散列和真机证据见[交接首节](../docs/HANDOFF-multiplayer-20261205.md)。下方 12 月 15 日各节仅记录当时的版本。

## 2026-12-22 基础图与存档扩展的离线复核

在隔离目录用 `--noinject` 编译服务端源码。基础图已包含 39 昵称请求，校验工具按信号名分别检查名单和常规转发。两种版本要各自配对对应的冻结 Save、Temp、IR 与 GIA。

| 输入 | A / B / C 根节点 | 变量节点 / 共享字段 | 检查入口 |
|---|---|---|---|
| 基础图，配对 v10.00 冻结候选 | 897 / 348 / 572 | 523 / 42 | `tools/check-budget.mjs`、`tools/verify-graph.mjs`、`tools/room-ir.test.mjs` 各接构建目录。用 `tools/verify-map.mjs` 核对候选 |
| 存档扩展，配对 v10.14 冻结候选 | 897 / 397 / 572 | 527 / 42 | [存档工具说明](tools/guide-archive/README.md)中的 `behavior.test.mjs` 和 `verify-map.mjs` |

两套回读均核对了执行边和数据边。基础图三份 IR 与冻结版逐字节相同，解码 GIA 后只见节点坐标和文件路径差异。此次未注入或启动游戏。后续写回须保留原结算图、存档分支和结构体引脚特化，禁止把基础图直接写回现役地图。

## 12-15 20:22 减负版与客户端共同写回

版本、双备份与源/目标 SHA 见[交接首节](../docs/HANDOFF-multiplayer-20261205.md)。`.scratch/v691-release/` 保留同批 IR 与 GIA，`verify-map.mjs` 第三个参数可指向该目录。真实目录回读 A/B/C 为 897/332/572 根节点，834 条执行连接和 2265 条数据连接逐端口通过；523 个变量节点无缺名，原结算、28 个复合和成就未动。用户重载后再核对日志。

## 12-15 减负版隔离副本（历史，未包含新版客户端）

现役保存后基线和副本 SHA 见[交接首节](../docs/HANDOFF-multiplayer-20261205.md)。在工作区副本替换 A/B/C，未改原结算、客户端及成就。执行与数据连线逐条核对，见[读数与复跑](../docs/perf-v691.md)。`verify-map.mjs` 会按 IR 中最长常量表设置 `--max-items`；默认预览 16 项不足以检验 19 项 `pidByBit`，不能只比前缀。后续部署必须另作候选，不能拿这个仅服务端的副本覆盖用户地图。

## 四图版已写回（2026-12-15 16:22:51，UTC+8）

- 写前 Save/Temp 同为 `b290d78b500a7d1c40e2dc18dd4e965facd01b1cc686a428eaf326c0098131ba`。本次备份 `.scratch/split3054/live-backup-2026-12-15T08-21-40-220Z/` 包含 Save、Temp 各自原件、GIP、全部 75 个外置文件、`manifest.json`、`writeback-record.json` 和 `readback.json`。回退前另核对并备份当时的地图，获确认后按原件逐一恢复 Save/Temp，不覆盖玩家资料或脚本。
- 用户确认后，直接复用 `.scratch/split3054/candidate-20261215-155640/` 已验版本，锁定两份地图并复查源哈希后写入。16:23:35 从真实路径回读：Save/Temp 同为 3513863 字节，SHA256 `26285754b6e3b2db8f2b6070f893e0d37147a8934f16dcc25042d68e52be9aeb`，与候选相同。文件头 0 问题，`gil-guard` 通过。未部署客户端。
- `actual-diff.json`：只改大厅和转发图，新增房间时钟，原结算图和 28 个复合记录不变；实体 `1094713345` 上四图挂载及 43 个关卡字段与候选一致。GIP、成就、73 项脚本注册记录、75 个外置文件均未变。`verify-live.log` 记录实图校验；当时无新试玩日志。

| 图（全部挂在关卡实体 1094713345） | 写前根节点 / 图变量 | 写后根节点 / 图变量 | 写后执行边 / 数据边 |
|---|---:|---:|---:|
| 结算 `1073741825` | 124 / 1 | 124 / 1 | 89 / 89 |
| 大厅 A `1073741827` | 1403 / 62 | 856 / 13 | 429 / 1115 |
| 转发 B `1073741826` | 502 / 37 | 440 / 23 | 167 / 451 |
| 房间时钟 C `1073741828` | 无 | 510 / 3 | 229 / 628 |

关卡实体另增 42 个 `tr14_` int（初值 0），保留 `tetris_dbg_level`。三张业务图 Set 节点合计 **515 → 411**，其中未接数据线的字面量零写入 **158 → 119**。包含图变量、局部和自定义变量，不包含列表成员修改。四图共扫描 567 个具名变量节点，缺名 0。旧版红框的三项是源码显式清零，不是编译器产生的空值；本轮未改通用编译器。

CLI 对最大图的 `gameNodeCount` 外推约 1583，`inCalibDomain=false`。同一工具对实测 3054 的旧图估为 2975；新值同样不能作为通过依据。

### 回归判据

| 问题 | 检查入口与时机 | 本次结果 |
|---|---|---|
| CLI 容错产图，广播循环缺结束口 | 编译后 `check-budget.mjs` 检查 TS 语法、图规模和完成口链 | 旧图语法错误且 n426 无完成口；新图完成口依次清三个目标、更新在线基线、打印一次、进入写桥循环 |
| 模型通过但实际指令可能丢包 | `room-ir.test.mjs` 解释编译 IR，不用手写房间模型代替 | 旧版 1/6；候选 6/6。含多收件人、同拍 ACK、首局 ID=1、20 拍 TTL、PID16、八人分队/掉线/回厅、长短包交替 |
| B 去掉重复赋值后转发是否串值 | `.scratch/split3054/compare-relay.mjs` 对照原 B 与候选 B | 8400 个输入事件、12550 次投递，输出和成就一致 |
| 图已生成但挂载、名称、连线或变量丢失 | `verify-map.mjs` 配对相同批次的编译产物与 GIL | 三张图全部 825 条执行边、2194 条数据边端口一致，无重复、无环；GIA 头、复合引用、CLI validate 通过 |
| 误写其它资源 | `.scratch/split3054/audit.mjs` 对比基线与副本 | 原结算图解析结果、成就、73 项脚本注册记录、75 个外置文件一致。现役哈希未变 |

## 历史：旧 A/B 版本（2026-12-15 06:21Z 写回，后被用户实测超限）

- A / `1073741827` `_GSTS_lobby`：**1403 节点、62 变量、694 执行边、1384 数据边**；局部 Get/Set 44/105，身份边 105、值边 128，坏线 0、未使用局部 Get 0。三张邀请列表 `invPack`/`invTgt`/`invTtl` 为 `IntegerList [0,0,0,1]`，有 4 个 `[0,2]` 循环。CLI `mainExpanded=1403`，`gameNodeCount=2975.1666666666665`（`inCalibDomain=false`，仅估算警讯）。
- B / `1073741826` `_GSTS_run`：**502 节点、37 变量、231 执行边、466 数据边**；CLI `mainExpanded=502`，`gameNodeCount=681.7121212121211`（`inCalibDomain=false`）。
- 现役 Save 与 Temp SHA256 相同：`d44694cd394c0771bf83f37cb08f69ef912dfe6a41a9123e6f9acfc934c348ce`。写后审计时 GIP `4598191e8b929f0b274333867d6dbdc3389b7be0a7f4d5970d70162df8874213` 未变（14:24 本地检测到游戏启动后 GIP 变为 `3cec0827a82ac1e883bd804b6c763b98f37f9bb930033bbd20adf0b5c67f7089`，Save/Temp 仍为 `d44694…`）；75 个外置 Lua、客户端脚本与成就均与写前备份一致。
- 写前旧现役 Save/Temp SHA256 为 `55041681c993415783cef177c35df43b92b3b02f165e569d8022d16537276438`（A 1976 / B 502），完整备份位于 `.scratch/var-budget/live-backup-2026-12-15T06-10-01-898Z/`（Save、Temp、GIP、75 个外置文件及 `writeback-record.json`）。
- 本轮注入在 ASCII 隔离副本 `.scratch/var-budget/live-inject-stage-2026-12-15T06-18-33-619Z/` 完成，日志 `.scratch/var-budget/stage-inject.log`；A/B 逻辑忽略布局位置后与冻结候选 `.scratch/var-budget/candidate-current-475de3f6a174/` 完全一致（该冻结候选 Save/Temp SHA256 为 `810d89fe9ae288d735b9ad947271d072889408781e63e9b12e8bf4e76d303fce`）。
- 客户端脚本保持写前原样：`BUILD_TAG = v6.89 · 12-14 20:12 3d0b5a65`，`MODULE_FP = a5a7834a`。`qxqy/v14-readback.mjs` 的图逻辑对比与 validate 通过，但在 `main_1` 处因 `device-package/inject-main.lua`（bbdf…）与现役脚本（2717…）不同而停止；写前备份与写后现役脚本哈希相同，属于写前已存在的部署包基线差异，本次未改客户端。
- 地图挂载实体仍为 `1094713345`；`assets:mounts list` 含图 `1073741825 / 1073741827 / 1073741826`。`assets:node-graphs validate` 对 A/B 均返回 `OK`。
- **尚未有本轮新版游戏日志**；最新 `3738` 属于足球游戏，不能为本轮作证。游戏内拒载、服务器内存提示与大厅行为仍需用户重载核验。
- 历史旧状态（2026-12-14，`03c71a37`）：A 1997/128/902/1710、B 502/37/231/466，Save/Temp `7a93e822…`；该记录已由本轮写回替代，仅保留作溯源。

## 编译与自动结构门

从 `workspace/tetris` 目录运行：

```powershell
node ../../dist/src/cli/gsts.js --config server-v14/gsts.config.ts --noinject
node server-v14/tools/check-budget.mjs
node server-v14/tools/verify-graph.mjs
node server-v14/tools/room-model.test.mjs
node server-v14/tools/room-helpers.test.mjs
node server-v14/tools/invite-slots.test.mjs
node server-v14/tools/room-ir.test.mjs
node qxqy/run-l0.mjs

# 只读复核冻结候选，不使用以后重编的 dist
$dir = '.scratch/split3054/candidate-20261215-155640'
$uidRoot = "$dir/BeyondLocal/110170759"
node server-v14/tools/verify-map.mjs "$uidRoot/Beyond_Local_Save_Level/1073741834/1073741834.gil" "$uidRoot/Temp/1073741834.gil" $dir
```

根仓 `npm run build`、工程 TS 检查通过；图结构 173/173、服务端模型 85/85、座次 24760、邀请 47891、IR 6/6、客户端 L0 67/67。IR 回放假定事件独立局部帧、计时器按实体广播和共享变量即时可读；不证明引擎时序或负载。

## 下一次受控重写流程

1. 先确认地图 UID、map ID 和现役图；如目标地图或工程状态与此记录不同，停止并重新核对。读取当前 Save/Temp 哈希并建立新的时间戳备份；不要复用本轮旧备份。

2. 从旧三图地图重新制备时，复制完整地图目录（含 `external_lua_file`）和 Temp 到本项目 `.scratch` 下的独立 `BeyondLocal` 层级。运行 `node server-v14/tools/prepare-room.mjs <副本BeyondLocal> <原SHA256>`。此命令只接受独立副本，创建并挂载 `1073741828`，注册 42 项共享状态，不会重置已有字段；若图号被占用、状态已存在或步骤中断，停止检查，不在残缺副本上重试。

3. 仅在子进程显式设置 `GSTS_BEYOND_LOCAL_ROOT` 为隔离副本原生绝对路径后，执行不带 `--noinject` 的编译命令，检查三张图均注入该副本并同步副本 Temp。按上节回读，再单独比较结算图、脚本、外置文件和成就。历史 `qxqy/v14-readback.mjs` 只覆盖 A/B，且部署包 `main_1` 与现役不同，不能代替此次检查。

4. 若原图已有 C 和 42 字段，跳过第 2 步的建图注册，直接使用新备份派生的隔离副本。每次写回前校验现役和候选 SHA；不一致则停。禁止仅注入 A/B 或用部署包覆盖客户端。写后核对真实 Save/Temp、四图挂载和全部非目标资源，并记录新哈希与备份。本次已执行，勿重放一次性写入脚本。

5. **本次下一步**：先重载，勿保存旧内存。新图在编辑器首次保存后，再核实四图、挂载、共享字段及脚本均保留、Save/Temp 一致。记录试玩校验器的最大展开数。取得新日志后检查 f22 首 30 秒（一次 room-boot、其后约 1Hz 的 room-tick）、f23 客户端版本与报错，再做邀请 TTL、同拍多目标、预约和八人验收。历史 3737 属于 v6.88，3738 属于其他地图。
