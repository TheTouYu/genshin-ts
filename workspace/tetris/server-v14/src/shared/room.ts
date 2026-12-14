// v14 房间服务端图 A 的共享常量与 helper（纯模块；helper 内分支一律显式 f.doubleBranch）。
// task-8：恢复 teamPref/rolePref 排序（PICK 写入 picks 图；START 时 arrangePlayers 生成 ord）；
// 座次 ord 是唯一权威顺序：快照 players、A→B 桥、B 的队/角色/过滤全部按 ord，不再假设玩家号升序。
// 掉线/离场：只移除本人并压缩 ord，保留其余人相对座次，不重排/不重选（组/队/职责按 ord 推导，与客户端一致）。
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
  const b = bitOf(f, pid)
  return f.equal(f.bitwiseAnd(mask, b), b)
}
export function loadPick(f: any, loVar: string, hiVar: string, pid: any) {
  f.doubleBranch(f.lessThanOrEqualTo(pid, 8n), () => {
    f.set('tmpPick', f.bitwiseAnd(
      f.rightShiftOperation(f.get(loVar), f.multiplication(f.subtraction(pid, 1n), 2n)), 3n))
  }, () => {
    f.set('tmpPick', f.bitwiseAnd(
      f.rightShiftOperation(f.get(hiVar), f.multiplication(f.subtraction(pid, 9n), 2n)), 3n))
  })
}
// PICK 一次写入三张 2bit/玩家 图：mode 票（0 无/1 合作/2 对抗）、teamPref（0 自动/1 队1/2 队2）、rolePref（0 自动/1 行动/2 旋转）
export function setPicks(f: any, pid: any, mv: any, tp: any, rp: any) {
  f.doubleBranch(f.lessThanOrEqualTo(pid, 8n), () => {
    const sh = f.multiplication(f.subtraction(pid, 1n), 2n)
    const cm = f.get('modeLo')
    f.set('modeLo', f.addition(f.subtraction(cm, f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(cm, sh), 3n), sh)), f.leftShiftOperation(mv, sh)))
    const ct = f.get('teamLo')
    f.set('teamLo', f.addition(f.subtraction(ct, f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(ct, sh), 3n), sh)), f.leftShiftOperation(tp, sh)))
    const cr = f.get('roleLo')
    f.set('roleLo', f.addition(f.subtraction(cr, f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(cr, sh), 3n), sh)), f.leftShiftOperation(rp, sh)))
  }, () => {
    const sh = f.multiplication(f.subtraction(pid, 9n), 2n)
    const cm = f.get('modeHi')
    f.set('modeHi', f.addition(f.subtraction(cm, f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(cm, sh), 3n), sh)), f.leftShiftOperation(mv, sh)))
    const ct = f.get('teamHi')
    f.set('teamHi', f.addition(f.subtraction(ct, f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(ct, sh), 3n), sh)), f.leftShiftOperation(tp, sh)))
    const cr = f.get('roleHi')
    f.set('roleHi', f.addition(f.subtraction(cr, f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(cr, sh), 3n), sh)), f.leftShiftOperation(rp, sh)))
  })
}

