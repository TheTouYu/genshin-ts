# HANDOFF · 千星俄罗斯方块「真联机」设计轮（2026-12-05）

## 2026-12-15 v14 四图部署与下一步

> 状态：已写回地图并完成结构回读；未取得四图版游戏日志或实际展开数
> 来源：1073741834 的真实 Save/Temp、写前备份、冻结候选及编译图回放；详见 [服务端部署记录](../server-v14/INJECT.md)
> 最近校验：2026-12-15 16:23:35（UTC+8）
> 适用范围：UID 110170759，单房单场；本次仅更新服务端，未重新部署客户端

- 旧大厅 1403 个根节点，用户实测展开 3054/3000，CLI 估算 2975 不可靠。16:22:51 写回后，实体 1094713345 挂载结算 1073741825（124 根）、大厅 1073741827（856）、对局 1073741826（440）和时钟 1073741828（510）。A、C 共用 42 个 `tr14_` 整数，只有 C 启动时钟。不要再按双图部署。
- 已回读两份地图 SHA256 `26285754b6e3b2db8f2b6070f893e0d37147a8934f16dcc25042d68e52be9aeb`。写前 `b290d78b…` 的双原件、玩家资料、75 个外置文件及写后比对记录均在 `.scratch/split3054/live-backup-2026-12-15T08-21-40-220Z/`。原结算图、成就和客户端脚本未变。
- 下一步：先重载，不要保存旧画面。记录校验器最大展开数；首次在编辑器保存后复查四图、挂载及共享变量。新试玩日志按 f22 首 30 秒核对 room-boot 后约 1Hz、每拍仅一次 room-tick；f23 核实客户端启动。历史 3737 和 3738 不能验证此次写回。

## 历史：2026-12-14 v14 双图版（部署状态已由上节取代）

> 状态：v14 自动验收与服务端地图结构部署完成；真实游戏行为待验收
> 来源：当前提交、自动回归和 map 1073741834 实际回读。3737 日志属于 v6.88。
> 最近校验：2026-12-14
> 适用范围：单房单场、最多八名参赛者

- 客户端：BUILD_TAG v6.89 · 12-14 20:12 3d0b5a65，模块指纹 a5a7834a；客户端地图写入随提交 3d0b5a65。服务端只更新房间 A 图，预约保护代码与检查提交 03c71a37。
- 地图 1073741834 / uid 110170759：A/大厅 1073741827 = 1997 IR 节点、128 变量、902 执行边、1710 数据边；哈希 5fcc432b79eec1821515fe1be67565972189e7ef0ea440a1ee3e0f1e9b7c622b。B/对局 1073741826 = 502 节点、37 变量、231 执行边、466 数据边；哈希 2a1a29d7cbca913290b7771eef64338fa1f77a0f80d9f392d19d4ff9ea88f611。编辑器展开数未知；A 距 2000 IR 上限仅 3 节点。
- 真实 Save/Temp 当前 SHA256 = 7a93e8227d04af1a61f5b4d0166b192f339b0ac7dd44b6d3be5aa261f48d40c9；挂载实体 1094713345；回读 72 个活动脚本 + baseline、双 main、成就 2–9 与 5 个挂载。回读工具：qxqy/v14-readback.mjs。
- 写入前备份：.scratch/v14-release/backup-before-03c71a37/；原 Save/Temp SHA 都是 b72592445b72fd079013c77c42be5f4053e780afd2c68da753c096531158364b。75 份外置文件路径及 SHA 与备份逐项相同。更新后 Save/Temp 一致。
- 自动回归：完整 L0 67/67；room_v14_test 790/790；room-model.test.mjs 85/85；verify-graph 130/130。v14-entry.mjs 在同源码隔离副本单机 13 图和八客户端 4 轮 17 图全过；各图 clipped=[]，每位非主机参赛者都发 kind 30。relay 为测试代码，不执行生产服务端图。
- 最新 `.gia` 仍为 3737，44,527,562 字节，SHA256 2df8dc87a45518c039bc3c1a7d96e13abdfe649d9c4effb516043b6666acf7e0；rec48 标记 v6.88。首 30 秒数据属于旧版，不验证 3d0b5a65 或 03c71a37。当前未找到新版日志。

### 下一步真机门禁

1. 重新加载地图后核对 v6.89 + fp a5a7834a；读新版 `.gia` 的 f22 首 30 秒，确认两图 boot/tick/阶段序列，无成片 action-nobody；读 f23 确认 Lua 启动和无错。
2. 真机复现单机预约分别走单机先结束、房主先开始；核对本局前不发 JOIN、下轮 ACTIVITY=0 先于同 matchId 的 JOIN，并核对 part/solo/spec 身份互斥。
3. 按 [v14 验收要求](room-v14-20261214.md) 做双端和八客户端四轮真实操作（6 人 3v3、6 人合作、随后 8 人合作与 4v4），核对标记/消息、成就、结算和重组。
4. 在编辑器读取 A 图展开节点数并确认约束。当前结构回读只证明 A=1997 IR 根节点。

原始需求和 3737 旧版试玩见 [v14 复核](room-v14-20261214.md)；当前容量、自动覆盖和历史单对测试边界见 [容量页](multiplayer-capacity-20261214.md)。

---

## 以下为 v14 开始前的旧交接记录（保留作历史）

## 2026-12-14 19:08 旧交接入口（已由 v14 最终记录取代）

先读 [v14 已确认需求与 3737 试玩复核](room-v14-20261214.md)。本次真机记录显示五局连续结算和一次超时。当时主页右侧棋盘异常尚待复现；v14 后续已复现并修复，细节见 retro-v14-20261214.md。下方 v6.88 及更早部署记录仅作历史。

## 2026-12-14 v6.88 部署时记录（历史）

代码 d151aa8c。地图 1073741834 两个入口均为 v6.88，新增 core_mp_skill，57 份源码回读一致，5 处挂载。仅更新客户端。v6.88 每次进入 PLAY 时重做职责教学。教学和自由练习共用服务端 60 秒，超时回厅前显示原因 2 秒。

L0 60/60，双 main 桥接 6 个场景 346 条断言，模拟器 96/98/99 全过，8 张常规出图文字检查通过。另用完整手机场景走过倒计时、超时提示及返回大厅。最后可用日志为旧版 3734，需核对新日志 f22 首 30 秒、f23 教学、准备和技能期输入。

## 2026-12-14 用户规则修订（历史确认记录；现行设计见 v14）

- **合作分工**：行动手负责移动与下落，旋转手负责旋转、存取方块与技能；双方共享同一合作单元的充能与冷却；技能持续期间双方同时解锁全部操作。设备类型不决定分工或主机/镜像角色。
- **技能统一表**：充能 2 消 = 12×2 + 10 + 1 = 35（满 40 可放）；引导/练习初始满充能，消耗与冷却照常。
- **验证式引导**：按职责验证玩家完成自己职责的每个核心操作（按实际动作结果，不按收到输入/请求）→ 自由熟悉并展示技能效果 → 双方明确准备入口。
- **对局准备**：PLAY 使用 60 秒倒计时；超时先向玩家明确说明原因，再返回多人大厅。分工卡必须文字写明本方/队友职责与键位/触屏按钮，并提示「点击选择」。
- **操作文案**：PC「加速下落 / 直接落下 / 存取方块」；触屏「加速 / 直落 / 存取」；不再面向玩家写「锁定 / 缓降 / 暂存 / 收纳」。
- **真源与边界**：设计真源 `docs/multiplayer-rules-v1.md` v14（后续需求与交付以 v14 为准）；容量边界 `docs/multiplayer-capacity-20261214.md`。已部署 v6.87 及此前自动/真机记录属于旧「合作双方全操作」实现，作为历史保留，不证明新规则；新规则的实现与验证以代码/测试/实测落盘记录为准，本文件不预填结果。v6.88 每次进入 PLAY 时重做职责教学。教学和自由练习共用服务端 60 秒，超时回厅前显示原因 2 秒。

## 2026-12-14 v6.87部署与验证边界（历史）

合作完整输入与镜像RELEASE主链回归为176条通过，main_entry145条。帮助页手机宽屏键位文案溢出已缩短，view_help59/59、flow23/23。当前完整L0已59/59通过（3.3秒），重开客户端40条、准备pending21条、大厅控制器113条、view_mpvote40条、大厅视图264条均通过。双main入口最终复跑176条通过。追加服务端模型回归已116条通过，覆盖kind12取消重开、重复同意幂等、重开与回大厅互斥、SETTLE回大厅多数票；补齐模型遗漏的seatHi.leavePending字段，真实服务端无需改动。TS根工具链npm run build已完成。服务端图编译完成，118/118结构断言通过。v6.87已部署地图1073741834，真实RUN图683节点/26变量，候选与真实图全量节点逻辑/执行边/数据边一致，允许编译布局坐标变化。两份main均为v6.87、fp=0eb11022，56份源码一致，5处挂载。Save/Temp SHA256为9fa64565293cd8f904387cb40e81c66d996aaafa57057d7692e9bccc60a1d1fc。部署客户端耗时13.56秒，备份在真实存档根.gsts/backups，最后备份时间2026-12-13T17-33-15-881Z。证据脚本为.scratch/evidence/mp3734/readback.mjs。

真实3734日志已经重新定位并索引，合作RUN出现于sec603和702，记录端mobile=false且为mirror。详见[日志复核](log-audit-3734-20261214.md)。[容量边界](multiplayer-capacity-20261214.md)记录2/3/4/8客户端当前一对参与、其余观战的79条自动模型检查。

重开已同步服务端与客户端，kind6独立同意、seatLo.bit30为againPending、seatHi.bit30保留leavePending，双方同意后保留模式/座位回PLAY准备闸。回大厅保持10/11/12投票。本轮新版真机行为仍无证据，最新日志仍是3734，不能用旧日志验收新版启动首30秒。真机工具预检未解析YS_WIN，现有ys-env依赖Linux X11/wmctrl，未在本机Win11跑通，未注入任何真机按键。下一轮从重载地图后的新日志核对boot/tick及双端移动开始。追加原生Windows tasklist完整清单核实，当前无YuanShen/Genshin/Beyond游戏或编辑器进程，最新日志仍3734，无法自主运行新版双端。大厅图也已独立回读925节点/28变量，与候选节点逻辑及全部执行/数据边一致。重开计票当前按全体在场玩家含观战者，双人局需双方同意；扩展多人参与规则仍需明确。

## 2026-12-12 v6.86 同步与方向键修复部署记录

- v6.86 已部署地图 1073741834。独立回读确认 main_1、main_2 的内联源码与外置源码均等于 inject-main，版本戳为 `v6.86 · 12-11 23:49 54b1509c`，模块指纹 `539be70d`。56 份源码回读一致、5 处挂载，Save/Temp SHA256 均为 `74b5abb3091257fdb115357bf491df9c4fab54fb22814deeaf3a16fd105eede5`，最终部署耗时 8.05 秒。备份目录为游戏存档根下 `.gsts/backups/`，本轮最后写回前备份时间 `2026-12-11T16-12-51-227Z`、`16-12-52-178Z`。
- 联机中继注册移至 FN.onMpRelay 定义及控制器装配之后。旧代码传入尚未赋值的回调，`mp handler=ok` 仅记录注册调用未抛错。真实入口负向回归将注册移回 OnStart 开头后，在 PC 移动的远端画面断言处失败。
- 方向键 Up 先于联机控制器、模态层消费，清理对应方向的本地 DAS。联机中的方向键统一选 G[1]。手机六个玩法热区从 UI4.runAct 接回 dispatch，覆盖合作准备期的操作转发。shell boot 完成时若联机已接管，保留对局棋盘。双盘布局的 HUD 字号引用了作用域外 seatFs，已改为该行既定的 16 号并加入零 UI/Lua 错误断言。
- 部署工具同步全部 main_N 登记，独立回读曾发现默认布局 main_2 已升级但 main_1 仍为 v6.84。同步范围扩大到两份主脚本，避免模板或布局实例重新使用旧版入口。
- 自动回归为完整 L0 56/56，main_entry 110 条，L1 96/97/98/99 共 4/4、52 条断言、17.4 秒。新增 `node qxqy/mp-entry-sync.mjs` 从真实 OnStart 启动两个 studio，桥接实际发送包与注册接收回调，比较两端 200 格颜色，覆盖 PC/手机互换合作角色、1v1、boot 前后 PLAY=5、准备期移动/旋转/松开停止、RUN 移动与十帧内画面收敛，共 82 条通过。该桥接由测试脚本转发，真实游戏服务端中继与双端行为仍需真机验证。
- 真实对局图 1073741826 再读回为 590 节点，逐节点及 pin 连接与部署前备份相同。独立读回命令为 `node .scratch/evidence/sync-20261211/final-readback.mjs`。最终自动证据位于 `.scratch/evidence/sync-20261211/v686-{l0,l1,dual,readback}-final.log`。
- 真机证据采用用户指定的 2026-12-11 22:54:42 方块大战日志。该日志属于 v6.85，rec663/sec23 进入 gate 后，sec25–33 仍有 demo move/fall，rec1011/sec42 才开始 solo。用户确认其后没有新试玩，故 v6.86 尚无启动 f23、新版 f22 首 30 秒及双端行为验收。下一步重载地图后确认 `v6.86` 与 `fp=539be70d`，从 PLAY=5 验证 PC 移动在手机显示、手机允许的动作在 PC 显示、双端左右松开停止，并继续检查正式局。

## 2026-12-11 v6.85 历史交付记录

