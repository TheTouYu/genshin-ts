// B 与 A/C 同一关卡实体。仅按需读取 tr14_*；不再为每个包遍历全房找桥字。
// 路由依据：partMask 与 ord 由 A/C 同步维护；仅教学和同队标记需要解码座次。
//   ord 顺序 = 服务端权威座次（START 按 teamPref/rolePref 排好）；partMask=ord 非零项；team1=ord 前 n1 项
//   （mode=0 全队1；mode=1 n1=floor(n/2)）；队内相对位偶数=行动手、奇数=旋转手、奇数尾/1v1=全控。
// 职责：30/31→仅 host；32/33/36/20→参赛+观战（host 发）；53(e=round)→69 仅同队参赛者；54→70 全房其他在线；
//       40 HELLO→68；38 GUIDE_DONE 多人验收（SETTLE+timeout=0+角色匹配+c==round→成就 7/8/9；单机全控→7）。
// 20 字段：a=matchId,b=round,c=winner|reason<<2|board<<5,d=reason,e=score1,f=score2,g=at10（原样转发）。
import { g } from 'genshin-ts/runtime/core'
import { stateForEvent } from './shared/fields.js'
import { Signal } from './resources/signals.js'
import * as R from './shared/room.js'

const graph = g
  .server({
    id: 1073741826,
    name: '_GSTS_run',
    variables: {
      bTeam1: 0n, bN1: 0n, bWhoRank: -1n, bM: 0n, bR: 0n, bRole: 0n,
      who: 0n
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
    // 高频回执 58/59 不需评估整棵路由条件树。
    if (f.lessThanOrEqualTo(kind, 54n)) {
      const isBKind = f.logicalOrOperation(
        f.logicalOrOperation(
          f.logicalAndOperation(f.greaterThanOrEqualTo(kind, 30n), f.lessThanOrEqualTo(kind, 36n)),
          f.equal(kind, R.K_END_REPORT)),
        f.logicalOrOperation(
          f.logicalOrOperation(f.equal(kind, 53n), f.equal(kind, 54n)),
          f.logicalOrOperation(f.equal(kind, R.K_HELLO), f.equal(kind, R.K_GUIDE_DONE))))
      if (isBKind) {
        // 先路由，只在有收件人时打包；出箱仅在本次事件存活。
        const targets = f.localVariable('int', 0n)
        f.set('who', 0n)
        if (f.logicalAndOperation(f.greaterThan(fromP, 0n), f.lessThanOrEqualTo(fromP, R.MAX_PID))) {
          if (f.queryIfEntityIsOnTheField(f.queryEntityByGuid(f.getPlayerGuidByPlayerId(fromP)))) {
            f.set('who', fromP)
          }
        }
        if (f.greaterThan(f.get('who'), 0n)) {
          const who = f.get('who')
          const wbit = R.bitOf(f, who)
          const s = stateForEvent(f)
          const part = s.get('partMask')
          const stage = s.get('stage')
          const round = s.get('round')
          const host = s.get('host')
          const count = s.get('nPlayers')
          // 只在比赛的标记、结算的教学验收中需要座次；单机和大厅无须解码。
          const needTeam = f.logicalAndOperation(f.equal(kind, 53n),
            f.logicalOrOperation(f.equal(stage, R.ST_PLAY), f.equal(stage, R.ST_RUN)))
          const needRole = f.logicalAndOperation(f.equal(kind, R.K_GUIDE_DONE), f.equal(stage, R.ST_SETTLE))
          if (f.logicalOrOperation(needTeam, needRole)) {
            f.set('bWhoRank', -1n); f.set('bTeam1', 0n)
            f.doubleBranch(f.logicalAndOperation(f.equal(s.get('mode'), 1n), f.greaterThanOrEqualTo(count, 2n)), () => {
              f.set('bN1', f.division(count, 2n))
            }, () => { f.set('bN1', count) })
            const slot = f.localVariable('int')
            f.finiteLoop(0n, 7n, (k: any) => {
              f.doubleBranch(f.lessThan(k, count), () => {
                R.slotVal(f, s, k, slot)
                f.doubleBranch(f.equal(slot.value, who), () => { f.set('bWhoRank', k) }, () => {})
                f.doubleBranch(f.logicalAndOperation(f.lessThan(k, f.get('bN1')), f.greaterThan(slot.value, 0n)), () => {
                  f.set('bTeam1', f.bitwiseOr(f.get('bTeam1'), R.bitOf(f, slot.value)))
                }, () => {})
              }, () => {})
            })
          }

          // ===== 53 MARK → 69（同队参赛者，按 ord 的 team1）=====
          if (f.equal(kind, 53n)) {
            if (f.logicalAndOperation(
                  f.logicalOrOperation(f.equal(stage, R.ST_PLAY), f.equal(stage, R.ST_RUN)),
                  f.logicalAndOperation(R.hasBit(f, part, who), f.equal(pe, round)))) {
              f.doubleBranch(R.hasBit(f, f.get('bTeam1'), who), () => {
                targets.set(f.bitwiseAnd(f.get('bTeam1'), f.subtraction(65535n, wbit)))
              }, () => {
                targets.set(f.bitwiseAnd(part, f.bitwiseAnd(f.subtraction(65535n, f.get('bTeam1')), f.subtraction(65535n, wbit))))
              })
            }
          }
          // 54 EMOTE 和 40 HELLO 都发给其他在线者。
          if (f.logicalOrOperation(f.equal(kind, 54n), f.equal(kind, R.K_HELLO))) {
            // 唯一发送循环已限定现场且 pid 有效，直接排除自己。
            targets.set(f.subtraction(65535n, wbit))
          }
          // ===== 比赛包 30..36 =====
          if (f.logicalAndOperation(
                f.greaterThanOrEqualTo(kind, 30n), f.lessThanOrEqualTo(kind, 36n))) {
            if (f.logicalAndOperation(
                  f.equal(stage, R.ST_RUN),
                  f.logicalAndOperation(f.equal(pa, s.get('matchId')), f.equal(pb, round)))) {
              if (f.equal(kind, 30n)) {
                if (f.logicalAndOperation(R.hasBit(f, part, who),
                      f.logicalNotOperation(f.equal(who, host)))) {
                  targets.set(R.bitOf(f, host))
                }
              }
              if (f.equal(kind, 31n)) {
                if (f.logicalAndOperation(
                      f.logicalOrOperation(R.hasBit(f, part, who), R.hasBit(f, s.get('specMask'), who)),
                      f.logicalNotOperation(f.equal(who, host)))) {
                  targets.set(R.bitOf(f, host))
                }
              }
              if (f.logicalOrOperation(
                    f.logicalOrOperation(f.equal(kind, 32n), f.equal(kind, 33n)),
                    f.equal(kind, 36n))) {
                if (f.equal(who, host)) {
                  targets.set(f.bitwiseAnd(f.bitwiseOr(part, s.get('specMask')), f.subtraction(65535n, wbit)))
                }
              }
            }
          }
          // ===== 20 END 上报（host；match/round 匹配；RUN|SETTLE 均广播，A 首次 RUN→SETTLE）=====
          if (f.equal(kind, R.K_END_REPORT)) {
            if (f.logicalAndOperation(
                  f.equal(who, host),
                  f.logicalAndOperation(f.equal(pa, s.get('matchId')), f.equal(pb, round)))) {
              if (f.logicalOrOperation(f.equal(stage, R.ST_RUN), f.equal(stage, R.ST_SETTLE))) {
                targets.set(f.bitwiseAnd(f.bitwiseOr(part, s.get('specMask')), f.subtraction(65535n, wbit)))
              }
            }
          }
          // ===== 38 GUIDE_DONE：单机(a=1 & solo 位)→成就7；多人 SETTLE+timeout=0+c==round+按 ord 角色匹配→7/8/9 =====
          if (f.equal(kind, R.K_GUIDE_DONE)) {
            const ent = f.queryEntityByGuid(f.getPlayerGuidByPlayerId(who))
            if (f.logicalAndOperation(f.equal(pa, 1n), R.hasBit(f, s.get('soloMask'), who))) {
              R.grantAch(f, ent, 7n)
              f.printString('guide-ok-solo')
            } else {
              if (f.logicalAndOperation(
                    f.equal(stage, R.ST_SETTLE),
                    f.logicalAndOperation(
                      f.equal(s.get('timeout'), R.TO_NONE),
                      f.logicalAndOperation(f.equal(pc, round),
                        f.logicalAndOperation(R.hasBit(f, part, who),
                          f.greaterThanOrEqualTo(f.get('bWhoRank'), 0n)))))) {
                const rk = f.get('bWhoRank')
                const n = count
                const n1 = f.get('bN1')
                f.doubleBranch(f.equal(s.get('mode'), 0n), () => {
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
        if (f.greaterThan(targets.value, 0n)) {
          const seq = f.localVariable('int', 0n)
          const outKind = f.localVariable('int')
          const a = f.localVariable('int')
          const b = f.localVariable('int')
          const c = f.localVariable('int')
          const d = f.localVariable('int', 0n)
          const e = f.localVariable('int', 0n)
          const tailF = f.localVariable('int', 0n)
          const tailG = f.localVariable('int', 0n)
          if (f.logicalOrOperation(f.equal(kind, 53n), f.equal(kind, 54n))) {
            a.set(f.get('who')); b.set(pa); c.set(pb)
            if (f.equal(kind, 53n)) {
              outKind.set(69n); d.set(pc); e.set(pd)
            } else {
              outKind.set(70n)
            }
          } else {
            // HELLO 改 kind、不带序号；比赛包和 END 原样转发。
            if (f.equal(kind, R.K_HELLO)) {
              outKind.set(68n)
            } else {
              outKind.set(kind); seq.set(evt.params.seq)
            }
            a.set(pa); b.set(pb); c.set(pc); d.set(pd); e.set(pe); tailF.set(pf); tailG.set(pg)
          }
          f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
            const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
            f.doubleBranch(f.logicalAndOperation(f.greaterThan(pid, 0n), f.lessThanOrEqualTo(pid, R.MAX_PID)), () => {
              f.doubleBranch(R.hasBit(f, targets.value, pid), () => {
                f.sendSignalToClientScript('tetris_mp_msg', p,
                  f.get('who'), seq.value, outKind.value, a.value, b.value, c.value, d.value,
                  e.value, tailF.value, tailG.value)
              }, () => {})
            }, () => {})
          })
        }
      }
    }
  })

export default graph
