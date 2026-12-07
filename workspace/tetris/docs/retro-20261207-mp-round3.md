# 复盘 · 多人第三波（2026-12-07）：结算操作带 / 大厅四屏 / 特效接线层 / 服务端大厅图

> 本轮由用户一句「读 HANDOFF 继续执行」驱动（token 预算不限）。四件事全部落地为**可断言 + 可复现产物**，
> `lua/main.lua` 仍未改一行、真实地图仍未注入。提交：5584da90（操作带）/ 4201c701（core_fx_run）/
> 6e50d8cb（assemble 修复）/ ea7799e7（大厅四屏）/ aeb6b1ea（服务端图 + 文档收口）。

## 1 生效路径表（问题 → 资产 → 何时触发 → 本轮已跑验证）

| 问题 | 资产 | 何时触发 | 本轮验证 |
|---|---|---|---|
| 结算页没地方点（用户要操作带） | `view_settle.S.settleMP` ⑤ + `M.MP.OPT` + `config.COPY.mp.settle` | 多人结算屏 | `view_settle_mp_test` 93 断言；三张 settle 图重出 |
| 特效从"描述"到"上屏"缺调度层 | `core_fx_run.lua` + `shot-fxrun.mjs` | 对局屏触发消行/碰撞/技能 | 65 断言；6 张逐帧图；结束帧控件回基线 |
| 开局四步没有界面 | `view_lobby.lua` + `config.COPY.lobby` + `shot-lobby2.mjs` | LOBBY_VOTE…COUNT | 86 断言；4 张图；与 seatwire 对拍 |
| 大厅状态没有服务端 | `examples/tetris-lobby/` + `docs/multiplayer-server-graph.md` | 进关 3s 起 1Hz | `verify-graph` 26/26；沙箱端点端到端注入+回读 |
| 需要新信号但真实地图不能乱写 | `.scratch/lobby-graph` 副本 + `GSTS_BEYOND_LOCAL_ROOT` + `sandbox-init.mjs` | 任何新信号/变量/图 | 从真实存档起全新副本一次跑通 |
| 出图脚本崩（JS 里写了 Lua 注释） | `assemble.mjs` 修 + 经验落 `references/dsl-pitfalls`?（本轮入技能 references） | 改共享出图件 | 各 shot 脚本恢复可跑 |

## 2 数字（三栏证据口径）

| 层 | 断言/读数 | 状态 |
|---|---|---|
| L0 headless | **45/45**, 3.3–3.9s | ✅ 已跑 |
| 新增断言 | 操作带 19（74→93）/ core_fx_run 65 / view_lobby 86 /（+ 既有 239） | ✅ |
| L2 出图 | settle×3（含操作带）/ fxrun×6 / lobby×4；fits=false 0；fxrun 结束帧与 baseline 逐像素相同；lobby 两跑 sha 一致 | ✅ |
| 服务端图（结构） | IR 339 节点 / 15 变量；verify 26/26；沙箱注入 54ms；回读 nodes=339 | ✅ 沙箱 |
| 真机 L3 | 无 | ❌ 未跑 |
| 真实地图 | 未写（信号/变量/图/注入都待用户确认） | ❌ |

## 3 错误谱系（按"发现成本"排序）

