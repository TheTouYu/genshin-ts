# v6.51 交付说明（2026-11-30 晚 · 试玩反馈 3 条）

> 状态：**已于 2026-11-30 23:43 部署 v6.59**（`47e3a2ec39c54d4f`，Save=Temp，`check-modules` DIFF 0）。此前 22:19 部署 v6.51（`d1009314`）、22:25 地图被编辑器/游戏回写为 `ff40813b`（内容一致、仅版本戳缺 `日期+sha`）。**v6.59 的真机行为仍未验**。
> 证据层级：无头 `272/272`（`tpl_contract` 仍是 Windows `ls` 环境红）＋ 模拟器 2400×1080 四态出
> 图 `docs/shots/probe-take-fix7/skill-1x.png`。

## v6.58 增量（同日晚，用户追加 3 条）

| # | 要求 | 改动 |
| --- | --- | --- |
| 1 | 中间倒计时数字小一点 | 数字字号 `f(36)` → `f(28)`，颜色随透明一起变淡 |
| 2 | 倒计时 = 满能量外观「透明度调低 + 多一个倒计时」，能量特效/水位照常涨 | 新增 `countdown = chg and (st=='take' or st=='cd')`：盘面/字/水位/水位线用同一套满能量配色但 alpha≈0.6；盘内亮环保留；**外环 = 能量比例**（与满能量同一口径），倒计时只由数字承担；不加额外发光（第一版加 0.30 光晕后像变亮，已回退） |
| 3 | 技能 60 点满 | `NUM.CHARGE.MAX 100→60`；新增 `NUM.energyCapOf(role)`（充能型 60 / 其它 100），`addEnergy`、`skills.tick`、`core_skills.tick` 统一走它；非充能角色仍 100 |

验证：`view_skill_test` 61/61（新增 H8/H9/H10 覆盖半透明盘面/水位/字号）、`skills_test` 272/272、
`core_skills_rules_test` 281/281、全量 `37/38 files green`；模拟器 `sync-v730` 读数：施放后环/水位同时
0→0.0167→0.0333→0.05→0.2667，cd 保持 0.2667，状态「冷却 7 · 蓄能 27%」；F9 两次到 60 打 `full=true`。

## v6.59 增量（同日晚 23:4x，用户试玩反馈 2 条）

| # | 要求 | 改动 |
| --- | --- | --- |
| 1 | 「积少成多」仍反复弹出 | 根因：v6.51 的闸门只在**记账前**查一次完成，只挡「已完成之后」的增量；**完成那一局里第 1..9 行每笔仍会推一张卡**。改为「记账后再查一次」：`tally` → `queryIfAchievementIsCompleted` → 刚达成才推卡（`ach-done-now`），未达成只记账（`ach-progress-only`）。日志铁证：23:08 一局 4 次 `ach sent id=3` 全部紧跟 `toast show id=3`、全日志 0 条 `ach-done-skip` |
| 2 | 主页「俄罗斯方块」改「方块大战」 | `main.lua` 两处 `topBanner`、`view_title.lua` 的 `bigDefault`、`flow_test.lua` 夹具；成就「极致成就」名仍由编辑器成就页配置 |

验证：`graph` 重编 `--noinject` exit 0，IR 断言 `queries=4 branches=4 changes=2 toasts=4 skip=2 doneNow=2 progress=2`、节点 **124**（<2000）；
无头全量 `37/38 files green`（唯一红仍是 `tpl_contract` 的 Windows `ls`）。

部署：23:43 干跑 `CANDIDATE PASS`（`beforeSha ff40813b913d4bda` → `candidateSha 47e3a2ec39c54d4f`，changed 3：`main_1/main_2/view_title`）→ `--write` READBACK PASS
（`afterSha 47e3a2ec39c54d4f`，registry 44 / external 44）→ Save=Temp=`47B029D9…`（1,972,404 B）→ `check-modules` **DIFF 0**；
地图里已能读到 `ach-done-now` / `ach-progress-only` / `ach-single-done-now` 与 6 处「方块大战」。

## 改了什么

