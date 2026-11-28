// @gsts:signals

import { defineSignal } from 'genshin-ts/runtime/core'

// 与地图 hl（1073741834）里已注册的信号**逐字一致**（名字 + 参数名 + 参数类型 + 参数顺序）。
// ⚠ 参数表一改，地图里的注册表必须一起改（`gsts assets:signals update --target-signal <名> --name <名> --param …`），
//   否则 `--noinject` 编译期就报 "signal is not registered in target map" 或参数类型不符。
export const Signal = {
  // 真结算：客户端按 Q / 点胶囊满 2 分钟后发。
  // who = 发送信号的玩家实体（v6.40 起带：客户端 AddEntity(Enum.CustomVariableEntityType.PlayerSelf)）——
  // 之前零参时服务端只能拿「场上玩家列表第 0 个」，双设备（PC 手机）会结算错人。
  "tetris_settle": defineSignal("tetris_settle", [
    ['who', 'entity'],
  ]),
  // 成就上报（v6.39）。用**一条带参信号**而不是每条成就一个零参信号：
  //   ① 地图里只需注册一次（注册是写 .gil 的破坏性操作，越少越好）；
  //   ② 下一步的「通用通知系统」还要复用同一通道。
  // id = 编辑器里配的成就序号；delta = 本次进度增量（累计型传本局增量，一次性传 1）；
  // who = 发送者玩家实体（同 tetris_settle，v6.40 起带）。
  "tetris_ach": defineSignal("tetris_ach", [
    ['id', 'int'],
    ['delta', 'int'],
    ['who', 'entity'],
  ]),
} as const