// ===== 出箱：三类独立槽（避免 66/64/65 同拍互相覆盖；tick 的 k=4/5/6 发出）=====
export function resetOut(f: any) {
  f.set('oRSend', 0n); f.set('oISend', 0n); f.set('oESend', 0n)
  f.set('oRMask', 0n); f.set('oIMask', 0n); f.set('oEMask', 0n)
}
// 66 REJECT 定向发起者（slot R）
// 66 REJECT（slot R 只存 mask/a/b/c/d；from=0,seq=0,kind=66,e/f/g=0 由 tick 固定填）
export function reject(f: any, pid: any, reqKind: any, reason: any, c: any, d: any) {
  f.set('oRSend', 1n)
  f.set('oRMask', bitOf(f, pid))
  f.set('oRA', reqKind); f.set('oRB', reason); f.set('oRC', c); f.set('oRD', d)
}
// 64 INVITE（slot I）；from=inviter, a=inviteId, b=inviter, c=kind, d=matchId, e=ttl, f=scope, g=(scope==1?targetPid:0)
export function inviteOut(f: any, mask: any, from: any, id: any, ik: any, mid: any, scope: any, g: any) {
  f.set('oISend', 1n); f.set('oIMask', mask)
  f.set('oIWho', from); f.set('oIId', id); f.set('oIKind', ik); f.set('oIMid', mid)
  f.set('oIScope', scope); f.set('oIG', g)
}
// 65 INVITE_END（slot E）；a=inviteId, b=status(1拒绝/2接受/3取消), c=byPid, g=1 清零
export function inviteEndOut(f: any, mask: any, id: any, status: any, byPid: any, g: any) {
  f.set('oESend', 1n); f.set('oEMask', mask)
  f.set('oEId', id); f.set('oEStatus', status); f.set('oEBy', byPid); f.set('oEG', g)
}

// 解散当前场（唯一场回 0）
export function dissolve(f: any) {
  f.set('lastTeamMask', f.get('partMask'))
  f.set('matchId', 0n); f.set('round', 0n); f.set('stage', ST_NONE); f.set('mode', 0n)
  f.set('host', 0n); f.set('left', 0n); f.set('timeout', TO_NONE)
  f.set('partMask', 0n); f.set('specMask', 0n); f.set('ordLo', 0n); f.set('ordHi', 0n)
  f.set('nPlayers', 0n)
  f.set('readyMask', 0n); f.set('restartMask', 0n); f.set('backMask', 0n)
  f.set('nextRoundMask', 0n); f.set('pendingJoinMask', 0n)
  f.set('coopVotes', 0n); f.set('pvpVotes', 0n)
}

export function reassignHost(f: any) {
  f.set('host', 0n)
  f.finiteLoop(1n, 16n, (pid: any) => {
    f.doubleBranch(f.logicalAndOperation(
      f.equal(f.get('host'), 0n), hasBit(f, f.get('partMask'), pid)),
      () => { f.set('host', pid) }, () => {})
  })
}

// 读 ord 槽 k（0..7）到 tmpS
export function slotVal(f: any, k: any) {
  f.doubleBranch(f.lessThan(k, 6n), () => {
    f.set('tmpS', f.bitwiseAnd(f.rightShiftOperation(f.get('ordLo'), f.multiplication(k, 5n)), 31n))
  }, () => {
    f.set('tmpS', f.bitwiseAnd(f.rightShiftOperation(f.get('ordHi'), f.multiplication(f.subtraction(k, 6n), 5n)), 31n))
  })
}
// ord 追加 pid 到槽 nPlayers（槽必须为空）；不推进 nPlayers
export function ordAppend(f: any, pid: any) {
  const n = f.get('nPlayers')
  f.doubleBranch(f.lessThan(n, 6n), () => {
    f.set('ordLo', f.addition(f.get('ordLo'), f.leftShiftOperation(pid, f.multiplication(n, 5n))))
  }, () => {
    f.set('ordHi', f.addition(f.get('ordHi'), f.leftShiftOperation(pid, f.multiplication(f.subtraction(n, 6n), 5n))))
  })
}
// 从 ord 移除 pid 并压缩（保留其余人相对座次）
export function ordRemove(f: any, pid: any) {
  f.set('tmpOrdLo', 0n); f.set('tmpOrdHi', 0n); f.set('tmpOrdN', 0n)
  f.finiteLoop(0n, 7n, (k: any) => {
    slotVal(f, k)
    f.doubleBranch(f.logicalAndOperation(
      f.greaterThan(f.get('tmpS'), 0n),
      f.logicalNotOperation(f.equal(f.get('tmpS'), pid))), () => {
      const m = f.get('tmpOrdN')
      f.doubleBranch(f.lessThan(m, 6n), () => {
        f.set('tmpOrdLo', f.addition(f.get('tmpOrdLo'), f.leftShiftOperation(f.get('tmpS'), f.multiplication(m, 5n))))
      }, () => {
        f.set('tmpOrdHi', f.addition(f.get('tmpOrdHi'), f.leftShiftOperation(f.get('tmpS'), f.multiplication(f.subtraction(m, 6n), 5n))))
      })
      f.set('tmpOrdN', f.addition(m, 1n))
    }, () => {})
  })
  f.set('ordLo', f.get('tmpOrdLo'))
  f.set('ordHi', f.get('tmpOrdHi'))
}

