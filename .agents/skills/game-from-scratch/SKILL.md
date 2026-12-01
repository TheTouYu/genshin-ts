---
name: game-from-scratch
description: 从零开始做一个完整的千星沙箱（原神 Genshin-TS）游戏 demo 的端到端工作流：规划玩法与输入机制、创建地图骨架、元件建模、资产候选与安全写回、视觉核验循环、输入配置、节点图逻辑、编译注入、游戏日志验证与知识沉淀。当用户说"从零/新做/开始一个游戏或玩法 demo"、"把某个玩法做成一个完整示例"、"指导怎么做完整游戏"、或要参照 rubik-2x2 示例复制整条管线时必须使用本技能，即使用户没有明说"技能"。它把专门技能（static-gil-model-builder、genshin-ts-asset-operations、gil-node-graph-editing、verify-injection、debug-log-investigator 等）串成固定阶段，每个阶段有验收标准，防止"建模成功就以为游戏完成"。
---

# 从零开始做一个完整游戏（端到端管线）

> 最近校验：2026-12-01（新增「能力面 × 技能加载表」：每阶段该加载谁、能创建什么、怎么自证；2026-10-17 技能族刷新 T01–T05）

把"一个玩法想法"变成"游戏内可玩、可验证、有文档"的完整 demo。以 `examples/rubik-2x2/`（2×2 魔方）为已走通的参考案例。

## 阶段总览

> **开工前（新工程）**：用 `game-workspace-bootstrap` 一条命令立工程——
> `node scripts/bootstrap-game.mjs --name <name> --with-tools`。技能是**目录链接**（主仓库单一副本，
> 迭代即时生效），项目只提交 `.agents/skills.lock.json`；断链/搬家用 `--check` / `--relink`。
> 不要 `cp -r` 技能。

```text
0 规划（玩法→输入→节点图能力映射，写 CONTEXT/ADR，设计意图留档）
→ 1 地图骨架（maps:create + 占位节点图）
→ 2 元件建模（static-gil-model-builder 流程）
→ 3 资产写回 + 视觉核验循环（候选→安全门→写回→用户看）
→ 4 输入机制（选项卡/事件组件，编辑器配置）
→ 5 节点图逻辑（读图/改图技能 + 玩法逻辑架构模式 + 治理/调试）
→ 6 编译注入（verify-injection，注入后先回读核验）
→ 7 游戏日志验证（debug-log-investigator，与游戏核验同闭环）
→ 8 知识沉淀与收尾（PROGRESS、Authority、PKC、提交）
→ 9 子代理分包（大任务可选：独立工作包 + 复盘两类优化）
```

阶段 2/3 会循环多次（用户视觉反馈），每轮独立证据目录。阶段 4-7 相互依赖（输入事件→节点图→注入→日志），常需一起迭代。阶段 3 的变量、节点图挂载、屏幕 UI、信号等资源操作统一走 `genshin-ts-asset-operations`；静态视觉模型仍走 `static-gil-model-builder`。

## 能力面 × 技能加载表（开工前先看；漏一行 = 白做一天）

**本技能是入口路由**：每阶段开工前按表加载技能，不要凭记忆猜命令。表里每一行都是 `gsts` 已实现的命令族——
**不知道这些命令的存在，就等于这些能力不存在**（2026-12-01 实证：独立模型重建同款游戏时，只做到模拟器出图，
不知道能建地图/信号/变量/成就/挂载/脚本，更没上真机）。

| 你要做的事 | 命令族 `node ./bin/gsts.mjs …` | 先加载技能 | 验收断言（可自跑） |
|---|---|---|---|
| 建地图 / 地形 | `maps:create` `maps:init` `maps:resync` `assets:terrain` | `genshin-ts-asset-operations` | `maps` 可见 + Temp 双写 + root7 存在 |
| 元件 / 实体 / 装饰物 | `assets:prefabs` `assets:aux` `assets:static-assemblies` `assets:entities import` | `static-gil-model-builder` + 资产技能 | `inspect`/`export` 回读两层 Transform |
| 变量 | `assets:level-variables`（关卡）/ `assets:custom-variables`（实体） | 资产技能 | `list` 回读名字/类型/默认值 |
| 信号 | `assets:signals register/inspect/repair` | 资产技能 | 每条四 id 齐全 + params 一致 |
| 成就 | `assets:achievements --spec <json>` | 资产技能 | `list` 条数/计数/稀有度/隐藏 |
| 节点图 | `assets:node-graphs create/nodes` + DSL 编译 | `dsl-nodegraph-development` `gil-node-graph-reading` | `gameNodeCount ≤ 2000` + 读图核验 |
| 挂载 | `assets:mounts attach/list --entity/--def` | `gil-node-graph-reading` | `list` 出现 entity/def 行 |
| 屏幕 UI | `assets:ui list/clone/create/update/template` | `ui/AGENTS.md` + 资产技能 | 控件树回读（root 9） |
| Lua 脚本 | `assets:scripts list/register/update` | `lua-2d-ui-game-build` | registry 条目 + external 字节数 |
| 编译注入 | `gsts --config`（去掉 `--noinject`）/ `injectGilFile` | `verify-injection` | 注入后回读 + Temp 同步 |
| 真机 | `tools/ys-editor/*` + `tools/device-shot.ps1` | `device-playtest-loop` | 日志 `boot`/`module ok` + 截图 |
| 2D UI / 模拟器 | `qxqy/build.mjs` `test-play.mjs` `shots.mjs` `openPlay` | `simulator-2d-route` `qxqy-ui-framework` | play tests + 六屏出图 |
| 音效 | `PlayAudio2D` + 音效 id 表 | `game-sfx-kit` | `audio.recent` 或真机听感 |

