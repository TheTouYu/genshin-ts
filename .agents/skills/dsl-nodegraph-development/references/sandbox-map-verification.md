# 不碰真实存档的信号/变量/节点图验证（沙箱地图副本）

> 2026-12-07 多人大厅图实测走通并固化。适用：**需要新信号 / 新自定义变量 / 新节点图，但还没拿到
> 用户对真实地图的写权限**时，先把整条链路在工程内副本上跑通，再一次性向用户申请落地。

## 一、搭副本（结构是硬编码的，别自创）

```text
<沙箱根>/BeyondLocal/<playerId>/Beyond_Local_Save_Level/<mapId>/<mapId>.gil
                       ^^ 缺 Beyond_Local_Save_Level 直接报错（resolveBase 拼路径写死）
```

从真实存档拷 `.gil` 进来即可；参考实现：`examples/tetris-lobby/tools/sandbox-init.mjs`（幂等）。

## 二、四步前置，全部只写副本

| 步骤 | 命令 | 备注 |
|---|---|---|
| 注册信号 | `assets:signals register --gil <副本> --write --name X --param a:int …` | **显式给 4 个 id**（send/monitor/server/client-script）；本类地图的自动分配实测报 `…must be distinct positive safe integers`（疑似 occupied 集含非安全整数 → Math.max NaN）。取 `inspect` 现有最大 id +100 起分配 |
| 声明自定义变量 | `assets:custom-variables --config <项目> --gil <副本> --write` | 读项目 config 的 `assets.customVariables`（target=player/prefab/character） |
| 建节点图 | `assets:node-graphs create --gil <副本> --write --name <图名>` | 输出 `graphId=` 要回填源码 |
| 挂节点图 | `assets:mounts attach <实体> --graph <id> --entity --gil <副本> --write` | 关卡实体才是执行层（不是 def 模板层） |

## 三、编译+注入+回读

```bash
GSTS_BEYOND_LOCAL_ROOT=<沙箱根>/BeyondLocal node dist/src/cli/gsts.js --config <项目配置>
node <项目>/tools/verify-graph.mjs                       # 结构断言（读 IR）
npx tsx tools/parse-gil-node-graph.ts <副本> --list       # 看注入后 nodes 数
npx tsx tools/parse-gil-node-graph.ts <副本> --graph <id> --full  # 看信号复合 generic= 是否指本图信号
```

`GSTS_BEYOND_LOCAL_ROOT` 直接指向 `BeyondLocal` 目录，比 `GSTS_LOCALLOW_DIR` 少拼一层
`miHoYo/原神`（中文路径在 MSYS 下易踩）。

## 四、批量注入的两个隐式行为（踩过）

1. **忽略 `config.inject.nodeGraphId`**：批量模式按 GIA 内 `g.server({ id })` 找目标图
   ⇒ 源码 id 必须是地图里那张图的**真实 id**（单文件注入才用 config 的 id）。
2. **注入会把目标图改名**成 IR 里的 `graph.name`：不显式给 name 时会变成入口默认名
   （如 `_GSTS_graph`），可能与地图里既有图同名 ⇒ 源码写 `g.server({ id, name: '…' })`。

## 五、产物确定性分层

- **IR（`dist/graph.json`）逐字节确定**：同注册表连续两次编译 sha256 相同。
- **GIA 字节不确定**：连续两次编译 sha 不同；decode 后差异**只有节点画布坐标 x/y**（布局随机抖动），
  节点/连线/信号/变量完全一致。
- ⇒ 结构断言读 IR；需要 GIA 级证据时做 decode 比对，**不要比字节**。
