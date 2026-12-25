## 7. 踩坑清单（每条都真实发生过）

- **"装载期注入"恒为 nil**（本轮实测两例）：模块表在 chunk 装载期构造，而 `platform` / `render` 实例在 `OnStart` 才创建。若在构造期写字面量 `platform = PT`，读到的是 nil ⇒ 模块静默走降级路径，**看起来接上了、其实没接**（另一例：`loadModule('core_rng')` 写在首次使用之后，同理）。修法是分两段：先建 `ENV = {}` 表，`OnStart` 里回填实例。判据：**降级日志是否还在打**（`roster v2 skip :: 需要 main 注入 …` 消失才算真接上）。
- **`R:apply(nodes)` 写成冒号**：closure 风格模块会把 `R` 自己当 list 传进去，不报错、只是什么都没建、断言全红而 reason 看不出根因 → 统一点号调用。
- **`local live` 遮蔽模块级计数器**：销毁路径算错，被 pcall 包住 ⇒ 表现为"静默不销毁"。
- **引擎数值模型**：lua5.3 是 64 位整数，Fengari/真机是 IEEE-754 double。手写 LCG 在两端序列不同（本项目 9/70 用例因此红，看起来像排版 bug）。修法是**显式走浮点**（`seed + 0.0` + `math.floor(s / K)` 取位），不是改期望值。
- **`pairs()` 遍历序**两宿主可能不同 → 依赖遍历序的逻辑要么排序、要么别依赖。
- **层序自检只看同一次 apply 内**：跨多次 apply 的倒序需求只能靠重建。
- **hotzone 的 y 与视觉同号**：取负 = 镜像到画布另一侧 = "看得见点不到"。
- **模拟器 pointer 坐标是左下原点**（y 向上）：逻辑 (x,y) → pointer (W/2+x, H/2+y)。
- **`control.imageColor` 有符号**：0xFF71B65E 要写 `-9324962`。
- **press 态断言必须夹在 down 与 up 之间**（CursorUp 会刷回 hover 色）。
- **「浏览器里字消失、离线出图正常」先查静态烘焙，别改 Lua**（2026-11-02 结算胶囊悬停丢字）：浏览器渲染器会把稳定 8 帧的兄弟节点烤成一张 proxy 贴图；文本一旦被烤进去，相邻胶囊因悬停改色被踢出 run 单独绘制时就会盖掉 glyphs。判据三步：①同一 scene 用 `host-png` 出图对照（正常 ⇒ 不是描述/层序/颜色）；②`__staticRuns` 里看 `layer.children` 是否含 `textbox`；③`__dissolveRun(run)` 一试——文字回来即坐实。修法在渲染器侧「文本永不进烘焙」（`studio/play/pixi-renderer.js`，回归 `web/test/static-cache-browser.test.mjs`），不是项目代码。重建：`node scripts/build.mjs web`——`web/public/play-renderer.js` 是 gitignore 的构建物，只改产物会被下次构建冲掉。
- **阶段钩子失败时先收屏 ⇒ 屏幕闪一下变空白**（2026-12-09 多人联机大厅实测）：main 在 stage≥5 时先 `close()` 大厅再调 `onStage`，但钩子可能失败（身份/座位还没读到）⇒ 旧屏已收、新屏没建，用户看到的是"闪一下什么都没了"。修法：**钩子返回 boolean，接住（true）才收上一屏**；失败时显示"正在同步…"并下帧重试。判据：日志里钩子失败与成功都要有，失败时屏幕不得为空。
- **需要"过程可见"的控制器要给数字锚**：Lua 的 `print` 能拼数字（`'v='..tostring(x)`），而服务端图 print 只能打常量——涉及服务端状态的排障，客户端按版本打一行 `xxx frame v=… st=… slots=…` 比群里猜快一个数量级（真机 f23 可读）。
- **Lua 测试里手写 `io.popen('ls … 2>/dev/null')` 在 Windows 上静默扫到 0 个文件**（2026-11-27 实测）：那里没有 ls，而且 cmd 见到不存在的 `/dev/null` 会整条拒执行——不报错，只是列表为空；只有带「至少扫到 N 个」的防空转断言才会红。列文件按平台分支（Windows 走 `dir /b`，并用 `io.open` 确认文件真的存在，不认提示语），**凡「扫描」类断言必须另带非空下限**，否则扫空＝假绿。

## 8. 快速开始

