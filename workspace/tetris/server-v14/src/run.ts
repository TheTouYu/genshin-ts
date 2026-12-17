// workspace/tetris v14 比赛/社交/教学验收转发图 B（_GSTS_run / 1073741826）— task-8 版
// 无房间状态机；读 A 写进玩家实体自定义变量桥（state/seats/seats_hi/me），按最终座次 ord 推导队伍与角色：
//   state  = matchId[0,5) round[5,10) stage[10,13) mode[13,14) host[14,19) timeout[19,21) nPlayers[21,25)
//   seats  = ordLo（槽 0..5 各 5bit）；seats_hi = ordHi（槽 6..7，bits0..9）| specMask<<10
//   ord 顺序 = 服务端权威座次（START 按 teamPref/rolePref 排好）；partMask=ord 非零项；team1=ord 前 n1 项
//   （mode=0 全队1；mode=1 n1=floor(n/2)）；队内相对位偶数=行动手、奇数=旋转手、奇数尾/1v1=全控。
// 职责：30/31→仅 host；32/33/36/20→参赛+观战（host 发）；53(e=round)→69 仅同队参赛者；54→70 全房其他在线；
//       40 HELLO→68；38 GUIDE_DONE 多人验收（SETTLE+timeout=0+角色匹配+c==round→成就 7/8/9；单机由 A 处理）。
// 20 字段：a=matchId,b=round,c=winner|reason<<2|board<<5,d=reason,e=score1,f=score2,g=at10（原样转发）。
import { g } from 'genshin-ts/runtime/core'
import { str } from 'genshin-ts/runtime/value'
import { Signal } from './resources/signals.js'
import * as R from './shared/room.js'

const V_STATE = R.V_STATE
const V_SEATS = R.V_SEATS
const V_SEATS_HI = R.V_SEATS_HI