- 客户端 v6.85 已部署地图 1073741834，最后一次 deploy-quick 用时 9.86 秒，55 份源码回读一致、5 处挂载，Save/Temp SHA 均为 `9ad20a358543590084b112e2bcf32a0098fd1fae35eeac6536a92dca7b1da127`，自动备份时间为 `2026-12-11T14-31-50-180Z`。
- 准备期合作复用主机权威与远端 REQ，1v1 双方发送自己的盘面；FULL 后补活动块和 HUD，等待首份状态或丢包时重试 RESYNC。准备期和正式局序号分别加 1000000、2000000，保留 BOARD 七个负载字段；仍接受小于 1000000 的旧序号，旧终局包在准备期被丢弃。旧序号自身不能区分阶段。
- 主链输入补齐鼠标/触屏技能联机路由、第二技能槽位与本地席位。准备期与镜像均禁止接管 AI 模拟；准备期顶死不结算；正式开局清理接管、冷却、天赋延迟效果和冻结状态。1v1 准备期技能垃圾行通过中继送达。
- 大厅胶囊采用矩形中段与半圆端盖，模式、队伍、角色卡使用四分之一圆角。现场五图位于 [.scratch/evidence/sync-20261211/visual-rounded](../.scratch/evidence/sync-20261211/visual-rounded/)，1600×900 PC 画布，真实 view 模块由 shot-lobby4 生成。浅蓝卡拼接处仍可见轻微色差，真机效果待核对。
- 自动验证为 L0 56/56，同步控制器 181 条、主链接线 64 条、大厅几何 257 条、多人流程模型 102 条。L1 96/97/98/99 为 4/4，共 52 条断言，22.7 秒。96/97 已迁移现行窗口控件与真实 pointer 输入，移除 pointer up 的变异会触发失败。
- 附加技能用例 52/53/54 原时间表在 boot 之前触发操作而失败。对原事件与原断言整体平移 1.5 秒后，三项均通过，正式用例尚保留原时间表。55 原用例通过。
- 最终真实 GIL 回读为大厅 924 节点/413 执行边、对局 590 节点/283 执行边。大厅执行结构与此前已取证版本一致。此次结构证据位于 [.scratch/evidence/sync-20261211](../.scratch/evidence/sync-20261211/)。
- 真机行为验收待完成。最新 21:24 日志来自另一个玩法，其 f23 是 fb-in，缺少本版启动证据。21:01 的方块大战旧日志可确认历史 boot 后约 1Hz，但不能验收 v6.85。下一步需要本版重新进入地图后的 f22 前 30 秒与 PC/手机双端准备期、超时回投票后的操作证据。
- 本轮曾执行 deploy-quick --help，该入口没有 help 分支，实际完成了一次 7.70 秒部署。根 npm run build 受 examples/tetris-production 两处 tetris_settle 信号类型错误阻断，目标 Lua 构建与已有工具链命令均通过。
- 回归方法调整为同时覆盖真实 main 回调和双控制器消息队列，触屏点击、接管模拟与技能状态清理分别留有断言。规则与自动回归证据已落盘，Win11 的 PKC、cmdmon 当前不可用。


> 借鉴 MetaForge 的交接结构（L0 元方法）：新会话入口 = 本文件；阶段/目标/任务卡/契约/未决项/证据都在这里。
> 本仓库**没有安装** metaf（tetris 是 genshin-ts 仓库里的子工程，跑 metaf adopt 会往 AGENTS/CLAUDE 追加约束块，风险大于收益），所以按同样的思路手写。
> 读者：新会话的 Lead。读完本文件 + `docs/multiplayer-rules-v1.md`（设计真源）即可接续；**不要通读整个仓库**。

---

## 0 新会话开场白（复制为第一条消息）

```
请在 E:/h/genshin-ts/workspace/tetris 先读 AGENTS.md 和 docs/room-v14-20261214.md，按已确认的 v14 需求和 3737 试玩证据完成开发，逐项验证主页、教学、落点标记与情绪消息、八人自由组队观战及同房多场并行，更新游戏开发技能并分别报告自动验证、部署回读和真机结果。
⚠ 验收纪律：流程类交付 = **四层证据**：①规则模型仿真（只能标“模型层”）②L1 客户端接线 ③**真图启动/首拍 device trace（注入后先读 f22 前 30 秒）**④真机全流程。双 main 双 studio 桥接属自动客户端链证据，不等同真图中继或双端真机。只有①②通过**不算流程通过**；旧版日志不能验收新版。
注入/部署：用户 2026-12-09 已给本项目长期授权「之后直接注入」——本工程常规注入/部署直接执行（仍必须备份+回读+如实报告）；改 mapId/删档/重置存档仍要先问。
改代码前先读 §4.3 与 docs/ARCH.md；出图/大厅先加载 lua-2d-ui-game-build 与 qxqy-ui-framework；服务端图用 dsl-nodegraph-development。
```

---

## 1 阶段与目标

- **项目**：千星沙箱（原神 UGC）里的 2D UI 俄罗斯方块；地图 **1073741834「方块大战」**（超限模式），uid 110170759。
- **现网（2026-12-14）**：**v6.87 已部署**，真联机已接（2 人 1 对合作、2 人 1v1；第 3 人起观战）。旧「v6.67、多人只是同屏双盘、不是真联机」是 2026-12-05 时点记录，保留于下文与历史段。
- **本轮（2026-12-05 设计轮）目标**：定下真联机形态与规则，并用纯逻辑原型验证规则可实现。**已完成并待用户过目**。
- **链路（2026-12-05 历史规划）**：用户过目 v4 → 本地渲染原型（1 盘 2 活动块，无网络）→ 联机最小闭环（2 人 1 对 vs AI）→ 4 人 2 对 / 8 人 4 对 → PvP。
- **总目标**：2–8 人真联机，两组屏幕，一块盘上多对玩家共操，合作/对抗两种模式。

### 1.1 T0 收口（2026-12-06）

- 用户过目 v4 完成：**10 条定 + 5 条暂缓**，落盘为**设计文档 v5**（仍是 docs/multiplayer-rules-v1.md，版本看首行）。
- v4→v5 三处实质变化：
  1. 技能/充能改绑**虚拟对单元 P12/P35**（不绑方块实体），建一块对单元面板装标签 + 技能图标；方块出块时带同色 P12 小字。
  2. 图标位置从"物理就近贴"改为"**面板排一条 + 方块同色标签配对**"。
  3. **垃圾行翻案**：原推荐"合作模式不做垃圾行"被证伪（现版垃圾双向活：玩家 2/3/4 消送 1/2/4 行、AI 消行推回玩家、机制A 干燥垃圾 14/10/7），v5 §3 R6 补全"多活动块被顶起 / 嵌入即锁 / 干燥计数按盘共享"。
- 下一步：**T1 本地渲染原型**（独立场景，出图 ≥4 张）。

### 1.2 2026-12-07 进展（T0/T1 之后）

- **设计升 v7**：§13 补「2–8 人 × 合作/对抗」15 条缺口 + 11 张出图矩阵；§14 补开局四步流程（投票→分配位置→准备→3 秒倒计时）；N1–N6 全部定案。
- **出图**：版面矩阵 10 张（合作 2/3/4/6/8 人、对抗 1v1/2v2/4v4、手机 4/8 人）+ 开局三屏 + 正式运行态 3 张（合作 P1/P3 双视角 + 对抗 4v4）+ 规则场景 7 张。全部为**风格草案**，非真机。
- **技能区接真实现**：对局屏/开局屏不再手绘，直接拼装 `config + view_layers + view_kit + view_board + platform + render + view_skill`，自己那颗 Q 按钮调用 `view_skill.zone()`（官方图标拟合 + 三态 + 20 点进度环）。
- **工程治理**：新增本目录 `AGENTS.md`（现役路径 / 干扰源红名单 / 验证分级 / 模块边界 / 迭代闭环）；`docs/INDEX.md`（现役 5 / 参考 8 / 历史 32）；`docs/shots/BASELINE.md`（唯一合法基准 = 现场生成 cur-*.png）；新增 `qxqy/run-l0.mjs`（Win11 可跑的 L0 入口，修掉 tpl_contract_test 的 `ls` 依赖）。
- **验证**：L0 **39/39 全绿（3.7s）**；`duo.lua` 44/44。
- **未做**：`lua/` 主链路仍未改（遵循「先设计后接代码」），地图未注入，联机未开工。

### 1.3 2026-12-07 第二波：四张工作流卡（本轮）

用户令「四条工作流全部开工」。四张卡的产物**全部是纯模块 + L0 断言 + 出图**，`lua/main.lua` 一行未改：

| 卡 | 产物 | 断言 | 图 |
|---|---|---|---|
| task-1 表现层特效 | `lua/tetris/view_fx.lua` | 56 | `t2-mp/fx-{clear,collide,skill}.png` |
| task-2 对单元/名字牌/观战 | `lua/tetris/view_pair.lua` | 79 | `t2-mp/{pair-names,spectator}.png` |
| task-3 多人结算双版式 | `view_settle.lua` 增 `S.settleMP` | 69 | `t2-mp/settle-{a-rank,b-winner,c-pvp}.png` |
| task-4 服务端数据契约 | `core_seatwire.lua` + `docs/multiplayer-server-data.md` | 35 | —（文档+模块） |

- **出图基建换了路子**：新增 `.scratch/mp-proto/render/{assemble.mjs, shot-lib.mjs, mp_common.lua}`，
  出图脚本拼**真模块**（A1–A4 守卫：依赖存在 / 以 `return X` 结尾 / 无 require / 场景不重名），
  不再复制 4071 行的 `mp_final.lua`。三张卡各用自己的 `mp_*.lua` + `shot-*.mjs`，共享件零冲突。
- **验证**：L0 **43/43 全绿（3.4s）**；本轮新增断言 56+79+69+35 = **239**；三条出图脚本复跑一致，
  文字 `fits=false` 全 0。真机（L3）未跑。
- **待用户裁决**（阻塞接线）：结算 A/B 二选一；`view_pair` 的 17 条文案是否搬进 `config.COPY.mp`；
  名字牌放左侧空带的版面取舍。
- **2026-12-07 用户已裁决**（见 §3.3）：结算页风格「与全局一致 + 灵动可爱简洁」；**不要红框**（已改）；
  名字牌放左侧空带**接受**；结算 A/B 不二选一 —— 两版式都保留但**统一同一套可爱简洁视觉**。
  **仍待补**：用户第 2 条「文案要……」被截断，未答完（见 §6 第 1 条）。
- **下一步**：接线（`view_fx` 走 `R.spawn/despawn`、大厅消费 `core_seatwire.decode`）→
  服务端节点图按 `multiplayer-server-data.md §7` 落图 → 真机 L3。

### 1.4 2026-12-07 第三波：结算操作带 + 大厅四屏 + 特效接线层 + 服务端大厅图（本轮）

用户令「读交接文档继续执行」。四件事全部落地，**`lua/main.lua` 仍未改一行、真实地图仍未注入**：

| 卡 | 产物 | 验证 | 提交 |
|---|---|---|---|
| 多人结算操作带（§4.2 用户明确要） | `view_settle.S.settleMP` ⑤：两颗「再来一局/回主页」胶囊，卡底 8px 净距，热区 touch 层 ≥ 视觉 +12；文案进 `config.COPY.mp.settle`（3 键契约）；三张 settle 图重出 | L0；`view_settle_mp_test` 74→**93** 断言（零重叠/净距/热区/契约覆盖/改 config 即变/回调/手机档/画布边界/lint） | 5584da90 |
| 特效接线层 `core_fx_run.lua` | 描述贴片的时间窗调度器（注入 spawn/despawn，不建池）；`mp_fxrun` 场景逐帧证明 | `fx_run_test` **65** 断言；6 张 `fxrun-*.png`；结束帧控件数回基线 144、与 baseline **0 像素差** | 4201c701 |
| 大厅四屏 `view_lobby.lua` | VOTE/SEAT/READY/COUNT 纯描述（消费 `core_seatwire.decode`）；`config.COPY.lobby` 44 键单源 | `view_lobby_test` **86** 断言；4 张 `lobby-*.png`（fits=false 0，两跑 sha 一致） | ea7799e7 |
| 服务端大厅图 v1 | `examples/tetris-lobby/`（433 节点 / 16 图变量 / 1Hz / 4 写玩家变量 / 定向推信号）+ 结构断言脚本 + **沙箱地图副本**验证法 | `verify-graph` **27/27**；沙箱全新副本端到端：注册信号→变量→建图挂图→注入 54ms→回读 nodes=433 | 见 §1.5 |

- **沙箱验证法（重要，可复用）**：把真实 `.gil` 拷到工程内副本树，用
  `GSTS_BEYOND_LOCAL_ROOT=<沙箱根>` 让 CLI 读副本的注册表 ⇒ 新信号/新变量/新图都能在**不写真实存档**的
  前提下编译+注入+回读。说明与坑见 `docs/multiplayer-server-graph.md` §8。
- **待用户确认（破坏性）**：真实地图要落地大厅图，需注册 2 条信号、声明 4 个玩家变量、创建并挂载
  `_GSTS_lobby`、注入。命令清单在 `docs/multiplayer-server-graph.md` §6。
- **v1 三处有意偏差**（逻辑号=引擎序号 / 不写 assign / 随机由客户端挑槽）待用户裁决，见同文 §7。
- **独立复核（收口前）**：只读复核代理抓到 graph.ts 两条**阻断级逻辑错**（B1 SEAT→READY 把"已占槽数"
  当"两人齐的对数"；B2 奇数人 activePairs=ceil 导致永远坐不满）＋ view_lobby 观战误判等 6 条重要项，
  **全部已修并补回归**（graph 433 节点/16 变量/verify 27/27；view_lobby 92 断言；core_fx_run 72 断言；
  10 张出图逐字节不变）。详见 `docs/multiplayer-server-graph.md` §10 与 `docs/retro-20261207-mp-round3.md` §3.5。

### 1.5 2026-12-07 第四波：写真实地图 + 用户看图的四条修正

用户回话：**①批准直接写地图；②图一的"多余线条"是 bug，修；风格要一致、可爱、灵动；用线条比玩法时前景/背景对比要清晰；③"拖住时那个圆圈好土好丑"，不要常驻特效，改成碰到方块轻抖 + 碰撞音效；④回主页要回多人投票屏，不是单机页。**

