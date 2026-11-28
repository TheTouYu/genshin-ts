// @gsts:signals

import { defineSignal } from 'genshin-ts/runtime/core'

// 与地图 hl（1073741834）里已注册的 tetris_settle 完全一致：空参
export const Signal = {
  "tetris_settle": defineSignal("tetris_settle", []),
  // v6.39 成就上报。用**一条带两参的信号**而不是每条成就一个零参信号：
  //   ① 地图里只需注册一次（注册是写 .gil 的破坏性操作，越少越好）；
  //   ② 下一步的「通用通知系统」客户端侧还要读回「哪个成就达成了」，同一通道可复用。
  // id = 编辑器里配的成就序号；delta = 本次进度增量（累计型成就传当局增量，一次性的传 1）。
  "tetris_ach": defineSignal("tetris_ach", [
    ['id', 'int'],
    ['delta', 'int'],
  ]),
} as const
