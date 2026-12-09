# HANDOFF 2026-12-10（第二轮真机）多人试玩「不合格」：逐帧问题总清单 + 修复交接

> @status: active（2026-12-10 01:2x，lead 交接；**下一会话从这里开工，不要再靠猜**）
> 版本现场：客户端 **v6.76**（BUILD_TAG 12-09 21:10 aa102089）/ 服务端图 **v1.2**（1289 节点/21 变量）
> 用户判定：**不合格**，原话：「主流程还是不通。简直就是写了一堆 bug……我直接录制了视频，你可以看到 pc 和移动端的完整试玩。每一个画面你都能看到……多到我想骂人了。」并补口径：
> **「主流程指的是，作为用户，完整的游玩了这个关卡，并且可以正常回到主页，全程没有卡点和 bug。而一个完整的游戏，除了基本的，还有优美的动画，特效，有趣的玩法，等等。」**
>
> 本文件 = 两段录屏 **逐帧（2s 抽帧）+ f22/f23 日志 + 代码** 三面对拍的结果，共发现 **26 条问题**（P01–P26），每条都有时间戳/日志行/代码指针/验收判据。修复完成前，任何"已修好"的说法都不成立。

---

## 0. 一句话结论

大厅四步与服务端 1Hz 本体是通的，但**从"进准备闸"开始全线崩**：
① 准备闸期间游戏已经在跑（PC 端闸期得分 0→214），闸关掉的同一帧又被重置回 0；
② 移动端（旋转手）进局后镜像 60s 不更新、按键无效；
③ 未入座的玩家被误标「观战席·只能看不能操作」，导致 SEAT 靠 30s 超时自动补齐；
④ 局中「回主页」直接掉单机标题（设计要求回大厅 VOTE），两端各自退出、服务端还停在 RUN；
⑤ 移动端闸/局内出现**两套控制簇**且旋转手有移动键；单机 HUD/结算按钮泄漏进 MP 屏；
⑥ 一堆控件/字体/结算探针错误 + 结算上报 0 分。
用户要的"完整玩一关并正常回主页"目前**任何一条路径都走不到**。

---

## 1. 「主流程通过」严格判据（用户口径 → 可验收表）

> 验收 = 一个人从进关到离开，能按设计意图玩完，全程不需要"绕/重开/忍"；再加质量层（动画/特效/音效/玩法趣味）。

### A. 流程层（任一不过 = 主流程不通）
| # | 环节 | 判据（双端都要满足） | 2026-12-10 实测 |
|---|---|---|---|
| A1 | 进关 | 自动进大厅、两端 ≤3s 看到同一阶段、不先闪单机标题 | ❌ PC t=20-22 先出单机标题（P26） |
| A2 | VOTE | 20s 可投、双端票数一致、结果与屏上一致 | ⚠️ 票面双端不一致（P12） |
| A3 | SEAT | 未入座者可自由认领/随机、双端同步、无观战误标 | ❌ 移动端被判观战（P04），靠 30s 自动补齐（P23） |
| A4 | READY | 逐人准备、看得到对方状态、全员就绪才 COUNT | ✅ 流程推进正确（文案口径见 P05） |
| A5 | COUNT→PLAY 闸 | 闸期双端冻结、按钮即时反馈、双方就绪即开 | ❌ 闸期在跑（P01）+ RUN 重置（P02）+ 反馈缺失（P08/P09） |
| A6 | 对局 | 双端一致（±1s）、角色权限正确、掉块/消行/技能正常 | ❌ 移动端冻结（P03）、控制簇重复/越权（P10） |
| A7 | 结算 | 双方真实得分、胜负归属、结算界面正常 | ❌ 上报 0 分（P20）；结算屏探针全失败 |
| A8 | 结算后 | 再来一局/回主页按设计走，不卡死 | ❌ 回主页掉单机标题（P06），退出不通知服务端（P07） |
| A9 | 全程 | 0 Lua 报错、0 探针失败、无"不知道下一步" | ❌ P20 一组错误；闸期困惑（P09） |