| 动作 | 结果 |
|---|---|
| **真实地图落地**（用户批准） | 2 条信号（1610612770-73 / 1610612774-77）+ 4 个玩家 int 变量 + _GSTS_lobby（433 节点/16 变量）已建并挂关卡实体 1094713345 + 注入 55ms；回读全部通过；备份 4 份 |
| ① 投票屏"多余线条" | 根因：**模式卡 rrect 漏了 px()**（卡 1×、内容 1.25×）⇒ 强调条/票数条/文字全溢出卡外。已修 + 4 条几何回归断言（卡内内容不出卡 / 与卡同中线 / 卡随画布缩放 / 四屏文字透明底） |
| ② 票数条对比 | 轨道由"卡色混对色"改**中性灰蓝**（卡色混 textDim 0.30），填充保持模式对色；断言「轨道低饱和 / 填充高饱和 / 色距 ≥ 40」 |
| ③ 被托住不再画常驻圈 | view_pair.pieceTag 删掉 halo 描边（旧 halo 参数保留但被忽略），接触反馈改 view_fx.collide（闪白+白环+冲击星）+ shake(3px) + sfxFor(collide)；判据回归 ⑤b-2/3/4 |
| ④ 文字白底挡方块 | **模板 stext 的 bgColor 缺省是不透明白**（main.lua 注释实证）⇒ K.text 与各 view 的手搓文字节点统一 bg = 0（透明）；四屏断言"所有文字 bg=0" |
| ⑤ 顶栏 | mp_common.topBar 去掉「玩家·12列 / AI·固定难度」两条标签，只留四个按钮（角色 / 结算倒计时 / 回主页 / 说明）且互不重叠；真机接线时各挂 touch 热区 |
| ⑥ 规则 | 设计文档升 **v8**：§5.3 被托住改"轻抖+音效"、§14.5 回主页 = 多人投票屏、§14.6 大厅/顶栏视觉口径 |

验证：L0 **45/45**；view_lobby_test 96、view_pair_test 81；t2-mp 全部 12 张图重出（fits=false 0）——投票屏/名字牌/特效图逐张看过。

**真机前两件事**：① 编辑器**重新加载地图**（编辑器内存忽略磁盘写入，直接保存会覆盖 CLI 的改动）；② 重开试玩，看日志 lobby-boot / lobby-tick（**服务端图的 print 在 .gia f22**；f23 只收客户端 Lua 的 print——2026-12-07 真机实测纠正）。

### 1.6 2026-12-07 第五波（当前交接点）：真实地图已落地；标签改「仅文字 + 方块上方」

**一句话状态**：多人玩法的 UI 模块、特效接线层、服务端大厅图**全部就绪**；大厅图**已注入真实地图**并回读通过；
`lua/main.lua` **仍一行未改**（大厅/对局屏还没接进主链路）；真机（L3）未跑。

#### 这轮（2026-12-07，第三~五波）的提交与数字

| 提交 | 内容 | 关键数字 |
|---|---|---|
| `5584da90` | 多人结算页操作带（再来一局/回主页） | settleMP 74→93 断言 |
| `4201c701` | 核心接线层 `core_fx_run.lua`（时间窗调度）+ 逐帧出图 | 72 断言；结束帧控件回基线、与 baseline 逐像素相同 |
| `6e50d8cb` | assemble.mjs 注释语法修复（并发代理发现） | — |
| `ea7799e7` | 大厅四屏 `view_lobby.lua` + 文案单源 | 86→96 断言；4 图确定性 |
| `aeb6b1ea` | 服务端大厅图 v1（`examples/tetris-lobby/`）+ 沙箱副本验证法 + 文档 | 339→433 节点；verify 26→27 条 |
| `f16e6327` | 独立复核：2 阻断 + 6 重要全修（fullPairs/奇数人/观战误判/…） | graph 433 节点/16 变量；view_lobby 96；fx 72 |
| `c2a003d5` | 真实地图落地 + 用户四条看图修正 | 见 §1.5 表 |
| （本波） | 方块标签「仅文字 + 方块上方」 | view_pair 81→84 断言；pair 两图重出 |

#### 真实地图现状（机器可查）

- 地图 1073741834「方块大战」；关卡实体 **1094713345** 上挂两张服务端图：
  `_GSTS_graph`（结算/成就，124 节点，原样未动）与 **`_GSTS_lobby`（大厅，1073741827，433 节点 / 16 变量）**。
- 信号 6 条：`tetris_lobby_action(kind,arg,seat)` = 1610612770-73；`tetris_lobby_push(version,stage)` = 1610612774-77；
  原有 tetris_settle / tetris_ach / tetris_ach_toast / tetris_seat 不变。
- 玩家模板 **1086324737** 上有 5 个 int 变量：tetris_seat + 4 个 `tetris_lobby_*`。
- ⚠ **编辑器内存忽略磁盘写入**：进编辑器先「重新加载地图」再保存，否则会覆盖 CLI 的改动；试玩也必须重开。
- 备份：`Save_Level/.gsts/backups/1073741834.gil.2026-12-07T10-0*.bak`（4 份）。

#### 用户最后一条反馈（本轮已修）

用户圈出 P34/P12 方块标签：「应该仅文字，不要白色背景，会挡住方块；不应该在方块里面，放在方块上面，不要和方块重叠」。
- 修法：出图场景删掉两枚 `tagBg` 白底胶囊；新增 `view_pair.pieceTagAbove{ box }`（标签底边 = 方块包围盒顶 + 2 设计 px，
  y 由盒矩形反解）；测试 ⑤b-5..7 断言「只 1 个文字节点 / 与盒零重叠 / 贴上方」。
- **遗留待确认**：两块上下紧贴时（被托住），上方空间被队友块占 ⇒ 标签会落在队友块上。若用户不接受，
  备选：①标签对齐自己方块的左缘；②贴到盘外侧（盘外空白带）；③只在静止 0.5s 后显示。**下一会话问用户，不要自己拍**。

#### 新会话从哪开始（按顺序）

1. ✅ **真机验收大厅图已通过**（2026-12-07 19:54 试玩，日志 `2026-12-07_19-54-22_3645_110170759.gia`）：
   `_GSTS_lobby`(1073741827) 136 条记录；`lobby-boot` rec217@3s；`lobby-tick` **65 次覆盖第 3–63 秒**
   （≈1.08 Hz，秒粒度抖动、无丢拍）；阶段机实际推进（`lobby->vote-timeout` 1 次 → `lobby->seat` 2 次）。
   ⚠ **服务端图的 print 在 .gia f22**（f23 只收客户端 Lua 的 print）——原文写反，已纠正。
   复查命令：`node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log_query.py <log> text --channel f22 --contains lobby`（仓库根）。
2. ✅ **T10 客户端大厅接线已完成**（§1.7）：`scr_lobby.lua` + `main.lua` 接线，≥2 人自动开屏、PLAY 切占位对局；
   L0 41 断言 / L1 11 断言 / L2 四图。**下一步**：
3. **多人两客户端实测**（用户补；本机只能取主机日志）→ 真机 L3。
4. **T11 对局屏接线**：`view_fx`/`core_fx_run`/`view_pair` 接进去（aura 底光层序见 §4.3 警告）。
5. 回主页路由 = 回**大厅投票屏**（设计 v8 §14.5），不要接成单机标题页（≥2 人时自动开屏已经覆盖这条路）。

#### 常用命令（Win11）

```bash
cd <hostRoot>/workspace/tetris
node qxqy/run-l0.mjs                                  # L0 45/45（3.3s）
node ../../examples/tetris-lobby/tools/verify-graph.mjs   # 服务端图结构 27/27（先编译；脚本按自身目录找 IR）
QXQY_SIMULATOR=<simRoot> node .scratch/mp-proto/render/shot-lobby2.mjs   # 大厅四屏
QXQY_SIMULATOR=<simRoot> node .scratch/mp-proto/render/shot-pair.mjs     # 名字牌/方块标签
# 大厅图重新编译+注入（破坏性，需用户确认）：CLI 与配置都在**仓库根**，不在 workspace/tetris
(cd <hostRoot> && node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts)
```

#### 这一轮踩过、新会话别再踩的坑

- **模板 stext 的 bgColor 缺省不是透明**——缺省是不透明白，文字不显式给 `bg=0` 就会垫一块白板挡内容。
- **缩放只有一个入口**：view 模块里所有几何过 `px()`；任何直接调 `rrect/pill/shape` 绕过 px 的调用都会造成「卡 1×、内容 1.25×」。
- **注入的两个隐式行为**：批量注入忽略 `config.inject.nodeGraphId`（按源码 g.server id 找图）；注入会把目标图改名成 `graph.name`（必须显式写 name）。
- **GIA 字节不确定**（布局坐标抖动），IR 逐字节确定；结构断言读 IR。
- **信号自动 id 在这张地图会失败**，注册时显式给 4 个 id（见 `docs/multiplayer-server-graph.md` §8）。
- `view_fx.aura` 的 plate 底光经 `R.spawn` 会落在 HUD 之上（运行期追加按创建序）；接线时并入整屏 apply。

### 1.7 2026-12-07 第六波：T10 客户端大厅接线（`main.lua` 首次接多人）

**一句话**：大厅真的接进主链路了——进关 3 秒后，只要场上有 **≥2 名玩家**，客户端自动收掉标题屏、拉起大厅四屏
（VOTE→SEAT→READY→COUNT），PLAY 时切对局屏；动作按契约发 `tetris_lobby_action`。

| 文件 | 改动 |
|---|---|
| `lua/tetris/scr_lobby.lua`（新，约 340 行） | 客户端控制器：读 3 个 int → `sameFrame` 版本栅栏 → `decode` → `view_lobby.model/screen`；本地倒计时（快照 + now−recvAt）；动作编码 VOTE=1/CLAIM=2/READY=3/FORCE=5/ACK=9（每版本只 ACK 一次）；阶段切换重置投票/选择；越界守卫（槽 ≤ activePairs×2、对 ≤ activePairs）。纯逻辑：不 require、不 print |
| `lua/main.lua` | 新增 `FN.LOBBY`（挂表，不占 chunk local）+ 装配（view_lobby + **独立** render 实例）+ `FN.lobby*` 接线（读变量/发信号/开屏/切屏/每帧推进）+ dispatch **模态**拦截（大厅开着时所有动作先给大厅且全吃，防 anyKey 开局）+ `stageWanted`/`overlayLive` 认它（标题展台不重建、文字层收起）+ OnUpdate 每帧推进 |
| `tests-lua/scr_lobby_test.lua`（新） | **41 断言**：接受/栅栏/ACK 一次/本地倒计时/阶段重置/动作编码/越界/输入路由/与 view_lobby 合流 |
| `tests/96-lobby-vote-to-play.json`（新） | L1：用 `serverSet` 注入 3 个 int（位打包与 core_seatwire 一致）走完 VOTE→SEAT→READY→COUNT→PLAY，**11 断言** |

- **开屏判据**：`players ≥ 2` 且 stage 1..4 且玩家还没进局（guideStage==0）。**单机（1 人）不弹大厅**——
  否则 1 人局会卡在 SEAT（要两人才坐得满），现网单机流程原样保留。
- **PLAY = 切到现有 coop/pvp 本地对局（占位）**：日志明确打 `placeholder: T11 才接真联机对局`。
  两屏/同盘多块/双人分工还没接，别把这一步当成"联机已通"。
- **底色**：大厅是整屏菜单，main 侧补一块不透明 `mpLobbyScrim`（panel 层，`THEME.scrim` 强制 alpha 255），
  否则棋盘格与「结算·剩」会从卡四周透出来（出图实测）。
- **踩坑**：`render.apply` 是点号单参（`R.apply(list)`），写成 `pcall(R.apply, R, nodes)` 会把 R 当 list
  ⇒ **创建 0 个控件且不报错**（本轮实测：大厅卡不出现、日志全绿）。
- 验收：L0 **46/46**（新增 scr_lobby_test）；L1 `96-lobby-vote-to-play` **11/11 PASS**；
  L2 `docs/shots/t2-mp/wired-lobby-{vote,seat,ready,count}.png`（从真实接线路径出图，含底座）。
- **既有红灯清零**（同日）：L1 全量 **95/95**（提交 `380de6ef`）——19 条全是内容/数值漂移（标题改名、Z 技能提示、
  满 40 才可放、结算闸 120→60、入口卡热区差 5px 等），唯一实现真错 = `config.READY_KEYS.coop.p1`
  教旋转手按移动/软降/直落（无效键），已按设计 v8 §2 改成分工口径。
- **仍待**：多人两客户端实测（用户补）+ 真机 L3；T11 对局屏接线；T13 服务端缺口。

### 1.8 2026-12-08 多人实测（PC + 移动端）：仍是单人界面 —— 客户端「读变量」通道不通

> ⚠ **本条判定已被 §1.9 推翻（2026-12-08 18:xx 复核）**：不是「读通道不通」，而是那 4 个变量在真实地图上
> **没有声明**。补声明后客户端读取正常。保留原文只作复盘，**不要按本条去改架构**。

**现象**：两人联机（本机 PC + 移动端），两台都仍是单人界面，大厅没弹。PC 日志：
`Beyond_Debug_Log/2026-12-08_15-38-54_3652_110170759.gia`（1.5MB / 75s）。

**机器可查的事实（PC 侧）**

| 检查 | 结果 |
|---|---|
| 新代码在跑 | f23 rec55 `v6.68 lobby assembled (view_lobby + scr_lobby)`，scr_lobby 已加载 |
| 服务端大厅图在跑 | f22 `lobby-boot` rec221@3s；`lobby-tick` **74 次**；`lobby->vote-timeout` 1 → `lobby->seat` 2 |
| 客户端接受过任何一拍？ | **0 次 ACK**（`lobby send kind=9`）、0 次 `lobby open`、**0 次 `lobby frame rejected`** |
| 玩家何时进局 | f23 rec391（第 **18** 秒）`guide stage=1`，模式 `ai-battle`（手动开局） |

**判定**：客户端三个 `GetGlobalCustomVariableValue(PlayerSelf, …)` **全返回 nil**。依据：`scr_lobby.tick` 在 read 为 nil 时
**直接 return**（连 rejected 都不打）——「0 ACK + 0 rejected」正好是"没有数据"，不是"栅栏失败"。
这与既有风险一致（AGENTS §8「真机 PlayerSelf 读变量为 nil」，v6.42 踩过：座位号最终靠**服务端定向推信号**才拿到）。
次要因素：玩家第 18 秒手动进了 ai-battle，`guideStage=1` 之后自动开屏判据也不成立——第二因，不是根因。

**下一会话第一步（先诊断，别先改架构；单机也能测）**
1. `FN.lobbyTick` 每 2s 打 `lobby probe read a=%s b=%s c=%s seat=%s`；
2. 注册 `script:RegisterServerSignalHandler('tetris_lobby_push', fn)`，每拍打 `lobby push v=%d stage=%d`。
再部署一次（约 1 分钟，**需用户确认**）跑 10 秒，判读：
- **push 有、read 全 nil** ⇒ 走信号通道。服务端已每拍发 `tetris_lobby_push(version, stage)`（graph.ts:268），
  但只带 2 个 int，画不出票数/席位 ⇒ 参数改成 **(sint, seatLo, seatHi)**（`assets:signals update` + graph 改 + 重新注入，
  **破坏性，需用户确认**）；客户端解包即可，变量读取留作可选路径。