```bash
frameworks/qxqy-ui/bootstrap.sh /path/to/new-game
cd /path/to/new-game && lua5.3 tests/run_all.lua   # 期望 ALL GREEN
```
构建接入：多数项目按平铺 `*.lua` 扫描模块目录，需让构建脚本也扫 `lua/qxqy_ui`，或把文件平铺拷进去。

## 8.5 L0.5 台阶（假引擎跑真用例）也可以复用

若你的项目也用 `createStudio` + `build.mjs` 那条生产线（存档 `*.save.json` + 客户端模板 guid），可以直接复用参考实现里的三件套：

| 文件 | 作用 | 前置条件 |
|---|---|---|
| `workspace/tetris/tests-lua/engine_shim.lua` | 假引擎：`game/script/Enum/typeof/print/require` + 控件代理；服务端控件树与模板 guid 从存档读（不硬编码） | 存档里的控件树结构与你项目一致 |
| `workspace/tetris/tests-lua/run_cases.lua` | 用例驱动：`log/control/tree/lua` 断言 + 音效序列；支持 `--jobs=N`、`--source=repo|save` | 用例格式与模拟器 `autotest` 一致 |
| `workspace/tetris/tests-lua/json.lua` | 最小 JSON 解析（含 `\uXXXX`） | 无 |

**收益读数（本项目实测）**：同一批 71 个用例，模拟器 **425s** → 假引擎 **7.8s（jobs=8）**，通过 70/71；唯一的红是"必须留模拟器"的那条。这条通道把"改一行看效果"从分钟级拉到秒级，是整套重构能跑起来的前提。

**它证明不了什么（必须写在你的验收报告里）**：渲染/字体度量/裁剪、音频时长与白名单、容器排版与变换、Tween/动画/信号、真机差异、宿主数值语义（整数位宽 / `pairs` 序）。

## 8.6 模拟器侧要打的两个小补丁（让"引擎自己算的派生量"可断言）

`control` 断言原只能读**平铺标量**字段（`text`/`fontSize`/`sizeDeltaY`…），读不到引擎算出来的 `textLayout`。两处补丁（都在 `studio/` 下，各 3~6 行）：

1. `studio/autotest/assert.js` 的 `readField`：支持**点号路径**（`'textLayout.fits'`）。
2. `studio/play/session.js` 的 `controlSnapshot`：给文本类控件挂 `textLayout: textLayout(control, box.width, box.height)`，并**用 try/catch 兜住**（这条通道被全部用例共享，任何异常都不能让整份快照挂掉）。

补完即可写：
```json
{ "at": 1.2, "kind": "control", "name": "charPanelL1", "field": "textLayout.fits", "equals": true }
```
**判据顺序**：先确认 `playGet({inspect:true}).tree` 里那个节点真的有 `textLayout` 键（`Object.keys`），再写断言——否则读到的永远是 `null`，而 `null` 和"放不下"看起来一样。

## 8.7 两条血泪判据（2026-10-31，都来自真实事故）

**8.7.1 服务端 textbox 在真机上压在运行时实例之上。**
帧级实测：结算屏 `sk1name` 的 `z=42`，结算卡 `z=51–53`，而帧里 **z 小=在上** ⇒ 技能名压着结算卡。
后果：**遮罩（哪怕 alpha=255 的 scrim）盖不住它们**，唯一手段是"不让它有内容"。
所以：想让某段文字受语义层号管辖，就必须是运行时实例；留在服务端 textbox 里的文字，**永远要单独处理可见性**。

**8.7.2 "我清了却还在"——先怀疑清动作被闸门吞了。**
事故经过：4 次修复尝试全部无效（逐控件清空 / 让写入源早退 / 补判定 / 换 `findIn` 句柄）。
真因：`setText` 里**并列两条 guard**——①拦非空写入（对）②`if hidden then return end`（**把清空也拦了**）。
`syncStage` 每帧置 `textForce=true` 去清，第①条放行、第②条拦回 ⇒ **每帧清、每帧被吞**。
两条判据：
- **同一函数别并列两条同义 guard**：后加的"放行/例外"会被先加的那条吃掉；要放行就**合并成一条带例外位的判据**。
- **探针打在 guard 内部**，把 `hidden / force / value` 一起打出来——一条日志就能分清"没清"与"清了被拦"。
- 验收靠**帧级 A/B**：旧批次 5/5 命中、新批次 0 命中，比"我看了一眼没问题"可靠得多。

