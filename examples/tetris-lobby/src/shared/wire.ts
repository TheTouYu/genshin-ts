// 三个玩家自定义变量的**位打包 + 写变量循环**（A/B 共用；客户端协议零改动）。
//
// 位布局真源 = workspace/tetris/lua/tetris/core_seatwire.lua 的 M.BITS：
//   state  (SINT 31 位): stage[0,3) mode[3,4) coopVotes[4,8) pvpVotes[8,12) players[12,16)
//                        readyMask[16,20) secondsLeft[20,26) version[26,31)
//   seats  : slot0..3[0,16) stage[16,19) version[19,24) half[24,25)=1
//            readyLo[25,29)
//   seatsHi: slot0..3[0,16) stage[16,19) version[19,24) half[24,25)=1
//            readyHi[25,29) waiting[29,30) leavePending[30,31)
// 每个 int 自带 stage+version，客户端只在三份 version+stage 相同才组装（版本栅栏）。
import { str } from 'genshin-ts/runtime/value'
import {
  BIT_COOP, BIT_HALF, BIT_MODE, BIT_PLAYERS, BIT_PVP, BIT_READY_LO, BIT_READY_MASK,
  BIT_LEAVE_PENDING, BIT_SECS_LEFT, BIT_SEAT_STAGE, BIT_SEAT_VERSION, BIT_STAGE, BIT_VERSION,
  BIT_AGAIN_PENDING, BIT_WAITING, LO_MASK, SLOT_MASK, V_ME, V_MASK, V_SEATS, V_SEATS_HI, V_STATE
} from './constants.js'

/** 打包输入：位布局各字段的 DSL 句柄（bigint 常量也接受）。A/B 只是「取哪些图变量」不同。 */
export type WireVals = {
  stage: any
  mode: any
  /** 对局期承载回大厅投票数；SETTLE 重开协商时承载已同意人数。 */
  coop: any
  pvp: any
  players: any
  readyMask: any
  secsLeft: any
  version: any
  seatLo: any
  /** seatLo bit30：SETTLE 重开协商未决，省略时按 0 打包。 */
  againPending?: any
  seatHi: any
  readyLo: any
  readyHi: any
  waiting: any
  /** v2.1：有未决的回大厅请求（1 = 某一方已发起、等待对方同意）。见 BIT_LEAVE_PENDING。 */
  leavePending: any
}

/** 版本号自增（5 位回绕）。所有写变量的状态变化都要 bump，客户端靠 version 判新鲜。 */
export function bumpVersion(f: any) {
  f.set('version', f.moduloOperation(f.addition(f.get('version'), 1n), V_MASK))
}

/** state 字（tetris_lobby_state）。 */
export function packState(f: any, v: WireVals) {
  return f.addition(
    f.addition(
      f.addition(
        f.addition(
          f.addition(
            f.addition(
              f.addition(v.stage, f.leftShiftOperation(v.mode, BIT_MODE)),
              f.leftShiftOperation(v.coop, BIT_COOP)
            ),
            f.leftShiftOperation(v.pvp, BIT_PVP)
          ),
          f.leftShiftOperation(v.players, BIT_PLAYERS)
        ),
        f.leftShiftOperation(v.readyMask, BIT_READY_MASK)
      ),
      f.leftShiftOperation(v.secsLeft, BIT_SECS_LEFT)
    ),
    f.leftShiftOperation(v.version, BIT_VERSION)
  )
}

/** seats 字（低半：对 1/对 2 槽位 + 对 1 就绪位）。 */
export function packSeatLo(f: any, v: WireVals) {
  return f.bitwiseOr(
    f.bitwiseOr(
      f.bitwiseOr(
        f.bitwiseAnd(v.seatLo, LO_MASK),
        f.leftShiftOperation(v.stage, BIT_SEAT_STAGE)
      ),
      f.leftShiftOperation(v.version, BIT_SEAT_VERSION)
    ),
    f.bitwiseOr(
      f.leftShiftOperation(f.bitwiseAnd(v.readyLo, SLOT_MASK), BIT_READY_LO),
      f.leftShiftOperation(v.againPending === undefined ? 0n : v.againPending, BIT_AGAIN_PENDING)
    )
  )
}

/** seats_hi 字（对 3/对 4 槽位 + 对 2 就绪位 + waiting/载入等待位）。 */
export function packSeatHi(f: any, v: WireVals) {
  return f.bitwiseOr(
    f.bitwiseOr(
      f.bitwiseOr(
        f.bitwiseOr(
          f.bitwiseAnd(v.seatHi, LO_MASK),
          f.leftShiftOperation(v.stage, BIT_SEAT_STAGE)
        ),
        f.leftShiftOperation(v.version, BIT_SEAT_VERSION)
      ),
      f.leftShiftOperation(1n, BIT_HALF)
    ),
    f.bitwiseOr(
      f.bitwiseOr(
        f.leftShiftOperation(f.bitwiseAnd(v.readyHi, SLOT_MASK), BIT_READY_LO),
        f.leftShiftOperation(v.waiting, BIT_WAITING)
      ),
      f.leftShiftOperation(v.leavePending, BIT_LEAVE_PENDING)
    )
  )
}

/**
 * 逐玩家写三个位打包变量（A 额外写 tetris_lobby_me = 该玩家自己的号，客户端动作身份源）。
 *
 * 三个打包结果与玩家无关（全房间同一份），所以在循环外算一次；循环体只做 setCustomVariable。
 * withMe 是**构建期** JS 布尔（不是 DSL 条件）：helper 位于转换作用域之外，plain if 不会被
 * 转成运行时分支，也不会触发 GSTS-DSL-PLAIN-IF-SWALLOWED。
 */
export function writePlayerVars(f: any, players: any, v: WireVals, withMe: boolean) {
  const stateInt = packState(f, v)
  const seatLoInt = packSeatLo(f, v)
  const seatHiInt = packSeatHi(f, v)
  if (withMe) {
    f.listIterationLoop(players, (p: any) => {
      f.setCustomVariable(p, new str(V_ME),
        f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p)), true)
      f.setCustomVariable(p, new str(V_STATE), stateInt, true)
      f.setCustomVariable(p, new str(V_SEATS), seatLoInt, true)
      f.setCustomVariable(p, new str(V_SEATS_HI), seatHiInt, true)
    })
  } else {
    f.listIterationLoop(players, (p: any) => {
      f.setCustomVariable(p, new str(V_STATE), stateInt, true)
      f.setCustomVariable(p, new str(V_SEATS), seatLoInt, true)
      f.setCustomVariable(p, new str(V_SEATS_HI), seatHiInt, true)
    })
  }
}