const graph = g
  .server({
    id: 1073741826,
    name: '_GSTS_run',
    variables: {
      bState: 0n, bSeats: 0n, bSeatsHi: 0n, bPart: 0n, bSpec: 0n, bTeam1: 0n, bOnline: 0n,
      bMatch: 0n, bRound: 0n, bStage: 0n, bMode: 0n, bHost: 0n, bTimeout: 0n, bN: 0n, bN1: 0n,
      bRank: 0n, bWhoRank: -1n, bPid: 0n, bM: 0n, bR: 0n, bRole: 0n, bSolo: 0n, bN2: 0n, bRk2: 0n,
      who: 0n,
      oSend: 0n, oMask: 0n, oFrom: 0n, oSeq: 0n, oKind: 0n,
      oA: 0n, oB: 0n, oC: 0n, oD: 0n, oE: 0n, oF: 0n, oG: 0n
    },
  })
  .onSignal(Signal.tetris_mp_msg, (evt: any, f: any) => {
    const kind = evt.params.kind
    const fromP = evt.params.from
    // 39 请求实名单。仅回给在场的请求端，姓名和编号都从同一在场实体读取。
    // 不信任客户端提交的字符串，也不在 1 Hz 快照中逐人广播。
    if (f.equal(kind, 39n)) {
      if (f.logicalAndOperation(f.greaterThan(fromP, 0n), f.lessThanOrEqualTo(fromP, R.MAX_PID))) {
        const recipient = f.queryEntityByGuid(f.getPlayerGuidByPlayerId(fromP))
        if (f.queryIfEntityIsOnTheField(recipient)) {
          f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (subject: any) => {
            const subjectId = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(subject))
            f.sendSignalToClientScript(Signal.tetris_lobby_name, recipient, subjectId, f.getPlayerNickname(subject))
          })
        }
      }
    }
    const pa = evt.params.a
    const pb = evt.params.b
    const pc = evt.params.c
    const pd = evt.params.d
    const pe = evt.params.e
    const pf = evt.params.f
    const pg = evt.params.g
    const isBKind = f.logicalOrOperation(
      f.logicalOrOperation(
        f.logicalAndOperation(f.greaterThanOrEqualTo(kind, 30n), f.lessThanOrEqualTo(kind, 36n)),
        f.equal(kind, R.K_END_REPORT)),
      f.logicalOrOperation(
        f.logicalOrOperation(f.equal(kind, 53n), f.equal(kind, 54n)),
        f.logicalOrOperation(f.equal(kind, R.K_HELLO), f.equal(kind, R.K_GUIDE_DONE))))
    if (isBKind) {
      f.set('oSend', 0n); f.set('oMask', 0n); f.set('oFrom', 0n); f.set('oSeq', 0n); f.set('oKind', 0n)
      f.set('oA', 0n); f.set('oB', 0n); f.set('oC', 0n); f.set('oD', 0n)
      f.set('oE', 0n); f.set('oF', 0n); f.set('oG', 0n)
      f.set('who', 0n)
      if (f.logicalAndOperation(f.greaterThan(fromP, 0n), f.lessThanOrEqualTo(fromP, R.MAX_PID))) {
        if (f.queryIfEntityIsOnTheField(f.queryEntityByGuid(f.getPlayerGuidByPlayerId(fromP)))) {
          f.set('who', fromP)
        }
      }
      if (f.greaterThan(f.get('who'), 0n)) {
        const who = f.get('who')
        const wbit = R.bitOf(f, who)
        // ===== 读桥（所有在线玩家同值；me 不参与路由）=====
        // state=matchId[0,5) round[5,10) stage[10,13) mode[13,14) host[14,19) timeout[19,21) soloMask[0..9]@21..30
        // seats=ordLo[0..29] | solo bit10 @30 ; seats_hi=ordHi[0..9] | specMask@10..25 | solo[11..15]@26..30
        f.set('bState', 0n); f.set('bSeats', 0n); f.set('bSeatsHi', 0n); f.set('bOnline', 0n)
        f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
          const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
          f.doubleBranch(f.logicalAndOperation(f.greaterThan(pid, 0n), f.lessThanOrEqualTo(pid, R.MAX_PID)), () => {
            f.set('bOnline', f.bitwiseOr(f.get('bOnline'), R.bitOf(f, pid)))
            f.set('bState', f.getCustomVariable(p, new str(V_STATE)).asType('int'))
            f.set('bSeats', f.getCustomVariable(p, new str(V_SEATS)).asType('int'))
            f.set('bSeatsHi', f.getCustomVariable(p, new str(V_SEATS_HI)).asType('int'))
          }, () => {})
        })
        const st = f.get('bState')
        f.set('bMatch', f.bitwiseAnd(st, 31n))
        f.set('bRound', f.bitwiseAnd(f.rightShiftOperation(st, 5n), 31n))
        f.set('bStage', f.bitwiseAnd(f.rightShiftOperation(st, 10n), 7n))
        f.set('bMode', f.bitwiseAnd(f.rightShiftOperation(st, 13n), 1n))
        f.set('bHost', f.bitwiseAnd(f.rightShiftOperation(st, 14n), 31n))
        f.set('bTimeout', f.bitwiseAnd(f.rightShiftOperation(st, 19n), 3n))
        f.set('bSpec', f.bitwiseAnd(f.rightShiftOperation(f.get('bSeatsHi'), 10n), 65535n))
        f.set('bSolo', f.bitwiseOr(
          f.bitwiseAnd(f.rightShiftOperation(st, 21n), 1023n),
          f.bitwiseOr(
            f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(f.get('bSeats'), 30n), 1n), 10n),
            f.leftShiftOperation(f.bitwiseAnd(f.rightShiftOperation(f.get('bSeatsHi'), 26n), 31n), 11n))))
        // pass1：ord 解码 → partMask / whoRank / n=bRank
        f.set('bPart', 0n); f.set('bWhoRank', -1n); f.set('bRank', 0n)
        f.finiteLoop(0n, 7n, (k: any) => {
          f.doubleBranch(f.lessThan(k, 6n), () => {
            f.set('bPid', f.bitwiseAnd(f.rightShiftOperation(f.get('bSeats'), f.multiplication(k, 5n)), 31n))
          }, () => {
            f.set('bPid', f.bitwiseAnd(f.rightShiftOperation(f.get('bSeatsHi'), f.multiplication(f.subtraction(k, 6n), 5n)), 31n))
          })
          f.doubleBranch(f.logicalAndOperation(
            f.greaterThan(f.get('bPid'), 0n), f.lessThanOrEqualTo(f.get('bPid'), R.MAX_PID)), () => {
            const rk = f.get('bRank')
            f.set('bPart', f.bitwiseOr(f.get('bPart'), R.bitOf(f, f.get('bPid'))))
            f.doubleBranch(f.equal(f.get('bPid'), who), () => { f.set('bWhoRank', rk) }, () => {})
            f.set('bRank', f.addition(rk, 1n))
          }, () => {})
        })
        // n1 = 合作→n；对抗→floor(n/2)（n<2 取 n）
        f.set('bN1', f.get('bRank'))
        f.doubleBranch(f.equal(f.get('bMode'), 1n), () => {
          f.doubleBranch(f.lessThan(f.get('bRank'), 2n), () => { f.set('bN1', f.get('bRank')) }, () => {
            f.set('bN1', f.division(f.get('bRank'), 2n))
          })
        }, () => {})
        // pass2：team1 = ord 前 n1 项
        f.set('bTeam1', 0n); f.set('bRk2', 0n)
        f.finiteLoop(0n, 7n, (k: any) => {
          f.doubleBranch(f.lessThan(k, 6n), () => {
            f.set('bPid', f.bitwiseAnd(f.rightShiftOperation(f.get('bSeats'), f.multiplication(k, 5n)), 31n))
          }, () => {
            f.set('bPid', f.bitwiseAnd(f.rightShiftOperation(f.get('bSeatsHi'), f.multiplication(f.subtraction(k, 6n), 5n)), 31n))
          })
          f.doubleBranch(f.logicalAndOperation(
            f.greaterThan(f.get('bPid'), 0n), f.lessThanOrEqualTo(f.get('bPid'), R.MAX_PID)), () => {
            f.doubleBranch(f.lessThan(f.get('bRk2'), f.get('bN1')), () => {
              f.set('bTeam1', f.bitwiseOr(f.get('bTeam1'), R.bitOf(f, f.get('bPid'))))
            }, () => {})
            f.set('bRk2', f.addition(f.get('bRk2'), 1n))
          }, () => {})
        })

        // ===== 53 MARK → 69（同队参赛者，按 ord 的 team1）=====
        if (f.equal(kind, 53n)) {
          if (f.logicalAndOperation(
                f.logicalOrOperation(f.equal(f.get('bStage'), R.ST_PLAY), f.equal(f.get('bStage'), R.ST_RUN)),
                f.logicalAndOperation(R.hasBit(f, f.get('bPart'), who), f.equal(pe, f.get('bRound'))))) {
            f.doubleBranch(R.hasBit(f, f.get('bTeam1'), who), () => {
              f.set('oMask', f.bitwiseAnd(f.get('bTeam1'), f.subtraction(65535n, wbit)))
            }, () => {
              f.set('oMask', f.bitwiseAnd(f.get('bPart'), f.bitwiseAnd(f.subtraction(65535n, f.get('bTeam1')), f.subtraction(65535n, wbit))))
            })
            f.doubleBranch(f.greaterThan(f.get('oMask'), 0n), () => {
              f.set('oSend', 1n); f.set('oFrom', who); f.set('oKind', 69n)
              f.set('oA', who); f.set('oB', pa); f.set('oC', pb); f.set('oD', pc); f.set('oE', pd)
            }, () => {})
          }
        }
        // ===== 54 EMOTE → 70（所有其他在线者）=====
        if (f.equal(kind, 54n)) {
          f.set('oSend', 1n); f.set('oMask', f.subtraction(f.get('bOnline'), wbit)); f.set('oFrom', who)
          f.set('oKind', 70n); f.set('oA', who); f.set('oB', pa); f.set('oC', pb)
        }
        // ===== 40 HELLO → 68 NAME =====
        if (f.equal(kind, R.K_HELLO)) {
          f.set('oSend', 1n); f.set('oMask', f.subtraction(f.get('bOnline'), wbit)); f.set('oFrom', who)
          f.set('oKind', 68n)
          f.set('oA', pa); f.set('oB', pb); f.set('oC', pc); f.set('oD', pd)
          f.set('oE', pe); f.set('oF', pf); f.set('oG', pg)
        }
        // ===== 比赛包 30..36 =====
        if (f.logicalAndOperation(
              f.greaterThanOrEqualTo(kind, 30n), f.lessThanOrEqualTo(kind, 36n))) {
          if (f.logicalAndOperation(
                f.equal(f.get('bStage'), R.ST_RUN),
                f.logicalAndOperation(f.equal(pa, f.get('bMatch')), f.equal(pb, f.get('bRound'))))) {
            if (f.equal(kind, 30n)) {
              if (f.logicalAndOperation(R.hasBit(f, f.get('bPart'), who),
                    f.logicalNotOperation(f.equal(who, f.get('bHost'))))) {
                f.set('oSend', 1n); f.set('oMask', R.bitOf(f, f.get('bHost')))
                f.set('oFrom', who); f.set('oSeq', evt.params.seq); f.set('oKind', kind)
                f.set('oA', pa); f.set('oB', pb); f.set('oC', pc); f.set('oD', pd)
                f.set('oE', pe); f.set('oF', pf); f.set('oG', pg)
              }
            }
            if (f.equal(kind, 31n)) {
              if (f.logicalAndOperation(
                    f.logicalOrOperation(R.hasBit(f, f.get('bPart'), who), R.hasBit(f, f.get('bSpec'), who)),
                    f.logicalNotOperation(f.equal(who, f.get('bHost'))))) {
                f.set('oSend', 1n); f.set('oMask', R.bitOf(f, f.get('bHost')))
                f.set('oFrom', who); f.set('oSeq', evt.params.seq); f.set('oKind', kind)
                f.set('oA', pa); f.set('oB', pb); f.set('oC', pc); f.set('oD', pd)
                f.set('oE', pe); f.set('oF', pf); f.set('oG', pg)
              }
            }
            if (f.logicalOrOperation(
                  f.logicalOrOperation(f.equal(kind, 32n), f.equal(kind, 33n)),
                  f.equal(kind, 36n))) {
              if (f.equal(who, f.get('bHost'))) {
                f.set('oSend', 1n)
                f.set('oMask', f.bitwiseAnd(f.bitwiseOr(f.get('bPart'), f.get('bSpec')), f.subtraction(65535n, wbit)))
                f.set('oFrom', who); f.set('oSeq', evt.params.seq); f.set('oKind', kind)
                f.set('oA', pa); f.set('oB', pb); f.set('oC', pc); f.set('oD', pd)
                f.set('oE', pe); f.set('oF', pf); f.set('oG', pg)
              }
            }
          }
        }
        // ===== 20 END 上报（host；match/round 匹配；RUN|SETTLE 均广播，A 首次 RUN→SETTLE）=====
        if (f.equal(kind, R.K_END_REPORT)) {
          if (f.logicalAndOperation(
                f.equal(who, f.get('bHost')),
                f.logicalAndOperation(f.equal(pa, f.get('bMatch')), f.equal(pb, f.get('bRound'))))) {
            if (f.logicalOrOperation(f.equal(f.get('bStage'), R.ST_RUN), f.equal(f.get('bStage'), R.ST_SETTLE))) {
              f.set('oSend', 1n)
              f.set('oMask', f.bitwiseAnd(f.bitwiseOr(f.get('bPart'), f.get('bSpec')), f.subtraction(65535n, wbit)))
              f.set('oFrom', who); f.set('oSeq', evt.params.seq); f.set('oKind', kind)
              f.set('oA', pa); f.set('oB', pb); f.set('oC', pc); f.set('oD', pd)
              f.set('oE', pe); f.set('oF', pf); f.set('oG', pg)
            }
          }
        }
        // ===== 38 GUIDE_DONE：单机(a=1 & solo 位)→成就7；多人 SETTLE+timeout=0+c==round+按 ord 角色匹配→7/8/9 =====
        if (f.equal(kind, R.K_GUIDE_DONE)) {
          const ent = f.queryEntityByGuid(f.getPlayerGuidByPlayerId(who))
          if (f.logicalAndOperation(f.equal(pa, 1n), R.hasBit(f, f.get('bSolo'), who))) {
            R.grantAch(f, ent, 7n)
            f.printString('guide-ok-solo')
          } else {
            if (f.logicalAndOperation(
                  f.equal(f.get('bStage'), R.ST_SETTLE),
                  f.logicalAndOperation(
                    f.equal(f.get('bTimeout'), R.TO_NONE),
                    f.logicalAndOperation(f.equal(pc, f.get('bRound')),
                      f.logicalAndOperation(R.hasBit(f, f.get('bPart'), who),
                        f.greaterThanOrEqualTo(f.get('bWhoRank'), 0n)))))) {
              const rk = f.get('bWhoRank')
              const n = f.get('bRank')
              const n1 = f.get('bN1')
              f.doubleBranch(f.equal(f.get('bMode'), 0n), () => {
                f.set('bM', n); f.set('bR', rk)
              }, () => {
                f.doubleBranch(f.lessThan(rk, n1), () => {
                  f.set('bM', n1); f.set('bR', rk)
                }, () => {
                  f.set('bM', f.subtraction(n, n1)); f.set('bR', f.subtraction(rk, n1))
                })
              })
              f.set('bRole', 4n)
              f.doubleBranch(f.equal(f.moduloOperation(f.get('bR'), 2n), 0n), () => {
                f.set('bRole', 2n)
              }, () => {})
              f.doubleBranch(f.logicalAndOperation(
                f.equal(f.moduloOperation(f.get('bM'), 2n), 1n),
                f.equal(f.get('bR'), f.subtraction(f.get('bM'), 1n))), () => {
                f.set('bRole', 1n)
              }, () => {})
              if (f.equal(pa, f.get('bRole'))) {
                if (f.equal(pa, 1n)) { R.grantAch(f, ent, 7n) }
                if (f.equal(pa, 2n)) { R.grantAch(f, ent, 8n) }
                if (f.equal(pa, 4n)) { R.grantAch(f, ent, 9n) }
                f.printString('guide-ok-match')
              }
            }
          }
        }
      }
      // ===== relay（唯一 send 调用点）=====
      f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
        const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
        f.doubleBranch(f.logicalAndOperation(
          f.equal(f.get('oSend'), 1n),
          f.logicalAndOperation(f.greaterThan(pid, 0n), f.lessThanOrEqualTo(pid, R.MAX_PID))), () => {
          f.doubleBranch(R.hasBit(f, f.get('oMask'), pid), () => {
            f.sendSignalToClientScript('tetris_mp_msg', p,
              f.get('oFrom'), f.get('oSeq'), f.get('oKind'),
              f.get('oA'), f.get('oB'), f.get('oC'), f.get('oD'),
              f.get('oE'), f.get('oF'), f.get('oG'))
          }, () => {})
        }, () => {})
      })
    }
  })

export default graph