// 参赛者离场（掉线/LEAVE）：清掩码/票/ord；host 交接；RUN 中 host 离开→SETTLE timeout=2，<2→3；PLAY <2 或无人→tmpDissolve=1
export function leaveParticipant(f: any, pid: any) {
  const bit = bitOf(f, pid)
  f.set('partMask', f.subtraction(f.get('partMask'), bit))
  f.set('nPlayers', f.subtraction(f.get('nPlayers'), 1n))
  f.set('readyMask', clr16(f, f.get('readyMask'), bit))
  f.set('restartMask', clr16(f, f.get('restartMask'), bit))
  f.set('backMask', clr16(f, f.get('backMask'), bit))
  ordRemove(f, pid)
  f.set('tmpWasHost', 0n)
  f.doubleBranch(f.equal(f.get('host'), pid), () => {
    reassignHost(f)
    f.set('tmpWasHost', 1n)
  }, () => {})
  f.doubleBranch(f.equal(f.get('partMask'), 0n), () => {
    f.set('tmpDissolve', 1n)
  }, () => {
    f.doubleBranch(f.equal(f.get('stage'), ST_RUN), () => {
      f.doubleBranch(f.logicalOrOperation(
        f.equal(f.get('tmpWasHost'), 1n), f.lessThan(f.get('nPlayers'), 2n)), () => {
        f.set('stage', ST_SETTLE)
        f.set('left', 0n)
        f.set('restartMask', 0n)
        f.set('backMask', 0n)
        f.doubleBranch(f.equal(f.get('tmpWasHost'), 1n), () => {
          f.set('timeout', TO_HOST)
        }, () => {
          f.set('timeout', TO_SHORT)
        })
      }, () => {})
    }, () => {})
    f.doubleBranch(f.equal(f.get('stage'), ST_PLAY), () => {
      f.doubleBranch(f.lessThan(f.get('nPlayers'), 2n), () => {
        f.set('tmpDissolve', 1n)
      }, () => {})
    }, () => {})
  })
}

// 把 pendingJoinMask（includeNext 时并 nextRoundMask）按 pid 升序追加进 partMask 与 ord 尾部（≤8）
export function mergePending(f: any, includeNext: boolean) {
  const want = includeNext
    ? f.bitwiseOr(f.get('pendingJoinMask'), f.get('nextRoundMask'))
    : f.get('pendingJoinMask')
  f.finiteLoop(1n, 16n, (pid: any) => {
    f.doubleBranch(f.logicalAndOperation(hasBit(f, want, pid),
      f.logicalNotOperation(hasBit(f, f.bitwiseOr(f.get('partMask'), f.get('soloMask')), pid))), () => {
      f.doubleBranch(f.lessThan(f.get('nPlayers'), MAX_N), () => {
        const bit = bitOf(f, pid)
        const n = f.get('nPlayers')
        f.set('partMask', f.bitwiseOr(f.get('partMask'), bit))
        f.set('specMask', clr16(f, f.get('specMask'), bit))
        f.doubleBranch(f.lessThan(n, 6n), () => {
          f.set('ordLo', f.addition(f.get('ordLo'), f.leftShiftOperation(pid, f.multiplication(n, 5n))))
        }, () => {
          f.set('ordHi', f.addition(f.get('ordHi'), f.leftShiftOperation(pid, f.multiplication(f.subtraction(n, 6n), 5n))))
        })
        f.set('nPlayers', f.addition(n, 1n))
      }, () => {})
    }, () => {})
  })
  f.set('pendingJoinMask', 0n)
  f.set('nextRoundMask', 0n)
}

