# 23 客户端 ↔ 服务器 通道：信号 / 全局自定义变量 / 身份

> 状态：**身份链路已真机闭合**（v6.46，2026-11-29）。来源分层标注：`[文档]`=官方客户端控件 API 文档原文；
> `[实测]`=本仓真机日志/解码；`[待验]`=有文档依据但本项目未在真机跑过。
> 触发场景：Lua 要向服务器报告一件事（成就、结算、死亡、分数）、服务端要按玩家分别处理、
> 或出现「两台设备一起玩，结果全落到同一个人身上」。
> **§7 是照着做就能落地的七步教程**（含每步的命令与验收锚）。

## 0. 一句话

Lua 客户端与服务器之间**只有两条通道**：**信号**（`ServerSignal`，客户端→服务器）与
**信号 + 自定义变量**（服务器→客户端：`发送客户端脚本信号` / `设置自定义变量`）。
**信号能带「值」，带不了「我是谁」**；身份只能由**服务端自己发下去**（每 10 秒给每个玩家盖一次座位号），
客户端缓存后当普通 int 参数回带 —— 客户端**读不到**自己的变量（`PlayerSelf` 作用域实测 nil）。

## 1. 客户端 → 服务器：`ServerSignal`（`[文档]`）

- 创建：`game.ServerSignal(signalName: string) → ServerSignal`（工厂形态），
  另有静态形态 `game.ServerSignal.send(name, ...)`。**两种形态不是所有版本都有**，先探测再二选一：

  ```lua
  local ok = pcall(function() return game.ServerSignal.send end)
  if ok then game.ServerSignal.send('名', 1)                    -- 静态形态
  else local s = game.ServerSignal('名'); s:AddInt(1); s:SendSignal() end  -- 工厂形态
  ```

  参考实现：`workspace/tetris/lua/main.lua` 的 `probeSettleSignalForm()` / `sendSettleSignal()` / `achPost()`。
- 参数方法全表（顺序即服务器端信号参数顺序）：

  | 方法 | 说明 |
  |---|---|
  | `ServerSignal:AddParam(paramType: ParamType, paramValue: any)` | 通用入口，`ParamType` = Entity/EntityList/Int/IntList/Bool/BoolList/… |
  | `AddInt(intValue) / AddIntList(integer[])` | 整数 / 整数列表 |
  | `AddFloat(number) / AddFloatList(number[])` | 浮点 / 浮点列表 |
  | `AddString(string) / AddStringList(string[])` | 字符串 / 字符串列表 |
  | `AddBool(boolean) / AddBoolList(boolean[])` | 布尔 / 布尔列表 |
  | `AddVector3(table{x,y,z}) / AddVector3List(table[])` | 三维向量 / 列表 |
  | `AddGuid(integer) / AddGuidList(integer[])` | GUID / GUID 列表 |
  | **`AddEntity(integer) / AddEntityList(integer[])`** | **实体参数：签名是整数（实体 id），不是「玩家自身」枚举**（见 §3） |
  | `AddPrefabId(integer) / AddConfigId(integer)`（及 `*List`） | 元件 / 配置 id |
  | `SendSignal()` | 发送（参数要按服务器信号定义的类型逐个填齐，否则服务端收不到或全空） |

- **服务器侧必须先在关卡里注册同名同参的信号**：节点图编译期就会校验，未注册直接报
  `[error] signal is not registered in target map: <名>`（`src/compiler/ir_to_gia_transform/build_signal_definition.ts`）。
  注册命令：`gsts assets:signals register --map-id <id> --name <名> --param a:int --param b:int --write`
  （两 int 以上参数要有 donor 模板；单/双 int 用 builtin layout 即可）。
- `[文档]` 联机时服务器发信号延迟**最低 100ms** —— 别用它做逐帧同步。

## 2. 服务器 → 客户端：发送客户端脚本信号（`[文档]`）

- 节点：**发送客户端脚本信号**（服务端图）→ Lua 侧 `script:RegisterServerSignalHandler(signalName, fun(signalName, signalParams[]))`
  / `script:UnregisterServerSignalHandler(name)`。
- 方向是**单向**的：客户端不能「调用」节点图，节点图也不能读 Lua 内存；两边唯一共享面就是这两条通道。

## 3. 身份问题：谁发的？（`[实测]` + `[文档]`）

**结论：信号不带发送者身份。**