### B. 质量层（"一个完整游戏"必须补的）
| # | 项 | 现状 | 缺口 |
|---|---|---|---|
| B1 | 动画 | 方块下落/锁定/消行是逐帧跳变 | 缓动/锁定挤压/消行动画；渲染增量能力现成 |
| B2 | 特效 | view_fx（闪白/轻抖/光环）已写好 56 断言但 **T11 未接线**，对局屏没有 | 双端接进 MP 对局 + L2 出图 + 真机看 |
| B3 | 音效 | 单机有；MP 对局未接（落块/消行/技能/倒计时/胜负） | 按 game-sfx-kit 补齐 |
| B4 | 反馈 | 倒计时/就绪/开局没有动效+音效呼应；按钮无按下态 | 3-2-1 放大+音效；开打入场动画 |
| B5 | 玩法趣味 | 同盘多块/托住/垃圾行/技能没有"看得见的爽点"；对单元面板/名字牌缺失（P16） | 按设计逐项落地真机验证 |
| B6 | 信息设计 | 编号口径混乱（P15/5号/1号）、单机 HUD 混入（P11）、布局双端不一致（P19） | 统一口径 + MP 专属 HUD |
| B7 | 双端适配 | 移动端两套控制簇、角色越权、技能区压文字（P10/P14/P15） | 按角色出控件；触控热区回归 |

**纪律**：A 层逐条修，每修一条立刻**双端真机复测（重录两段视频）**；A 层全过后再逐项做 B 层。B 层每项必须有 L2 出图或真机录屏证据。

---

## 2. 证据与复现

| 证据 | 路径 |
|---|---|
| PC 录屏 | 桌面 `pc端-双人试玩`（无扩展名 MP4，1920×806，3:51）→ 已复制 `Desktop/pc-duo-try.mp4` |
| 移动端录屏 | 桌面 `手机端试玩录屏.mp4`（1280×576，4:06） |
| PC 日志（f22 服务端 + f23 客户端） | `<LocalLow>/miHoYo/原神/BeyondLocal/110170759/Beyond_Debug_Log/2026-12-10_00-44-43_3701_110170759.gia`（11MB；同一场） |
| 同晚另几轮 | `2026-12-10_00-37-29_3701`（20MB）/ `00-30-26_3701`（9.7MB）/ `00-12-21_3700`（0.6MB）→ 下一会话按"进关一次=一轮"切开对照 |
| 抽帧/拼板脚本 | `workspace/tetris/qxqy/video-sheet.py`（新增；见 §8） |
| 证据截图（本文件引用） | `workspace/tetris/docs/shots/t2-mp/bugs-20261210/01-*.jpg … 12-*.jpg` |
| ffmpeg | `C:/Users/Administrator/.dsh/tools/ffmpeg/bin/ffmpeg.exe`（已装到 see_now 查找路径；DSH 重启后 see_now 文件源可用） |

**时间对齐**：两段录屏起点不同，内容偏移约 **移动端 t ≈ PC t + 14~16s**（按同一阶段对齐）。PC 视频 t ≈ 日志秒 + 15±3s。
**关键 f22（服务端图）读数**：boot sec3；tick 1Hz 全程正常；votes sec10/11/14/17；**->seat sec18**；claim sec29、claim-ignored sec31、claim sec36；->ready sec36；ready-on sec41/46；->count sec47；->play sec49；playready-on **sec99/103**；->run **sec104**；末尾 settle-recv/settle-seat/settle-victory。
**关键 f23（PC 客户端）读数**：build v6.76 modules=52；`probe cell/hit fail guid=1073742105/2106 :: nil`（rec64/67）；`lobby open stage=1`（rec273）；`ui fail fontSize :: bad argument #2 (integer expected, got nil)`（rec575）；`mp gate role=1 slot=2`（rec579）；`mp gate ready=true`（rec907）；`mp reset boards`/`mp hints host`/`mp host start`（rec926-928）；`home arm/go via=btn`（rec2368/2389）→ `screen=title`；`settleBtn anchor=title/run hits=0`；`settle reported score=0 lines=0 playT=212 via=tap`。

---

## 3. 问题总清单（P01–P26）

> 每条格式：**现象（时间戳/截图）→ 日志 → 代码指针 → 假设 → 验收判据**。
> 截图编号对应 `docs/shots/t2-mp/bugs-20261210/`。

