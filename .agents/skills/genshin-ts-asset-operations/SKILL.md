---
name: genshin-ts-asset-operations
description: 在 Genshin-TS 中操作真实地图 .gil 的“资源”类资产：设置变量（assets:custom-variables / assets:level-variables，含全部类型与 dict）、挂载节点图（assets:node-graphs create + assets:mounts attach/list/detach + GIA 注入链路）、屏幕 UI 控件（assets:ui list/clone/create/update/template）信号（assets:signals inspect/register/update/repair）和**技能变量**（assets:skill-variables create/list，root15 type=30）。当用户提到“设置/写/改变量”“关卡变量”“实体变量”“dict 变量”“挂载节点图/把图挂到实体/图挂载/节点图挂载”“技能配置/技能资产/创建技能”“屏幕控件/UI 空间/UI 按钮/文本框”“信号注册”“**关卡成就/成就配置/极致成就图标**”“assets:xxx 写回”或任何需要修改 .gil 里非静态模型的资源数据时，必须使用本技能，即使没有点名“技能”。**写回/引用前的同类资产盘点同样走本技能**（`references/scripts/audit-map-assets.ts`，**从仓库根全路径调用**：技能变量配置 ID 段在位/空闲判定、单位状态是否已存在及其参数是否已配置）——凡涉及"技能变量 ID/单位状态 ID/状态配置/要不要请用户新建资产"的判断，先盘点再动手。它给出安全写回流程（快照备份→候选验证→回读→写回→报告备份路径）与各资源的 CLI 速查，让模型像做外科手术一样安全改真实地图资源。与 static-gil-model-builder（静态视觉模型/元件/装饰物）、gil-node-graph-editing（节点图内部读-改-写）、verify-injection（GIA 注入）、editor-incremental-gia-investigator（未知 wire 规则的编辑器差分）分工明确，不要混用。
compatibility: Genshin-TS repository with node, tsx, `gsts assets:*` CLI (assets:custom-variables / assets:level-variables / assets:mounts / assets:node-graphs / assets:ui / assets:signals), a user-verifiable real map .gil or fixture.
---

# Genshin-TS 资源操作（变量 / 节点图挂载 / UI / 信号）

> 最近校验：2026-10-17（技能族刷新 T01–T05：口径/命令面/权威指针/正向表述）

把“改 .gil 里的资源数据”这件事收敛成一条可复用的安全路径。它不是节点图内部逻辑编辑，也不是静态视觉模型拼装，而是以下四类资源操作：

- **设置变量**：关卡变量、实体变量、CustomPrefab/玩家/角色初始变量，含全部类型与 dict；
- **节点图挂载**：创建空图占位 + 把图挂到实体/元件（type 3 槽），并与 GIA 注入链路衔接；
- **屏幕 UI 控件**：root 9 屏幕空间控件（文本框/按钮）的 list/clone/create/update/template；
- **信号**：根图间事件信号的 inspect/register/update/repair。

这些命令修改 `.gil` 资产结构，**不等于** NodeGraph 注入、runtime createPrefab、编辑器导入或游戏行为。写回成功后必须把“写回成功”“编辑器可见”“游戏行为验证”分开报告，绝不互相冒充。


## 整文件重建红线（2026-10-24 事故，必读）

**任何"改 payload 再写回整文件"的命令，必须用 `src/injector/binary.ts` 的 `buildFile(payload, header)`**
（它写 hdr[0:4]=总长−4、hdr[16:20]=payload 长度）。自己 `Buffer.alloc(len+24)` + 复制旧前 20 字节 =
**头部长度字段停留在旧值** ⇒ 编辑器/游戏报「存档已损坏」，而 payload 里每条记录字节完全正确。

- 自检一条命令：`python3 tools/gil-header-check.py <file.gil>`（好文件应 0 问题；门禁 `gil-header-selftest` 已登记）
- 症状识别：用户报「存档损坏/地图损坏」时，先跑它，再怀疑 wire——**结构对 ≠ 文件对**
- 规则出处：`docs/game-engine-knowledge/gil-structure-semantics.md`「GIL 根与 GIA Root 的边界」（2026-08-05 闭合，2026-10-24 复发）

## 任务边界（先分流，再动手）

| 用户真正要的东西 | 入口 |
| --- | --- |
| 新建/改静态视觉模型、元件、装饰物、场景实体外观 | `static-gil-model-builder`（本技能只负责实体创建后的变量写入） |
| 读/改节点图内部逻辑（节点、连线、复合、参数） | `gil-node-graph-editing` + `gil-node-graph-reading` |
| 把编译出的 `.gia` 注入游戏 | `verify-injection`（注入前如需空图占位/挂载，看本技能「节点图挂载」） |
| 设置变量 / 挂载节点图 / UI 控件 / 信号 | **本技能** |
| 列出/解析用户地图的元件资源与摆放实体 | **本技能**（`assets:resources list`） |
| 创建/转化 静态/动态元件 | **本技能**（`assets:prefabs create [--static]`） |
| 未知 wire 规则 / 编辑器 A/B 差分 | `editor-incremental-gia-investigator`（本技能假设规则已闭合） |
- **UI 控件创建最小增量红线（2026-08-27 富版贪心事故后强制）**：
  - 任何 UI 控件创建实现，必须先有「编辑器能产生的最小形态」的完整 wire 知识（落盘到 ui-controls.md）；
  - 知识不足（记录标「待差分」/只有复杂样本）→ **禁止直接复用复杂样本 hex**，先申请用户做 10 秒编辑器最小实验（加最小控件→保存→提取 wire→落盘）；
  - 实现顺序 = 最小单元（1 个）→ 逐个加状态/页签项/内容组，每步候选验证 + 用户核验后再增量。**先把 1 个最小单元走通再扩展**：含多状态/多页签项/未闭合字段的「完整版」一次写回，会把未闭合 wire 一起带进真实地图。

## 启动路由

先判断目标资源类型，再选命令族：

| 用户意图 | 命令族 |
| --- | --- |
| 列出/解析 元件资源（root4 自定义定义 + root8 官方/静态实例）与摆放实体（root5） | `assets:resources list [--gil <map>]` |
| 创建自定义元件 / 静态元件 / 切换静态/动态 / 挂装饰物 | `assets:prefabs create [--static]` / `assets:prefabs convert` / `assets:aux attach` |
| 关卡变量（root5 关卡实体） | `assets:level-variables list\|create\|update` |
| 任意场景实体变量 / CustomPrefab / 玩家 / 角色变量 | `assets:custom-variables --entity <id>` 或配置 `assets.customVariables`（2026-09-04 起 **--entity 自动识别元件 root4 与场景实例 root5**，无变量组件槽时从零创建；配置 `syncInstances` 传导元件修改到引用实例——84819bb；注意：声明层级=客户端可见性决定因素，客户端要读的变量须声明在实例本层，见 client-nodegraph-development 三-9） |
| 把图挂到实体/元件，或查挂载关系 | `assets:mounts attach\|list\|detach` |
| 地图还没有目标图，注入找不到图 | `assets:node-graphs create`（空图占位） |
| 屏幕控件/UI 空间 | `assets:ui list\|clone\|create\|update\|template` |
| 信号注册/更新/修复/检查 | `assets:signals inspect\|register\|update\|repair` |
| 阵营（关卡阵营表 / 实体或页面实例的阵营值） | `assets:factions list\|get\|set`（wire 见 [factions.md](../../../docs/game-engine-knowledge/factions.md)） |
| 关卡成就（普通成就五字段 + 极致成就名称/内嵌图标） | `assets:achievements list\|apply --spec <json>`（wire 见 `docs/game-engine-knowledge/gil-editor-assets-semantics.md`「关卡成就」节） |
| 技能配置创建/列出（36/6/28 模板×普通/瞬发+绑定） | `assets:skill-config create\|list`（详见 reference 速查；28 模板固定模型遗迹守卫 10005001、root20 联动；28+普通 仅 list） |
| 技能变量（root15 type=30） | `gsts assets:skill-variables list --gil <map.gil>` / `create --id <id> --name <名> [--output <候选> | --write]`（段起点 1207959553 顺延；2026-10-24 编辑器验收通过，root6/root21/root46 都不用写） |
| **写回/引用前：盘点地图既有同类资产**（技能变量段真实边界、单位状态是否已存在及其参数态） | `npx tsx .agents/skills/genshin-ts-asset-operations/references/scripts/audit-map-assets.ts <map.gil>`（只读；2026-09-04 票 20 E0 沉淀） |

