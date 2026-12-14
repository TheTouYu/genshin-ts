---
name: client-nodegraph-development
description: 服务端调用客户端节点图的完整开发链路：客户端计算路线选型与最小通路（角色技能 20002 按需单次 / 造物 20008 常驻 15Hz 循环 / 五D seqlock 可靠通道三路线）→ 技能配置（6+瞬发绑 20002 图）→ addCharacterSkill 装配 → createCustomSkillInstance → castSpecifiedSkillInstance 施放 → 客户端图「节点图开始」执行 → 信号/变量回传服务器，以及客户端图 DSL 编译注入差异、通信手段矩阵、"链路帧级全对但客户端图不触发"排查决策树（禁锢状态/技能类型/绑定形态/装配四嫌疑）。当任务涉及：客户端节点、客户端图、客户端计算、把计算搬到客户端/客户端算力分载/最小通路、gstsClient*/g.characterSkill、20002/20008/20010 等客户端图类型、服务端调用客户端、技能实例创建与施放、客户端图不执行/不触发、客户端信号回传、客户端读变量——必须使用本技能，哪怕用户没明说"客户端"。
---

# 客户端节点图开发（client-nodegraph-development）

把计算/逻辑放到客户端节点图执行（降服务端负载、做客户端表现）的完整方法论。核心是一条
**已验证的服务端→客户端调用链**与一套**排查决策树**——这条链 2026-08-31 在魔方 A 线上
踩了六轮坑才闭合，全部坑已固化为本文检查点。

## 证据基线（2026-08-31）

**20008 数值核验补充（2026-11-28，生产图复算与真实GIL回读；游戏手感待验）**：
数据节点表达式是活线。限速比例、积分前位置/速度、反射法线/点积、后续仍消费的接触布尔量，
都先写局部变量再依序改状态；`const`别名不构成快照。数学等价改写要用数值例核对，
`|vec(D,0,0)|=|D|`不能替代平方根。扫掠求交同时检查当前有限线段`t∈[0,1]`。
可复用仪器：`examples/football/scripts/verify-coop-kernel.mjs`执行读回生产图；
`verify-coop-candidate.mjs`检查模型/变量/真实计时器/执行流。离线PASS后仍取新客户端日志量频与负载。

- 足球 1908 造物+seqlock 通路 E1 收口（2026-09-02 日志 3089：fb-phys 15.4/s、
  37/37 信号零丢失；E2 局部变量不跨施放保持定论）。
- 跑通地图：**1073741915「变量」**（日志 3040/3044，6+瞬发+20002 全链）与
  **1073741916「GSTS核验-变量C2S」**（日志 3008，手段 3 闭环）双参照；
  官方参照 1073741913（日志 3030）。
- 标准源码模板：`verify/d2-client/d2-skill.ts`（服务端施放图）+ `d2-client-skill.ts`
  （客户端图）+ `signals.ts`——照抄起步。
- 排查案例库：verify-injection 技能 `references/verified-cases.md`「D2 客户端」节教训①~⑦。

## 〇、路线选型与最小通路（新任务从这里进，2026-09-01 补）

**选型表**——"把计算放到客户端"先问计算形态，三条已验证路线：

| 计算形态 | 路线 | 频率/时序 | 前置成本 | 什么时候不选它 |
|---|---|---|---|---|
| 事件驱动单次（按键/触发时算一次） | **角色技能 20002**（一节链路） | 按需单次，服务端主动 cast | 最低：图+技能配置+信号，全 CLI 可做，零编辑器环节 | 常驻高频循环（每次都要服务端再 cast 一次） |
| 常驻高频循环（物理 tick/持续轮询计算） | **造物 20008**（五C 章） | 15~16/s 自主循环，客户端 AI 触发，服务端零施放节点 | 中：多 20007/20009 两图 + 用户编辑器配置 4 项（README ⑦） | 单次触发（牛刀杀鸡，还要麻烦用户配编辑器） |
| 多变量批量任务下发，要零丢失零撕裂 | 造物 + **五D seqlock 门** | ~5 任务/s 可靠通道 | 高：寄存器组+dispatcher+门控全套 | 单变量、单写者、低频（人手速率）任务——先走最简形态：任务变量+epoch 回声确认即可；出现并发写者或撕裂再上全套（实测：单写者复制延迟 0~1s、并发双写者 6 任务丢 2） |

**最小通路的定义**：一条数据端到端走通 = 服务端写任务 → 客户端读到 → 计算 → 信号回传 →
服务端 onSignal 收到结果。**先打通这条链**，可靠性（五D）与吞吐扩展（复制通道）按需再加。

**三条通用前置（缺一必在编译期或运行期失败，全部实证）**：
1. 信号必须先存在于**本次编译实际解析的存档注册表**。单独生成`--output`候选但仍让编译器读取旧存档，
   会报信号编码错误。可先在工作区按`<隔离根>/<uid>/Beyond_Local_Save_Level/<map>/<map>.gil`
   保存已注册的候选，用`GSTS_BEYOND_LOCAL_ROOT=<隔离根>`编译并保持`--noinject`；无需提前写真图。
   2026-11-30足球`prepare-roster-candidate.mjs assets`与五图编译/候选回读已验证此路径。
2. 客户端图要读的**实体自定义变量**必须资产预注册（见三-8）；**图变量** DSL 声明即生效免注册。
3. 源码里的图 ID/configId/信号名必须**回填真实值**再编译——占位 ID 编译能过但注入到错图位。
4. **引用型 ID 要"对号"不只是"存在"**（2026-09-04 E0 实证，比前置 3 更细一层）：技能配置绑定的
   图 ID、状态里配的槽位号、服务端装配用的槽位枚举，三者**必须互相指到同一处**。E0 的目标单位状态
   实测指向 `CustomSkillSlot12`（wire 枚举 3132），若装配链按惯例写 `CustomSkillSlot1`(3121)，
   编译/注入/读图**全绿**、游戏里定时触发找不到技能=**静默零帧**。故把这类枚举**写进 decode 断言**
   （`enum:3132:1` + 反向断言 `非 3121`），别只断言节点个数与常量存在。