## 8.8 别再犯："有实现 + 有单测" ≠ "在跑"

2026-11-02 实测事故：`app` 加了 `setBase` / `baseStatic` / `frame` / `suspendBase` / `markBaseDirty` 五个 API，每个都有断言，**生产里一次都没被调用**（`grep -c "APP\.render" = 0`）。于是：
- 我以为"棋盘不丢"有机制证据（`baseStatic` 在保护），实际棋盘不丢是因为**覆盖屏用独立实例**；
- 整轮判断建立在空转代码上。

**判据（写进交付检查表）**：
1. 新增一个 API 给生产用，**同一轮**必须给出"生产在调用它"的读数（`grep -c` 或日志）；
2. 做不到就标 `EXPERIMENTAL` 并在文件头写清"谁在用、为什么没接"；
3. 单测证明的是"这段代码如果被调用会怎样"，**不证明它被调用**。

**顺带一条设计结论**：把"每帧渲染"归口到一个 `tick` 的前提是——渲染调用是**一段连续的 phase**。若渲染是"状态写入的即时观察者"（散在条件分支里、注释写明要立刻刷），硬搬只有两条路：把条件判断搬进 tick（tick 变游戏逻辑）或延后到帧末（丢语义）。**先确认结构，再定架构**——否则会做出一层没人用的框架。

## 8.9 真机与本地分叉的根因：同一事实两处表达（2026-11-16，代价三轮返工）

连续三轮真机「全是 bug、模拟器全绿」，病根是同一条：**同一个事实被两处各自表达，其中一处漂移了**。

| 事故 | 那个"事实" | A 处 | B 处 |
|---|---|---|---|
| 横幅位置 | 横幅该在哪 | `ui.lua` 的 plan | `main.lua` 的 layoutDual 硬编码坐标 |
| 文字模板判据 | 什么算文字模板 | 探测 `probeTextRaw`（能建就行） | `accept`（必须读得到 text） |
| 用哪个 guid | 拿什么建控件 | 探测结果 `TEMPLATES.cell` | 配置原始 `TPL_GUIDS.cell` |
| 候选表键名 | 文字模板表叫什么 | `templates.lua` 知道 `stext→settleText` | `platform.lua` 不知道 |

**为什么本地发现不了**：兜底/mock 把错误吸收了。
- mock 节点走 `__kind` 分支，永远不走真机的字段探测分支；
- 兜底扫描区间恰好包含模拟器的模板 guid，**错误被救场**（真机真实 guid 在区间外）。

### 五条判据（可直接执行）

1. **同一个事实只准有一个表达处**。看到两处都在算同一件事（坐标/判据/键名/guid），先合并再修 bug。
2. **兜底必须大声**。降级分支要有专用日志词（如 `scan ok`），并且有门禁盯着它不出现。
3. **"没打 reject" 是信息**。`候选表为空` 与 `候选被试完` 必须打**不同**的日志——
   否则会像我一样按错的层修一轮（第一轮改能力判据，方向完全错）。
4. **构建期能拦的绝不留给真机**。模板键契约（`tpl='xxx'` 必须在 config 里有同名候选表）
   是纯静态、毫秒级的检查，直接对应第四例。
5. **模拟器全绿 ≠ 真机能跑**。凡依赖"引擎给的 guid / 字段可读性 / 真实分辨率"的假设，
   都要问：模拟器在这一层真的等价吗？

### 真机日志的判据顺序（照着走，不要跳）

```bash
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log.py <log.gia> lua \
  | grep -inE "platform fail|cands=0|scan ok|bg pool|bg cover"
```
1. 有 `tpl X reject` → **能力判据**问题（accept 依赖了真机读不到的字段）
2. 只有 `all candidates rejected`、**无** reject → **候选表没查到**（键名/扫描范围）
3. 出现 `scan ok` → 配置 guid 过期，被兜底救场，必须改配置

### 本项目已有的机械防线（别再徒手查）

| 层 | 防线 |
|---|---|
| 构建期 | `tests-lua/tpl_contract_test.lua`（模板键契约）· `qxqy/build.mjs` 的占位符残留闸门 |
| 运行期 | `qxqy/scan-runtime-errors.mjs` 的 `CONFIG-DRIFT` / `TPL-KEY-MISS` |
| 模拟器保真 | `playStart({ templateRenumber: N })` 模拟真机 guid 重编号（另一个仓库） |

完整方案见 `workspace/tetris/docs/v624-error-prevention.md`。
