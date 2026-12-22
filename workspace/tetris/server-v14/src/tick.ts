// C: 唯一房间时钟，负责掉线、阶段推进、计数及有序广播。邀请 TTL 由 A 在同名事件推进。
import { g } from 'genshin-ts/runtime/core'
import { guid, str } from 'genshin-ts/runtime/value'
import { SettlementStatus } from 'genshin-ts/definitions/enum'
import { stateForEvent } from './shared/fields.js'
import * as R from './shared/room.js'

// 系统计时是整秒，观察到玩家后的第 61 秒才允许写胜利。只处理当前玩家，
// 不能用房间年龄，也不能累加有可能在同一秒补发的 tick。槽 0 不参与游戏。
function watchEntry(f: any, p: any, pid: any, bit: any, now: any) {
  const due = f.get('graceDue')
  const who = f.get('graceGuid')
  const owner = f.queryGuidByEntity(p)
  const same = f.logicalAndOperation(
    R.containsBit(f, f.get('graceMask'), bit),
    f.equal(f.getCorrespondingValueFromList(who, pid), owner))
  f.doubleBranch(same, () => {
    const at = f.getCorrespondingValueFromList(due, pid)
    f.doubleBranch(f.logicalAndOperation(f.greaterThan(at, 0n),
      f.greaterThanOrEqualTo(now, at)), () => {
      f.setPlayerEscapeValidity(p, true)
      f.setPlayerSettlementSuccessStatus(p, SettlementStatus.Victory)
      f.modifyValueInList(due, pid, 0n)
      f.printString('tetris-player-victory')
    }, () => {})
  }, () => {
    f.modifyValueInList(who, pid, owner)
    f.modifyValueInList(due, pid, f.addition(now, 61n))
  })
}