- 服务端「监听信号」节点三出参：`事件源实体` / `事件源GUID` / `信号来源实体`。
  官方解释：前两个是「**与节点图关联的实体**」（即图宿主 self），第三个是「使用【发送信号】节点发送该信号的实体」。
- `[实测]` 2026-11-29 真机日志（图挂在关卡实体 1094713345 上，PC 与移动端各发几十包，
  34/34 条 `复合:监听信号` 记录）：三出参**恒为** `Entity=1 / GUID=1094713345 / Entity=1`。
  即客户端脚本发包时三者都退化成关卡实体 —— **拿不到发送者**。
- `[文档]` 官方措辞：`向服务器节点图发送信号`「…**所有服务器节点图都可以监听到该信号**」——广播语义，不是定向。
- 客户端侧也**没有「我是谁」的接口**：`game.*` 全集 26 个
  （DestroyClientUIControl / FindClientUIRoot / GetClientUIControl / GetClientUIRoots / GetControllerFocus /
  GetControllerLeftStickAxis / GetControllerRightStickAxis / GetCursorUIPos / **GetDevice** /
  GetGlobalCustomVariableValue / GetLanguageType / GetStageMode / GetText / GetUICanvasSize /
  InstantiateClientUIControl / IsAudioAlive / IsLevelTimePaused / IsTestPlay / PauseLevelTime / PlayAudio2D /
  PrintClientUITree / ServerSignal / SetControllerFocus / StopAudio / Tween / TweenSequence），
  唯一 setter 是 `SetControllerFocus`。

**反模式（都在本项目真实发生过）**：

| 反模式 | 后果 |
|---|---|
| 服务端用 `getListOfPlayerEntitiesOnTheField()[0]` 当「发信号的玩家」 | 单机/单人测永远不露馅；两人以上**成就与结算全落到列表第 0 个人**（2026-11-29 实锤：列表 `[2,4]`，写成就恒 `IN0:Entity=2`） |
| 期望 `事件源实体`/`信号来源实体` 带玩家 | 恒为图宿主（关卡实体） |
| 拿 UI 事件当身份通道 | UI 事件确实带触发玩家，但只覆盖「点击界面控件」这类离散动作，Lua 造出来的客户端控件不触发它，也带不了 Lua 算出的数值 |
| 用 `Enum.CustomVariableEntityType` 当信号参数类型 | `AddEntity` 签名是 `integer`；该枚举是**变量作用域**枚举，出现在 `GetGlobalCustomVariableValue` / `RegisterCustomVariableChangedHandler` 的签名里，不在信号参数签名里 |

## 4. 身份的正确做法：座位号握手（`[实测]` 已闭合，2026-11-29 v6.46）

**一句话配方**：服务端**每 10 秒给每个在场玩家盖一次座位号**（实体自定义变量 + 定向推送），
客户端把它缓存在内存里，之后**每条信号都带这个 int**；服务端用「座位号 → 玩家 GUID → 玩家实体」
还原发送者，**不再用 `players[0]`**。

### 4.1 为什么不是「客户端读自己的变量」

`Enum.CustomVariableEntityType`（`Level` 关卡 / **`PlayerSelf` 玩家自身** / **`AvatarSelf` 角色自身**）
在官方文档里只出现在 `game.GetGlobalCustomVariableValue(entityType, name)` 与
`script:RegisterCustomVariableChangedHandler(entityType, name, cb)` 的签名里，是**变量作用域**枚举。

`[实测]` 真机（2026-11-29 18:44 日志）：服务端确实把 `tetris_seat` 写进了玩家实体变量
（`Set Custom Variable(实体2, tetris_seat, 5)`），但客户端
`game.GetGlobalCustomVariableValue(Enum.CustomVariableEntityType.PlayerSelf, 'tetris_seat')`
**读到 nil**，信号参数在服务端显示为空值（不是 0）。⇒ **「PlayerSelf 作用域 = 玩家实体自定义变量」不成立**，
别在这条上做设计；能用的只有下面这条「服务端推、客户端缓存」。

### 4.2 服务端：三个动作