| # | 反馈 | 改动 | 关键位置 |
| --- | --- | --- | --- |
| ① | 释放完大招后进度条不动；这期间获得充能也没有按能量比例渲染；倒计时结束变成「满盘无字」 | 三件事：**(a) 填充双通道**——渲染层不再只调 `SetFill*`，先写官方读写字段 `fillType` + 方向 + `fillAmount`，再调方法，每种模式首次打一行 `fill …` 回读日志；**(b) 水位（能量比例）三态可见**——旧 `chargeShown` 把代打/冷却都排除，代打期间 AI 攒的能量完全看不见，现在只要充能角色就画；**(c) 水位画在按钮之前**——旧顺序水位压住倒计时数字，这就是「图二没有数字」的来源 | `platform.lua` `P.fill`、`render.lua:112-128`、`view_skill.lua` 1103-1148 |
| ① 附 | 外环口径 | **v6.58 起充能角色统一按能量**（就绪/代打/冷却都是 `enRatio`），与满能量同一口径；非充能角色仍「代打环 = 剩余时间、冷却环 = 剩余冷却」。能量比例同时由圆内水位承担。代打态轨道色压暗（`(120,96,140)`），0% 与 100% 一眼可分 | `view_skill.lua` 1187-1209 |
| ① 附 | 冷却中满能量文案 | 冷却里不能施放，就不说「可释放」：PC「冷却 x 秒 · 能量已满」/ 手机「冷却 x · 蓄能已满」 | `copy.lua`、`view_skill.lua` |
| ② | 移动端「回主页」点一次变长（PC 正常） | 根因不是按钮变宽，是**移动端遗留结算键 `act.home`（208×64）叠到导航键（116×56）同一位置**：`U.reapply` 只跑 `applyButtons` 不跑 `parkActs`，而首按改键名正好只调 `reapply`。修法：按钮建时记 `group`（p/n/a），`applyButtons` 按组查表不再跨组合并 byId；`reapply` 末尾补 `parkActs` | `ui.lua` `makeBtn`/`applyButtons`/`U.reapply`；回归用例 `tests-lua/home_act_overlay_test.lua` |
| ③ | 成就反复被触发（积少成多） | 见「v6.59 增量」：v6.51 的**记账前**闸门不足以挡住完成局里的 1..9 行，v6.59 改成**记账后**再查一次、刚达成才推卡 | `examples/tetris-settle/src/graph.ts` 座位分支与单人分支 |

## 验证到哪一层

- **结构层**：`view_skill_test` 1/1、`home_act_overlay_test` 8/8（旧 `ui.lua` 下 H1b/H4 红，证明用例有判定力）、
  全量无头 `272/272`；成就图编译经 `dist` CLI 重编，IR 断言 `queries=[74,109] changes=2 gatedBranches=[75,110] nodes=116` PASS。
- **模拟器层**：`sync-v728` 存档（改完 Lua 必须重跑 `sync-save.mjs`，否则探针读到的是存档里嵌的旧源码——
  本轮踩过一次）四态读数：代打环 0.994→0.946→0.514→0.038（按剩余时间递减）、水位 0→0.02→0.16（按能量上升）、
  cd 环 0.246、水位 0.16，倒计时数字全程在白字层可见。
- **行为层（真机）**：未验。

## 真机核验清单

1. **①** 观战 AI 代打 10 秒：整个按钮比满能量时**淡一档**（不是变亮），中间有小数倒计时；圆内水位随 AI 消行往上爬、外环保留按能量比例；数字全程可见、不被水盖住。
2. **①** 代打结束进冷却：外观仍比满能量淡，环/水位保持能量比例（不再按冷却时间缩），状态行报「冷却 x · 蓄能 y%」；满能量时文案是「能量已满」，不出现「可释放」。
2.5 **技能阈值**：F9 按两次就应报满（60 点），第三次是空操作；施放后能量清零。
3. **②** 手机对局屏点一次「回主页」：胶囊宽度必须与「说明」一致（≈116×56），键名变「再按一次」；
   再点一次回标题页。若再变长，按 F8 把 `ctl <id> px= py= w= h=` 发回来。