### P01【阻断】准备闸期间游戏已经在跑（闸没冻结）
- 现象：PC 闸从 t≈68 出现；t=86 起两盘开始掉块；**t=90 得分108、t=104 得分254、t=118 得分214/已填28**（见 03-pc-gate-running-score214.jpg、12-pc-gate-panel-closeup.jpg）。移动端 t=84-134 闸期盘面同样有块。
- 代码：`lua/main.lua:7920` `mpNoSim = FN.MP.S.isGate() or isMirror()`；`7929 if not skipTick and not mpNoSim then FN.tickInstance(d) end`（部署版里确实存在！）。**但还有第二条 tick 路径**：`main.lua:5599 autoTick`（只判 `guideStage ~= 0` 就 return）→ `5604 FN.tickInstance(dt)` —— 进关卡后 `guideStage` 是否仍为 0？标题演示（开局前 demo）一直在跑就会解释"闸期掉块+计分"。
- 假设（按优先级）：① 进 MP 时没有把 guideStage 置 1，标题演示一直在驱动 G[1]；② scr_mp 的 phase 不是 GATE（startRun 提前调过，闸层是残留 overlay）；③ 其它 tick 路径。
- 验收：闸显示期间记录 `phase/isGate/guideStage/mpNoSim`（每 0.5s 一点），并确认盘面逐帧静止；闸关闭同一帧才开始下落。

### P02【阻断】RUN 时把 30 秒进度重置掉
- 现象：t=120 闸仍在（得分214/已填28）；t=121 闸消失，盘面清空、得分0/已填0（04-pc-run-start-reset.jpg）。移动端 RUN 后也从头开始。
- 代码：`scr_mp.startRun()` → `env.resetForRun`（main 侧重开两盘）；说明 RUN 前那段是**真在玩**的进度。
- 假设：P01 的后果（闸期先跑 + RUN 重置）；也可能 resetForRun 被调了两次（startRun 重入）。
- 验收：闸期冻结（P01）后，RUN 时只 reset 一次且盘面从空开始、无残留；日志 `mp reset boards` 每局只出现 1 次。

### P03【阻断】移动端（旋转手）进局后镜像 60s 不更新
- 现象：移动端 t=136 闸关后进局；**t=136–196（60s）两块盘与 HUD 完全不动**（得分0/已填0，10-mb-ingame-frozen.jpg），按 ◀/▶/旋转 只有按钮高亮、盘面无变化。PC 同时段盘面/得分正常上涨。
- 代码：发送 `scr_mp.lua:371-420`（HOST 才发）、接收/应用 `scr_mp.lua:546-650`（MIRROR）、客户端发 `main.lua:6257 FN.mpSend`、监听 `main.lua:6059 RegisterServerSignalHandler('tetris_mp_msg', FN.onMpRelay)`、服务端中继 `examples/tetris-lobby/src/graph.ts .onSignal(Signal.tetris_mp_msg, ...)`。
- 假设：① host 没发（phase 不是 HOST / 发送条件被 ready 卡住 / 只发 diff 且首包 FULL 丢了）；② 服务端中继没转发（10 参上限、from 过滤、信号 id）；③ mirror 收到没 apply（boardId 映射/回调未接）；④ mirror 的 update 没被主循环调用。
- **必须加打点**（P03 是本轮最大盲区）：host 每 10 帧 `mp send seq/kind`；server 中继 `mp relay from seq kind`；mirror `mp recv seq/kind` + `mp apply boardId rows`；mirror 每 5s `mp lag seq`。
- 验收：host 落一块 → mirror ≤1s 同块；seq 缺口有 resync。

### P04【阻断体验】未入座玩家被误标「观战席 · 只能看，不能操作」，无法认领
- 现象：移动端 t=50-58 显示「你的位置: 对1·旋转手」（还没坐！），t=60-66 变成「你的位置: 观战席 + 观战中·只能看，不能操作」，但 P12 行仍是「★ 空」（可认领）——提示与可操作性自相矛盾（08-mb-seat-role-beforeclaim.jpg）。
- 日志：PC 侧 `lobby-claim` sec29、`lobby-claim-ignored` sec31、`lobby-claim` sec36；服务端 ->ready sec36（座位靠自动补齐，SEAT 花了 18s+）。
- 代码：`lua/tetris/view_lobby.lua:760-776`——`o.spectator` 优先；否则 `not seatFound and stage>=2 and anySlot → spectator=1` 的启发式；`lr/tetris/scr_lobby.lua` 传 o.spectator 的来源（服务端每人一份 ASSIGN / tetris_assign 的读取）。
- 假设：① 服务端没给未入座者推 ASSIGN（或推送了客户端没解）；② 启发式把「还没选」判成观战；③ 观战标记同时禁用了座位热区与「随机分配」。
- 验收：未入座且本局有余槽 → 显示「请选择位置」且可点；只有服务端明确观战/槽满才观战；SEAT 不再靠 30s 超时。