命令细节与 dict 编码见 [references/asset-cli-reference.md](references/asset-cli-reference.md)。

## 通用安全写回流程（所有资源操作共用）

> **本节是全项目「写回安全门」的唯一权威**（2026-10-17 归一）：其它技能写自己的领域特化（模型拼装/节点图/UI/变量），通用七步以本节为准并引用本节；改通用门只改这里。

CLI 的 `--write` 不是“自动安全”的免检口。每次都按同一顺序走：

0. **地图定位（资产任务第一步，2026-09-03 用户点名固化）**：`node ./bin/gsts.mjs maps` 一次列出全部游戏地图+目录——**先按当前系统定位存档根**（2026-11-25 起 **Win11 原生**）：`GSTS_LOCALLOW_DIR=<用户>\AppData\LocalLow` ⇒ `…\miHoYo\原神\BeyondLocal\<uid>\Beyond_Local_Save_Level\`（uid=110170759；有 `LOCALAPPDATA` 时可省，CLI 自己推），Temp 在同级 `..\Temp\`；**游戏装在哪个盘不代表存档也在那**。`node_modules` 是 Linux 装的时候裸跑 CLI 还须给 `ESBUILD_BINARY_PATH`（同版本 win32 esbuild；football 用 `examples/football/gsts-win.mjs`）。**Linux/wine（2026-10-12～11-20，历史）**：`export GSTS_LOCALLOW_DIR=/home/h/.local/share/anime-game-launcher/prefix/drive_c/users/h/AppData/LocalLow`；`/mnt/wingames` 是只读旧 Windows 镜像，**不要写**。新版地图是子目录式 `Save_Level/<id>/<id>.gil`＋同级 `external_lua_file/`（跨机搬运见 `lua-2d-ui-game-build` 的 `12-deploy.md` §6）。**禁止 glob 摸索地图路径**（09-03 实证白耗多轮）。tsx 沙箱故障（`Cannot resolve tsconfig`）时 `node ./bin/gsts.mjs`（不走 tsx loader）是稳定替代通道。
1. **只读盘点并锁定源 SHA**：`sha256sum <map.gil>`，导出当前相关资源（变量 `--list`、挂载 `assets:mounts list`、UI `assets:ui list`、实体 `assets:entities --format json`），确认目标 ID 空闲、类型/容器正确。ID 分配遵守 `static-gil-model-builder` 的 ID 纪律（新元件/实体 ID 必须 ≥1077936129，且 root4/5/6 双查）。
1b. **"要用户在编辑器新建 X"前先跑同类盘点（2026-09-04 票 20 E0 实证，省一轮用户动作）**：
   `npx tsx .agents/skills/genshin-ts-asset-operations/references/scripts/audit-map-assets.ts <map.gil>` 只读输出 A) 技能变量配置 ID 哪些在位/
   哪些空闲（字节命中 1 次=仅声明零引用=可用；≥2 次=已被他图引用勿复用）B) 单位状态资产的
   配置 ID / 名称 / 效果 ID / **关键参数是否已配置**。E0 原计划请用户新建「定时触发技能」状态，
   盘点后发现**地图里已存在**（id=1077936132）只是参数为空 → 用户动作从"新建+配置"降为"配置 3 项"，
   并顺带暴露该状态指向**槽位 12**（不是常规槽 1）的错配——若直接按槽 1 装配，定时触发找不到技能
   = 结构层全绿、游戏里什么都不发生的静默失效。**计划让用户动手之前，先证明那个东西真的不存在。**
2. **生成候选（优先 `--output`）**：先不直接写源，用 `--output <new-file>` 生成不存在的候选，独立回读候选，确认只出现计划字段。
   - ⚠️ **`assets:entities` 子命令红线（2026-10-12 足球 v3 A 批实证，已回灌 CLI fail-closed）**：
     import 必须写全 `assets:entities import --entities <file>`——**无子命令=只读 export**，
     旧版会把 `--entities`/`--write` 静默忽略并 exit 0（零写入零备份，误判已写入；新版直接
     报错指路）。import 的 `--output` 生成 **GIL 候选**（与 static-assemblies/terrain 一致，
     可独立回读）；export 的 `--output` 才是导出实体 JSON。真写入判据=输出含
     `writePerformed=true` + `backup=` 两行。
    - ⚠️ **验证管道红线（2026-10-12 足球白模误报复盘，CLI 无罪）**：`assets:static-assemblies`
      的 `--output` 与 `--write` 在 ID 冲突上**同口径 fail-closed**（assertIdsFree 双路径生效；
      报错已含修复指引——换 ID 段/staticPrefabUpdates/回滚重写）。当日"写入成功"误报的真凶是
      **shell 管道**：grep 过滤吞掉报错行 + `&&` 链断后 `;` 尾巴无条件执行 + 空变量 sha256sum
      打出无关文件哈希被误读为候选 SHA。脚本化验证规范：①报错敏感链禁止裸 grep 过滤；
      ②**落盘判据=字节级验证**（grep 目标值如配色 ARGB varint，旧值应归零——结构回读计数
      不区分新旧内容）；③机器验证用 `--format json`（结果 stdout/日志 stderr 分流）。
    - ⚠️ **`static-assemblies` 子命令的 `--output` 语义分叉（2026-10-13 v3 球资产实证，白跑一轮）**：
      `plan --output` 写的是**计划 JSON**（`{"assemblies":[...]}` 计划书，非 GIL）；要**候选 GIL**
      用**默认模式**（不带子命令）+ `--output`。另：`structureFile` 与 config 内联 `components`
      **互斥**——用 structure JSON 拼图元时，组件必须写在该 JSON 的顶层 `components` 字段（与 `items` 平级）。
    - 📌 **实体层组件回读覆盖面（2026-10-13 补）**：`gil_entities.ts` 的 `decodeComponent` 已补 type12
      （命中检测）——此前只认 9/4/27/28/38/17，**实体面看不到命中区**（定义面 `static_assembly/export.ts`
      一直认）。排查"组件没写进去"时先确认解码器覆盖面，别把回读缺口当成缺槽；三层槽真值可用
      `.scratch/football-v2/tools-slot-sig-v3.ts` 直接读 `类型码/启用:槽字节数`。
3. **展示安全门并取得确认**：真实既有地图写回前展示 目标地图/路径、源 SHA、候选 SHA/大小、目标 ID、修改范围、备份位置、回滚方式。用户已明确给出“直接写/用 --write”的指令时，可把该指令作为本轮确认。
4. **`--write` 写回**：CLI 自动在同级 `.gsts/backups/` 建带时间戳备份并校验源 SHA；记录备份路径。**批量撤销已写回内容 = 恢复最早备份**（第一个时间戳 .bak=写前原状，恢复后按新方案重写），禁止手写 wire 删除脚本（09-03 实证驯化两轮未成，恢复路径 1 分钟搞定；CLI 变量操作全 upsert 无删除命令）。
5. **写后独立回读**：用与写前相同的只读命令回读，对比只差目标字段；写后 SHA 不等于写前，且等于写回产物。**对比工具输出先 diff 看差异本质再定性**——`node-graphs read --json` 含 `"gil"` 源路径字段，直接 sha256 对比会假报"图被改动"（09-03 实证，须 `grep -v '"gil"'` 排除）。
6. **写回后提醒用户重载地图（勿主动保存旧内存）**：磁盘写回**不需要**游戏/编辑器先退出；唯一覆盖风险是运行中编辑器/游戏**主动保存旧内存**（写后“变更消失”的已知根因）。写回后先核对 hash 是否等于写回后 hash；若编辑器已加载旧图，请用户重载地图后再看/再保存，不要用旧内存保存覆盖。
7. **分层报告**：`候选就绪` → `写回成功` → `编辑器可见/游戏核验`，前一层不能冒充后一层。

> 为什么不能跳过候选回读：CLI 成功只证明字节写进去了，不证明结构语义正确（例如 definitionId 不在 root4、关卡实体被手动 import、dict marker 推算错）。独立回读是唯一能挡住坏写回的低成本检查。

## 整图级写回安全门（2026-10-24 存档损坏事故固化）

删/改**整批 root9 记录**（清理 UI 残留、批量剪枝）属于高风险写回，必须过四道门：

1. **先跑检查器**：`python3 tools/gil-guard.py <map.gil> [--temp <Temp/x.gil>]` —— 检查信封长度、root9 字段序
   （`501` 索引在前、`503(varint)` 在后）、`501` 是**森林根集**（不是记录清单，写成全量会损坏存档）、
   `f503` 子引用闭合（忽略 `0` / `0xFFFFFFFF` 哨兵）、Temp 同步。
2. **只剔 id，不碰小序号**：`f503` 列表里混着**索引/槽位**（值 < 1073741824），按"已删 id"过滤时必须
   `x < 1073741824 or x in KEEP`，否则记录内部结构坏。
3. **Save_Level 与 Temp 双写**：`Beyond_Local_Save_Level/<mapId>/<mapId>.gil` 与
   `BeyondLocal/<UID>/Temp/<mapId>.gil` 必须同 sha（编辑器读 Temp；2026-08-09 既有规则）。
4. **逆运算对拍（最强）**：在一次性新图上「建图 → 加对象 → 用同一逻辑删掉 → 与原文件字节相等」，
   逐字节还原才算逻辑成立；做不到就别写真实地图，改由编辑器手动删。

## 分域操作

### A. 节点图挂载

“挂载”= 把一张已存在的节点图接进对象（实体/元件）的 type 3 槽；它和“注入 GIA”（把图写入 root10）是两步，但生产流程经常串联。

标准链路：

```text
确认目标图存在 → assets:node-graphs create（缺图时建空占位）→ assets:mounts attach
→（需要 GIA 时）verify-injection 单文件注入 → 回读挂载关系 → 用户游戏核验
```

- **🔴 挂载层级决定是否执行（2026-10-25 真机实测；这条是本域最容易静默失手的一步）**：
  - **只有 entity 层被执行**：`kind=entity`（root5 `f6`，场景实体**实例**：玩家角色 / 普通实体 / **关卡实体**）→ 场景执行；`kind=def`（root4 `f7` + root8 `f6`，元件**模板定义**）→ **写了也不会被场景执行**。实测对照：`assets:mounts attach 1090519041 --graph 1073741825 --def` 回显 `target=1090519041 kind=def graphs=1073741825`，**试玩无任何图日志**；用户在编辑器里把同一张图挂到**关卡实体 1094713345**（`kind=entity`）→ 图执行、官方结算页正常弹出。
  - **同一 id 在两个命名空间都存在，回显看不出挂错层**：`1090519041` 既是「角色编辑实体」的定义（root4）又是场景实体（root5）；两层挂载槽**字节完全相同**（`08036a11 0a0f 0a0d 0801 108180808004 a81fa09c01`），所以"挂对了但挂在另一层"从命令输出上毫无异常。2026-10-25 起 `mounts list`/`attach`/`detach` 默认把两层都打出来并附 `[note] … exists in both namespaces`；def-only 挂载会打 `[warn] … mounted only on the def layer`，`attach --def` 还会打「NOT executed in play」+「该图没挂到任何场景实体」两条警告。
  - **字节对拍（同一轮取证，地图 hl `1073741834` 的拷贝）**：CLI `--entity` 产物 root5 `1090519041` 记录 sha `5e43cd0a6ab0b7ec`、size 1014，与用户编辑器成功版同记录**逐字节相同**；关卡实体 `1094713345` 的 entity 记录 sha `a08972c219694556`、size 206 在编辑器态与我方基线一致；CLI `--def` 产物 root4 记录 sha `53a871d464b3a905`、size 1001 也与编辑器产物相同。⇒ **两层的 wire 都对，差别纯在"哪一层被场景执行"**——这不是编码 bug，是层级选择 bug。
  - **服务端图推荐挂关卡实体**（全局宿主）：用 `getListOfPlayerEntitiesOnTheField()` 自己在图里取玩家，不依赖某个具体角色实例，多人语义也更可控。
  - **目标 id 只存在于 entity 命名空间时（如 `1094713345`），`--def` 直接报错** `[error] record 1094713345 not found in root 4`——看到这条就说明该挂 entity。
  - 回归：`npx tsx tests/gil_graph_mounts.ts` 断言 entity 挂载产物被 `mounts list` 读为 `kind=entity graphs=<gid>`、detach 后回到原列表，以及 `--def` 的三条警告都在。

- 缺图时先 `gsts assets:node-graphs create --gil <map> --name <name> --write`（图 ID 自动分配，从 1073741825 起；注入报 `target NodeGraph not found` 就用它补占位）。
  - **⚠️ create 是 max+1、不复用空洞（2026-08-23 实证）**：删除的主图 ID（如 1073741825）重建时会跳过，分到更大的新 ID（如 1830）。
    .gia 内嵌图 ID，必须**同步改 DSL g.server({id}) + 配置 inject.nodeGraphId + 重新挂载**到新 ID；旧挂载需用编辑器清理残引用。
  - 多图协作首选**单信号 + op/val 参数**（2026-08-23 实证），少建多个信号；根图事件回调改变量用高层 `f.setNodeGraphVariable`。
- 挂载：`gsts assets:mounts attach <target-id> --graph <gid> [--entity|--def] --gil <map> --write`；`list [<target-id>]` 查挂载关系；`detach <target-id> --graph <gid>` 卸下（最后一条卸完保留空 `08036a00` 槽）。
- **挪挂（A→B 实体）两步候选链（2026-09-03 足球 R2.2 实证）**：`detach A --graph G --gil <map> --output cand1` → `attach B --graph G --entity --gil cand1 --output cand2` → 回读 cand2 挂载关系 + `node-graphs read --json`（排除 `"gil"` 源路径字段）与原图 **CMP-SAME 零改动验证** → 两步 `--write`（各自动备份）→ 写后 SHA==cand2 → Temp 同步双 SHA。挪挂改变图内 `getSelfEntity()` 语义（A→B）——挪前核对 B 上既有图的**定时器名单制分发**（A/B 两实体全部 whenTimerIsTriggered 的 else 均空才不串扰）。
- **⚠️ 写回不同步 Temp=修复被引擎会话洗掉（2026-10-12 足球 1825 实证，票 24 §6 def 移植消失案）**：/tmp 脚本只写 Save_Level（终态 a3703aad）未同步 Temp → 用户下次进图，引擎从 **Temp 旧副本**（425a9ffc 态）加载地图，退出时双地址回写 → 磁盘终态变 e6c4688d，§6 修复无声消失，且引擎回写把 basicMotion 槽 9B 规范化为 11B（回写非纯回放）。**任何 .gil 写回（含自写工具脚本）最后一步必须 copy 到 `Temp/<mapId>.gil` 并核对双址 SHA 一致**；assets_* 命令的 --write 已内置，绕过 CLI 的脚本要自己做。
- **挂载目标优先级：关卡实体 > 普通场景实体**。关卡实体（`1094713345`，官方 defId=10003004）由游戏运行时默认创建、**已存在，可直接 `attach --entity` 挂它**（2026-10-25 用户编辑器实测：挂这张图能正常执行）；**禁止手动 `assets:entities import` 新建一个关卡实体**——手动加出来的会导致游戏"地图异常"。要自己造挂载对象时用 `assets:entities import`/`static-assemblies` 建普通实体。
- **特殊实体挂载（玩家/角色模板，2026-08-30 用户编辑器教学差分实证）**：玩家模板 1086324737（root4 def + root5 九副本 737–745）/ 角色编辑实体 1090519041（def + 实体）；挂载条目 wire = `{1:1, 2:图GID, 501:20000}` 与普通实体同构（root5 f6 / root4 f7）。**编辑器挂模板 def = root4 f7 + root5 全部副本 f6 自动同步**；CLI `--def` 只同步 root8（元件）**不同步 root5 副本**——复现编辑器形态须 `attach --def` + 循环 `attach --entity`（每副本）。事件定向：`whenSkillNodeIsCalled` 需挂角色侧（详见 graph-mounting.md「特殊实体的节点图挂载」）。**注意：root5 副本才是执行层，root4/root8 只是模板**（见本节第一条层语义）。
- 多人语义：挂到玩家/角色实体上的图按玩家分别执行；需要“全局只执行一次”时自行加去重门控，不能默认一次。
- **玩家/角色实体变量 = 资产侧模板同步（2026-08-29 矩阵批次 11/12 实证）**：编辑器修改任一玩家实体
  变量 → 自动同步全部玩家实体副本（本地图 9 个 1086324737–745，entry 字节相同 = 模板复制）；
  CLI 写玩家实体后若需全副本一致，须自行逐个同步（CLI 无编辑器式自动同步）。**资产侧同步 ≠
  游戏行为**（运行时对实际玩家 1~8 人全生效、挂载图 per-player 触发 = L4 用户核验，见 variables.md）。

### A2. 元件/实体资源列出与静态/动态元件

- **列出/解析用户地图资源**：`gsts assets:resources list [--gil <map>] [--format json]`
  - `prefabs`：**元件资源** = root4 自定义定义（`custom-definition`）+ root8 官方/静态实例（`official-instance`）
  - `entities`：**摆放实体** = root5 场景实体
- **概念语义（2026-08-20 用户澄清，核心）**：定义（root4）= 元件本体；元件页面模型（root8）=
  可视化编辑辅助（不渲染到场景，删了定义仍在）；场景实体（root5）= 引用定义。
  UI"静态元件"分类 ≠ wire 无组件（纯静态类型保留组件槽）；"切换静态"才删组件槽。
- **静态 vs 动态资源（2026-08-20 用户实证）**：
  - 动态资源可转换为静态资源；静态资源**只支持基础 缩放/位置/旋转**，**不支持组件、变量、高级功能**
  - **切换静态**（`convert --static`）= 删组件槽（定义 f8/实例 f7/引用实体 f7）+ 名字槽 f11 加 `{f2:1}`；
    **切回动态** = 恢复 6 个官方默认组件槽 + 删标记
  - 静态元件（root8 实例）记录**无 f7 组件槽**（约 409B），root6 注册表登记 **type 400**（场景实体为 type 200）
  - 因此：静态资源实体**不要设变量/组件**；动态资源实体才可设变量
- **创建/转化元件**：
  - 动态/自定义元件：`assets:prefabs create --base <官方ID> --id <new>`（root4 定义 + root6 type6 登记）
  - 静态元件：`assets:prefabs create --static --base <官方ID> --id <new> [--name <n>]`（root8 页面模型）
  - 切换：`assets:prefabs convert --id <prefabId> --static|--dynamic`（定义/模型/实体联动；定义-only 也支持）
  - **批量更新（2026-08-22 五轮差分闭合）**：`assets:prefabs update --id <definitionId> [--force]`
    - 语义：改 root4 定义（元件本体）→ 同步 root8 实例（所见即所得）+ 所有引用该定义的 root5 实体。
    - **默认差异化保留**：实体独属修改（加组件/改属性/transform）不被覆盖；`--force` 才强制覆盖。
    - **三层独立副本铁律**：root4 定义 f8 / root8 实例 f7 / root5 实体 f7 是**三份独立副本**，
      编辑器操作只改目标层、**不自动同步**（改"元件面板"→写 root8；改"场景实体"→写 root5；
      root4 定义在编辑器里不被直接编辑）。游戏实际读取 root5 实体 f7。
    - **差异化保留 = 字段级差异（无 override 标记）**：实体独属修改 = 实体 f7/f6 与定义 f8 的差异；
      加组件 = 实体 f7 多一个组件槽；改属性 = 实体 f7 内容变；移动 = 实体 f6 变。
      transform（f6）永不参与同步（实体摆放坐标独立）。
  - 挂装饰物：`assets:aux attach --host <实体|定义|模型ID> --resource <装饰物资源ID>`（root27 aux + 宿主 f501）
- ⚠️ `assets:gadgets` 的 `list_id` **不是游戏元件 ID**（如 `1000218`≠`20001219`），需要映射表；映射样本见 `~/genshin-ts-evidence/toolchain-gaps/1073741896/raw/gadget-mapping.md`，不可直接把 list_id 当 definitionId/resourceId 写实体。

### B. 设置变量

变量按作用域分实体级 / 节点图级 / 局部；本技能只做**实体级/关卡级/初始变量**的 .gil 资产读写，不碰节点图内部局部变量。

- **⚠️ 预注册前置（2026-08-30 定规）**：DSL（`setCustomVariable`/`getCustomVariable`，尤其客户端图读取）
  使用的自定义变量**必须先在本节 CLI/API 预注册定义再进 DSL**——官方文档要求变量已存在，且 3007
  日志实证动态创建的变量客户端图读不到（无 OUT 帧）。红线细节、新地图玩家模板前置步骤与 API 入口
  见 `references/asset-cli-reference.md` §1「预注册前置红线」。
- 关卡变量：`gsts assets:level-variables create --name <n> --type <t> [--value <v>] [--entity <id>]`（默认关卡实体 1094713345）；`list` / `update` 同理。
- 任意场景实体变量（含新建实体）：`gsts assets:custom-variables --entity <id> --vars "name:type=value;..." --write`，回读用 `--list --format json`。declaration 是 upsert：同名同类型更新，缺失追加，不会动其它变量。
  - **每条 entry 必须带 `=值`（09-03 实证）**：`name:entity` 无值形态报 `invalid --vars entry`；entity/guid 等引用型写 `name:entity=0`（0=空引用占位，运行时由图 `setCustomVariable` 动态赋值——实体 GUID 不硬编码进资产初始值）。
  - **CLI 无变量删除命令**（全 upsert）——需要撤销时走通用流程 step 4 的最早备份恢复，勿手写 wire 删除。
- **删变量 / 删脚本条目（2026-10-30 新增，清理死资产用）**：
  `gsts assets:custom-variables --entity <id> --delete "a;b" [--output x.gil | --write]`
  ——按名字删容器条目后重建容器（拒绝删空：至少留一个变量）；
  `gsts assets:scripts remove --script <guid> [--force] [--output x.gil | --write]`
  ——删 f50 登记表条目，**默认拒绝删除仍被挂载的脚本**（先 `assets:scripts unmount`），`--force` 才强删；
  删图用 `assets:node-graphs delete --graph <id> [--write]`（默认 dry-run）；
  **2026-10-30 起它扫 root10 全部桶**（f1 服务端图 / f4 旧渲染碎片 / f2 元记录），
  不再只认 f1 —— 老图删不掉时先看它是否在 f4；删完核对「图 id 的变长编码在原图里出现 0 次」。
  三者都在写回前给出 `sourceShas/candidateShas`，配套 `tools/gil-guard.py` 复核。
- **死资产普查一条命令**：`gsts assets:mounts list --map-id <id>`（不带目标 id）= 全量普查，
  打印全部图 / 定义 / 场景实体及其挂载，末尾还有 `graphs not mounted anywhere` 清单 —— 
  排查"未服役的图"先用它，不要逐个实体 `mounts list <id>`（26 个实体 = 26 次调用）。
- 元件/玩家/角色初始变量：`gsts.config.ts` 的 `assets.customVariables` 声明，`assets:custom-variables --write`（无 `--entity` 时走配置路径）；`syncInstances: true` 会补齐明确引用模板的实例容器（玩家模板通常需要“顶层定义 + 实例容器同步”两处都写才可见）。
- **推荐串联**：`assets:entities import` 建实体（自动继承元件定义变量容器）→ `assets:custom-variables --entity <id> --vars ...` 写变量 → `--list` 回读。
- dict 语法：`name:dict=k1=abc&k2=[a,b]&k3=[1.5,2.5]&k4=[1,2,3]|4,5,6`；dict 值支持 str/int/float/str_list/int_list/bool_list/float_list/vec3_list。marker 公式与完整表见 reference。
  - **int key 已支持（2026-08-29 证据复核）**：纯数字键自动解析为 int key（`dictKeyOf`，f13 编码，marker keyBase=int=40）；
    编辑器真实样本已锁定 marker：(3,3)=43、(3,11)=56、(6,3)=63、(6,11)=76（after-dict-keytypes/int-key-dict/int-values，2026-08-18）。
  - **一个字典 = 一种键类型 + 一种值类型（fail closed）**：混合键/混合值类型会被拒绝（`assertUniformDictPairs`），
    不再静默生成 f503/f504 与个别 pair 不一致的畸形 wire。

### C. 屏幕 UI 控件（UI 空间）

屏幕控件在固定屏幕坐标空间，不在 3D 世界；**按钮事件只有挂载在玩家模板/玩家实体上的节点图能收到**
（2026-09-05 用户实测修正：不是角色侧；玩家图收到后再转发给角色/其他实体）。

- `gsts assets:ui list --gil <map> --format json`（枚举 root9 控件）
- `gsts assets:ui clone <source-id> --id <new-id> [--name <n>] [--donor-gil <file>] --write`
- `gsts assets:ui create --type textbox|interactive-button|custom-button --id <new-id> [--name <n>] [--content <text>] [--position <x,y>] [--size <w,h>] --write`
  - ⚠️ **create 只给“编辑器默认形态”**：自定义按钮目前只有一个常态素材组 + 文本；要用于交互/技能还缺
    **按键类型（交互事件/技能/道具）、技能槽位/冷却、键鼠/手柄映射、是否可点击、悬停/按下/禁用素材**
    等基本配置，需在编辑器或后续 CLI 补齐；`assets:ui list` 的 props 目前也不解码这些字段（只列几何/文本/状态素材）。
- `gsts assets:ui create --type image --id <new-id> --asset <素材索引ID> [--layout <布局ID>] [--name <n>] [--position <x,y>] [--size <w,h>] --write`（官方预制图片控件引用素材；`--asset` = 素材库容器 ID，见 `assets:library-inject`）
- `gsts assets:ui update <control-id> [--name|--content|--position|--size] --write`
- 模板：`gsts assets:ui template list|clone`（复用已存在的控件组模板）。
- position 是屏幕中心偏移、size 是宽高（像素语义）。控件只做资产写回；显示/隐藏/禁用运行时行为、按钮事件如何进玩家节点图，属于节点图/运行时逻辑，不要混写进静态资产步骤。
- **选项卡组件（tabBar，type 17）标准配置流程**（2026-08-22 足球事故反馈，非配不可测）
  - **命令**：`gsts assets:static-assemblies tab-options <instance-id> --name <预期组件名> --options <a,b,c> [--region-type box|sphere + --region-size/--region-radius + --region-center] --write`
  - **region 是生效范围**：选项卡只在玩家**进入 region** 时才显示。球体示例（rubik-2x2）`--region-type sphere --region-radius 3 --region-center 0.1,0,0`；盒体用 `--region-type box --region-size w,h,d --region-center x,y,z`。
    不配 region 时游戏可能给默认 1×1×1 盒且回家时仍不显示——**必须显式**。
  - **options**：最多 10 个（multiple_branches 上限），超 10 必须拆成多个 tabBar。
  - **三件套缺一不可**：实体上的 tabBar 组件配好（上）+ 节点图 `gsts assets:mounts attach` 挂到该实体 + `whenTabIsSelected` DSL 已写——缺任何一件游戏内点不了。
  - **验证**：`assets:static-assemblies inspect <id>` 可见 `components[0].type === 'tabBar'` + region 字段完整；再进编辑器目视「点击或进入 region 有选项卡浮现」才算完成（**不能只靠 `mounts list` 显示挂载就交付**——2026-08-22 实证）。
  - **tabBar 三层副本（2026-08-22 魔方"改了元件但游戏没生效"实证）**：tabBar 组件槽在 GIL 里有**三层独立副本**，`tab-options` 命令**三层都写**（已修复，勿再只改一层）：
    1. **root4 元件定义**（f8 组件槽）——元件本体；
    2. **root8 元件实例**（f7 组件槽）——编辑器元件页面模型；
    3. **root5 场景实体**（f7 组件槽）——**游戏实际读取的副本**，通过 field 2 引用 prefabId 定位。
    - 只改 root4/root8 不改 root5 → 游戏里"没生效"（旧命令的 bug，已修）。
    - 三层可能**已经分叉**（历史只改了一层）：排查"选项对不上"时先读三层各自内容，别假设一致。
    - 选项 id（field 1）= 1-based 序号（第 N 项 id=N），`tab-options` 按序重编号；删除中间项后 id 会重排，依赖 id 的节点图逻辑（如 relay +9 映射）需同步核对。
    - 写回后仍需编辑器重载/重放确认（磁盘写回会保留；运行中旧内存若主动保存才会覆盖）。
- **场景实体直改 tabBar 选项（assets:entities patch --tab-options，2026-08-27 测试台实证）**：
  不经 static-assemblies 时可用 `gsts assets:entities patch <entity-id> --tab-options '标签a,标签b' --write`——
  只写 root5 实体副本（适合同 definition 多实体需不同选项的场景，如从 B 控制器元件新挂的测试台）。
  **已修复嵌套写回 bug**：setTabBarOptions 修改 configField 后漏 `slot.value = emit(slotFields)` → patch
  报成功但选项不变；排查手法 = 直接调 dist 函数 + exportEntities 回读（size 不变即函数 bug）。修复已过
  导出回读验证，**编辑器/游戏核验待做**（2026-08-27 rubik 测试台复测时观察）。

### C2. 悬浮交互页与高级控件候选链（2026-09-09 rubik-game 全流程实证）

- **悬浮页规范创建三件事（W1 事故回灌，2026-09-11，最高优先）**：
  1. **唯一规范路径 = `create --type floating-page --on library`**（轮24 三条单条族：实体+固有容器+关闭按钮，**自动注册进控件组库 1073741840** → `assets:ui list` 显示 `path=控件组库:悬浮交互页#N`，库序=showFloatingInteractionPage 页索引）。旧 `createFloatingPage` 4 条合并形态已停用（护栏报错）——W1 实锤其产出「未归属+假容器+t42 悬空引用」三重废品。
  2. **详情控件（按钮/文本框/页签）挂固有容器**：`create --type custom-button --on 悬浮页:<实体ID>:<固有容器ID> --name ... --position X,Y`（固有容器含关闭按钮成员→f503 在位→校验通过）。**容器空白无 f503 是轮33 文档正常态**，不要误判 CLI 缺口；`container add` 建的页面容器仅多容器布局需要。
  3. **delete 已闭环**：`assets:ui delete <悬浮页实体ID>` 自动整族删除（t42 容器树+素材组+假宿主空后回收）；孤儿记录加 `--orphan-ok`（rubik-game 2026-09-11 12 条清理实证，live==Temp==候选逐字节）。