4. **③** 已拿过「积少成多」之后再消 10 行：**不应再弹卡**（日志 `ach-done-skip`）；进度未满的局里，卡只在**刚好做满那一行**弹一次
   （日志 `ach-done-now`），中间每行是 `ach-progress-only`。若仍在同一局里连弹，说明「记账后同拍读值」在引擎里返回旧值，需改级别变量镜像方案。

## 已知未闭合

- ① 的**真机填充**仍待验证：若真机日志里出现 `platform fail set:fillType …` 或 `fill r360 … ft=Unused`，
  说明设备端不支持属性通道，需要改「刻度环」兜底画法（把 360° 弧拆成 12 段可见性开关，主创 v6.37 的老方案）。
- ② 的真机模板可能对胶囊再做放大（D59 曾量到 276×102），所以清单第 3 条要量宽度而不是只看形状。
- ③ 若「积少成多」在**同一局**里仍弹多次，说明客户端 `FN.achLinesTake` 的封顶在真机路径上没走到（另查）。

## v6.61 增量（2026-12-01，双人模式说明页）

| # | 反馈 | 改动 | 关键位置 |
| --- | --- | --- | --- |
| ① | 双人模式底栏提示没有 P1/P2 的释放技能键 | 常驻提示补 **P1 `Z 技能` / P2 `/ 技能`**（coop 同样补），双人/合作串字号 22→18（最长的两条，降一档给宽度留余量） | `lua/main.lua` `showPersistTip` |
| ② | P2 的说明文字被棋盘压住（层级不对） | 根因是**窗口 resize 后 `CANVAS_H` 变了，但实例横幅还停在 build/startRun 算的旧 y**上 ⇒ 底栏滑进棋盘区，服务端 textbox 层级更低就被格子吃掉。新增 `FN.repositionBanners()`，`layout()` 每次按新画布重算顶/底横幅的边距锚 | `lua/main.lua` `FN.repositionBanners` + `layout` |
| ③ | 点「说明」再退出，准备屏文字全部消失且刷新不出来 | 说明页打开时 `syncStage` 每帧清空 HUD 文本，关页后**只有 `renderHud` 每帧重写的那几项能自己回来**；准备态键位卡/中缝提示/底栏是一次性写入 ⇒ 永久空白。修法：写文本时记**影子账本** `TEXT_LAST`，浮层打开前 `capture()`、关页后 `restore()` 按账本写回；值归快照，位置/可见性仍归 `syncStage` | `lua/tetris/platform.lua` `P.textSnapshot`、`lua/main.lua` `TEXT_LAST` / `FN.textSnap` / `FN.syncStage`；用例 `tests-lua/platform_test.lua` P8.1–P8.6 |

**验证到哪一层**
- 结构层：`platform_test` 21/21（P8.1–P8.6 覆盖「空串也恢复」「账本没记过不编造」「textbox 缺失时写实例份」）；
  全量无头 `37/38 files green`（唯一红仍是 `tpl_contract` 的 Windows `ls`）。
- 模拟器层：`sync-v738` + `.scratch/tetris/probe-help-restore.mjs`，双人合作/双人对战各跑一遍
  「进准备屏 → H 开说明 → H 关说明」：keyA/keyB/hint/botBanner/topBanner **全部恢复**；
  出图 `docs/shots/probe-help-restore*/`。
- 行为层（真机）：未验。

**真机核验清单（v6.61）**
1. 双人对战局内底栏：应出现「P1：… · **Z 技能** ｜ P2：… · **/ 技能**」，且 P2 整段在棋盘下方、不被格子压住。
2. 准备屏按 H 开「说明」再按 H 关：键位卡、中缝提示、底栏、顶部「双人对战 · 准备开始」都应**原样回来**。
3. 若仍缺字，按 F8 把 `ctl <id> px= py= w= h=` 发回来——那说明是实例位置/可见性问题，不是文本值。

**已知未闭合（v6.61）**
- 「P2 被遮挡」只在代码层解释为 resize 后横幅旧坐标；若真机在**未 resize** 的首屏也压，需要再看 F8 几何。
- 技能列 `sk1name/sk1state` 的值不经过 `setText`（由技能区渲染层直写实例），影子账本恢复的是它们最后一次 `setText` 的值；实际由每帧渲染覆盖，暂无观测问题。

