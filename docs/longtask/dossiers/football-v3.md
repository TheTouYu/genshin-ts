# 档案：真实足球 v3（线 `football` · L3）

> 状态：当前推荐（**并行线之一**，2026-10-24 用户指定为本会话推进线；线表见 [`../LINES.md`](../LINES.md)）
> 来源：历史用户消息 + 当前源码提交 `38573c9f`/`24e5aef2`/`2a714ac1` + `examples/football/evidence/repair-20261126/manifest.json`
> 最近校验：2026-11-30（票32三局完整分析与优化候选通过，待当轮写回确认和新行为验证）
> 读法：先读§一判据、§二环境、文末11-30断点；较早日期节只作历史。

> 最新票32（11-30）：3543三局已全量分析，实际g4、281空GUID诊断、2活动续拍空窗；238包镜像/173运动指令复算通过。候选修空查询/混读/重复事件并设g9.8，结构与离线通过、尚未部署。当前双址SHA `04aa2ac9…aa9b`，候选`0ae99f8e…d13d9ff`；待当轮确认写回，详见[完整报告](../../../examples/football/evidence/session-3543-20261130/REPORT.md)。

---

## 一、这条线要交付什么

上级：`01-charter.md` §一「三个完整 3D demo 游戏」之①——**真实足球**。

| 层 | 判据 | 当前 |
|---|---|---|
| 手感层 | ≥ 游戏内地图 **「足球_2」**（用户 2026-08-30：**"远远不及足球_2"即不通过**，`examples/football/AGENTS.md:55`） | ⬜ 未测 |
| 玩法层 | 自己玩通一局：有玩法、没 bug | ⬜ 未到 |
| 用户层 | 用户亲自试玩认可（唯一能说"验收通过"的层） | ⬜ |

**铁律**：能力层闭环（造物/技能/CLI 全绿）**不等于**手感或可玩性达标。本轮之前的所有"全通"都是能力层证据。

## 二、在哪张图 / 哪个仓