### P05【UI】未入座时的「你的位置」乱跳：先猜角色、再变观战
- 现象：PC t=36–44「对1·旋转手」→ t=48 起「对1·行动手」；移动端 t=50–58「对1·旋转手」→ t=60「观战席」。
- 代码：同上 view_lobby 的 me 组装（seatFound 前用默认 pair/role）。
- 验收：未入座显示「未选择」；入座后角色才出现且不再变。

### P06【设计冲突】局中「回主页」= 回单机标题，不是大厅
- 现象：PC t=171 仍在局中（得分2/已填28），t=172 变成「方块大战」单机标题（06-pc-home-to-title.jpg）；移动端 t≈197-198 同样掉回单机标题（11-mb-home-to-title.jpg）。
- 日志：`home arm via=btn`（rec2368）→ `home go via=btn`（rec2389）→ `screen=title`。
- 代码：`main.lua:4587 FN.homeRequest` → `FN.exitToMenu()`（4592）。
- 设计真源：`docs/multiplayer-rules-v1.md` §14.5「回主页 = 回本局大厅投票屏（LOBBY_VOTE），不是单机标题屏」。
- 验收：MP 局中回主页 → 大厅 VOTE（两端一致）；大厅里回主页才回单机标题（或二次确认）。

### P07【流程】退出不通知服务端，另一端永久冻结
- 现象：PC 回主页（t=172）后服务端仍 RUN（f22 到末尾才有 settle-recv）；移动端随后 t=136→196 一直冻结，直到用户自己回主页。
- 代码：`FN.homeRequest` 没发 SETTLE/LEAVE；`scr_mp` 无 leave 包；服务端 RUN 只等 SETTLE。
- 验收：任一端离开 → 服务端收到 LEAVE/SETTLE → 另一端收到「队友已离开」并回大厅/结算，不冻结。

### P08【闸】双方就绪显示不对/不反馈
- 现象：PC t=118 显示「队友 P5(旋转手)·已准备 / 已准备 1/2 人」，但**自己的按钮仍是「我准备好了」**（不是「取消准备」）（03 截图）；移动端 t=132 显示「已准备 1/2 + 取消准备」。f22 有 playready-on sec99/103 两次。
- 代码：`scr_mp` gateModel（`myReady=readySlots[mySlot]`、`mateReady=readySlots[oppSlot]`）；刷新频率 1Hz（等 server push）。
- 假设：① 自己那一位的 slot 映射错（行动手/旋转手的 mySlot 对调）→ 显示的是对方；② 按下后模型要等下一拍 server 才变，中间无反馈；③ 两次按下把位翻回 off。
- 验收：按下瞬间按钮变「取消准备」+「已准备 1/2」；两位都按后 1 帧内变 2/2 并开打；日志打 `gate my/opp slot readyLo`。

### P09【体验】准备闸平均等 50s，且「两屏已就绪」与「0/2」矛盾
- 现象：PC 闸 t=68 出现、playready sec99/103 → 开打 t≈121（≈53s）；移动端 t=80 出现、t≈130 才按。闸文案「两屏已就绪 · 全员准备好后正式开始」与「已准备 0/2 人」同屏矛盾（12 截图）。
- 代码：`view_mpplay.lua` 文案与 `main.lua` 闸渲染。
- 验收：文案改「全员准备好了吗？」；按钮点击即时反馈；超过 10s 未满加提示（音效/闪烁）；不用等 1Hz。