- **push 也没有** ⇒ 做作用域最小差分：`Enum.CustomVariableEntityType.Level`（把 SINT/SEAT 声明到关卡实体）
  或 `Player1..8`；一个变量 + 一条 print 先证通道。
- 通过判据：两人进关**先别按键**，3–5 秒内两边自动弹大厅；主机 f22 出现 `lobby-vote`/`lobby-claim`/`lobby-ready-on`。

**给下次真机测试的提醒**：进图后**先别按任何键**——一按就开局，`guideStage=1` 会挡掉自动开屏。

---

### 1.9 2026-12-08 第三轮：T10b 通过 —— 变量通道可用，根因是「变量没声明」

**一句话**：补上 4 个玩家变量后，T10b 全链路通过；`GetGlobalCustomVariableValue(PlayerSelf, …)` **没有坏**，
v6.42 那条「读 nil」结论是误判（当时读到的是 0 / 未写入，被当成了 nil）。推送负载的架构改动**不需要**。
六个数字：v6.42 的旧结论作废。

| 步骤 | 证据 |
|---|---|
| 通道诊断（v6.69） | `2026-12-08_17-16-00_3656`：`lobby push handler=ok`；`lobby push v=1 stage=1` **97 条 / 96 s**，与 f22 `lobby-tick` 97 条 **1:1** ⇒ 推送通道可用（留作备选） |
| 变量补声明 | 真实地图写 **10 处**：玩家模板 `1086324737` 的 `4.1.8.11.1` + 9 个玩家实体 `1086324737..1086324745` 的 `5.1.7.11.1`，各补 4 个 int；全量扫描 count **10 → 50**（每个变量名 10 份） |
| 单机复核（v6.70） | `2026-12-08_18-11-39_3657`：`a=81793025` 解包 = stage1 / players1 / left14 / ver1，逐拍递减；`raw=1`（座位号直读） |
| 双人验收（v6.70） | `2026-12-08_18-16-55_3658`：**`lobby open stage=1 players=2 seat=5` @5 s**；ACK `lobby send kind=9` ×3 + f22 `lobby-ack` ×3；`lobby->seat` @18 s；0 rejected / 0 close |

**结论（写进知识）**

1. **变量路可用**：客户端能读服务端每拍写进玩家实体的变量；之前失败的唯一原因是**声明缺失**。
2. `PlayerSelf` = 玩家实体变量（成立）；`AvatarSelf`（角色自身）**未测**。
3. 推送通道也可用（1 Hz，`tetris_lobby_push(version, stage)`）——留作辅助/备选，不必为它改信号与图。
4. 两条工具事实：`assets:custom-variables --config`（target=player）**实例同步恒 0 命中**（`synchronizedInstances=0`），
   必须逐实体 `--entity <id> --vars ...` 写；该命令**不同步 Temp**，写完要靠 deploy（temp-sync）或手工拷 Save→Temp。

**遗留（下一会话第一件事）**：大厅已能自动弹出，但**交互层没做**——无热区/点击、无 hover/press 三态、
无键盘选中高亮；移动端浮层期间 pad 被隐藏 ⇒ 手机点不了也按不了 = 卡死。任务卡见 §4.3 **T10c**。

**版本现状**：地图里跑的是 **v6.70**（含两条诊断 print，已验收）；仓库已清到 **v6.71**（print 已删，未再部署）；
下次部署会把 v6.70 的 print 覆盖掉。


### 1.10 2026-12-08 T10c：大厅交互层（本波 · 提交 `08d1f680`）

**一句话**：大厅从「能弹、能更新、没人能操作」变成「能点」。PC 鼠标与移动端触摸走控件自身的 cursor 事件，
键盘/手柄走既有 `scr_lobby.onAction`，两条路共用同一个 `sel` 与 hitId 词表。

| 文件 | 改动 |
|---|---|
| `lua/tetris/view_lobby.lua` | 四屏出 `tpl='hit'` 热区（VOTE 两张模式卡 / SEAT **本局空槽** + 底部「随机分配」/ READY **自己那一对**徽章）；`screen()` 新增 `o.focus`/`o.hover`/`o.press`（值 = hitId）与 `o.onActivate`/`o.onHover`/`o.onPress`；三态色 = `NUM.UI_KIT` 三色（按钮族吃原值、带语义底色的项只拿它当混色目标）+ `PRESS_DY` 下沉；选中态 = 对色描边 4 件，**只画给可操作项** |
| `lua/tetris/scr_lobby.lua` | 持三态（`setHover/setPress/hoverId/pressId`）、`focusId()` 把键盘 sel 映射成 hitId、`activate(id)` 按 hitId 分发 + **可操作性守卫**（别人的槽 / 别人的准备键不发信号）、`randomSeat()` 只从本局空槽里挑（乱数源可注入） |
| `lua/main.lua` | 装配接悬停/按下音效与日志锚（`lobby hover/press <id>`）；`lobbyApply` 后 `UI4.regScreen('lobby')` + 逐热区 `regAdd`；`lobbyClose` 撤销登记；三态进重放签名；BUILD_TAG → **v6.72** |
| `lua/tetris/config.lua` | `COPY.lobby.seat.randomBtn`（文案 44 → **45** 键） |

**关键实现判据（踩过/提前避开）**
- 热区节点必须带 `container=true`（既有重叠判据的唯一豁免通道）**且**带 `layout`（⑧-3 要求每个节点都有）。
- 热区**恒定绑定回调**：render 只在**创建那一刻**读 `n.cursor`；按"当下可不可点"增删回调，会让「先禁用后启用」的项永久失联且日志全绿。
  所以可操作性一律由控制器 `activate` 拦（headless 可测）。
- 热区外扩**非对称**且按邻居间隙夹：合作同对两槽横向净隙 12（padX≤5）、对抗 10（padX≤4）、纵向受 `MIN_H=56` 夹到 9。
- 「随机分配」落**底部提示行右侧**：合作座位屏最后一对行底 -155、观战条顶 -166（设计单位）之间没有空带（实测几何）。

**验证**
- **L0** `node qxqy/run-l0.mjs` → **46/46**；其中 `view_lobby_test` 98 → **131**、`scr_lobby_test` 41 → **70**。
- **L1** `96-lobby-vote-to-play` **11/11**（回归不破）；新增 **`tests/97-lobby-click.json` 10/10**：pointer move+down+up 真点击
  → `lobby hover/press/act/send kind=1 arg=0`、空槽 `seat.3` → `send kind=2 arg=3`、随机分配 → `lobby random slot=`。
  **反向对照**（把一条断言故意写错）确认 10 条断言真有判定力——本项目多次踩"断言永不触发"。
- **L2** `docs/shots/t2-mp/lobby3-*.png` 10 张（vote/seat 各 normal/hover/press/focus + seat-randhover + ready-focus），
  四态逐一肉眼看过：悬停更亮、按下更暗且下沉、选中是对色描边。
- **未验证（L3）**：真机。需要在**同一试玩周期**里用 PC 鼠标与移动端手指各走一遍 VOTE→SEAT→READY→PLAY。

**悬停可辨性返工（同轮，出图后由测量驱动）**
- 出图 Agent 用全图像素 diff 量出：press Δlum −20~−37、选中描边 4 件都**无歧义**，但**悬停**只拿
  `NUM.UI_COL.btnHover` 当混色目标时 Δlum 仅 **2.2（座位空槽）/ 3.9（随机按钮）** ⇒ 肉眼不可辨（放大 3×/4× 复核过）。
- 根因：`btnBg(250,243,253)` 与 `btnHover(253,248,253)` 只差 **3/5 个通道**，压在近白底上没有余量。
- 修法：悬停改为**向该项自己的语义色加饱和 22%**（模式色/对色/描金与近白底的距离有 100+）；按下 = 加饱和 30% + 叠墨 10% + `PRESS_DY` 下沉。
  UI_KIT 仍被复用（按钮常态 `btnBg` / 按下 `btnPress` / `PRESS_DY` / 热区 `MIN_W·MIN_H`），只是不再把 `btnHover` 当混色目标。
  实测：座位槽悬停 Δlum **−16.5**（原 2.2）、随机按钮 **−9.3**（原 3.9）、模式卡 **−8.7**（原 +5.7）。
- 判据升级为**每项都要过**的数值门槛（L0 ⑩-8，8 个可交互项逐项算）：`|Δlum(hover−normal)| ≥ 8`、
  press 比常态暗 ≥ 12、hover 与 press 彼此再差 ≥ 8。**教训：只测一个探针色会漏**——第一版就是这么过的。
- **L2 的证明边界**：出图管线里 `tpl='hit'` **实例化失败**（shot-lib 只给 studio 加 cell/stext 两个模板），
  所以"热区有没有绑上监听"**L2 图证明不了**，只有 L0 断言 + 真机 L3 能证；L2 只证三态视觉。
- `lobby-2-seat.png` 因座位屏新增「随机分配」而重出（sha d6ca5038 → 69f237e9）；lobby-1/3/4 与原作者字节一致。

**有意偏差（写进设计文档 §14.7，不偷偷做）**
- SEAT 的**观战席不出热区**：协议动作只有 VOTE/CLAIM/READY/FORCE/ACK，没有「进观战席」；落单者由服务端 assignFor 自动判观战。
- **认领后不能改槽**：协议没有 UNCLAIM（N4「先到先锁」的原意）；误点只能等服务端阶段推进。
- 第 3/4 对在 2 对局里是**版式占位**：热区 `hitEnabled=false`（服务端只会拒），点了没反应的按钮一个都不做。


### 1.11 2026-12-08 23:0x：v6.72 已部署真实地图（T10c 真机验收待做）

用户 2026-12-08 23:01 明确确认「部署」。命令（**两条环境变量缺一不可**——漏 `QXQY_SIMULATOR` 会在 build 阶段
就断在 `ERR_MODULE_NOT_FOUND: E:\home\h\miliastra-beyond-simulator\studio\index.js`）：

```bash
QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' \
GSTS_LOCALLOW_DIR='C:/Users/Administrator/AppData/LocalLow/miHoYo/原神' \
  node qxqy/deploy.mjs --device --map 1073741834 --uid 110170759
```

**回读核验（4 条）**

| 项 | 结果 |
|---|---|
| Save_Level / Temp sha | 同为 `70fd620d29c85618…`（编辑器与游戏读同一份） |
| 脚本登记表 | count **51**；main_1 / main_2 两条主脚本都到 `v6.72 · 12-08 22:51 2042de26` / `MODULE_FP=38a8b507` / `MODULE_N=49` |
| 挂载 | 5 处（main_1×2 / main_2×3） |
| 服务端图 | **`_GSTS_lobby` 仍 433 节点**（本次未动）、`_GSTS_graph` 在位 |
| 备份 | `.gsts/backups/1073741834.gil.2026-12-08T15-0*.bak` 共 4 份 |

**两条 main 的挂载真相**（用 `assets:ui container discover` 看 `instances[].parentId + mounts`，别靠名字猜）：
**默认布局实例（parentId=1073741825）挂的是 main_2** ⇒ deploy 步骤①更新的就是它；
main_1 另挂在 parentId=1073741840 下的两个容器上，本次**也手动 update 了一遍**（`assets:scripts update --name main_1 --write`），
免得哪条被引擎选中时跑的是旧代码。

**踩到的坑**：第一次执行写成 `… | tail -45`，缺环境变量的那次 node 报了错但**管道把退出码吃了（报告 exitCode=0）**——
部署/写回类命令一律 `set -o pipefail`，或只认输出里的 `writePerformed=true` / `双址 … OK`。

**待做**：PC 端试玩 → 拉 `Beyond_Debug_Log/*.gia` 的 **f23** 核 `lobby hover/press/act/send`（服务端图走 f22）；
移动端只能靠画面/口述。**编辑器必须先「重新加载地图」再保存**，否则覆盖本次注入。


### 1.12 2026-12-09 T13 增补：投票窗口 15s→20s + 投票人集合快照（**源码就绪，待注入**）

用户 2026-12-08 口径：VOTE 窗口 15s→20s；晚于 20s 才加载进来的设备不参与本局投票；
`allVoted` 从「每拍动态人数」改成「开局定一次的投票人集合」。

| 文件 | 改动 |
|---|---|
| `examples/tetris-lobby/src/graph.ts` | `T_VOTE` 15→**20**；新增图变量 **`voters`**；tick 段：`stage==VOTE && votedCount==0` 时 `voters = max(voters, players)`，**第一票落下即冻结**；`allVoted = voters>0 && votedCount>=voters`；boot 与两条「回 VOTE」的超时路径把 `voters` 清零 |
| `lua/tetris/core_seatwire.lua` | `M.TIME.VOTE` 15→**20**（与图的 `T_VOTE` 必须同值，注释已互相点名） |
| `lua/tetris/config.lua` | `COPY.lobby.vote.hint`「15 秒」→「20 秒」（**图/常量/文案必须同轮改**，否则屏上倒计时自相矛盾） |
| `examples/tetris-lobby/tools/verify-graph.mjs` | EXPECT_VARS 16→**17**（+voters） |
| `tests-lua/core_seatwire_test.lua` / `view_lobby_test.lua` | 15→20 的四处断言与注释 |

**验证**：L0 **46/46**（阶段机断言按 20s 重算：`t=19, dt=1` 才进 SEAT）；`--noinject` 编译通过；
`verify-graph` **27/27**；IR **448 节点 / 17 变量**（上限 2000）。

**为什么这样定 voters**：第一票前就冻结 ⇒ 2 人局里慢 1 秒加载的队友被漏掉、主机一票就推进；
一直跟随实时人数 ⇒ 又回到「晚加载把窗口拖长」的老问题。折中＝**第一票落下前跟随、落下即冻结**。
已知副作用：有人在 VOTE 期间掉线时 `votedCount` 追不上 `voters`，会等满 20s 超时——这与 N2「时间到只算已投」一致，不引入死锁。

**已执行（2026-12-09 11:15–11:17，用户确认「注入吧」）**

