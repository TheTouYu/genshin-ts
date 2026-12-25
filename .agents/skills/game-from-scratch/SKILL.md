---
name: game-from-scratch
description: 从一句话或现有原型做完整千星游戏。用户要新游戏、可试玩 demo、接近方块大战 3.0 的美术、动效、玩法和多人体验，或需要地图、建模、节点图到真机验收时使用。
---

# 从意图到可玩的游戏

## 收到一句话先做什么

海港和森林两款样例已被用户否决，只作工程回归。先读[首局与小关](../../../frameworks/qxqy-ui/templates/first-minute.md)。从原帧提取一条玩家看得懂的动作因果。尽早交一小段能玩、会错、可重试的内容，首局失去吸引力就回到核心操作。先别批量扩关、全域穷举或反复打包。

用户只需一句话。设计百关游戏时先编排一次主动发现、一次撤提示、一次隔关换用、一次旧技巧组合。内容池按不同决定分组。日常给重练动机，外观让玩家记得收获。实测同一局两种输入，再换条件让优劣对调。多人保留等待方贡献、观战、重发与一致结算。记录无提示首手与主动再试，工具通过不推导吸引力。示例和反例见[五作逐帧复盘](../../../workspace/tetris/docs/review-3.0/film-study.md)。

在宿主根读 [一句话制作与验收](../../../frameworks/qxqy-ui/templates/README.md)。一句话是用户需要提供的输入量。代理负责设计、试玩、对照和交付。
- 空目录先用 `game-workspace-bootstrap` 原地初始化。已建工程读 AGENTS、CURRENT 与 docs/STUDIO.md，先用 `node game.mjs find "功能词"` 查案例，回灌按手册执行。旧 create-game 仅作样例验证。
- 其他新玩法走该页的定制路径。先设计一个能改变结果的选择，实作不同规则与相反输入验证。美术从整幅场景开始，动效按触发、峰值、收尾验，模式按等待方、观战、断线和重开验。不要把不匹配的游戏套进现有两类谜题。
- 一般立项使用 `game-workspace-bootstrap`。地图操作另核所有权与授权，先候选、备份、回读，改图后真 GIL 和实机日志分验。新工程不得借用参考工程地图。

## 按交付面逐段加载

- §0 规划和下表留在入口。§1–4 [地图、建模、写回、输入](references/world-build.md)。§5–7 [节点图、编译与日志](references/graph-validation.md)。模型案例 [魔方](references/rubik-2x2-case.md)，查 [引擎规则](references/engine-rules.md)。
- §8 收尾记 CURRENT 或 PROGRESS、适用边界与实际命令，按所在仓库授权精确提交。已证实共性回灌相应技能、引擎知识和 PKC。Win11 的 Python 用 `node scripts/py.mjs`，PKC 缺运行时记待录项。复盘看 `task-retrospective`。
- §9 仅在明确要求且允许分包时用 `isolated-model-evaluator`，各包独立验收。写回另核。计划、候选、落盘、视觉确认与行为证据分列。

## 需要真实地图时的能力与技能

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

## 真机交付的十条判据

1. **资源齐全**：地图 + 关卡变量 + 信号（四 id 齐）+ 成就表 + 挂载 + 脚本注册表，全部 `list/inspect` 可回读。
2. **玩法闭环**：开局 → 进行 → 胜负 → 结算 → 重开 → 退出，每个模式都跑通，无卡死、无 Lua 报错。
3. **服务端权威**：结算与成就在服务端图里写，客户端只发信号；成就闸门顺序 = 先查已完成 → 记账 → 再查刚达成才推卡。
4. **注入可复现**：一条命令从源码到地图；写后 READBACK PASS + `check-modules DIFF 0` + Save/Temp 同步。
5. **真机自证**：日志出现 `boot` / `module ok` / 至少一条行为断言，关键屏截图留档（不把核验甩给用户）。
6. **性能预算**：单图 ≤2000 节点、运行时实例按项目总量和设备实测、单 tick <3000 帧；重开局不泄漏实例。
7. **可回滚**：部署前备份 + 版本戳（防"注入成功但游戏跑旧逻辑"）+ 回滚命令写进 README。
8. **视觉与文案**：六屏无空文案/无遮挡/无裁切；多画布（PC/手机）出图对比，不能只抽一张。
9. **验收矩阵**：CHECKLIST 全项可自跑，读数落盘（命令 + 期望值 + 实际值）。
10. **交接**：README 写清环境、命令、已知限制、`TODO(unknown)`；不含本机绝对路径。

## 接手半成品

用上表按已有、缺失、异常盘点。每补一项立刻回读。真机交付须有真实设备读数。

## 0. 规划与域建模

- 先回答三个问题：玩法是什么 / 输入用什么机制（选项卡、按钮、碰撞…）/ 节点图有哪些现成能力（查 miliastra-knowledge 和 docs-search，再查配置与实现。只凭名称未命中不能判定能力）。
- 输出：仓库根 `CONTEXT.md` 术语定义 + `docs/adr/` 关键决策（如"方块为独立实体""旋转语义用标准 ±90°"）。
- **设计意图必须留档**：模型自由发挥的设计（如控制器造型）也要写进 ADR/案例文档，防止后续"设计丢了"靠翻历史找回（rubik 控制器 v8 造型丢过一次，用户要求查历史恢复）。
- 案例：rubik-2x2 输入=实体选项卡（选中事件直达实体挂载的节点图）、旋转=服务端"恒定旋转"运动器。
