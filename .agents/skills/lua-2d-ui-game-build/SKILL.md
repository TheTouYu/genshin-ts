---
name: lua-2d-ui-game-build
description: 从空工程做到「能玩、能结算、有数值、有反馈、且真的被人看见」的 2D UI 游戏端到端配方——纯 Lua 写的 2D 小游戏（俄罗斯方块/贪吃蛇/2048/扫雷这类整屏都是界面的玩法），以及 3D 游戏里的界面层（HUD、结算面板、浮层、引导、手机热区）。给出 0~7 阶段门与每门判据、按「规则/输入/文字/层序/布局/浮层/审美/文案/AI/性能/部署/真机/诊断/协作」拆分的 20 个详细模块、真机 vs 模拟器差异全表、验收三栏模板、症状速查、可跑静态审计脚本，以及每条判据背后的「用户反馈代价」。当用户说「从 0 做一个 2D 游戏」「做个能玩的俄罗斯方块/小游戏」「给 3D 游戏加结算面板/浮层/HUD」「这个 demo 到底算不算做完」「上真机前还差什么」「真机上不显示／开局白屏／结算没弹／还是旧版／字被裁了／控件接线了但画面没有／按一下方块一直走」时使用。与 simulator-2d-route 分工——那边讲生产线选型与工具细节，本技能讲阶段门、验证判据与真机踩坑。
---

# 2D UI + Lua 游戏端到端配方（主索引）

> **已模块化**：本文件只做索引与决策；细节在 `references/`（25 个模块），**按需 read**，不要整目录读。
> **每条判据都有代价**：全部可在 `references/18-evidence.md` 找到出处（历史 39 条用户原话 + P/Q/R/S 后续反馈组 + 代价 + 根因）。没出处的规则不许进本技能。
> **参考实现**（约 7100 行 / 64 个 Lua 用例文件 / 真机跑通，2026-12-14 计数）：`workspace/tetris`；工具：`workspace/tetris/qxqy/*.mjs`。

常规 Lua 反馈部署与一分钟目标，先读 [25-fast-deploy.md](references/25-fast-deploy.md)，入口为 `node qxqy/deploy-quick.mjs`。

## 控件填充/遮罩（fill API）——水位/进度环/血条的唯一正解

官方 `ClientUIControl` 自带 `fillType`（Horizontal / Vertical / Radial90 / Radial180 / Radial360）与 `fillAmount`(0..1)，
方法 `SetFillVertical(t,amt)` / `SetFillHorizontal` / `SetFillRadial90/180/360`。查本地转写本
`research/千星知识图谱/learn-lua71/官方API文档-客户端控件.md`（来源 act.mihoyo.com 教程页 mhtakr07vej4）。
渲染支持：任意 `tpl='cell'` 节点加 `n.fill = { mode='v'|'h'|'r360', type=…, amount=… }`（`workspace/tetris/lua/tetris/render.lua`）。

**判据**：水位 = 一条整圆 + Vertical/Bottom；进度环 = 一条 ring + Radial360/Top；
**禁止**切 14 条横条或拼 20 颗圆点（节点多、边界锯齿，用户会直接判"没做"）。

**真机坑（2026-11-30 实证，模拟器发现不了）**：只调 `SetFillRadial360/SetFillVertical` 时，真机可能整图照画（`fillType` 仍 Unused）；
必须**先写属性** `fillType`（+`fillRadialType/fillVerticalType`）再写 `fillAmount`，并回读打点。
模拟器 `scene.js` 的 `SetFill*` 会自动补 `fillType` ⇒「模拟器弧会动」不能证明真机会裁剪；验收要真机截图剩轨道色的面积。

**模拟器限制**：`amount===1` 直接整圈照画 ⇒ 要「正好 90°」传 **0.999**；`Radial360` 起点只有 Top/Right/Bottom/Left 且只顺时针；`Radial90/180` 实测画不出扇形 ⇒ 镜像弧改用半圆或几何件合成。

**判观感必须看真实尺寸**：出完图先做 `[素材 | 实现]` 的 **1× 并排图**（把素材缩到键的实际像素、把实现从截图裁同尺寸），
4× 放大图会掩盖糊/细的问题——本项目因只看放大图，返工了三轮徽记（用户判"像素糊块/门扇/演员"）。脚本范式见 `workspace/tetris/.scratch/tetris/size_compare.py`。

## 0. 三分钟决策树（先定位，再只读那几个模块）

