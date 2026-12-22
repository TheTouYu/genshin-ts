// v14 房间服务端图 A/C 的共享常量与 helper（纯模块；helper 内分支一律显式 f.doubleBranch）。
// task-8：恢复 teamPref/rolePref 排序（PICK 写入 picks 图；START 时 arrangePlayers 生成 ord）；
// 座次 ord 是唯一权威顺序：快照 players、兼容桥、B 的队和角色都按 ord，不再假设玩家号升序。
// 掉线/离场：只移除本人并压缩 ord，保留其余人相对座次，不重排/不重选（组/队/职责按 ord 推导，与客户端一致）。
import type { RoomState } from './fields.js'
import { str } from 'genshin-ts/runtime/value'

export const K_GUIDE_DONE = 38n
export const K_HELLO = 40n
export const K_ACTIVITY = 41n
export const K_OPEN = 42n
export const K_JOIN = 43n
export const K_LEAVE = 44n
export const K_INVITE = 45n
export const K_INVITE_RESP = 46n
export const K_PICK = 47n
export const K_READY = 48n
export const K_START = 49n
export const K_RESTART = 50n
export const K_BACK = 51n
export const K_NEXT_ROUND = 52n
export const K_ACK = 58n
export const K_RESYNC = 59n
export const K_END_REPORT = 20n
export const S_META = 60n
export const S_PLAYERS = 61n
export const S_MEMBERS = 62n
export const S_AUX = 63n
export const S_INVITE = 64n
export const S_INVITE_END = 65n
export const S_REJECT = 66n
export const S_NOTICE = 67n
export const S_NAME = 68n

export const ST_NONE = 0n
export const ST_VOTE = 1n
export const ST_PLAY = 2n
export const ST_RUN = 3n
export const ST_SETTLE = 4n

export const TO_NONE = 0n
export const TO_PLAY = 1n
export const TO_HOST = 2n
export const TO_SHORT = 3n

export const R_SECOND_MATCH = 1n
export const R_NO_MATCH = 2n
export const R_BAD_STAGE = 3n
export const R_NOT_HOST = 4n
export const R_FULL = 5n
export const R_NOT_JOINABLE = 6n
export const R_INV_NOT_FOUND = 7n
export const R_INV_EXPIRED = 8n
export const R_NO_TARGET = 9n
export const R_NOT_ALLOWED = 10n
export const R_PLAYERS_MIN = 11n

export const V_STATE = 'tetris_lobby_state'
export const V_SEATS = 'tetris_lobby_seats'
export const V_SEATS_HI = 'tetris_lobby_seats_hi'
export const V_ME = 'tetris_lobby_me'

export const T_PLAY = 60n
export const INV_TTL = 20n
export const MAX_N = 8n
export const MAX_PID = 16n
export const V_MASK = 255n

export const BOOT_SEC = 3
export const TICK_SEC = 1
export const TIMER_BOOT = 'tetris_room_boot'
export const TIMER_TICK = 'tetris_room_tick'

export function bitOf(f: any, pid: any) {
  return f.leftShiftOperation(1n, f.subtraction(pid, 1n))
}
export function clr16(f: any, mask: any, bit: any) {
  return f.bitwiseAnd(mask, f.subtraction(65535n, bit))
}
export function hasBit(f: any, mask: any, pid: any) {
  return containsBit(f, mask, bitOf(f, pid))
}
export function containsBit(f: any, mask: any, bit: any) {
  return f.equal(f.bitwiseAnd(mask, bit), bit)
}
export function loadPick(f: any, lo: any, hi: any, pid: any, out: any) {
  f.doubleBranch(f.lessThanOrEqualTo(pid, 15n), () => {
    out.set(f.bitwiseAnd(
      f.rightShiftOperation(lo, f.multiplication(f.subtraction(pid, 1n), 2n)), 3n))
  }, () => {
    out.set(f.bitwiseAnd(hi, 3n))
  })
}
// PICK 一次写入三张 2bit/玩家 图：mode 票（0 无/1 合作/2 对抗）、teamPref（0 自动/1 队1/2 队2）、rolePref（0 自动/1 行动/2 旋转）
export function setPicks(f: any, s: RoomState, pid: any, mv: any, tp: any, rp: any) {
  f.doubleBranch(f.lessThanOrEqualTo(pid, 15n), () => {
    const sh = f.multiplication(f.subtraction(pid, 1n), 2n)
    const fieldMask = f.leftShiftOperation(3n, sh)
    const cm = s.get('modeLo')
    s.set('modeLo', f.addition(f.subtraction(cm, f.bitwiseAnd(cm, fieldMask)), f.leftShiftOperation(mv, sh)))
    const ct = f.get('teamLo')
    f.set('teamLo', f.addition(f.subtraction(ct, f.bitwiseAnd(ct, fieldMask)), f.leftShiftOperation(tp, sh)))
    const cr = f.get('roleLo')
    f.set('roleLo', f.addition(f.subtraction(cr, f.bitwiseAnd(cr, fieldMask)), f.leftShiftOperation(rp, sh)))
  }, () => {
    s.set('modeHi', mv)
    f.set('teamHi', tp)
    f.set('roleHi', rp)
  })
}