**硬纪律**：①每个阶段开头显式 `skill` 加载对应技能，不靠"我记得"；②每条写回命令后面必须跟一条 `list/inspect`
回读断言，没有回读的"成功"不算成功；③**只做到模拟器 = 没做完**——真机链路（注入→日志→截图）必须走通，
否则交付物只是演示。

### 节点图能力表（服务端 / 客户端 / 真实图，另一半入口）

| 你要做的事 | 入口 | 先加载技能 | 验收断言 |
|---|---|---|---|
| 写服务端图逻辑 | `g.server({id}).on(...)` + `gsts --config` 编译 | `dsl-nodegraph-development` | 编译 IR 断言 + `gameNodeCount ≤ 2000` |
| 读真实图 / 追数据来源 | `assets:node-graphs read/explain --gil` | `gil-node-graph-reading` | `explain` 执行流/数据流逐条对得上 |
| 改真实图（节点/引脚/连线/参数） | `assets:node-graphs patch --gil --write` | `gil-node-graph-editing` | 快照备份 → 候选 → 回读 → 写回 |
| 客户端计算（技能/常驻循环） | `g.creationSkill` / 技能实例 20002/20008 | `client-nodegraph-development` | 帧级日志 + 客户端信号回传 |
| 复用复合节点 | `docs/composite-library/README.md` | `composite-docs-navigator` | 复合定义/引用计数 + `check-gil-composite-refs` |
| 信号/变量 pin 校验 | `scan-gil-signals` / `scan-gil-var-pins` | `gil-node-graph-reading` | 0 违规 |
| 注入后行为取证 | `.gia` 日志 `gia_log.py` | `debug-log-investigator` | 帧值/变量读回，不看"应该" |

## 「生产可用」的十条判据（demo ≠ 交付）

1. **资源齐全**：地图 + 关卡变量 + 信号（四 id 齐）+ 成就表 + 挂载 + 脚本注册表，全部 `list/inspect` 可回读。
2. **玩法闭环**：开局 → 进行 → 胜负 → 结算 → 重开 → 退出，每个模式都跑通，无卡死、无 Lua 报错。
3. **服务端权威**：结算与成就在服务端图里写，客户端只发信号；成就闸门顺序 = 先查已完成 → 记账 → 再查刚达成才推卡。
4. **注入可复现**：一条命令从源码到地图；写后 READBACK PASS + `check-modules DIFF 0` + Save/Temp 同步。
5. **真机自证**：日志出现 `boot` / `module ok` / 至少一条行为断言，关键屏截图留档（不把核验甩给用户）。
6. **性能预算**：单图 ≤2000 节点、运行时实例 ≤430、单 tick <3000 帧；重开局不泄漏实例。
7. **可回滚**：部署前备份 + 版本戳（防"注入成功但游戏跑旧逻辑"）+ 回滚命令写进 README。
8. **视觉与文案**：六屏无空文案/无遮挡/无裁切；多画布（PC/手机）出图对比，不能只抽一张。
9. **验收矩阵**：CHECKLIST 全项可自跑，读数落盘（命令 + 期望值 + 实际值）。
10. **交接**：README 写清环境、命令、已知限制、`TODO(unknown)`；不含本机绝对路径。

## 接手半成品工程（文档 + 不完整代码）

1. **盘点缺什么**：按上面两张能力表逐项 `list/inspect`，列「已有 / 缺失 / 坏了」三栏，不要先读全部源码。
2. **按缺失项加载技能补齐**：缺资源走资产技能，缺图走节点图技能，缺真机走 `device-playtest-loop`；
   每补一项立刻写下回读断言，避免"以为补了"。