### P10【阻断UI】移动端闸/局内出现两套控制簇 + 旋转手越权
- 现象：移动端 t=80–196 屏幕上同时出现两组按钮：左下「暂存/旋转 + ◀/▶」，右下「暂存/旋转 + 缓降/锁定」（09、10 截图）。而身份是**旋转手**（闸文案「你是旋转手 P15 · W 旋转 / G 暂存 / Z 技能」），不应有移动/软降/硬降。
- 代码：`main.lua` 的 UI4 移动端控件层（两套控件来自不同路径：单机 MP 混合）+ `scr_mp` 的 `env.setHints('mirror'/'host'/'solo')` 未互斥。
- 验收：MP 局只出现一套按角色裁剪的控件（旋转手=旋转/暂存/技能；行动手=移动/软降/硬降）；镜像端即使点移动也不产生本地效果（或直接隐藏）。

### P11【UI】单机 HUD/按钮泄漏进 MP 屏
- 现象：PC 与移动端大厅/闸/局内都有：左上「角色」、右上「结算·可结算 / 回主页 / 说明」、左上角「得分/消行/等级/已填/最高」、右侧「AI 盘」面板；「结算·可结算」在闸期 t≈132 已变绿（2 分钟门槛在跑）。
- 代码：`main.lua` 单机 HUD 绘制与结算闸（TMZ）没有按 MP 状态关闭；MP 屏沿用单机 render 层。
- 风险：闸期误触「结算」可能结束整局（全房间）。
- 验收：MP 屏隐藏单机 HUD/结算/角色/回主页（或改成 MP 专用按钮且二次确认）；结算按钮只在设计允许的阶段出现。

### P12【大厅】VOTE 票面双端不一致 + 文案不对
- 现象：PC t=30 coop 1/2 → t=32 pvp 1/2；移动端 t=44 coop 1/2 → t=46 pvp 1/2 **但 coop 变 0/2**（服务端最终是 1:1 平票，07 截图）。两端都从未显示 2/2。
- 另：合作卡副标题「玩家共守一塔 · 落单者观战」用词不对（盘/塔混乱）；对抗卡「蓝红各一块盘 · 2 人 1v1 / 4 人以上组队」需要按 1v1 定稿再统一（01 截图）。
- 代码：`view_lobby.lua` VOTE 卡与 votes 读帧、`core_seatwire` 版本栅栏、`scr_lobby` 读帧。
- 验收：同一 tick 双端票数一致（≤1s 误差）；文案走 config.COPY 单一来源并过用户口径。

### P13【视觉】闸期单机数据与 MP 数据混显
- 现象：闸期同时显示「得分214/已填28」（单机演示盘）与「已准备 0/2」；顶部「最高0」也在。
- 验收：闸屏只显示 MP 需要的字段（角色/队友/就绪/倒计时/操作提示），不显示单机得分/最高/AI盘。

### P14【移动端布局】AI 盘统计在左侧、技能区压在盘中间
- 现象：移动端局内「最高 0 / AI 盘 得分0…」排在屏幕左缘（离右侧 AI 盘很远），技能「纳西妲 蓄能0%」图标在两盘正中间（10 截图）——PC 的技能区在左下、AI 统计在右侧。
- 验收：双端布局一致（或明确移动端适配方案）；技能区不压盘/不压文字。

### P15【移动端】闸按钮被技能提示文字遮挡
- 现象：移动端闸 t=80–134，「纳西妲 就绪或按回车 / 蓄能0%」叠在「我准备好了」按钮与进度条上（09 截图）。
- 验收：闸期隐藏技能区或把它移出闸面板区域；点按钮无遮挡。

### P16【表现层缺口】对单元/名字牌/方块标签没接
- 现象：MP 对局屏没有任何玩家/对手标识（只有「AI 盘」），设计要求对单元面板（充能/技能）、名字牌、方块上 P12 标签（view_pair 84 断言已写好但 T11 未接线）。
- 验收：对局屏出现对单元+名字牌+标签，双端可见；L2 出图 + 真机。

### P17【规格】玩家盘列数与设计不符
- 现象：coop 2 人局玩家盘仍 10 列，与 AI 盘同宽（05、10 截图）；设计 v8 §2 写「玩家屏这一块棋盘的列数随合作玩家数增加（例：10 → 12）」。
- 验收：按设计确认 2 人 1 对的目标列数并在双端一致；或用户裁决维持 10 列（记录口径）。

