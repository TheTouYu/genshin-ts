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
| 规模 | `lua/main.lua` **8675 行**；`lua/tetris/` **70 模块**；**L0 67/67**（v14 交付 2026-12-14） |
| 版本 | `BUILD_TAG` v6.89，客户端提交 `3d0b5a65`；房间图预约保护后续提交 `03c71a37`。地图 1073741834 当前 Save/Temp 一致；详见 HANDOFF |
| 设计真源 | `docs/multiplayer-rules-v1.md` v14，按 `docs/room-v14-20261214.md` 单房单局修订；同房只开一场多人 |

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
| **L0** headless | `node qxqy/run-l0.mjs` | **67/67 PASS**（2026-12-14 v14 最终代码） | 纯逻辑/几何/层序/文案/契约 |
| **L1** 模拟器用例 | `set QXQY_SIMULATOR=<simRoot>` → `node qxqy/build.mjs` → `node qxqy/runner.mjs [子串]` | build 1.4s；全量约 **96 用例 / ~850s**（2026-12-08 记录） | 模拟器真实引擎行为（输入/模式/结算/双盘）；**不执行真实服务端节点图** |
| **L2** 出图 | `node qxqy/shot-style.mjs all` | ~16s | 视觉与裁字（`textLayout.fits`） |
| **L3** 真机 | `node qxqy/deploy.mjs --device --map 1073741834 --uid 110170759` | 分钟级 | 真机脚本/控件/日志 |

- **L0 是代码/界面改动的默认闸门**：改代码先过 L0；改渲染/布局/技能区再加 L2 出图；动到引擎调用才需 L3。**只改文档/登记表不跑套件**，按根 AGENTS 做静态核对。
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
lua/main.lua          主链路（8675 行，200-local 硬限 + 单文件共享面）——临时接线都在这里，改动最危险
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
| 多人玩法/开局流程（现役设计真源） | `docs/multiplayer-rules-v1.md`（v14；单房单局细节见 room-v14-20261214.md） |
| 交接与下一步 | `docs/HANDOFF-multiplayer-20261205.md` |
| 容量现状与扩展边界 | `docs/multiplayer-capacity-20261214.md` |
| 模块契约与分层判据 | `docs/ARCH.md` |
| 数值（计分/速度/难度） | `docs/数值策划.md` |
| 历史交付说明/复盘 | `docs/release-v6*.md` / `docs/retro-v6*.md`（**历史，不是现状**） |
| v14 多人反例复盘 | `docs/retro-v14-20261214.md` |

## 6. 迭代闭环（每轮照做，别省）

1. **读** §0/§5 与相关模块头注释（模块头注释里常有"为什么这么写"的教训）。
2. **改** 最小面：先 `core_*`/`view_*`，最后才 `main.lua`。
3. **验** 改代码/界面：`node qxqy/run-l0.mjs`（必须全绿）→ 涉及画面再 L2 出图 → 涉及引擎再 L3；只改文档按根 AGENTS 静态核对。
4. **提交** 精确 `git add <文件>` + 裸 `git commit`；⚠️ **禁用 `git commit -- <paths>`**（2026-12-06 实证：会误删索引里的 `docs/ARCH.md`）；提交后核对 `git diff --name-status HEAD~1 HEAD`。
5. **落盘** 关键决策/教训写 `memo_write`（Tag 用内容词），跨会话知识不留在聊天里。
6. **对齐文档**：改规则先改 `multiplayer-rules-*.md`，再改原型/代码。
7. **版本戳**：交付真机前把 `main.lua` 的 `BUILD_TAG` bump 到本次语义版本（当前 **v6.89**；历史为 v6.67→v6.68 等，以 HANDOFF 最新记录为准）。
8. **服务端图/部署后的硬门禁（2026-12-09 用户追问「为什么模拟跑发现不了」后新增）**：任何 graph 注入或 deploy 之后，
   **自己先读最新 `.gia` 的 f22 前 30 秒**：boot 之前不得有 lobby-tick/阶段迁移、boot 之后 tick≈1Hz 且阶段迁移合法（允许开局前新人回 VOTE、同局重开回 PLAY；不允许跳级/回退循环）、
   无成片 `lobby-action-nobody`；不满足不许报“完成”。同时记住两条引擎语义：**timer 事件按实体广播**
   （只处理本图精确匹配的 timerName）、**图变量随关卡存档持久化**（启动必清 + 每拍校验不变量）。
   本地仿真器（mp_flow_sim）只证明规则模型，**不执行真图**，不能当流程验收（见 docs/retro-20261209-mp-t14-server-graph-gap.md）。
9. **上下文纪律（2026-12-09 用户打回后新增）**：会话上下文接近一半（经验值 **~250k token**）、或同一任务连续多轮没拿到用户反馈时，
   **主动停下来交接**（HANDOFF 写清现状 + 状态 JSON + 给用户一句可粘贴的启动语），不要硬撑。
   理由：上下文越长越容易幻觉出更多 bug，而且非常贵；交接的成本远低于返工。

## 7. 当前交付与边界（2026-12-14）

- 客户端交付为 `BUILD_TAG v6.89 · 12-14 20:12 3d0b5a65`，模块指纹 `a5a7834a`；房间图补丁 `03c71a37` 不修改客户端脚本。地图 `1073741834` 现役 Save/Temp SHA256 为 `7a93e8227d04af1a61f5b4d0166b192f339b0ac7dd44b6d3be5aa261f48d40c9`；全部细节与备份路径见 `docs/HANDOFF-multiplayer-20261205.md` 顶部。

- 当前规则源为 `docs/multiplayer-rules-v1.md` v14 和 `docs/room-v14-20261214.md`：每房至多一场多人局、最多八位参赛者；其他成员可独立单机或观战。合作可组合最多四组；对抗覆盖 1v1–4v4。具体游戏行为仍待新版真机证明。

- 当前服务端双图真实地图回读：大厅 A/1073741827 为 1997 节点、128 变量、902 执行边、1710 数据边；对局 B/1073741826 为 502 节点、37 变量、231 执行边、466 数据边。A 的编辑器展开节点数没有可靠读数，不要把 IR 节点数当作展开后总数。

- 自动回归：完整 L0 67/67；`tests-lua/room_v14_test.lua` 790/790；服务端模型 85/85；图结构 130/130。八客户端四轮自动序列与 17 张无裁字画面是测试代码转发真实客户端控制器的自动链，不执行生产服务器图，也不等于真机行为。容量文件 `docs/multiplayer-capacity-20261214.md` 区分 v14 与旧 `mp_capacity` 测例。

- 最新可用游戏日志仍是 `2026-12-14_18-20-15_3737_110170759.gia`，SHA256 `2df8dc87a45518c039bc3c1a7d96e13abdfe649d9c4effb516043b6666acf7e0`，rec48 标记 v6.88。它只能说明旧版，不能验证 v6.89 或 03c71a37 服务端图。