| 你要做的事 | 先读 |
|---|---|
| 从零做新游戏 | `00-gates.md` → `19-starter.md` → 玩法模块 → `12-deploy.md` |
| 画面不对 / 字看不见 / 被裁 / 被盖；3D HUD 避让角色与场景 | `06-layout.md` §0（先分 2D/3D）→ `17-symptoms.md` / `05-layer.md` / `04-text.md` → `01-verification.md` |
| 按键不对 / 自己一直走 / 点不动 | `17-symptoms.md` → `03-input.md` → `14-diagnosis.md` |
| 还是老板版 / 白屏 / 没反应 | `12-deploy.md` → `13-device.md` → `14-diagnosis.md` |
| 容器/模板怎么进布局、布局里有容器但没画面、**模拟器 GIA 怎么一键落地** | `12-deploy.md` §9（`sim:import --apply` 一键 / `assets:ui container discover/instantiate/save-template` 分步）|
| 太丑 / 没审美 / 半透明面板四角白团 / 大面板厚白边 | `08-art.md`（含三次打回史与正确做法；§4b 轻透面板） |
| 新按钮只在某种模式 / 设备上压住了别的键；双人里一个人的技能 / 增益不对；玩家退出关卡怎么结算 | `06-layout.md` §7（位置由布局给）→ `02-gameplay.md` §11–§12（退出结算 / 席位建模） |
| **Lua 要向服务器报事；服务端要按玩家分别处理；两台设备一起玩结果全落到一个人身上** | `23-client-server-bridge.md`（信号全表 → 信号不带身份 → 变量握手拿 `PlayerSelf`） |
| **多客户端流程**（大厅投票/选座/准备/开局/结算/联机对局）：一端"闪一下"、一端像单机、阶段乱跳、准备后进不去 | `24-multiplayer-flow-acceptance.md`（四层证据 + 部署后 f22 首 30 秒门禁 + 症状→根因） |
| **合作分工 / 验证式引导 / 60 秒准备闸 / 操作文案统一**（2026-12-14 规则） | `24-multiplayer-flow-acceptance.md` §5–§7（合法迁移 + 验收矩阵 + 容量边界）→ `09-copy.md` §9（词表）→ `07-overlays.md` §6b → `18-evidence.md` S 组 |
| AI 太蠢 / 不会打 / 卡 | `10-ai.md` / `11-performance.md` |
| 多代理并行 / 任务很大 | `15-collaboration.md` + `16-efficiency.md` |
| 要交付 / 要汇报 | `01-verification.md`（三栏报告）+ `00-gates.md` + `17-symptoms.md` |
| 想知道某条规则为什么存在 | `18-evidence.md` |

读完应对答：这步的验收动作是什么 / 看哪个读数 / 什么算通过。答不上来 = 读错模块。

## 0.5 一条硬规矩（用户 2026-10-30 令，优先级高于下面的"经验"）

**「加一个好看、带按键、可点、有动态样式、有音效反馈的按钮」= 最基本的要求，必须做成组件、10 秒量产。**
- 手写第二遍就是违规：一律走 `references/21-controls-factory.md` 的工厂（`CTL.btn{...}` 一次调用）。
- 合格判据只有一条：`ctl dump` 里出现 `ctl <名字> px=… py=…`（= 命中注册过，指针够得到），
  且三态读数（normal/hover/down 的颜色与位移）+ 点击后的日志锚都能贴出来。
- 常见违规形态：只画胶囊不注册热区（能看不能点）、有热区不回注册表（点了没反应）、
  三态只改颜色不改位移、忘记键帽。

## 1. 十条铁律（每条都是 25 小时里被打回的真实原因）

| # | 铁律 | 忘了会怎样 | 细节 |
|---|---|---|---|
| 1 | 界面结论只能由**出图 + 人眼逐字核对**给出 | 控件"接线了"、`visible=true`、探针全对，但屏幕上什么都没有 → 用户连打 4 次"和没修一样" | `01` `05` |
| 2 | 验证顺序：语法门 → 用例 → 出图逐字 → 模拟器体感 → 才上真机 | 拿用户当真机测试机 → "我不信你了" | `00` |
| 3 | **服务端 textbox 永远在运行时实例之下**；常驻文字双写（实例可见 + textbox 隐藏 + `setText` 单点收口） | 积分/HUD/底栏成片消失；隐藏 textbox 后 40+ 处 setText 变"写了但看不见" | `05` |
| 4 | 改 lua 必须**先 build 再 runner** | 用例全绿但那不是你的代码（假绿） | `01` `12` |
| 5 | 部署三处；多模块**每个 require 都要 register** | 用户"还是老板版"；模块 require 全失败 | `12` |
| 6 | `--source-file` 必须是 **build 注入版**；判据用数字形态正则 | 真机白屏，日志只到 `canvas`/`device` 就断 | `12` |
| 7 | `grep -cE '^local '` ≤150；超了把大函数挂表 `FN.x = function()` | 真机 200-local 编译报错：整段不编译、白屏、零日志 | `13` |
| 8 | 文字三判据：框高 `h ≥ 1.45×size+4` / 框宽按最长文案 / `valign=Middle` | 整行不画、裁半字（「↑」→「T」、「空格」→「各」） | `04` |
| 9 | 布局/演出函数里别引用别处的 local；每帧抛错 = 后半段全不执行 | 文字挤压/双影/贴顶，查半天文案，真因是 nil 全局 `halfH` | `14` |
| 10 | 单元即 commit + **commit 后哨兵 grep**；写盘前核对全量 diff | 队友互相覆盖（一天 3 次）、空壳 commit | `15` |