3. **按十条判据收口**：缺哪条补哪条，补完再交付；交付物必须包含真机读数，不接受"模拟器全绿"。



## 0. 规划与域建模

- 先回答三个问题：玩法是什么 / 输入用什么机制（选项卡、按钮、碰撞…）/ 节点图有哪些现成能力（查 miliastra-knowledge + docs-search，官方无"设置 Transform"节点、有"恒定旋转运动器"等，直接改运行时 Transform 不被官方支持）。
- 输出：仓库根 `CONTEXT.md` 术语定义 + `docs/adr/` 关键决策（如"方块为独立实体""旋转语义用标准 ±90°"）。
- **设计意图必须留档**：模型自由发挥的设计（如控制器造型）也要写进 ADR/案例文档，防止后续"设计丢了"靠翻历史找回（rubik 控制器 v8 造型丢过一次，用户要求查历史恢复）。
- 案例：rubik-2x2 输入=实体选项卡（选中事件直达实体挂载的节点图）、旋转=服务端"恒定旋转"运动器。

## 1. 地图骨架

> **地图所有权（硬规则，2026-12-01 事故）**：新项目**必须 `maps:create` 建自己的地图**，id 记进
> `.agents/project.json`，之后所有 `--write` 只准打这个 id。**禁止**改别人的地图（变量/信号/成就/挂载/
> 脚本/注入）——只能只读。写前自检 `node scripts/assert-map-owner.mjs --map-id <id>`。

```bash
node ./bin/gsts.mjs maps:create --name "<游戏名>"
```

- 记录新地图 ID、初始 SHA-256、名称；**必须确认 `temp=` 输出（Temp 双写 + gip 注册，编辑器可见）**。
  当前 CLI 的 maps:create **不会自动 resync**（旧命令的 `--player/--region` 已移除）——若创建输出无 `temp=`，
  编辑器列表看不到该图，需补：`node ./bin/gsts.mjs maps:resync --map-id <新图id>`（2026-08-19 实证）。
- ⚠️ **maps:create 只建空地图骨架，本身没有可注入的节点图**——必须额外创建占位节点图
  （2026-08-19 capture-set 复现实证：直接注入报 `target NodeGraph not found`）：
  `node ./bin/gsts.mjs assets:node-graphs create --gil <地图.gil> --name "<图名>" --write`
  （图 id 自动分配 1073741825 起；--write 前自动备份；`--graphs` 只命名不落可注入图记录）
- 验收：新地图 inspect 显示 0 definition/instance/entity，且骨架预置 root 4/8/27 段（旧骨架会报 `unsupported GIL layout`）。

### 新地图骨架（一句话）

`maps:create` 只写基础段；**先 `gsts maps:init --map-id <id> --write`** 补全 36 个骨架 root（与首次保存逐字节一致），
再写元件/实体/草地；未 init 就写实体可能识别错乱（1073741904 实证）。判定：`assets:terrain list` 不报错即全。

### 地形/草地（一行速查）

默认 20×20 格（100×100m，格 5×2.61×5m，顶面 y=0）；CLI 只有 `assets:terrain list` 与
`set-range --col-min.. --row-max.. --write`；编码与坐标换算见 `docs/game-engine-knowledge/terrain-grass.md`。


## 2. 元件建模

路由：加载 `static-gil-model-builder`，读 `calibration-and-geometry.md` 已闭合资源表 + `production-workflow.md`。
**元件要配组件（运动/选项卡/铭牌/光源等）时，先读本阶段「组件配置（components）」节**——它指向 `genshin-ts-asset-operations` 技能 + `docs/game-engine-knowledge/components.md` 权威文档，给出组件配置三入口，防止"组件丢失/运动器不生效"掉坑。

**基础元件 resID 速查表**（长方体/平面/空模型/棱柱/圆柱的尺寸语义与厚度规则）在
`static-gil-model-builder/references/production-workflow.md`，不要凭记忆写 scale。


**建模要点（速查，完整规则与配色通则见 `static-gil-model-builder`）**：
- 基础元件直接当可见主体；空模型只用于"点"（缩到 0.01 当旋转中心/挂载点，装饰物缩放 ×100 补偿宿主缩放）。
- 薄片用长方体（平面缩厚度不生效）；外贴 = 表面 + 半厚 + 间隙 0.005~0.01，旋转按法线推导。
- ID ≥ 1077936129（aux 可 0x4000xxxx）；命名一眼可识别（WCA 角块名）；块间留缝 scale 0.965。
- 大面积图元禁 ≥0xE0 亮度/纯饱和色，用带色偏中灰 + 降饱和点缀；场景实体不预置，开局由节点图创建。
- **验证只认 CLI 回读**（`inspect` + `export` 两层 Transform/颜色），禁止手工解 wire 字节；`transform: None` 不是错误。
- **多元件必须按成品布局摆在元件页**（不是全堆原点）——页面布局是用户核验第一对象、也是逻辑坐标来源。
- **donor 尺寸必须 `assets:static-assemblies export` 回读**，不要从 spawn 参数目测（曾把节距 1 读成 2，整轮返工）。
- 地面从 y=0 起：模型中心 y ≥ 半高 + 裕量，禁止陷入地面。


