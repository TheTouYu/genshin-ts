# HANDOFF 2026-12-10 13:45 ｜ v1.3 大厅三步流程 + 准备闸 v2.0（用户看图返工完成，等真机反馈）

> @status: active（2026-12-10 13:4x，lead 交接）。上一份 = `HANDOFF-20261210-mp-playtest-fails.md`（P01–P26 问题清单，本轮覆盖其中 UI/流程部分）。
> **⚠ 部署状态：本轮改动【未部署】。真机线上仍是 v6.76（旧大厅 / 旧准备闸 / 旧文案）。新会话第一件事 = 部署 + f22 前 30 秒自检。**
> 用户 13:4x 原话：「我去试玩一下。你的上下文过长了。写交接文档。新会话我带着反馈继续。」
> 版本现场：客户端源码 `BUILD_TAG='v6.76'`（**尚未 bump**）；服务端图源码 v1.3（**尚未注入真实地图**）。最近提交：`97210c15` / `fe06bfae` / `723c3d26`。

## 0 一句话结论

用户 2026-12-10 上午五张批注图的裁决已全部落地为 **v1.3**：① 大厅四步 → 三步（投票 → 位置/准备合并屏 → 倒计时），**1v1 对抗由服务端自动分座、玩家不再选位置**；② 角色分工**不用文字**（★/▲ 圆形图标徽章 + P 号胶囊，圆角高亮，禁止方形选中框）；③ 准备闸**不再用大卡片盖棋盘**（棋盘可直接操作、只是不自动下落；只留「已就绪 x/2 + 我准备好了」+ 一行按角色裁剪的操作说明）；④ 多人局「回主页」= **双方投票回大厅**（不可单方直点，结算键在 MP 隐藏）。
用户看图后指出「图二（4 人两队）没组好」→ 已重排为两行两队并修了机械根因（卡底 rrect 未乘 `px()`），用户随后说去试玩。
当前读数：L0 **50/50**、view_lobby_test **211**、view_mpplay_test **120**、scr_lobby **72**、scr_mp_solo **38**、flow_sim **66**、verify-graph **46/46**。

## 1 本轮交付与代码落点

### 1.1 服务端图 v1.3（`examples/tetris-lobby/src/graph.ts`，提交 `fe06bfae`）

- **1v1 自动分座**：SEAT 自动补齐触发条件 `left<=1` → `left<=1 或 (mode==1 且 activePairs==2)`；进 SEAT 后每拍把未就座玩家双填进空的 solo 对（同一玩家号写该对两槽），补满当拍进 READY。合作 / >=4 人路径不变（仍自选 + 超时兜底）。
- **投票回大厅**：`KIND_LEAVE=10`；PLAY/COUNT/RUN 可发起；图变量 `leaveReq` 低 4 位 = 第一位同意者、高 4 位 = 第二位；第一位立即给其他玩家中继 `tetris_mp_msg kind=22`（from=发起者）；第二位**不同**玩家同意 → `stage=VOTE` 并清空 mode/票数/座位/ready/leaveReq；同一人重复按无效。
- verify-graph 新增断言：自动分座条件形状（`or(<=left,1), and(mode==1, activePairs==2)`）+ 真分支进入补座循环；推送节点 2→3（含回大厅请求广播）；`tetris_mp_msg` 每条 10 参数。**46/46 PASS**。
- IR：**1357 节点 / 22 图变量**（v1.3 自动分座 1295 + 投票回大厅）。bump：`node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts --noinject`。
- **未注入真实地图**（全程 `--noinject`）。

### 1.2 客户端大厅 v1.3（`lua/tetris/view_lobby.lua` + `lua/tetris/config.lua` COPY.lobby）

- `SEAT(2)` 与 `READY(3)` **共用同一屏** `seatScreen` 三版式：
  - **合作单人队**：两张角色卡（330×150）= 圆角卡底 + 圆形 ★/▲ 徽章 + 玩家号胶囊（P1/P2/空）+ 右上「你」标记；就绪勾写进胶囊文字（`P2 √`）。
  - **1v1 solo**：两张队伍卡（蓝队 P1 / 红队 P2）+ VS + 「队伍已自动分配」；**没有任何座位热区**（服务端自动分座）。
  - **多队 4p（2v2 假设图）**：两行（一队一行：队头胶囊 + 两张 320×104 角色卡），顶部同一行放 已准备胶囊 / 随机分配 / 我准备好了。
