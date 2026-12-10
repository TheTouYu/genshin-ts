# HANDOFF 2026-12-10 16:2x ｜ v2.1：回大厅双方投票 UI / 结算退出并入投票 / 移动端文案 / 就绪位双写修复（已注入+已部署 v6.78，等二轮真机）

> @status: active（2026-12-10 16:2x，lead）。上接 `HANDOFF-20261210-v15-split-two-graphs-deployed.md`（v2.0 拆双图）。
> 触发：用户 2026-12-10 15:35 真机试玩四条反馈（日志 `Beyond_Debug_Log/2026-12-10_15-35-36_3704_110170759.gia`，12.3MB / 267s /
> f22 368 行 + f23 838 行）。逐条根因与修复如下，**移动端日志拿不到**，移动端行为一律靠 f22 帧与 PC 侧 f23 反推。

## 0 一句话结论

四条反馈里 3 条定位到代码并修了，1 条（移动端首次点准备）只能加兜底+打点、等二轮日志判：
① 回主页没有确认按钮 → **服务端协议有、客户端没 UI**（触屏端没有 V 键，只有 topBanner 一行字）⇒ 新增 `view_mpvote` 面板；
② 结算退出/再来一局没有投票 → 旧实现 kind=6/7 直通 ⇒ 改走 kind=10 投票（B 图 canLeave 扩到 SETTLE）；
③ 移动端文案错误 → 文案只按角色裁剪、**没按设备裁剪**（触屏看到 W/G/Z/空格）⇒ 新增 *Mobile 文案键 + view/main 按 device 选；
④ 技能施放不了 → f23 铁证 `skill fail why=energy n=24.00`（40 点满）⇒ 准备闸把能量充满（正式开打清零）；
⑤ 附带修：solo 就绪位**一次点击 off+on**（f22 rec560/561 同秒、rec562 帧值 who=1 / readyLo=3）⇒ toggleReady 合并单分支。

## 1 用户四条反馈 → 根因 → 修复

| # | 用户原话 | 根因（证据） | 修复 |
|---|---|---|---|
| 1 | 「pc端准备好了，等待移动端准备，结果移动端点击没反应」 | 第 1 局服务端 sec16–78 只收到 **2 次** kind=3（都是 PC，rec500/rec562 帧 who=1），移动端 0 次、且无 lobby-action-nobody ⇒ **移动端客户端根本没发**。第 2 局同一套 UI 移动端 ready 成功（rec1034 帧 readyLo=12→15）⇒ 不是服务端也不是文案，是移动端**首次入场侧** | `scr_lobby.activate` 的 ready 守卫放宽（me 解析失败也照发，服务端按 seat 判）+ 拒绝路径经 `onHint`→`mpPrompt` 给可见反馈 + A 图加 `lobby-ready-nobody` 打点（区分"动作没到"与"到了但身份解析失败"）。**根因待二轮日志闭合** |
| 2 | 「回到主页重开，pc这边点了没反应，也没有弹出通知确认按钮」 | 服务端 kind=10 投票链路正常（rec2647 run-leave-req 后全是 run-leave-ignored = PC 重复点）；客户端 `onMpRelay` 对 kind=22 只 `mpPrompt('队友请求回大厅 · 按 V 同意')`——**触屏端没有 V 键、没有按钮**，对方永远同意不了 | 新增 `view_mpvote.lua` 确认面板（ask：拒绝/同意；wait：取消请求），状态由 **seatHi.bit30 leavePending** 单一驱动；v2.1 加 `KIND_LEAVE_CANCEL=11` 撤回/拒绝；发起方面板变 wait，被拒/取消提示后收起 |
| 3 | 「结算退出/重新选模式都要全体玩家同意，这个没有」 | run.ts 的 canLeave 只放 COUNT/PLAY/RUN，**SETTLE 被排除**；结算页两颗按钮走 kind=6/7 直通 `resetRunToVote`（另一端被强制带走） | canLeave 扩到 SETTLE；`SETTLE_ACT.restart/backHome` 联机分支改 `FN.mpLeaveVote`（kind=10）——结算页点按钮 → 对方弹面板 → 同意才回大厅 |
| 4 | 「移动端没有镜像 PC 操控的方块 / 移动端文案错误」 | **镜像**：准备闸（stage=PLAY）设计就是"本地演示、不联网"（scr_mp GATE 分支 applyLocal），PC 转方块不会发；移动端看不到是设计，但**文案没说清**。**文案错误**：`view_mpplay`/`config.COPY.mp.hints`/`lobby.seat.help` 全是 PC 键位（W/G/Z/空格/回车），device 只挪了位置不改内容 | 新增 `hintHostMobile/hintMirrorMobile/hintSoloMobile/hintMobile` + `seat.helpMobile/helpSoloMobile`，`view_mpplay`/`main.mpSetHints`/`view_lobby.infoLines` 按 device 选；移动端文案写 **UI4 pad 按钮上的字**（左/右·旋转·缓降·锁定·暂存·技能） |
| 5 | 「小草神的技能施放不了」 | f23 rec1302/1304 `skill cast ok=false why=energy n=24.0`（充能 40 满才可放）；准备闸新盘能量从 0 起 ⇒ 熟悉按键阶段按 Z 必然被拒 | `FN.mpPrepare` 闸期把当前角色能量充满（`mpResetBoards` 正式开打清零重新攒） |

## 2 本轮顺手修掉的确定 bug

