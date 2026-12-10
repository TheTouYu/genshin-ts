// 座位表 / 就绪位的**纯数据与结构 helper**（A=开局、B=对局共用）。
//
// 座位表位置语义（唯一口径，来自 core_seatwire.M.BITS）：
//   seatLo: 槽 1[0,4) 槽 2[4,8) 槽 3[8,12) 槽 4[12,16)   —— 槽 1/2 = 对 1，槽 3/4 = 对 2
//   seatHi: 槽 5[0,4) 槽 6[4,8) 槽 7[8,12) 槽 8[12,16)   —— 槽 5/6 = 对 3，槽 7/8 = 对 4
//   readyLo bit0/1 = 对 1 两位，bit2/3 = 对 2 两位
//   readyHi bit0/1 = 对 3 两位，bit2/3 = 对 4 两位
// 1v1 solo 对：**对 = 一队**，同一玩家号同时占该对两槽（slot1/2 或 slot3/4），就绪两位同翻。
//
// ⚠ DSL 编译约束：本文件是 helper 作用域（不在事件 handler 的语句级转换范围内），
// 所以**不能写 plain if（条件依赖 f.* 句柄）**——一律显式 f.doubleBranch(cond, onTrue, onFalse)；
// 构建期 JS 布尔（如 withMe）的 plain if 才合法。
import { SOLO_PAIRS } from './constants.js'

export type Slots = { s1: any; s2: any; s3: any; s4: any }

/** 拆 8 个槽的玩家号（只读 seatLo；hi 半按需另取）。 */
export function slotsOf(f: any): Slots {
  const lo = f.get('seatLo')
  return {
    s1: f.bitwiseAnd(lo, 15n),
    s2: f.bitwiseAnd(f.rightShiftOperation(lo, 4n), 15n),
    s3: f.bitwiseAnd(f.rightShiftOperation(lo, 8n), 15n),
    s4: f.bitwiseAnd(f.rightShiftOperation(lo, 12n), 15n)
  }
}

/** 本局是不是 1v1 solo 对形态（mode=1 且 activePairs=2）。 */
export function isSolo(f: any) {
  return f.logicalAndOperation(
    f.equal(f.get('mode'), 1n),
    f.equal(f.get('activePairs'), SOLO_PAIRS)
  )
}

/** 清空逐槽就绪位（进 SEAT/READY/COUNT/PLAY/VOTE 时用）。 */
export function clearReady(f: any) {
  f.set('readyLo', 0n)
  f.set('readyHi', 0n)
  f.set('readyMask', 0n)
  f.set('readyCount', 0n)
}

/**
 * 单槽就绪位翻转（bit 是 1/2/4/8；置位/清位写同一个变量）。
 *
 * ⚠ 2026-12-10 真机铁证修复：旧实现是**两个独立的 doubleBranch**（「已置位→清」+「未置位→置」），
 * 两个条件各自引用同一个 cur 句柄；第一个分支把 readyLo 写回后，第二个分支的条件重新求值就翻成真
 * ⇒ 一次点击先清后置、净效果不变（f22 rec560/561 同秒 off+on、who 都是 1 = 一次动作）。
 * 修法：翻转收进**一个** doubleBranch（if 置位 → 清；else → 置），每条路径只写一次 readyLo。
 */
function toggleBit(f: any, cur: any, bit: any, onLog: string, offLog: string) {
  f.doubleBranch(
    f.equal(f.bitwiseAnd(cur, bit), bit),
    () => {
      f.set('readyLo', f.subtraction(cur, bit))
      f.printString(offLog)
    },
    () => {
      f.set('readyLo', f.addition(cur, bit))
      f.printString(onLog)
    }
  )
}

/**
 * 推导本局 activePairs（对局形态）：
 *   1v1（mode=1 且 2 人）= 2 个 solo 对（对 = 队，同一玩家双填一对自己两槽）；
 *   其余形态恒 1 —— 非 solo 时旧公式是 clamp(players/2, 1, MAX_PAIRS=1)，对任何人数都等于 1
 *   （players<2 → 1；players>=2 → players/2 >= 1 再被 clamp 到 1），所以这里等价化简。
 * A 每拍在 tick 开头调（与旧图同位置：先算形态，再跑阶段机），B 在交接接手时调一次。
 */
export function deriveActivePairs(f: any) {
  f.doubleBranch(
    f.logicalAndOperation(f.equal(f.get('mode'), 1n), f.equal(f.get('players'), 2n)),
    () => { f.set('activePairs', SOLO_PAIRS) },
    () => { f.set('activePairs', 1n) }
  )
}

