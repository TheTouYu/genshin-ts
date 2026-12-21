# 帮助进度存档工具

适用范围为「方块大战」1073741834 的 348 节点转发图。工具只在本项目 `.scratch` 下创建候选，禁止把生成的地图直接覆盖到现役路径。部署前仍须按 [INJECT.md](../../INJECT.md) 备份、锁定源文件、复核候选差异并回读。

## 从未配置存档的地图副本制备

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