- 顶部「已准备」胶囊：多队伍按「队」（`X/Y 队已准备`），单人队按「人」（`X/Y 人已准备`）；全满变绿。
- 角色分工只用图标（★/▲）+ 底部一行键位图例；**硬降=空格**（`★=旋转手：W/G/Z ｜ ▲=行动手：←→/↓/空格 直落`）。
- 圆角高亮：删除了全部方形选中描边（`mpHitRim`/`mpSeatOwnRim` 归零）；焦点只改圆角填充色 + 按下 4px 下沉。
- **⚠ 本轮修的机械根因**：角色卡/队伍卡的卡底走 `rrect`（**设备 px 工厂**，不是 `px()` 包装）却没乘 `px()` ⇒ 卡面比图标/胶囊小 1/k、内容相对卡面右偏（三种版式都中招，用户判「图二没组好」）。已在 `roleCard`/`teamCard` 修；**以后画圆角卡底必须 `rrect(px(x),px(y),px(w),px(h),px(r),…)`**。
- 已占**非自己**的玩家号胶囊改为 `mix(accent, card, 0.22)`（白字可读）；「你」标记坐标可按卡高用 `opts.meTagTop` 微调。
- 测试：`tests-lua/view_lobby_test.lua` **211 断言**（合并屏 key 差集恰好=随机分配 5 件；三版式；胶囊文案；solo 无 `seat.*` 热区；4p 两行；lint/几何/文案单源/颜色红线/观战全套）。`scr_lobby.lua` 本轮未改（控制器逻辑兼容，72 断言仍绿）。

### 1.3 准备闸 v2.0 + 局内（`view_mpplay.lua` / `main.lua` / `scr_mp.lua` / `config.COPY.mp`，提交 `723c3d26`）

- `view_mpplay` v2.0：**10 节点**（观战 5）——顶部「已就绪 x/2」胶囊 + 「我准备好了」按钮 + 按钮下方一行（移动端）/ 底部一行（PC）**按角色裁剪的操作说明**；不再有大卡片/标题/队友行/进度条，**没有方形焦点描边**。
  - 行动手文案 = `你是 行动手 P1 · ←→ 移动 · ↓ 软降 · 空格 直落`；旋转手 = `你是 旋转手 P2 · W 旋转 · G 暂存 · Z 技能`；1v1 = 全操作；观战 = 观战文案。
- `main.lua`：① 闸期试控**即时重画**（`FN.mpApply` 每个动作后 `renderPiece`，原来只改逻辑不重画 = 按了没反应）；② MP 期间隐藏单机「结算·可结算」键（`FN.settleBtnShouldShow`）；③ 右上角按钮改「请求回大厅」；④ 局中按 V / 回主页 = `FN.mpLeaveVote`（发 `KIND_LEAVE`，顶部提示「已请求回大厅 · 等待对方同意」）；⑤ 中继 `kind=22` → 顶部提示「队友请求回大厅 · 按 V 同意」（`FN.mpPrompt` + `TMZ.mpT` 定时清除）。
- `scr_mp.gateModel` 补 `myNo / readyCount / total / spectator`（view v2.0 需要）。
- 测试：`tests-lua/view_mpplay_test.lua` **120 断言**（角色裁剪文案、三态无方框、热区唯一、观战不画按钮、3 画布×2 设备、lint）。

### 1.4 多队 4p 返工（提交 `97210c15`）

- 用户「图二没组好」→ 4p 从「两列窄卡（190×78）」改成「**两行两队**（队头胶囊 + 两张 320×104 角色卡）」；顶部同一行放三件；已占非自己胶囊加深颜色。
- 根因见 1.2 的 rrect/px；`view_lobby_test` ⑫b-13 由「两列」改为「两行」断言，211/211。

### 1.5 出图（全部真实模块/真实 main.lua 探针）

- 脚本（`.scratch/mp-proto/render/`）：
  - `shot-flow.mjs` + `mp_flow.lua`：大厅 8 图（vote-2p / seat-coop-2p / seat-coop-ready / seat-pvp-1v1 / seat-teams-4p / count-2p + 移动端 coop/pvp）。
  - `shot-mpplay.mjs` + `mp_mpplay.lua`：准备闸 5 图（host / mirror-ready / solo / focus / host-mb）。
  - `probe-gate.mjs`：**真实 `main.lua` 阶段跳转探针**（tetris.save.json + `playServerSet` 三个大厅变量 + 90 帧），出 `real-gate-coop-host` / `real-gate-pvp-solo` / `real-run-coop-host`；日志应出现 `mp prepare` / `mp gate role=…` / `mp reset boards` / `mp hints host`。