/**
 * 逐人准备位翻转：A 的 READY（kind=3）与 B 的 PLAY_READY（kind=4）共用这一份。
 * solo 对按「对」同时翻两位（玩家点在任一座都算整队确认）；非 solo 按自己所在的槽位翻一位。
 * 日志前缀由调用方给（A='lobby-ready' / B='run-playready'），拼出 -on/-off/-ignored。
 */
export function toggleReady(f: any, who: any, prefix: string) {
  const onLog = prefix + '-on'
  const offLog = prefix + '-off'
  const ignoredLog = prefix + '-ignored'
  const sl = slotsOf(f)
  const cur = f.get('readyLo')
  f.doubleBranch(isSolo(f), () => {
    const onPair1 = f.logicalOrOperation(f.equal(who, sl.s1), f.equal(who, sl.s2))
    const onPair2 = f.logicalOrOperation(f.equal(who, sl.s3), f.equal(who, sl.s4))
    // 翻转收进单一 doubleBranch（与 toggleBit 同一修法）：写 readyLo 的三条路径互斥，只写一次。
    // 1v1 的「对 = 队」：同一玩家双填一对自己两槽 ⇒ 整对两位一起翻（+3 / -3，+12 / -12）。
    f.doubleBranch(onPair1, () => {
      f.doubleBranch(f.equal(f.bitwiseAnd(cur, 1n), 1n), () => {
        f.set('readyLo', f.subtraction(cur, 3n))
        f.printString(offLog)
      }, () => {
        f.set('readyLo', f.addition(cur, 3n))
        f.printString(onLog)
      })
    }, () => {
      f.doubleBranch(onPair2, () => {
        f.doubleBranch(f.equal(f.bitwiseAnd(cur, 4n), 4n), () => {
          f.set('readyLo', f.subtraction(cur, 12n))
          f.printString(offLog)
        }, () => {
          f.set('readyLo', f.addition(cur, 12n))
          f.printString(onLog)
        })
      }, () => {
        f.printString(ignoredLog)
      })
    })
  }, () => {
    f.doubleBranch(f.equal(who, sl.s1), () => {
      toggleBit(f, cur, 1n, onLog, offLog)
    }, () => {
      f.doubleBranch(f.equal(who, sl.s2), () => {
        toggleBit(f, cur, 2n, onLog, offLog)
      }, () => {
        f.printString(ignoredLog)
      })
    })
  })
}

/**
 * 重算 fullPairs（两人齐的对数）与 readyMask/readyCount（两人都确认的对数）。
 *
 * 注意 hi 半：seatHi 只有对 3/对 4（原本 8 人局用）；本版本 seatHi 恒 0（未用槽每拍清零），
 * 但公式保留——拆图后 B 从 A 的 seats_hi 字解码 seatHi，语义必须与旧图完全一致。
 */
export function recomputePairs(f: any) {
  f.set('fullPairs', 0n)
  f.set('readyMask', 0n)
  f.set('readyCount', 0n)
  // 把 lo/hi 两个槽字拼成一个 32 位「槽序」字、readyLo/readyHi 拼成一个 8 位就绪字，
  // 于是 4 个对可以走**同一条循环体**（对 k：槽 2k+1 在 bit 8k，槽 2k+2 在 bit 8k+4，
  // 就绪位在 bit 2k/2k+1）。这是拆图时把「4 段复制粘贴 + 8 个 doubleBranch」合并成一份的收益：
  // 循环体只物化一次，节点数从 ~120 降到 ~30。行为与逐对展开完全等价。
  const ex = f.bitwiseOr(f.get('seatLo'), f.leftShiftOperation(f.get('seatHi'), 16n))
  const rw = f.bitwiseOr(f.get('readyLo'), f.leftShiftOperation(f.get('readyHi'), 4n))
  f.finiteLoop(0n, 3n, (k: any) => {
    const sh = f.multiplication(k, 8n)
    const left = f.bitwiseAnd(f.rightShiftOperation(ex, sh), 15n)
    const right = f.bitwiseAnd(f.rightShiftOperation(ex, f.addition(sh, 4n)), 15n)
    f.doubleBranch(
      f.logicalAndOperation(f.greaterThan(left, 0n), f.greaterThan(right, 0n)),
      () => {
        f.set('fullPairs', f.addition(f.get('fullPairs'), 1n))
        f.doubleBranch(
          f.equal(f.bitwiseAnd(f.rightShiftOperation(rw, f.multiplication(k, 2n)), 3n), 3n),
          () => {
            f.set('readyMask', f.addition(f.get('readyMask'), f.leftShiftOperation(1n, k)))
            f.set('readyCount', f.addition(f.get('readyCount'), 1n))
          },
          () => {}
        )
      },
      () => {}
    )
  })
}
