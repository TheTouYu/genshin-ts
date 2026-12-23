# 帮助进度存档工具

适用范围为「方块大战」1073741834 的 348 节点转发图。工具只在本项目 `.scratch` 下创建候选，禁止把生成的地图直接覆盖到现役路径。部署前仍须按 [INJECT.md](../../INJECT.md) 备份、锁定源文件、复核候选差异并回读。

## 从 v10.17 的 430 节点转发图升级（v10.18）

保持当前地图的存档类型、五项成就、结算、大厅和时钟。把同版 Save 的副本与已核对的 `tick.json`、`tick.gia` 放在同一新目录。从本工程运行下面的命令，第二个目录提供签名锁定的 348 节点基线。只接受匹配的 430 节点源记录。后续再改歌单，应从冻结的输入重建音乐与存档分支，在届时现役图上逐项比对移植，勿把旧图或整份旧地图当成更新包。

```powershell
$a = 'server-v14/tools/guide-archive'
node "$a/guide-ir.mjs" .scratch/music1018-15c8/base.gil .scratch/v1000-release --resume
# 将输出目录填入 $dir，另执行本文下方的候选回读
node "$a/behavior.test.mjs" $dir
node qxqy/music-ir.test.mjs "$dir/run.json"
node qxqy/run-l0.mjs music
node qxqy/music-play.mjs .scratch/music-new
```

沿用下表的四个整数。只在首份本席 71 到达后写。先拆出音乐再验证旧外观和手册，旧档无曲目时从第一首开始。槽位由 [core_music](../../../lua/tetris/core_music.lua) 固定，1 至 53 已用，只可追加，调整歌单顺序不能重排槽位。换歌、停止及每过 5 秒合并进 56。按最近成功写入的位置恢复，手动选曲优先于迟到的读档。重复回执、还原壁纸不会重放。

| 字段 | 音乐使用位 | 永久位或掩码 |
| --- | --- | --- |
| flags | 30 为进度位 4 | 31 |
| found | 5–10 为曲目槽，29–30 为进度位 0–1 | 0x1ffff81f |
| read | 29–30 为进度位 2–3 | 0x1fffffff |
| order | 30 为进度位 5 | 0 |

四个字段均限制在 0 至 0x7fffffff。永久位以外覆盖写。停止用进度 63 保留原曲，播放进度为经过秒数整除 5。57 的 a、b 匹配歌单的曲号和毫秒，c 满足 0 ≤ c 且 5000c 小于曲长，服务端查浮点秒表将起点送入 597，终点保持整曲秒数。停止发 0、0、0。模拟器只核验请求，实际响声与玩家范围须在设备上确认。

## 历史布局 · 从已装 397 节点扩展的地图升级（v10.17）

先运行[早退候选](../early-exit/README.md)生成带新时钟的副本。只处理原件的 B，保留其余图记录及原生结构体声明。第二个目录须提供经过 SHA 校验的 348 节点基线 IR，时钟取输入副本同目录的 tick。示例路径均相对于本工程。

```powershell
$a = 'server-v14/tools/guide-archive'
node "$a/guide-ir.mjs" .scratch/early-exit-local/candidate.gil .scratch/v1000-release --profile
# 把上一步输出目录填入 $dir 后运行下文回读命令，再验证结算图和时钟记录
node server-v14/tools/early-exit/verify.mjs "$dir/1073741834.gil" .scratch/early-exit-local
node qxqy/music-ir.test.mjs
```

沿用 55 读、56 写、71 回执。玩家变量及四个整数字段保持原位，只有拿到本席有效首读才写。每人四份余额按 101 进制打包，低位起为纳西妲、刻晴、哥伦比娅、甘雨。角色编号固定为 1 至 4，0 为默认。

| 字段 | 位布局（最低位为 0） | 合并方式 |
| --- | --- | --- |
| flags | 0–4 教程，5–29 余额低 25 位 | 只对低 5 位做或，其余覆盖 |
| found | 0–3 永久拥有，4 新格式，5–10 保留，11–28 原发现 | 按位或 |
| read | 原 29 位已读 | 按位或 |
| order | 0–24 原装备和最近五条，25–26 余额高两位，27–29 头像或青睐 | 覆盖 |

v10.19 的青睐选择复用原档，不改服务端。默认从纳西妲起找首位可增长的角色，沿用旧编码。另选时，未佩戴头像用 order 的 27–29 位编码 5、6、7，分别代表刻晴、少女、甘雨。佩戴头像时仍写 1–4，在该头像已解锁且余额必为零的 101 进制位保存青睐编号 2–4，读取后恢复该位余额为零。满点和已拥有均跳过。改动前用 `node qxqy/run-l0.mjs quick_wallpaper` 验证 240 组拥有状态、头像、青睐与音乐进度组合。

