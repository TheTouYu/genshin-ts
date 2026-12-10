// 跨图交接：**服务端两张图之间唯一的数据通道是玩家实体自定义变量**（图变量跨图不共享）。
//
// 交接协议（与客户端读的是同一份字）：
//   A[_GSTS_lobby] 每拍把 state/seats/seats_hi 写到每个在场玩家的 PlayerSelf 自定义变量；
//   B[_GSTS_run] 在 active=0 时轮询这些变量，解出 A 交接过来的 stage/mode/players/... 再初始化自己；
//   反过来 B 回大厅时写一次 VOTE 字，A 轮询到 stage==VOTE(1) 就重新接手。
// 为什么用玩家变量而不是实体变量/房间变量：客户端本来就在轮询这三个字（协议零改动），
//   跨图只有一个「每个玩家各有一份」的共享容器，服务端读 PlayerSelf 变量即可。
// 「最后一笔为准」：同一拍所有玩家的副本是同一份字；逐玩家循环覆盖读取，最后读到的为准。
//   循环前先清零，零人房里不会把上一局的残留当成新状态。
import { str } from 'genshin-ts/runtime/value'
import {
  BIT_MODE, BIT_PLAYERS, BIT_READY_LO, BIT_SECS_LEFT, BIT_VERSION, BIT_WAITING,
  LO_MASK, V_SEATS, V_SEATS_HI, V_STATE
} from './constants.js'

// 图变量名（A/B 各自都有这 3 个；跨图不共享，同名只是省一份名字表）
export const HO_STATE = 'hoState'
export const HO_SEATS = 'hoSeats'
export const HO_SEATS_HI = 'hoSeatsHi'

/** 轮询本拍玩家的三个字 → 图变量 hoState/hoSeats/hoSeatsHi（最后一笔为准）。 */
export function pollHandoff(f: any, players: any) {
  f.set(HO_STATE, 0n)
  f.set(HO_SEATS, 0n)
  f.set(HO_SEATS_HI, 0n)
  f.listIterationLoop(players, (p: any) => {
    f.set(HO_STATE, f.getCustomVariable(p, new str(V_STATE)).asType('int'))
    f.set(HO_SEATS, f.getCustomVariable(p, new str(V_SEATS)).asType('int'))
    f.set(HO_SEATS_HI, f.getCustomVariable(p, new str(V_SEATS_HI)).asType('int'))
  })
}

/** 把 ho 三个字按位布局解成各字段句柄（纯数据；位布局 = core_seatwire.M.BITS）。 */
export function decodeFrame(f: any) {
  const st = f.get(HO_STATE)
  const seats = f.get(HO_SEATS)
  const hi = f.get(HO_SEATS_HI)
  return {
    stage: f.bitwiseAnd(st, 7n),
    mode: f.bitwiseAnd(f.rightShiftOperation(st, BIT_MODE), 1n),
    players: f.bitwiseAnd(f.rightShiftOperation(st, BIT_PLAYERS), 15n),
    secsLeft: f.bitwiseAnd(f.rightShiftOperation(st, BIT_SECS_LEFT), 63n),
    version: f.bitwiseAnd(f.rightShiftOperation(st, BIT_VERSION), 31n),
    seatLo: f.bitwiseAnd(seats, LO_MASK),
    seatHi: f.bitwiseAnd(hi, LO_MASK),
    readyLo: f.bitwiseAnd(f.rightShiftOperation(seats, BIT_READY_LO), 15n),
    readyHi: f.bitwiseAnd(f.rightShiftOperation(hi, BIT_READY_LO), 15n),
    waiting: f.bitwiseAnd(f.rightShiftOperation(hi, BIT_WAITING), 1n)
  }
}
