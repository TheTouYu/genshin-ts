## 5. 节点图逻辑

- 读图：`gil-node-graph-reading`（从关卡全景到单节点数据源的追踪 + explain 词汇表）。
- 改图：`gil-node-graph-editing`（快照备份→候选→回读→写回，fail closed 不猜字节）。
- 事件挂载：`docs/game-engine-knowledge/graph-mounting.md`（实体挂载节点图、事件→节点入口）。
- **引擎规则速查（先查再问）**：`engine-rules.md`——坐标系（Y 垂直上、XZ 地面）、运动器 6 类全表与选择准则（无椭圆类，轨迹用分段直线）、关键事件 payload（含 whenEntityIsCreated / whenBasicMotionDeviceStops / whenTimerIsTriggered）、关卡实体（g.stage）、动态创建（createPrefab 无 GUID）、定时器同步推进、输入锁模式。设计/实现前先翻它，避免向用户重复问已沉淀的规则。
- **组件前置依赖**：运动类节点（如旋转运动器）要求目标实体带**基础运动器组件（basicMotion）**，否则节点执行时报错（P4 最小实验真实踩坑：用户手动补组件后日志恢复正常；基础元件模板自带 preset=default）。**basicMotion 组件配置入口见阶段 2「组件配置（components）」**——重建元件时 structure JSON 漏配 components 会导致实体继承时组件丢失（足球实证）。

### 节点编写与二次核验（判据在此，完整清单见 `node-graph-playbook.md`）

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
- 能力边界与编写步骤见 `composite-authoring.md`；通用型复合（比较/数学扩展）是跨项目资产。
- **使用层总纲见 `docs/game-engine-knowledge/composite-usage-guide.md`**（何时复合化 5-7 节点标准、
  四种形态分类、接口设计、调用流/事件流/混合三模式参考实现、已知边界、验证流程、设计检查清单）。
### 玩法逻辑架构模式（旋转类，完整推导见 `rubik-2x2-case.md`）

**内部状态**（复合节点 + 图变量）与**表现**分离：表现 = 每块「自旋（局部轴，localAxis = R^T·worldAxis）+ 分段直线
逼近 90° 圆弧（官方无圆弧运动器）」，段推进用定时器序列，**不用停止事件驱动多实体**（段号会被交错弄乱）；
旋转期间用 bool 图变量做输入锁。硬约束：方向变量三处同名一致；每轮只改一个可归因变量；新节点先最小注入验证
保留再上生产（"引擎不认"可能整图拒载/重存被删）。


### 物理状态机玩法（细节见 `physics-state-machine.md`）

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