- **高级命令面比 help 头部宽**：`assets:ui create --type` 除 textbox/interactive-button/custom-button/image 外支持 `floating-page --on library`（显式三元组 ID：实体/容器/关闭按钮顺延）；另有 `container add`、`tab page add/rename/default`、`floating-page variable add`、`state material add` 等票10 命令（commander help 低报——判 CLI 能力看 `src/cli/assets_ui.ts` 的 usage 字符串，同 commander 低报先例）。
- **tab create 自动带默认页「页签项_1」**（pages=4 陷阱）：目标 N 页签的正确姿势 = create tab（默认页#1）→ `tab page rename --page 1` 改为首目标页 → `tab page add` 其余 N-1 页。**无 tab page remove 命令**，多页只能重建链。
- **custom-button 默认布局直达**（省 --on）；textbox/image 需显式 `--on layout:<ID|名称>`。
- **entities import JSON 形态（复踩 2 次的坑）**：顶层必须 `{"schemaVersion": 1, "entities": [...]}`；`color` 必须字符串 `"#RRGGBB"`（export 输出对象形 `{enabled:...}`——**导出/导入不对称，不能拿 export 结果直接回灌 import**）。
- **`assets:node-graphs read` 用 `--graph`（非 `--id`）**；read --json 对泛型 `R<T>` 引脚显示「ConcreteBase N」**不含常量值**——常量落位核验必须 `tools/gia-verify-pin.ts --vals` + `tools/explain-gil-node-graph.ts`（字面量显示）双通道。
- **候选链纪律（UI 批量产出标准路径）**：全部 `--output` 链式迭代（每步以链尾为源，候选不覆盖旧文件——撞名换新名）→ 结构回读（`assets:ui list --gil 候选`）→ 用户确认 → **整包应用**：SHA 锁定→手工备份→cp 候选到真图→`maps:resync`→双址 SHA 一致断言→`list` 真图复核。前提自检：链起点后真图无写入、用户未保存（不符则重建链）。

