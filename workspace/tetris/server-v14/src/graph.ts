// workspace/tetris v14 房间服务端图 A（_GSTS_lobby / 1073741827）— task-8 版
// 单房单场；A 权威管理：在线身份/活动、邀请 4 槽（逐人待回应 mask）、唯一场、VOTE(组票+选队选职责)
// → PLAY(60s 准备闸) → RUN → SETTLE（50 重开全员 / 51 回厅过半，PLAY/RUN/SETTLE 均可发）；20 END 上报。
// 座次/分队/职责：PICK 写入 mode/team/role 三张 2bit 图；START 时 arrangePlayers 生成 ord（排序权威）；
// 快照 players、A→B 桥、B 的队/职责/过滤全部按 ord；掉线/离场只移除本人并压缩 ord（保留其余相对座次，不重排）。
// 教学：A 只处理单机 38（soloMask & a=1 → 成就 7）；多人 38 由 B 图按最终座次角色验收。
// S→C：每 1Hz tick 广播 60/61/62/63 + 三类独立出箱 66/64/65（slot R/I/E，互不覆盖；同类型同秒仍可能覆盖，见 README）。
// 客户端契约 = lua/tetris/core_room.lua；A→B 桥布局见 shared/room.ts writeBridge。
import { g } from 'genshin-ts/runtime/core'
import { str } from 'genshin-ts/runtime/value'
import { Signal } from './resources/signals.js'
import * as R from './shared/room.js'

