# AGENTS.md — workspace/tetris（方块大战 · 2D UI 俄罗斯方块）

> 进入本目录的代理先读本文。它回答三件事：**这是哪个工程 / 什么能信 / 什么不能碰**。
> 30 秒读完即可开工；细节走下方「文档路由」。

## 0. 唯一现役工程（ground truth）

| 项 | 值 |
|---|---|
| 路径 | `<hostRoot>\workspace\tetris` |
| git | 主仓库 `<hostRoot>` 的子目录（分支 master），**不是独立仓库** |
| 地图 | `1073741834`「方块大战」，uid `110170759` |
| 形态 | 千星沙箱 2D UI 俄罗斯方块：纯 Lua 客户端（服务端控件 n1 承载）+ 服务端结算/成就节点图 |
| 规模 | `lua/main.lua` **7804 行**；`lua/tetris/` **51 模块**；`tests-lua/` **48 个用例文件**（2026-12-09 T14：新增 core_mp / scr_mp / view_mpplay / mp_flow_sim_test / view_mpplay_test） |
| 版本 | 语义版本 = `lua/main.lua` 的 `BUILD_TAG`（唯一真源，**仓库当前 v6.74**，**真机地图已于 2026-12-09 16:3x 部署 v6.74**，见 HANDOFF §1.14.5）；日期+sha 由 `qxqy/buildtag.mjs` 构建期注入 |
| 设计真源 | `docs/multiplayer-rules-v1.md`（当前 v8，多人玩法 + 开局流程 + 回主页落点） |

## 1. 干扰源红名单（**不是本工程，禁止当基准**）

这些目录名里都有 tetris/方块大战，但用途完全不同。**读之前先确认路径是否等于 §0**。