```ts
// ① 地图侧前置（一次性）：玩家模板声明变量 + 注册信号参数
//   gsts assets:custom-variables --entity <玩家模板id> --vars "seat=0" --write
//   gsts assets:signals update --target-signal <信号名> --param id:int --param delta:int --param seat:int --write

// ② 每 10 秒盖章（repeat 定时器）：写实体变量 + 定向推送到该玩家的客户端脚本
f.listIterationLoop(players, (p) => {
  const seatId = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p));
  f.setCustomVariable(p, new str(SEAT_VAR), seatId, true);      // 实体变量（服务端自己读）
  f.sendSignalToClientScript('tetris_seat', p, seatId);          // 目标玩家 pin=6，参数从 pin=7 起
});

// ③ 收到业务信号时还原发送者：座位号 → GUID → 实体 → 必须校验在场
const who = f.queryEntityByGuid(f.getPlayerGuidByPlayerId(evt.params.seat));
f.doubleBranch(f.queryIfEntityIsOnTheField(who),
  () => { /* 定向记账/结算 */ },
  () => { /* 座位号无效：单人才兜底，多人不记 */ });
```

- **盖章必须循环**，不能只在开局盖一次：`[实测]` 移动端第 115 秒才加入，开局那次盖章时它不在场，
  于是它前 115 秒发的所有事件都拿不到座位号。用 10 秒 repeat 定时器（`SEAT_STAMP_SEC = 10`）。
- **座位号不是 1/2**：它来自 `getPlayerIdByPlayerGuid`，实测是 **5 和 1**（玩家序号由引擎分配），
  任何「第 i 个玩家 ⇒ 序号 i」的假设都会错。
- 目标玩家脚位：`复合:发送客户端脚本信号` 的 `目标玩家` = pin **6**，参数从 pin **7** 起，
  信号名在 `ClientExecNode.compositePinIndex = 4`。DSL：`f.sendSignalToClientScript(名, 玩家实体, ...参数)`。

### 4.3 客户端：缓存 + 回带 + 自证

```lua
-- ① 收推送：参数可能是「裸值数组」也可能是 {type,value} 表数组，两种都要认
script:RegisterServerSignalHandler('tetris_seat', function(name, params)
  local v = nil
  if type(params) == 'table' then
    local p0 = params[1]
    if type(p0) == 'table' then v = p0.value or p0[2] else v = p0 end
  end
  v = tonumber(v)
  if v and v > 0 then SEAT.value = v; print('seat pushed=' .. tostring(v)) end
end)

-- ② 每条信号都带上它；未知发 -1（**绝不能发 0**：真机上 AddInt(0) 到服务端会变成"空参数"）
local function seatOrUnknown() return (SEAT.value and SEAT.value > 0) and SEAT.value or -1 end
sig:AddInt(id); sig:AddInt(delta); sig:AddInt(seatOrUnknown()); sig:SendSignal()

-- ③ 自证：收到推送后立刻回一条 ack（delta = 本机缓存的座位号），服务端按 delta 打印
--    两个 ack 的 delta 不同 ⇒ 推送是按玩家派发的；相同 ⇒ 推送变成广播，页面全串
script:RegisterServerSignalHandler('tetris_seat', function() FN.achPost(98, SEAT.value, false) end)
```

`[实测]` 为什么必须自带 ack：**客户端 `print()` 不进 `Beyond_Debug_Log`**
（搜 `seat pushed` / `ach sent` / `build v6` 全部 not found），客户端侧事实**只能靠信号把结论带回服务端**打点。
另外**移动端日志拿不到**（PC 与手机不连通）——跨端取证一律走「服务端 print」，因为信号本来就发给服务器。

### 4.4 服务端落账的三条铁律（踩过才写的）

| 规则 | 为什么 |
|---|---|
| 座位号无效时**不要**写全房间 | v6.42 的回落是 `listIterationLoop(players, …)` ⇒ 手机操作把成就记到了 PC 头上（用户实测：「移动端结算导致 PC 也结算了并且 PC 也触发了成就」） |
| 座位号无效时只有**场上恰好 1 人**才兜底 | 单机单人不能因为拿不到座位号就彻底不记；多人时必须宁可不记，只打日志（`ach-noseat`） |
| **结算关卡是房间级**动作 | 节点表里没有「让单个玩家离开关卡」的节点（只有 `结算关卡` / `设置玩家结算成功状态` / `设置阵营结算成功状态`）⇒「一端结算两端一起结束」改不掉，能改的只有「谁拿什么结果」 |

## 5. 文档来源与取法（下次别再找一遍）

- 本地全文：`research/千星知识图谱/learn-lua71/官方API文档-客户端控件.md`（2026-09-30 抓取，65 KB）——
  §9 `ServerSignal`、`Enum.ParamType`、`Enum.CustomVariableEntityType` 都在里面。
