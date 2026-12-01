// @gsts:signals

import { defineSignal } from 'genshin-ts/runtime/core'

// 与地图 hl（1073741834）里已注册的信号**逐字一致**（名字 + 参数名 + 参数类型 + 参数顺序）。
// ⚠ 参数表一改，地图里的注册表必须一起改（`gsts assets:signals update --target-signal <名> --name <名> --param …`），
//   否则 `--noinject` 编译期就报 "signal is not registered in target map" 或参数类型不符。
export const Signal = {
  // 真结算：客户端按 Q / 点胶囊满 2 分钟后发。
  // seat = 发送者自己的**座位号（玩家序号，int）**。
  // 为什么不用实体参数 who（v6.40 试过）：客户端 `AddEntity(PlayerSelf)` 到服务端解析不出玩家实体
  // （两次试玩 7×ach-fallback / 1×settle-fallback），所以改走「服务端写自定义变量、客户端读 PlayerSelf
  // 作用域、把序号以 int 发回」——服务端再用 根据玩家序号获取玩家GUID + 以GUID查询实体 还原。
  "tetris_settle": defineSignal("tetris_settle", [
    ['seat', 'int'],
  ]),
  // 成就上报（v6.39）。用**一条带参信号**而不是每条成就一个零参信号：
  //   ① 地图里只需注册一次（注册是写 .gil 的破坏性操作，越少越好）；
  //   ② 下一步的「通用通知系统」还要复用同一通道。
  // id = 编辑器里配的成就序号；delta = 本次进度增量（累计型传本局增量，一次性传 1）；
  // seat = 发送者座位号（同 tetris_settle）。
  "tetris_ach": defineSignal("tetris_ach", [
    ['id', 'int'],
    ['delta', 'int'],
    ['seat', 'int'],
  ]),
  // 成就通知（v6.49）：**服务端 → 客户端脚本**那条通道（不是上面两条的客户端→服务端）。
  // 发射节点是 `sendSignalToClientScript(name, targetPlayer, ...params)`（本轮新补的 DSL，
  // 对应编辑器里信号注册自动写出的第四份内置复合「发送客户端脚本信号」）；
  // 客户端用 `script:RegisterServerSignalHandler('tetris_ach_toast', cb)` 收。
  // 只带 id：名称/稀有度/描述是**客户端文案表**（copy.lua M.ACH）的事，不从服务器搬字符串。
  "tetris_ach_toast": defineSignal("tetris_ach_toast", [
    ['id', 'int'],
  ]),
} as const