| 步骤 | 结果 |
|---|---|
| 注入服务端图 | `GSTS_LOCALLOW_DIR=<LocalLow 根>` + `gsts --config examples/tetris-lobby/gsts.config.ts`（**不带 --noinject**）→ 69ms；回读 **_GSTS_lobby 448 节点**（`_GSTS_graph` 124 / 新建节点图 2 未动） |
| 部署客户端 v6.73 | `deploy.mjs --device` → 48 模块更新；Save_Level 与 Temp 同 sha **57aa642b**；挂载 5 处；main_1/main_2 都到 `v6.73 · 12-09 11:01 1f4664c0` |
| 补 main_1 内联 | deploy 只更新 discover 到的那条（=main_2），main_1 另跑一次 `assets:scripts update --name main_1 --write` |
| 备份 | `.gsts/backups/1073741834.gil.2026-12-09T03-1*.bak` 多份；脚本登记 count 51 |

⚠️ **CLI 与 deploy 的 `GSTS_LOCALLOW_DIR` 口径不同**（本轮实测）：编译器/CLI 要指到
`C:/Users/Administrator/AppData/LocalLow`（它会自己拼 `miHoYo/原神/BeyondLocal`，指深了会变成
`...原神\miHoYo\原神\BeyondLocal not found`）；`deploy.mjs` 要指到 `.../LocalLow/miHoYo/原神`。


### 1.13 2026-12-09 真机双人实测 ``**不合格**（用户打回）——问题清单与要求``

**一句话**：交互层本身**通了**（客户端 hover/press/act/send 全部有记录），但**开局流程在真机上走不完**；
PLAY 之后仍是本地占位对局。用户判定「测试不合格」，并点名根因：**我没有自己用 2 个以上玩家跑通过全流程**。

#### 1.13.1 用户原话（逐条，勿改口径）

1. 主流程不通：从选择模式到点击回到选择模式，不能完整走完！
2. 玩家视角看，逻辑存在混乱：
   1. 两人联机、选择不一样、**1:1 票**，却进了合作模式，玩家很懵逼；
   2. **一个玩家准备了就直接开始了**？不应该全体准备好吗；
   3. 进入游玩界面，「你是不是什么都没做？」还有一个准备，结果又是没有反馈。
   - 对 #2 的建议：**下面增加帮助说明**——告诉玩家当前的选择、用什么键位；告诉他合作的玩家用什么键位。
   - 对 #3 的建议：进入两屏游玩界面后**应该渲染出方块**、给提示让玩家试控制，并设「**我准备好了**」按键；全体准备好了才正式开始。
3. 图一（SEAT 蓝队第 1 行）**渲染有 bug**：▲ 槽变成一整颗实心青色胶囊、文字不见了。
4. 图二 bug：只有两人的合作模式、只能控制一个方块，但**下面三排没有任何提示**，用户点了没反应、认为是 bug；**应该只高亮用户能够选择的部分**。
5. 总之非常奇怪。**你根本没有自己模拟两个以上的玩家自己跑全流程！！！**
6. 记录问题和要求，写交接文档。

#### 1.13.2 日志铁证（PC 侧 `2026-12-09_11-42-02_3663_110170759.gia`，3.1MB，11:42–11:44）

| 现象 | 证据（可复跑：`gia_log.py <log> lua` / `gia_log.py <log> text`） |
|---|---|
| 客户端交互层**是通的** | f23：`rec8 lobby press vote.coop` → `rec9 lobby act id=vote.coop` → `rec10 lobby send kind=1 arg=0 seat=6`；改票 `rec410/411 act id=vote.pvp` → `send kind=1 arg=1`；认领 `rec464/466 press seat.1` → `send kind=2 arg=1`；`lobby hotzones n=9/2/1` 随屏变化 |
| **SEAT 两次 30s 超时**（主流程卡死的硬证据） | f22：`rec181 lobby->vote-timeout`、`rec374 lobby->vote-timeout` |
| 三轮投票只发生 2 次认领 | `lobby-claim` 仅 `rec333`、`rec467`；`lobby->seat` 在 `rec68/257/440` |
| **动作被静默丢弃** | `rec19/rec25 lobby-action-nobody`——服务端按 seat 找不到玩家实体，整条动作丢掉，**客户端拿不到任何反馈** |
| **SEAT 判「齐」可疑** | `rec467 lobby-claim` 之后紧接 `rec473 lobby->ready`：只有**一条**新认领就把 fullPairs 推到 activePairs（座位跨轮保留，上一轮可能已有半对） |
| READY 按「对」不按「人」 | 图里 `readyCount >= activePairs`；2 人局 activePairs=1 ⇒ **一个人按准备就够**。设计 §14.1 写的是「各自就绪勾」，实现是**每对一个就绪位**——口径不一致 |

#### 1.13.3 七个问题（按根因分类；标「待查」的不许当结论用）

| # | 问题 | 根因 | 归属 |
|---|---|---|---|
| P1 | 主流程走不完（SEAT 坐不满 → 30s 超时 → 回投票循环） | 两条候选：① `lobby-action-nobody`（seat 查不到玩家实体，动作被丢）② 座位跨轮保留 + 判齐口径，导致"看起来坐满/其实没坐满" | 服务端图 + 座位语义（**待仿真复现**） |
| P2 | 1:1 票进合作，玩家懵 | 平票→合作是 N1（用户 2026-12-06 定的），但**屏上没有任何"平票按合作"的反馈** | UI/文案 |
| P3 | 一人准备就开局 | READY 判据是**按对**（activePairs）不是按人；且没有"我准备好了"这个个人语义 | 设计口径 + 服务端图 |
| P4 | 进入游玩界面「什么都没做」 | PLAY 走的是**本地占位对局**（T11/T3 未做）：两屏分离、同盘多块、双人分工、技能按对挂载都没接 | T11/T3（已知缺口，但上一轮验收口径没把它说清） |
| P5 | 图一：槽位渲染成实心胶囊、文字消失 | 待查（own-slot 高亮 / 槽底 / 槽文字三层的叠法与尺寸；需在出图或真机复现） | view_lobby |
| P6 | 图二/图三：不可选的行与槽**没有任何视觉区分**，点了没反应 | 可操作性只有 `hitEnabled`（无视觉）；2 人局里第 3/4 对是**版式占位**却画得和可选项一模一样 | view_lobby |
| P7 | 自己那一槽自动高亮，玩家不知道是谁选的 | own-slot 高亮没有语义说明（"这是你当前占的槽，可点别处更换"）；眉标那句"你的位置：对1·旋转手"位置太高、太弱 | view_lobby + 文案 |
| P8 | 「只能控制一个方块」被当成 bug | **其实是设计本意**（一对=一个合作单元，2 人各自管旋转/移动），但屏上**没有一个字**解释这件事 | UI/文案（非代码 bug） |

#### 1.13.4 用户要求（下一轮验收口径）

1. **自己模拟 ≥2 个玩家跑通全流程**（我的失职点，必补）：VOTE→SEAT→READY→COUNT→PLAY→（回大厅），每步两端观察。
2. **SEAT**：只高亮/可点玩家**能选**的槽；不可选的要有明确视觉（灰掉/禁用态/"本局不开放"），**不能"点了没反应"**。
3. **READY**：每个玩家**单独**确认（「我准备好了」），全体确认才进倒计时；准备屏要有帮助说明（当前选择、键位、队友键位）。
4. **PLAY 之后**：两屏对局界面要真的渲染方块、给按键提示，并设「我准备好了」；全体准备才正式开始。
5. **规则结果要说出来**（平票→合作、多数决、超时回投票）。
6. P5 渲染 bug 必修。

#### 1.13.5 下一步方案（建议顺序，先工具后修）

1. **先造「多客户端流程仿真器」**（本轮失败的根因修复）：一个进程里跑「服务端阶段机（`core_seatwire.M.next` 等价物）+ N 个客户端控制器（`scr_lobby`）」，
   用假传输按 tick 交换状态，断言全流程；再把它接成 L1 用例（`serverSet` 由仿真器驱动而不是手写常量）。
   ⇒ 这是"自己模拟两个以上玩家"的可执行版本；**没有它就不许再报"流程通过"**。
2. 用仿真器**复现 P1/P3**（坐不满、一人准备），先修服务端图与座位/准备语义，再动 UI。
3. UI 侧：可操作性视觉（P6）、帮助说明（P2/P7/P8）、「我准备好了」（P3）、渲染 bug（P5）。
4. PLAY 之后的对局屏（T11）单独排期——它是"进入游玩界面什么都没做"的正解，但工作量大（同盘多块）。

> **验收纪律（本轮新增，写死在这里）**：任何"大厅/流程"类交付，必须附**多客户端流程仿真器的全流程断言**
> ＋ L1 用例 ＋ 真机一次；只有 L0/L1 单客户端通过**不算通过**（本轮就是这么错的）。

### 1.14 2026-12-09 T14：多客户端流程仿真器 + 大厅语义 v1.1 + 真联机对局（本波 · 用户令「这个会话完成多人联机」）

**结论先行**：P1/P3 先被仿真器**复现**再修掉；大厅全流程在仿真器与 L1 都跑通（含新的「对局屏准备闸」）；
PLAY 之后不再是本地占位——接上了「主机权威 + 镜像跟随」的真联机合作对局（L1 主机/镜像两条用例通过）。
**真机（L3）与真实地图写入尚未做**：需要用户授权（见 §1.14.5）。

#### 1.14.1 用户令与失职点修复（本轮第一件事）
- 用户 2026-12-09 令：「我要求这个会话完成多人联机！token 预算不限！」；上一轮失败根因见 §1.13。
- 新增**验收闸门** `tests-lua/mp_flow_sim_test.lua`：一个进程里跑「服务端 1Hz 阶段机（白盒模型）
  + N 个**真 scr_lobby** + 假传输」，先证明仿真器有判定力（v1 语义必须复现 P1/P3），再证明 v1.1 跑通。

#### 1.14.2 大厅语义 v1.1（改了什么、为什么）
| 项 | v1（真机打回的那版） | v1.1（本波） |
|---|---|---|
| 身份 | 客户端自报 seat，seat 来自结算图每 10s 补盖的 tetris_seat ⇒ 早期动作 `lobby-action-nobody` 被丢 | 客户端改读**大厅图每拍写的 tetris_lobby_me**（与大厅帧同源）；服务端仍用 seat 反查+在场校验 |
| SEAT 超时 | 30s 没坐齐 → 回 VOTE（座位保留 ⇒ 投票↔选座死循环） | 30s 未齐 → **自动补齐**（未就座玩家按号升序填空槽）→ READY；补不齐才回 VOTE |
| READY | **按对**置一个就绪位（2 人局一人按准备就开局 = P3） | **按人**：逐槽就绪位（SEAT word [25,29)），一对两人都确认才算该对就绪；屏上逐人 √/× |
| PLAY(5) | = 直接开打（本地占位对局） | = **对局屏准备闸**：两屏已渲染、每人按「我准备好了」，全员准备好才进 RUN(6) |
| 新阶段 | 无 | RUN(6) 正式开打；SETTLE(7) 结算（再来一局/回主页都回本局大厅 VOTE，设计 §14.5） |
| 人数边界 | 无 | <4 人凑不出两队 ⇒ 投票结果强制合作（日志 `lobby-force-coop`，屏上 modeNote 说明） |
| 中继 | 无 | 新信号 `tetris_mp_msg`（10 参 int）：客户端→服务端→其他玩家；kind=20=本局结束→SETTLE |

**位布局 v1.1**：SINT 仍 31 位（stage 扩到 0..7、readyMask 保持"对级"汇总位）；逐人就绪位塞进
SEAT word 的空闲高位 `[25,29)`（seatLo=槽1..4，seatHi=槽5..8），**不新增第 4 个 int**，版本栅栏天然覆盖。

#### 1.14.3 真联机对局（PLAY 之后接了什么）
- 角色：**行动手（role=1）= 主机**，本地跑完整模拟；**旋转手（role=0）= 镜像**，不本地模拟，按增量包渲染。
- 协议真源 `lua/tetris/core_mp.lua`（10 参上限约束下的编解码：方块 28bit、盘面按行 2 int、
  HUD 6 int、事件包、FULL/RESYNC 重同步）；控制器 `lua/tetris/scr_mp.lua`
  （准备闸 / 主机差分发包 / 镜像应用 / 旋转手请求转发 / 结算 / 回大厅 reset）。
- 视图 `lua/tetris/view_mpplay.lua`（748 行纯描述 + 63 断言）+ main.lua 接线（FN.MP.*、输入路由、
  OnUpdate 跳过非主机模拟、信号注册、结算动作改走 AGAIN/BACK）。
- **v1 对局范围**：2 人 1 对合作（行动手 + 旋转手共操一块 10 列盘 + AI 盘）。服务端
  `MAX_PAIRS=1`：第 3 人起进观战席；对抗模式在 <4 人时强制合作，**PvP/4 人同盘多块本轮未做**。

#### 1.14.4 本波证据（可复跑）
| 层 | 命令 | 结果 |
|---|---|---|
| L0 | `node qxqy/run-l0.mjs` | **48/48 PASS（3.4s）**：mp_flow_sim **46** 断言（含 P1 复现：SEAT 超时≥2/never READY；P3 复现：一人准备→COUNT；v1.1 全流程 VOTE→…→SETTLE→VOTE） |
|  |  | view_lobby **180** / view_mpplay **63** / scr_lobby **71** / core_seatwire 35 / 其余不变 |
| 图结构 | `GSTS_BEYOND_LOCAL_ROOT=…\node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts --noinject` + `node examples/tetris-lobby/tools/verify-graph.mjs` | 编译通过；**verify-graph 31/31**；沙箱注入 80ms；回读 **880 节点 / 21 图变量**（预算 2000） |
| L1 | `build.mjs` + `runner.mjs 96-lobby 98-mp 99-mp` | **3/3 用例**：96 大厅全流程（含准备闸→RUN→SETTLE，15 断言）、98 主机局（4）、99 镜像局（3） |
| L2 | `shot-lobby4.mjs` / `shot-mpplay.mjs` | lobby4 五图（P5 修复前后对比 + 逐人就绪 + 禁用态）、mpplay 三图（准备闸两态+focus）；fits=false 0 |
| L3 | **未跑**（需部署授权） | — |

#### 1.14.5 部署状态（✅ 2026-12-09 16:3x 已写入真实地图；用户令「之后直接注入」）