**造物路线最小通路**（逐步命令 runbook 见 `references/creation-path/README.md` ①~⑧；
基础模板 `templates/zaowu-basic/` 5 件套+编译配置，可靠性层 `templates/zt-lane/` 六件套）：
只读盘点 → CLI 写资产（信号 / 20008 技能图 / 20009 状态图 / **20007 决策图** / 20000 监听图
挂载 / 28+瞬发技能配置；20007 于 2026-09-02 接入 CLI：自动节点与 20009 同族 200126/4000+f11，
folderId 58/typeValue 6600，1915 差分证据同构验证）→ 复杂造物 4 项编辑器配置 →
回填 ID 编译 → wire 断言 → 批量注入 → 用户测试。
验收 = 服务端 f22 onSignal 打印 + **20008 图族 f8=4194308** 客户端记录 + 小体型模型 15~16/s
（客户端记录需详情日志且**按图开：只开目标 20008 图**，服务端图/同链图/旧高频图都不开——细则
与频率判定表见 creation-path/README ⑧）。

**角色技能路线最小通路**（一节链路 + `verify/d2-client/` 模板）：
20002 图 + 6+瞬发技能配置（body-f5 绑图）+ 信号注册 → 服务端 add→create→cast 链编译注入 →
验收 = 五节四层签名（armed/created/cast-fired 打印 + f8=2097154 + onSignal）。

**断言/排障速查（执行者高频踩坑，2026-09-01 会话实证回灌）**：
- decode-gia 输出 JSON 的节点通常在 `.graph.graph.inner.graph.nodes[]`，节点类型字段在
  `genericId.nodeId`——先照这条路径取，取不到再逐层 `keys()` 探测；**不要上来就徒手逐层挖**
  （完整 decode/wire 断言 playbook 见 gil-node-graph-reading 技能 Step 3.5/3.6）。
- 20008 图局部变量**不跨施放保持**（2026-09-02 足球 1908 实测推翻旧断言：15Hz 反复施放下
  `tick.set(tick.value + 1n)` 单名形态回传**恒 1**——每次施放=新图执行上下文，Get 重新按默认值
  创建、执行结束即丢弃）。跨拍状态需求走实体自定义变量（服务端单写者）或物理降频，勿依赖图内
  局部变量跨拍存活。
- 信号参数布局 `(tag:str, e:int)` 免 donor；重复的非 str 参数类型必须有同构 donor，否则注册
  fail closed。

## 一、调用链模板（已验证形态，直接抄）

完整可抄代码与帧级预期见 `references/cast-chain-template.md`。骨架：

```
【资产准备·一次性】
1. 客户端图：g.characterSkill({id, name}) → type 20002 角色技能图（编译注入同服务端图）
2. 技能配置：assets:skill-config create → 6 模板(自定义技能)+瞬发 → body-f5 绑 20002 图
   · 模板×图类型硬约束：6↔20002、36↔20010、28↔20008（错配 fail closed）
   · 程序化施放选 6+瞬发；36 普通技能需按键/操控状态（未受控 Cast 静默无效）
3. 回传信号：assets:signals register（客户端发送节点必须绑定真实信号三元组）

【服务端施放链·每次调用】（角色实体动态获取四步 + 装配 + 实例 + 施放）
玩家列表[0] → getAllCharacterEntitiesOfSpecifiedPlayer(player)[0] → 角色
→ addCharacterSkill(角色, configId, CustomSkillSlot1, OriginalSlotSkillHandling.Destroy)
→ createCustomSkillInstance(角色, configId) → 实例ID
→ castSpecifiedSkillInstance(角色, 实例ID, false)   // 实例ID 非配置ID！
→ 客户端图「节点图开始」顺序执行（一次 start 全算完，无定时器）
→ sendSignalToServerNodeGraph(信号, 参数...) → 服务器图 onSignal 监听
```

- **UI 控件事件触发已预置技能（2026-09-05 用户实测修正，直接抄）**：
  - UI 控件事件（`whenUiControlGroupIsTriggered`）的接收图**必须挂载在玩家模板/玩家实体**上
    （玩家模板 def 1086324737 + 1086324737..745 副本），**不是角色侧**；角色侧挂载收不到 UI 事件。
  - 技能应先“创建/保存为节点图”（技能配置 + 20002 客户端图绑定已存在），并在角色就绪后
    **一次性 `createCustomSkillInstance` 拿到实例 ID** 保存（图变量/玩家变量）；收到 UI 事件时
    在玩家图里取该玩家的角色，只用已存 ID 调 `castSpecifiedSkillInstance(角色, ID, false)`。
  - **不要**每次 UI 点击都 `addCharacterSkill` + `createCustomSkillInstance` + `castSpecifiedSkillInstance`
    一条龙；也不要用 `castSkillFromSpecifiedPanelSlot` 代替已存实例 ID 的 cast。
    （技能已预置到角色时不需要 `addCharacterSkill`。）
  - 参照实现：`examples/football/src-fb/fb20d-ui.ts`（2026-09-05 已按此修正并注入）。

- **第二条触发通道：引擎侧「定时触发技能」单位状态（结构在位、行为未验，2026-09-04 票 20 E0）**
  上面整条链的隐含前提是「**服务端每次都要 cast 一遍**」；若把触发权交给引擎，服务端只需
  **一次性装配**（`addCharacterSkill` + `addUnitStatus`），之后角色按状态配置的间隔自动施放
  → 脱离造物路线的距离节流（见五E）。官方语义出处=`auxiliary-appendix:1009`；状态效果 ID
  **2110001**，参数槽 `3=技能槽位(f4=槽号+20)` / `11=触发间隔` / `10=技能引用`。
  参照实现（**结构层已核验、游戏行为零证据，勿当"已验证形态"直接抄**）：
  `examples/football/src-fb/fb20c-loop.ts`（20002 探针：图内时钟 + finiteLoop 时间驱动子调度，
  **圈数上界 + 时钟预算双闸**）+ `fb20c-server.ts`（装配 + 施加状态 + 信号到达面）+ `signals20.ts`。
  ⚠️ 三个易错点（本轮全部实测踩过或逮住）：
  ① 状态里配的**槽位可能与你装配的槽不一致**（E0 实测该状态指向 `CustomSkillSlot12`；
     装配若写槽 1 = 编译/注入/读图全绿、游戏里定时触发找不到技能 = **静默零帧**）
     → 先跑 `audit-map-assets.ts` 盘点，并把槽位枚举写进 decode 断言（`enum:3132:1` + 反向断言非 3121）；
  ② 该状态资产**可能早就存在于地图**（用户不必"新建"，只需配参数——别按计划请用户白做一遍）；
  ③ 状态**默认持续 1.0s（非无限）**→ 观测窗口只有 1s，Q1 到达率会断崖（不是判负，是样本窗口）。
  判负出口：若间隔钉在 ~1/s 或状态无法触发瞬发技能 ⇒ 回造物路线（本节 cast 链原样有效）。