| 项 | 值 |
|---|---|
| 现役地图 | **`1073741827`「真实足球v3」**（v3 从零重构，赛道级减法路线） |
| 退役/只读 | 1825「真实足球」（票 24 终版，只读备件）；donor `3231`（只读行为基线，禁止写入）；**1908「真实足球」**（2026-10-30 自 Win11 侧 `/mnt/wingames/Users/touyu/…/Save_Level/1073741908/` 恢复，1,063,782 B sha `59b8b964…`，2026-09-25 版） |
| 源码 | 当前 `examples/football/src-fb3/` + `lua/fb-input.lua`；`src-fb/`、`src-zaowu/` 是历史器件/实验，非当前入口 |
| 必读 | `examples/football/AGENTS.md`（8 条不变量 + 写回纪律 + 白模配色铁律）、`REBUILD-HANDOFF.md`、`.scratch/football-v2/BOARD.md` |
| 环境 | **Win11 原生（2026-11-25 起）**：存档根 `C:\Users\Administrator\AppData\LocalLow\miHoYo\原神\BeyondLocal\110170759\`；CLI 走 `node examples/football/gsts-win.mjs <子命令>`；存档双址（`Save_Level/<id>/<id>.gil` + `Temp/<id>.gil`）写后必查同 sha。Linux/wine prefix 存档留在 `H:\@home\h\.local\share\anime-game-launcher\prefix\…`（只读参照）；细则 `examples/football/AGENTS.md` §〇，迁移记录 `examples/football/DEPLOY-WIN11-20261125.md` |
| 活文件 | Win11 Save_Level/1073741827/1073741827.gil与Temp同SHA；11-28部署1,073,422B，SHA `5b70580412e3f30c311586b09cfedebf2594954dd85b5fc68099aae951aa26ee`；备份/外置Lua见`examples/football/evidence/retest-20261128/deployment-manifest.json` |

## 三、历史读数（2026-10-24 复核；**已被后续各节取代，仅作考古**，当前读数看 §二 与文末最新节）
- 场地：草地地基 def/inst `1077936160`/`1077936161`，实体 pos `[2.5,-5.5,2.5]`、scale `[3.3,1,3.3]` ⇒ 165×165、y `-5.5…-4.5`（10-23）。
- 造物链（水史莱姆 `1082130442` @ `(-78,-4.5,2.5)` → 决策 `1082130435`(20007) / 技能 `1082130434`(20008) / 状态 `1082130433`(20009) → 信号 `zaowu_probe` send `1610612741` / monitor `1610612742` / server `1610612743`）10-23~24 闭环：日志 `2026-10-24_00-18-05_3324_110170759.gia` 成对计行 ≈0.8 次/秒＝**距离节流**，不是配错（用户确认「没有报错，完整闭环」）；**10-27 用户令已清理**（见 10-27 节）。
- 造物能力层（CLI `assets:creations inspect / skill add·bind / decision bind` + `assets:entities delete`，回归 `npm run test:creations` 6 断言＝与编辑器逐字节相等）已闭环，别再重做；wire 规则见 [`creation-skill-line.md`](creation-skill-line.md)。
- 10-24 的三条旧断点（近距测频 / 造物真实行为 / def·页面实例同号跨段无守卫·`entities delete` 缺字节级回归·槽 82 语义）未做即被 v3 物理内核路线取代，仍登记在 [`../05-open.md`](../05-open.md) A2；**现行断点见文末11-26节**。

## 六、已否决 / 别再走

| 路线 | 为什么否决 |
|---|---|
| 给造物另造平台 | 用户明确要它**站在既有空模型上** |
| 编译配置写死 `inject.nodeGraphId` | 换图就失效 |
| 用字符串出现次数当事件数 | 必须数**成对**日志行（10 次 = 20 行） |
| "这轮没观测到" ⇒ 引擎没这能力 | 观测缺 ≠ 引擎缺，要按官方文档面查 |
| 看 `--help` 判断 `assets:*` 子命令 | 动作表在源码 `usage()`，无子命令=export 模式会静默成功 |
| 凭记忆推断手感 | 手感只认「足球_2」对照 + 用户试玩 |

## 七、指针
- 任务书/不变量：`examples/football/AGENTS.md`；重构交接：`examples/football/REBUILD-HANDOFF.md`
- 看板：`.scratch/football-v2/BOARD.md`（状态表停在 2026-10-17 04:00，刷新前只当历史读）
- 复盘：`../../game-engine-knowledge/retrospective-2026-10-24-creation-wire-and-cli.md`（10 错谱系 + 3 系统性根因）
- 造物线档案：[`creation-skill-line.md`](creation-skill-line.md)
- 技能：`dsl-nodegraph-development`、`gil-node-graph-reading`、`genshin-ts-asset-operations`、`device-playtest-loop`、`verify-injection`

### 10-24 三个已闭合结论（双人实测 / 定标 / 调研）
- **D5 结算权威＝单客户端权威**：两人同图 32s 收 508~790 票、`kit-dup=0` ⇒ 只有一个客户端在执行造物图；哪个客户端跑不由主机决定， 掉线接管需分辨来源（低优先级，多人线见 11-17 节）；稳态 ~12.5 票/秒；票 26 §106 V1 问题关闭（日志 `2026-10-24_17-11-36`）。
- **频率定标**（第二轮双人，CD 0.03）：`1191182338` cd=[0.03,0.03]+ignorePublicCd，复测 68s 稳定 15 票/秒 ⇒ **15Hz 上限＝AI 客户端拍**； 开局 119 票未复现＝启动期一次性刷新。
- **R3 可行性**（`examples/football/R3-FEASIBILITY.md`）：能承担（判定全是几何）；最大未知＝15Hz 隧穿（25m/s 每拍 1.67m）与单客户端权威健壮性； 硬约束：`creation_skill` 无 `getPlayerMovementInput`（意图只能位置差分）、无 `squareRootFunction`、拍频上限 15Hz＝AI 客户端。

## 现状读数（2026-10-27 17:5x，本轮：物理内核 v2 + 丘丘人算力中心）

**地图 1073741827「真实足球v3」**：`save == temp == 78b50f7f…`，455,086 B，`gil-header-check` 0 问题；
本轮所有写入均有 `.gsts/backups`。提交 `feb2551a`（v2 内核）/ `eea2e0b8`（v1 + Lua 桥）。

### 架构（正统路线：客户端算 → 服务端施运动器）

```
Lua fb-input.lua（挂容器节点 1073741846，3 个基础键 + 心跳）
  → 信号 fb_input(key,state)（send=1610612747/monitor=748/server=749/clientScript=739）
  → 服务端 kitListen(1073741826, 36n) 挂丘丘人：key>0 才自增 fb_seq，并写 fb_key
  → 客户端 kitLoop(1082130436, 316n) 跑在打手丘丘人 1082130445 上：六态物理内核
      每拍发 kit_state(tag=B, tick, pos, vel, spin, state=mode)
  → 服务端 kitRender(1073741828, 28n) 挂真足球 1077936135：
      线性运动器补间（位移<5m）/ 瞬时定点（≥5m）+ 旋转运动器滚转（世界轴→局部轴 YXZ）