const graph = g
  .server({
    id: 1073741828,
    name: '_GSTS_room_tick',
    variables: {
      pidByBit: R.PID_BY_BIT,
      graceMask: 0n,
      graceDue: [0n, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 1n],
      graceGuid: Array.from({ length: 17 }, () => new guid(0)),
      version: 1n, lastOnlineMask: 0n, tmpDissolve: 0n,
      lastPart: -1n, lastSpec: 0n, lastSolo: 0n, lastPending: 0n, lastLo: 0n, lastHi: 0n,
      counts: 0n, membersB: 0n, membersC: 0n, membersD: 0n, membersE: 0n,
    },
  })

  .on('whenEntityIsCreated', (_e: any, f: any) => {
    // 先清上一关留下的掩码。首次采样无需等三秒房间启动或首拍。
    f.set('graceMask', 0n)
    const initial = f.localVariable('int', 0n)
    const due = f.get('graceDue')
    const who = f.get('graceGuid')
    const now = f.queryGameTimeElapsed()
    f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
      const owner = f.queryGuidByEntity(p)
      const pid = f.getPlayerIdByPlayerGuid(owner)
      f.doubleBranch(f.logicalAndOperation(f.greaterThan(pid, 0n), f.lessThanOrEqualTo(pid, R.MAX_PID)), () => {
        f.modifyValueInList(who, pid, owner)
        f.modifyValueInList(due, pid, f.addition(now, 61n))
        initial.set(f.bitwiseOr(initial.value, R.bitOf(f, pid)))
      }, () => {})
    })
    f.set('graceMask', initial.value)
    f.startTimer(f.getSelfEntity(), R.TIMER_BOOT, false, [R.BOOT_SEC])
  })

  .on('whenTimerIsTriggered', (evt: any, f: any) => {
    const s = stateForEvent(f)
    if (f.equal(evt.timerName, new str(R.TIMER_BOOT))) {
      s.set('matchId', 0n); s.set('round', 0n); s.set('stage', 0n); s.set('mode', 0n)
      s.set('host', 0n); s.set('left', 0n); s.set('timeout', 0n); f.set('version', 1n)
      f.set('lastOnlineMask', 0n); s.set('leaveMask', 0n); s.set('pendingBack', 0n)
      s.set('partMask', 0n); s.set('specMask', 0n); s.set('soloMask', 0n); s.set('lastTeamMask', 0n)
      s.set('ordLo', 0n); s.set('ordHi', 0n); s.set('nPlayers', 0n)
      s.set('readyMask', 0n); s.set('restartMask', 0n); s.set('backMask', 0n)
      s.set('nextRoundMask', 0n); s.set('pendingJoinMask', 0n)
      s.set('onlineMask', 0n); s.set('coopVotes', 0n); s.set('pvpVotes', 0n)
      s.set('modeLo', 0n); s.set('modeHi', 0n)
      // 图变量可能跨存档保留。合法 partMask 永不为负，首拍（包括空房）强制重建。
      f.set('lastPart', -1n)
      R.resetOut(s)
      f.printString('room-boot')
      f.startTimer(f.getSelfEntity(), R.TIMER_TICK, true, [R.TICK_SEC])
    }
    if (f.equal(evt.timerName, new str(R.TIMER_TICK))) {
      const leaving = f.localVariable('int')
      const online = f.localVariable('int', 0n)
      const dReason = f.localVariable('int', 0n)
      const nMembers = f.localVariable('int', 0n)
      const pickValue = f.localVariable('int')
      const nSpectators = f.localVariable('int', 0n)
      const pendingJoinCount = f.localVariable('int', 0n)
      const tmpAct = f.localVariable('int')
      const metaB = f.localVariable('int')
      const metaC = f.localVariable('int')
      const flagsV = f.localVariable('int')
      const memB = f.localVariable('int', 0n)
      const memC = f.localVariable('int', 0n)
      const memD = f.localVariable('int', 0n)
      const memE = f.localVariable('int', 0n)
      const guidMask = f.localVariable('int')
      const players = f.getListOfPlayerEntitiesOnTheField()
      const now = f.queryGameTimeElapsed()
      // 1) 在线掩码
      f.listIterationLoop(players, (p: any) => {
        const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
        f.doubleBranch(f.logicalAndOperation(f.greaterThan(pid, 0n), f.lessThanOrEqualTo(pid, R.MAX_PID)), () => {
          const bit = R.bitOf(f, pid)
          online.set(f.bitwiseOr(online.value, bit))
          watchEntry(f, p, pid, bit, now)
        }, () => {})
      })
      const currentOnlineMask = online.value
      f.set('graceMask', currentOnlineMask)
      s.set('onlineMask', currentOnlineMask)
      const previousOnlineMask = f.get('lastOnlineMask')
      // 2) 离线回收 + LEAVE（同一路径；掉线只移除本人并压缩 ord，不重排他人）
      leaving.set(f.bitwiseOr(s.get('leaveMask'), f.subtraction(previousOnlineMask,
        f.bitwiseAnd(previousOnlineMask, currentOnlineMask))))
      f.set('tmpDissolve', 0n)
      f.doubleBranch(f.equal(s.get('pendingBack'), 1n), () => {
        s.set('pendingBack', 0n)
        f.set('tmpDissolve', 1n)
        dReason.set(1n)
      }, () => {})
      f.doubleBranch(f.greaterThan(leaving.value, 0n), () => {
        const keep = f.subtraction(65535n, leaving.value)
        s.set('leaveMask', 0n)
        s.set('soloMask', f.bitwiseAnd(s.get('soloMask'), keep))
        s.set('specMask', f.bitwiseAnd(s.get('specMask'), keep))
        s.set('nextRoundMask', f.bitwiseAnd(s.get('nextRoundMask'), keep))
        s.set('pendingJoinMask', f.bitwiseAnd(s.get('pendingJoinMask'), keep))
        const departing = f.localVariable('int')
        departing.set(f.bitwiseAnd(s.get('partMask'), leaving.value))
        f.doubleBranch(f.greaterThan(departing.value, 0n), () => {
          R.ordRemoveMask(f, s, departing.value)
          f.finiteLoop(1n, 16n, (pid: any) => {
            const bit = R.bitOf(f, pid)
            f.doubleBranch(R.containsBit(f, departing.value, bit), () => {
              R.leaveParticipant(f, s, pid, bit)
            }, () => {})
          })
        }, () => {})
      }, () => {})
      // 4) PLAY 60s 准备闸
      f.doubleBranch(f.equal(s.get('stage'), R.ST_PLAY), () => {
        const pm = s.get('partMask')
        const allReady = f.logicalAndOperation(
          f.greaterThan(pm, 0n),
          f.logicalAndOperation(
            f.greaterThanOrEqualTo(s.get('nPlayers'), 2n),
            f.equal(f.bitwiseAnd(s.get('readyMask'), pm), pm)))
        f.doubleBranch(allReady, () => {
          s.set('stage', R.ST_RUN)
          s.set('left', 0n)
        }, () => {
          f.doubleBranch(f.lessThanOrEqualTo(s.get('left'), 1n), () => {
            f.set('tmpDissolve', 1n)
            dReason.set(2n)
          }, () => {
            s.set('left', f.subtraction(s.get('left'), 1n))
          })
        })
      }, () => {})
      // 5) 单点解散（pendingBack 回厅 / 离场致空或 PLAY<2 / PLAY 超时）
      f.doubleBranch(f.equal(f.get('tmpDissolve'), 1n), () => {
        const reason = dReason.value
        R.dissolve(s)
        f.doubleBranch(f.equal(reason, 2n), () => {
          s.set('timeout', R.TO_PLAY)
        }, () => {})
      }, () => {})
      // 6) 只缓存 60.c 和 62.b..e。判键在离场/解散之后；七项输入相同且
      // 三项共享计数与已发布的低 12 位相符，才可复用。其余字段每拍实时读取。
      const part = s.get('partMask'), spec = s.get('specMask'), solo = s.get('soloMask')
      const pending = s.get('pendingJoinMask'), lo = s.get('modeLo'), hi = s.get('modeHi')
      const sameMembers = f.logicalAndOperation(
        f.logicalAndOperation(f.equal(previousOnlineMask, currentOnlineMask), f.equal(f.get('lastPart'), part)),
        f.logicalAndOperation(f.equal(f.get('lastSpec'), spec), f.equal(f.get('lastSolo'), solo)))
      const sameVotes = f.logicalAndOperation(f.equal(f.get('lastPending'), pending),
        f.logicalAndOperation(f.equal(f.get('lastLo'), lo), f.equal(f.get('lastHi'), hi)))
      const totals = f.addition(f.addition(s.get('coopVotes'), f.leftShiftOperation(s.get('pvpVotes'), 4n)),
        f.leftShiftOperation(s.get('nPlayers'), 8n))
      const sameCounts = f.equal(f.bitwiseAnd(f.get('counts'), 4095n), totals)
      if (f.logicalNotOperation(f.logicalAndOperation(sameMembers, f.logicalAndOperation(sameVotes, sameCounts)))) {
        s.set('nPlayers', 0n)
        s.set('coopVotes', 0n); s.set('pvpVotes', 0n)
        // 成员编码仍按 pid 升序，不能依赖在线列表的返回次序；保留尚未在线的候补计数。
        const occupied = f.localVariable('int')
        occupied.set(f.bitwiseOr(f.bitwiseOr(part, spec), f.bitwiseOr(pending, currentOnlineMask)))
        f.finiteLoop(1n, 16n, (pid: any) => {
          const bit = R.bitOf(f, pid)
          f.doubleBranch(R.containsBit(f, occupied.value, bit), () => {
            const inPart = R.containsBit(f, part, bit)
            const inSpec = R.containsBit(f, spec, bit)
            f.doubleBranch(inPart, () => {
              s.set('nPlayers', f.addition(s.get('nPlayers'), 1n))
              R.loadPick(f, lo, hi, pid, pickValue)
              f.doubleBranch(f.equal(pickValue.value, 1n), () => {
                s.set('coopVotes', f.addition(s.get('coopVotes'), 1n))
              }, () => {
                f.doubleBranch(f.equal(pickValue.value, 2n), () => {
                  s.set('pvpVotes', f.addition(s.get('pvpVotes'), 1n))
                }, () => {})
              })
            }, () => {})
            f.doubleBranch(inSpec, () => {
              nSpectators.set(f.addition(nSpectators.value, 1n))
            }, () => {})
            f.doubleBranch(R.containsBit(f, pending, bit), () => {
              pendingJoinCount.set(f.addition(pendingJoinCount.value, 1n))
            }, () => {})
            f.doubleBranch(R.containsBit(f, currentOnlineMask, bit), () => {
              tmpAct.set(0n)
              f.doubleBranch(inPart, () => {
                tmpAct.set(2n)
              }, () => {
                f.doubleBranch(inSpec, () => {
                  tmpAct.set(3n)
                }, () => {
                  f.doubleBranch(R.containsBit(f, solo, bit), () => {
                    tmpAct.set(1n)
                  }, () => {})
                })
              })
              const entry = f.bitwiseOr(pid, f.leftShiftOperation(tmpAct.value, 5n))
              const nm = nMembers.value
              const memberShift = f.multiplication(f.moduloOperation(nm, 4n), 7n)
              f.doubleBranch(f.lessThan(nm, 4n), () => {
                memB.set(f.addition(memB.value, f.leftShiftOperation(entry, memberShift)))
              }, () => {
                f.doubleBranch(f.lessThan(nm, 8n), () => {
                  memC.set(f.addition(memC.value, f.leftShiftOperation(entry, memberShift)))
                }, () => {
                  f.doubleBranch(f.lessThan(nm, 12n), () => {
                    memD.set(f.addition(memD.value, f.leftShiftOperation(entry, memberShift)))
                  }, () => {
                    memE.set(f.addition(memE.value, f.leftShiftOperation(entry, memberShift)))
                  })
                })
              })
              nMembers.set(f.addition(nm, 1n))
            }, () => {})
          }, () => {})
        })
        f.set('membersB', memB.value); f.set('membersC', memC.value)
        f.set('membersD', memD.value); f.set('membersE', memE.value)
        // totals 是数据连线而非 JS 值，循环完成之后在这里重新读取三项计数。
        f.set('counts', f.addition(f.addition(totals, f.leftShiftOperation(nSpectators.value, 12n)),
          f.addition(f.leftShiftOperation(nMembers.value, 17n), f.leftShiftOperation(pendingJoinCount.value, 22n))))
        f.set('lastSpec', spec); f.set('lastSolo', solo); f.set('lastPending', pending)
        f.set('lastLo', lo); f.set('lastHi', hi); f.set('lastPart', part)
      }
      const coopVoteCount = s.get('coopVotes')
      const pvpVoteCount = s.get('pvpVotes')
      // VOTE：票和>0 时 mode 跟随票数（pvp>coop 才对抗）；START 用此 mode
      f.doubleBranch(f.equal(s.get('stage'), R.ST_VOTE), () => {
        f.doubleBranch(f.greaterThan(f.addition(coopVoteCount, pvpVoteCount), 0n), () => {
          f.doubleBranch(f.greaterThan(pvpVoteCount, coopVoteCount), () => {
            s.set('mode', 1n)
          }, () => {
            s.set('mode', 0n)
          })
        }, () => {})
      }, () => {})
      // ordLo 已是 players 槽 0..5 的连续 30bit；ordHi 已是槽 6..7 的 10bit。
      // 8) 打包快照
      metaB.set(f.addition(
        f.addition(
          f.addition(
            f.addition(
              f.addition(
                f.addition(s.get('matchId'), f.leftShiftOperation(s.get('round'), 5n)),
                f.leftShiftOperation(s.get('stage'), 10n)),
              f.leftShiftOperation(s.get('mode'), 13n)),
            f.leftShiftOperation(s.get('host'), 14n)),
          f.leftShiftOperation(s.get('left'), 19n)),
        f.leftShiftOperation(s.get('timeout'), 25n)))
      metaC.set(f.get('counts'))
      f.doubleBranch(f.greaterThanOrEqualTo(s.get('stage'), R.ST_PLAY), () => {
        flagsV.set(1n)
      }, () => {
        flagsV.set(0n)
      })
      f.set('version', f.addition(f.moduloOperation(f.get('version'), R.V_MASK), 1n))
      const publishedVersion = f.get('version')
      const outbox = f.localVariable('int')
      outbox.set(f.bitwiseOr(s.get('oRMask'), f.bitwiseOr(s.get('oIMask'), s.get('oEMask'))))
      // 9) 广播：k 顺序固定为 60..63、66、64、65；门控和 payload 字段直接发送。
      f.listIterationLoop(players, (p: any) => {
        const pidP = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
        const playerBit = R.bitOf(f, pidP)
        guidMask.set(0n)
        f.doubleBranch(f.queryIfAchievementIsCompleted(p, 7n), () => {
          guidMask.set(f.bitwiseOr(guidMask.value, 1n))
        }, () => {})
        f.doubleBranch(f.queryIfAchievementIsCompleted(p, 8n), () => {
          guidMask.set(f.bitwiseOr(guidMask.value, 2n))
        }, () => {})
        f.doubleBranch(f.queryIfAchievementIsCompleted(p, 9n), () => {
          guidMask.set(f.bitwiseOr(guidMask.value, 4n))
        }, () => {})
        f.sendSignalToClientScript('tetris_mp_msg', p, 0n, 0n, R.S_META,
          publishedVersion, metaB.value, metaC.value, s.get('readyMask'),
          s.get('restartMask'), s.get('backMask'), s.get('nextRoundMask'))
        f.sendSignalToClientScript('tetris_mp_msg', p, 0n, 0n, R.S_PLAYERS,
          publishedVersion, s.get('ordLo'), s.get('ordHi'), 0n, 0n, 0n, 0n)
        f.sendSignalToClientScript('tetris_mp_msg', p, 0n, 0n, R.S_MEMBERS,
          publishedVersion, f.get('membersB'), f.get('membersC'), f.get('membersD'), f.get('membersE'), 0n, 0n)
        f.sendSignalToClientScript('tetris_mp_msg', p, 0n, 0n, R.S_AUX,
          publishedVersion, s.get('pendingJoinMask'), s.get('lastTeamMask'),
          flagsV.value, guidMask.value, 0n, 0n)
        // 0 表示无收件人；先排除无效 pid，避免拿 0 做位测试。
        f.doubleBranch(f.greaterThan(outbox.value, 0n), () => {
          f.doubleBranch(f.logicalAndOperation(f.greaterThan(pidP, 0n), f.lessThanOrEqualTo(pidP, R.MAX_PID)), () => {
            f.doubleBranch(f.equal(s.get('oRMask'), pidP), () => {
              f.sendSignalToClientScript('tetris_mp_msg', p, 0n, 0n, 66n,
                s.get('oRA'), s.get('oRB'), s.get('oRC'), 0n, 0n, 0n, 0n)
            }, () => {})
            f.doubleBranch(R.containsBit(f, s.get('oIMask'), playerBit), () => {
              const inviter = s.get('oIWho')
              f.sendSignalToClientScript('tetris_mp_msg', p, inviter, 0n, 64n,
                s.get('oIId'), inviter, s.get('oIKind'), s.get('oIMid'),
                R.INV_TTL, s.get('oIScope'), s.get('oIG'))
            }, () => {})
            f.doubleBranch(R.containsBit(f, s.get('oEMask'), playerBit), () => {
              f.sendSignalToClientScript('tetris_mp_msg', p, 0n, 0n, 65n,
                s.get('oEId'), s.get('oEStatus'), s.get('oEBy'), 0n, 0n, 0n, s.get('oEG'))
            }, () => {})
          }, () => {})
        }, () => {})
      })
      // 即便在线列表为空，也只在迭代完成口消费本拍的三个槽并更新在线基线。
      R.resetOut(s)
      f.set('lastOnlineMask', currentOnlineMask)
      f.printString('room-tick')
      R.writeBridge(f, s)
    }
  })

export default graph