// 非零 pid / 收件人 mask 即有效位。只在冷启动和完整广播后清掉；消息处理不能清其他槽。
export function resetOut(s: RoomState) {
  s.set('oRMask', 0n); s.set('oIMask', 0n); s.set('oEMask', 0n)
}
// 66 REJECT 定向发起者（slot R 的 oRMask 只存一个 raw pid）
// slot R 只存 target pid/a/b/c；from=0,seq=0,kind=66,d/e/f/g=0 由 tick 固定填
export function reject(s: RoomState, pid: any, reqKind: any, reason: any, c: any) {
  s.set('oRMask', pid)
  s.set('oRA', reqKind); s.set('oRB', reason); s.set('oRC', c)
}
// 64 INVITE（slot I）；from=inviter, a=inviteId, b=inviter, c=kind, d=matchId, e=ttl, f=scope, g=(scope==1?targetPid:0)
export function inviteOut(s: RoomState, mask: any, from: any, id: any, ik: any, mid: any, scope: any, g: any) {
  s.set('oIMask', mask)
  s.set('oIWho', from); s.set('oIId', id); s.set('oIKind', ik); s.set('oIMid', mid)
  s.set('oIScope', scope); s.set('oIG', g)
}
// 65 INVITE_END（slot E）；a=inviteId, b=status(1拒绝/2接受/3取消), c=byPid, g=1 清零
export function inviteEndOut(s: RoomState, mask: any, id: any, status: any, byPid: any, g: any) {
  s.set('oEMask', mask)
  s.set('oEId', id); s.set('oEStatus', status); s.set('oEBy', byPid); s.set('oEG', g)
}

// 仅在 tick 计数前解散；人数/票数由随后的成员快照校验并归零。
export function dissolve(s: RoomState) {
  s.set('lastTeamMask', s.get('partMask'))
  s.set('matchId', 0n); s.set('round', 0n); s.set('stage', ST_NONE); s.set('mode', 0n)
  s.set('host', 0n); s.set('left', 0n); s.set('timeout', TO_NONE)
  s.set('partMask', 0n); s.set('specMask', 0n); s.set('ordLo', 0n); s.set('ordHi', 0n)
  s.set('readyMask', 0n); s.set('restartMask', 0n); s.set('backMask', 0n)
  s.set('nextRoundMask', 0n); s.set('pendingJoinMask', 0n)
}

// 16 位 mask 的最低置位 x = mask & (65536 - mask)。1,2,...,32768 这些
// 2 的幂模 19 余数互异，查表直接还原最小 pid，空集返回 0（全 65536 项回归）。
export const PID_BY_BIT = [0n, 1n, 2n, 14n, 3n, 0n, 15n, 7n, 4n, 9n, 0n, 13n, 16n, 6n, 8n, 12n, 5n, 11n, 10n]
export function firstPid(f: any, mask: any) {
  const x = f.bitwiseAnd(mask, f.subtraction(65536n, mask))
  return f.getCorrespondingValueFromList(f.get('pidByBit'), f.moduloOperation(x, 19n))
}
export function reassignHost(f: any, s: RoomState) {
  s.set('host', firstPid(f, s.get('partMask')))
}