- **cast 施放的是技能实例 ID**（create 的返回值），不是配置 ID——首坑。
- **实体必须是角色实体**（角色列表[0]），不是玩家实体——玩家无角色技能组件。
- 同 tick 装配→创建→施放可行（3044 一条记录内全链完成）；实例 ID 跨 tick 中转用
  玩家实体自定义变量（官方形态）或图变量（DSL 声明即可，无需注册）。
- `addCharacterSkill` 的装配前提：d2-skill.ts 注释"create 前提=角色已装配该配置"——
  但 1915 无装配节点也通（3044），装配状态可能在地图存档持久化；对新角色保守起见保留装配步骤。

## 二、写链前四问（前置检查，全部实证过）

1. **角色实体寻址**：角色实体**不可 GUID 查询**（`entity(字面量)` 编译成 Query Entity by
   GUID，对角色返回空实体，链路静默失败）——必须 玩家列表[0]→角色列表[0] 动态取。
   静态控制器/物件实体才可用 entity(id) 字面量。
2. **变量注册**：编辑器/CLI 未注册的**实体自定义变量**读写=读不到（set 后 get 空）；
   **图变量** DSL `variables:{}` 声明即生效无需注册；跨节点传值优先节点返回值数据流直连。
3. **timer capture**：定时器回调不能 capture 外层实体变量——回调内字面量重建或节点现取。
4. **角色控制状态**：角色带控制类单位状态（**'禁锢'**等，常为编辑器侧施加）时——
   **cast 帧全对但技能静默不释放、客户端图零执行、addCharacterSkill 返回空**。
   排查判据见第五节决策树③。

## 三、客户端图 DSL 与编译注入差异（九条实证）

1. **单文件 entry 编译失败**：`entries:['./src/xxx.ts']` 只编客户端图会报
   `gsts.fCharacterSkill is only available in client_character_skill_* ctxType` ——
   必须用**主配置**（含全部图）`--noinject` 编译出 .gia，再单文件注入。
2. **gsts 类型守卫**：20010 内容注入 20002 图位被拒（`client graph types cannot be
   auto-corrected`）——fail closed 正确行为，改 DSL 入口类型（g.characterControlSkill ↔
   g.characterSkill）匹配目标图。
3. **客户端图 ID 段**：起始 1082130433（用户地图实测），`assets:node-graphs create --type
   20002|20010|...` 自动分配；folder typeValue：20001→2100、20002→2200、20006→6300、
   20007→6600、20008→6700、20009→6800、20010→7400。
4. **不经 mounts attach**：客户端图的执行通道=技能配置绑定（body-f5/事件轨道），不是实体挂载；
   注入后哨兵=图名变 `_GSTS_<gia基名>` + nodeCount 变化。
5. **信号类客户端图编译期需 inject 指向目标 gil**（读信号注册表），主配置 inject 已含 mapId 即可。
6. **str/int/bool 是全局转换函数**：从 'genshin-ts/runtime/value' 导入得到类构造器，运行时报
   `Class constructor str cannot be invoked without 'new'` —— 用客户端图 DSL 上下文的全局版。
   （2026-09-16 足球补充，含一次自纠：**类形态本身没问题**——`new float(2)` 在客户端图能正常编译
   （基线实测 exit 0），且与全局 `float(2)` 形态生成**逐字节相同的 IR**。真正会炸的是**别名不彻底**：
   一旦为让字面量位用全局 `float(…)` 而写成 `import { float as floatValue }`，源码里残留的 `new float(…)`
   就落到客户端 ctx 的全局转换函数上 → Stage-2 报 `TypeError: float is not a constructor`，报错点在任意
   残留位置——别名=全文件同步改名。用法边界：`LocalVariable<number>.set()` 只收 number，float 字面量走全局
   `float(1)`（IR 实参 `{"type":"float","value":1}`）；`f.*` 节点参数收 `FloatValue`，类形态也收。
   参照 `examples/football/src-fb/{fb-phys2,fb20c-loop}.ts` 与 commit 94e8d05。）
7. **entity helper 无参陷阱**：`f.getPlayerEntityToWhichTheCharacterBelongs()` 无参 self 版
   只在 interface 声明、类实现只有带参版——TS 不报错但运行时 undefined → `Invalid value type:
   entity`。客户端图拿玩家实体用 `f.getCurrentCharacter()` + 带参版。
8. **客户端图读自定义变量必须资产预注册**：动态创建变量客户端读无 OUT 帧（判据：客户端帧
   head=04 只有 IN0/IN1 无 OUT 行 = 变量不可见；3007/3008 受控差分实证）。
9. **预注册的声明落点 = 客户端可见性的决定因素（2026-09-04 魔方 1914 实证，日志 3143 行为层）**：
   - **元件 def 级声明（root4）不传导场景实例（root5）**——服务端能读实例运行时值、客户端读同一实体返回空
     （复现链：任务拍加权和恒 0 → 全 'xr' 撕裂回执 → 求解不动）；
   - 客户端要读的变量必须声明在**实例本层**（root5.1[entity].7{f1=1 自定义变量组件}.11 条目；wire 与复盘见
     `docs/game-engine-knowledge/retrospective-2026-09-04-client-cross-offload.md`）；
   - CLI `assets:custom-variables --entity <id>` 自动识别元件/场景实例（2026-09-04 补全，84819bb）：
     无变量组件槽时从零创建（f7{f1=1,f2=1,f11{}}）；错误不再被 prefab 兜底掩蔽；配置 `syncInstances`
     支持元件修改传导引用实例（含 f2={f1=defRef} 普通摆放实例形态）；
   - 读空排查三连问（用户 2026-09-04 指引）：①变量声明成功了吗（--list 核对**声明层级**）→ ②客户端
     拿到的实体对吗（帧 IN0:Entity 与服务端同读对照）→ ③实体上值真的在吗（编辑器变量面板查看）。

