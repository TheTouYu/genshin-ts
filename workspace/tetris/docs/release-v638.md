# 上线版 v6.38：九条试玩反馈的修复（2026-11-28 → 11-29）

> @status: active
> updated: 2026-11-29
> 证据范围：Lupa 无头单测 34/35；Win11 直连 studio 跑完全部模拟器用例 93/93（重跑于 01:2x，冷却改回 18 秒之后）；
> 模拟器出图 PC / 手机 × 单盘 / 双盘逐屏看过；服务端图编译 + 读图自检（结构层）；
> **已写入真机地图 1073741834**（2026-11-29 02:0x，SHA `d06d2c54…` → `ac552785…`，写后回读三处一致）。
> 部署状态：**已部署，未真机验证**。备份：`C:\Users\Administrator\Documents\GenshinTS-backups\tetris-v638-20261129-r2\`（before / 9 份候选链 / manifest.json）。

## 部署记录（2026-11-29 02:0x）

- 写前：地图与 Temp 同一 SHA `d06d2c5492d4199a…`（1,621,082 B）；备份到 `…\tetris-v638-20261129-r2\before\`。
- 候选链：9 条脚本 `assets:scripts update --output` 逐条叠加 → 结算图 `injectGilFile(targetId=1073741825)` → 候选 `ac55278592254106…`（1,691,569 B）。
- 候选独立回读：`_GSTS_graph` 44 节点、4 个内置复合定义齐全、`gil-header-check` 0 问题、`gil-guard` PASS、挂载不变、信号 `tetris_settle` 监听 1 处。
- 写入：9 条脚本 `--write` → 结算图 replace → Temp 同步；写后地图 = Temp = 候选 SHA 一致；43 条登记 × 43 个 external 文件逐字节一致。
- 写后真实地图回读：图 44 节点、执行流与候选一致、`check-gil-composite-refs --incoming` 0 悬空、`gil-header-check` 0 问题、`gil-guard` PASS。
- 收尾补写（02:2x）：`tetris_core_skills` 的注释在部署后改过一行（代码相同）⇒ 用同一条 `assets:scripts update --write` 单独补写，
  地图 SHA 变为 **`fee93b33…`**（1,691,622 B），Temp 同步一致，`gil-guard` PASS / `gil-header-check` 0 问题 / 登记仍 43。
- ⚠ 结算图 id 修正：地图里这张图的实际 id 是 **1073741825**（首次 create 自动分配），配置里原写的 1082130480 会报「target NodeGraph not found」；`examples/tetris-settle/gsts.config.ts` 与 main.lua 注释已改对。

## 用户反馈（2026-11-28 22:5x，PC + 手机真机）与对应改动

| # | 反馈 | 真因 | 改动 | 验证 |
|---|---|---|---|---|
| ① | 移动端技能图标遮住右边的操作键 | 技能键位置是常量 (520,-250)×S，只对手机单盘；手机双盘右下角是拇指簇 | 技能区位置按「设备 × 单/双盘 × 席位」给：PC 单盘右下；PC 双盘左席位在左栏底部、右席位镜像（键 ⌀88、展示行在键旁）；手机单盘不变；手机双盘在两盘中缝 | 出图 6 张；`ctl skill.skBtnHit` 读数；用例 90 / 91 / 92 |
| ② | 按 Z 之后随便消一行都给对手塞垃圾 | 天赋「蕴种印」对战里单消也推 1 行；天赋钩子对两块盘共用一份状态（对手消行也触发） | 对战里只给 ≥2 行的消行追加；天赋 / 经验只认盘的主人 | 无头 skills_test 3.10a–g；差分组全绿 |
| ③ | 释放 / 结束的特效和文案太丑 | 名卡 / 环波 / 描边 / 轮播文案 | 代打期间给该席位的棋盘逐格预混淡绿（不透明色，不依赖 alpha），一声轻响；全部弹字删除；冷却中按技能不再抖屏 | 出图；用例 63 / 88 |
| ④ | 升级没提示、全程 CD 一样 | 三档挂在天赋节点 N1 上（没有升级途径）；CD 常量 18 | 三档挂角色等级（Lv3 / Lv5 升档，10 / 15 / 20 秒）；冷却每 2 级 −1 秒（18→13）；升级提示写在技能区状态行 2.6 秒 | skills_test 3.08–3.09g 逐级核对 1..12 |
| ⑤ | 两套键位没结合键盘；双人对战只有 P1 能放技能 | P2 的 X / F 在左半边；技能状态是单例 | P2 = 方向键 + 右Shift 直落 + 右Ctrl 暂存 + `/` 技能；技能 / 接管 / 技能区按席位拆（`SEATS`） | input_map_test A2a–d；用例 26 / 27 / 91 |
| ⑥ | 局中没法回主页 | 没有入口（手机没有 R） | 对局屏右上角常驻「回主页」，二段确认；局中 V 同一条 | 用例 94 |
| ⑦⑧ | 退出也算胜利；用时小区块 + 2 分钟门槛 | 服务端图只收信号，没有宽限；官方没有「离开」事件 | 客户端：左栏用时胶囊四态，不满 2 分钟只提示；服务端图：3 秒后盖底章、120 秒循环盖「胜利」章，信号时再核 `armed` | 用例 93；结算图读图自检 |
| ⑨ | 主动结算时成就写满、解锁极致成就 | 旧图没有成就节点 | 信号链里 `setAchievementProgressTally(玩家, 1, 999999)` | `gia-verify-pin` 999999 命中 1 处 |

## 顺手修的

- `ui.lua` 审计的棋盘禁区写死 ±280（盘心 v5.4 起是 ±236）⇒ 手机双盘每帧误报四条 `over-board`，现在归零。
- `skill hud …` 日志原来冷却时每秒一行，现在只在状态种类变化时打。

## 服务端图（`examples/tetris-settle/src/graph.ts`）

- 地图里的实际图 id 是 **1073741825**（`_GSTS_graph`，首次 create 自动分配；源码里的 1082130480 只是编写期值，注入时被替换），编译产物 44 节点；**挂在静态实体 1094713345 上**（`assets:mounts list` 实测），所以是「到点给场上所有玩家盖章 + 每 120 秒重复」，不是参考图那种「每个玩家一个定时器」。
- 读图自检：28 条执行边、无环；只有「结算关卡」一个节点 3 条入边（互斥分支汇流）；四个分支条件都追到源；`120 / 3 / 999999` 各命中一次。
- **部署前要用户确认的两件事（代码做不了）**：① 编辑器「外围系统管理 → 成就」现在只有 1 个默认普通成就，极致成就官方要求 ≥5 个（名称、图标齐全）才生效，房间组队还要勾「允许房间内游玩结算成就」；② 配好后把序号填进 `graph.ts`（现在只写序号 1）。

## 可调的数（都是表）

| 项 | 位置 | 现值 |
|---|---|---|
| 接管时长三档的升档等级 / 时长 | `skills.lua NAHIDA.DUR_LV / TAKE_DUR` | Lv3、Lv5 → 10 / 15 / 20 秒 |
| 冷却按等级 | `skills.lua NAHIDA.CD_BY_LV` | 18,18,17,17,16,16,15,15,14,14,13,13 |
| 蕴种印对战门槛 | `skills.lua NAHIDA.SEED_MIN_LINES` | 2 |
| 淡绿滤镜浓度 | `main.lua FN.TINT.k` | 0.16 |
| 结算门槛（客户端） | `config.lua NUM.SETTLE_MIN_T` | 120 秒（服务端 `graph.ts GRACE_SEC` 要一起改） |
| P2 键位 | `input_map.lua ACTIONS / P2KEYS` | 右Shift / 右Ctrl / `/` |

## 怎么验（Win11，工具在 `.scratch/lead/release-v638/`，未入库）

```powershell
node scripts\py.mjs workspace\tetris\.scratch\lead\release-v638\luasyn.py                 # 语法门
node scripts\py.mjs .scratch\lead\release-v637\run_tests.py                                 # 无头 34/35
node scripts\py.mjs .scratch\lead\release-v638\run-shots.py 2 pc-16-9,mobile-16-9 a         # 同步存档 + 出图
node --import <hooks> .scratch\lead\release-v637\runner-win.mjs                            # 模拟器全量 93/93
```

真机验收看这些日志行：`seats ready n=2`、`skill zone state=ready lv=1 nodes=39 live=… left`（PC 双盘）、
`take tint seat=1 on`、`skill lvup show role=nahida lv=3 dur=15.0 cd=17`、`settle early via=Q left=…`、`settle arm via=Q`、`settle reported … playT=…`、
`home arm via=btn` / `home go via=btn`；服务端图：`tetris-boot`、`tetris-grace-victory`、`settle-victory`。

## 未做 / 待确认

- **真机没验**：淡绿滤镜的真机观感、手机双盘技能键的手感、退出后是否真按「胜利」结算、成就写满会不会报错——都要你在游戏里看一眼；日志行见上。
- 成就：编辑器里现在只有 1 个默认普通成就；极致成就要 ≥5 个（名称、图标齐全）才生效，房间组队还要勾「允许房间内游玩结算成就」。配好序号 ≤10 就行，图里已按 1..10 循环写满，不用改代码。
- `device-package/` 的 GIA 没重建（只影响模拟器导入那条路，不影响真机地图）。
- git 提交被外部进程挡着（ChatGPT / Codex 应用持有仓库根目录的两个句柄），改动都在工作树里没提交。