### 元件三概念与静态/动态（2026-08-20 用户澄清，可复刻）

| 概念 | wire | 语义 |
|---|---|---|
| **定义** | root4 | 元件本体；修改定义 = 修改元件 |
| **元件页面模型** | root8 | 可视化编辑辅助，**不渲染到场景**；删了定义仍在 |
| **场景实体** | root5 | 引用定义（官方 resID 或本地 defID）；只要定义存在即可创建 |

- UI"静态元件"分类 ≠ wire 无组件：**纯静态类型**（装饰物类，如木质花圃）保留组件槽；
  **切换静态**（动态→静态转换）才删组件槽（定义 f8/实例 f7/实体 f7）+ 名字槽 f11 加 `{f2:1}`。
- CLI 创建速查（都需 `--gil`，候选 `--output` / 写回 `--write`）：
```bash
gsts assets:prefabs create --base <官方ID> --id <newId>            # 动态定义（root4 + root6 type6）
gsts assets:prefabs create --static --base <官方ID> --id <newId>   # 静态页面模型（root8 + type400）
gsts assets:prefabs convert --id <prefabId> --static|--dynamic     # 切换（定义/模型/实体联动）
gsts assets:aux attach --host <实体|定义|模型ID> --resource <装饰物ID> # 挂装饰物
gsts assets:resources list --gil <map>                             # 列出（static=true 标记）
```
- **装饰物**（root27 aux）：定义挂 def aux、模型/实体挂 inst aux（f12 回链 def）；
  aux f4 槽40.f50.**f502 = 宿主 ID**（模板复用必须替换，否则游戏不显示）。
- **ID 纪律**：元件/实体 ID ≥ 1077936129；定义 ID 分配只查 root4 空间，可与 root5/8 重叠；
  写回后必须 `maps:resync` 同步 Temp（编辑器活动副本），否则游戏加载旧版本。

### 组件配置（components）——先查权威文档再动手（2026-08-22 足球 basicMotion 丢失实证）

元件/实体要获得能力（运动、选项卡、铭牌、光源…）必须**显式配置组件**，组件**不会自动补全**。
**动手前先加载 `genshin-ts-asset-operations` 技能 + 读 `docs/game-engine-knowledge/components.md`**
（组件类型映射表 + 配置字段号规律 + 各组件默认槽字节），不要凭记忆猜组件名/类型码/槽位置。

组件配置**三个等价入口**（`components` 字段，支持 followMotion 9 / basicMotion 4 / tabBar 17 / nameplate 27 / textBubble 28 / lightSource 38）：
1. `staticAssemblies[].components`（新建元件，config 内联）；
2. **`structureFile` 的 `components` 字段**（新建元件，structure JSON 顶层与 `items` 平级）——`structureFile` 与 config 内联 `components` 互斥，用 structureFile 拼装饰物时组件必须写进 structure JSON；
3. `staticPrefabUpdates[].components`（更新既有元件，三层联动写 root4 定义 f8 + root8 实例 f7 + root5 实体 f7）。

**关键坑（足球实证）**：重建元件时 structure JSON 漏配 `components` → 新元件定义层无组件 → 实体 import 继承时组件丢失（球实体 components 变空、运动器失效）。**重建元件前对照旧元件组件清单逐项写进新 structure JSON**。排查"实体组件丢失/运动器不生效"先查 structure JSON 的 components 字段，**不要写一次性脚本改实体字节**（绕过 CLI 的应急做法不可复用）。

## 3. 资产写回 + 视觉核验循环

> 通用写回安全门（定位→盘点锁 SHA→候选→安全门→写回→回读→重载）以 `genshin-ts-asset-operations` 的「通用安全写回流程」为**唯一权威**，本节写本阶段特化。

```text
生成器/配置 → plan（status=ready，源 SHA 锁定）→ 候选 → 回读（export 逐 item 核对颜色/Transform/ID）
→ 展示安全门（目标/源 SHA/候选 SHA/新对象/触及 root/备份回滚）→ hash-gated 写回 → 写后回读 → 用户游戏核验
```