| 路径 | 是什么 | 危害 |
|---|---|---|
| `<hostRoot>` | 旧仓库只读镜像（v6.36 / v6.49） | 版本更旧，改它无效 |
| `H:\@home\h\gts-mirror-v651` | 另一份旧仓库快照 | 同上 |
| `H:\@home\h\tetris-rebuild` | **重建版 v7.0**（19 模块，无 git）——给"没见过原项目"的重建者做的实验产物，用户逐屏对比后用来找技能文档缺口 | **不是现网**，风格/实现都不同 |
| `H:\@home\h\tetris-rebuild-kit` | 上述重建的**规格包**（00–08 + CHECKLIST） | 规格≠实现 |
| `<hostRoot>\.scratch\tetris-gap-20261202\**` | 重建版的差距分析快照（含 v7.0 副本） | 历史取证用 |
| `<hostRoot>\examples\tetris-{authority,production,settle}` | **另一个系统**：服务端节点图示例（地图 1073741845/1835/1836/1838/1996） | 与本 2D UI 工程无关 |
| `workspace\tetris\docs\shots\_archive-20261201\` | **2026-12-01 的旧截图**（紫主题、无技能区），2026-12-07 已归档 | ⚠️ 我 2026-12-06 曾误当基准图，导致整轮返工 |
| `workspace\tetris\.scratch\_archive\old-ui-check\` | 41 个模块的旧副本（已归档） | 只读考古 |
| `workspace\tetris\.scratch\_archive\workspace-stray\` | 误建嵌套路径下的 `v647m` 截图/日志副本（134 文件，已归档） | 只读考古 |

## 2. 视觉基准规则（血泪）

- **唯一合法基准 = 现场生成**：`node qxqy/shot-style.mjs game cur` / `dual cur` → `docs/cur-game.png` / `docs/cur-dual.png`。
- **禁止**用 `docs/shots/**` 下的历史截图当基准（它们没有版本标记，会漂）。
- 出图时必须写清：**哪个画布 / 哪一版 / 谁生成的命令**。
- 当前风格：草绿浅底 + 白棋面 + 浅蓝网格 + 青色外框；左下真实 Q 技能区（`view_skill` 的 `纳西妲 Lv1 · 就绪`）；右上 `结算·剩 m:ss / 回主页 / 说明`；左上 `角色`。

## 3. 验证分级（改完必须说清跑到第几级）

| 级 | 命令（Win11 实测） | 耗时 | 抓什么 |
|---|---|---|---|
| **L0** headless | `node qxqy/run-l0.mjs` | **4~7s / 46 文件全绿**（2026-12-08 T10c 实测） | 纯逻辑/几何/层序/文案/契约 |
| **L1** 模拟器用例 | `set QXQY_SIMULATOR=<simRoot>` → `node qxqy/build.mjs` → `node qxqy/runner.mjs [子串]` | build 1.4s；全量 **96 用例 / ~850s**（2026-12-08 实测） | 真实引擎行为（输入/模式/结算/双盘） |
| **L2** 出图 | `node qxqy/shot-style.mjs all` | ~16s | 视觉与裁字（`textLayout.fits`） |
| **L3** 真机 | `node qxqy/deploy.mjs --device --map 1073741834 --uid 110170759` | 分钟级 | 真机脚本/控件/日志 |

- **L0 是默认闸门**：任何改动先过 L0；改渲染/布局/技能区再加 L2 出图；动到引擎调用才需 L3。
- 真机日志里 Lua 的 print 在 `.gia` 记录的 **f23**（不是 f22）——取日志用 `gia_log.py <log> lua`；
  **服务端节点图的 print 走 f22**（2026-12-07 实测：大厅图的 lobby-tick 在 f22，去 f23 查会一无所获）。
- 部署/注入是**破坏性操作**，默认必须用户明确确认；一次性授权只对当轮有效。
  **2026-12-09 用户令（本项目长期授权，提高效率）**：「之后直接注入」。⇒ 本工程（地图 1073741834）
  的**常规注入/部署**（服务端图重新注入、客户端脚本 deploy、信号/变量注册）**不再逐次询问**，
  直接执行；但仍必须：① 走既有安全流程（CLI 自动备份 .gil、写后回读、Save/Temp sha 一致）；
  ② 如实报告「写了什么/回读证据/未验证项」；③ **不在授权范围内的**仍要先问：改 mapId/删档/重置存档、
  覆盖无法解释的工作树变化、git 历史改写。原则：省的是"问一句"，不是省"备份+回读+报告"。

## 4. 模块边界（动代码前先看这里）

```
lua/main.lua          主链路（7442 行，200-local 硬限 + 单文件共享面）——临时接线都在这里，改动最危险
lua/tetris/platform.lua   ★ 唯一允许直接碰 game.* 的层（真机/假后端可切换）
lua/tetris/render.lua     描述 → 控件的唯一转换器（层序靠创建顺序实现）
lua/tetris/view_*.lua     纯描述视图（返回 node 数组，不碰引擎）：棋盘/预览/HUD/技能/结算/标题/说明…
lua/tetris/core_*.lua     零引擎纯逻辑（board/pieces/rng/state/effects/skills/progress/roster/takeover/ai）
lua/tetris/config.lua     数值与配色的唯一来源（COLS/CELL/PITCH、COL_*、MODE_THEME、TPL_GUIDS）
lua/tetris/view_skill.lua ★ 技能区（官方 Q 图标四叉树拟合 + 三态 ready/take/cd + 20 点进度环）
```

- **新逻辑先进 `core_*` 或 `view_*`，不要继续堆 `main.lua`**（200 local 已是硬限）。
- 改配色/尺寸只改 `config.lua`；改技能数值只改 `skills.lua`（`CHARGE.MAX` / `TAKE_DUR` / `DUR_LV`）。
- `duo.lua` 规则原型仍在 `.scratch/mp-proto/`（未接主链路）；**大厅屏已接主链路**（`scr_lobby.lua` → `main.lua`，T10）。

## 5. 文档路由

| 要看什么 | 读哪份 |
|---|---|
| 文档总目录（现役 vs 历史） | `docs/INDEX.md` |
| 多人玩法/开局流程（现役设计真源） | `docs/multiplayer-rules-v1.md`（v8） |
| 交接与下一步 | `docs/HANDOFF-multiplayer-20261205.md` |
| 模块契约与分层判据 | `docs/ARCH.md` |
| 数值（计分/速度/难度） | `docs/数值策划.md` |
| 历史交付说明/复盘 | `docs/release-v6*.md` / `docs/retro-v6*.md`（**历史，不是现状**） |

## 6. 迭代闭环（每轮照做，别省）

1. **读** §0/§5 与相关模块头注释（模块头注释里常有"为什么这么写"的教训）。
2. **改** 最小面：先 `core_*`/`view_*`，最后才 `main.lua`。
3. **验** `node qxqy/run-l0.mjs`（必须全绿）→ 涉及画面再 L2 出图 → 涉及引擎再 L3。
4. **提交** 精确 `git add <文件>` + 裸 `git commit`；⚠️ **禁用 `git commit -- <paths>`**（2026-12-06 实证：会误删索引里的 `docs/ARCH.md`）；提交后核对 `git diff --name-status HEAD~1 HEAD`。
5. **落盘** 关键决策/教训写 `memo_write`（Tag 用内容词），跨会话知识不留在聊天里。
6. **对齐文档**：改规则先改 `multiplayer-rules-*.md`，再改原型/代码。
7. **版本戳**：交付真机前把 `main.lua` 的 `BUILD_TAG` bump 到本次语义版本（2026-12-07 已把漂移的 v6.49 统一到 v6.67，T10 接线后 bump 到 **v6.68**；此后每次交付前确认它等于最新语义版本）。
8. **服务端图/部署后的硬门禁（2026-12-09 用户追问「为什么模拟跑发现不了」后新增）**：任何 graph 注入或 deploy 之后，
   **自己先读最新 `.gia` 的 f22 前 30 秒**：boot 之前不得有 lobby-tick/阶段迁移、boot 之后 tick≈1Hz 且顺序单调、
   无成片 `lobby-action-nobody`；不满足不许报“完成”。同时记住两条引擎语义：**timer 事件按实体广播**
   （只处理本图精确匹配的 timerName）、**图变量随关卡存档持久化**（启动必清 + 每拍校验不变量）。
   本地仿真器（mp_flow_sim）只证明规则模型，**不执行真图**，不能当流程验收（见 docs/retro-20261209-mp-t14-server-graph-gap.md）。
9. **上下文纪律（2026-12-09 用户打回后新增）**：会话上下文接近一半（经验值 **~250k token**）、或同一任务连续多轮没拿到用户反馈时，
   **主动停下来交接**（HANDOFF 写清现状 + 状态 JSON + 给用户一句可粘贴的启动语），不要硬撑。
   理由：上下文越长越容易幻觉出更多 bug，而且非常贵；交接的成本远低于返工。

## 7. 当前进度快照（2026-12-08）

- 现网：单机 + 双屏本地版，真机通过；**多人靠同屏双盘，不是真联机**。
- **2026-12-09 T14（用户令「这个会话完成多人联机」）已部署 v6.74**：大厅语义 v1.1（逐人就绪 /
  SEAT 超时自动补齐 / PLAY=对局屏准备闸 / RUN+SETTLE / <4 人强制合作）+ 真联机对局
  （`core_mp` 线协议 + `scr_mp` 主机权威/镜像跟随 + `view_mpplay` 准备闸视图）。
  **v1 范围 = 2 人 1 对合作**（行动手=主机、旋转手=镜像）；第 3 人起观战。
  服务端图 v1.1 **880 节点 / 21 图变量**（verify-graph 31/31），新信号 `tetris_mp_msg`(10 int)。
  **真机首轮打回（17:0x：PC 闪一下/移动端单机）已定位为服务端图定时器串台+旧座位残留并修复重注入（907 节点），等用户重测。**
  证据：L0 **48/48**（新增 `mp_flow_sim_test` 46 断言：v1 语义复现 P1/P3、v1.1 跑通全流程）、
  L1 96/98/99 三用例、L2 lobby4 五图 + mpplay 三图；**真实地图已写入**（信号 tetris_mp_msg 注册 + 图回读 880 节点 +
  客户端 main_1/main_2 更新、Save/Temp 同 sha），**真机 L3 待双客户端实测**（验证清单 HANDOFF §1.14.5）。
- 设计：多人玩法 v7 已定（两屏 / 同盘多块 / 双人分工 / 技能 / 垃圾行 / 开局四步）；2–8 人 × 合作/对抗版面矩阵已出图。
- 原型：`.scratch/mp-proto/duo.lua` 规则原型（44 断言全过）；`.scratch/mp-proto/render/` 出图脚本族。
- **多人 UI/接线层（纯模块 + L0 断言 + 出图；大厅屏已于 T10 接进 main.lua）**：
  - `view_fx.lua` 表现层特效（56 断言）+ `core_fx_run.lua` 描述贴片时间窗调度器（**72 断言**，spawn/despawn 注入式）+ `fxrun-*.png`
  - `view_pair.lua` 对单元/名字牌/观战/方块标签（**84 断言**；被托住不画常驻圈；标签=仅文字、放方块上方 `pieceTagAbove`，文案 `config.COPY.mp.pair`）
  - `view_settle.lua` 的 `S.settleMP`（**93 断言**，含 ⑤ 操作带「再来一局/回主页」）
  - `core_seatwire.lua` 服务端数据契约（35 断言）+ `docs/multiplayer-server-data.md`
  - `view_lobby.lua` 大厅四屏 VOTE/SEAT/READY/COUNT（**180 断言**，含 P5 高亮描边回归/逐人就绪/禁用态/几何对比度；
    文案 `config.COPY.lobby` **58 键**）+ `scr_lobby.lua` 客户端控制器（**71 断言**，含点击分发/随机分配/三态/逐人准备）
  - `view_mpplay.lua` 对局屏准备闸（**63 断言**）+ `core_mp.lua` 联机线协议 + `scr_mp.lua` 主机/镜像控制器（L1 96/98/99）
- **服务端大厅图 v1.1**：`examples/tetris-lobby/`（**880 节点 / 21 图变量** / 1Hz / 4 写玩家变量 / 定向推信号 + 联机中继信号）。
  真实地图**已注入 v1.1 并回读 880 节点**；新信号 `tetris_mp_msg`(10 int) 已注册（id 1610612980–83）。
  状态/证据：`docs/multiplayer-server-graph.md` §6.1、§9、§11 与 HANDOFF §1.14.5。
  ⚠ 编辑器会忽略磁盘写入：进编辑器先重新加载地图，否则保存会覆盖 CLI 改动。
- 沙箱地图副本法：拷真实 `.gil` 到 `.scratch/lobby-graph/`，`GSTS_BEYOND_LOCAL_ROOT=<沙箱根>` 让 CLI 读副本注册表
  ⇒ 新信号/新变量/新图可在不写真实存档前提下编译+注入+回读；`examples/tetris-lobby/tools/sandbox-init.mjs` 可重建。
- 出图基建：`.scratch/mp-proto/render/{assemble,shot-lib}.mjs + mp_common.lua` —— 出图脚本拼**真模块**。
- 验证：`node qxqy/run-l0.mjs` → **48/48 PASS**（3.4s，2026-12-09 T14）；`verify-graph` **31/31**；
  **L1 全量 96/96（846.8s，2026-12-08 T10c 后实测）**；新增 L1 96（v1.1 大厅全流程 15 断言）/ 98（主机局 4）/ 99（镜像局 3）已过。
  ⚠ **但 L0/L1/L2 全都只覆盖「单客户端 + 单帧」**：2026-12-09 真机双人实测证明这条链证明不了「流程能跑」——
  流程类（大厅/开局/结算）交付必须再加 **多客户端流程仿真器**的全流程断言（见 HANDOFF §1.13）。
  L1 的点击语义：**不是一条 click**，而是 pointer 的 move+down+up 且三下必须落在同一个控件（up 落偏或位移 >5px 判拖拽就不出 CursorClick）；
  坐标左下原点、y 向上。热区必须 `tpl='hit'`（cursor 类）——image 类控件收不到 cursor 事件。详见 `tests/97-lobby-click.json` 与 .scratch/t10c/l1/pointer-probe.md。
- **交接点**：`docs/HANDOFF-multiplayer-20261205.md` **§1.14（2026-12-09 T14：多客户端仿真器 + 大厅 v1.1 + 真联机对局，v6.74 已部署）**、§2（状态 JSON）、§1.14.5（真机验证清单）。
- **已接（T10/T10c）**：大厅屏 `scr_lobby.lua` + `main.lua` 接线（≥2 人自动开屏、PLAY 切占位对局）＋ **T10c 交互层**
  （热区/三态/选中态/随机分配；view_lobby 131 断言、scr_lobby 70 断言、L1 `96-lobby-vote-to-play` 11/11 + `97-lobby-click` 10/10）。
  大厅交互的落地口径与**有意未做项**（观战席无热区、认领后不能改槽）见设计文档 §14.7。
- 对局屏 T11 仍未整体接（`view_fx`/`core_fx_run`/`view_pair` 作为表现层未挂进 v1.1 对局）；真联机对局已接（v1 范围 2 人 1 对）。
- **真机验证（2026-12-09）**：T10b 通过（大厅双人局自动弹出、变量通道可用，见 HANDOFF §1.9）；
  **T10c 交互层真机「不合格」**——客户端点击链路是通的（`lobby hover/press/act/send` 全有日志），但
  **SEAT 两次 30s 超时导致流程走不完**、READY 判据按「对」不按「人」、PLAY 仍是本地占位对局。
  问题清单 P1–P8、用户原话与要求、新验收纪律见 HANDOFF **§1.13**。
  **下一步 = 多客户端流程仿真器**（服务端阶段机 + N 个 `scr_lobby` + 假传输按 tick 交换），先复现 P1/P3 再修。