10. **编译客户端图必须用构建后的 dist CLI（2026-10-24 实测，最坑的一条）**：用
    `npx tsx src/cli/gsts.ts` 时，入口 `.gs.ts` 里 `import 'genshin-ts/runtime/core'` 被 tsconfig.tsx
    解析到 **dist**，而 runner 自己的 graph registry 在 **src** ⇒ 双副本，`buildAllGraphRegistriesIRDocuments()`
    拿到空数组：**IR 恒为 `[]`、`GIA 0 个、退出码 0**（假绿，日志只少几行 `[ok]`）。
    正确写法：`npm run build` 之后 `node dist/src/cli/gsts.js --config <cfg> --noinject`。
    判据：日志有 `[ok] <name>.json`（体积 >1KB）且 `GIA 全部生成完成（N 个）` 且 N≥1。
    自证样板：`examples/client-kit/`（门禁 `scripts/check-client-kit.sh`）。

11. **取玩家真实位置：玩家实体 → 子实体列表 → 角色实体（2026-10-27 用户指路 + 官方元数据核实）**：
    - `getListOfPlayerEntitiesOnTheField()` 取到的是**玩家实体**；`getEntityLocation(玩家实体)` 在 beyond
      常读出 ≈0（不是真位置）。
    - **可用路径**：`getSubEntityList(玩家实体)`（官方「获取子实体列表」`get_sub_entity_list`，角色是挂在玩家实体下的
      子实体）→ 取 `[0]` = **角色实体** → `getEntityLocation(角色实体)` = 真实坐标。
    - **不可用**：`getActiveCharacterOfSpecifiedPlayer`（官方说明「仅经典模式可用」）、`getPlayerSCharacterList`
      —— 两者在 **creation_skill 的 beyond 模式编译期直接报** `CLIENT_NODE_UNAVAILABLE ... is not available in beyond mode`。
      查证入口：`src/definitions/client_method_modes.ts` 的 `CLIENT_NODE_TYPES_BY_SUB_TYPE_AND_MODE`（生成表）与
      `resources/client_node_metadata.json`（官方节点元数据，含每个节点支持的 graphType/subType）。

## 四、客户端↔服务端通信手段矩阵

### 拆分现役循环图前先查协议

1. 对照交接后的回滚记录、当前源码和存档读回。按实体、类型、写方、读方列清变量，连复合内部一起查。旧实验的变量可能已经改作他用。
2. 把设备、选中玩家、席位、动作模式和瞬时事件分开。沿发送前最后一次赋值查常规包、触球、重置和同拍组合，再查每个消费者如何解码。阈值解码器可能把新增高位当成事件。
3. 先用同一段客户端帧做离线回放，比较原包能提供的信息和拟新增的字段。帧里能读到的值，服务端只有收到或自行取得后才能用。并行监听器各自去重，不依赖另一个监听器已经写完镜像。
4. 先让服务端只记录判定，测实际执行频率、负载、失联降级与分歧，再考虑接入控制。图节点总数用于编译预算，分支、循环和复合的执行开销要另测。


| 方向 | 手段 | 状态 | 备注 |
|---|---|---|---|
| S→C 触发 | 技能施放（本技能主线） | ✅ 6+瞬发+20002 闭环 | 36+20010 需操控状态 |
| S→C 数据 | 自定义变量共享（手段 3） | ✅ 3008 闭环 | 客户端读须预注册（三-8）；N 变量批量+同步保障走五D seqlock 门 |
| C→S 数据 | 信号 sendSignalToServerNodeGraph（手段 4） | ✅ str/int 已验；**引擎信号参数上限=10（用户知识 2026-09-03），超限注册可过但运行不可用——超限合并同组浮点为 vec3**（fb_ball_state 12 参标量→6 参 vec3 定稿，已注册+服务端消费图编译过，端到端待 04/05 游戏收证）；vec3 参信号注册表有先例（football_push） | 20008 图内运行时合法（1915 实证）；服务端拆分量 f.split3dVector(params.x).xComponent |
| C→S 持续计算结果 | **拍门握手**（服务端 0.2s 定时器置 gate 变量 → 客户端 15Hz 拍读 gate 开才积分 → 信号回传 → 服务端 first-wins 提交镜像+驱动视觉） | 结构层已验（2026-09-03 R2.2，fb-server 222 节点）；行为层待注入复测 | 参照实现 `examples/football/src-fb/fb-server.ts` + `.scratch/football-v2/issues/02` 执行备注（枚举/唤醒/瞬移门契约）；与五D seqlock 互补：五D=任务下发可靠性，拍门=结果回传节拍 |
| C→S 事件 | notifyServerNodeGraph（手段 4b） | ✅ 3011 闭环 | 三字面量参数 |
| — | 操控状态（手段 2） | ❌ 未闭环 | 勿走 |
| C busy 锁 | addUnitStatus（客户端加状态） | 官方用法 | 我方待验 |

**「这条消息是谁发的」不在信号里（2026-11-29 实测）**：服务端「监听信号」三出参（事件源实体/事件源GUID/信号来源实体）
在图挂在关卡实体时**恒为图宿主**（34/34 条日志记录），官方也写「所有服务器节点图都可以监听到该信号」= 广播语义；
多人身份采用**服务器定向推送席位＋客户端回执**，不要只依赖`PlayerSelf`自定义变量读取：
2026-11-29真机3533证明该读取可为空，玩家实际编号可为5和1，第二人不等于编号2。
服务器枚举`getListOfPlayerEntitiesOnTheField()`保留稳定内部席位，定时覆盖晚加入/离开/角色替换；
`sendSignalToClientScript(信号,目标玩家,席位)`定向下发，Lua注册处理器并回报，动作显式携带席位。
未知席位拒绝输入，不能默认P1；宿主不同的监听图须从同一个实体名册解析。
足球3537全5716拍第二席位为空是反例；`verify-roster-server.mjs`与严格Lua host覆盖该链的离线层，
不能代替跨设备真机证据。细节与反模式（`players[0]` 必串人）见
`lua-2d-ui-game-build/references/23-client-server-bridge.md`。

## 五、日志验证与排查决策树

**成功签名**（四层全齐才算通）：
1. 服务端 print（armed/created/cast-fired 等链路打点）
2. cast 帧：`IN0:Entity=角色 IN1:Integer=实例ID IN2:Boolean=`（false）
3. **f8=2097154 客户端图记录紧随 cast 记录之后**（一条技能释放=一条大记录；客户端帧
   head=图内节点序号、无 f6 负载字段、客户端打印不落服务器 f22）
4. 服务器 onSignal 触发（监听图 print / 变量写入）

**决策树**（按日志缺失层定位）：
- ① 无 armed print → 服务端链没跑：查图挂载（server 图须 attach 实体）/图内容。
- ② armed 有、create 帧无 OUT 或 OUT 空 → 实体链断：查角色寻址（二-1）。
- ③ **cast 帧全对但无 f8=2097154 记录**（六轮排查主战场，按命中概率排序）：
  1. **角色控制类单位状态（禁锢等）**——第一嫌疑！addCharacterSkill 同链返回空 =
     状态拦截铁证；状态可能是编辑器侧施加（节点图里搜不到），问用户/查编辑器角色配置。
  2. 技能模板：36 普通技能需操控状态（未受控 Cast 静默无效）→ 换 6+瞬发。
  3. 绑定形态：body-f5（瞬发）/事件轨道 f4（普通）与技能类型匹配；同一图被多技能
     重复绑定时先去重再测。
  4. 客户端图类型与模板匹配（三-2）。
- ④ f8 记录有、服务器 onSignal 无 → 信号 def/参数类型：scan-gil-signals 核注册表；
  客户端帧里信号节点是否执行、参数类型是否已验（float/vec3 未验）。
- ⑤ 跨地图对照法：拿 1915/1916 做阳性对照，把可疑变量逐个对齐（本轮方法论核心——
  六轮里配置字节级 diff、结构化 .gia diff 都是靠它收敛的）。

**客户端图日志读法**：`gia_log.py records --summary` 看 f8=2097154 条目；帧名映射用
client_node_metadata.ts（服务端名字表撞号不可信）；客户端多分支 OutFlow[0]=default/
[i]=case[i-1]；遍历实体列表 out_flow[0]=完成/[1]=每次（与有限循环相反）。


## 五C、造物技能路径（第二条通信路径，2026-08-31 首验通过，1915）

> **资源包**：逐步 runbook（盘点→资产→编译→断言→注入→编辑器配置→日志定论）+ 占位符表见
> `references/creation-path/README.md`；**基础模板 `templates/zaowu-basic/`**（5 源码+编译配置，
> 与仓库 `verify/zaowu-client/` 同源）与**可靠性层 `templates/zt-lane/`**（六件套，五D 用）都在
> 同目录 templates/ 下——高频使用直接照抄起步，别手写从零。

与角色技能路径（服务端 cast）本质不同：**服务端零施放节点，触发权完全在客户端 AI**。

```
【资产准备】
1. 技能配置：assets:skill-config create --template 28(自定义造物) --skill-type instant
   --graph-id <20008图>（CLI 已支持，root20 联动自动处理；模型固定遗迹守卫 10005001）
