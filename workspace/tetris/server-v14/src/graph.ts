// A: 客户端房间指令、座次排序、邀请。与 C 共用关卡状态，但不另开时钟。
// VOTE → PLAY(60s 准备闸) → RUN → SETTLE；50 全员重开，51 过半回厅，20 END 上报。
// 座次/分队/职责：PICK 写入 mode/team/role 三张 2bit 图；START 时 arrangePlayers 生成 ord（排序权威）；
import { g } from 'genshin-ts/runtime/core'
import { str } from 'genshin-ts/runtime/value'
import { stateForEvent } from './shared/fields.js'
import { Signal } from './resources/signals.js'
import * as R from './shared/room.js'

const graph = g
  .server({
    id: 1073741827,
    name: '_GSTS_lobby',
    variables: {
      pidByBit: R.PID_BY_BIT,
      lastMatchId: 0n, teamLo: 0n, teamHi: 0n, roleLo: 0n, roleHi: 0n,
      invPack: [0n, 0n, 0n, 1n], invTgt: [0n, 0n, 0n, 1n], invTtl: [0n, 0n, 0n, 1n],
      tmpDup: 0n, tmpFree: 0n, tmpInvFrom: 0n, tmpInvTgt: 0n,
      tmpInvIdx: 0n
    },
  })

  .on('whenTimerIsTriggered', (evt: any, f: any) => {
    if (f.equal(evt.timerName, new str(R.TIMER_BOOT))) {
      f.set('lastMatchId', 0n)
      f.set('teamLo', 0n); f.set('teamHi', 0n)
      f.set('roleLo', 0n); f.set('roleHi', 0n)
      const invTtl = f.get('invTtl')
      f.finiteLoop(0n, 2n, (i: any) => { f.modifyValueInList(invTtl, i, 0n) })
    }
    if (f.equal(evt.timerName, new str(R.TIMER_TICK))) {
      // 邀请 TTL（过期清槽；不发 65，客户端按 ttl 本地过期；过期后应答→REJECT(46,7)）
      f.finiteLoop(0n, 2n, (i: any) => { R.tickInv(f, i) })
    }
  })

  // 38、40、比赛包与社交转发归 B；20 同时由 A 处理结算。
  .onSignal(Signal.tetris_mp_msg, (evt: any, f: any) => {
    const kind = evt.params.kind
    const fromP = evt.params.from
    const pa = evt.params.a
    const pb = evt.params.b
    const pc = evt.params.c
    const pd = evt.params.d
    const pe = evt.params.e
    // 回执不修改房间、不消费出箱。仅首拍前或新玩家尚未被时钟登记时，
    // RESYNC 仍须立即初始化 _me（3743/1802 rec267 早于首拍）。
    const s = stateForEvent(f)
    const initBridge = f.logicalAndOperation(f.equal(kind, R.K_RESYNC),
      f.equal(f.bitwiseAnd(s.get('onlineMask'),
        f.leftShiftOperation(1n, f.bitwiseAnd(f.subtraction(fromP, 1n), 15n))), 0n))
    const isRoomKind = f.logicalOrOperation(
      f.logicalAndOperation(f.greaterThanOrEqualTo(kind, 41n), f.lessThanOrEqualTo(kind, 52n)),
      f.equal(kind, R.K_END_REPORT))
    if (f.logicalOrOperation(isRoomKind, initBridge)) {
      // 一次信号只走一个 kind；一次性的零初值直接放在局部变量的输入端。
      const whoLv = f.localVariable('int', 0n)
      const invMask = f.localVariable('int', 0n)
      const tmpG = f.localVariable('int', 0n)
      const tmpG2 = f.localVariable('int')
      const tmpMv = f.localVariable('int', 0n)
      const tmpTP = f.localVariable('int', 0n)
      const tmpRP = f.localVariable('int', 0n)
      const tmpAgree = f.localVariable('int', 0n)
      const playKind = f.localVariable('int', 0n)
      if (f.logicalAndOperation(f.greaterThan(fromP, 0n), f.lessThanOrEqualTo(fromP, R.MAX_PID))) {
        if (f.queryIfEntityIsOnTheField(f.queryEntityByGuid(f.getPlayerGuidByPlayerId(fromP)))) {
          whoLv.set(fromP)
        }
      }
      if (f.greaterThan(whoLv.value, 0n)) {
        const who = whoLv.value
        const bit = R.bitOf(f, who)
        const clearBit = f.subtraction(65535n, bit)
        const invPack = f.get('invPack')
        const invTgt = f.get('invTgt')
        const invTtl = f.get('invTtl')
        // 预取读多写少的状态句柄（本 handler 只在各分支末尾写；需读新值的少数位置保留 f.get）
        const gMid = s.get('matchId')
        const gRound = s.get('round')
        const gStage = s.get('stage')
        const gHost = s.get('host')
        const gPart = s.get('partMask')
        const gNP = s.get('nPlayers')
        const gSpec = s.get('specMask')
        const gSolo = s.get('soloMask')
        const gOnline = s.get('onlineMask')
        const gLastTeam = s.get('lastTeamMask')
        const hasMatch = f.greaterThan(gMid, 0n)
        const inPart = R.containsBit(f, gPart, bit)
        const inSpec = R.containsBit(f, gSpec, bit)
        const isInviter = f.equal(pa, gMid)
        const isCurrentRound = f.equal(pc, gRound)
        const isVote = f.equal(gStage, R.ST_VOTE)
        const isHost = f.equal(who, gHost)
        const currentRoundMember = f.logicalAndOperation(hasMatch,
          f.logicalAndOperation(isInviter, f.logicalAndOperation(isCurrentRound, inPart)))

        // ===== 41 ACTIVITY =====
        f.multipleBranches(kind, {
          41: () => {
            if (f.equal(pa, 0n)) {
              s.set('soloMask', f.bitwiseAnd(gSolo, clearBit))
            } else {
              if (f.logicalAndOperation(
                    f.logicalNotOperation(inPart),
                    f.logicalNotOperation(inSpec))) {
                s.set('soloMask', f.bitwiseOr(gSolo, bit))
              }
            }
          },

        // ===== 42 OPEN：唯一场；已有 match → 66 REJECT(42,1)（slot R 下一拍发），不改状态 =====
          42: () => {
            if (hasMatch) {
              R.reject(s, who, R.K_OPEN, R.R_SECOND_MATCH, gMid)
            } else {
              const nm = f.addition(f.moduloOperation(f.get('lastMatchId'), 31n), 1n)
              f.set('lastMatchId', nm)
              s.set('matchId', f.get('lastMatchId'))
              s.set('round', 1n)
              s.set('stage', R.ST_VOTE)
              if (f.equal(pa, 1n)) { s.set('mode', 1n) } else { s.set('mode', 0n) }
              s.set('host', who)
              s.set('left', 0n); s.set('timeout', 0n)
              s.set('partMask', bit); s.set('specMask', 0n)
              s.set('soloMask', f.bitwiseAnd(gSolo, clearBit))
              s.set('readyMask', 0n); s.set('restartMask', 0n); s.set('backMask', 0n)
              s.set('nextRoundMask', 0n); s.set('pendingJoinMask', 0n)
              s.set('coopVotes', 0n); s.set('pvpVotes', 0n)
              s.set('modeLo', 0n); s.set('modeHi', 0n); f.set('teamLo', 0n); f.set('teamHi', 0n)
              f.set('roleLo', 0n); f.set('roleHi', 0n)
              s.set('nPlayers', 1n)
              s.set('ordLo', who); s.set('ordHi', 0n)
            }
          },

        // ===== 43 JOIN =====
          43: () => {
            if (f.logicalOrOperation(f.equal(gMid, 0n),
                  f.logicalAndOperation(
                    f.logicalNotOperation(f.equal(pa, 0n)),
                    f.logicalNotOperation(isInviter)))) {
              R.reject(s, who, R.K_JOIN, R.R_NO_MATCH, gMid)
            } else {
              s.set('soloMask', f.bitwiseAnd(gSolo, clearBit))
              if (f.equal(pb, 1n)) {
                if (f.logicalAndOperation(
                      f.logicalNotOperation(inPart),
                      f.logicalNotOperation(inSpec))) {
                  s.set('specMask', f.bitwiseOr(gSpec, bit))
                }
              } else {
                if (f.logicalNotOperation(inPart)) {
                  if (isVote) {
                    if (f.greaterThanOrEqualTo(gNP, R.MAX_N)) {
                      R.reject(s, who, R.K_JOIN, R.R_FULL, gMid)
                    } else {
                      s.set('specMask', f.bitwiseAnd(gSpec, clearBit))
                      s.set('pendingJoinMask', f.bitwiseAnd(s.get('pendingJoinMask'), clearBit))
                      s.set('partMask', f.bitwiseOr(gPart, bit))
                      R.ordAppend(f, s, who)
                      s.set('nPlayers', f.addition(gNP, 1n))
                    }
                  } else {
                    s.set('specMask', f.bitwiseOr(gSpec, bit))
                    s.set('pendingJoinMask', f.bitwiseOr(s.get('pendingJoinMask'), bit))
                  }
                }
              }
            }
          },

        // ===== 44 LEAVE：登记 leaveMask，下一拍 tick 统一离场（与掉线同路径；非成员置位也无害）=====
          44: () => {
            if (f.logicalAndOperation(hasMatch,
                  f.logicalOrOperation(f.equal(pa, 0n), isInviter))) {
              s.set('leaveMask', f.bitwiseOr(s.get('leaveMask'), bit))
            }
          },

        // ===== 45 INVITE：一条记录；目标掩码存 invTgt；64 走 slot I =====
          45: () => {
            if (f.logicalAndOperation(
                  f.logicalNotOperation(f.equal(pc, 0n)),
                  f.logicalNotOperation(f.equal(pc, gMid)))) {
              R.reject(s, who, R.K_INVITE, R.R_NO_MATCH, gMid)
            } else {
              if (f.equal(pa, 0n)) {
                invMask.set(f.bitwiseAnd(gOnline, f.subtraction(65535n, bit)))
              }
              if (f.equal(pa, 1n)) {
                if (f.logicalAndOperation(
                      f.greaterThan(pb, 0n), f.lessThanOrEqualTo(pb, R.MAX_PID))) {
                  if (f.logicalAndOperation(
                        f.logicalNotOperation(f.equal(pb, who)),
                        f.queryIfEntityIsOnTheField(f.queryEntityByGuid(f.getPlayerGuidByPlayerId(pb))))) {
                    invMask.set(R.bitOf(f, pb))
                  }
                }
              }
              if (f.equal(pa, 2n)) {
                invMask.set(f.bitwiseAnd(f.bitwiseAnd(gLastTeam, gOnline), f.subtraction(65535n, bit)))
              }
              if (f.equal(pa, 3n)) {
                invMask.set(f.bitwiseAnd(gSpec, f.subtraction(65535n, bit)))
              }
              f.set('tmpDup', 0n); f.set('tmpFree', -1n)
              f.finiteLoop(0n, 2n, (i: any) => { R.scanSlot(f, invPack, invTtl, i, pe) })
              const freeSlot = f.get('tmpFree')
              const idOk = f.logicalAndOperation(
                f.greaterThanOrEqualTo(pe, 1n), f.lessThanOrEqualTo(pe, 15n))
              if (f.logicalAndOperation(idOk,
                    f.logicalAndOperation(f.equal(f.get('tmpDup'), 0n),
                      f.logicalAndOperation(f.greaterThanOrEqualTo(freeSlot, 0n),
                        f.greaterThan(invMask.value, 0n))))) {
                const pack = f.addition(pe, f.leftShiftOperation(who, 4n))
                R.setSlot(f, invPack, invTgt, invTtl, freeSlot, pack, invMask.value)
                if (f.equal(pa, 1n)) { tmpG.set(pb) }
                R.inviteOut(s, invMask.value, who, pe, pd, gMid, pa, tmpG.value)
              } else {
                R.reject(s, who, R.K_INVITE, R.R_NOT_ALLOWED, gMid)
              }
            }
          },

        // ===== 46 INVITE_RESP：逐人应答；65 定向（slot E）；仅移除 responder；待回应=0 才清槽 =====
          46: () => {
            f.set('tmpInvIdx', -1n)
            f.finiteLoop(0n, 2n, (i: any) => { R.findSlot(f, invPack, invTgt, invTtl, i, pa) })
            const invSlotIdx = f.get('tmpInvIdx')
            if (f.equal(invSlotIdx, -1n)) {
              R.reject(s, who, R.K_INVITE_RESP, R.R_INV_NOT_FOUND, gMid)
            } else {
              const iFrom = f.get('tmpInvFrom')
              const tgt = f.get('tmpInvTgt')
              if (f.equal(pb, 3n)) {
                if (f.equal(who, iFrom)) {
                  R.clearByIdx(f, invPack, invTgt, invTtl, invSlotIdx)
                  if (f.greaterThan(tgt, 0n)) {
                    R.inviteEndOut(s, tgt, pa, 3n, who, 1n)
                  }
                } else {
                  R.reject(s, who, R.K_INVITE_RESP, R.R_NOT_ALLOWED, gMid)
                }
              } else {
                if (R.containsBit(f, tgt, bit)) {
                  const nt = f.subtraction(tgt, bit)
                  if (f.equal(nt, 0n)) {
                    R.clearByIdx(f, invPack, invTgt, invTtl, invSlotIdx)
                  } else {
                    R.setTgtByIdx(f, invTgt, invSlotIdx, nt)
                  }
                  tmpG.set(1n)
                  if (f.equal(nt, 0n)) { tmpG.set(0n) }
                  tmpG2.set(2n)
                  if (f.equal(pb, 0n)) { tmpG2.set(1n) }
                  R.inviteEndOut(s, f.bitwiseOr(R.bitOf(f, iFrom), bit), pa, tmpG2.value, who, tmpG.value)
                  if (f.equal(pb, 1n)) {
                    s.set('soloMask', f.bitwiseAnd(gSolo, clearBit))
                    if (hasMatch) {
                      if (f.logicalAndOperation(isVote,
                            f.logicalAndOperation(f.logicalNotOperation(inPart),
                              f.lessThan(gNP, R.MAX_N)))) {
                        s.set('specMask', f.bitwiseAnd(gSpec, clearBit))
                        s.set('pendingJoinMask', f.bitwiseAnd(s.get('pendingJoinMask'), clearBit))
                        s.set('partMask', f.bitwiseOr(gPart, bit))
                        R.ordAppend(f, s, who)
                        s.set('nPlayers', f.addition(gNP, 1n))
                      } else {
                        if (f.logicalNotOperation(inPart)) {
                          s.set('specMask', f.bitwiseOr(gSpec, bit))
                          s.set('pendingJoinMask', f.bitwiseOr(s.get('pendingJoinMask'), bit))
                        }
                      }
                    }
                  }
                  if (f.equal(pb, 2n)) {
                    f.doubleBranch(f.logicalNotOperation(R.containsBit(f, gSolo, bit)), () => {
                      s.set('pendingJoinMask', f.bitwiseOr(s.get('pendingJoinMask'), bit))
                    }, () => {})
                  }
                } else {
                  R.reject(s, who, R.K_INVITE_RESP, R.R_NOT_ALLOWED, gMid)
                }
              }
            }
          },

        // ===== 47 PICK：VOTE 内参赛者；写 modeVote + teamPref + rolePref（三者都参与服务端排序/分队）=====
          47: () => {
            if (f.logicalAndOperation(
                  hasMatch,
                  f.logicalAndOperation(isVote,
                    f.logicalAndOperation(isInviter,
                      f.logicalAndOperation(f.equal(pe, gRound),
                        inPart))))) {
              if (f.equal(pb, 0n)) { tmpMv.set(1n) }
              if (f.equal(pb, 1n)) { tmpMv.set(2n) }
              if (f.logicalAndOperation(f.greaterThanOrEqualTo(pc, 1n), f.lessThanOrEqualTo(pc, 2n))) { tmpTP.set(pc) }
              if (f.logicalAndOperation(f.greaterThanOrEqualTo(pd, 1n), f.lessThanOrEqualTo(pd, 2n))) { tmpRP.set(pd) }
              R.setPicks(f, s, who, tmpMv.value, tmpTP.value, tmpRP.value)
            }
          },

        // ===== 48 READY =====
          48: () => {
            if (f.logicalAndOperation(f.equal(gStage, R.ST_PLAY), currentRoundMember)) {
              if (f.equal(pb, 1n)) {
                s.set('readyMask', f.bitwiseOr(s.get('readyMask'), bit))
              } else {
                s.set('readyMask', f.bitwiseAnd(s.get('readyMask'), clearBit))
              }
              const pm = gPart
              if (f.logicalAndOperation(
                    f.greaterThan(pm, 0n),
                    f.logicalAndOperation(
                      f.greaterThanOrEqualTo(gNP, 2n),
                      f.equal(f.bitwiseAnd(s.get('readyMask'), pm), pm)))) {
                s.set('stage', R.ST_RUN)
                s.set('left', 0n)
              }
            }
          },

        // ===== 49 START：host 在 VOTE 定稿 → 并入 pendingJoin → 按 picks 排序/分队（ord）→ PLAY 60s =====
          49: () => {
            if (f.logicalAndOperation(hasMatch,
                  f.logicalAndOperation(isVote, isHost))) {
              playKind.set(1n)
            }
          },

        // ===== 50 RESTART：SETTLE 全员同意 → round+1、并入 pendingJoin/nextRound（追加到 ord 尾部）、PLAY =====
          50: () => {
            if (f.logicalAndOperation(f.equal(gStage, R.ST_SETTLE), currentRoundMember)) {
              if (f.equal(pb, 1n)) {
                s.set('backMask', f.bitwiseAnd(s.get('backMask'), clearBit))
                s.set('restartMask', f.bitwiseOr(s.get('restartMask'), bit))
              } else {
                s.set('restartMask', f.bitwiseAnd(s.get('restartMask'), clearBit))
              }
              const pm = gPart
              if (f.logicalAndOperation(f.greaterThan(pm, 0n),
                    f.equal(f.bitwiseAnd(s.get('restartMask'), pm), pm))) {
                playKind.set(2n)
              }
            }
          },
          default: () => {},
        })
        // START/RESTART 共用一次候补合并和 PLAY 收尾；kind 1=START，2=RESTART。
        if (f.greaterThan(playKind.value, 0n)) {
          const isRestart = f.equal(playKind.value, 2n)
          // 两个候补掩码都为空时，避免 START/RESTART 空扫全部玩家号。
          if (f.greaterThan(f.bitwiseOr(s.get('pendingJoinMask'), s.get('nextRoundMask')), 0n)) {
            R.mergePending(f, s, f.subtraction(playKind.value, 1n))
          }
          if (f.greaterThanOrEqualTo(s.get('nPlayers'), 2n)) {
            f.doubleBranch(f.equal(playKind.value, 1n), () => {
              if (f.greaterThan(f.addition(s.get('coopVotes'), s.get('pvpVotes')), 0n)) {
                if (f.greaterThan(s.get('pvpVotes'), s.get('coopVotes'))) {
                  s.set('mode', 1n)
                } else {
                  s.set('mode', 0n)
                }
              }
              R.arrangePlayers(f, s)
            }, () => {
              const nr = f.addition(s.get('round'), 1n)
              if (f.greaterThan(nr, 31n)) { s.set('round', 1n) } else { s.set('round', nr) }
            })
            s.set('stage', R.ST_PLAY); s.set('left', R.T_PLAY); s.set('readyMask', 0n)
            s.set('restartMask', 0n); s.set('backMask', 0n); s.set('timeout', 0n)
            f.doubleBranch(isRestart, () => {
              if (f.logicalNotOperation(R.hasBit(f, s.get('partMask'), s.get('host')))) {
                R.reassignHost(f, s)
              }
              f.printString('room->play-again')
            }, () => {})
          }
        }

        // ===== 51 BACK：PLAY/RUN/SETTLE；同意*2 > nPlayers 过半 → pendingBack（下一拍 tick 解散回厅）=====
        f.multipleBranches(kind, {
          51: () => {
            if (f.logicalAndOperation(f.greaterThanOrEqualTo(gStage, R.ST_PLAY), currentRoundMember)) {
              if (f.equal(pb, 1n)) {
                s.set('restartMask', f.bitwiseAnd(s.get('restartMask'), clearBit))
                s.set('backMask', f.bitwiseOr(s.get('backMask'), bit))
              } else {
                s.set('backMask', f.bitwiseAnd(s.get('backMask'), clearBit))
              }
              f.finiteLoop(1n, 16n, (pid: any) => {
                f.doubleBranch(R.hasBit(f, s.get('backMask'), pid), () => {
                  tmpAgree.set(f.addition(tmpAgree.value, 1n))
                }, () => {})
              })
              if (f.logicalAndOperation(
                    f.greaterThan(gNP, 0n),
                    f.greaterThan(f.multiplication(tmpAgree.value, 2n), gNP))) {
                s.set('pendingBack', 1n)
              }
            }
          },

        // ===== 52 NEXT_ROUND =====
          52: () => {
            if (f.logicalAndOperation(
                  hasMatch,
                  f.logicalAndOperation(
                    f.logicalOrOperation(f.equal(pb, 0n), f.equal(pb, gMid)),
                    f.logicalAndOperation(isCurrentRound,
                      f.logicalNotOperation(inPart))))) {
              if (f.equal(pa, 1n)) {
                s.set('nextRoundMask', f.bitwiseOr(s.get('nextRoundMask'), bit))
              } else {
                s.set('nextRoundMask', f.bitwiseAnd(s.get('nextRoundMask'), clearBit))
              }
            }
          },

        // ===== 20 END 上报（host & RUN & matchId/round；首次→SETTLE；重复/旧轮/非 host 丢弃）=====
          20: () => {
            if (f.logicalAndOperation(
                  f.equal(gStage, R.ST_RUN),
                  f.logicalAndOperation(isInviter,
                    f.logicalAndOperation(f.equal(pb, gRound), isHost)))) {
              s.set('stage', R.ST_SETTLE)
              s.set('left', 0n); s.set('timeout', 0n)
              s.set('restartMask', 0n); s.set('backMask', 0n)
              f.printString('run-end-ok')
            } else {
              f.printString('run-end-ignored')
            }
          },
          default: () => {},
        })
      }
      // LEAVE/BACK 由 C 统一执行，PICK 在 C 计票后生效。
      const changed = f.logicalOrOperation(
        f.logicalOrOperation(f.lessThanOrEqualTo(kind, R.K_JOIN), f.equal(kind, R.K_INVITE_RESP)),
        f.logicalAndOperation(f.greaterThanOrEqualTo(kind, R.K_READY), f.lessThanOrEqualTo(kind, R.K_RESTART)))
      if (f.logicalOrOperation(f.equal(kind, R.K_RESYNC), changed)) {
        R.writeBridge(f, s)
      }
    }
  })

export default graph