```

### 物理内核 v2 参数（dt 已改 1/15；带球"连续助力 v=0.45v+0.55vdes"已被 2026-11-03 触碰式取代）

六态：Airborne/Bouncing/Sliding/Rolling/Rest/DribbleControlled；重力 9.8、反弹 0.5、马格努斯 K=0.03、
限速 18。现行参数权威=`examples/football/src-fb3/kit-loop.ts` 常量区 + `design/PHYSICS-ENGINE-V3.md`。

### 已清理（用户令：移除多余造物/技能/节点图）
- 删图：kitProbe 1082130440、kitBall 1082130439、zaowu{Status,Skill,Decision} 1082130433/434/435、 zaowuListen 1073741825、空图 kit_follow 1073741827（共 7 张，均有 delete-graph 备份）。 现役图仅 5 张：kitLoop / kitStatus / kitDecision / kitListen / kitRender。
- 水史莱姆 1082130442：技能条目已删（skills=0）、实体挪到 (0,−60,0) 当备胎（CLI 无实体删除命令）。
- 遗留：3 个无人引用的技能配置（1191182338/339/340，**CLI 无删除命令**）；足球上旧 tabBar 组件(type17)仍在。

### 载体停放纪律（2026-10-27 用户两次纠偏）
- **距离节流是硬事实**（用户多次强调）⇒ 算力载体**必须跟随玩家**（x/z 跟随），这也是当初做「跟随瞬移」的原因； 静止停远处会掉到 1~3/s。
- **y 用常量，不读玩家位置**（读回异常会浮到草地上）；常量必须落在某个实体的支撑范围内： 草地地基 1077936161 pos y=−5.5 scale y=1 ⇒ 占 y∈[−5.5,−4.5]，取 **−5.1**（有支撑 + 被地形遮住 + 离玩家 ≤1m）。
- 反例：`(0,−12,0)` 下方无支撑会直接掉下去（用户当场打回）。
- 上述三条「真机确认」（丘丘人施放 / Lua 键链 / 运动器观感）已于 2026-10-29~30 全部拿到读数并闭环，结论见下文 10-30 节。

---

## 现状读数（2026-10-29 14:2x，本轮：HUD v1 界面骨架 + 核心机制设计 v0）

> 测量方式：`assets:ui list` / `assets:scripts list|mounts` / `assets:creations inspect` /
> `assets:skill-config list` / `sha256sum`（全部只读 CLI，活图 1073741827）。

### 结构层（已验证）
- **HUD 11 控件**（客户端容器节点 1073741863 下）：`hud_title` / `hud_score` / `hud_timer` / `hud_toast` / `hud_state` + `hud_k1..k6` （ID 1073741866~876；11-25 迁移后仍在位；坐标以 `assets:ui list` 实时回读为准）。
- **脚本**：registry 2 条（fb-input 1073741825 / fb-input2 1073741826），**mounts=1**（只 fb-input 挂在容器节点； 本轮 unmount 了 fb-input2 —— 两条同源脚本同挂一个节点会让每次按键双发 `fb_input`）。 external Lua 10848B（含 BOM）；Save_Level == Temp sha `7893105f…`。
- **技能配置链**（复读确认）：打手丘丘人 1082130445 skills=1 → config `1191182341`（instant）→ `graphId=1082130436` = `_GSTS_kitLoop`；decision=1082130438（20007）。真足球 1077936135 挂 kitRender 1073741828。
- **UI 控件能力边界**：client-textbox 的字号/颜色/对齐/文案 CLI 改不了（Lua 运行时赋值）；加控件只能 `assets:ui clone`（`create --on container:` 不成立）。细节见 `examples/football/design/HUD-v1.md`。

### 行为层
- 2026-10-29 前：近 32 份日志无 `[fb-in]`（**那是读错字段**：Lua print 落 f23，`text` 子命令只解 f22；详见 `debug-log-investigator`）。2026-10-30 起行为层读数齐备（见下方 10-30 节）。


## 2026-10-30 现状读数（行为层首次成形）
- **玩家角色位置正解**：玩家序号 → `getPlayerGuidByPlayerId` → `queryEntityByGuid` → `getAllCharacterEntitiesOfSpecifiedPlayer` → `[0]` → 位置（抄奇域资产中心复合节点「玩家，角色，关卡」， 反解见 `docs/game-engine-knowledge/entity-acquisition.md`）。
- **四条死路**：控制器实体坐标恒 `(0,y,0)`；角色列表[0] 常是掉场实体；`int→guid` 不支持；20008 图无 `getCurrentCharacter`。
- **步长**：现 DT=1/15（15Hz 客户端拍）；`queryGameTimeElapsed` 是游戏时钟不能当墙钟，dt 走球实体变量 `fb_dt`。
- **运动器**：定点器 + 旋转设备同链叠加会让直线设备秒停（`motion-devices.md` §10）；平移改 `add_uniform_basic_linear_motion_device`，时长取 `fb_dt`。
- **接触模型**：改为法向冲量 + 库仑上限 + 消滑移冲量（`I=2/5mR²`，v 与 ω 同步）。

图与挂载（地图 1073741827）：`kitLoop` 1082130436（物理）／`kitRender` 1073741828（渲染+`fbc_e`）／
`kitListen` 1073741826（输入中继）／`kitStatus`/`kitDecision` 1082130437/38（2 节点占位，仍被造物配置引用）。

**死资产清理（2026-10-30）**：删孤儿图 kitPpos、载体变量 14→8、脚本登记 2→1、kit-loop 删 6 常量；
新 CLI `custom-variables --delete` / `scripts remove` 落地。**仍存疑**：`1610710043/44` 两张无名图
（root10 外，delete 找不到，需另开客户端图路径）；kitStatus/kitDecision 占位图删前须先解绑。

**断点**：①等本轮试玩日志（`fbvx/fbvz` 是否随动、`tag=B` 球状态、`tag=Q*` 候选）②4v4 多玩家把玩家序号做成参数。

## 2026-11-17 现状读数（多人联机 M 线：规划二修 + 网页验证台，commits 9f860125/661d3246）
- **规划二修（661d3246）**：`MULTIPLAYER-PLAN.md` 已对齐 `ARCHITECTURE-ROLES-VS-CREATION.md` （10-31 用户拍板 A/B/C 三层）：①Q1=每人施放的是 20002 角色图、20008 造物全局唯一 ⇒ 「双份物理」担忧不存在，`fb_phys_owner` 降级为载体切换兜底断言；②Q2=A 层天然带身份 （事件包 op,who,dirX,dirZ,power,seq + 事件槽 fb_ev0..3），M0 缩为单人编译探针 （getCurrentCharacter 拿 playerId）；③仲裁维持物理派。
- **调研补充（出网受限，snippet 钓鱼法）**：传球三档 V0/V1/V2 + 业界对照表（专利 5 项+CMDragons+RL DummyBall 不适用分析）见规划 §六/§七。
- **网页验证台**：`web/multi-verify.html`（S1-S4 + **V0 传球选人**：±60° 锥内最近队友+ 接球点 `pos+vel·t_lead` 瞄准，S3 加第三球员 NPC 接应）。冒烟 T1/T2/T5/T6 全绿； **真人试玩未做（等用户）**。
- **设计缺陷（仍有效）**：同键「1=推射/抢断」下 D1 抢断可达窗口仅剩 0.1m——网页已改 「对方持球时同键优先抢断」，游戏图移植时同步。
- **带球模型换代替换**：2026-11-03 用户裁决**触碰式带球**（TOUCH_R=1.2 小踢+TV_K 1.3+冷却 6 拍），连续助力已删——上文 10-27 节「v=0.45v+0.55vdes」描述已过时。

### 断点

1. 用户网页试玩调参（回填规划 §五；用户 11-17 初判方向可行，正忙性能与基础架构，多人暂缓）。
2. M0 身份探针（单人编译级：A 层 getCurrentCharacter 拿 playerId）。
3. M2 A 层最小传球链（20002 骨架只做传球，需用户两客户端 10 分钟）。
4. 旧断点仍在：引擎 v3 四件事试玩（带球跟脚/擦柱弹/节奏/弹跳递减）。

## 2026-11-25 现状读数（平台迁移：Win11 原生；本会话只做部署，未改玩法）
- **地图已在 Win11 存档就位**：`1073741827`「真实足球v3」自 Linux prefix 整体迁入——3 文件 SHA 相等；`.gil` `4bbdfef4…` 874,585 B， Save_Level==Temp；`.gip` 已注册且字节级对账通过；`gil-guard.py --temp` PASS。全记录：`examples/football/DEPLOY-WIN11-20261125.md`。 **21:26:40 引擎已加载并回写该图**：双址 `06e9e202…`（大小不变，与源仅 42 B / 15 段差异，读数全等）；`.gip` 经引擎重写后条目仍在。
- **内容版本**＝提交 `3ba2f48b`（力输入套件 `forceKit 1073741835`）及之前全部注入。源侧盘点：脚本 1（`fb-input`）/ 挂载 1（容器节点 `1073741863`）/ UI 81 行（HUD 11＋力输入面板 46）/ 图 12（其中 8 张未被实体挂载：kitLoop·kitStatus·kitDecision 走技能配置引用，另 5 张为实验图）/ 定义 15 / 实体 27。
- **代码进度高于本档案**（以 `git log -- examples/football` 为准；以下按提交说明整理，未读 diff）：11-17～11-18 票 27 #1 系列—— `4c7275c1` K_TOPSPIN 假重力修复、`87153eb8` K_TOPSPIN 0.01→0.001、`1b6c05c8` 墙反弹位置回撤＋TOI 出射外推、`b1c76d5c` 高速缺帧瞬移改卸力截停、 `31b54ff0` CARRIER_Y −2.21→−3.25（修 3.3s 周期断流）、`78648d18` 载体抬 2m＋跟随瞬移降频、`df20c33b` 轻量渲染球＋渲染目标可切换、`3ba2f48b` 力输入套件。 上文 11-17 节的断点之后又叠了这些修复，**均欠用户在 Win11 的一轮试玩**。

### 断点（2026-11-25）

1. 用户进图试玩（Win11 首次）：地图列表 → `真实足球v3`。预期＝球场/球/HUD 可见、力输入面板在屏、按键有反应；
   若列表无此图 ⇒ 退出千星编辑器再进，仍无则 `node examples/football/gsts-win.mjs maps:resync --map-id 1073741827`。
2. 取 Win11 试玩日志判读（`…\110170759\Beyond_Debug_Log\`；日志窗口勾服务器＋客户端节点图全量——票 27 复测注意）。
3. 之后的注入/写回一律落在 Win11 存档：`node examples/football/gsts-win.mjs …`，走 `genshin-ts-asset-operations` 安全写回七步。
4. 旧断点顺延：引擎 v3 四件事手感 / 票 27 #2（3.3s 周期断流，CARRIER_Y 已调待复测）#3 #4 #6 / 多人 M 线。

## 2026-11-26 现状读数（修复已部署，游戏行为待核验）
- 用户六项诉求：算力丘丘人保持近距、修施力数值、重构Lua界面、鼠标免Alt常驻、用元件`1077936164`新建运动显示球、持续完善项目。报告入口 `examples/football/REPAIR-20261126.md`；最终包为 `examples/football/evidence/repair-20261126-compact/manifest.json`。
- 用户重测日志 3516 显示实际仍跑 Lua v3（21,533 B，SHA `1405fb43…c893081`）。用户授权后已把 v4 compact 源与图/资产候选部署到地图；Save/Temp 为 925,829 B、SHA `12d646410a8c189e03478a12261238b9f60b7a557c2df4d2adcab2941c0a5935`。部署前源 root46 的 42B 保存差异已保留；备份在地图 `.gsts/backups/football-repair-20261126-20261126-172353/`。
- 旧图铁证：3513帧值/读回为`fb_dt=.1333`、`fb_g=4`，面板却硬编码`.04/9.8`；载体297次B处理位置不变且三层无基础运动器。3514只打印，无施力帧；不能声称复现用户截图那次点击。
- 代码提交：`38573c9f`修定义→页面实例引用解析（关闭O-2026-10-24-3代码缺陷）；`24e5aef2`共用`physics-step.ts`步长/重力/3拍合同及原生造物远距救援；`2a714ac1`重构HUD/测试/技能坐标口径。各自动验证只证明实现/结构。
- 算力载体：20008内核本拍回传后，角色有效且水平距>2m时原生救援到`(player.x+.8, carrier.y, player.z)`，保留旋转；无角色不动，暖机/静止也能到达。**2m是待调门限，非已测节流边界；依赖下一次造物施放，非服务端独立0.2s跟随。**
- 施力：读取状态球的有效`fb_dt/fb_g`换算，目标每单位x/z增量10m/s、y增量5m/s（接触/阻力/22m/s限速前）；不得将界面数值等同最终球速。地图改参数后需重载。
- 球资产：状态/参数仍在`1077936163`，`fb_rball_e`指新显示球`1077936168`（def`1077936164`，位置`(.3035,.25,-1.7602)`、scale`.07`、基础运动器）。施力/内核读参线仍追到状态球，新显示球游戏效果未验收。
- HUD：顶部记分牌、左侧可折叠施力台、右下六键；34文本/23动作热区复用、模板`hud_plate_template`候选ID`1073742546`，动态创建走具名`prefabIndex`。`.25`显示完整、键9同步复位；F5–F10/0仍键盘调参，手机点击入口不覆盖该调参。
- 鼠标：`kitListen`初始化调用官方`setWhetherPlayerSCursorIsPersistent`，Lua宿主`showCursor=true`负责热区父链；官方来源与两层区别见交付报告，游戏手感尚待确认。

### 三栏证据与断点（2026-11-26）

| 已验证 | 尚未验证 | 用户游戏内确认 |
|---|---|---|
| 写回：Save/Temp SHA相同；header 0问题、gil-guard PASS；脚本 32405B、唯一挂载host 1073741863；三图listen/force/loop为81/303/1237节点；球实体6168引用def6164；Lua四画布、23热区及缺模板负例通过 | 原生救援是否移动、影响施放/断流与频率；施力真实帧值；模板/字体/触摸/音效；鼠标转镜头与新球手感 | **重载地图后试玩**并勾kitLoop+kitListen全量日志，跑离载体原位看近距与频率，测试施力/清力/复位、默认HUD与展开态 3D 视野、免Alt鼠标、新球接地滚动；仍需对照「足球_2」 |
- 稳定预览：`examples/football/evidence/repair-20261126-compact/hud-1280x720.png`，1280×720；真实Lua控件树的离线绘制＋示意球场，**不是游戏截图**。新版外置Lua含 UTF-8 BOM。
- 下一步：用户重载试玩→用新真实日志验收施力/载体频率与位置；视野、鼠标与新球由用户游戏内确认。若游戏仍显示旧版，先看新日志启动标记 `onstart v4.20261126.compact` 与 Save/Temp SHA，再查编辑器旧内存回写。
- 后续仍在：票27断流/手感、多人M线与同键抢断优先游戏移植。持续开发优化同步在本轮：定义引用共享解析、步长共享合同、真实图检查器、HUD单一布局计划与技能矛盾修正；知识树在Win11不可用，不伪报录入。

## 2026-11-28：3523反馈修复已部署，待双人验收
- 用户要求下一轮PC＋手机可触碰式带球、键鼠/点击施力，中央3D视野优先。
- 客户端181完整秒平均14.955801Hz，中位15，启动后14～16无整秒断流；dt=.1333约2倍模拟时间。不能推出render节拍或屏幕FPS。
- 预置41具名UI子控件修展开入口nil；手机动作72×44px、展开文字≥11px。自由施力入口左侧“施力 ›”，7施力/8清力/9复位。
- 新球6168(def6164/120aux)运行时query，删除旧2错绑变量；旧6163留状态宿主藏地下。用户实体/装饰物库存、删模、造物高度全部保留。
- P1/P2参数/输入/外力独立；同拍按键轮换、共享物理、双力叠加。render只休眠唤醒、自主续拍、只显式复位瞬移；root12计时器也修1/15。
- 活线快照、真正平方根和有限段修复；五图1596/240/103/312/102；33生产图场景、七画布23点击、写后GIL/Temp回读通过，均非本版游戏验收。
- 部署SHA `5b705804…aa26ee`，报告`examples/football/REPAIR-20261128.md`，票29；版本日志`onstart v5.20261128.coop`。
- 完整build因根目录共享锁TS18003失败；18足球源文件类型检查0诊断。git status同样失败，未提交；PKC/cmdmon Win11不可用。
- **下一步**：重载地图，PC＋手机双人连续带球/急转/抽射/分别调参施力；回收客户端日志验证新版频率/负载、目视确认新球/旋转/流畅度。权威断线切换与服务端真实render节拍仍开放。

## 2026-11-30：3537反馈修复已部署，待双端合测（票30）
- 票30已部署并实际回读，待重载后PC＋手机合测。写后核验时Save/Temp SHA `dcf6c782…5757a57`（1,143,302B）；五图1603/414/103/461/108，结构通过；游戏行为待验。
- 3537第二席位全0；已改实际玩家枚举/定向席位、完整施力快照/回执/去重、PC独立8m救援，用户已验UI/新球/旧瞬移保留。
- 状态单一来源`examples/football/evidence/coop-20261129/release-status.md`；合测与证据`examples/football/REPAIR-20261130.md`。手感≥足球_2/FPS/远端Lua仍开放；PKC/cmdmon未就绪。

## 2026-11-30：通信与渲染节拍降载已部署（票31，后续见顶部票32）
- 用户在3539日志分析后要求物理计算保持15Hz，将常规客户端状态发送与服务端渲染计时器都降到0.18秒，以便后续打开完整服务端日志调查负载。
- 状态发送用整数相位累积：15Hz拍每拍加10、达到27放行，270拍恰发100包，间隔2/3拍交替；不把3拍误称0.18秒。初始化/reset/goal即时发送，静止心跳约1秒。
- 真实root12 `fb_rtick=.18`，球变量 `fb_rfreq=.18`，运动段长/默认 `.22`。不改物理积分、输入、救援和运动预测。
- build与两图noinject编译通过；图1618/103节点，离线38场景通过，包节拍与特殊包判据通过。候选与实际地图读回五图1618/414/103/461/108、40技能变量；Save/Temp SHA `a9e61675…a01d6512b`。完整部署与备份见`examples/football/evidence/cadence-20261130/deployment-manifest.json`。
- **3543已回收本轮日志**：三局约15Hz/B约5.55Hz，render正常活动续拍约.21s、第三局2活动空窗；281空GUID诊断已修候选。票32新候选待当轮确认写回，手机/手感/自由施力仍待新证据；[完整报告](../../../examples/football/evidence/session-3543-20261130/REPORT.md)。
- 三栏验收和预期见[票31](../../../.scratch/football-v2/issues/31-football-cadence.md)；相关原始日志分析见[3539报告](../../../examples/football/evidence/session-3539-20261130/REPORT.md)。