2. 20008 图：g.creationSkill({id, name}).on('start', f => f.sendSignalToServerNodeGraph(...))
3. 20009 状态图：g.creationStatus({id}).on('start1', f => f.executeSkill(true, 1n))
   ——start1..start10=按顺序唯一执行行为；前一行为失败(如CD中)才走下一个
4. 20007 决策图：g.creationStatusDecision({id}).on('start1', f =>
   f.switchToSelfExecutionStatus(true, configId(<20009图ID>n), <模板序号>n))
【用户编辑器配置（一次性）】
5. 元件库→复杂造物→遗迹守卫→放置；造物技能管理→引用技能（记序号，对应 executeSkill 参数）
   +设 CD；自主逻辑参数→新增模板_1 初始生效（对应 switch 第三参）；特化配置绑定决策图
   - **2026-10-23 起「引用技能 + 设 CD + 绑决策图」三件可走 CLI**
     （`gsts assets:creations skill add|bind`、`decision bind`，wire 见技能
     `genshin-ts-asset-operations`「造物配置面」节；回归 `tests/gil_creations_config_test.ts`）：
     `skill add --target <实体id> --skill-config <cfg> --cd 0 --ignore-public-cd` =
     CD 0 s + 忽略公共冷却（≈小体型 15 次/秒 的基本配置）；
     `decision bind --target <实体id> --graph <20007图id>`。
   - 仍必须用户在编辑器做的：造物**摆放**与「自主逻辑参数」模板（槽 82；不填 = 造物不巡逻，
     决策图切状态仍可用）。
   - **端到端实证（2026-10-24，地图 1073741827）**：决策图/状态图/技能图/服务端图四张 CLI 图 +
     信号 `zaowu_probe` 全部生效，日志签名 = 服务端 1 条 `zaowu-listener-armed`、
     每次施放一对 `creation-skill-fired`/`v1`。**频率受距离节流**：造物在地图边缘地下、玩家在球场时
     实测 **10 次 / 12 秒 ≈ 0.8/s**；15~16/s 只在造物贴近玩家时出现——测频前先把造物挪到玩家活动范围。