### P18【结算闸】「结算·可结算」在闸期就绿
- 现象：PC t≈132 / 移动端 t≈132 起顶部「结算·可结算」变绿（12、07 截图）；局内任何时刻点都会结束关卡。
- 代码：`main.lua` TMZ 结算闸（满 2 分钟可主动结算）没区分 MP/单机。
- 验收：MP 局中禁止单人结算（或改成"请求结算"需双方确认），且不泄漏在闸期。

### P19【HUD】双端 HUD 布局不一致
- 现象：PC 得分 HUD 在左上、AI 盘统计在右；移动端得分 HUD 居中、AI 盘统计在左。验收：同一信息结构（或文档化差异）。
- **P19 备注**：这条属于 B 层，先记。

### P20【错误】一组客户端错误/探针失败
- 证据（f23）：`probe cell fail guid=1073742105 :: nil`（rec64）、`probe hit fail guid=1073742106 :: nil`（rec67）、`ui fail fontSize :: bad argument #2 to 'fontSize' (integer expected, got nil)`（rec575）、`settleBtn anchor=title hits=0`（rec2415）、`anchor=run hits=0`（rec2533）、`settle destroy n=0`（rec2390/2982）、`settle reported score=0 lines=0 playT=212 via=tap`（rec3179，实际 PC 盘得分>0）。
- 代码：`lua/tetris/widgets.lua:27`（trySet 兜底打 ui fail）；probe/TPL_GUIDS 与 `qxqy/deploy.mjs --calibrate`；结算上报读的盘/字段（`main.lua` settle 上报）；`view_settle` 销毁与按钮锚点。
- 验收：真机复跑 0 条 `ui fail`/probe fail；结算上报双方真实得分；结算屏按钮可点。

### P21【时序】boot 前动作被丢
- 现象：f22 `lobby-action-nobody` @sec1（boot 在 sec3）。客户端一进关就发 ACK/hello。
- 建议：客户端等首次读到 stage≥1 再发；服务端动作处理容忍 boot 前请求（缓存/重试）。
- 验收：日志 boot 前无动作类打印；ACK/认领/准备零丢失。

### P22【体验】移动端加载比 PC 慢 ~20-40s，进关期看不到等待说明
- 现象：移动端 t=0-18 世界、t=20 出现「试玩准备」弹窗、t=22-40 加载/星轨；PC t=5-18 就进图。移动端进入大厅时 PC 已在 VOTE 中段。
- 代码/设计：VOTE 窗口/晚加载者处理（voters 快照）已存在，但**进关加载期没有 UI**（只有一个星星）。
- 验收：加载期显示「正在进入房间…（等待其他玩家）」；移动端进大厅后能完整看到 VOTE 或自动补票；SEAT 不算"迟到惩罚"。

### P23【流程】SEAT 靠 30s 自动补齐，大厅总耗时 36s+
- 现象：服务端 vote 结束 sec18 → ready sec36（18s），其中一半时间在等座位（移动端无法认领 P04）。
- 验收：P04 修好后正常认领，SEAT ≤10s；自动补齐只做兜底且界面提示。

### P24【闸】就绪状态跳变（1/2 → 开打）
- 现象：PC 只在 t=118 看到 1/2，下一帧就 RUN（t=121 已进局），没有 2/2 的可见反馈。
- 验收：2/2 → 倒计时/开打过渡动画，至少可见 0.5s。

### P25【一致性】回主页二次确认只在单机生效
- 现象：单机 t=216/230 顶部出现「再按一次」（二段确认）；MP 局中 t=171 一次点击直接掉标题。
- 验收：MP 回主页也走二次确认（或明确设计：MP 直接回大厅投票）。

### P26【进关】先闪一下单机标题屏
- 现象：PC t=20-22 出现「方块大战」单机标题（带演示盘）→ t=24 才弹大厅；移动端不闪（加载慢直接进大厅）。
- 假设：大厅自动开屏前 title 正常渲染；2 人时应当直接从加载→大厅。
- 验收：进关后直接进大厅（或明确短暂过渡），两端一致。

---

## 4. 已确认正常（不要推翻）