// 读 ord 槽 k（0..7）到事件内局部值。
export function slotVal(f: any, s: RoomState, k: any, out: any) {
  f.doubleBranch(f.lessThan(k, 6n), () => {
    out.set(f.bitwiseAnd(f.rightShiftOperation(s.get('ordLo'), f.multiplication(k, 5n)), 31n))
  }, () => {
    out.set(f.bitwiseAnd(f.rightShiftOperation(s.get('ordHi'), f.multiplication(f.subtraction(k, 6n), 5n)), 31n))
  })
}
// ord 追加 pid 到槽 nPlayers（槽必须为空）；不推进 nPlayers
export function ordAppend(f: any, s: RoomState, pid: any) {
  const n = s.get('nPlayers')
  f.doubleBranch(f.lessThan(n, 6n), () => {
    s.set('ordLo', f.addition(s.get('ordLo'), f.leftShiftOperation(pid, f.multiplication(n, 5n))))
  }, () => {
    s.set('ordHi', f.addition(s.get('ordHi'), f.leftShiftOperation(pid, f.multiplication(f.subtraction(n, 6n), 5n))))
  })
}
// 同拍离场者只压缩一次。其余人的相对座次不变，空槽不能参与位移。
export function ordRemoveMask(f: any, s: RoomState, remove: any) {
  const tmpOrdLo = f.localVariable('int')
  const tmpOrdHi = f.localVariable('int')
  const tmpOrdN = f.localVariable('int')
  const slot = f.localVariable('int')
  tmpOrdLo.set(0n); tmpOrdHi.set(0n); tmpOrdN.set(0n)
  f.finiteLoop(0n, 7n, (k: any) => {
    slotVal(f, s, k, slot)
    f.doubleBranch(f.greaterThan(slot.value, 0n), () => {
      f.doubleBranch(f.equal(f.bitwiseAnd(remove, bitOf(f, slot.value)), 0n), () => {
        const m = tmpOrdN.value
        f.doubleBranch(f.lessThan(m, 6n), () => {
          tmpOrdLo.set(f.addition(tmpOrdLo.value, f.leftShiftOperation(slot.value, f.multiplication(m, 5n))))
        }, () => {
          tmpOrdHi.set(f.addition(tmpOrdHi.value, f.leftShiftOperation(slot.value, f.multiplication(f.subtraction(m, 6n), 5n))))
        })
        tmpOrdN.set(f.addition(m, 1n))
      }, () => {})
    }, () => {})
  })
  s.set('ordLo', tmpOrdLo.value)
  s.set('ordHi', tmpOrdHi.value)
}

// ord 已批量压缩。其余状态仍按 pid 升序逐人推进，保留多人同拍离场时的超时原因。
export function leaveParticipant(f: any, s: RoomState, pid: any, bit: any) {
  const clearBit = f.subtraction(65535n, bit)
  const wasHost = f.localVariable('int')
  s.set('partMask', f.subtraction(s.get('partMask'), bit))
  s.set('nPlayers', f.subtraction(s.get('nPlayers'), 1n))
  s.set('readyMask', f.bitwiseAnd(s.get('readyMask'), clearBit))
  s.set('restartMask', f.bitwiseAnd(s.get('restartMask'), clearBit))
  s.set('backMask', f.bitwiseAnd(s.get('backMask'), clearBit))
  wasHost.set(0n)
  f.doubleBranch(f.equal(s.get('host'), pid), () => {
    reassignHost(f, s)
    wasHost.set(1n)
  }, () => {})
  f.doubleBranch(f.equal(s.get('partMask'), 0n), () => {
    f.set('tmpDissolve', 1n)
  }, () => {
    f.doubleBranch(f.equal(s.get('stage'), ST_RUN), () => {
      f.doubleBranch(f.logicalOrOperation(
        f.equal(wasHost.value, 1n), f.lessThan(s.get('nPlayers'), 2n)), () => {
        s.set('stage', ST_SETTLE)
        s.set('left', 0n)
        s.set('restartMask', 0n)
        s.set('backMask', 0n)
        f.doubleBranch(f.equal(wasHost.value, 1n), () => {
          s.set('timeout', TO_HOST)
        }, () => {
          s.set('timeout', TO_SHORT)
        })
      }, () => {})
    }, () => {})
    f.doubleBranch(f.equal(s.get('stage'), ST_PLAY), () => {
      f.doubleBranch(f.lessThan(s.get('nPlayers'), 2n), () => {
        f.set('tmpDissolve', 1n)
      }, () => {})
    }, () => {})
  })
}

