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
`static-gil-model-builder/production-workflow.md`，不要凭记忆写 scale。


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