- 服务端大厅图 v1.2：1Hz tick 全程无丢拍；阶段机 VOTE→SEAT→READY→COUNT→PLAY→RUN 推进正确（f22 sec3→104 全有打点）。
- 大厅 UI 四屏能出、能点、能翻页；VOTE 20s、逐人就绪、SEAT 认领/拒绝、COUNT 3s、闸角色文案（行动手/旋转手键位）都正确。
- PC 主机端进局后本地模拟、AI 盘驱动、得分/已填增长正常（t=121-170），技能充能（纳西妲 18%→23%）在跑。
- 单机全部模式（休闲/AI 对抗/双人对战/双人合作/角色档案/手册/胜利）在移动端都正常。
- 版本/部署链：v6.76 双址同 sha、1289 节点回读、CLI 自动备份均正常。

---

## 5. 修复顺序（依赖）

1. **P01+P02+P08（闸语义与反馈）**：先让闸真冻结、RUN 只重置一次、按钮即时反馈——这是 A5/A6 的地基。
2. **P03（镜像同步）**：先加打点（host/server/mirror 三处），再定位；修完双端录屏验证。
3. **P04+P05（SEAT 观战/角色标签）**：小改动、用户直接感知；连带 P23 缩短大厅。
4. **P06+P07+P25（回主页与退出协议）**：MP 回大厅、退出通知、二次确认。
5. **P10+P11+P14+P15（移动端控件与 HUD 隔离）**：按角色裁控件、MP 专属 HUD、技能区避让。
6. **P20（错误/探针/结算）**、P12（VOTE 显示）、P13/P16/P17/P18/P19/P21/P22/P24/P26。
7. B 层（动画/特效/音效/玩法）在 A 层验收后逐项做。

**每一步验收**：L0（`node qxqy/run-l0.mjs`）→ 相关 L1 → 真机双端（编辑器重新加载地图 + 两端停止/重开）→ 读最新 .gia（f22 前 30 秒门禁 + f23 打点）→ 自己先看双端录屏帧（`qxqy/video-sheet.py`）→ 再报。

---

## 6. 运行/工具/命令

```bash
# 抽帧 + 2s/4s 拼板（见 qxqy/video-sheet.py；产出 .gsts/video/{pc,mobile}*-sheets/）
cd <hostRoot> && node scripts/py.mjs workspace/tetris/qxqy/video-sheet.py
# f22 服务端 print / f23 客户端 Lua
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log.py <log.gia> text
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log.py <log.gia> lua
# 帧值（看 readyLo/votes/seat）
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log_query.py <log.gia> frames \
  --out <dir> --gil <map.gil> --graph 1073741827 --sec 95:105 --max-records 20
# 部署（注入授权已有；改 mapId/删档仍须用户确认）
GSTS_LOCALLOW_DIR='C:/Users/Administrator/AppData/LocalLow/miHoYo/原神' node qxqy/deploy.mjs --device --map 1073741834 --uid 110170759
# 服务端图注入（CLI 的 GSTS_LOCALLOW_DIR 到 LocalLow 根）
GSTS_LOCALLOW_DIR='C:/Users/Administrator/AppData/LocalLow' node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts
```
- 自动备份：`<LocalLow>/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/.gsts/backups/`
- DSL：helper/循环回调内 plain `if` 已封（编译报 `GSTS-DSL-PLAIN-IF-SWALLOWED`）；新逻辑一律显式 `f.doubleBranch`。

## 7. 纪律（这轮为什么被打回）

- 用户直接拿**双端录屏**验收：任何"我觉得应该没问题"都会被当场打穿。修复后必须**自己先逐帧看双端录屏**再交。
- 四层证据：模型仿真 / L1 / 真图 trace(f22 帧值) / 真机双端；前两层不得写成"流程通过"。
- 移动端拿不到 .gia ⇒ **打点必须双端可见**（服务端图 print 在主机 f22；客户端 f23 只有 PC）——所以 P03 先加打点再修。
- 改完必须真机双端复测（编辑器**重新加载地图**；两端停止/重新开始；同轮录屏两段）。

## 8. 未验证 / 待裁决

- **1v1 对抗（v6.76 新增）本轮完全没测到**（这场是平票→合作）；A 层修完要单独测 1v1（每人一块盘、对手盘镜像、顶死判负）。
- P17 玩家盘列数、P11 MP 屏要不要保留「说明」等按钮：需要用户口径。
- 移动端「试玩准备」弹窗（t=20）属启动器层，不归本工程。