### D2. 技能配置（2026-08-29 CLI 落地，证据见 docs/game-engine-knowledge/gil-structure-semantics.md「技能配置资产」）

- `gsts assets:skill-config create --id <必填> --name <名> --template 普通技能|36|自定义技能|6|自定义造物|28 --skill-type 瞬发|普通 [--graph-id <图ID,...>] [--output <候选>|--write]`
  - 模板×释放类型支持矩阵：36/6 全组合；28 仅瞬发（固定模型 10005001 遗迹守卫 + root20 1970→2955B 联动，多造物技能共用容器合法）
  - 瞬发绑定 = body f5（轨道点 1073741825+7×顺序）；普通绑定 = 事件轨道打点（36=3001 单打点/6=1001..1007 三打点，限 1 图）
  - 技能配置 ID 分配规则未闭合 → `--id` 必填；普通释放多图绑定/28+普通 绑定 fail closed。**技能条目编码（2026-10-27 差分闭合）**：`f3` 参数块 = CD 未设/0 → `{f6=1,f7=1}`；CD=X>0 → `{f2=f32(X), f4=f32(X), f6=1, f7=1}`（同一值双写，f1/f3 省略）；勾「忽略公共冷却」→ 末尾 `f8=1`。`skill add|bind` 现已支持 `--cd <秒>` 与 `--ignore-public-cd`，回归 `tests/gil_creations_skill_entry_test.ts` 9 项逐字节对齐编辑器。
