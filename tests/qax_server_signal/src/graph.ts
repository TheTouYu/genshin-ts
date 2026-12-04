// 服务端图 fixture：C-SERVER-SIGNAL（服务器图 → 客户端脚本信号）最小闭环。
//
// 目标地图 1073741852「QAX API 测试台」已注册两个信号（assets:signals inspect 读回）：
//   qax_ping send=1610612741 monitor=1610612742 server=1610612743 clientScript=1610612737 params=[value:int]
//   qax_pong send=1610612744 monitor=1610612745 server=1610612746 clientScript=1610612738 params=[value:int]
//
// 本图做两件事，客户端 Lua（script:RegisterServerSignalHandler('qax_pong', cb)）都能观察到：
//   ① 关卡实体创建时（图挂载在关卡实体 1094713345；真机已验证该事件「启动即打」）发 qax_pong(1111)；
//   ② 监听客户端 Lua 发的 qax_ping(value)，回 qax_pong(value + 1)。
//      客户端注册完 handler 再发 ping，即可消除「启动瞬间客户端还没注册」的竞态；
//      value+1 同时证明两端参数编码（ping 的 int 参数能进服务器图，pong 的 int 参数能进客户端 Lua）。
//
// 目标玩家 pin（cpi=6）取法：服务端图没有 getSelfEntity()=玩家 的保证（挂关卡实体时 self=关卡实体，
// 不是玩家）；服务器图可用并经验证的取法是
//   f.getSpecifiedTypeOfEntitiesOnTheField(EntityType.Player) → f.getCorrespondingValueFromList(list, 0n)
// 注意 getListOfPlayerEntitiesOnTheField 是**客户端图独占**节点（src/definitions/client_nodes.ts），别抄。
//
// 图 ID 1073741825 = 目标地图 root10 服务端段分配值：该图当前 0 张节点图 → nextGraphId() 返回
// DEFAULT_GRAPH_ID=1073741825。由 tests/qax_server_signal/tools/preflight.mts 读回核对，不许猜。
// 若地图后来新增了服务端图（编辑器差分/试玩保存），preflight 会打印新值：改这里一行重编即可；
// 候选注入链也会断言 `assets:node-graphs create` 实际分配的 id 与本常量一致，不一致即停。
import { EntityType } from 'genshin-ts/definitions/enum'
import { defineSignal, g } from 'genshin-ts/runtime/core'

const Ping = defineSignal('qax_ping', [['value', 'int']])
const Pong = defineSignal('qax_pong', [['value', 'int']])

const GRAPH_ID = 1073741825
/** 关卡实体创建时发的那一发 pong 值（客户端据此区分「启动路径」）。 */
const ARM_PONG_VALUE = 1111n

g
  .server({ id: GRAPH_ID, name: '_GSTS_qax_server_signal' })
  .on('whenEntityIsCreated', (_evt, f) => {
    f.printString('qax-server-signal-armed')
    const players = f.getSpecifiedTypeOfEntitiesOnTheField(EntityType.Player)
    const player = f.getCorrespondingValueFromList(players, 0n)
    f.sendSignalToClientScript(Pong, player, ARM_PONG_VALUE)
  })
  .onSignal(Ping, (evt, f) => {
    // 客户端触发路径：收到 qax_ping(value) 就回 qax_pong(value + 1)。
    f.printString('qax-server-signal-pong')
    const players = f.getSpecifiedTypeOfEntitiesOnTheField(EntityType.Player)
    const player = f.getCorrespondingValueFromList(players, 0n)
    f.sendSignalToClientScript(Pong, player, f.addition(evt.params.value, 1n))
  })