// 把 pendingJoinMask（includeNext 时并 nextRoundMask）按 pid 升序追加进 partMask 与 ord 尾部（≤8）
export function mergePending(f: any, s: RoomState, includeNext: any) {
  const want = f.bitwiseOr(s.get('pendingJoinMask'),
    f.bitwiseAnd(s.get('nextRoundMask'), f.multiplication(includeNext, 65535n)))
  f.finiteLoop(1n, 16n, (pid: any) => {
    const bit = bitOf(f, pid)
    f.doubleBranch(f.logicalAndOperation(containsBit(f, want, bit),
      f.logicalNotOperation(containsBit(f, f.bitwiseOr(s.get('partMask'), s.get('soloMask')), bit))), () => {
      f.doubleBranch(f.lessThan(s.get('nPlayers'), MAX_N), () => {
        const n = s.get('nPlayers')
        s.set('partMask', f.bitwiseOr(s.get('partMask'), bit))
        s.set('specMask', clr16(f, s.get('specMask'), bit))
        f.doubleBranch(f.lessThan(n, 6n), () => {
          s.set('ordLo', f.addition(s.get('ordLo'), f.leftShiftOperation(pid, f.multiplication(n, 5n))))
        }, () => {
          s.set('ordHi', f.addition(s.get('ordHi'), f.leftShiftOperation(pid, f.multiplication(f.subtraction(n, 6n), 5n))))
        })
        s.set('nPlayers', f.addition(n, 1n))
      }, () => {})
    }, () => {})
  })
  s.set('pendingJoinMask', 0n)
  s.set('nextRoundMask', 0n)
}