// 座次排序（START 调用一次）：与 room.core_room.arrangePlayers 同规则：
//   · 分队：mode=0 全队1；mode=1 前 n1=floor(n/2) 队1（n<2 取 n），其余队2；teamPref=1 先填队1（满则队2），
//     teamPref=2 先填队2（满则队1），auto 补剩余（先队1后队2）。
//   · 队内顺序：相对位 r=0,2,..=行动手（rolePref=1 优先）；r=1,3,..=旋转手（rolePref=2 优先）；奇数尾/1v1=全控；
//     auto 补剩余；同一优先级取玩家号较小者；溢出偏好排在 auto 之后。输出 ordLo/ordHi（槽 0..5 / 6..7）。
export function arrangePlayers(f: any) {
  f.doubleBranch(f.equal(f.get('mode'), 1n), () => {
    f.doubleBranch(f.lessThan(f.get('nPlayers'), 2n), () => {
      f.set('n1v', f.get('nPlayers'))
    }, () => {
      f.set('n1v', f.division(f.get('nPlayers'), 2n))
    })
  }, () => {
    f.set('n1v', f.get('nPlayers'))
  })
  f.set('n2v', f.subtraction(f.get('nPlayers'), f.get('n1v')))
  f.set('t1', 0n); f.set('t2', 0n); f.set('c1', 0n); f.set('c2', 0n)
  f.doubleBranch(f.equal(f.get('mode'), 0n), () => {
    f.set('t1', f.get('partMask'))
  }, () => {
    // pass 1：显式偏好（teamPref=1 → 队1 满则队2；teamPref=2 → 队2 满则队1）
    f.finiteLoop(1n, 16n, (pid: any) => {
      f.doubleBranch(hasBit(f, f.get('partMask'), pid), () => {
        loadPick(f, 'teamLo', 'teamHi', pid)
        f.doubleBranch(f.equal(f.get('tmpPick'), 1n), () => {
          f.doubleBranch(f.lessThan(f.get('c1'), f.get('n1v')), () => {
            f.set('t1', f.bitwiseOr(f.get('t1'), bitOf(f, pid)))
            f.set('c1', f.addition(f.get('c1'), 1n))
          }, () => {
            f.set('t2', f.bitwiseOr(f.get('t2'), bitOf(f, pid)))
            f.set('c2', f.addition(f.get('c2'), 1n))
          })
        }, () => {})
        f.doubleBranch(f.equal(f.get('tmpPick'), 2n), () => {
          f.doubleBranch(f.lessThan(f.get('c2'), f.get('n2v')), () => {
            f.set('t2', f.bitwiseOr(f.get('t2'), bitOf(f, pid)))
            f.set('c2', f.addition(f.get('c2'), 1n))
          }, () => {
            f.set('t1', f.bitwiseOr(f.get('t1'), bitOf(f, pid)))
            f.set('c1', f.addition(f.get('c1'), 1n))
          })
        }, () => {})
      }, () => {})
    })
    // pass 3: auto（teamPref==0）→ 队1 未满则队1，否则队2
    f.finiteLoop(1n, 16n, (pid: any) => {
      f.doubleBranch(hasBit(f, f.get('partMask'), pid), () => {
        loadPick(f, 'teamLo', 'teamHi', pid)
        f.doubleBranch(f.equal(f.get('tmpPick'), 0n), () => {
          f.doubleBranch(f.lessThan(f.get('c1'), f.get('n1v')), () => {
            f.set('t1', f.bitwiseOr(f.get('t1'), bitOf(f, pid)))
            f.set('c1', f.addition(f.get('c1'), 1n))
          }, () => {
            f.set('t2', f.bitwiseOr(f.get('t2'), bitOf(f, pid)))
            f.set('c2', f.addition(f.get('c2'), 1n))
          })
        }, () => {})
      }, () => {})
    })
  })
  // 槽位填充：ord 位置 s=0..7（s<nPlayers）；队1 占 0..n1v-1，队2 占 n1v.. 相对位 r
  f.set('ordLo', 0n); f.set('ordHi', 0n); f.set('placedMask', 0n)
  f.finiteLoop(0n, 7n, (s: any) => {
    f.doubleBranch(f.lessThan(s, f.get('nPlayers')), () => {
      f.doubleBranch(f.lessThan(s, f.get('n1v')), () => {
        f.set('baseV', 0n)
        f.set('rV', s)
        f.set('tmV', f.get('t1'))
        f.set('mV', f.get('n1v'))
      }, () => {
        f.set('baseV', f.get('n1v'))
        f.set('rV', f.subtraction(s, f.get('n1v')))
        f.set('tmV', f.get('t2'))
        f.set('mV', f.get('n2v'))
      })
      // 奇数尾/1v1 全控（anyOk=1）；槽偏好：相对偶数位=行动手(1)，奇数位=旋转手(2)
      f.set('anyOk', 0n)
      f.doubleBranch(f.logicalAndOperation(
        f.equal(f.moduloOperation(f.get('mV'), 2n), 1n),
        f.equal(f.get('rV'), f.subtraction(f.get('mV'), 1n))), () => {
        f.set('anyOk', 1n)
      }, () => {})
      f.set('slotPref', f.addition(1n, f.moduloOperation(f.get('rV'), 2n)))
      // 选人：优先级 hitPref(3) > auto(2) > 其他偏好/任意(1)；同优先级取 pid 小者
      f.set('selPid', 0n); f.set('selRank', 0n)
      f.finiteLoop(1n, 16n, (pid: any) => {
        f.doubleBranch(f.logicalAndOperation(
          hasBit(f, f.get('tmV'), pid),
          f.logicalNotOperation(hasBit(f, f.get('placedMask'), pid))), () => {
          loadPick(f, 'roleLo', 'roleHi', pid)
          const hitPref = f.logicalOrOperation(
            f.equal(f.get('anyOk'), 1n), f.equal(f.get('tmpPick'), f.get('slotPref')))
          f.set('candRank', 1n)
          f.doubleBranch(f.equal(f.get('tmpPick'), 0n), () => {
            f.set('candRank', 2n)
          }, () => {})
          f.doubleBranch(hitPref, () => {
            f.set('candRank', 3n)
          }, () => {})
          f.doubleBranch(f.greaterThan(f.get('candRank'), f.get('selRank')), () => {
            f.set('selPid', pid)
            f.set('selRank', f.get('candRank'))
          }, () => {})
        }, () => {})
      })
      f.doubleBranch(f.lessThan(s, 6n), () => {
        f.set('ordLo', f.addition(f.get('ordLo'), f.leftShiftOperation(f.get('selPid'), f.multiplication(s, 5n))))
      }, () => {
        f.set('ordHi', f.addition(f.get('ordHi'), f.leftShiftOperation(f.get('selPid'), f.multiplication(f.subtraction(s, 6n), 5n))))
      })
      f.set('placedMask', f.bitwiseOr(f.get('placedMask'), bitOf(f, f.get('selPid'))))
    }, () => {})
  })
}