- `gsts assets:skill-config list [--gil <map>] [--json]` + `npx tsx tools/list-gil-skill-configs.ts <map.gil>` 独立回读
- 写回流程同通用安全写回（候选 → 回读 → 安全门 → --write → 备份 → 重载编辑器）
- **施放链开发前挂载验证先行（2026-08-31 魔方 cast 链选错技能实证，强制）**：任何
  Create/Cast 技能链动工前先 `assets:skill-config list` 核对现网技能的模板/类型/绑定图——
  历史记录只做线索不做依据（本轮凭最近提交记忆选了 1228931074（36 普通技能），实际历史
  跑通形态是 **template 6 自定义技能+瞬发（body-f5 绑 20002 图）**，36 普通技能需按键
  绑定+激活状态，节点施放（castSpecifiedSkillInstance checkKeyAvailability=false）走
  6+瞬发免按键）。选择公式：**节点图施放 = 6+瞬发；普通(36)+普通 = 需玩家按键激活**。

### D. 信号

信号用于节点图之间传一次性事件；直接写 GIL 时“注册信号”与“注入 NodeGraph”是两步，先注册再注入，注入不得破坏已有注册定义。

- 只读：`gsts assets:signals inspect --gil <map>`（输出含 `clientScript=` 第四份定义 id）
- **`game.ServerSignal` 在真机是函数不是表（2026-10-25 实测）**：客户侧 Lua 里 `game.ServerSignal.send('名')` 报 `attempt to index a function value`（把函数当表索引）；正确形态是 **`game.ServerSignal('名'):SendSignal()`**（函数返回一个可链式配置的对象，官方 API 文档 `research/千星知识图谱/learn-lua71/官方API文档-客户端控件.md` 也是 `game.ServerSignal(signalName: string)` 返回对象，随即 `ServerSignal:AddParam/AddInt/…` + `:SendSignal()`）。探测脚本要**两种形态都 pcall**，只探一种会把"函数"误判成"不存在"。
- 注册：`gsts assets:signals register --name <n> --param <name:type> [--template-gil <donor>] [--template-signal <name>] [--send-id/--monitor-id/--server-id] [--signal-version <n>] --write`（省略 donor 用内置参数布局；重复的非 str 类型需要 donor，fail-closed）
  - **每个信号 = 四份内置复合定义**（2026-10-25 修复）：`向服务器节点图发送信号 / 监听信号 / 发送信号 / 发送客户端脚本信号`（第四份 id 走 `0x60000001` 段，注册表条目 `f9` 登记）。**只写三份 → 前三份的 `n107` 引用悬空 → 试玩校验报「信号有问题」**。`register`/`update`/`repair` 现在都会写/维护第四份；`repair` 能补齐旧产物缺的第四份（补齐后与编辑器产物逐字节一致）。细节见 `docs/game-engine-knowledge/signals.md`「每个信号四份内置复合定义」。
  - **无参信号可以从零注册**（2026-10-25 起 builtin 路径支持 0 参数；此前必须带 donor 否则 `Cannot read properties of undefined (reading 'type')`）——旧结论仅对旧版本成立。
  - 新信号必须先 `register` 进真实地图，之后 `gsts dev` 才能编码该信号的 `.gia`（编码期从地图读信号表，缺注册报 `signal is not registered in target map`）。ID 由 `--write` 自动分配（send/monitor/server 连号 + 第四份单独计号）。
  - **注册成功 ≠ 注入后正确（2026-08-30 足球拒载实证）**：`register --write` 保留的信号表周边字段（如顶层 field 10 的 f7=1 标记）可能被后续 **GIA 注入器重建 top field 10 时丢弃**（注入器只重组 field 1-5）→ 游戏不识别信号参数拒载无日志。信号注册 + 注入组合后必须回读顶层 field 10 确认 field>5 保留（verify-injection 8c），并对照编辑器形态核验信号节点字节。