- 产物：`docs/shots/t2-mp/flow-*.png`、`flow-gate-*.png`、`real-*.png`（已提交）。
- 出图命令：
```bash
cd /e/h/genshin-ts/workspace/tetris
export QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator'
node .scratch/mp-proto/render/shot-flow.mjs            # 大厅 8 图
node .scratch/mp-proto/render/shot-mpplay.mjs          # 准备闸 5 图
node qxqy/build.mjs                                   # 改了 lua 之后必须重建 tetris.save.json
node .scratch/mp-proto/render/probe-gate.mjs coop-host # 真实 main.lua 截图（pvp-solo / coop-run 同理）
```

## 2 读数（可复跑）

| 项 | 命令 | 读数 |
|---|---|---|
| L0 全量 | `node qxqy/run-l0.mjs` | **50/50 PASS（3.0s）** |
| 大厅 | `E:/tools/lua53/lua53.exe tests-lua/view_lobby_test.lua` | **211 passed** |
| 准备闸 | `E:/tools/lua53/lua53.exe tests-lua/view_mpplay_test.lua` | **120 passed** |
| 控制器 | `… tests-lua/scr_lobby_test.lua` / `scr_mp_solo_test.lua` | 72 / 38 全绿 |
| 多客户端流程 | `node qxqy/run-l0.mjs flow_sim` | **66 passed** |
| 服务端图 | `node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts --noinject` + `node examples/tetris-lobby/tools/verify-graph.mjs` | 编译 ok / **46/46** / IR 1357 节点 |
| 出图 | 三个 shot/probe 脚本 | fits=false = 0 |

## 3 未验证 / 风险（新会话先看这段）

1. **未部署**：真机仍是 v6.76。部署链 = bump `main.lua` 的 `BUILD_TAG`（建议 v6.77）→ `node qxqy/build.mjs` → `GSTS_LOCALLOW_DIR='C:/Users/Administrator/AppData/LocalLow/miHoYo/原神' node qxqy/deploy.mjs --device --map 1073741834 --uid 110170759` → 服务端图注入 `node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts`（**去掉 --noinject**）→ 回读（Save/Temp 同 sha、脚本登记数、`_GSTS_lobby` 节点数）→ **读最新 .gia f22 前 30 秒门禁**（boot 前无 tick、boot 后 1Hz 单调、无成片 `lobby-action-nobody`）。
2. **大厅 v1.3 没在真实 main.lua 流程里跑过**（只有 L0 + 假帧出图）。部署后先用 `probe-gate.mjs` 的思路做 stage 1..4 探针（playServerSet 三个大厅变量：`tetris_lobby_state/seats/seats_hi`）再交真机。
3. **移动端按键还没按角色裁剪/置灰**（用户图五要求「不能操作的按钮增加样式直接禁用」）。目前只裁剪了**文案**。要做：`ui.lua` 的 `planMobile` slots 按角色过滤（旋转手 = rot/hold/hold2/rot2 + skill；行动手 = left/right/soft/hard；solo 全显示），不可用键用 `hitEnabled=false` + 置灰色（参照 view 的禁用态口径）。
4. **回大厅投票只在白盒模型 + 编译结构层验证**；真机双端同意路径未测（需两人 + 服务端图已注入）。
5. **多队 4p 只是设计版式**（服务端 4p 未实现）；8 人 4 对不在范围（会超出现版式，勿硬堆）。
6. **准备闸真机手感未测**：试控（移动/旋转/Hold/软降/硬降）、回车就绪、对手就绪状态刷新（1Hz）、RUN 时两盘重开（闸期试控不带入正式对局，这是 v1.3 预期）。
7. **单机 HUD 泄漏**（P11/P14：AI 盘/最高分/角色键等）本轮没动；1v1 右侧已显示「P2 盘」（v1.2 已有）。
8. 大厅 4p 的 8 人边界、窄画布（<1280）未专门处理。

## 4 真机反馈预判清单（新会话 3 分钟定位）