只改 B 的 #353、359 写入上界和 #381、384 读回掩码。#370 必须仍为 31，否则旧余额按位或会退回已消费的点数。旧档迁移只为已装备且有对应手册记录的一幅补发所有权。模拟器覆盖错误席位、延迟首读、旧回执和重新进场。回退至旧客户端会丢失新格式信息，禁止分开更新。

#397 的空分支接 57。按座位与在场条件选择目标，曲号和毫秒数须同时匹配[歌单](../../../lua/tetris/music_catalog.lua)。0、0 停止，其他有效组合走 597 与 595。换曲目或时长须从冻结的 397 节点输入重建并重新核验同版 Lua 和 B。模拟器验证请求，不能代替设备听音。原信号按报文中的座位取人，缺少独立身份凭据，展示用途以外不要复用。

## 从未配置存档的地图副本制备（历史 348 → 397）

从 `workspace/tetris` 运行。下方示例使用冻结的旧地图验证工具，正式候选要把第一条命令的输入换成当轮备份。选择尚不存在的输出名。依赖根仓已构建的 `dist`、仓库跟踪的编辑器样本及同批三张业务图的 IR 和 GIA。

```powershell
$a = 'server-v14/tools/guide-archive'
node "$a/archive.mjs" .scratch/v1000-release/before/save.gil .scratch/guide-template.gil
node "$a/guide-ir.mjs" .scratch/guide-template.gil .scratch/v1000-release
```

第二条会打印新的 `.scratch/guide-ir-XXXXXX` 路径。将其填入下方 `$dir`。同一份副本作为两个输入仅用于离线验图，正式回读要分别传入 Save 和 Temp 两份路径。

```powershell
$dir = '.scratch/guide-ir-XXXXXX'
$map = "$dir/1073741834.gil"
$env:TSX_TSCONFIG_PATH = (Resolve-Path ../../tsconfig.tsx.json).Path
node "$a/archive.mjs" verify $map
node "$a/behavior.test.mjs" $dir
node --import tsx "$a/verify-map.mjs" $map $map $dir
```

- `archive.mjs` 用 CLI 创建四个整数字段。实测 `--archived` 只改目录不足以读回存档标志，所以再对齐实测样本的两份结构体声明、模板目录及启用标志。模板来源见根仓 `.scratch/editor-incremental-evidence/2026-09-16-struct16/raw/save-enabled.gil`，构建前校验 SHA。仅修改根字段 6、10、31，已有结构体或模板时拒绝重新创建。
- `guide-ir.mjs` 以现有地图中的拼装、拆分定义和信号表创建新分支。保留 348 个节点，仅在 #19 的否分支加一条出口，新增 49 节点。旧图版本由 IR 的 SHA 校验，历史 332 节点的 `server-v14/dist` 不适用。更新上游图时需要复核入口和协议后再更换基线。工具拒绝重复安装，后续部署须保留已装分支和模板，不能直接用未扩展的运行图覆盖。
- 复核时使用 `run.gia` 和 `run.json`。编译器的原始 `run.compiler.gia` 留作排查，含不兼容的通用具体化 ID。最终 GIA 依据 `src/compiler/ir_to_gia_transform/struct_pin_specialization.ts` 的编辑器差分规则，九个节点使用 `usingStruct`。CLI 会给出 9 条缺通用具体化 ID 的警告。专用核验另查九个节点、结构体 ID、参数类型、列表长度、拼装拆分定义及所有业务图执行边与数据边。

## 协议和验证边界

通过既有 `tetris_mp_msg` 发送，55 读取，56 写入，71 定向回执。回执沿用请求 `from` 和 `seq`，参数 e 为玩家号，f 为请求类型，g 为零。服务器对玩家自定义变量 `1_chip_1` 的第 0 项读写 `guide`。写后再读，前三项使用按位或合并，最近顺序采用最后一次有效写入。

| 参数 | 字段 | 接受范围 |
| --- | --- | --- |
| a | flags | 0 至 31 |
| b | found | 0 至 536870911 |
| c | read | 0 至 536870911 |
| d | order | 0 至 33554431 |

只处理编号为 1 至 16 的在场玩家。现有信号来源实体没有可靠的真机身份凭据，范围检查和位集单调合并不能阻止冒用编号解锁帮助。本通道只适合展示进度，不承载付费内容、排行或奖励。参见 [服务端数据约束](../../../docs/multiplayer-server-data.md)。

`behavior.test.mjs` 对实际产出的 IR 演算 117 次请求，从空列表起步，经长度检查后初始化一个零值结构体，假定写入后能立即读取。长度查询节点 #142 的结构体输入按 #128 的同类型引脚、相同反射表排列与具体化种类推导。读取自定义变量 #50 采用与 #22 对称的结构体参数定义。这两种节点均待实际编辑器样本复核。官方引擎的归档时点和自定义变量读取需要进游戏验证。检查首次回执、打开条目后回执、正常退出重进的位集和顺序，以及两个账号间的隔离。服务端发回 71 只能说明读回了当前值。