- 原位更新：`update --target-signal <name> --name <new> ...`；残缺注册修复：`repair --target-signal <name> --template-gil <verified-donor> --template-signal <name>`
- 先注册再注入：目标图缺失时先 `assets:node-graphs create` 建空图（见 A 节）。

### E. Lua 脚本资产（`assets:scripts`，2026-10-16 CLI 落地）

> **两条路线并存**：本节是**仓库 CLI 通道**（f50 登记表 + `external_lua_file`）；模拟器路线在同一批脚本上讲「内联 `scripts[].source` 优先」（见 `qxqy-simulator` / `qxqy-game-studio`）。两套字段不同源，排查脚本不生效时先确认走的是哪条通道。

地图级 Lua 脚本登记在 **f50 登记表**（两层：顶层 `f50{LEN:容器}` → 容器内 `f1{LEN:{f1:guid, f2:name, f3:file_path, f5:source}}`）。

- `list --gil <map>`：列出已登记脚本（guid / 名字 / 路径 / 源码长度）
- `register --gil <map> --name <n> [--path <相对路径>] [--source-file <lua>] --write`
- `update --gil <map> --name <n> [--guid <g>] --source-file <lua> --write`：**原位替换源码**，其余字段字节回放；撞名且无 guid 报 ambiguous
- 写回**三同步**：GIL 内联 `f5:source` + 外部 `<mapDir>/external_lua_file/<相对路径>`（写 UTF-8 **BOM**，对齐编辑器）+ `Temp/` 活动副本；备份进 `.gsts/backups/`
- **优先级**：非空**内联 `source` 优先**于外部文件 ⇒ 排查"改了脚本没生效"先核对两者是否一致
- 平面 `.gil` 用 `externalLuaDest` 槽目录；目录形态地图脚本落 `<mapId>/external_lua_file/`
- 🔴 **三条回显全绿 ≠ 脚本在跑（2026-10-27 事故）**：`register` 回显 `writePerformed=true`、
  `mounts` 指向容器节点、`external=<字节数>` 都只能证明**结构在位**。真机是否加载执行必须另证：
  `OnStart` 第一条写 HUD 文案 + `print('[tag] onstart')`，**单独跑一轮看到字或日志**才算活着；
  一轮试玩里没有 `onstart` 打印 ⇒ 停止叠加玩法逻辑，先修宿主（容器 active/可见 → 挂载点层级 → 编辑器是否重开地图）。
  完整三步门（结构在位 → 真机加载 → 真机执行）见 `lua-2d-ui-game-build` 的 `12-deploy.md §7`（部署自查）+ `13-device.md §8`（真机首试清单）。
- 🔴 **UI 与挂载的顺序纪律（2026-10-27 实测）**：先挂脚本、再对**容器组**做 `assets:ui create/update`，
  之后 `assets:scripts mounts` 可能变 0、**容器节点记录整条消失**（子控件被挂到容器组上，脚本再无宿主）。
  ⇒ **顺序：先把 UI 控件建改完 → 最后 `assets:scripts mount` → 复核 `mounts` 非空 + 树里节点在**。
  用 `update` 给几何时的差别（同日实测）：打**容器节点** `--position/--size` 安全（子树与挂载都在）；
  打**容器组**会连同节点和子控件一起写没（靠 `.gsts/backups` 回滚）。