**已执行**（用户 2026-12-09 授权，并改为本项目长期授权）：信号 `tetris_mp_msg` 注册
（send=1610612980 / monitor=1610612981 / server=1610612982 / clientScript=1610612983，10 个 int）；
服务端图 `_GSTS_lobby` 注入后回读 **880 节点**；客户端 **v6.74** 部署（main_1/main_2 两条脚本、
挂载 5 处、Save/Temp 同 sha）。**真机 L3 第一轮暴露运行时 bug，见 §1.14.5a（已修复并重部署）**。

#### 1.14.5a 真机第一轮实测（2026-12-09 17:0x）：大厅图 v1.1 首版运行时 bug → 已修复重注入

**现象**：PC 侧大厅「闪一下」就没了、移动端直接单机模式。日志 `2026-12-09_16-57-49_3669` 铁证：
- f22 服务端图在 **`lobby-boot` 之前**就跑了一次完整 tick（`lobby->seat`→`lobby->ready` 在同一次执行里），
  `frames` 显示该记录的 `timerName=tetris_boot`（**结算图**的定时器）却进了 tick 分支；
  `fullPairs` 读到旧值 4（上一局 8 人残留）⇒ 1 秒内从 VOTE 直接跳到 READY/PLAY。
- 根因两条：① **定时器事件是实体级派发**：同一关卡实体上还挂着结算图（`tetris_boot / seat_stamp / grace`），
  它的 timer 事件也会进大厅图；v1.1 写成 `if(boot) else{tick}` ⇒ boot 前的 3 秒窗口被别的图触发 tick。
  ② **图变量随关卡存档持久化**：上一局 8 人座的 `seatHi`/高半槽残留，`recomputePairs` 把幽灵座算成满对。
- 修复（已重编译+重注入+重部署，Save/Temp 同 sha `a7a05a03…`）：
  ① tick 分支**只认本图两个定时器名**（boot/tick），其它名字一律不处理；
  ② 每拍把未用槽（v1.1 MAX_PAIRS=1 ⇒ 槽 3..8）清零 + READY/COUNT 阶段座位不满时退回 SEAT；
  ③ 客户端加诊断锚 `lobby frame v=… st=… players=… slots=… ready=…`（f23 可读）；
  ④ 大厅动作 seat 改从 `tetris_lobby_me` 取（与大厅帧同源）；
  ⑤ PLAY 阶段钩子「接住才收大厅」，接不住显示「正在同步座位与身份…」并每帧重试，不再静默空屏。
- 修复后自检：L0 48/48、L1 96/98/99 全过、verify-graph 31/31；**待用户再次真机实测**。
- **教训**：L1 用注入帧驱动客户端，**不会执行服务端图**——服务端图的定时器/持久化语义只能在真机暴露；
  以后服务端图改动，真机第一轮先看 f22 有没有「boot 之前就有 tick/迁移」这类异常。

#### 1.14.5b 真机验收清单（修复后重测）
1. 两个客户端都要先「■ 停止 / ↻ 重新开始」，让新 Lua 与新图生效（运行中的试玩不热更）。
2. 大厅：≥2 人自动开屏 → 投票 → 选座（抢同一槽也不会再超时死循环）→ 逐人准备 → 倒计时。
3. 对局屏准备闸：两屏棋盘 + 方块已渲染、显示自己键位、「我准备好了」；全员准备才开打。
4. 对局：行动手（主机）移动/下落、旋转手（镜像）旋转/暂存/技能；两边同盘同分。
5. 结算后「再来一局/回主页」回本局大厅。
6. 判据：f22 看 `lobby-boot → lobby->seat → lobby->ready → lobby->count → lobby->play → lobby->run → lobby->settle`
   的顺序**没有倒挂**；f23 看 `lobby frame v=… slots=…` 座位是否出现在你/队友的玩家号上。
7. 若镜像不同步：看客户端 `mp mirror resync req`（seq 缺口触发 FULL 重同步）。
8. 联机同步尚未验证的风险：中继有序/延迟、10 参信号解析、镜像端 10Hz 增量观感、消行闪白镜像端未接。

#### 1.14.6 部署命令（待用户授权后执行）

**一键脚本（推荐）**：`node qxqy/deploy-mp-t14.mjs --check` 只读检查（打印将注册的信号 id 与三步计划）；
用户确认后 `node qxqy/deploy-mp-t14.mjs --yes` 自动完成「注册 tetris_mp_msg → 编译注入 880 节点图 →
verify-graph 31/31 → deploy.mjs --device 部署客户端 v6.74」（CLI 每步自动备份 .gil）。下面是手工等价命令。
```bash
cd <hostRoot>
# 1) 真实地图注册中继信号（先 inspect 取占用 id，再 +100 起分配 4 个 id）
node dist/src/cli/gsts.js assets:signals inspect --map-id 1073741834
node dist/src/cli/gsts.js assets:signals register --map-id 1073741834 --write \
  --name tetris_mp_msg \
  --param from:int --param seq:int --param kind:int --param a:int --param b:int \
  --param c:int --param d:int --param e:int --param f:int --param g:int \
  --send-id <A> --monitor-id <A+1> --server-id <A+2> --client-script-id <A+3>
# 2) 编译 + 注入服务端图
node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts
# 3) 部署客户端（v6.74；脚本数 +3：core_mp/scr_mp/view_mpplay）
node workspace/tetris/qxqy/deploy.mjs --device --map 1073741834 --uid 110170759
```

---

### 1.15 2026-12-09 17:1x 真机第一轮打回 → 已修复重注入，等重测（新会话从这里开始）

#### 1.15.1 当前断点（一句话）
v6.74 客户端 + 大厅图 v1.1 **都已部署真实地图**；首轮真机暴露的「PC 闪一下 / 移动端单机」已定位为**服务端图运行时 bug**并修复、
重新注入（回读 **907 节点**）、客户端重新部署（Save/Temp 同 sha）。**下一件事 = 等用户重测，然后读最新 .gia 日志判断**。

#### 1.15.2 根因与修复（细节见 docs/retro-20261209-mp-t14-server-graph-gap.md）
- 根因 A：**定时器事件按实体广播**。同实体上结算图（`tetris_boot/seat_stamp/grace`）的 timer 事件也会进大厅图；
  首版 `if(boot) else{tick}` ⇒ boot 前 3 秒被别的图触发 tick。
- 根因 B：**图变量跨会话持久化**。上一局 8 人残留的座位把 `fullPairs` 算成 4 ⇒ 1 秒内 VOTE→SEAT→READY。
- 修复：tick 只认本图 timerName；未用槽（3–8）每拍清零；READY/COUNT 座位不满退回 SEAT；
  客户端 f23 加 `lobby frame v=… st=… players=… slots=… ready=…`；大厅动作 seat 改读 `tetris_lobby_me`；
  阶段钩子接住才收大厅，接不住显示「正在同步座位与身份…」。
- 证据：日志 `Beyond_Debug_Log/2026-12-09_16-57-49_3669_110170759.gia`，f22 `rec230` 的 frames 里 timerName=tetris_boot
  却执行 tick、fullPairs=4。

#### 1.15.3 验收纪律 v3（用户追问「为什么你模拟跑也发现不了」后的修正）
- 流程类交付 = **四层证据**：①规则模型仿真（只能标“模型层”，如 mp_flow_sim）②L1 客户端接线 ③**真图启动/首拍 trace** ④真机全流程。
- **新增硬门禁**：任何服务端图注入 / 客户端 deploy 之后，**自己先读最新 .gia 的 f22 前 30 秒**核对：
  ① boot 之前没有 lobby-tick / 阶段迁移；② boot 之后 tick≈1Hz、阶段顺序单调；
  ③ 没有成片 `lobby-action-nobody`；不满足不许报“完成”。
- **仿真器定位降级**：它测的是 `tests-lua/mp_server_model.lua` 白盒模型，**不执行真图**；模型与真图等价性从未被验证。
- 默认假设：图变量会持久化（启动必清 + 每拍校验）；timer 事件按实体广播（只处理精确匹配的 timerName）。

#### 1.15.4 新会话第一件事：读日志（不用等用户描述）
- 日志目录：`C:/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Debug_Log/`（取最新 .gia）。
- 读法：`node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log.py <log> text`（f22 服务端 print）
  与 `... <log> lua`（f23 客户端 print）；帧级用 `... frames --graph 1073741827`。
- 先查：`lobby-boot` 之前是否有 `lobby->`；`lobby frame v=… slots=…` 是否出现双方玩家号；
  是否有 `mp gate 角色未解析`、`mp host start/mirror start`、`lobby->run/settle`。

#### 1.15.5 若重测仍异常，优先怀疑清单
1. 大厅 flow 又跳阶段 ⇒ 看 f22 `lobby-seats-lost->seat` / `lobby->autofill` 与 slots 残留；
2. 大厅正常但进对局屏黑屏 ⇒ 看 f23 `mp gate: 角色未解析 me= sl...`（座位表与自报号不一致）；
3. 对局两端不同步 ⇒ 看 `mp mirror resync req` 是否周期性出现（seq 缺口）；中继信号有序/延迟首次真机验证；
4. 结算回不去 ⇒ `lobby->vote-rematch` 是否出现（AGAIN/BACK）。

#### 1.15.6 已知未做（不影响本轮重测）
PvP 与 4 人同盘多块（服务端 MAX_PAIRS=1，第 3 人起观战）；镜像端消行闪白；ACK 重推/房主判定/掉线腾槽。

#### 1.15.7 2026-12-09 20:3x 真机第二轮：大厅仍跳票 → 根因是 **DSL helper/循环回调里的 if 被静默吞掉**（已修 + 重注入）

- **真机现象（用户打回）**：PC 端大厅一出现就是「即将开始 / 第 4 步 / 4」，投票环节没出现；移动端还在加载就已经进 COUNT。
- **f22 铁证**（日志 `2026-12-09_20-32-09_3675`）：定时器门禁**已生效**——boot@4s 正常、tick 从 5s 起 1Hz、其他图 timer（`tetris_boot`）不再触发 tick（rec228 两个 Equal 都 false，无副作用）。但**第一拍 tick@5s** 就 `coopVotes=1 → votedCount=1 → voters=1 → allVoted=true → lobby->seat`，SEAT 同拍 `fullPairs=4`（seatLo 实际 0）→ `->ready`，然后 `->count@6s / ->play@8s / ->run@9s`，4→9 秒走完整个大厅。
- **f21 frames 铁证**：recomputePairs 的 8 个 if 体、投票重算的 if 体**无条件依次执行**，条件节点一个都不在图里 ⇒ 判定恒真。
- **根因（通用 DSL 缺口）**：TS→GS 只对 gstsServer* 函数体 / 事件 handler 体 / `f.doubleBranch|fork` 的箭头参数做语句级 if 转换；**普通 helper 函数、`f.listIterationLoop` 等回调体里的 plain `if` 不转换**。而 gs_to_ir 是**执行 gs 代码建图**，plain if 的条件是 IR 句柄对象（恒 truthy）⇒ 只物化 then 分支。IR 计数铁证：source 73 if → gs.ts 21 plain if + 52 doubleBranch → IR 恰好 52 个 double_branch（plain if 贡献 0）。
- **修复**：21 个 plain if 全部改写为显式 `f.doubleBranch(cond, onTrue, onFalse)`；动作身份解析从 helper 内联回 handler（helper 分支的 join 会得到多条同出口入边）；`recomputePairs` 的动作处理器调用点从 7 处收敛为末尾 1 处（否则每调用点展开一份 8 分支 → 图 1700 节点，逼近 2000 上限）。
- **防回归**：verify-graph 新增 5 条断言（fullPairs/coopVotes/pvpVotes/readyMask/readyCount 的每个 increment 必须有 branch 门控；voteMap 读点 ≥2）→ **36/36**；`ir_lint_dangling_exec` 误报修正（branchAncestors 把分支自身计入祖先，嵌套 if 的 join 不再误报）+ 新增场景 8 测试（8/8）。
- **节点预算**：IR **1065 节点 / 95 double_branch**（部署前 907）；真机回读 `_GSTS_lobby nodes=1065`。
- **客户端**：modeNote `forcedCoop` 改为**只在「对抗票多数但人数<4 被强制改判」时显示**（合作票合法胜出显示「多数决 · 合作」）；BUILD_TAG → **v6.75**；L0 48/48。
- **部署**：graph 注入 84ms + 客户端 deploy；Save/Temp 同 sha `7d3c8aef…`→先 graph 注入后客户端 deploy 双址同 sha `078a879a…`；挂载 5 处；客户端戳 v6.75。
- **未做/待裁**：① 用户口径「两个人也可以合作和对抗」与设计文档 Q2（对抗最少 4 人 2v2、不支持 1v1）冲突 ⇒ 2 人 1v1 需要改 scr_mp/view（每人自己的盘与全部操作），**待用户确认口径后再做**；② `npm run build` 被未跟踪目录 `examples/tetris-production/`（12-02 遗留）挡红，dist 未重建（lint 修复已进 src + tsx 测试通过，下次 clean build 生效）。


- **2026-12-09 21:4x 编译器层已封口（子代理 dsl-if-gap）**：TS→GS 新增 Stage 1 残留分支守卫 `unconverted_branch_guard.ts`——条件依赖 DSL 句柄的 plain if 直接编译失败（`[error] GSTS-DSL-PLAIN-IF-SWALLOWED`，带 文件:行:列 / 所在函数 / 修法；逃生口 `// @gsts:allow-plain-if`）；手写 `f.listIterationLoop` 回调体现在做语句级转换（自动 if→doubleBranch）。回归证据：旧版 graph.ts 编译报 **13 处**（recomputePairs 8 / toggleReadyBit 2 / resolveWho 3，另 8 处循环回调被自动转换，21 = 13+8 对上事故账）；现役 tetris-lobby 编译 0 error、verify-graph 43/43、gsts.test.config 187 文件 0 误报。
#### 1.15.8 2026-12-10 凌晨 第二轮真机复测（用户录屏双端）→ **不合格**，逐帧问题清单已落 `docs/HANDOFF-20261210-mp-playtest-fails.md`

