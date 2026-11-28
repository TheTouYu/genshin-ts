# 23 客户端 ↔ 服务器 通道：信号 / 全局自定义变量 / 身份

> 状态：**部分已验证**。来源分层标注：`[文档]`=官方客户端控件 API 文档原文；`[实测]`=本仓真机日志/解码；
> `[待验]`=有文档依据但本项目未在真机跑过。
> 触发场景：Lua 要向服务器报告一件事（成就、结算、死亡、分数）、服务端要按玩家分别处理、
> 或出现「两台设备一起玩，结果全落到同一个人身上」。

## 0. 一句话

Lua 客户端与服务器之间**只有两条通道**：**信号**（`ServerSignal`）与**全局自定义变量**
（`GetGlobalCustomVariableValue` / `RegisterCustomVariableChangedHandler`）。
**信号能带「值」，带不了「我是谁」**；要身份只能先把「座位号 / 玩家实体号」写进玩家自己的
自定义变量，客户端读自己那份，再当普通参数发出去。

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

## 4. 身份的正确做法：全局自定义变量（`[文档]`，本仓 `[待验]`）

`Enum.CustomVariableEntityType`：`Level`（关卡）/ **`PlayerSelf`（玩家自身）** / **`AvatarSelf`（角色自身）**。

- 客户端读自己的：`game.GetGlobalCustomVariableValue(Enum.CustomVariableEntityType.PlayerSelf, '变量名')`
- 客户端监听：`script:RegisterCustomVariableChangedHandler(Enum.CustomVariableEntityType.PlayerSelf, '变量名', cb)`
  （回调只给「实体类型 + 变量名」，**值要自己再读一次**；用 `Unregister…` 移除）
- 服务端写：节点 **设置自定义变量**（`目标实体, 变量名, 变量值, 是否触发事件`，目标实体填该玩家实体）；
  读：**获取自定义变量**（`目标实体, 变量名 → 变量值`）；事件：**自定义变量变化时**（`事件源实体, 事件源GUID, 变量名, 变化前值, 变化后值`）；
  另有 **查询自定义变量快照**。

**配方（身份握手）**：

1. 服务器在开局（玩家实体创建后）把该玩家的**座位号 / 玩家实体 id** 写进他自己的自定义变量，
   如 `设置自定义变量(玩家实体X, 'seat', 1, false)`；
2. 客户端要报事时：`local seat = game.GetGlobalCustomVariableValue(Enum.CustomVariableEntityType.PlayerSelf, 'seat')`
   → `sig:AddInt(seat)`（或 `AddEntity(实体id)`）；
3. 服务器按这个参数定位玩家（或与 `getListOfPlayerEntitiesOnTheField()` 比对），**不再用 `players[0]`**。

`[待验]` 两点必须在真机闭掉，别在代码里假设：

- `PlayerSelf` 读到的**是不是**服务器给「该玩家」写的那一份（可能读的是关卡变量或空）；
- 写玩家变量走实体自定义变量作用域时，客户端 `PlayerSelf` 能不能看见（作用域映射关系未验）。
  验法：两台设备各发一次，服务端打印收到的值 —— **必须互不相同，且与服务器写入值一致**；一致即闭合。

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
- [ ] 需要身份时：走 §4 的变量握手，**没有**任何地方依赖 `players[0]` 或信号三出参。
- [ ] 双设备验收：两个玩家各触发一次，服务端打印的接收值 / 写入的成就与结算**各自命中自己**。