- ✅ **HUD 首选形态 = 服务端 textbox（一条龙，无需导入）**：`assets:ui create --type textbox --on layout:<布局ID>
  --id <id> --name <名> --position x,y --size w,h` 建记录 → `assets:ui update <id> --content "<文案>"`
  把静态文案写进记录（`props.text` 可回读）⇒ **即使 Lua 不跑，屏上也有字**。Lua 侧用
  `script.object` 向上走到布局根 → `root:GetChild('<名>')` → `c.text = ...`（tetris 已验证的寻址路）。
  注意 `create` 一次不能同时给 `--text`（本轮实测报错要求 create 默认形态再 update 配置）。
- 挂载宿主只认**容器节点**（容器组 f502=23 无 f74 槽，CLI fail-closed）；`--output` 候选模式**不写**
  `external_lua_file` 副本，只有 `--write` 才落盘（排查 `external=MISSING` 时先看用没用 `--output`）。

### F. 结构体资产（`assets:structs`，2026-09-26 落地）

地图级结构体 = root6 folder 注册 + root10 `f6` 定义（**节点面早已齐备、资产面此前为零**）。

- `list` / `inspect --name <n>` / `create --name <n> [--member name:type …] [--set-default …]` / `update [--rename-struct …] [--set-type …] [--set-default …]`（均需 `--gil`，写回加 `--write`）
- 支持 **23 种成员类型**；wire 规则 + 9 条物化节点族见 `docs/game-engine-knowledge/struct-assets.md`（2026-09-16 五轮差分闭合）

### G. 三个易漏命令：地图骨架 / Temp 同步 / 变量核验

