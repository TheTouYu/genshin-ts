---
name: simulator-2d-route
description: 千星模拟器「2D 界面 + Lua」生产线——把 UI 控件与 Lua 游戏逻辑在模拟器里编出来、试玩、导出 GIA，再进真机。当任务涉及：模拟器、qxqy_studio_* 工具、UI 转 JSON/GIA、Authoring JSON、客户端控件模板/容器、Lua 脚本挂载与 require、试玩队列/runCase、画布与多设备布局、图元素材（imageId 100001–100006）、或"先模拟器后真机"的路线选择——使用本技能。它是**我方生态里的一条生产线**（另有编辑器/GIL 直写路线与真机自动化路线），与全局插件技能 `qxqy-simulator`（工具细节参考）和 `qxqy-game-studio`（七步工作流参考）**职责分离**：路线选择、与我方 CLI/技能的衔接看本技能。
---

# 模拟器 2D 生产线（simulator-2d-route）

方块大战常规 Lua 部署入口为 `node qxqy/deploy-quick.mjs`，一分钟目标及实测见 [快速部署](../lua-2d-ui-game-build/references/25-fast-deploy.md)。

## 定位：它在我方生态里的位置

我方千星生产能力有三条生产线，**先选线再动手**：

| 生产线 | 入口 | 强项 | 终裁 |
|---|---|---|---|
| **模拟器 2D 路线**（本技能） | `qxqy_studio_*` MCP · `gsts client:sim` | 迭代快、无 GUI 抖动、可 `runCase` 批量回归、UI/Lua 一体化 | 模拟器绿 ≠ 真机过 |
| 编辑器/GIL 直写路线 | `gsts assets:*` · `maps:*` | 覆盖全生态（节点图/静态模型/变量/信号/地形/结构体…） | 编辑器能打开 + 真机 |
| 真机自动化路线 | `device-playtest-loop` | 真实输入/渲染/负载；真机 API 差异 | 用户终裁 |

**选线判据**：能不能在模拟器里证明？能 → 先模拟器（快）；只有模拟器证明不了的（真实输入手感、真机渲染、真机 API 差异、真实负载）→ 真机。
**UI 与 Lua 的差异**：模拟器预览只给图元 `100001–100006`，其余 imageId 显示缺失框（这是预览限制，**不是 Lua 错误**）。


## 本机路径与环境（Win11，2026-12-01 校正；旧 Wine 路径已废弃）

- 游戏存档：`%LOCALAPPDATA%Low\miHoYo\原神\BeyondLocal\<uid>\`——地图 `<uid>\Beyond_Local_Save_Level\<mapId>\<mapId>.gil`，
  Temp `<uid>\Temp\<mapId>.gil`（写完必须手动 Copy，两份要同 SHA）；日志 `<uid>\Beyond_Debug_Log\`。本机 uid=`110170759`。
- 模拟器根：`<simRoot>`；Web 端口 4173，存档列表扫 workspace 下带 `qxqy-simulator-save` 的 `.json`（按 mtime 最新 50）。
- 探针范式（`node --import "file:///…/hooks.mjs" probe.mjs`，`openPlay(canvas)` + `p.get({view:true,inspect:true})`）：
  - **SAVE 新鲜度断言**：`SAVE` 的 mtime 必须晚于 `lua/` 最新改动，否则先跑 `sync-save.mjs`；改完 Lua 不重跑 = 测的是旧代码（v6.64 踩过）。
  - 画布预设：`pc-16-9 1600×900` / `pc-21-9 2100×900` / `pc-3440-1440` / `mobile-16-9 1280×720` / `mobile-19.5-9 1560×720` / `mobile-4-3 1280×960` / `mobile-2400-1080`；
    **没有 2013×899**（真机常见尺寸），该档位用无头单测覆盖布局，探针用同 S 的 pc-16-9 代偿。
  - `textWidth/fits` 是模拟器自算，**真机度量不同**（同一串模拟器 756、真机更窄）；判「装不装得下」用保守估宽 + 引擎 `adaptiveFontSize`，别只信 fits。

## 入口

| 工具 | 用途 | 要点 |
|---|---|---|
| `qxqy_studio_get` / `_patch` | 读工程无损 JSON / 改工程 | `patch` 带 `expectedRevision`，成功后 +1 |
| `qxqy_studio_ui_screenshot` | 编辑器舞台 PNG | 不需要打开模拟器标签 |
| `qxqy_studio_play_screenshot` | 试玩 Runtime PNG | 需已 `start`；不推进 Runtime |
| `qxqy_studio_load` | 列出/拉取工作区存档 | 不传 `path` 只列 |
| `qxqy_studio_play` | 试玩控制（见下） | |
| **`gsts client:sim`** | **headless 桥**（spawn 模拟器 `studio/cli.mjs`） | 动作 `get/patch/playStart/playRun/playStop`；`--sim-root` 默认 `/home/h/miliastra-beyond-simulator`；**适合脚本化回归** |

`play` 动作：`start`（重建运行时；`canvasId` 选设备、`playerCount` 1–8）、`device`、`view`（切玩家视角，不重建）、`get`、`step(dt)`、`pointer`（move/down/up/click，坐标=当前画布像素）、`key`（脚本已注册监听的键名）、`click`（按控件名）、`pause/resume`、`stop`、`serverGet/Set/Send`、`history`/`saveCase`/`runCase`（用例可钉 `canvasId`/`playerCount`）。
未 `start` 时 `pointer/key/click` 报 `play session has not started`。

常用 `patch` op：`select` · `pick(x/y)` · `setCanvas` · `addScript`/`updateScript`/`removeScript` · `setServerLogic` · `newAsset` · `addTemplate` · `add`/`reparent`/`moveSibling`/`remove` · `set(id,key,value)` · `setControlGuid`/`acknowledgeControlGuidChanges` · `replace`。
常用 `set` key：`posX/posY/width/height`、`rotationX/Y/Z`、`anchorType`、`anchorMinX/Y`、`anchorMaxX/Y`、`pivotX/Y`；`text`、`fontSize`、`imageId`、`enableMask`、`fillAmount`、按钮四态 `unavailable/hover/pressed/selectedChildId`、`syncAllDevices`；颜色 `#AARRGGBB`。
**`set` 对未知 key 直接报错**——以报错为准，按报错补字段。