// 座次排序（START 调用一次）：与 room.core_room.arrangePlayers 同规则：
//   · 分队：mode=0 全队1；mode=1 前 n1=floor(n/2) 队1（n<2 取 n），其余队2；teamPref=1 先填队1（满则队2），
//     teamPref=2 先填队2（满则队1），auto 补剩余（先队1后队2）。
//   · 队内顺序：相对位 r=0,2,..=行动手（rolePref=1 优先）；r=1,3,..=旋转手（rolePref=2 优先）；奇数尾/1v1=全控；
//     auto 补剩余；同一优先级取玩家号较小者；溢出偏好排在 auto 之后。输出 ordLo/ordHi（槽 0..5 / 6..7）。
export function arrangePlayers(f: any, s: RoomState) {
  const mode = s.get('mode')
  const nPlayers = s.get('nPlayers')
  const partMask = s.get('partMask')

  const pickValue = f.localVariable('int')
  const n1v = f.localVariable('int')
  const n2v = f.localVariable('int')
  const t1 = f.localVariable('int', 0n)
  const t2 = f.localVariable('int', 0n)
  const c1 = f.localVariable('int', 0n)
  const c2 = f.localVariable('int', 0n)
  const autoMask = f.localVariable('int', 0n)
  const placedMask = f.localVariable('int', 0n)
  const rV = f.localVariable('int')
  const tmV = f.localVariable('int')
  const mV = f.localVariable('int')
  const selPid = f.localVariable('int')
  const action = f.localVariable('int', 0n)
  const rotate = f.localVariable('int', 0n)
  const anyRole = f.localVariable('int', 0n)
  const preferred = f.localVariable('int')
  const available = f.localVariable('int')
  const eligible = f.localVariable('int')

  f.doubleBranch(f.equal(mode, 1n), () => {
    f.doubleBranch(f.lessThan(nPlayers, 2n), () => {
      n1v.set(nPlayers)
    }, () => {
      n1v.set(f.division(nPlayers, 2n))
    })
  }, () => {
    n1v.set(nPlayers)
  })
  n2v.set(f.subtraction(nPlayers, n1v.value))
  // 每人只解码一次职责，同时按 pid 升序处理显式队伍偏好。
  f.finiteLoop(1n, 16n, (pid: any) => {
    const bit = bitOf(f, pid)
    f.doubleBranch(containsBit(f, partMask, bit), () => {
      loadPick(f, f.get('roleLo'), f.get('roleHi'), pid, pickValue)
      f.doubleBranch(f.equal(pickValue.value, 1n), () => {
        action.set(f.bitwiseOr(action.value, bit))
      }, () => {
        f.doubleBranch(f.equal(pickValue.value, 2n), () => {
          rotate.set(f.bitwiseOr(rotate.value, bit))
        }, () => {
          f.doubleBranch(f.equal(pickValue.value, 0n), () => {
            anyRole.set(f.bitwiseOr(anyRole.value, bit))
          }, () => {})
        })
      })
      f.doubleBranch(f.equal(mode, 1n), () => {
        loadPick(f, f.get('teamLo'), f.get('teamHi'), pid, pickValue)
        f.doubleBranch(f.equal(pickValue.value, 0n), () => {
          autoMask.set(f.bitwiseOr(autoMask.value, bit))
        }, () => {
          // 2bit 读数为 3 时沿用旧实现的忽略行为。
          f.doubleBranch(f.lessThanOrEqualTo(pickValue.value, 2n), () => {
            const prefersOne = f.equal(pickValue.value, 1n)
            const goTeamTwo = f.logicalOrOperation(
              f.logicalAndOperation(prefersOne, f.greaterThanOrEqualTo(c1.value, n1v.value)),
              f.logicalAndOperation(f.logicalNotOperation(prefersOne), f.lessThan(c2.value, n2v.value)))
            f.doubleBranch(goTeamTwo, () => {
              t2.set(f.bitwiseOr(t2.value, bit))
              c2.set(f.addition(c2.value, 1n))
            }, () => {
              t1.set(f.bitwiseOr(t1.value, bit))
              c1.set(f.addition(c1.value, 1n))
            })
          }, () => {})
        })
      }, () => {})
    }, () => {})
  })
  f.doubleBranch(f.equal(mode, 0n), () => {
    t1.set(partMask)
  }, () => {
    // 自动玩家仍按 pid 升序补位。
    f.finiteLoop(1n, 16n, (pid: any) => {
      const bit = bitOf(f, pid)
      f.doubleBranch(containsBit(f, autoMask.value, bit), () => {
        f.doubleBranch(f.lessThan(c1.value, n1v.value), () => {
          t1.set(f.bitwiseOr(t1.value, bit))
          c1.set(f.addition(c1.value, 1n))
        }, () => {
          t2.set(f.bitwiseOr(t2.value, bit))
          c2.set(f.addition(c2.value, 1n))
        })
      }, () => {})
    })
  })
  // 槽位填充：ord 位置 s=0..7（s<nPlayers）；队1 占 0..n1v-1，队2 占 n1v.. 相对位 r
  s.set('ordLo', 0n); s.set('ordHi', 0n)
  f.finiteLoop(0n, 7n, (slot: any) => {
    f.doubleBranch(f.lessThan(slot, nPlayers), () => {
      f.doubleBranch(f.lessThan(slot, n1v.value), () => {
        rV.set(slot)
        tmV.set(t1.value)
        mV.set(n1v.value)
      }, () => {
        rV.set(f.subtraction(slot, n1v.value))
        tmV.set(t2.value)
        mV.set(n2v.value)
      })
      // 奇数尾/1v1 全控（anyOk=1）；槽偏好：相对偶数位=行动手(1)，奇数位=旋转手(2)
      const anyOk = f.logicalAndOperation(
        f.equal(f.moduloOperation(mV.value, 2n), 1n),
        f.equal(rV.value, f.subtraction(mV.value, 1n)))
      available.set(f.bitwiseAnd(tmV.value, f.subtraction(65535n, placedMask.value)))
      // 自低到高覆盖：其他 → 自动 → 命中；全控位不区分偏好。每档取最小 pid。
      eligible.set(available.value)
      f.doubleBranch(f.logicalNotOperation(anyOk), () => {
        f.doubleBranch(f.equal(f.moduloOperation(rV.value, 2n), 0n), () => {
          preferred.set(f.bitwiseAnd(available.value, action.value))
        }, () => {
          preferred.set(f.bitwiseAnd(available.value, rotate.value))
        })
        f.doubleBranch(f.equal(preferred.value, 0n), () => {
          preferred.set(f.bitwiseAnd(available.value, anyRole.value))
        }, () => {})
        f.doubleBranch(f.greaterThan(preferred.value, 0n), () => {
          eligible.set(preferred.value)
        }, () => {})
      }, () => {})
      selPid.set(firstPid(f, eligible.value))
      f.doubleBranch(f.lessThan(slot, 6n), () => {
        s.set('ordLo', f.addition(s.get('ordLo'), f.leftShiftOperation(selPid.value, f.multiplication(slot, 5n))))
      }, () => {
        s.set('ordHi', f.addition(s.get('ordHi'), f.leftShiftOperation(selPid.value, f.multiplication(f.subtraction(slot, 6n), 5n))))
      })
      placedMask.set(f.bitwiseOr(placedMask.value, bitOf(f, selPid.value)))
    }, () => {})
  })
}