| # | 现象 | 根因 | 抓法 | 防呆（已做/待做） |
|---|---|---|---|---|
| E1 | 所有 `shot-*.mjs` 启动即崩（SyntaxError） | 我给 `.mjs` 的 MODULES 新增行写了 **Lua 写法注释 `--`** | 并行代理 fx-wire 在跑出图时立刻发现并修复（6e50d8cb） | 跨语言共享文件先看扩展名；本轮已由并行代理互相兜底——**并行不是只为吞吐，也是第二双眼睛** |
| E2 | 以为服务端产物"字节不确定" | GIA 连续两次编译 sha 不同；实为**布局坐标随机抖动**，IR 逐字节相同 | 对两次 GIA 做 decode diff | 产物确定性要**分层说**：IR / GIA / PNG 各自有判据；结构断言读 IR（文档已写） |
| E3 | `assets:signals register` 自动 id 失败 | 疑似 occupiedIds 含非安全整数 → `Math.max` NaN（未最终定位，代码 `gil_signal_registrations.ts`） | 显式给 4 个 id 即成功 | 给该地图注册信号一律显式 id；工具 bug 记 open item |
| E4 | 批量注入报 "target NodeGraph not found: 1082130481" | 批量注入**忽略** `config.inject.nodeGraphId`，按 IR 里 `g.server({id})` 找图 | 读 gsts.ts 批量分支注释 | 源码 id 写地图真实 id；已写进 `multiplayer-server-graph.md` §8 |
| E5 | 注入后图名变 `_GSTS_graph`（与真结算图同名） | 注入把目标图改名成 IR 的 `graph.name`，缺省是入口默认名 | `assets:mounts list` 对比 | `g.server({ id, name })` 显式写；已写文档 |
| E6 | "热区 ≥ 视觉 +12" 断言误判 | `K.pill` 把一颗胶囊拆成 `key..B/L/R` 三节点，**没有一块等于整体宽** | 用外接盒（unionRect）比 | 断言"视觉尺寸"前先确认视觉对象是否被拆块（memo D37 已记） |
| E7 | 位打包常量断言漏 `1<<24` | 编译器把 `1<<24` 常量折叠成字面量 `16777216` | IR 里找不到 shift 24 | verify-graph 改查字面量；已修 |
| E8 | `view_fx.aura` 底光经 `R.spawn` 落在 HUD 之上 | `R.spawn` 运行期追加，层序=创建序；底光声明的是 plate 层但晚建 | fx-wire 出图可见（淡绿罩在格子上） | 接线时把底光并入整屏 apply；已列 HANDOFF open item |

## 3.5 独立复核（收口前）：2 阻断 + 6 重要，全部已修

只读复核代理独立造反例（`.scratch/review/stage_machine_sim.lua` 等），抓到**我自己写 graph.ts 时漏掉的两条阻断级逻辑**：

- **B1**：SEAT→READY 用"已占槽数"判齐（应为"两人齐的对数"）⇒ 两人各占不同对的旋转手槽就开局。
  修法：新增图变量 `fullPairs`（每拍扫 8 槽数完整对），`verify-graph` 加回归守卫。
- **B2**：`activePairs = ceil(n/2)` ⇒ 奇数人永远坐不满、SEAT 超时回 VOTE 死循环。修法：floor(n/2) + 客户端 assignFor 判观战。

另有 I1–I6（认领座位三界、准备开关越界、强制开始阶段、观战误判、队伍空对计数）与 11 条建议中
可低成本落实的部分（settleMP cardH 夹底、core_fx_run pcall/稀疏/跨窗 key 重叠守卫）已修。
复核后：graph **433 节点 / 16 变量 / verify 27/27**；`view_lobby_test` **92**；`fx_run_test` **72**；
L0 **45/45**；10 张出图重跑**逐字节不变**（修复只在逻辑层）。

**教训**：结构断言全绿 ≠ 逻辑正确——`verify-graph` 只证明"节点/接线/常量在位"，证明不了
"这个条件在该成立时才成立"。**能跑的逻辑必须有反例驱动的单测**；graph 是 DSL 跑不了，
所以更该在写的时候就把判据写成"可手算的反例"（这次是 reviewer 替我补的）。

## 4 系统性迭代（知识落盘）

- 新文档 `docs/multiplayer-server-graph.md`（实现状态 / 落地命令 / 三处 v1 偏差 / 工具链 5 坑）。
- 新脚本 `examples/tetris-lobby/tools/{sandbox-init,verify-graph}.mjs`（沙箱可重建 + 26 条结构断言）。
- 技能 `dsl-nodegraph-development`：§3 沙箱验证通道升级为完整配方，细节落
  `references/sandbox-map-verification.md`（SKILL.md 只留指针，避免继续膨胀）。
- 记忆：D37（操作带）/ D39（沙箱地图副本法）+ 子代理 D38/D40；Tag 卫生：`界面出图核对`
  从 10/30 降到 5/30（换更具体锚），`千星联机` 11→7，闸门恢复 <1/3、连通分量仍 1。