export function grantAch(f: any, ent: any, achId: any) {
  f.doubleBranch(f.queryIfAchievementIsCompleted(ent, achId), () => {}, () => {
    f.changeAchievementProgressTally(ent, achId, 1n)
  })
}

// 邀请 4 槽
export function tickInv(f: any, i: number) {
  const tv = f.get('invTtl' + i)
  f.doubleBranch(f.greaterThan(tv, 0n), () => {
    f.set('invTtl' + i, f.subtraction(tv, 1n))
  }, () => {})
}
export function scanSlot(f: any, i: number, iid: any) {
  const tv = f.get('invTtl' + i)
  f.doubleBranch(f.greaterThan(tv, 0n), () => {
    f.doubleBranch(f.equal(f.bitwiseAnd(f.get('inv' + i), 15n), iid), () => {
      f.set('tmpDup', 1n)
    }, () => {})
  }, () => {
    f.doubleBranch(f.equal(f.get('tmpFree'), -1n), () => {
      f.set('tmpFree', BigInt(i))
    }, () => {})
  })
}
export function setSlot(f: any, i: number, pack: any, tgt: any) {
  f.set('inv' + i, pack); f.set('invTgt' + i, tgt); f.set('invTtl' + i, INV_TTL)
}
export function clearSlot(f: any, i: number) {
  f.set('inv' + i, 0n); f.set('invTgt' + i, 0n); f.set('invTtl' + i, 0n)
}
export function clearByIdx(f: any, idx: any) {
  f.doubleBranch(f.equal(idx, 0n), () => { clearSlot(f, 0) }, () => {})
  f.doubleBranch(f.equal(idx, 1n), () => { clearSlot(f, 1) }, () => {})
  f.doubleBranch(f.equal(idx, 2n), () => { clearSlot(f, 2) }, () => {})
}
export function setTgtByIdx(f: any, idx: any, v: any) {
  f.doubleBranch(f.equal(idx, 0n), () => { f.set('invTgt0', v) }, () => {})
  f.doubleBranch(f.equal(idx, 1n), () => { f.set('invTgt1', v) }, () => {})
  f.doubleBranch(f.equal(idx, 2n), () => { f.set('invTgt2', v) }, () => {})
}
export function findSlot(f: any, i: number, rid: any) {
  f.doubleBranch(f.logicalAndOperation(
    f.greaterThan(f.get('invTtl' + i), 0n),
    f.equal(f.bitwiseAnd(f.get('inv' + i), 15n), rid)),
    () => {
      f.set('tmpSlotFound', 1n)
      f.set('tmpInvIdx', BigInt(i))
      const pk = f.get('inv' + i)
      f.set('tmpInvFrom', f.bitwiseAnd(f.rightShiftOperation(pk, 4n), 31n))
      f.set('tmpInvTgt', f.get('invTgt' + i))
    }, () => {})
}