【运行时链（全自动）】
6. 造物 AI 持续执行决策图→切状态→状态图 executeSkill→技能施放→20008 图跑→信号回服务器
```

- 已验证形态（2026-08-31，1915）：编译产物与编辑器原生节点**逐结构一致**
  （switch=200128/4011，入口 200126/4000+f11 块）——详见 verify/zaowu-client/ 源码与
  ~/genshin-ts-evidence/zaowu-creation-skill/notes/manifest.md。

- **造物客户端图的执行权威 = 单客户端（2026-10-24 双人实测）**：两个玩家同图时，造物 20008 图只在
  **一个**客户端执行（服务端同 tick 收不到第二张票，`kit-dup`=0），且**跑在谁身上不由主机决定**
  （实测那轮跑在客机，主机日志里 20008 零记录）。⇒ 服务端按 tick 单调去重即可，**不需要**客户端身份
  来做仲裁；但"谁在跑"不可控，若玩法需要按玩家区分来源，得另设计（20008 无 `getCurrentCharacter`）。
- **`executeSkill` 的参数是「技能序号」= 造物技能管理条目的 `f1`（2026-10-24 实证）**：多技能时每条序号必须唯一，
  否则 `executeSkill(2)` 找不到 2 号 → **静默不施放**（20008 零记录，容易误判成决策图/节流/绑定问题）。
  编码与回归见 `genshin-ts-asset-operations`「造物配置面」+ `tests/gil_creations_skill_entry_test.ts`。
- **频率上限=三重冷却**：技能 CD 区间清零后仍被「公共冷却时间」（实体槽 81 外层 f2，
  默认 1.0s）钉在 ~1 次/秒；提频须同时调小公共冷却。
- 20007 决策图：CLI 已支持（2026-09-02 接入，commit 1da3fae：自动节点与 20009 同族
  200126/4000+f11，folderId 58/6600，1915 真实图逐字节同构验证）；编辑器手建的默认名图
  仍会被注入器安全门拒 → patch graph-clear 后注入；造物实体特化配置组件槽：
  80=决策图绑定/81=技能管理/82=自主逻辑模板（f501=图类型标记在槽 80）。

- **带宽表（2026-08-31 定论，用户三实验交叉验证）**：触发频率上限 = 造物模型施法占用——
  小体型模型（打手丘丘人等）≈4 帧/次 = **15~16 次/秒**；遗迹守卫 ≈8 帧/次 = 7.5 次/秒。
  CD 配置：冷却组 0.01s + 忽略公共冷却，之后 CD 不再是瓶颈。模型选择 = 带宽选择。
- **高频观测打点必须事件门控（2026-09-03 足球 04/05 实证，用户指正；当日二次定则升级）**：
  客户端每计算拍（5Hz）回传的观测/对账信号，服务端 onSignal 按事件打点=持续洪泛（每拍
  2 行 × 5Hz × 多造物 dup 回声，实测拖卡）——观测信号一律**事件门控**（任务拍/状态变化
  拍才发，每会话个位数次）。**打印纪律定则（用户 2026-09-03）**：详情日志开启时逐节点
  数据分毫不差、比 print 更全——print 只留关键状态入口，dup/测试载荷回执等常态回声
  **零 print**；要完整数据请用户按图开详情日志（3096 会话 19MB 客户端帧证明其完备性）。
- **距离节流（用户 2026-09-02 实证）**：玩家离造物远时引擎自动降低施放触发频率——1908 实测
  同一造物远距 4~5/s、用户拖近后 15~16/s。**15~16/s 是近距离上限**；部署时造物须放在玩家
  活动范围内（或接受远距降频——常驻计算通道有断流风险，看门狗会反复重提交）。
- **跟随先验能力再验位移**：按 `docs/game-engine-knowledge/motion-devices.md` §1 回读造物定义/
  页面/实体三层，再核日志位置；运动调用成功、定点位移探针编译通过、瞬移打断嫌疑分别按证据层级报告。
- **拆分算力架构模式**：服务端写变量（计算任务）→ 决策图 → 状态图 executeSkill →
  20008 图高频计算（15Hz）→ 信号回传。每个计算逻辑一张 20008 图（一个 28+瞬发配置），
  多计算单元 = 多技能/多造物并行。与角色技能路径（服务端按需单次）互补：造物路径是常驻高频循环。
- 编译的 20007 图可与第三方造物资产互换（实测嵌入大佬资产跑满 15~16/s）。

## 五D、计算通道同步机制（服务端→客户端大带宽数据，2026-08-31 两轮游戏验证，1915）

> **问题**：服务端写 N 个任务变量后立即触发客户端计算，客户端执行时变量可能尚未复制过来
> （读到旧值）或只复制了一半（读到撕裂混合）。实测：单写者下延迟 0~1s；并发双写者 6 任务丢 2。
> **资源包**：全套可抄源码（门控图/dispatcher/邮箱生产者/信号/配置）见
> references/creation-path/templates/zt-lane/；复盘与全部数字见
> docs/game-engine-knowledge/retrospective-2026-08-31-compute-lane-sync.md。

**机制骨架（seqlock 门 + 单写者仲裁，全部实测）**：

```
生产者×N（只写邮箱 ztq_*，挂 dispatcher 图实体=同实体挂载）
   → 唯一 dispatcher（1s 轮询 + 收到回声立即补位 + 4s 看门狗重提交 sum+epoch）
   → 寄存器：zt1..ztN + zt_sum + zt_epoch + zt_ack（挂玩家实体，不挂造物——换造物不丢）
   → 客户端 20008 图 15Hz 轮询门：epoch≠ack → 读全量 → 求和比对 zt_sum
     → 二读 epoch（防读取中被覆盖）→ 全过才算 → sendSignal(tag='ok', epoch)
   → 服务端 onSignal：ack 只前进不回退；epoch 匹配才链下一步（重复回声幂等吸收）