- 文档同步：HANDOFF §1.4/§2/§4.3/§6、INDEX、server-data 状态头、t2-mp 出图 README、AGENTS 进度快照。

## 5 未验证 / 未决（不要当已完成）

- **真机 L3 全部未跑**：1Hz 变量读写、8 人写延迟、信号有序性、430 实例预算、半透明遮罩观感。
- **真实地图未写**：2 信号 + 4 玩家变量 + `_GSTS_lobby` 图 + 注入，全部待用户确认。
- 大厅图 v1 逻辑**无单元测试**（只有 IR 结构断言）；阶段机边界靠人工推演 + 独立复核（本轮已派 reviewer）。
- v1 三处偏差（逻辑号=引擎序号 / 不写 assign / 随机由客户端挑槽）待用户裁决。
- 14 篇记忆草稿待批（最老 44 小时）——按"看草稿/批准/丢弃"处理。

## 6 下一步

见 `HANDOFF-multiplayer-20261205.md` §4.3（T9 真实地图落地 → T10 客户端大厅接线 → T11 对局屏接线）。

---

## 7 第四波（用户看图反馈，2026-12-07 晚）：3 个视觉 bug + 3 条规则

用户在图上手绘红箭头给了四条反馈，逐条落地：

| # | 用户原话/箭头 | 根因 | 修法 | 回归判据 |
|---|---|---|---|---|
| 1 | 「图一的多余线条是 bug 吗？修复」 | **模式卡 rrect 漏了 px()**：卡 1×、卡内内容 1.25× ⇒ 强调条/票数条/文字溢出卡外 | 卡 rrect 补 px() | ⑨-1 卡内内容不出卡、⑨-2 与卡同中线、⑨-3 卡随画布缩放 |
| 2 | 「用线条比对选择哪玩法时，前景和背景进度条对比清晰」 | 轨道色=卡色混对色 0.22，与填充同色相只差明度 | 轨道改中性灰蓝（卡色混 textDim 0.30） | ⑨-1 轨道低饱和/填充高饱和/色距 ≥ 40 |
| 3 | 「拖住时这个圆圈好土好丑，不要常驻特效，轻抖+碰撞音效即可」 | view_pair.pieceTag 有可选 halo 描边 | 删 halo；接触反馈 = view_fx.collide + shake(3px) + sfxFor(collide) | ⑤b-2/3/4 |
| 4 | 「不要用白色背景把背后的方块挡住」 | **模板 stext 的 bgColor 缺省是不透明白**（main.lua 注释实证），K.text 不传 bg 就不覆盖 | K.text 与各 view 手搓文字统一 bg=0（透明） | ⑨-4 四屏所有文字 bg=0 |
| 5 | 「玩家·12列 / AI·固定难度 两个可以不要；另外四个是按钮，可点击，不要重叠」 | 顶栏画了两条盘名标签，且 AI 标签与结算胶囊重叠 | mp_common.topBar 去掉盘名、四按钮重排 | 出图目视 + 无重叠（中心标签已删） |
| 6 | 「回主页要回多人投票屏，不是单机页」 | 规则未写死 | 设计 v8 §14.5；view_settle.onHome 注释写明 | 文档判据（接线轮 T10 落实现） |

**教训（视觉类，和结构类同等重要）**：
- 出图评审里"溢出/错位"最可能的根因不是设计，而是**缩放/单位没统一**：本模块里 `px()` 是唯一缩放入口，任何绕过它的 helper 调用（rrect/pill 直接调 kit）都会造成"卡 1×、内容 1.25×"。⇒ 断言要写**包含关系**（内容矩形 ⊆ 容器矩形）而不只是"不重叠"。
- **模板缺省值是陷阱**：stext 的 bgColor 缺省不透明白，K.text 以前不传 bg 就不覆盖。凡"借用模板"的字段都要显式声明缺省（透明/0），否则白底会盖内容。
- 用户给的红箭头 = 规格：先按箭头确认真实节点（本轮的"圆圈"其实是 pieceTag.halo，不是 plate 的充能环），再改模块，别凭印象改。