### 同族审计（2026-12-01，用户追问「有没有检查游戏可能出现的同类型问题」）

**方法**：新增 `.scratch/tetris/probe-overlay-audit.mjs`，把「浮层开→关」跑成四组，比较 14 项 HUD 文本的前后值：
① 准备屏开/关说明、② 准备屏开/关角色档案、③ 局内开/关说明、④ 局内开/关角色档案。

**发现（重要）**：首版 `restore` 把「空快照」也写回，于是抹掉了 **`holdLab` 的「暂存」**——这个标签是构建期**直写实例**（`HUD_INST.holdLab.text='暂存'`），不走 `setText`，账本里没有值，恢复时被写成空串。四组审计里三组报 `LOST holdLab`，属于**修 bug 引入的新 bug**，被审计抓住。

**修法（v6.61 final）**：
- `P.textSnapshot.restore` 只写回**非空**快照并返回写入条数（`0` 表示没有可恢复项，不误写）；空值本来就被清屏清过，不需要恢复。
- `HUD_INST.holdLab.text='暂存'` 处同步写 `TEXT_LAST.holdLab`（让直写标签也进账本）。
- `platform_test` P8.4/P8.5 改为「空串跳过、不抹实例里直写的标签」，P8.2/P8.6 校验返回条数。

**结论**：四组全 PASS，日志 `textsnap restore n=10 / 8 / 8`，`holdLab` 保持「暂存」。全量无头 `281/281`（另一套 `272/272`）、`37/38 files green`。
同族归位：14 项里其余 13 项都经 `setText` 写、天然进账本；`toast`/结算层/标题页不在 `hideAll` 名单内，由各自生命周期管理，不受这条通路影响。

## v6.62 增量（2026-12-01，浮层遮挡改为「挪走文字层」）

**v6.61 第③条的「影子账本 + 快照回放」已整体删除**（`P.textSnapshot`、`TEXT_LAST`、`FN.textSnap` 均不再存在）。理由是它没触及本质：
- 文字有四种写入者（build 期直写、startRun 一次性写、每帧 renderHud、事件提示），「只在 write 时记账」必漏一类——`holdLab` 就是被审计抓到的漏网，空快照写回反而抹掉它；
- 回放会复活**过期瞬时文案**：局内关说明后，把「四消 +800」重新贴回底栏，而正确状态应是常驻提示 `PERSIST_TIP`。

**做法**：浮层期间把 14 项 HUD 文字节点整体挪到画布外（`platform.P.positionPark(-4000)`：`park(items, force)/restore()/reset()/forget(prefix)`，坐标读写 `anchoredPositionX/Y` 属性），关页按原坐标归位；**文本值全程不改**。归位只在 `guideStage==1` 跑，标题页走 `reset()`（否则对局坐标写回标题页会冒出一排 HUD）。`resize` 时 `repositionBanners` 先 `forget` 横幅再按新画布重抓。

**验证到哪一层**
- 结构层：`platform_test` P9.1–P9.8（移出并记坐标 / 不碰文本 / 幂等 / force 重挪仍按最初坐标 / 全归位返回 3 / 未 park 返回 0 / 读不到坐标跳过 / forget 后用新坐标）**23/23**；全量无头 `37/38 files green`、`272/272`。
- 模拟器层：`probe-overlay-audit.mjs` 五组（标题页说明、准备屏说明、准备屏角色、局内说明、局内角色）在 `pc-16-9` 与 `mobile-2400-1080` 两套画布上均 **PASS**——关页后 `text=none pos=none`，开页期间全部 `y<=-3000`，标题页关页后 `TITLE-HUD still hidden`，日志 `textpark restore n=23`。
- 行为层（真机）：未验（游戏侧无自动跑图入口；不把核验转交用户，见根 `AGENTS.md` 新条）。

**同族再检查**：14 项文本全部由位置遮蔽覆盖，与写入方式无关；`toast`/结算层/标题页不在 `hideAll` 名单，不受影响。

## v6.64 增量（2026-12-01，双盘准备屏键位行）