```

**实测数字（日志 3064/3067）**：单通道 ~5 任务/秒、同秒往返、11/11 零丢失零撕裂；
求和校验在「载荷随 epoch 严格单调」前提下是**确定性**撕裂检测；吞吐不够=复制通道（每通道
一套寄存器+技能+造物），不是加宽单通道。

**DSL 写法要点（全部踩过的坑）**：
- 20008 图取玩家实体：`getCorrespondingValueFromList(0n, f.getListOfPlayerEntitiesOnTheField())`
  ——**客户端参数序是 (iD,list)，服务端相反是 (list,iD)**；20008 **没有** getCurrentCharacter。
- 写图前用独立 tsconfig + 真实 DSL 类型做静态门（本节资源包配套 .local/tsconfig.zt.json 模式），
  参数序/方法可用性错误在编译前就能抓出。
- 空分支闭包 ` () => {} ` 编译合法（空转门/名单制分发都靠它）。
- 变量挂**玩家实体**（getList.../setCustomVariable(owner,...)），客户端读须**资产预注册**（三-8）。

**工程纪律**：
- **定时器名单制分发**：同实体多图共享定时器事件广播——whenTimerIsTriggered 分支必须逐一
  匹配本图定时器名，else 一律空分支（宽松 else 会吃进他图事件多发发布，3062 实证）。
- **节点预算先算成本账**：setCustomVariable ≈3~4 节点/次；百变量寄存器×多调用点必超 2000 红线。
  优先数学等价压缩：服务端哈希用闭式解（Σvᵢ=pe·K+常量，1 个表达式替代 100 节点链）；
  单写者不变量下看门狗只需重提交 (sum+epoch) 对，不重写载荷。
- **诊断读活图**：槽 81/挂载等状态断言必须读活地图并带 SHA——分析脚本硬编码证据快照路径
  曾导致完全反向的误诊（3062）。

**日志判读速查**：ok/ack 链=正常；每任务双 ack=回声 dup（幂等，无害）；tearH/tearE=撕裂被门
拒绝（查是否有第二个写者）；repub=看门狗重提交（对在途回声冗余亦无害）；stale=过期回声被守卫
拦下；enq 无 dsp=dispatcher 未取货（查邮箱变量挂载实体与轮询图）。

## 六、参照资产与文档

| 资产 | 用途 |
|---|---|
| 地图 1073741915「变量」 | 6+瞬发+20002 全链阳性参照（graphs 1828/1829/1082130435） |
| 地图 1073741916「GSTS核验-变量C2S」 | 手段 3 变量共享闭环参照 |
| 地图 1073741913「魔方-客户端优化版本」 | 官方 191 节点客户端图 + 官方 cast 链（日志 3030） |
| `verify/d2-client/` | 角色技能路径标准模板（d2-skill/d2-client-skill/signals） |
| `verify/zaowu-client/` | 造物技能路径标准模板（20007/20008/20009 三图+监听图+signals，1915 首验通过） |
| `verify/zt-lane/` | 计算通道同步机制标准模板（门控图/dispatcher/邮箱生产者，3064/3067 两轮验证） |
| **`examples/client-kit/`** | **从足球 v5 抽离的客户端计算库**（通道原语/邮箱协议/服务端落库 + 编译自证图 + 12 条硬约束 + 移植 runbook）。新任务先 import 它，门禁 `scripts/check-client-kit.sh`；⚠️ 客户端图必须用 **dist CLI** 编译（`node dist/src/cli/gsts.js`），用 `npx tsx src/cli` 会踩 src/dist 双副本 ⇒ IR 恒空 |
| `retrospective-2026-08-31-compute-lane-sync.md` | 五D 机制的完整错误谱系与实测数字（game-engine-knowledge/） |
| `verify-injection/references/verified-cases.md` D2 节 | 教训①~⑦ 案例库 |
| `docs/game-engine-knowledge/graph-mounting.md` | 特殊实体（玩家/角色 def 1090519041）挂载 |
| `docs/game-engine-knowledge/debug-log-format.md` | 客户端日志编码速查 |
| `examples/football/src-fb/fb20c-{loop,server}.ts` + `signals20.ts` | 「定时触发技能」角色载体 E0 探针参照实现（**结构层核验，行为层未验**） |
| `docs/game-engine-knowledge/retrospective-2026-09-04-e0-role-carrier-round.md` | E0 轮 14 错谱系 + 断言失败归因三分 + 噪音对照法 |
| `genshin-ts-asset-operations` `references/scripts/audit-map-assets.ts` | 写回前盘点：技能变量段在位/空闲 + 单位状态是否已存在及其参数态 |

配套技能：服务端图 DSL → dsl-nodegraph-development；编译产物核验/读图 →
gil-node-graph-reading（Step 2.8 客户端图读法）；注入纪律 → verify-injection（2pre 系列）；
技能配置资产创建 → genshin-ts-asset-operations。

## 20008 高频回传链天花板与 E2 判负（2026-09-03 足球 3129-3131 实测）

- **闭环锁步实测天花板 ~8Hz**：客户端必须等服务端镜像 tick 回写才发新版本 P（周期≈2×送达 0.08s +
  处理）。同链上"每施放都发"（E2 去 gate）只能把 P 发送提到 cast 率（72/s），apply 仍 7.5-8.5/s，
  且产生 75% 垃圾 P（tick=None/nan=镜像空读/撕裂快照，服务端 0 nan=发送侧即拒）。
- **判负结论**：若同步目标 ≥20/s（用户定义：匹配客户端处理速度），必须**打破锁步**（原生写通道/
  服务端直驱候选），原链提频与 dt 配套均无法触达——E2 全链数据与判负见
  `docs/game-engine-knowledge/retrospective-2026-09-03-e2-gate-open-negative.md`。
- **就绪门够消垃圾、不够提频**：非任务拍加 `mirrorTick>0`（镜像至少应用过一次）守卫可把垃圾 P
  从 75% 降到 ~1/s，但 apply 不升（8.0-8.5Hz 不变）——判据=先看 apply 再看 P 总量。
- **实验残留（未闭合）**：镜像写序疑似 tick 先写、其余变量后写 → tick>0 但快照撕裂仍产生 nan 突发
  （~1/s，阶段过渡时刻）；更强守卫=服务端全部变量写完后再 bump 完成标记 seq，客户端核对后计算。
- **负载纪律**：20008 每施放全量计算 + 详情日志 ≈25KB/拍；80/s≈2MB/s 会触发引擎负载踢出。
  高频实验先预算日志体积（活动画像粗测），勿整轮全开详情。

## 五E、原生写通道与锁步破除（2026-09-03 足球 14/18 票实测，3132/3133）

> **可复用资产包**：`references/native-write-channel/`——README（runbook：三处真值+命令级资产注册+
> 判读脚本用法）+ templates（chan-loop/chan-listen 可抄图模板）+ scripts/extract_rates.py（判读一条
> 命令，对 3133 自测与人工判读逐数一致）。**下次做同类任务直接抄资产包，勿从零手写。**
> 完整复盘：`docs/game-engine-knowledge/retrospective-2026-09-03-native-write-channel.md`。

## 五F、服务端性能提升（客户端算力分载，2026-09-03 定型）

> 场景识别：服务端图负载高（卡顿/接近踢出线）或同步目标 ≥15Hz（超读方向 ~10/s 硬上限）。
> 思路：**计算搬到客户端自持（技能变量零延迟读写）→ 结果信号直传 → 服务端只收结果零计算**——
> 服务端从"每拍算+读写镜像"减载为"收事件/信号"。

**选型决策**（何时走本路线 vs 其它）：

| 场景 | 路线 | 依据 |
|---|---|---|
| 事件驱动单次（按键算一次） | 20002 角色技能（〇章一节） | 成本最低 |
| 常驻高频循环+服务端负载高 | **本路线（20008+原生写通道）** | 实测 15/s/实例，4 并发 52.9/s |
| 多变量批量任务下发要零丢失 | 五D seqlock | 任务方向（S→C 低频） |

**落地五步**（全部资产在 `references/native-write-channel/`，命令级）：
1. **CLI 建技能变量（2026-10-24 起免手工）**：`gsts assets:skill-variables create --id 1207959553 --name <名> --write`（段起点固定、按创建顺延；`list` 回读）。仍在编辑器做的：放 N 个**小体型**造物（15-16/s 上限；遗迹守卫 7.5/s）+
   绑 28 瞬发配置（CD 0.01s+**忽略公共冷却**）
2. CLI 资产注册（图占位/信号/变量/技能配置/挂载——README 命令序列）
3. 抄模板填三处真值（cfg ID/实体 GUID/信号名）→编译→decode 断言→注入四件套
4. 复测（近距+详情只开实验图）→ `extract_rates.py` 一条命令出全部判据
5. 并发度按需选：**20Hz 需 2 实例**（2×15=30/s，服务端处理面 ~2500 帧/s）；4 实例=~5000 帧/s 接近
   用户承受线（18 票实测）

**实测数字锚**（判读对照）：单实例 13.4-15/s；4 并发聚合 52.9-53/s（11.6× 旧链）；送达 1 拍 68ms
（共享网络层但吞吐管道化不受限）；位置复制跟随无退化；服务端处理面=并发度×~1250 帧/s。

- **锁步真凶=读方向**：客户端读服务端数据（镜像/自定义变量）存在 **~10/s 硬上限**（用户实测口径）；
  C→S 信号送达快（几十/s）。破锁步=客户端不再读服务端状态，改**自写自读自持存储**+计算结果信号回传。
- **技能变量=客户端自持存储**（路线一核心）：系统菜单【技能变量管理】创建（现可 CLI：`assets:skill-variables create`），配置 ID 字面量
  引用（assertClientLiteralValue）、**跨施放保持**+**同拍写读零延迟**（3132 实证 776/776）；
  **服务端零读路径**（节点/事件全无）——服务端消费必须走信号回传。
- **⚠ 技能变量按"施放实例"隔离——不是全局共享（2026-09-04 19 票 3145 帧级铁证，推翻"全局存储"
  旧口径）**：A 实例写入的槽，B 实例同 ID 读=EMPTY（rec60 实证：450 读 447 槽空，own 槽 5.0→6.0
  正常累积）——命名空间按实例分。推论：①跨实例协调/接力经技能变量**结构性不可行**（多造物假并发
  根因，4.6× 重复实测）；②单实例形态下"实例隔离"反而是天然每实例独立计数器（5.3c/d 贴玩家瞬移
  判定槽用法）；③多造物真正集中化=研究课题（足球票 20），勿再按共享假设设计协调协议。
- **客户端图族只能读自定义变量**（getCustomVariable 在列），**不能写**（setCustomVariable 全客户端
  定义零命中）——"客户端写实体变量→服务端读"路线不可行（14 票 §7）。
- **HP 结算写通道**：recoverCreationSHp(任意实体, float, bool 仅字面量)→服务端 whenHpIsRecovered 事件
  （出参实际恢复量；满血=0 需扣血循环维持）+getObjectAttribute 轮询——53/s 实测（3133）。
- **瞬移通道**：complexCreationTeleport(pos vec3, rot vec3)——双端可读（客户端 getEntityLocation/
  服务端 getEntityLocationAndRotation→location/rotate 注意字段名）、6 float/拍、位置天然跨拍持久——
  **写通道节点全清单见 14 票 §8**（9 个：瞬移/位移/转向/HP/技能变量/冷却/单位状态/攻击盒/投射物）——
  **调研勿只查票面候选，全枚举节点表**（用户 09-03 纠正）。
- **并发堆率**：施放节流=**每造物独立 ~15/s**（4 实例各 13.4/s 并存实证，非全局共享）；
  **节流调制源=施放者与"玩家"的距离（2026-09-04 用户实测修正：超射程停手低频 ~1/s、贴玩家 15/s、
  中距 ~4/s；3152 曾误判为球距）**——需造物常驻高频时让 AI 目标（玩家）保持在射程内（服务端/客户端
  贴目标瞬移维持，见足球 5.3d 模式）；多实例身份区分=
  queryGuidByEntity(getSelfEntity())+嵌套 doubleBranch+equal(GUID 字面量)，**每个分支显式 equal、
  else 留空**（兜底分支会让陌生实例污染数据——18 票 decode 断言逮住）。
- **一实例一 cfg**：不同实例同 ID 槽本就互相隔离（见上）；**同实例内**读改写须防同拍多写交错
  （撕裂哨兵/写回原子序）；值语义按实例区分时各自用独立 cfg 或靠隔离槽即可。
- **技能变量配置 ID 段起始固定、但数量按地图而异**（用户 2026-09-04 提供 1914 实测=100 个
  553..652；**2026-09-04 票 20 E0 字节实测 1908 只有 50 个=553..602**）：起始 ID 固定 1207959553、
  按创建个数顺延。**引用段外编号 = 命中不存在变量 → 客户端读回 EMPTY（结构层零报错、值恒空）**，
  跨图套用旧段号是典型事故。取证免问用户：`raw.count(varint(1207959553+i))` 直读地图字节——
  **命中 1 次=仅声明=空闲可用、≥2 次=已有图引用勿复用、0 次=段外不存在**
  （一条命令版=`genshin-ts-asset-operations` 技能 `references/scripts/audit-map-assets.ts`）。
- **服务端定时器粒度 ~0.09s**（0.06s 请求实测 11/s，O-2026-09-03-05）——轮询读回上限 11/s，高频读回
  优先事件/信号路。
- **4 并发服务端处理面 ~5000 帧/s**（3133 实测用户体感压力）——集成并发度按需选（20Hz 需 2 实例）。
- **分载会拉长服务端每步物理耗时，等待型定时器须重标定**（2026-09-04 魔方 1914 实证，日志 3185）：
  把渲染/计算搬到客户端后，服务端"发任务→等结果→再动"的每步耗时 = 任务发布 + 客户端 15Hz 拍
  + 分片回传 + 收齐 + 动画 + unlock + 发布 ≈ **0.9-1.1s/步**（rbv 链实测）。原先按纯服务端链路
  （~0.7s/步）标定的等待定时器（emitTick/doneTick 类）会早于被等事件到期 → 下游读旧状态重发
  指令 → 状态破坏死循环（魔方角块 mask 9→1 振荡；快模式 ×0.4 加剧）。**分载上线时列出全部
  「等待型」定时器逐个按新链路耗时重标定，且不参与快/慢模式折扣**（修复=mkTimer fixed 参数，
  commit 92d1f69；判定法见 debug-log-investigator「竞态判定 playbook」）。

## 成长机制

新发现（新图类型 folder 值、新信号参数类型验证、新状态拦截案例）按 debug-log-investigator
技能的成长机制同步到本表与 references；每轮游戏验收后更新 verified-cases 案例库。