- 写回命令（固定候选原子入口）：
```bash
node ./bin/gsts.mjs assets:entities apply-candidate \
  --map-id <mapId> --candidate <candidate.gil> --expect-source-hash <sourceSha256>
```
- 自动备份在 `.gsts/backups/<mapId>.gil.<ts>.bak`；回滚 = 恢复备份 + `maps:resync`。
- **视觉迭代循环**：用户反馈 → 恢复上一次写回的备份（回到干净源）→ 改生成器 → 新证据目录 vN（不覆盖旧候选）→ 重走候选/回读/写回。证据目录：`~/genshin-ts-evidence/static-assembly/<game>-vN/`。
- 写回前确认**编辑器不会在写回后保存**旧内存版（保存才会覆盖磁盘；窗口开着本身不会）。写完让用户**重载地图**（重新打开该地图）再试玩，**不必关闭编辑器/游戏**（2026-12-02 用户更正：关开耗时，不主动保存就没问题）。
- 写回成功 ≠ 视觉通过：必须用户核验后才算建模阶段完成。

### ⚠️ 安全注入纪律（2026-08-21 用户变更丢失事故实证，强制）

**`apply-candidate` 是整图替换**——候选基于某个源 .gil 生成，写回后整个文件被候选覆盖。
**必须永远以用户当前最新保存版为源**，绝不能用旧备份/空骨架当源重新生成覆盖：

- ❌ **禁止**：`恢复备份（回到旧 SHA）→ 重新生成候选 → apply-candidate` 修已有资产。
  这会丢掉用户在编辑器里保存的一切（负载大小、草地扩大、布局、引擎注册）——1073741901
  上用户负载/草地修改丢失的直接根因。
- ✅ **正确**：以用户当前最新 `.gil` 为源（写回前实时 `sha256sum` 锁定），增量添加
  （新 prefabId + 新 aux 区间），不触碰已有记录。
- ✅ 修改已有闭包：不能用 static-assemblies 更新（id-conflict），需记录级 patch
  （只改目标字段）或导出当前闭包重建。
- 判别：写回前后 `rootPresenceStable: True` 且 root 差异仅新增（+def/+inst/+aux），
  无既有记录消失/替换。
- 附带发现（2026-08-21 差分验证）：`assets:entities import` 曾漏写 root 22
  `PropertyTransform` 注册（编辑器手加实体自动写），已修复——带非默认 Transform 的实体
  导入必须补 root 22 `f1="PropertyTransform"+f2.bytes=01`（地图级开关，不按实体数增长）。

## 4. 输入机制

- 首选"实体选项卡"（entity option tabs）：官方知识确认选项卡选中事件直达挂载该实体节点图。
- **组件前置依赖**（强 gate，缺则下游全废）：选选项卡做输入，事件源实体必须已配置 **tabBar 组件**——三件套
  1. **tabBar 组件已写回**：CLI `gsts assets:static-assemblies tab-options <instance-id> --name <预期组件名> --options <a,b,c> --region-type sphere --region-radius <R> --region-center <x,y,z> --write`（球体触发）；region 是**生效范围**，不配玩家根本看不到选项。**组件配置通用入口见阶段 2「组件配置（components）」**（structure 文件 components 字段 / staticAssemblies / staticPrefabUpdates 三入口）。
  2. **节点图已挂载到该实体**：`gsts assets:mounts attach <entity-id> --graph <graph-id> --entity --write`，没挂载事件没有 graph 接收方。
  3. **DSL `whenTabIsSelected` 已写**：`f.multipleBranches(tabId, {1:…, 2:…, …})`，tabId=1..N 对应 options 顺序。
  - 缺任何一件 → 选项不显示或点不动；用户测试**必失败**。
  - 写回路径：CLI → 编辑器重载/重放确认（场景实体 root5 组件槽可能是独立副本）。
  - 编码细节：`docs/game-engine-knowledge/components.md` + 实战参考 `examples/rubik-2x2` 的控制器（sphere r=3 center [0.1,0,0]，6~10 个 options）。
- 编辑器配置最小样本后，用相邻快照调查闭合 GIL 编码（editor-incremental-gia-investigator 流程），再做批量配置。
- **编辑器保存行为**：地图刚创建后，用户在编辑器**第一次手动保存**时，游戏引擎会自动补全地图**骨架定义**（默认实体 11 个、布局规范化等，与信号无关）；保存后必须重新比对/回读，不能假设磁盘与编辑器内存一致。
- **完成判断**：仅 `assets:mounts list` 显示挂上 ≠ 通过，必须进游戏目视「选项卡浮现 + 选中能触发」才算通过（2026-08-22 足球阶段 0 实证：仅挂图未配 tabBar，玩家点不动）。
- rubik-2x2：魔方实体上 6 个选项卡 R/L/U/D/F/B（tabId 1~6，2026-08-13 已闭合）。