| 用户可能说 | 先查什么 |
|---|---|
| 又闪一下 / 一个人进了单机 | f22 `lobby-boot`/`lobby-tick` 顺序；f23 `lobby frame v=… slots=…` |
| 1v1 还要点选位置 | 服务端图是否 v1.3（f22 `lobby->seat-autofill`；IR 1357 节点）；客户端 `activePairs=2` |
| 准备闸还挡棋盘 / 棋盘不能操作 | 部署的 `view_mpplay` 是否 v2.0（`mp gate role=…` 后应无大卡）；`FN.mpApply` 是否重画 |
| 按键文案还是「X 直落」 | `config.COPY.mp.hints` 是否新值；是否部署了旧 main |
| 回主页直接掉单机标题 | 旧 main（`FN.homeRequest` 应先 `mpLeaveVote`；顶栏应「请求回大厅」） |
| 投票回大厅没反应 | 服务端图未注入 v1.3（f22 无 `lobby-leave-req`/`lobby->vote-leave`）；或中继 kind=22 未到（f23 `mp leave req from=`） |
| 4 人版式还是乱 | 是否 97210c15 之后（`rrect` 是否带 `px()`） |
| 移动端两套按键 / 越权（P10） | 本轮**没做**，属第二步剩余（见 §3-3） |
| 结算/回主页还能单方点 | MP 隐藏结算键 + 投票逻辑是否部署；看 f23 `mp leave vote via=` / `mp prompt` |

## 5 新会话开工顺序（建议）

1. 读本文件 + `docs/multiplayer-rules-v1.md` §14.10 / §14.11（v10 设计口径）。
2. `git log --oneline -3` 确认 `97210c15` 在；`node qxqy/run-l0.mjs` 复跑 50/50。
3. **部署 v1.3**（§3-1 全链），部署后立刻做 f22 前 30 秒自检 + `probe-gate.mjs` 三图复核。
4. 按用户反馈逐条修：先做 §3-3（移动端按键角色化/置灰）与用户点名项；大厅流程问题按 §4 表定位。
5. 每步门禁：L0 → 相关出图（L2）→ 真机双端 → 读 f22/f23 → 三栏报告（已验证/未验证/要用户确认）。

## 6 命令 / 路径速查

- 工程根：`E:/h/genshin-ts/workspace/tetris`；地图 `1073741834`「方块大战」；uid `110170759`。
- 版本真源：`lua/main.lua` 的 `BUILD_TAG`（**当前 v6.76，未 bump**）。
- 部署自动备份：`<LocalLow>/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/.gsts/backups/`。
- 关键文件：`lua/tetris/view_lobby.lua`、`view_mpplay.lua`、`config.lua`（COPY.lobby / COPY.mp）、`lua/main.lua`（FN.mp* / FN.homeRequest / FN.lobbyTick）、`lua/tetris/scr_mp.lua`、`examples/tetris-lobby/src/graph.ts`、`tests-lua/view_lobby_test.lua` / `view_mpplay_test.lua` / `mp_server_model.lua` / `mp_flow_sim_test.lua`。
- 设计文档：`docs/multiplayer-rules-v1.md`（v10）§14.10（三步流程/合并屏）§14.11（对局屏口径）。
- **不要误提交的脏文件**（非本轮产物）：`workspace/tetris/device-package/inject-*.lua`、`docs/shots/BASELINE.md`、`.scratch/mp-proto/render/README.md`、根仓库若干 longtask/football 改动、`workspace/tetris/AGENTS.md`（未跟踪，别顺手 add）。

## 7 给新会话的启动语（可直接粘贴）

```text
读 workspace/tetris/docs/HANDOFF-20261210-v13-lobby-gate-next.md 全文。我已真机试玩，反馈：<在这里贴反馈/录屏要点>。
按交接文档 §5 的顺序开工：先复跑 L0（应为 50/50）、部署 v1.3 并做 f22 前 30 秒自检，再逐条修我反馈的问题；
每修好一步先出图给我看，我满意再继续；最后我再真机试玩。
```

## 8 状态 JSON

```json
{
  "version_src": "v6.76 (未 bump)",
  "server_graph": "v1.3 (IR 1357 节点 / 22 变量), 未注入",
  "deployed": false,
  "commits": ["723c3d26", "fe06bfae", "97210c15"],
  "l0": "50/50",
  "tests": { "view_lobby": 211, "view_mpplay": 120, "scr_lobby": 72, "scr_mp_solo": 38, "flow_sim": 66, "verify_graph": "46/46" },
  "images": { "lobby": "docs/shots/t2-mp/flow-*.png", "gate": "docs/shots/t2-mp/flow-gate-*.png", "real_probe": "docs/shots/t2-mp/real-*.png" },
  "user_pending": "真机试玩反馈（大厅三步 / 1v1 自动分座 / 准备闸试控 / 投票回大厅）",
  "next": ["部署 v1.3 + f22 自检", "移动端按键按角色置灰", "真机双端验收", "P11/P14 HUD 收口"]
}
```