- 社区镜像（同一 page id `mhtakr07vej4` 的 markdown 全文，2026-09-25 抓取，67 KB）：
  `https://raw.githubusercontent.com/1475505/Miliastra-knowledge/main/client/mhtakr07vej4_客户端控件API文档.md`
  —— **用 `curl.exe -L` 直取可用**（`web_fetch` 对 raw.githubusercontent 会 `fetch failed`；`ghproxy.net/https://raw.githubusercontent.com/...` 也可用）。
  同目录还有 `mhbgxf0nynww_客户端控件和客户端脚本.md`（概念页，讲两条通道的用途）。
- 官方页 `https://act.mihoyo.com/ys/ugc/tutorial/detail/<id>` 是 SPA，正文由
  `https://api-micreator.mihoyo.com/kolugc_tutorial/v1/tutorial/get_tutorial_data?tutorial_lang=zh_cn` 下发，
  **直连返回 `retcode -502`**（需要站点侧会话/签名）—— 不要试图直取，走镜像或本地文档。
- 本仓远程知识库 `miliastra-knowledge`（`ugc.070077.xyz`）**不含**这篇客户端 API 文档（只有节点/编辑器文档），别去那里找。

## 6. 写通道代码前的判据清单

- [ ] 服务器侧信号已注册、参数类型与顺序和 `AddXxx` 调用**逐个对齐**（对不上=收到空/类型错）。
- [ ] 形态探测过（静态 `send` vs 工厂），真机日志里能看到 `sig sent name=… params=…` 锚。
- [ ] 需要身份时：走 §4 的座位号握手，**没有**任何地方依赖 `players[0]` 或信号三出参。
- [ ] 座位号参数**未知时发 -1**，不发 0（0 到服务端会变成空参数）；服务端把 `-1 / 空 / 解析失败` 统一当"无身份"。
- [ ] 双设备验收：两个玩家各触发一次，服务端打印的接收值 / 写入的成就与结算**各自命中自己**。
- [ ] 验收前确认**游戏内「日志详情」已勾选**（不勾只有文本记录、没有执行帧，等于半个仪器）；
      移动端日志拿不到，双端问题只能用「服务端 print」取证。

## 7. 从零接一条「多人归属」链路的七步（照着做）

0. **定信号参数**：业务参数 + `seat:int`（例如 `[id:int, delta:int, seat:int]`）。
   地图侧注册：`gsts assets:signals update --target-signal <名> --param … --write`；
   仓库里的 `src/resources/signals.ts`（CLI 提取）与示例自己的 `examples/<demo>/src/resources/signals.ts`**两处都要改**，
   否则编译期报 `Invalid value type: int`。
1. **玩家模板声明变量**：`gsts assets:custom-variables --entity <玩家模板id> --vars "seat=0" --write`
   （该命令不同步 Temp，写完手工拷 Save→Temp）。
2. **服务端每 10 秒盖章**（§4.2 ②）：`setCustomVariable` 写实体变量 + `sendSignalToClientScript` 定向推送；
   日志锚 `seat-tick` / `seat-stamp`。
3. **客户端缓存**（§4.3 ①）：`script:RegisterServerSignalHandler` 两种参数形态都要认，>0 才写入缓存。
4. **客户端回带 + ack**（§4.3 ②③）：所有业务信号末尾 `AddInt(seatOrUnknown())`；
   收到推送立刻回 `achPost(98, SEAT.value)` 做自证。
5. **服务端还原 + 校验**（§4.2 ③）：`getPlayerGuidByPlayerId` → `queryEntityByGuid` → `queryIfEntityIsOnTheField`；
   命中打 `xxx-seat`，未命中打 `xxx-noseat`，**单人才兜底、多人不记**。
6. **部署**：`deploy` 脚本的模块清单必须自动对账（`autoMods`），手写 `MODS = []` 会静默漏部署 Lua 模块
   （本项目因此白跑一次试玩：改了 `view_skill`/`config`，地图里还是旧字节）。
7. **真机验收**：勾「日志详情」→ 手机端做一次可触发动作 → 看服务端文本锚
   （`ach-seat` 命中、`ack-d1`/`ack-d5` 两个不同值、`ach-noseat` 为 0 次）+ 帧值核对 `Increase Achievement Progress Tally` 的 `IN0` 实体。