## 5. 节点图逻辑

- 读图：`gil-node-graph-reading`（从关卡全景到单节点数据源的追踪 + explain 词汇表）。
- 改图：`gil-node-graph-editing`（快照备份→候选→回读→写回，fail closed 不猜字节）。
- 事件挂载：`docs/game-engine-knowledge/graph-mounting.md`（实体挂载节点图、事件→节点入口）。
- **引擎规则速查（先查再问）**：`references/engine-rules.md`——坐标系（Y 垂直上、XZ 地面）、运动器 6 类全表与选择准则（无椭圆类，轨迹用分段直线）、关键事件 payload（含 whenEntityIsCreated / whenBasicMotionDeviceStops / whenTimerIsTriggered）、关卡实体（g.stage）、动态创建（createPrefab 无 GUID）、定时器同步推进、输入锁模式。设计/实现前先翻它，避免向用户重复问已沉淀的规则。
- **组件前置依赖**：运动类节点（如旋转运动器）要求目标实体带**基础运动器组件（basicMotion）**，否则节点执行时报错（P4 最小实验真实踩坑：用户手动补组件后日志恢复正常；基础元件模板自带 preset=default）。**basicMotion 组件配置入口见阶段 2「组件配置（components）」**——重建元件时 structure JSON 漏配 components 会导致实体继承时组件丢失（足球实证）。

### 节点编写与二次核验（判据在此，完整清单见 `references/node-graph-playbook.md`）

- **预算**：单图 `gameNodeCount ≤ 2000`（复合 impl 递归展开之和），`gsts assets:node-graphs nodes --gil <map>` 检查；
  超限拆图 + 信号/变量事件跨图，拆复合不解决负载。
- **膨胀三源**：helper 被 N 分支各展开一份；条件分支改变量/序列索引（1846→753 实证）；常量表走字面量。
- **复合硬规则**：exec 链首必须普通节点；有 outflows 必须显式 `f.outflow`；`start_timer` 不用 0.0；
  `finiteLoop` 完成流不自动续接。**删除复合定义危险**（ID 前移→拒载），改名保留。
- **核验顺序**：`decode-gia` 核预期 → 注入 → `list-gil-node-graphs` 全景 → `explain` 逐条对逻辑 →
  `nodes`/`scan-gil-signals`/`scan-gil-var-pins`/`check-gil-composite-refs` 定点检查 → 才进游戏。
- 技能分工：写 DSL → `dsl-nodegraph-development`；读图 → `gil-node-graph-reading`；改图 → `gil-node-graph-editing`；
  客户端图 → `client-nodegraph-development`；复合 → `composite-docs-navigator` + `docs/composite-library/README.md`。


### 复合节点编写（2026-08-14 方法论沉淀——重要技能）

- **原则：能做成复合节点的，一定往这个方向靠**——即使未被别处使用也不亏（布局清晰），
  别处复用更赚，跨项目复用是巨大资产。
- 两种价值：**复用型**（多处调用）+ **封装型**（单次调用但"一件事"范围清晰，如自旋/层筛选）。
- 能力边界与编写步骤见 `references/composite-authoring.md`；通用型复合（比较/数学扩展）是跨项目资产。
- **使用层总纲见 `docs/game-engine-knowledge/composite-usage-guide.md`**（何时复合化 5-7 节点标准、
  四种形态分类、接口设计、调用流/事件流/混合三模式参考实现、已知边界、验证流程、设计检查清单）。
### 玩法逻辑架构模式（旋转类，完整推导见 `references/rubik-2x2-case.md`）

**内部状态**（复合节点 + 图变量）与**表现**分离：表现 = 每块「自旋（局部轴，localAxis = R^T·worldAxis）+ 分段直线
逼近 90° 圆弧（官方无圆弧运动器）」，段推进用定时器序列，**不用停止事件驱动多实体**（段号会被交错弄乱）；
旋转期间用 bool 图变量做输入锁。硬约束：方向变量三处同名一致；每轮只改一个可归因变量；新节点先最小注入验证
保留再上生产（"引擎不认"可能整图拒载/重存被删）。


### 物理状态机玩法（细节见 `references/physics-state-machine.md`）

刚体球/道具用「state 变量 + 每状态独立 tick 复合」表达，图变量（pos/vel/spin）是唯一事实源，运动器只做视觉插值。
三条最容易踩的：①贴地滚滑**不积分重力**（否则永久微弹）；②碰撞用标准反射公式，不要分量各自反向；
③`whenBasicMotionDeviceStops` 按运动器名各触发一次，双运动器驱动同一 tick 会**每 tick 执行两次**，入口必须用
`f.equal(evt.motionDeviceName, new str('<主运动器名>'))` 过滤。其余（三力积分/状态转换/对称门）见参考文件。