## 三类资产与该记的领域规则

**资产**：`UI控件-服务端`（客户端控件容器，仅资源分组）· `UI控件-客户端`（可被实例化的模板）· `Lua 脚本`（由存档统一管理）。
**规则（写 op 前自查）**：

- **脚本挂到客户端控件上**；服务端"客户端控件容器"是资源分组，挂客户端脚本会被拒绝。
- **`require` 走导入根**：映射路径去掉 `.lua` 后加前缀 —— `pcall(require, "default_import_file/workspace/<slug>/<name>")`。
- **画布 5 个**：`pc-16-9`(1600×900) · `pc-21-9`(2100×900) · `mobile-16-9`(**1280×720**) · `mobile-19.5-9`(1560×720) · `mobile-4-3`(1280×960)；**原点左下**，锚点相对父矩形 0–1。
- **2D 布局基准 = 手机 16:9**：整屏构图在 `mobile-16-9` 必须完整可见；PC 用固定设计板 + `min(canvas/design)` 等比缩放（不足处留边）。**P0 至少覆盖 `mobile-16-9` 与 `pc-16-9`**。
- 缩放容器上层**先出现的兄弟节点会盖住后面的舞台**（同级绘制顺序）——把舞台放在正确的层级。
- **旋转进运行时，但点击命中按旋转前的轴对齐矩形**算。
- 切换设备 = 换画布宽高 + 选用对应平台 RectTransform 槽位（PC→KEYBOARD/KeyboardAndMouse，手机→TOUCHSCREEN/Mobile），锚点在新父矩形下重算。

## 工作流（与 `game-from-scratch` 的关系）

```text
设计（策划案/规则） → 测试用例（先于生产代码） → HTML 效果展示（给用户看体验）
→ 美术参考与素材 → Lua + UI 实现（本技能：模拟器里搭+跑）
→ 模拟器测试（runCase 批量回归 + 多设备画布）
→ 真机（device-playtest-loop；模拟器绿只是候选）
```

- 设计与美术阶段**不开模拟器**；有效 TDD Red 需要可运行骨架。
- 交付物是**能在真机跑的游戏**（Lua + 存档/GIA），HTML 只是体验沟通件。
- **索引变更纪律**：GIA 导入会重映射客户端控件索引 → 按 `controlGuidChanges` 走：改存档脚本源码 + 相关 Lua 引用（语义引用，不盲替同值数字）→ 核验后才 `acknowledgeControlGuidChanges` → 保存 → 重启试玩回归。
- 真机导入、脚本映射/挂载、真实索引校准、脚本目录绑定 → 见 `device-playtest-loop` 与 `git`/交付说明；**复制到磁盘 ≠ 真机已加载新代码**。
- **增量改 lua 的零导入直写**（地图已有脚本挂载时，别让用户手动导入/实机脚本同步）：`gsts assets:scripts mounts` 查执行中的脚本 guid → `assets:scripts update --guid <执行中> --source-file lua/main.lua --gil <图> --map-id <id> --write`（f5 内嵌+external+Temp 三同步）；完整判据见 `lua-2d-ui-game-build` 的 `12-deploy.md §2`（零导入直写，含 `--map-id` 必带、注入版铁律、数字形态判据）。

## 角色分工（与我方技能/上游插件技能）