- 用户口径（主流程严格定义）：**完整玩完一关 + 正常回主页 + 全程无卡点/无 bug**；且要补动画/特效/音效/玩法等质量层。
- 现场：客户端 v6.76 / 服务端图 v1.2（1289 节点）；PC 录屏 3:51 + 移动端录屏 4:06（桌面），PC 日志 `2026-12-10_00-44-43_3701`（f22 服务端全链 + f23 客户端）。
- 逐帧（2s 抽帧 31 张拼板）+ f22/f23 + 代码三面对拍，共 **26 条问题（P01–P26）**，已按"现象/证据时间戳/日志行/代码指针/假设/验收判据"写进新交接文档并附 12 张证据图（`docs/shots/t2-mp/bugs-20261210/`）。
- 最阻断的 7 条：**P01 准备闸期间游戏已在跑（PC 闸期得分 0→214）**；P02 RUN 重置把进度清掉；**P03 移动端镜像 60s 不更新**；**P04 未入座被判「观战席·只能看不能操作」**（SEAT 靠 30s 自动补齐）；**P06 局中「回主页」掉单机标题**（设计 §14.5 要求回大厅）；P07 退出不通知服务端、另一端永久冻结；**P10 移动端两套控制簇 + 旋转手越权**。
- 下一会话：先读 `docs/HANDOFF-20261210-mp-playtest-fails.md`（§1 严格判据 / §3 26 条清单 / §5 修复顺序），按 §5 顺序修；修复必须双端真机复测并**自己先逐帧看两段录屏**再报。
- 抽帧工具新增 `workspace/tetris/qxqy/video-sheet.py`；ffmpeg 已装 `C:/Users/Administrator/.dsh/tools/ffmpeg/bin/ffmpeg.exe`。

---

## 2 状态快照（机器可读）

```json
{
  "stage": "地图 1073741834 已写回 A/B/C，原结算图不变，现役结构回读通过；真机行为待验收",
  "round": "2026-12-15 v14 四图版写回",
  "goal": "单房单场、最多 8 名参赛者；合作最多四组，对抗 1v1–4v4",
  "current_scope": {
    "coop": "合作分工、技能共享规则见 v14；自动客户端覆盖六人及八人合作序列，真机未验证",
    "pvp": "自动客户端覆盖 3v3 和 4v4 控制器流程；真实游戏多人行为待验",
    "capacity": "v14-entry 使用八客户端，四个自动状态阶段；第一阶段六名参赛/两位观战，其后六人合作、八人合作、4v4。测试桥接不执行生产服务端图",
    "identity": "当前修复保证单机预约不抢本局；检查 partMask & soloMask 互斥，观战转参赛清 specMask",
    "server_graph": "A 856 roots / 13 vars / 429 flow / 1115 data；B 440 / 23 / 167 / 451；C 510 / 3 / 229 / 628；结算 124 / 1 / 89 / 89；关卡新增 42 int"
  },
  "artifacts": {
    "design_doc": "docs/multiplayer-rules-v1.md v14 + docs/room-v14-20261214.md",
    "capacity": "docs/multiplayer-capacity-20261214.md",
    "handoff": "docs/HANDOFF-multiplayer-20261205.md 顶部 v14 当前交付",
    "retrospective": "docs/retro-v14-20261214.md",
    "server_graph": "server-v14/src/{graph,run,tick}.ts；部署和回读见 server-v14/INJECT.md"
  },
  "evidence": {
    "l0_headless": "67/67 PASS",
    "room_v14_model": "790/790 PASS",
    "server_model": "85/85 PASS",
    "server_graph_verify": "173/173 PASS；生产 IR 回放 6/6",
    "auto_client_sequence": "隔离同源码副本单机 13 图、八客户端 17 图；四轮状态序列、每位非主机参赛者发送 kind 30；不执行生产图",
    "map_readback": "A/B/C 的 825 执行边与 2194 数据边一致；四图挂载与脚本回读通过；Save/Temp sha256 26285754b6e3b2db8f2b6070f893e0d37147a8934f16dcc25042d68e52be9aeb",
    "backup": ".scratch/split3054/live-backup-2026-12-15T08-21-40-220Z/；75 个外置文件哈希与原树一致",
    "latest_device_log": "3737 / v6.88；SHA256 2df8dc87a45518c039bc3c1a7d96e13abdfe649d9c4effb516043b6666acf7e0；不能验证 v6.89 或 03c71a37",
    "new_build_device_behavior": false
  },
  "next": [
    "新日志：核对 f22 首 30 秒 boot/tick/阶段迁移与 f23 客户端版本",
    "真机复现预约单机、本局先开和下一轮加入；核对 ACTIVITY=0 先于同 matchId JOIN",
    "真机双端及八人多轮操作、教学成就、标记/消息与结算",
    "重载四图版后核对最大展开数；首次编辑器保存后回读新图和变量是否保留"
  ],
  "open": [
    "部署回读时尚无四图版新日志与真实玩法证据",
    "旧大厅实测 3054 超限，新版最大根数 856 不等于游戏内展开数"
  ],
  "blockers": []
}
```


## 3 决策记录（用户定版，**不可擅自改**）

> ⚠ **历史记录（2026-12-05~09）**：本表与 §3.1/§3.2 为当时定版，其中「1–4 对 / 队伍人数必须偶数 / 没有中途加入 / 技能跟方块 / R6 草案未实现」等已被后续用户裁决覆盖；当前规则只看 `docs/multiplayer-rules-v1.md` v14 与本文顶部/§2。带日期的 §3.3 等按历史保留。

| 维度 | 定版 |
|---|---|
| 地图/人数 | 超限模式，**1–8 人** |
| 屏幕 | **永远只有两块屏幕**：AI 一块（1 棋盘、10 列、固定难度）；玩家一块。PvP = 两队各一块 |
| 玩家屏宽度 | 列数随对数增长：`10 + 2×(对数−1)` → 10/12/14/16；两屏按列数比例分物理宽度，放不下整体缩放；手机格变小可接受 |
| 合作模式 | 玩家侧（1–4 对）vs AI；AI **固定难度，本版不动** |
| PvP | 两队各一块盘；**队伍人数必须偶数**；奇数时玩家自行决定谁观战；**允许多人观战**；合作模式也允许观战 |
| 中途加入 | **不存在**；只有玩家突然离线 |
| 每对分工 | **旋转手：旋转 + 技能 + 收纳（Hold）**；**行动手：移动 + 下落/锁定（软降/硬降）** |
| 同盘多块 | 一块盘最多 4 个活动块（每对一个）；块与块**空中也碰撞**；可垫脚、可托住、会被队友挡 |
| 顶死 | 出生位被堆叠占 → 整盘 over（全队输）；被队友活动块占 → 该对等待 |
| 结算 | 多人一起结算；单机客户端 60s 自动结算 + 服务端 55s 盖胜利章两条逻辑在多人**必须关掉**，改服务端统一结算 |
| 单人版 | 保留现版本（含 AI 代打技能）；1 人时加载单机版 |

### 3.1 小草神技能（多人版）定稿

- 跟着**方块**走：每对独立充能、独立技能；两个方块 = 两套技能。
- 充能：满 40；沿用单机表（每行 12、多消每多一行 10、四消追加 12、落块 +1）；**只有该方块自己触发的消行**才给它加充能。
- 释放：立刻删除**最底部 2 个有内容的行**，上方内容与活动块整体下移；只清行，**不计分/不送垃圾/不回充能**；没有可删的行也**照常消耗充能**。
- 持续：单机成长表（Lv1–2 ≈10s、Lv3–4 ≈15s、Lv5+ ≈20s，每级 +0.04s；**18 秒是冷却不是持续时间**）；等级取两名操作手**较低者**。
- 期间：本对两人**都获得全控权**（旋转/移动/软降/硬降/收纳）+ 本块消行送垃圾 **+1**。
- 触发者：旋转手；全控期间两人都能全操作；掉线后接管者含技能，充能保留、计时继续。
- 单人版保留原「AI 代打」；多人版独立技能表。

### 3.2 规则要点（原型已验证）

R1 块间空中碰撞；R2 被队友支撑时不能锁定（悬停等待）；R3 消行整行全宽、记触发者、其它活动块按下方消行数下移；R4 顶死区分堆叠/队友；R5 每对固定出生槽；R6 垃圾行草案（未实现）；R7 v1 每对独立袋。详见设计文档 §2–§4。

### 3.3 2026-12-07 用户裁决（第二轮 · 四张卡交卷后）

| # | 问题（Lead 提） | 用户裁决 | 落地动作 |
|---|---|---|---|
| 1 | 结算 A 四行排行榜 vs B 胜方大字 二选一 | **风格要一致 + 灵动可爱简洁**（不选风格，选口径） | 两版式都留，但统一到现网奶油卡/描金/墨字语汇：B 大字 50→**44 号**（= 单机结算标题字号）统一描金；胶囊由满色块改**奶油淡底 + 对色墨字** |
| 2 | view_pair 17 条状态文案是否搬进 `config.COPY.mp` | **A = 搬（单一来源）**（首答被截断，2026-12-07 补答） | 17 条已写进 `config.COPY.mp.pair`；模块零改动即切换（`M.COPY_KEY` 点路径）；新增测试 ③-5b 逐条断言"config 里 17 条键全覆盖"，少一条就报红 |
| 3 | 名字牌放左侧空带（盘下只有 110px） | **接受** | 保持现状，不再改版面 |
| 4 | 顶死那一行的红框保不保留 | **不需要红框**（为了结算页整体灵动可爱简洁） | pvp 行内**删掉队伍色描边**（红队描边在浅底上读作警报）；顶死**红字保留**；栏里新增 R3/R4/R5 三条守卫断言，红**形状**只允许出现在队伍标识/对色条/模式色强调条上 |
| 5 | 多人结算页要不要操作带（再来一局 / 回主页） | **要**（原话「自然是要的。不然会收到一堆差评」） | 本轮没画（写域外）⇒ 列为**下一会话第一件事**，见 §4.2 任务卡 |

验证：`node qxqy/run-l0.mjs` **43/43**；`view_settle_mp_test` **74 断言**（+5 条守 1/4）；三张图重出，`fits=false` 全 0。

---

## 4 任务卡（下一会话按序）

**T0 · 用户过目 v4 设计文档**（Lead）✅ 2026-12-06 完成
- 给用户列「§2 分工 / §4 技能 / §5.2 技能图标 / §10 待定」四节，逐条收结论；改动写回文档，**不要*只改聊天**。
- acceptance：§10 每项有结论（定/暂缓），文档 v5 落盘。

**T1 · 本地渲染原型（1 盘 2 活动块）**（Lead/渲染）✅ 2026-12-06 完成
- 把 `.scratch/mp-proto/duo.lua` 的规则接进一个可出图的本地场景（模拟器），验证：两块互撞、垫脚石、被托住不能锁、消行下移、技能清 2 行的观感。
- acceptance：模拟器出图 ≥4 张（互撞/垫脚石/清行/技能图标），人眼看过；不改 `lua/main.lua` 主链路（先做独立场景）。

**T2 · 多技能图标 + 名字牌密度图**（Lead/UI）✅ 2026-12-07 收口（T7 卡：view_pair + pair-names/spectator 两张图；名字牌放左侧空带，用户已接受）
- 4 个技能图标（26–30 逻辑像素、对色+编号、充能环）+ 4 个名字牌同屏出图；手机尺寸也要看。
- acceptance：不溢出、字不裁、图标能看出属于哪块；图落 `docs/`。

**T3 · 联机最小闭环（2 人 1 对 vs AI）**（Lead/网络）
- 客户端 A/B + 服务端图：指令流、host（行动手）、旋转手输入转发、掉线接管、双方同盘。
- acceptance：两端盘面一致；旋转手延迟实测数据；掉线接管可复现；日志证据。

**T4 · 平台能力实验**（Lead/平台）
- 信号有序/丢失/抖动；8 人房间服务端图负载；多人试玩流程（必须真人）。
- acceptance：数据落 `docs/`，结论写进设计文档 §8。

依赖：T1 独立；T2 依赖 T1；T3 依赖 T1 + T4 的信号实验；T4 可与 T1 并行。

### 4.1 T5–T8：四张工作流卡（2026-12-07 全部完成，用户令「四条工作流全部开工」）

| 卡 | 产物 | 断言 | 状态 |
|---|---|---|---|
| T5 表现层特效 | `view_fx.lua` + `docs/shots/t2-mp/fx-*.png`(3) | 56 | ✅ 提交 b978ebce |
| T6 服务端数据契约 | `core_seatwire.lua` + `docs/multiplayer-server-data.md` | 35 | ✅ 提交 85c9cd00 |
| T7 对单元/名字牌/观战 | `view_pair.lua` + `pair-names/spectator.png` | 80 | ✅ 提交 70ca2d09 + 文案迁移 |
| T8 多人结算双版式 | `view_settle.settleMP` + `settle-*.png`(3) | 74 | ✅ 提交 1be8a333 + 后续风格修订 |

**两个裁决都已收口**：① 文案走 `config.COPY.mp` 单一来源（用户答 A，已落地）；② 结算操作带**要**（见 §4.2）。

### 4.2 多人结算页操作带（用户 2026-12-07 明确要）✅ 2026-12-07 完成（提交 5584da90）

> 用户原话：「自然是要的。不然会收到一堆差评。」——真机打到结算没地方点 = 卡死。
> 落地：`S.settleMP` ⑤ 操作带（两颗胶囊 + 卡底 8px 净距 + touch 层热区 ≥ 视觉 +12），
> 文案 `config.COPY.mp.settle` 3 键契约，测试 74→93 断言，settle a/b/c 三图重出。以下为当时的做法（留档）。

**做法（不要重新设计，复用已验证的两处）**
1. 几何/层序直接借 `S.settle` 的选项带逻辑（`view_settle.lua` 头注释的 C1/C2/C3 三条结构约束）：
   选项带整体落在**卡底之下**（净距 ≥ `M.ROW_GAP`=8），y 由卡矩形反解，热区在 `touch` 层。
2. 数据源换成多人：`opts.onRestart` / `opts.onHome`（多人没有"结算明细"，第三颗不做）。
3. 文案仍走单一来源：标签进 `config.COPY.mp.settle`（新增段，同理加 `view_settle` 的键名契约 + 覆盖断言 ③-5b 同款）。
4. 判据（缺一不可）：
   - `V.lint` 0 issue（框高/超宽/重名/层序）；
   - 选项带与卡**零重叠**（`V.overlap == 0`，这是单机结算当年真机踩过的 12px）；
   - 两条热区在 `touch` 层且尺寸 ≥ 视觉 +12（单机 `M.HITPAD`）；
   - 出图：`settle-a-rank` 与 `settle-b-winner` 各重出一张（操作带在两版式下都不能压卡）。