- **solo 就绪位双写**（f22 铁证）：`seat.ts toggleReady` 的 solo/非 solo 分支旧实现是**两个独立 doubleBranch**（已置位→清 / 未置位→置），第一个分支写回 readyLo 后第二个分支条件重求值翻真 ⇒ 一次点击先 off 后 on、净效果不变（「取消准备」永远失效，日志还骗人）。
  修法：翻转收进**一个** doubleBranch，每条路径只写一次 readyLo。A 图节点数 930→913。
- **移动端大厅图例**：`lobby.seat.help` 的 W/G/Z/空格 同样对触屏是错信息，新增 helpMobile/helpSoloMobile。

## 3 验证读数（可复跑）

| 项 | 命令 | 读数 |
|---|---|---|
| L0 全量 | `node qxqy/run-l0.mjs` | **51/51 PASS（3.5s）**（新增 `view_mpvote_test.lua` 32 断言） |
| flow_sim | `node qxqy/run-l0.mjs flow_sim` | **92/92**（原 89；新增 ⑪D SETTLE 可发起 / ⑪E kind=11 清位 / ⑪F 幂等） |
| 服务端结构 | `node examples/tetris-lobby/tools/verify-graph.mjs` | **112/112 PASS**（原 107；+5 条 v2.1：kind=11 / run-leave-cancel / 移位 30 / run-ready-nobody / lobby-ready-nobody） |
| 服务端编译 | `GSTS_LOCALLOW_DIR=... node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts --noinject` | 2 GIA，零 GSTS 告警；**IR 根节点 A=913 / B=460** |
| L2 出图 | `QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot-mpplay.mjs` + `shot-mpvote.mjs` | 准备闸 5 图（含 mobile：`hint=你是 行动手 P1 · 屏幕按钮：左/右 移动 · 缓降 · 锁定`）+ 面板 3 图 `docs/shots/t2-mp/mpvote-{ask,wait,ask-mb}.png` |

## 4 地图落地（✅ 已注入 + 已部署）

| 项 | 值 |
|---|---|
| `_GSTS_lobby` 1073741827 | **913 节点 / 28 变量**（回读） |
| `_GSTS_run` 1073741826 | **460 节点 / 20 变量**（回读；v2.1 写入 seatHi bit30） |
| 结算图 1073741825 | 124 节点，未动 |
| 客户端 | **v6.78**（`BUILD_TAG`，deploy 模块登记含 `tetris_view_mpvote`，挂载 5 处） |
| Save/Temp | **`c670fe63fd66bd77`**（同 sha） |
| 注入前快照 | `.scratch/split-20261210/1073741834.v21-pre-inject.gil.bak` |

命令（Win11）：
```bash
# 服务端注入（批量子图，按各 GIA graph id 回写 1827/1826）
GSTS_LOCALLOW_DIR=C:/Users/Administrator/AppData/LocalLow node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts
# 客户端部署（⚠ 必须带 QXQY_SIMULATOR，否则 build.mjs 找旧 Linux 路径报 ERR_MODULE_NOT_FOUND）
QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' GSTS_LOCALLOW_DIR='C:/Users/Administrator/AppData/LocalLow/miHoYo/原神' node qxqy/deploy.mjs --device --map 1073741834 --uid 110170759
```

## 5 二轮真机验证清单（用户）

1. **重启试玩**（正在运行的试玩不会热更 Lua；编辑器需重新加载地图）。
2. **回主页投票**：局内点右上「请求回大厅」→ 自己屏出现「已请求回大厅 / 等待队友同意… / [取消请求]」；**对方屏应弹出「队友请求回大厅 / [拒绝][同意]」**；同意 → 双方一起回大厅；拒绝/取消 → 面板收起并提示。
3. **结算退出**：结算页点「再来一局」或「回主页」→ 同样弹面板、双方同意才回大厅（不再单方面把人带走）。
4. **移动端文案**：大厅第二步屏与对局准备闸，移动端应显示「屏幕按钮：左/右 移动 · 缓降 · 锁定」这类按钮名，不再出现 W/G/Z/空格/回车。
5. **准备闸技能**：进入 PLAY 后按 Z（移动端点技能键）应能试放一次（闸期能量已充满），正式开打后回到 0 充能。
6. **移动端首次点准备**（反馈 1）：若仍无反应，这轮日志会有：服务端 `lobby-ready-nobody`（= 动作到了但身份没解析）或什么都没有（= 客户端没发）；客户端 PC 端 f23 会有 `lobby act id=...` / `lobby ready not-mine` / `mp prompt 还没到准备阶段` 一类的提示。**把这轮 .gia 给我即可定位。**

## 6 未闭合 / 风险

1. **反馈 1 的移动端根因未闭合**（无移动端日志）：已加 3 层兜底（守卫放宽 / 失败可见 / 服务端分桶打点），二轮日志可判。
2. **准备闸阶段的"镜像"**：设计仍是"本地演示、不联网"（PC 转方块不会同步到移动端）。当前只修了文案不清的问题，**没改成实时同步**——如果用户期望"闸期就同步"，需要把 host 的盘在 GATE 阶段也发（成本：提前开 hostTick + 处理"谁来操作"的语义），建议等二轮反馈再定。
3. **结算页两颗按钮都变成"回大厅"**：用户要求"全体同意"，所以「再来一局」也先回大厅再重开（多一步）。若用户希望"同意后直接再来一局"，需要在协议里加"目的"字段（kind=10 的 arg 区分 again/home）。
4. 移动端首次点准备如果是"热区没建/控件没绑"，本轮兜底可能仍不生效（仍无动作发出）——服务端 `lobby-ready-nobody` 也不会出现，二轮日志表现为"什么都没有"，届时需要在 `FN.lobbyApply` 加控件存在性打点。