const graph = g
  .server({
    id: 1073741827,
    name: '_GSTS_lobby',
    variables: {
      matchId: 0n, round: 0n, stage: 0n, mode: 0n, host: 0n, left: 0n, timeout: 0n, version: 1n,
      lastMatchId: 0n, onlineMask: 0n, lastOnlineMask: 0n, leaveMask: 0n, pendingBack: 0n, tmpDissolve: 0n, partMask: 0n, specMask: 0n,
      soloMask: 0n, lastTeamMask: 0n, ordLo: 0n, ordHi: 0n, nPlayers: 0n, readyMask: 0n, restartMask: 0n, backMask: 0n,
      nextRoundMask: 0n, pendingJoinMask: 0n, coopVotes: 0n, pvpVotes: 0n, modeLo: 0n, modeHi: 0n, teamLo: 0n, teamHi: 0n,
      roleLo: 0n, roleHi: 0n, inv0: 0n, inv1: 0n, inv2: 0n, invTgt0: 0n, invTgt1: 0n, invTgt2: 0n,
      invTtl0: 0n, invTtl1: 0n, invTtl2: 0n, oRSend: 0n, oRMask: 0n, oRA: 0n, oRB: 0n, oRC: 0n,
      oRD: 0n, oISend: 0n, oIMask: 0n, oIWho: 0n, oIId: 0n, oIKind: 0n, oIMid: 0n, oIScope: 0n,
      oIG: 0n, oESend: 0n, oEMask: 0n, oEId: 0n, oEStatus: 0n, oEBy: 0n, oEG: 0n, sKind: 0n,
      tmpPick: 0n, tmpS: 0n, tmpWasHost: 0n, tmpDup: 0n, tmpFree: 0n, tmpInvFrom: 0n, tmpInvTgt: 0n, tmpSlotFound: 0n,
      tmpInvIdx: 0n, tmpOrdLo: 0n, tmpOrdHi: 0n, tmpOrdN: 0n, n1v: 0n, n2v: 0n, t1: 0n, t2: 0n,
      c1: 0n, c2: 0n, placedMask: 0n, rV: 0n, tmV: 0n, mV: 0n, anyOk: 0n, slotPref: 0n,
      selPid: 0n, selRank: 0n, candRank: 0n
    },
  })

  .on('whenEntityIsCreated', (_e: any, f: any) => {
    f.startTimer(f.getSelfEntity(), R.TIMER_BOOT, false, [R.BOOT_SEC])
  })

  .on('whenTimerIsTriggered', (evt: any, f: any) => {
    if (f.equal(evt.timerName, new str(R.TIMER_BOOT))) {
      f.set('matchId', 0n); f.set('round', 0n); f.set('stage', 0n); f.set('mode', 0n)
      f.set('host', 0n); f.set('left', 0n); f.set('timeout', 0n); f.set('version', 1n)
      f.set('lastMatchId', 0n); f.set('lastOnlineMask', 0n); f.set('leaveMask', 0n); f.set('pendingBack', 0n)
      f.set('partMask', 0n); f.set('specMask', 0n); f.set('soloMask', 0n); f.set('lastTeamMask', 0n)
      f.set('ordLo', 0n); f.set('ordHi', 0n); f.set('nPlayers', 0n)
      f.set('readyMask', 0n); f.set('restartMask', 0n); f.set('backMask', 0n)
      f.set('nextRoundMask', 0n); f.set('pendingJoinMask', 0n)
      f.set('modeLo', 0n); f.set('modeHi', 0n); f.set('teamLo', 0n); f.set('teamHi', 0n)
      f.set('roleLo', 0n); f.set('roleHi', 0n)
      f.set('invTtl0', 0n); f.set('invTtl1', 0n); f.set('invTtl2', 0n)
      f.set('oRSend', 0n); f.set('oISend', 0n); f.set('oESend', 0n)
      f.printString('room-boot')
      f.startTimer(f.getSelfEntity(), R.TIMER_TICK, true, [R.TICK_SEC])
    }
    if (f.equal(evt.timerName, new str(R.TIMER_TICK))) {
      const goneMask = f.localVariable('int')
      const dReason = f.localVariable('int')
      const nMembers = f.localVariable('int')
      const nSpectators = f.localVariable('int')
      const pendingJoinCount = f.localVariable('int')
      const tmpAct = f.localVariable('int')
      const metaB = f.localVariable('int')
      const metaC = f.localVariable('int')
      const flagsV = f.localVariable('int')
      const playB = f.localVariable('int')
      const playC = f.localVariable('int')
      const memB = f.localVariable('int')
      const memC = f.localVariable('int')
      const memD = f.localVariable('int')
      const memE = f.localVariable('int')
      const guidMask = f.localVariable('int')
      const sSend = f.localVariable('int')
      const sFrom = f.localVariable('int')
      const sA = f.localVariable('int')
      const sB = f.localVariable('int')
      const sC = f.localVariable('int')
      const sD = f.localVariable('int')
      const sE = f.localVariable('int')
      const sF = f.localVariable('int')
      const sG = f.localVariable('int')
      const players = f.getListOfPlayerEntitiesOnTheField()
      // 1) 在线掩码
      f.set('onlineMask', 0n)
      f.listIterationLoop(players, (p: any) => {
        const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
        f.doubleBranch(f.logicalAndOperation(f.greaterThan(pid, 0n), f.lessThanOrEqualTo(pid, R.MAX_PID)), () => {
          f.set('onlineMask', f.bitwiseOr(f.get('onlineMask'), R.bitOf(f, pid)))
        }, () => {})
      })
      // 2) 离线回收 + LEAVE（同一路径；掉线只移除本人并压缩 ord，不重排他人）
      goneMask.set(f.subtraction(f.get('lastOnlineMask'),
        f.bitwiseAnd(f.get('lastOnlineMask'), f.get('onlineMask'))))
      f.set('tmpDissolve', 0n)
      dReason.set(0n)
      f.doubleBranch(f.equal(f.get('pendingBack'), 1n), () => {
        f.set('pendingBack', 0n)
        f.set('tmpDissolve', 1n)
        dReason.set(1n)
      }, () => {})
      f.finiteLoop(1n, 16n, (pid: any) => {
        const gone = R.hasBit(f, goneMask.value, pid)
        const left = R.hasBit(f, f.get('leaveMask'), pid)
        f.doubleBranch(f.logicalOrOperation(gone, left), () => {
          const bit = R.bitOf(f, pid)
          f.set('leaveMask', R.clr16(f, f.get('leaveMask'), bit))
          f.set('soloMask', R.clr16(f, f.get('soloMask'), bit))
          f.set('specMask', R.clr16(f, f.get('specMask'), bit))
          f.set('nextRoundMask', R.clr16(f, f.get('nextRoundMask'), bit))
          f.set('pendingJoinMask', R.clr16(f, f.get('pendingJoinMask'), bit))
          f.doubleBranch(R.hasBit(f, f.get('partMask'), pid), () => {
            R.leaveParticipant(f, pid)
          }, () => {})
        }, () => {})
      })
      // 3) 邀请 TTL（过期清槽；不发 65，客户端按 ttl 本地过期；过期后应答→REJECT(46,7)）
      R.tickInv(f, 0); R.tickInv(f, 1); R.tickInv(f, 2)
      // 4) PLAY 60s 准备闸
      f.doubleBranch(f.equal(f.get('stage'), R.ST_PLAY), () => {
        const pm = f.get('partMask')
        const allReady = f.logicalAndOperation(
          f.greaterThan(pm, 0n),
          f.logicalAndOperation(
            f.greaterThanOrEqualTo(f.get('nPlayers'), 2n),
            f.equal(f.bitwiseAnd(f.get('readyMask'), pm), pm)))
        f.doubleBranch(allReady, () => {
          f.set('stage', R.ST_RUN)
          f.set('left', 0n)
        }, () => {
          f.doubleBranch(f.lessThanOrEqualTo(f.get('left'), 1n), () => {
            f.set('tmpDissolve', 1n)
            dReason.set(2n)
          }, () => {
            f.set('left', f.subtraction(f.get('left'), 1n))
          })
        })
      }, () => {})
      // 5) 单点解散（pendingBack 回厅 / 离场致空或 PLAY<2 / PLAY 超时）
      f.doubleBranch(f.equal(f.get('tmpDissolve'), 1n), () => {
        const reason = dReason.value
        R.dissolve(f)
        f.doubleBranch(f.equal(reason, 2n), () => {
          f.set('timeout', R.TO_PLAY)
        }, () => {})
      }, () => {})
      // 6) 计数 + 成员项 + 票数（nPlayers 在 tick 重算；handler 里维护增量）
      f.set('nPlayers', 0n); nMembers.set(0n); nSpectators.set(0n); pendingJoinCount.set(0n)
      f.set('coopVotes', 0n); f.set('pvpVotes', 0n)
      memB.set(0n); memC.set(0n); memD.set(0n); memE.set(0n)
      f.finiteLoop(1n, 16n, (pid: any) => {
        f.doubleBranch(R.hasBit(f, f.get('partMask'), pid), () => {
          f.set('nPlayers', f.addition(f.get('nPlayers'), 1n))
          R.loadPick(f, 'modeLo', 'modeHi', pid)
          f.doubleBranch(f.equal(f.get('tmpPick'), 1n), () => {
            f.set('coopVotes', f.addition(f.get('coopVotes'), 1n))
          }, () => {
            f.doubleBranch(f.equal(f.get('tmpPick'), 2n), () => {
              f.set('pvpVotes', f.addition(f.get('pvpVotes'), 1n))
            }, () => {})
          })
        }, () => {})
        f.doubleBranch(R.hasBit(f, f.get('specMask'), pid), () => {
          nSpectators.set(f.addition(nSpectators.value, 1n))
        }, () => {})
        f.doubleBranch(R.hasBit(f, f.get('pendingJoinMask'), pid), () => {
          pendingJoinCount.set(f.addition(pendingJoinCount.value, 1n))
        }, () => {})
        f.doubleBranch(R.hasBit(f, f.get('onlineMask'), pid), () => {
          tmpAct.set(0n)
          f.doubleBranch(R.hasBit(f, f.get('partMask'), pid), () => {
            tmpAct.set(2n)
          }, () => {
            f.doubleBranch(R.hasBit(f, f.get('specMask'), pid), () => {
              tmpAct.set(3n)
            }, () => {
              f.doubleBranch(R.hasBit(f, f.get('soloMask'), pid), () => {
                tmpAct.set(1n)
              }, () => {})
            })
          })
          const entry = f.bitwiseOr(pid, f.leftShiftOperation(tmpAct.value, 5n))
          const nm = nMembers.value
          f.doubleBranch(f.lessThan(nm, 4n), () => {
            memB.set(f.addition(memB.value, f.leftShiftOperation(entry, f.multiplication(nm, 7n))))
          }, () => {
            f.doubleBranch(f.lessThan(nm, 8n), () => {
              memC.set(f.addition(memC.value, f.leftShiftOperation(entry, f.multiplication(f.subtraction(nm, 4n), 7n))))
            }, () => {
              f.doubleBranch(f.lessThan(nm, 12n), () => {
                memD.set(f.addition(memD.value, f.leftShiftOperation(entry, f.multiplication(f.subtraction(nm, 8n), 7n))))
              }, () => {
                memE.set(f.addition(memE.value, f.leftShiftOperation(entry, f.multiplication(f.subtraction(nm, 12n), 7n))))
              })
            })
          })
          nMembers.set(f.addition(nm, 1n))
        }, () => {})
      })
      // VOTE：票和>0 时 mode 跟随票数（pvp>coop 才对抗）；START 用此 mode
      f.doubleBranch(f.equal(f.get('stage'), R.ST_VOTE), () => {
        f.doubleBranch(f.greaterThan(f.addition(f.get('coopVotes'), f.get('pvpVotes')), 0n), () => {
          f.doubleBranch(f.greaterThan(f.get('pvpVotes'), f.get('coopVotes')), () => {
            f.set('mode', 1n)
          }, () => {
            f.set('mode', 0n)
          })
        }, () => {})
      }, () => {})
      // 7) 按 ord 打包 players（槽 0..5 → playB，6..7 → playC）
      playB.set(0n); playC.set(0n)
      f.finiteLoop(0n, 7n, (k: any) => {
        R.slotVal(f, k)
        f.doubleBranch(f.lessThan(k, 6n), () => {
          playB.set(f.addition(playB.value,
            f.leftShiftOperation(f.get('tmpS'), f.multiplication(k, 5n))))
        }, () => {
          playC.set(f.addition(playC.value,
            f.leftShiftOperation(f.get('tmpS'), f.multiplication(f.subtraction(k, 6n), 5n))))
        })
      })
      // 8) 打包快照
      metaB.set(f.addition(
        f.addition(
          f.addition(
            f.addition(
              f.addition(
                f.addition(f.get('matchId'), f.leftShiftOperation(f.get('round'), 5n)),
                f.leftShiftOperation(f.get('stage'), 10n)),
              f.leftShiftOperation(f.get('mode'), 13n)),
            f.leftShiftOperation(f.get('host'), 14n)),
          f.leftShiftOperation(f.get('left'), 19n)),
        f.leftShiftOperation(f.get('timeout'), 25n)))
      metaC.set(f.addition(
        f.addition(
          f.addition(
            f.addition(
              f.addition(f.get('coopVotes'), f.leftShiftOperation(f.get('pvpVotes'), 4n)),
              f.leftShiftOperation(f.get('nPlayers'), 8n)),
            f.leftShiftOperation(nSpectators.value, 12n)),
          f.leftShiftOperation(nMembers.value, 17n)),
        f.leftShiftOperation(pendingJoinCount.value, 22n)))
      f.doubleBranch(f.greaterThanOrEqualTo(f.get('stage'), R.ST_PLAY), () => {
        flagsV.set(1n)
      }, () => {
        flagsV.set(0n)
      })
      const nextV = f.addition(f.get('version'), 1n)
      f.doubleBranch(f.greaterThan(nextV, R.V_MASK), () => {
        f.set('version', 1n)
      }, () => {
        f.set('version', nextV)
      })
      // 9) 广播：每玩家 60..63 + 三类出箱（k=4:66 / k=5:64 / k=6:65；唯一 send 调用点）
      f.listIterationLoop(players, (p: any) => {
        const pidP = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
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
        f.finiteLoop(0n, 6n, (k: any) => {
          sA.set(0n); sB.set(0n); sC.set(0n)
          sSend.set(1n)
          sFrom.set(0n)
          sD.set(0n)
          sE.set(0n); sF.set(0n); sG.set(0n)
          f.doubleBranch(f.equal(k, 0n), () => {
            f.set('sKind', R.S_META)
            sA.set(f.get('version')); sB.set(metaB.value); sC.set(metaC.value)
            sD.set(f.get('readyMask')); sE.set(f.get('restartMask')); sF.set(f.get('backMask')); sG.set(f.get('nextRoundMask'))
          }, () => {
            f.doubleBranch(f.equal(k, 1n), () => {
              f.set('sKind', R.S_PLAYERS)
              sA.set(f.get('version')); sB.set(playB.value); sC.set(playC.value)
            }, () => {
              f.doubleBranch(f.equal(k, 2n), () => {
                f.set('sKind', R.S_MEMBERS)
                sA.set(f.get('version')); sB.set(memB.value); sC.set(memC.value)
                sD.set(memD.value); sE.set(memE.value)
              }, () => {
                f.doubleBranch(f.equal(k, 3n), () => {
                  f.set('sKind', R.S_AUX)
                  sA.set(f.get('version')); sB.set(f.get('pendingJoinMask'))
                  sC.set(f.get('lastTeamMask')); sD.set(flagsV.value); sE.set(guidMask.value)
                }, () => {
                  f.doubleBranch(f.equal(k, 4n), () => {
                    f.doubleBranch(f.logicalAndOperation(
                      f.equal(f.get('oRSend'), 1n), R.hasBit(f, f.get('oRMask'), pidP)), () => {
                      f.set('sKind', 66n)
                      sA.set(f.get('oRA')); sB.set(f.get('oRB')); sC.set(f.get('oRC')); sD.set(f.get('oRD'))
                    }, () => { sSend.set(0n) })
                  }, () => {
                    f.doubleBranch(f.equal(k, 5n), () => {
                      f.doubleBranch(f.logicalAndOperation(
                        f.equal(f.get('oISend'), 1n), R.hasBit(f, f.get('oIMask'), pidP)), () => {
                        f.set('sKind', 64n)
                        sFrom.set(f.get('oIWho')); sB.set(f.get('oIWho'))
                        sA.set(f.get('oIId')); sC.set(f.get('oIKind')); sD.set(f.get('oIMid'))
                        sE.set(R.INV_TTL); sF.set(f.get('oIScope')); sG.set(f.get('oIG'))
                      }, () => { sSend.set(0n) })
                    }, () => {
                      f.doubleBranch(f.logicalAndOperation(
                        f.equal(f.get('oESend'), 1n), R.hasBit(f, f.get('oEMask'), pidP)), () => {
                        f.set('sKind', 65n)
                        sA.set(f.get('oEId')); sB.set(f.get('oEStatus')); sC.set(f.get('oEBy')); sG.set(f.get('oEG'))
                      }, () => { sSend.set(0n) })
                    })
                  })
                })
              })
            })
          })
          f.doubleBranch(f.equal(sSend.value, 1n), () => {
            f.sendSignalToClientScript('tetris_mp_msg', p,
              sFrom.value, 0n, f.get('sKind'), sA.value, sB.value,
              sC.value, sD.value, sE.value, sF.value, sG.value)
          }, () => {})
        })
      })
      f.set('oRSend', 0n); f.set('oISend', 0n); f.set('oESend', 0n)
      f.set('lastOnlineMask', f.get('onlineMask'))
      f.printString('room-tick')
      R.writeBridge(f)
    }
  })

  // 客户端消息（A 处理 38 单机 / 41-52 / 58/59 / 20；HELLO 40、比赛 30-33/36、53/54、多人 38 由 B 图处理）
  .onSignal(Signal.tetris_mp_msg, (evt: any, f: any) => {
    const kind = evt.params.kind
    const fromP = evt.params.from
    const pa = evt.params.a
    const pb = evt.params.b
    const pc = evt.params.c
    const pd = evt.params.d
    const pe = evt.params.e
    const isRoomKind = f.logicalOrOperation(
      f.logicalAndOperation(f.greaterThanOrEqualTo(kind, 41n), f.lessThanOrEqualTo(kind, 52n)),
      f.logicalOrOperation(
        f.logicalOrOperation(f.equal(kind, R.K_ACK), f.equal(kind, R.K_RESYNC)),
        f.equal(kind, R.K_END_REPORT)))
    if (isRoomKind) {
      const whoLv = f.localVariable('int')
      const invMask = f.localVariable('int')
      const tmpG = f.localVariable('int')
      const tmpG2 = f.localVariable('int')
      const tmpMv = f.localVariable('int')
      const tmpTP = f.localVariable('int')
      const tmpRP = f.localVariable('int')
      const tmpAgree = f.localVariable('int')
      R.resetOut(f)
      whoLv.set(0n)
      if (f.logicalAndOperation(f.greaterThan(fromP, 0n), f.lessThanOrEqualTo(fromP, R.MAX_PID))) {
        if (f.queryIfEntityIsOnTheField(f.queryEntityByGuid(f.getPlayerGuidByPlayerId(fromP)))) {
          whoLv.set(fromP)
        }
      }
      if (f.greaterThan(whoLv.value, 0n)) {
        const who = whoLv.value
        const bit = R.bitOf(f, who)
        // 预取读多写少的状态句柄（本 handler 只在各分支末尾写；需读新值的少数位置保留 f.get）
        const gMid = f.get('matchId')
        const gRound = f.get('round')
        const gStage = f.get('stage')
        const gHost = f.get('host')
        const gPart = f.get('partMask')
        const gNP = f.get('nPlayers')
        const gSpec = f.get('specMask')
        const gSolo = f.get('soloMask')
        const gOnline = f.get('onlineMask')
        const gLastTeam = f.get('lastTeamMask')

        // ===== 41 ACTIVITY =====
        if (f.equal(kind, R.K_ACTIVITY)) {
          if (f.equal(pa, 0n)) {
            f.set('soloMask', R.clr16(f, gSolo, bit))
          } else {
            if (f.logicalAndOperation(
                  f.logicalNotOperation(R.hasBit(f, gPart, who)),
                  f.logicalNotOperation(R.hasBit(f, gSpec, who)))) {
              f.set('soloMask', f.bitwiseOr(gSolo, bit))
            }
          }
        }

        // ===== 42 OPEN：唯一场；已有 match → 66 REJECT(42,1)（slot R 下一拍发），不改状态 =====
        if (f.equal(kind, R.K_OPEN)) {
          if (f.greaterThan(gMid, 0n)) {
            R.reject(f, who, R.K_OPEN, R.R_SECOND_MATCH, gMid, 0n)
                } else {
            const nm = f.addition(f.get('lastMatchId'), 1n)
            if (f.greaterThan(nm, 31n)) {
              f.set('lastMatchId', 1n)
            } else {
              f.set('lastMatchId', nm)
            }
            f.set('matchId', f.get('lastMatchId'))
            f.set('round', 1n)
            f.set('stage', R.ST_VOTE)
            if (f.equal(pa, 1n)) { f.set('mode', 1n) } else { f.set('mode', 0n) }
            f.set('host', who)
            f.set('left', 0n); f.set('timeout', 0n)
            f.set('partMask', bit); f.set('specMask', 0n)
            f.set('soloMask', R.clr16(f, gSolo, bit))
            f.set('readyMask', 0n); f.set('restartMask', 0n); f.set('backMask', 0n)
            f.set('nextRoundMask', 0n); f.set('pendingJoinMask', 0n)
            f.set('coopVotes', 0n); f.set('pvpVotes', 0n)
            f.set('modeLo', 0n); f.set('modeHi', 0n); f.set('teamLo', 0n); f.set('teamHi', 0n)
            f.set('roleLo', 0n); f.set('roleHi', 0n)
            f.set('nPlayers', 1n)
            f.set('ordLo', who); f.set('ordHi', 0n)
          }
        }

        // ===== 43 JOIN =====
        if (f.equal(kind, R.K_JOIN)) {
          if (f.logicalOrOperation(f.equal(gMid, 0n),
                f.logicalAndOperation(
                  f.logicalNotOperation(f.equal(pa, 0n)),
                  f.logicalNotOperation(f.equal(pa, gMid))))) {
            R.reject(f, who, R.K_JOIN, R.R_NO_MATCH, gMid, 0n)
          } else {
            f.set('soloMask', R.clr16(f, gSolo, bit))
            if (f.equal(pb, 1n)) {
              if (f.logicalAndOperation(
                    f.logicalNotOperation(R.hasBit(f, gPart, who)),
                    f.logicalNotOperation(R.hasBit(f, gSpec, who)))) {
                f.set('specMask', f.bitwiseOr(gSpec, bit))
              }
            } else {
              if (f.logicalNotOperation(R.hasBit(f, gPart, who))) {
                if (f.equal(gStage, R.ST_VOTE)) {
                  if (f.greaterThanOrEqualTo(gNP, R.MAX_N)) {
                    R.reject(f, who, R.K_JOIN, R.R_FULL, gMid, 0n)
                  } else {
                    f.set('specMask', R.clr16(f, gSpec, bit))
                    f.set('pendingJoinMask', R.clr16(f, f.get('pendingJoinMask'), bit))
                    f.set('partMask', f.bitwiseOr(gPart, bit))
                    R.ordAppend(f, who)
                    f.set('nPlayers', f.addition(gNP, 1n))
                  }
                } else {
                  f.set('specMask', f.bitwiseOr(gSpec, bit))
                  f.set('pendingJoinMask', f.bitwiseOr(f.get('pendingJoinMask'), bit))
                }
              }
            }
          }
        }

        // ===== 44 LEAVE：登记 leaveMask，下一拍 tick 统一离场（与掉线同路径；非成员置位也无害）=====
        if (f.equal(kind, R.K_LEAVE)) {
          if (f.logicalAndOperation(f.greaterThan(gMid, 0n),
                f.logicalOrOperation(f.equal(pa, 0n), f.equal(pa, gMid)))) {
            f.set('leaveMask', f.bitwiseOr(f.get('leaveMask'), bit))
          }
        }

        // ===== 45 INVITE：一条记录；目标掩码存 invTgt；64 走 slot I =====
        if (f.equal(kind, R.K_INVITE)) {
          if (f.logicalAndOperation(
                f.logicalNotOperation(f.equal(pc, 0n)),
                f.logicalNotOperation(f.equal(pc, gMid)))) {
            R.reject(f, who, R.K_INVITE, R.R_NO_MATCH, gMid, 0n)
          } else {
            invMask.set(0n)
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
            R.scanSlot(f, 0, pe); R.scanSlot(f, 1, pe); R.scanSlot(f, 2, pe)
            const idOk = f.logicalAndOperation(
              f.greaterThanOrEqualTo(pe, 1n), f.lessThanOrEqualTo(pe, 15n))
            if (f.logicalAndOperation(idOk,
                  f.logicalAndOperation(f.equal(f.get('tmpDup'), 0n),
                    f.logicalAndOperation(f.greaterThanOrEqualTo(f.get('tmpFree'), 0n),
                      f.greaterThan(invMask.value, 0n))))) {
              const pack = f.addition(pe, f.leftShiftOperation(who, 4n))
              f.doubleBranch(f.equal(f.get('tmpFree'), 0n), () => { R.setSlot(f, 0, pack, invMask.value) }, () => {})
              f.doubleBranch(f.equal(f.get('tmpFree'), 1n), () => { R.setSlot(f, 1, pack, invMask.value) }, () => {})
              f.doubleBranch(f.equal(f.get('tmpFree'), 2n), () => { R.setSlot(f, 2, pack, invMask.value) }, () => {})
              tmpG.set(0n)
              if (f.equal(pa, 1n)) { tmpG.set(pb) }
              R.inviteOut(f, invMask.value, who, pe, pd, gMid, pa, tmpG.value)
            } else {
              R.reject(f, who, R.K_INVITE, R.R_NOT_ALLOWED, gMid, 0n)
            }
          }
        }

        // ===== 46 INVITE_RESP：逐人应答；65 定向（slot E）；仅移除 responder；待回应=0 才清槽 =====
        if (f.equal(kind, R.K_INVITE_RESP)) {
          f.set('tmpSlotFound', 0n); f.set('tmpInvIdx', -1n); f.set('tmpInvTgt', 0n)
          R.findSlot(f, 0, pa); R.findSlot(f, 1, pa); R.findSlot(f, 2, pa)
          if (f.equal(f.get('tmpSlotFound'), 0n)) {
            R.reject(f, who, R.K_INVITE_RESP, R.R_INV_NOT_FOUND, gMid, 0n)
          } else {
            const iFrom = f.get('tmpInvFrom')
            const tgt = f.get('tmpInvTgt')
            if (f.equal(pb, 3n)) {
              if (f.equal(who, iFrom)) {
                R.clearByIdx(f, f.get('tmpInvIdx'))
                if (f.greaterThan(tgt, 0n)) {
                  R.inviteEndOut(f, tgt, pa, 3n, who, 1n)
                }
              } else {
                R.reject(f, who, R.K_INVITE_RESP, R.R_NOT_ALLOWED, gMid, 0n)
              }
            } else {
              if (R.hasBit(f, tgt, who)) {
                const nt = f.subtraction(tgt, bit)
                if (f.equal(nt, 0n)) {
                  R.clearByIdx(f, f.get('tmpInvIdx'))
                } else {
                  R.setTgtByIdx(f, f.get('tmpInvIdx'), nt)
                }
                tmpG.set(1n)
                if (f.equal(nt, 0n)) { tmpG.set(0n) }
                tmpG2.set(2n)
                if (f.equal(pb, 0n)) { tmpG2.set(1n) }
                R.inviteEndOut(f, f.bitwiseOr(R.bitOf(f, iFrom), bit), pa, tmpG2.value, who, tmpG.value)
                if (f.equal(pb, 1n)) {
                  f.set('soloMask', R.clr16(f, gSolo, bit))
                  if (f.greaterThan(gMid, 0n)) {
                    if (f.logicalAndOperation(f.equal(gStage, R.ST_VOTE),
                          f.logicalAndOperation(f.logicalNotOperation(R.hasBit(f, gPart, who)),
                            f.lessThan(gNP, R.MAX_N)))) {
                      f.set('specMask', R.clr16(f, gSpec, bit))
                      f.set('pendingJoinMask', R.clr16(f, f.get('pendingJoinMask'), bit))
                      f.set('partMask', f.bitwiseOr(gPart, bit))
                      R.ordAppend(f, who)
                      f.set('nPlayers', f.addition(gNP, 1n))
                    } else {
                      if (f.logicalNotOperation(R.hasBit(f, gPart, who))) {
                        f.set('specMask', f.bitwiseOr(gSpec, bit))
                        f.set('pendingJoinMask', f.bitwiseOr(f.get('pendingJoinMask'), bit))
                      }
                    }
                  }
                }
                if (f.equal(pb, 2n)) {
                  f.doubleBranch(f.logicalNotOperation(R.hasBit(f, gSolo, who)), () => {
                    f.set('pendingJoinMask', f.bitwiseOr(f.get('pendingJoinMask'), bit))
                  }, () => {})
                }
              } else {
                R.reject(f, who, R.K_INVITE_RESP, R.R_NOT_ALLOWED, gMid, 0n)
              }
            }
          }
        }

        // ===== 47 PICK：VOTE 内参赛者；写 modeVote + teamPref + rolePref（三者都参与服务端排序/分队）=====
        if (f.equal(kind, R.K_PICK)) {
          if (f.logicalAndOperation(
                f.greaterThan(gMid, 0n),
                f.logicalAndOperation(f.equal(gStage, R.ST_VOTE),
                  f.logicalAndOperation(f.equal(pa, gMid),
                    f.logicalAndOperation(f.equal(pe, gRound),
                      R.hasBit(f, gPart, who)))))) {
            tmpMv.set(0n)
            if (f.equal(pb, 0n)) { tmpMv.set(1n) }
            if (f.equal(pb, 1n)) { tmpMv.set(2n) }
            tmpTP.set(0n)
            if (f.logicalAndOperation(f.greaterThanOrEqualTo(pc, 1n), f.lessThanOrEqualTo(pc, 2n))) { tmpTP.set(pc) }
            tmpRP.set(0n)
            if (f.logicalAndOperation(f.greaterThanOrEqualTo(pd, 1n), f.lessThanOrEqualTo(pd, 2n))) { tmpRP.set(pd) }
            R.setPicks(f, who, tmpMv.value, tmpTP.value, tmpRP.value)
          }
        }

        // ===== 48 READY =====
        if (f.equal(kind, R.K_READY)) {
          if (f.logicalAndOperation(
                f.greaterThan(gMid, 0n),
                f.logicalAndOperation(f.equal(gStage, R.ST_PLAY),
                  f.logicalAndOperation(f.equal(pa, gMid),
                    f.logicalAndOperation(f.equal(pc, gRound),
                      R.hasBit(f, gPart, who)))))) {
            if (f.equal(pb, 1n)) {
              f.set('readyMask', f.bitwiseOr(f.get('readyMask'), bit))
            } else {
              f.set('readyMask', R.clr16(f, f.get('readyMask'), bit))
            }
            const pm = gPart
            if (f.logicalAndOperation(
                  f.greaterThan(pm, 0n),
                  f.logicalAndOperation(
                    f.greaterThanOrEqualTo(gNP, 2n),
                    f.equal(f.bitwiseAnd(f.get('readyMask'), pm), pm)))) {
              f.set('stage', R.ST_RUN)
              f.set('left', 0n)
            }
          }
        }

        // ===== 49 START：host 在 VOTE 定稿 → 并入 pendingJoin → 按 picks 排序/分队（ord）→ PLAY 60s =====
        if (f.equal(kind, R.K_START)) {
          if (f.logicalAndOperation(f.greaterThan(gMid, 0n),
                f.logicalAndOperation(f.equal(gStage, R.ST_VOTE), f.equal(who, gHost)))) {
            R.mergePending(f, false)
            if (f.greaterThanOrEqualTo(f.get('nPlayers'), 2n)) {
              if (f.greaterThan(f.addition(f.get('coopVotes'), f.get('pvpVotes')), 0n)) {
                if (f.greaterThan(f.get('pvpVotes'), f.get('coopVotes'))) {
                  f.set('mode', 1n)
                } else {
                  f.set('mode', 0n)
                }
              }
              R.arrangePlayers(f)
              f.set('stage', R.ST_PLAY); f.set('left', R.T_PLAY); f.set('readyMask', 0n)
              f.set('restartMask', 0n); f.set('backMask', 0n); f.set('timeout', 0n)
            }
          }
        }

        // ===== 50 RESTART：SETTLE 全员同意 → round+1、并入 pendingJoin/nextRound（追加到 ord 尾部）、PLAY =====
        if (f.equal(kind, R.K_RESTART)) {
          if (f.logicalAndOperation(
                f.greaterThan(gMid, 0n),
                f.logicalAndOperation(f.equal(gStage, R.ST_SETTLE),
                  f.logicalAndOperation(f.equal(pa, gMid),
                    f.logicalAndOperation(f.equal(pc, gRound),
                      R.hasBit(f, gPart, who)))))) {
            if (f.equal(pb, 1n)) {
              f.set('backMask', R.clr16(f, f.get('backMask'), bit))
              f.set('restartMask', f.bitwiseOr(f.get('restartMask'), bit))
            } else {
              f.set('restartMask', R.clr16(f, f.get('restartMask'), bit))
            }
            const pm = gPart
            if (f.logicalAndOperation(f.greaterThan(pm, 0n),
                  f.equal(f.bitwiseAnd(f.get('restartMask'), pm), pm))) {
              R.mergePending(f, true)
              if (f.greaterThanOrEqualTo(f.get('nPlayers'), 2n)) {
                const nr = f.addition(f.get('round'), 1n)
                if (f.greaterThan(nr, 31n)) { f.set('round', 1n) } else { f.set('round', nr) }
                f.set('stage', R.ST_PLAY); f.set('left', R.T_PLAY); f.set('readyMask', 0n)
                f.set('restartMask', 0n); f.set('backMask', 0n); f.set('timeout', 0n)
                if (f.logicalNotOperation(R.hasBit(f, f.get('partMask'), f.get('host')))) {
                  R.reassignHost(f)
                }
                f.printString('room->play-again')
              }
            }
          }
        }

        // ===== 51 BACK：PLAY/RUN/SETTLE；同意*2 > nPlayers 过半 → pendingBack（下一拍 tick 解散回厅）=====
        if (f.equal(kind, R.K_BACK)) {
          if (f.logicalAndOperation(
                f.greaterThan(gMid, 0n),
                f.logicalAndOperation(f.greaterThanOrEqualTo(gStage, R.ST_PLAY),
                  f.logicalAndOperation(f.equal(pa, gMid),
                    f.logicalAndOperation(f.equal(pc, gRound),
                      R.hasBit(f, gPart, who)))))) {
            if (f.equal(pb, 1n)) {
              f.set('restartMask', R.clr16(f, f.get('restartMask'), bit))
              f.set('backMask', f.bitwiseOr(f.get('backMask'), bit))
            } else {
              f.set('backMask', R.clr16(f, f.get('backMask'), bit))
            }
            tmpAgree.set(0n)
            f.finiteLoop(1n, 16n, (pid: any) => {
              f.doubleBranch(R.hasBit(f, f.get('backMask'), pid), () => {
                tmpAgree.set(f.addition(tmpAgree.value, 1n))
              }, () => {})
            })
            if (f.logicalAndOperation(
                  f.greaterThan(gNP, 0n),
                  f.greaterThan(f.multiplication(tmpAgree.value, 2n), gNP))) {
              f.set('pendingBack', 1n)
            }
          }
        }

        // ===== 52 NEXT_ROUND =====
        if (f.equal(kind, R.K_NEXT_ROUND)) {
          if (f.logicalAndOperation(
                f.greaterThan(gMid, 0n),
                f.logicalAndOperation(
                  f.logicalOrOperation(f.equal(pb, 0n), f.equal(pb, gMid)),
                  f.logicalAndOperation(f.equal(pc, gRound),
                    f.logicalNotOperation(R.hasBit(f, gPart, who)))))) {
            if (f.equal(pa, 1n)) {
              f.set('nextRoundMask', f.bitwiseOr(f.get('nextRoundMask'), bit))
            } else {
              f.set('nextRoundMask', R.clr16(f, f.get('nextRoundMask'), bit))
            }
          }
        }

        // ===== 20 END 上报（host & RUN & matchId/round；首次→SETTLE；重复/旧轮/非 host 丢弃）=====
        if (f.equal(kind, R.K_END_REPORT)) {
          if (f.logicalAndOperation(
                f.equal(gStage, R.ST_RUN),
                f.logicalAndOperation(f.equal(pa, gMid),
                  f.logicalAndOperation(f.equal(pb, gRound), f.equal(who, gHost))))) {
            f.set('stage', R.ST_SETTLE)
            f.set('left', 0n); f.set('timeout', 0n)
            f.set('restartMask', 0n); f.set('backMask', 0n)
            f.printString('run-end-ok')
          } else {
            f.printString('run-end-ignored')
          }
        }
      }
      R.writeBridge(f)
    }
  })

export default graph