export function grantAch(f: any, ent: any, achId: any) {
  f.doubleBranch(f.queryIfAchievementIsCompleted(ent, achId), () => {}, () => {
    f.changeAchievementProgressTally(ent, achId, 1n)
  })
}

// 邀请字段分离保存。索引 0..2 是槽位，索引 3 的非零哨兵锁定列表长度。
export function tickInv(f: any, i: any) {
  const ttlList = f.get('invTtl')
  const ttl = f.getCorrespondingValueFromList(ttlList, i)
  f.doubleBranch(f.greaterThan(ttl, 0n), () => {
    f.modifyValueInList(ttlList, i, f.subtraction(ttl, 1n))
  }, () => {})
}
export function scanSlot(f: any, packList: any, ttlList: any, i: any, iid: any) {
  const ttl = f.getCorrespondingValueFromList(ttlList, i)
  const pack = f.getCorrespondingValueFromList(packList, i)
  f.doubleBranch(f.greaterThan(ttl, 0n), () => {
    f.doubleBranch(f.equal(f.bitwiseAnd(pack, 15n), iid), () => {
      f.set('tmpDup', 1n)
    }, () => {})
  }, () => {
    f.doubleBranch(f.equal(f.get('tmpFree'), -1n), () => {
      f.set('tmpFree', i)
    }, () => {})
  })
}
export function setSlot(f: any, packList: any, tgtList: any, ttlList: any, i: any, pack: any, tgt: any) {
  f.modifyValueInList(packList, i, pack)
  f.modifyValueInList(tgtList, i, tgt)
  f.modifyValueInList(ttlList, i, INV_TTL)
}
export function clearByIdx(f: any, packList: any, tgtList: any, ttlList: any, idx: any) {
  f.modifyValueInList(packList, idx, 0n)
  f.modifyValueInList(tgtList, idx, 0n)
  f.modifyValueInList(ttlList, idx, 0n)
}
export function setTgtByIdx(f: any, tgtList: any, idx: any, v: any) {
  f.modifyValueInList(tgtList, idx, v)
}
export function findSlot(f: any, packList: any, tgtList: any, ttlList: any, i: any, rid: any) {
  const ttl = f.getCorrespondingValueFromList(ttlList, i)
  const pack = f.getCorrespondingValueFromList(packList, i)
  f.doubleBranch(f.logicalAndOperation(f.greaterThan(ttl, 0n),
    f.equal(f.bitwiseAnd(pack, 15n), rid)), () => {
    f.set('tmpInvIdx', i)
    f.set('tmpInvFrom', f.bitwiseAnd(f.rightShiftOperation(pack, 4n), 31n))
    f.set('tmpInvTgt', f.getCorrespondingValueFromList(tgtList, i))
  }, () => {})
}

// Legacy player fields + live client identity. B reads the level entity directly.
export function writeBridge(f: any, s: RoomState) {
  const solo = s.get('soloMask')
  const st = f.addition(
    f.addition(
      f.addition(
        f.addition(
          f.addition(s.get('matchId'), f.leftShiftOperation(s.get('round'), 5n)),
          f.leftShiftOperation(s.get('stage'), 10n)),
        f.leftShiftOperation(s.get('mode'), 13n)),
      f.addition(f.leftShiftOperation(s.get('host'), 14n),
        f.leftShiftOperation(s.get('timeout'), 19n))),
    f.leftShiftOperation(f.bitwiseAnd(solo, 1023n), 21n))
  const seats = f.bitwiseOr(s.get('ordLo'),
    f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(solo, 10n), 1n), 30n))
  const seatsHi = f.bitwiseOr(
    f.bitwiseOr(s.get('ordHi'), f.leftShiftOperation(s.get('specMask'), 10n)),
    f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(solo, 11n), 31n), 26n))
  // 数据引脚按消费者重新求值。先物化三个全房相同的字，再逐玩家发布。
  const stateWord = f.localVariable('int')
  const lowWord = f.localVariable('int')
  const highWord = f.localVariable('int')
  stateWord.set(st); lowWord.set(seats); highWord.set(seatsHi)
  f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
    const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
    f.setCustomVariable(p, new str(V_STATE), stateWord.value, true)
    f.setCustomVariable(p, new str(V_SEATS), lowWord.value, true)
    f.setCustomVariable(p, new str(V_SEATS_HI), highWord.value, true)
    f.setCustomVariable(p, new str(V_ME), pid, true)
  })
}