| 层 | 谁 | 内容 |
|---|---|---|
| **路线选择 + 与我方生态衔接** | **本技能** | 何时走模拟器、与 `gsts` CLI / `game-from-scratch` / `device-playtest-loop` 的分工 |
| 工具与 op 全量细节 | 全局技能 `qxqy-simulator`（插件，上游） | 逐个 op 的字段、排障、用例队列写法 —— 按需查阅，**改动走我方 fork + PR** |
| 七步工作流（策划→真机） | 上游 `qxqy-game-studio`（**本机未安装**，2026-10-26 体检实测） | 步骤产物与交接清单 —— 需要时先 `dsh plugin add` 装上游插件，别按名字直接加载 |
| 真机试玩与取数 | `device-playtest-loop`（我方） | 开退试玩、注入、日志、判据 |
| 编辑器/GIL 资产面 | `genshin-ts-asset-operations` 等（我方） | 节点图/UI 控件/变量/信号/结构体… |

> 上游插件技能是**参考与借鉴对象**（引用→借鉴→超越）；我方生态（GIL 直写 + 真机自动化 + 日志取证）比它宽，遇到需要时在**我方 fork**里改进并 PR。

## 真机差异（2026-10-24 实证，模拟器绿 ≠ 真机绿）

导入真机后，模拟器上全绿的用例可能**一条都不成立**。已实证的差异面：

| 面 | 模拟器 | 真机 | 对策 |
|---|---|---|---|
| 键位注册 | `AddKeyEventListener('KeyboardXxxDown', fn)` 收字符串 | **只收 `Enum.KeyEventType.Xxx` 枚举值**，字符串抛 `KeyEventType expected, got string` | 先枚举、失败回落字符串，且**每个注册都 pcall** |
| 模板索引 | `InstantiateClientUIControl` 用 GIA 内 guid（如 1073742105） | 编辑器导入后**重编号**（如 1073741849） | 导入后按 `assets:ui list` 读实际 guid 回写 Lua 常量，并校验一致 |
| 异常 | 宿主报错可见 | **Lua 无护栏：一句抛错整段 OnStart 中断**，无报错浮层 | 生命周期内每段 pcall + 关键阶段 `print`（print 会落 Debug_Log 的 `'lua'` 字段） |
| 布局 | 固定画布 | 分辨率/比例不同，硬编码坐标会半出屏 | 一律按 `game.GetUICanvasSize()` 算，别写死 |
| 断言 | playRun 可断言控件字段（含 `imageColor`，有符号 int32） | 无该通道 | 真机只能靠 `print` + 试玩截图 |
| 字号 | 不执行字号上下限；`textWidth/fits` 偏保守 | `fontSize` 越界抛「字号超出限制」（platform:375），文字整条不画；v6.64 用 `adaptiveFontSize+minimumFontSize=12` | 真机日志 `字号超出限制`=0；不要用模拟器 fits 判真机 |
| 参照帧 | — | 参照图/帧可能是旧版本（v6.47 vs v6.64 差 225 控件/18 用时控件/toast 整屏） | 参照件必须带 build tag+`MODULE_FP`，与 oracle 同构建 |
| Windows CLI | — | `if (import.meta.url === "file://"+argv[1])` 在 Win 恒假 ⇒ 脚本 0.6s 空转 exit 0 | 成功=exit 0 ∧ 关键 stdout 行 ∧ 产物 mtime/sha |

### 模拟器证明不了的第三类：服务端节点图的运行时行为（2026-12-09 实测）

模拟器/L1 **不执行服务端节点图**——`gsts` 编译出的 server nodes 只是 GIA 资产；`runCase` 用例里的"服务端帧"
是用 `serverSet` 手造进客户端的。`playerCount` 虽然能设 1–8，但那是多客户端**画面**，不是多客户端**流程**
（没有真实信号路由/服务端图调度）。因此：

- **多客户端流程**（大厅投票/选座/准备/开局/结算、联机对局）**只能在真机验证**；模拟器全绿≠流程能跑。
- 服务端图的两条引擎语义（timer 事件按实体广播、图变量跨会话持久化）在模拟器里**不存在**，
  真机 bug 只能靠 **f22 日志**抓；部署后先读 f22 前 30 秒（见 `lua-2d-ui-game-build` 模块 24）。
- 模拟器能给的只有：客户端读帧/开屏/按键/关屏的接线（L1）与描述层视觉（L2）；报告里按层标注。

**排查第一步**（真机"有画面但不动"）：`python3 .agents/skills/debug-log-investigator/scripts/gia_log.py <最新.gia> records | grep "'lua'"` —— 先确认 OnStart 走没走完（最后那句 print 在不在），再看具体报错。

## 变更记录

| 日期 | 变更 |
|---|---|
| 2026-10-17 | 首版：把模拟器 2D 能力纳入我方能力体系（能力面来自插件 `skill.md` 盘点 + 节点图/资产技能交叉核对） |
| 2026-12-09 | 补「模拟器证明不了的第三类」：不执行服务端节点图 / 多客户端流程只能真机 / 部署后读 f22 前 30 秒（来源：tetris 多人联机真机首轮打回） |