## 2. 五层台阶（每层独立仪器，**禁止跨层推断**）

| 层 | 验什么 | 唯一可信仪器 | 模块 |
|---|---|---|---|
| L0 规则 | 出块/计分/难度/判负/AI 档/ρ | 手算 + 固定种子探针 | `02` `10` |
| L1 逻辑 | 状态机/输入/模式/双盘 | `node qxqy/runner.mjs` 用例 | `03` |
| L2 渲染 | 控件/文字/层序/布局/浮层/审美 | **模拟器出图 + `read_image` 逐字核对** | `04`–`08` |
| L3 宿主 | 脚本/模块/注入/编译/真机 API | 真机日志 + 弹窗 + 版本指纹 | `12` `13` |
| L4 协作 | 多代理/提交/部署/时间 | git 哨兵 + 时间账 | `15` `16` |

**跨层推断的四种翻车**（都真实发生）：①代码接上了 ⇒ 以为画面有 ②本机 loadfile 过了 ⇒ 以为真机能编译 ③`visible=true` ⇒ 以为看得见 ④日志里没记录 ⇒ 以为没发生。

### 2.5 流程类交付的第五层（2026-12-09 两次真机打回后新增）

**多客户端流程（大厅/开局/结算/联机对局）不能止步于 L0–L2。** 本地仿真器测的是**白盒模型**、L1/L2 的"服务端帧"是**手造的**——
两者都不执行真实服务端节点图，所以"模型全绿"仍可能在真机 3 秒内被推翻（案例：大厅图 boot 前被同实体结算图的
timer 触发、读到上一局持久化的座位残留，直接从投票跳到开局；客户端表现为"闪一下/移动端像单机"）。
流程类交付 = **四层证据**：①规则模型（只标"模型层"）②L1 客户端接线 ③**真图启动/首拍 trace（部署后自己读 f22 前 30 秒）**
④真机全流程。只有①②通过**不算流程通过**。判据、症状→根因、可抄的模式见 `24-multiplayer-flow-acceptance.md`；
事故档案 `workspace/tetris/docs/retro-20261209-mp-t14-server-graph-gap.md`。
> 双 main 双 studio 桥接 / 自动 N 客户端模型属于**自动客户端链证据**，不是真实服务端图中继，也不是真机双端；
> 阶段迁移按 `24` §5 **合法迁移表**判（允许开局前新人回 VOTE、同局重开回 PLAY），不是"只许单向"。

## 3. 模块索引（`references/`，25 个）