5. 预估：半张卡的工作量（几何全现成，只搬 + 接回调）。

**之后**才是接线：`view_fx` 走 `R.spawn/despawn`、大厅消费 `core_seatwire.decode`、服务端按 `docs/multiplayer-server-data.md` §7 落图 → 真机 L3。

### 4.3 下一会话任务卡（2026-12-07 第五波之后，按序）

**D1 已裁决（2026-12-07）**：方块标签「仅文字 + 放在自己方块上方」；**两块上下紧贴时落在队友块上 = 接受**（用户选 A），
不另做左缘对齐 / 盘外侧 / 静止后显示。

**T12 · 真机验收大厅图** ✅ 2026-12-07 19:54 通过（单客户端）
- 证据：`2026-12-07_19-54-22_3645_110170759.gia`（905 KB / 66 s）——`_GSTS_lobby` 136 条记录；
  `lobby-boot` rec217@3s；`lobby-tick` **65 次覆盖 3–63 s**（≈1.08 Hz，无丢拍）；
  `lobby->vote-timeout` → `lobby->seat` 实际推进（阶段机在工作）。
- ⚠ 纠正：**服务端图 print 走 .gia f22**（f23 是客户端 Lua）——原判据写反。
- **待补：多人（两个客户端）**——本机只能取 PC 端日志（千星限制），服务端图 print 只在**主机**日志里；
  客机只能靠画面/口述，验收按「主机日志 + 客机画面」两条证据写，不要假装有全客户端日志。

**T10 · 客户端大厅接线** ✅ 2026-12-07 完成（第六波，见 §1.7）→ ✅ **2026-12-08 真机验收通过（见 §1.9；T10b 补了变量声明）**
- `scr_lobby.lua` + `main.lua` 接线：读 3 个 int → `sameFrame` → `decode` → `view_lobby.model/screen`；动作发
  `tetris_lobby_action`（kind/arg/seat）；PLAY 切对局屏。
- 验收：L0 `scr_lobby_test` **41 断言**；L1 `96-lobby-vote-to-play` **11/11**（VOTE→SEAT→READY→COUNT→PLAY）；L2 四张接线图。
- 边界：PLAY 起的是**本地占位对局**（真联机在 T11/T3）；回主页在 ≥2 人时由自动开屏回到大厅。
- 待真机：多人两客户端实测（只能取主机日志）。

**T10b · 通道诊断 → 让大厅真机弹出来** ✅ 2026-12-08 完成（见 §1.9）
- 诊断：推送可用（97 条/96 s，与 lobby-tick 1:1）；三个变量读 nil 的唯一原因是**没声明**。
- 修复：真实地图补 10 处声明（模板 + 9 个玩家实体，count 10→50），客户端**零改动**。
- 验收：双人局 `lobby open stage=1 players=2`@5 s、ACK×3、`lobby->seat`@18 s、0 rejected / 0 close。
- 结论修订：v6.42「PlayerSelf 读 nil」作废；**推送负载改动不做**（变量通道已够用）。

**T10c · 大厅交互层（点击 + 三态 + 选中态 + 随机分配）** ✅ 2026-12-08 代码落地（提交 08d1f680，见 §1.10）——**真机 L3 待用户确认部署**
- 现状（2026-12-08 真机确认）：屏能弹、状态能更新，但**整层交互没做**——
  `view_lobby` 只出颜色/文字（零 hit 控件）；`main.lua` 只把大厅接进键盘/手柄动作分发
  （`FN.LOBBY.S.onAction`，main.lua:7004 附近）；`scr_lobby` 的 `sel` **没传给 view** ⇒ PC 按 ←→ 屏幕无高亮；
  浮层期间 `UI4.padVisible(false)` 隐藏 pad ⇒ **手机上既无键盘、无 pad、无热区 = 卡死**。
- 设计口径：`docs/multiplayer-rules-v1.md` §14.1 全是「**点**」：点模式卡投票 / 点空格认领 / 点准备 /
  底部「随机分配」兜底（当前屏上也没画随机按钮）。
- 交付范围：
  1. `view_lobby`：每屏给可交互项出 `hit` 节点（VOTE 两张卡 / SEAT 8 槽 + 随机分配 + 观战席 / READY 每对准备键）；
     `screen()` 增加 `focus`/`press` 入参；三态配色复用 `config.NUM.UI_KIT`（btnBg/btnHover/btnPress/PRESS_DY=4）；
     选中态用**对色描边**（不新增红线，§14.6 已有颜色红线）。
  2. `main.lua`：大厅打开时注册热区（照标题屏 `menuZone + PT.onCursor + MS.hoverCard/pressCard/select`，
     或结算屏 `bindHover + UI4.regAdd` 的既有模式），关闭时注销；点击 → 直调 `S.vote/claim/ready`；
     随机分配 → 挑一个空槽发 claim。
  3. 测试：L0 断言（每屏 hit 与可视元素一一对应、热区不越卡、三态颜色两两不同、选中框唯一）；
     L2 三态出图；L1 一条点击用例（模拟器 cursor 事件）。
- acceptance：**PC 鼠标 + 移动端手指**都能走完 VOTE→SEAT→READY→PLAY；三态在图上可辨；L0 全绿。
- 风险：`view_lobby` 是四屏共用卡，加 hit 节点别破坏既有 98 断言（重叠判据要把 hit 标成 container 或排除）。
- 收尾顺带：地图 v6.70 仍带两条诊断 print（仓库 v6.71 已删），部署 T10c 时一并覆盖。

**T11 · 对局屏接线（view_fx + core_fx_run + view_pair）**（依赖 T10）
- 触发处 `FXR.add`、主循环 `FXR.update(dt)`；`view_pair` 盘下面板 + `pieceTagAbove` 接进去；
- ⚠ `view_fx.aura` 底光是 plate 层，`R.spawn` 运行期追加会落在 HUD 之上 ⇒ 底光并入整屏 apply（已知限制）。
- acceptance：L0 全绿 + L2 三帧图（含特效）+ 430 实例预算实测。

**T13 · 服务端图 v1 缺口**（可与 T10 并行；不阻塞演示）
- ACK 重推 / 服务端一人一槽守卫 / 房主判定（O3：建议最早进场者）/ 掉线腾槽。
- **用户 2026-12-08 增补**：VOTE 窗口 `T_VOTE` 15 s → **20 s**；晚于 20 s 才加载进来的设备**不参与本局投票**
  （进局时已过 VOTE，只能选座/观战）；`allVoted` 的判据要从「每拍动态人数」改成开局定一次投票人集合。
  改图时同步改 `config.COPY.lobby.vote.hint` 的「15 秒」文案（**图与文案必须同轮改**，否则屏上倒计时自相矛盾）。
- 方法照 `docs/multiplayer-server-graph.md` §8 的沙箱副本法改，验收 `verify-graph`（改断言时同步加）。

**依赖**：T12 → T10 → T11；T13 独立。

---

## 5 契约与写域

> 本节为历史契约记录；注入/部署授权已由 2026-12-09 长期授权更新（见 §0 与 AGENTS §3）。

- **设计真源**：`docs/multiplayer-rules-v1.md`（改规则先改这里，再改原型/代码）。
- **原型写域**：`.scratch/mp-proto/`（纯逻辑，无引擎）。
- **游戏代码暂不动**：`lua/`（尤其 `lua/main.lua`，200-local 硬限 + 单文件共享面）；接渲染时先读 `docs/ARCH.md` 的模块契约（只有 `platform.lua` 碰 `game.*`；`core_*` 零引擎）。
- **地图/注入（历史口径，2026-12-05）**：当时任何写地图、注入、部署都必须用户明确确认，本轮全程未动。2026-12-09 起本项目常规注入/部署已有长期授权「之后直接注入」（见 §0 与 AGENTS §3）；改 mapId/删档/重置存档等仍须确认。
- **提交**：精确暂存本次相关文件（本仓库工作树有大量既有未跟踪 scratch，不要 `git add -A`）。

---

## 6 未决问题（按优先级）

> ⚠ **历史清单（2026-12-07 时点）**：部分已收口；当前未决问题见 §2 `open` 与容量边界文档，不要把本节旧项当当前阻塞。

> 旧 5 条已在设计 v5/v7 收口（见设计文档 §10）；本节只留**当前真正挡住下一步**的。

1. ✅ 已收口（2026-12-07）：文案走 **config.COPY.mp 单一来源**（用户答 A）——17 条已搬，
   测试 ③-5b 断言 config 全覆盖，改文案只改 `config.lua` 一处。
2. ✅ 已收口（2026-12-07）：操作带已做（§4.2）。
6. **大厅图 v1 三处偏差要裁决**（`docs/multiplayer-server-graph.md` §7）：逻辑玩家号=引擎序号 / 不写
   `tetris_assign` / 随机座位由客户端挑槽。前两条影响"真机能不能读到自己那份"，T9 后要真机确认。
7. **服务端图 v1 缺口**（同文 §7）：ACK 重推 / 一人一槽守卫 / 房主判定 / 掉线腾槽——哪个进 v1.1 由用户定。
8. **aura 底光层序**：`view_fx.aura` 的 plate 底光经 `R.spawn` 会落在 HUD 之上（运行期追加按创建序），
   接线时必须并入整屏 apply，否则观感偏绿；是否改 `view_fx` 由接线轮决定。
3. **宽度公式 +2/对是否够 / 每格最小可读像素**：本轮量到 12 列盘 PITCH=34、CELL=31（1600×900）；
   手机画布尚未出图，待真机可读性确认（设计 §10 暂缓 A）。
4. **每对独立袋 vs 共享袋**（PvP 公平性）：v1 定独立袋；共享袋要全局同步 RNG，届时再评。
5. **联机未验证项**：信号有序性 / 8 人广播负载 / 旋转手双跳延迟 / 服务端取玩家序号
   （设计 §8 五条，全在 T3/T4 阶段验）。

> 旧 5 条（锁定含软降 / 双掉线 / 垃圾行交互 / 重连 / 技能图标位置）已在设计 v5–v7 收口，不再列。

6. ✅ 已裁决（2026-12-07）：方块标签与队友块相撞 —— 用户选 **接受**（D1=A），标签落在队友块上不改。
7. **编辑器覆盖风险**：真实地图已由 CLI 写入并注入，但编辑器内存不知道；进编辑器**先重新加载地图**再保存，
   否则会把 _GSTS_lobby 的注入覆盖掉。
8. **多人取证边界**：千星只能取本机 PC 日志，别的客户端日志拿不到；服务端图 print 只在主机日志里
   ⇒ 多人验收写成「主机日志 + 客机画面/口述」两条证据，不假装有全客户端日志。

---

## 7 环境与命令

```bash
# 规则原型（唯一已验证入口）
cd <hostRoot>/workspace/tetris
E:/tools/lua53/lua53.exe .scratch/mp-proto/test_duo.lua     # 期望 RESULT pass=44 fail=0

# 模拟器/构建（上一轮 handoff 口径，仍可用）
export QXQY_SIMULATOR='<simRoot>'
node qxqy/build.mjs            # 重建 tetris.save.json（模拟器/runner 读它）
node qxqy/runner.mjs <用例>     # 模拟器用例
node qxqy/shot-style.mjs <style> st   # 出图

# 真机部署（2026-12-09 起本项目常规部署已长期授权；仍须备份+回读+如实报告）
GSTS_LOCALLOW_DIR='C:/Users/Administrator/AppData/LocalLow/miHoYo/原神' \
  node qxqy/deploy.mjs --device --map 1073741834 --uid 110170759
```

- Lua 解释器：`E:/tools/lua53/lua53.exe`（不在 PATH，必须写全路径）。
- 仓库根：`<hostRoot>/workspace/tetris`。
- 旧坑（上一轮 handoff 仍有效）：模拟器读 `tetris.save.json` 内嵌 Lua，改 `lua/` 后必须 build；deploy 只更新 discover 到的活跃脚本（可能 `main_2`，`main_1` 要手动再 update）；CLI 与 deploy 的 `GSTS_LOCALLOW_DIR` 口径不同（CLI 到 LocalLow，deploy 到 LocalLow/miHoYo/原神）。

---

## 8 风险与坑

- **模拟器验证不了真实网络**：多客户端只切一个视角、无真实网络；同步/延迟必须真人多人试玩（官方多人试玩不支持假人）。
- **客户端拿不到玩家身份**：没有玩家列表/人数/昵称/本地玩家 API；座位/名册只能服务端定向推送；真机 PlayerSelf 读变量为 nil。
- **没有「玩家离开」事件**：roster/掉线只能轮询 + 心跳。
- **信号顺序/可靠性未知**：是 T4 第一优先；不成立就得加序号缓冲或退回状态快照。
- **同盘多块是引擎改造**：现核心是「一局一个活动块」，要扩成「一盘多个活动块」（碰撞/锁定/重力/出块/消行/顶死全按对扩展），工作量大，先原型后接。
- **技能/输入路由**：全控、接管、技能归属都要过输入路由；别在 main.lua 里散写。
- **用户的工作方式**：先设计评审、后写代码；文档要能过目；「按你推荐来」= 采纳建议、不用再问。

---

## 9 证据清单

- 设计文档 v4：四轮用户纠偏后的定稿（方向：两屏 + 同盘多块 + 双人分工；技能：全控+清2行+独立充能+成长持续）。
- 规则原型 44/44：独立下落、空中互撞、垫脚石不能锁、队友锁后可锁、消行下移、12 列全宽、顶死、出生槽、等待出块、每方块独立充能（2 消=23）、39 点不能放、释放清最底 2 行、两方块技能独立、成长时长（Lv1/2/3/5）、空盘放技能仍耗充能、等级取较低。
- 本轮**未执行**：地图注入、真机部署、git 之外的任何破坏性操作。

---

## 10 交接自检

- [x] 新会话读完 §1/§2 能复述阶段/目标/下一步。
- [x] 命令可执行（Lua 全路径 + 期望输出）。
- [x] 决策/未决/写域/风险齐全。
- [x] 设计真源与原型路径明确。
- [x] 用户过目 v4（T0，2026-12-06 完成，结论落设计文档 v5）。