**状态（v6.64）**：已注入地图 `1073741834`，`afterSha 00ed3a579cc037c8`（Save=Temp），`check-modules DIFF 0`；地图字节断言 `READY_KEYS=7 / adaptiveFontSize=10 / seatFs=15 / boardH=21 / Z 技能=14 / / 技能=16`。真机画面像素级未验（编辑器当时停在足球关卡，未切换会话）。

**逐模式出图（自查）**：`docs/shots/dual-audit/contact-bottom2.png` 收 7 条：PvP 2100/1600/1280、Coop 2100/1280、AI 2100/1280 —— 三条模式、三种画布下 P1/P2 两行都在板底之下、左右不越界、技能键齐全。

**合作模式补修（用户指出图二来自 coop）**：`ui.lua planPCDual` 原有一条独立的 coop 分支（`keyA` 在 x=600、360 宽、y=-40/-104），与 main 写的 `∓400 / 760 / 板底行` 不一致——一旦 layout 触发 `applyText`，coop 的两行会被挪进右侧棋盘区被格子压住。已把两种模式统一成同一段几何，S5 断言扩到 `pvp/coop/ai-battle` × 5 档画布 = 30 项。1:1 对照图 `docs/shots/dual-audit/coop-p2-1x.png`。

**同类补修（自查时抓到）**：760 宽两张卡在 1280×720 会左右越界（760×2+40=1560 > 1280）；改为 `seatW = min(760, W/2-40)`，窄屏字号降 14，S5 增「左右不越界 / 两卡不重叠 / 按字号估宽装得下」三项断言（1280×720 先红后绿）。

**三条反馈**：①P1/P2 键位行「被挡住」②「同类问题还有，P2 也被挡住」③（附带）文案缺技能键。

**根因（真机日志 canvas=2013×899 推出）**：`CFG.viewScale` 对 PC 也生效（1.2486），棋盘随 `CELL/GAP` 取整放大到 740 高、板底 -370；而准备屏行位是 `rowY=-(H/2-110)=-339.5`，落在棋盘内部；棋盘格 z=445+ 高于 HUD 实例 262 ⇒ 整行被格子吃掉。键位卡宽度 460 也装不下补全后的串。

**改法**：行位改由「板高（复刻 main 的 floor(x*s+0.5) 取整）+ 10px 间隙 + 行高/2」反解，并对画布做夹紧；键位卡宽 760、字号 16；文案抽到 `config.READY_KEYS`（含 `Z 技能` / `/ 技能`）；keyA/B 打开引擎 `adaptiveFontSize=true` + `minimumFontSize=12`（真机字宽与模拟器不同时由引擎缩字，而不是裁尾）；PC 准备期隐藏底部常驻横幅、引导结束后收回。

**验证到哪一层**
- 结构层：`ui_plan_test` S5（2013×899 / 1600×900 / 1280×720 / 2560×1080 四档断言「键位行顶边在板底之下、底边在画布内、宽≥700」）+ T1/T2（文案含技能键）**12/12**；全量无头 `37/38 files green`、`272/272`。
- 模拟器层：`pc-16-9`（S=1.25 与真机同档）读数 `ikeyA/B y=-412, 760×44, fs=16, adaptive=true, textWidth=756 fits`；出图 `docs/shots/probe-ready-row3/ready.png` 两行完整、位于棋盘下沿之外。
- 行为层（真机）：未验——按 `AGENTS.md`「验证责任」，自证到模拟器+真实字节为止，真机画面需注入后由我自跑取图（用户已实测旧版被挡）。

**真机核验清单（注入后自动执行）**
1. 双人对抗准备屏：P1 行含「Z 技能」、P2 行含「/ 技能」，两行都完整、不被棋盘格子压住。
2. 1920×1080 / 2560×1080 / 手机双盘各看一次行位。
3. 若真机字体更宽，应看到字号自动缩小（adaptive），而不是缺字。

**已知未闭合**
- 模拟器没有 2013×899 画布预设，用 1600×900（同 S）代偿；真机像素级行位仍以注入后截图为准。
- `CFG.viewScale` 对 PC 生效与注释写的不一致，属既有设计，本次只让布局跟随，不改缩放策略（改动面大，另立票）。