| 模块 | 覆盖 |
|---|---|
| `00-gates` | P0-P7 阶段门、每门判据、红线、最小可玩定义 |
| `01-verification` | 五种证据、六个陷阱、假绿清单、出图核对八项、三栏报告模板 |
| `02-gameplay` | 7-bag（13 窗口）/ 双预览 / Hold 防滥用 / 计分表 / T-spin / 垃圾行 / 双 ready / 判负 / 非速度难度 / **退出也结算（逃跑合法性 + 定时器）** / **技能按席位建模** |
| `03-input` | 键位实证（C 不在键池）/ DAS 三件套 / 鼠标三态与 showCursor 门控 / 事件路由 / 五重门 / 悬停音 |
| `04-text` | 框高/框宽/对齐三判据、裁字形态、模式×文字矩阵、出图机检、实例层审计 |
| `05-layer` | 层序铁律、HUD 双写、`setText` 收口、结算层构建顺序、`ipairs` 截断、SetVisible 真机失效 |
| `06-layout` | 坐标系与基准、双屏参数、布局函数三坑、满幅三栏、画布自适应（含失败回退） |
| `07-overlays` | 浮层懒创建、三级主次+三态、倒计时、帮助时停、终局冻结、回主页、引导 |
| `08-art` | 三版打回史、五条审美规则、配色体系与色值、圆角实现、浅色 UI 坑、视觉任务流程 |
| `09-copy` | COPY 表、六维设计、三落点通道、PERSIST_TIP 用例锁、世界观锚点 |
| `10-ai` | BCTS 权重、ρ 上限 0.40、三档参数、演示强制 hard、镜像 nextName、独立出块、分帧 |
| `11-performance` | 帧探针、交替对照法、权重 0 短路、分帧预算、零分配、背景池溢出、降级顺序 |
| `12-deploy` | 部署三处、零导入直写、多模块 register、注入版、版本指纹、环境变量两口径、**容器一条龙（模板→布局实例→脚本 + 三组 GIA 差分验收 + GIA 一键落地 + 首存外置 Lua）** |
| `13-device` | 200-local、真机 API 三差异、模板重编号、`SetVisible` 失效、切图重载、浏览器差异 |
| `14-diagnosis` | 三条原则、六种手段、错判类型学、三个完整案例、何时停手问人 |
| `15-collaboration` | 队伍编制、三次覆盖事故与纪律、哨兵、崩溃接手、模型选择、任务板 |
| `16-efficiency` | 217 分钟时间账、三个提速动作、时间预算表、什么值得花时间 |
| `17-symptoms` | **50+ 条症状速查** + 20 条反模式 + 开工/交接自检 |
| `18-evidence` | 历史 39 条用户原话 + P/Q/R/S 后续反馈组 → 判据 → 代价 → 根因（规则总账）+ 遗留未验收清单 |
| `19-starter` | 12 个部件与建造顺序、该抄哪里、必须项清单、本项目"没做"清单 |
| `21-controls-factory` | **控件组件工厂：一个合格按钮 = 六件套**（形状/文字/键帽/热区/**regAdd 命中注册**/三态+音效）、工厂 API、四个必踩坑、四读数验收 |
| `22-design-system-and-page-recipe` | **设计令牌 + 一页 20 行配方 + 交付四步 + 反模式清单**（批量生产页面的标准件：令牌表 / 三组件 spec / 页面骨架 / fits+ctl dump+看图三步验收 / 七条返工反模式） |
| `24-multiplayer-flow-acceptance` | **多客户端流程验收四层证据**（模型/L1/真图 trace/真机）+ 部署后 f22 首 30 秒门禁 + 症状→根因（闪一下/单机/阶段乱跳/身份未解析）+ 可抄模式（阶段钩子接住才收屏 / 状态机防串台 / 数字诊断锚） |
| `25-fast-deploy` | 常规 Lua 反馈部署的一分钟流程与 `deploy-quick.mjs` 入口 |
| `23-client-server-bridge` | **Lua ↔ 服务器两条通道**（`ServerSignal` 全参数方法表 / `发送客户端脚本信号` + `RegisterServerSignalHandler`）、**信号不带「谁发的」**（三出参恒为图宿主，实测 34/34）、身份只能走 `GetGlobalCustomVariableValue(PlayerSelf)` 变量握手、`players[0]` 反模式、文档来源与取法 |

## 4. 阶段门（总览，细节在 `00-gates.md`）

| 阶段 | 干什么 | 过关判据（少一条都不算过） |
|---|---|---|
| P0 规则设计 | 玩法/数值/模式/难度 | 每个数值能手算复现；规则无自相矛盾；模式×界面×文字矩阵建好 |
| P1 画布与骨架 | 控件树/画布/帧循环/输入注册 | 日志有 `canvas WxH` / `tpl guid=` / `cellCount=` / `listen ok ×N` / `module ok ×M` |
| P2 最小可玩 | 输入→状态→渲染闭环 | 一套 runner 用例全绿（输入/规则/结束/重开）；固定种子可复现 |
| P3 界面成形 | 标题/HUD/结算/帮助 | **每个界面出图 + 逐字核对 + 无裁字无遮挡无双份无越界** |
| P4 手感与反馈 | DAS/锁定/音效/动画/三态 | 每键一条断言；三态可区分（出图三张）；按住类有时间上限 |
| P5 完整度 | 多模式/对抗/AI/文案 | 每模式端到端用例；模式×文字矩阵全过；AI 档位正确；文案 ≥3 落点 |
| P6 模拟器体感 | 网页真跑 | **你自己**每模式玩一局（不是看用例） |
| P7 真机 | 部署 + 真机日志 | 版本指纹全对 + `module ok` / `hud inst n=` + `lua-error` 零条 |