- `maps:init --map-id <id> --write`：**新地图首次保存门槛**——`maps:create` 只写基础 root，缺 root 7 地形与 root 3/9/11-49；`maps:init` 从 `resources/first-save-template.gil` 复制骨架，免人工首次保存（2026-08-21 实证）
- `maps:resync --map-id <id>`：磁盘 .gil → 编辑器 `Temp/` 活动副本 + gip 注册（修「编辑器看不到地图」）；**每次写回地图后都要做**。它是**合并**语义（只在「未分类页签」追加链接＋追加/替换该图条目，「最近地图」不动），幂等。**注册成功看字节不看大小**（2026-11-25 实证）：写前备份两个 `.gip`（玩家级＋`Temp\`）→ resync → 把结果去掉「链接 11 B＋条目」后与写前逐字节比较，只允许差 4 个长度字段；编辑器开着时引擎会重写 `.gip`，写后要复核条目仍在（列表看不到就重跑 resync）。
- `variables:verify --gil <file> [--scope assets|graph|local-server|local-client|all]`：按已闭合规律表**逐字节**核验变量 wire（只读，PASS/DIFF，退出码 0/1）

> ⚠ **CLI 可发现性坑（2026-10-17 实测）**：`gsts` 全部注册为 commander **叶子命令**，子动作是**位置参数** ⇒
> `gsts <族> --help` **只打印选项、不列子动作**。查某族动作全集要读 `src/cli/*.ts` 的 `usage()` 字符串
> （例外：`assets:node-graphs` / `assets:skill-config` 把动作表写进了 usage）。

### H. 阵营（`assets:factions`，2026-10-24 差分闭合 + CLI 落地）

官方语义（`docs/ui-tutorial/official-guide-concepts.md` §阵营 1637–1700）：阵营在**关卡设置 → 阵营页签**定义
（名称 / 默认阵营对象 / 包含的玩家 / 包含的实体）；实体「基础信息」里的阵营字段决定归属；
**值为 0 = 默认**，按该实体类型的默认阵营对象分配；阵营关系**单向**敌对/友善；节点图有修改/查询/事件三件。

```bash
gsts assets:factions list --gil <map> [--format json]      # 阵营表 + 全局分布（只读）
gsts assets:factions get  --target <记录id> [--layer entity|instance] --gil <map>
gsts assets:factions set  --target <记录id> --faction <0|id|名称> [--layer ...] \
                          [--output <候选>|--write]
```

- **分层**：`entity` = root5 场景实体（游戏读的那份）；`instance` = root8 元件页面实例（**在元件定义页里改的阵营落这里**）；
  `root4` 定义本体**没有**阵营槽（命令 fail closed 并提示）。
- **wire**：`f6{f1=6}.f16{f1=<id>}`；默认 = `f16` 空 message（`08 06 82 01 00`，5 B）；有值 7 B。
  **`f6` 是基础信息区块，不是组件槽**（组件槽是 `f7`，每条带 `f2=1`；其码 6 = 特效播放）。
- **坑**：场景实体 `f5` 是能力槽镜像（技能/决策图），别当基础信息；改定义级阵营**不会**回落覆盖已有实体
  （实体写「默认」就是空 message，运行期由引擎按类型默认解析）。
- 写回带**回读自检**（候选字节重读必须等于目标，否则报错），`--write` 自动备份 + 同步 Temp；
  文件级自检：`python3 tools/gil-header-check.py <候选>` + `python3 tools/gil-guard.py <候选>`。
- 回归：`npx tsx tests/gil_factions_test.ts`（`npm run test:factions`）——判据是**与编辑器产物逐字节相等**
  （四种槽形态 + 1→2→1 可逆 + 阵营表三条 + 本机有快照时 v0→v4 整记录对照 4/4）。

### I. 关卡成就（`assets:achievements`，2026-11-29 四轮差分 + CLI 落地）

官方语义（`docs/ui-tutorial/official-guide-concepts.md` 7605–7655）：普通成就只有**名称 / 序号 / 稀有度 /
成就计数 / 描述**；**图标只有极致成就有**；极致成就需**至少 5 个普通成就 + 名称与图片齐全**才生效，
并在全部普通成就完成后自动达成。

```bash
gsts assets:achievements list  --gil <map> [--format json]          # 读全表（只读）
gsts assets:achievements apply --spec <spec.json> [--output <候选>|--write]
```

```json
{ "extreme": { "id": 1, "name": "提瓦特之巅", "image": "extreme.jpg" },
  "normal": [ { "id": 2, "name": "初来乍到", "desc": "第一次开始一局游戏。",
                "count": 1, "rarity": "bronze", "hidden": false } ] }
```

- **wire**：`root25.f3` 成就组 = `f2` 极致成就序号（=1）、`f3` 极致名称、`f4[*]` 普通成就、
  `f5/f6` 开关（是否开启 / 房间内结算许可，候选语义）、`f501` 极致成就图标。
  普通成就 = `f1` 序号 · `f2` 名称 · `f4` 描述 · `f5` 隐藏 · `f6` 计数（默认 10）·
  `f7` 稀有度（**缺省=耀金**，1=星银，2=辉铜）。序号可自由编辑，列表顺序与序号无关；**1 号留给极致成就**。
- **极致成就图标是内嵌字节**，不是素材库引用：编辑器把 JPEG 字节按 **Latin-1→UTF-8** 存成伪文本
  （wire 106,066 B ↔ JPEG 70,005 B，逐字节可逆）。`image` 省略时保留地图现值。
- **只重建 `f3`**：计分组（f2）、排行榜（f4）与未知字段原样保留；`--write` 自动备份 + 同步 Temp。
- **自证判据**：读出现有整表（含图）再写回，候选与编辑器保存**字节完全相同**；写真实地图后必须
  `tools/gil-guard.py` + `tools/gil-header-check.py` 双 PASS，并让用户**重开地图**看编辑器里的成就页。
- 数量上限：编辑器侧约 5 条普通成就（官方文档未写数字，待官方口径）。

## 已闭合 / 未覆盖（fail closed，不猜字节）

已闭合（有真实样本/回读支撑）：

- 实体级与关卡变量全 21 类型读写（含 dict 并行 f501/f502 + f503/f504，新建无 Map25）；
- **关卡成就（2026-11-29 四轮差分闭合，`assets:achievements`）**：`root25.f3` 成就组，普通成就
  = `f1` 序号 / `f2` 名称 / `f4` 描述 / `f5` 隐藏 / `f6` 计数 / `f7` 稀有度（缺省耀金、1 星银、2 辉铜）；
  极致成就序号 1 + `f3` 名称 + `f501` **内嵌图标**（JPEG 字节经 Latin-1→UTF8 伪文本，可逆）；
  删除 = 移除条目、序号不重排；整表 round-trip 与编辑器字节完全相同。
- dict marker 公式 `keyBase(40/60) + valueBase`，及 str-key 六种值类型实测（本技能 reference 表）；
- 实体/元件 type 3 槽挂载记录与 `assets:mounts` 逐字节一致；
- UI 控件 list/clone/create/update 的资产结构（root9）；
- 信号注册/更新/修复与内置参数布局；
- **复杂造物（造物）三层形态**（2026-10-13 差分）：定义 root4（基板 **30007001**，自带 f6 三特化槽
  80 决策图/81 技能管理/82 自主逻辑）/ 元件页面实例 root8 / 场景实体 root5（`f5` 镜像定义 `f6` 槽族 +
  `f6` 变换 + `f7` 组件 + **尾 `f8`=基板 res**）；root6 登记 `{3,400,实例}`、`{3,2700,定义}`、
  `{18,2700,定义}`、`{3,200,实体}`；**定义独有 `f9`/`f10`/`501` 不得进实体**（CLI 曾误搬 f9，
  2026-10-13 修 `entityFromDefinition`）；ID 段 1082130433 起；创建走**字节透传克隆**
  （`assets:creations create|export-template`，模板必须来自编辑器产物）。
- **阵营（2026-10-24 差分闭合，`assets:factions`）**：赋值槽 `f6{f1=6}.f16{f1=id}`（0=空 message=默认）、
  关卡阵营表 `root11.f2`（名字/图标/包含的玩家已验证；`f11` 默认阵营对象、`f13` 敌对列表为**强推断**，
  需改一次阵营关系/默认对象做差分才能定论）。
- **造物配置面（2026-10-23 差分闭合，`assets:creations inspect|skill|decision`）**——四层各有自己的槽，
  读/写一律按「层 + 槽代码」定位（def 记录槽在 `f6`，页面实例/实体在 `f5`）：
  | 槽代码 | 语义 | wire |
  | --- | --- | --- |
  | 80 | 决策图绑定 | `f79.f1` = `{f1=1, **f2=决策图ID**, f501=20007}`；`f501` 是**图类型标记**，绑定前后不变；绑定 +6 B |
  | 81 | 造物技能管理 | `f80{f1{ f1=技能条目… , f2{ f1=f32(公共冷却) } }}`（**管理器体在 f80.f1 里，条目是它的 f1**） |
  | 82 | 自主逻辑参数 | 空=不巡逻；未闭合，只读 |
  - **技能条目**（编辑器默认名 `技能_<n>`）：`f1{ f1=1, f2{f1=1, f2=技能配置ID}, f3{…CD…}, f12="技能_1" }`；
    新增一条 = **+44 B**，并且编辑器会**自带一条 988 B 的「遗迹守卫」占位记录**（root20，`{f1=30005001,f2=1}`，
    位置 x=4000/y=-3）+ root6 登记 `(400, 该id)` —— 我们写回时按已有样本克隆，不要自己造。
  - **绑定技能 = 条目 `f2.f2` 写技能配置 ID**；**CD 0 s = `f3` 的四个 f32（f1..f4）整组省略**（稀疏编码）；
    **忽略技能公共冷却 = `f3.f8=1`**（`f80.f2.f1` 的公共冷却值不动）。
    实测：绑定+CD0+忽略公共冷却 三步合计 **Δ−12 B**（−4×fixed32 = −20，+f2 域 +6，+f8 域 +2）。
  - 命令：`assets:creations inspect --target <id> [--layer def|instance|entity]`；
    `skill add --target <实体id> [--name 技能_N] [--skill-config <cfgId>] [--cd 0] [--ignore-public-cd]`；
    `skill bind --target <id> --index <n> --skill-config <cfgId> [--cd 0] [--ignore-public-cd]`；
    `decision bind --target <id> --graph <决策图id>`。
    **绑定的旗标是 `--skill-config`**（`--config` 是全局配置文件选项，会被 gsts 吃掉）。
  - 回归：`npx tsx tests/gil_creations_config_test.ts`（判据=与编辑器产物**逐字节相等**，不是回读自洽）。

⚠ **验收红线（2026-10-13 实证，对所有"CLI 造新形态资产"生效）**：结构自洽（回读齐全、注册同形、
双址 SHA 一致）**不等于编辑器接受**——一次克隆定义 + 地基的组合被编辑器拒收，回退备份才恢复。
验收链必须补最后一层「**编辑器能打开该地图**」。

未覆盖 / 不可推广：

- dict 的 **int key** 已支持（纯数字键自动 int，marker 43/56/63/76 编辑器样本锁定）；混合键/值类型 fail closed；
- 游戏内运行时获取/设置/变量变化事件、多实例变量隔离未验证；
- 挂载对象多图顺序、创建/销毁事件触发精确规则未完全验证；
- UI 运行时显示状态差异（隐藏/关闭/禁用）与多人隔离未游戏核验；
- 负整数、空名/重名变量规则未验证；
- 关卡实体手动 import 会导致“地图异常”——已实证，禁止。

## 每轮报告

```text
对象：变量 / 节点图挂载 / UI 控件 / 信号
目标：mapId / 名称 / 目标 ID / 锁定源 SHA
操作：命令 + --output 候选（SHA）→ --write 写回（备份路径）
回读：写后独立回读摘要（只差目标字段）
状态：候选就绪 | 写回成功 | 编辑器可见 | 游戏核验通过
限制：未验证项（游戏行为/多人/其它类型）如实标注
下一步：只写一个动作
```

## 按需参考

- [asset-cli-reference.md](references/asset-cli-reference.md)：全部命令签名、变量类型码、dict 语法与 marker 表、已知坑、Authority 链接。
- 知识 Authority：`docs/game-engine-knowledge/variables.md`、`graph-mounting.md`、`gia-generation-chain.md`、`ui-controls.md`、`signals.md`；自定义变量架构：`docs/architecture/gil-custom-variables.md`；节点图读改：`docs/architecture/gil-node-graph-edit.md`。
  - ⚠️ **节点图创建/类型相关必读（2026-09-16 补，此前漏列导致实测事故）**：
    **`docs/game-engine-knowledge/node-graphs.md`** —— 含 **folder typeValue 表**（20000→800 / 20001→2100 /
    20002→2200 / **20003→2300** / 20004→2400 / 20005→4300 / …）与 **folderId 类型级常量表**
    （20000→4 / 20001→13 / 20002→14 / **20003→15** / 20006→57 / …），以及**空图自动节点
    因图类别而异**的逐字节配方；**`gil-nodegraph-semantics.md`**（NodeGraph 语义树）；
    **`map-graph-type-matrix.md`**（地图×图型矩阵：哪张地图有哪类图、叫什么、几个节点）。
  - **纪律**：**在动手做任何「定义/创建/差分」之前，先读本行列出的对应 Authority**——
    2026-09-16 实证：创建 20003/20004 节点图时未先读 `node-graphs.md`，直接去字节级挖 folderId，
    结果挖出来的（20003→15、typeValue 2300）**文档里早有**，白耗多轮；用户一句
    「权威文档有看吗」才发现。**本会话第三次同类失误**（前两次见 `dsl-nodegraph-development`
    的 R12/R13 重复发现）。
- 静态模型/ID 纪律与写回安全门：`static-gil-model-builder`。
- 游戏内核验最小注入通道：`verify-injection`。

- **多技能（造物技能管理 ≥2 条）编码规则（2026-10-24 用户实测事故 + 差分闭合）**：
  条目 = `{1=序号(1 起，**每条唯一**), 2={1:1,2=技能配置ID}, 3={6:1,7:1(,8:1=忽略公共冷却，**勾选才写、与序号无关**)}, 12=名字 UTF-8}`；
  编辑器把**新条目插在列表头部**。序号写死 1 → 游戏按序号索引技能，`executeSkill(true, 2n)`
  **静默不施放**（日志里 20008 零记录，查半天以为是决策/节流）。CLI 已按此修：
  `buildSkillEntry()` 单一源 + 回归 `tests/gil_creations_skill_entry_test.ts`（5 项，全部与编辑器字节逐字节比对）。
  ⚠️ **f8 的语义曾被误判**：2026-10-24 首轮差分看到"只有首条带 f8"就写成规则，用户勾选第 2 条的
  忽略公共冷却后字节里第 2 条也出现 `4001` ⇒ **f8 = 该条是否勾选忽略公共冷却**，与位置无关。教训：
  只有一条样本时不要给字段下"位置/顺序"语义（缺省=没勾，不是"不该有"）。