### 节点图治理要求（用户 2026-08-12 严格三要求）

- 结构要合理复用（同逻辑抽复合/共用子图，不复制粘贴）。
- 布局合理：变量可多处引用，但消费节点离变量定义处不能太远，否则跨线交叉混乱（自动布局算法本身没问题）。
- 避免细节问题：严禁"设置节点变量为空"（变量名不填/值不填）。

### 调试与验证工作流（2026-08-13/14 魔方 P4 实证）

1. **编译 + IR 断言**：编译后检查节点统计（总数 < 2000、关键节点族）；用 dump_gil_index.ts 回读注入后真实图结构。
2. **日志驱动调试**：用户反馈 → 最新 Beyond_Debug_Log（退出游戏落盘）→ gia_log.py records/frames --gil 逐帧核对
   （位置读取、字典查询、运动器参数——帧值是铁证，不猜）→ 根因 → 修复 → 注入 → 复验。
3. **每层证据独立**：编译成功 ≠ 注入成功 ≠ 游戏行为正确（v5.1 注入成功但字典空 → 实体不动）。
4. **引擎语义用矩阵反推**：rotation 欧拉（YXZ 内旋）→ 矩阵 → 对比候选语义（轴局部/世界）。
5. **修复链留痕**：每版缺陷/证据/日志文件记录（PROGRESS + motion-devices.md 验证记录节）。
6. 编辑器兼容性：某些结构"能执行但日志出问题"；逐节点添加/删除再添加回来，游戏可能自动修复（重存会规范化/删除引擎不认的节点）。

> 新技能：DSL 生产路径方法论（受限子集/节点预算/踩坑）用 dsl-nodegraph-development；
> 日志逐帧分析用 debug-log-investigator。

## 6. 编译注入

- 加载 `verify-injection`：专用验证地图 + `verify/<分支>/<分支>.ts` + `gsts.verify.config.ts` 编译注入。
- config 平时不配 inject（否则编译报 `target gil not found`），注入前临时加。
- 每分支一个验证点，编码成功/自动测试/注入/游戏内验证分层报告。
- **挂载图到实体**（事件触发前提，P4 用）：`gsts assets:mounts attach <实体ID> --graph <图ID> --gil <地图.gil> --write`；挂载后 whenTabIsSelected 等事件才会在实体上触发。
- **注入后先回读核验再进游戏**（用户 2026-08-13 要求）：直接写代码生成的节点图可能有 bug，先读真实 GIL 确认节点/连线/参数与意图一致，再让用户去游戏。

### 端到端注入顺序纪律（2026-08-16 灯阵回归实证，按此顺序一次跑对）

`信号注册 → 玩法图注入 → 实体 import → 挂载 attach → 重载编辑器并保存 → 游戏`。顺序不可颠倒：实体 import 会重写
root 5/6，先 attach 再 import 会丢挂载。import 前 root4 定义必须已在目标地图（否则 CLI 当官方直引、编辑器丢弃实体）。
信号 register 后 `inspect` 核版本一致（v≥max(3,ceil(3N/4))）。**每次写回后让用户先重载编辑器再保存**——旧内存保存
会覆盖磁盘写回（"变更消失"先对 hash）。**游戏拒载不产生日志**（"进不去+无新日志"走三版本差分，别等日志）。


### 信号参数默认值规则（第 4 次信号错误根因，2026-08-16 已修）

- 发送信号（send_signal）节点的**已连接 InParam 不得携带默认值**——vendor Pin.encode 对
  value=null 的 Vector 会补空 VectorBase，引擎信号参数校验拒绝 → 游戏报"参数错误"拒载。
  编译链 post-encode 已统一清除（占位 300000/300001），写新玩法代码无需额外处理；
  若手工构造 GIA 需遵守：已连接参数 value 必须为 null，字面量参数（如 hop=1）可带值。
- 完整规则与三版本差分证据见 `docs/game-engine-knowledge/signals.md`「信号节点参数默认值」。

### 编译产物验证与真实地图注入（2026-08-20 魔方性能优化实证）

- **编译产物 `.gia` 验证用项目根 `tools/decode-gia.ts`**（配 jq 查 accessories 复合名/compositePins/主图节点）；
  `dump_gil_index` / `explain-gil-node-graph` / `parse-gil-node-graph` 只吃 .gil 地图，对 .gia 报"未找到节点图"。