// A→B 桥（4 个现役玩家变量；_me=真实玩家号）：
//   state  = matchId[0,5) round[5,10) stage[10,13) mode[13,14) host[14,19) timeout[19,21) nPlayers[21,25)
//   seats  = ordLo（槽 0..5 各 5bit，6×5=30）
//   seats_hi = ordHi（槽 6..7 各 5bit，bits0..9）| specMask << 10（bits10..25）
//   me     = 该玩家真实玩家号
export function writeBridge(f: any) {
  const solo = f.get('soloMask')
  const st = f.addition(
    f.addition(
      f.addition(
        f.addition(
          f.addition(f.get('matchId'), f.leftShiftOperation(f.get('round'), 5n)),
          f.leftShiftOperation(f.get('stage'), 10n)),
        f.leftShiftOperation(f.get('mode'), 13n)),
      f.addition(f.leftShiftOperation(f.get('host'), 14n),
        f.leftShiftOperation(f.get('timeout'), 19n))),
    f.leftShiftOperation(f.bitwiseAnd(solo, 1023n), 21n))
  const seats = f.bitwiseOr(f.get('ordLo'),
    f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(solo, 10n), 1n), 30n))
  const seatsHi = f.bitwiseOr(
    f.bitwiseOr(f.get('ordHi'), f.leftShiftOperation(f.get('specMask'), 10n)),
    f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(solo, 11n), 31n), 26n))
  f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
    const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
    f.setCustomVariable(p, new str(V_STATE), st, true)
    f.setCustomVariable(p, new str(V_SEATS), seats, true)
    f.setCustomVariable(p, new str(V_SEATS_HI), seatsHi, true)
    f.setCustomVariable(p, new str(V_ME), pid, true)
  })
}