> **真机日志怎么取（2026-10-29 实证，别再踩）**：Lua 的 `print` 落在 `.gia` 的**记录字段 f23**，服务端节点图 print 落在 **f22**——
> `gia_log.py <log> text` 只解 f22，所以「text 里没有 `[前缀]` 行」**不能**证明 Lua 没跑；
> 用 `gia_log.py <log> lua` 取客户端脚本日志（官方教程第 8 节还要求日志面板**勾选「客户端脚本」**；
> 正常日志报不了错误时才在与脚本同目录生成 `ErrorLog.txt`；`game.PrintClientUITree()` 可把控件树打进日志）。
> 另：真机 `horizontalAlignment/verticalAlignment` **只收 `Enum.TextHorizontalAlignment/TextVerticalAlignment` 枚举**，传字符串报 `Text… expected, got string`（模拟器收字符串 ⇒ 先取枚举再回落）。

**三条红线**：P3 未过不许进 P7；P6 未过不许通知用户真机测试；P7 前所有"完成"必须写明验到第几层。

## 5. 环境速查 + 静态审计

- **先按当前系统定位**（2026-11-25 起 **Win11 原生**；Arch + Wine prefix 为历史）：真机存档根 `<LocalLow>/miHoYo/原神/BeyondLocal/`（uid=110170759）——Win11 为 `C:\Users\<用户>\AppData\LocalLow\…`（游戏装在别盘不代表存档也在那）。跨机迁移地图、Win11 上跑 CLI 与提交门禁见 `references/12-deploy.md` §6。
- **环境变量两口径**：CLI `export GSTS_LOCALLOW_DIR=…/AppData/LocalLow` + `unset LOCALAPPDATA`；`deploy.mjs` 要 `…/LocalLow/miHoYo/原神`。（Win11：PowerShell 里 `$env:GSTS_LOCALLOW_DIR="$env:USERPROFILE\AppData\LocalLow"`，另需 `ESBUILD_BINARY_PATH`。）
- 画布：`pc-16-9`=1600×900（用户主画布）、`mobile-16-9`=1280×720（用例基线）；网页 4173 读 `~/qxqy-workspace/<proj>.save.json`。
- 构建/用例/出图（实测）：`node qxqy/build.mjs`（1.4s）→ `node qxqy/runner.mjs`（**45/45, 88.6s, exit 0**）/ `node qxqy/runner.mjs <子串>`（~5s，**子串 OR 匹配**，同号不同名文件写全前缀）→ `node qxqy/shot-style.mjs all`（**退出码恒 0，必须 grep `✗`**）。
- 技能体检：`python3 scripts/skills-health.py` → 期望 `结果：PASS（37 技能引用全部可解析，0 悬空链接…）`。（Win11 的 PATH 里没有 `python3`：用 DSH 运行时 python.exe 并设 `PYTHONUTF8=1`。）

```bash
# 静态审计（11 项机械判据；双向实测过）
node .agents/skills/lua-2d-ui-game-build/scripts/audit-lua.mjs <file.lua|--dir lua/>
# 参考工程：fail=0 warn=3 verdict=PASS exit 0；坏样本：fail=4 verdict=FAIL exit 1
```
> 脚本是**报警器不是证明**：PASS 只表示未命中已知风险形态，界面正确性仍必须出图逐字核对。它自己也会假阴性（首版漏了 `listen(m.up, …)` 表驱动写法，靠"在真实工程上跑"才发现）。

## 6. 最小「能玩」定义（6 条，可断言）

| # | 清单项 | 可断言形式 |
|---|---|---|
| 1 | 输入能改状态 | 每键位一条断言 |
| 2 | 规则闭环 | 碰撞/消行/计分断言，手算对齐 |
| 3 | 数值可复算 | 固定种子 + 探针读数与手算逐位一致 |
| 4 | 结束与重开 | 失败态可达 + 重开 + 回主页 |
| 5 | 有反馈 | 音效/动画有记录（音频断言只在 runner） |
| 6 | 有人真能玩 | 新手单局时长落在目标区间；**你自己出图看过全部界面** |

## 7. 一句话

> 25 小时里没有一次失败是"不会写代码"——全部是**没看到真相就下结论、验证顺序错、判据自己写错、部署没闭环、编排浪费**。
> 所以本技能的重点不是"怎么写 Lua"，而是**怎么证明它真的好了，以及怎么让别人也能看到它好了**。