- **注入前先备份**：`cp <地图.gil> .gsts/backups/<名>.bak` 并 sha256sum 记录；注入后 sha 变化与候选一致才算成功。
- **注入环境（Win11）**：真实存档在 `%LOCALAPPDATA%Low\miHoYo\原神\BeyondLocal\110170759\` 下的
  `Beyond_Local_Save_Level\<mapId>\<mapId>.gil` 与 `Temp\<mapId>.gil` **两份**——注入命令只写 Save_Level 那份，
  必须手动 `Copy-Item` 覆盖 Temp（编辑器/游戏读 Temp），否则"注入成功但游戏是旧逻辑"；备份目录
  `~/.genshin-ts/backups` 只读时用 `APPDATA=<项目可写目录>` 重定向。Linux/Wine 路径口径已作废。
- **注入后两件事**：① 读图自检（`explain-gil-node-graph --composite` 验证被调复合 inflows 非空/执行流条数、
  `scan-gil-var-pins` 0 违规）② **Temp 同步**：编辑器活动目录 `.../Temp/` 的同一 .gil 需手动复制，
  否则编辑器显示旧图（2026-08-20 实证：注入命令不自动同步 Temp）。

## 7. 游戏日志验证

- 加载 `debug-log-investigator`：Beyond_Debug_Log 逐节点执行记录（执行顺序、输入输出、变量、控制流分支）。具体命令/脚本/格式踩坑全部在该技能内（如 `gia_log.py latest` 定位最新日志、脚本在技能目录 `scripts/`），这里不重复。
- **真机试玩与取数走 `device-playtest-loop` 技能**（2026-10-17 起）：`ys-playtest-start/stop` 自动开退试玩、`ys-gui-slot` 一次拿焦点跑完整批、`ydotool` 爆发注入、`_ys-ui.sh` 40×40 像素判据、`ys-lookd` GPU 识别常驻服务。⇒ 本阶段的"用户去游戏玩一次"升级为「**机器跑完整批实验 → 用户终裁体验**」；一个试玩周期 ≥3 分钟，**一周期的所有实验必须一次做完**（铁律见根 `AGENTS.md`）。
- **先模拟器后真机**：`gsts client:sim`（headless 桥，spawn 模拟器 `studio/cli.mjs`；动作 `get`/`patch`/`playStart`/`playRun`/`playStop`，`--sim-root` 默认 `/home/h/miliastra-beyond-simulator`）能证明的（UI 树/字段/试玩）先在模拟器跑，真机只留它证明不了的事（真实输入、渲染、负载、真机 API 差异）。
- 改图 → 编译 → 注入 → 用户运行 → 落盘日志 → 解析比对，还原节点执行过程破译引擎规则。
- **节奏**：用户每次去游戏真实玩一次就会产生新日志（“我每次玩一下就有新日志”）；游戏核验与日志解析是同一闭环的两面，缺一不可。
- 游戏内日志面板缺失 ≠ 没有执行记录：`.gia` 文件里可能完整（FaceTurnU 面板缺失但 .gia 有 44~48 帧记录）；先查 .gia 再怀疑图本身。

## 8. 知识沉淀与收尾

- 每轮更新 `examples/<game>/PROGRESS.md`（状态表：规划/建模/输入/逻辑/验证 + 变更记录 + 待闭合规则清单）。
- 新闭合规则同步两份文档：`static-gil-model-builder` 技能参考（建模技能）+ `docs/game-engine-knowledge/`（知识引擎权威）；局部经验只进案例文档。
- 工作流/结论变化时按 PKC 流程录入（`python tools/pkc.py`，pending→Authority 已提交基线后 approved）。
- **git 提交纪律**：未经用户明确指示不提交；用户指示"提交"时按主题分批（如：①工作区其他未提交文件 ②游戏项目相关文件含新技能），每批一个 commit，提交前 `git diff --check`。
- 每轮结束做规则反馈检查：本轮的源码/测试/真实 GIA/用户反馈是否与 AGENTS.md 冲突。

## 9. 子代理分包（大任务可选）

- 任务拆成独立工作包（如 W1 只读验证 / W2 小手术 / W3 核心重建），每包独立验收；用 `isolated-model-evaluator` 派子代理执行，主代理校验后写回真实地图。
- 子代理完成后复盘（`task-trace-review`），产出两类优化：通用类（任务分配/信息提供方式）+ 项目类（本项目踩的坑）。

## 状态分层（禁止混称"完成"）

```text
计划就绪 → 候选就绪 → 写回成功 → 用户视觉核验通过 → 游戏行为验证通过
```

## 案例速查

详细案例（地图 ID、元件清单、已闭合规则出处、视觉迭代历史）见 `references/rubik-2x2-case.md`；引擎通用规则（坐标系/运动器/事件/关卡实体/定时器）见 `references/engine-rules.md`。