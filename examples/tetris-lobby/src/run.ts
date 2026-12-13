// 俄罗斯方块「多人对局」服务端节点图 **B = 对局图**（地图 hl 1073741834，v2.0 拆分，2026-12-10）
//
// 拆图背景与 A/B 分工见 graph.ts 头注释：A（_GSTS_lobby / 1073741827）只做 VOTE/SEAT/READY，
// 本文件 B（g.server id 1073741826 / name _GSTS_run，挂同一关卡实体 1094713345）
// 只做 COUNT(4)/PLAY(5)/RUN(6)/SETTLE(7) + 联机中继。
//
// 跨图交接（唯一通道 = 玩家实体自定义变量 tetris_lobby_state/_seats/_seats_hi，
// 客户端本来就在轮询这三个字 ⇒ 客户端协议零改动）：
//   · B 在 active=0 时每拍轮询玩家变量（src/shared/handoff.ts）：
//       读到 stage==COUNT(4) ⇒ A 已完成「全员就绪、倒计时 3 秒」的交接
//       ⇒ 从字里解出 mode/players/secsLeft/version/seatLo/seatHi，初始化本图、active=1。
//   · B 回大厅（again/back/leave 双方同意/PLAY 超时）⇒ 写一次 VOTE 状态字（mode=0/票=0/
//     座位=0/ready=0/secsLeft=20）、清本图、active=0；A 轮询到 VOTE 后重新接手。
// B 自己不处理 VOTE/SEAT/READY（A 掌管），也不写 tetris_lobby_me（A 已写过，玩家号不变）。
//
// 本图职责（与旧单图逐条等价）：
//   · COUNT：3 秒倒计时 → PLAY（T_PLAY=60，就绪闸）→ RUN（readyCount>=activePairs）。
//     每拍写三个位打包变量（waiting 位恒 0：载入门闩只在 A 的 VOTE 存在）。
//   · 监听 tetris_mp_msg：kind=20 且 RUN ⇒ SETTLE；其余包原样转发给其他玩家
//     （10 个 int，客户端→服务端→其余玩家的中继通道，本图只转发不解析）。
//   · 动作：playready(4) 逐人就绪位；again(6)/back(7) SETTLE 后回 VOTE；
//     leave(10) 多人投票回大厅（第一位广播 kind=22，第二位不同玩家同意才回）。
//   · 自己的定时器：boot 'tetris_run_boot' 3s + tick 'tetris_run_tick' 1Hz。
//     ⚠ 定时器事件按实体广播（同实体还挂着 A 与结算图），只认自己的 timerName。
//
// 白盒规格 = workspace/tetris/tests-lua/mp_server_model.lua（两边规则必须同轮改）。
// 位布局唯一真源 = workspace/tetris/lua/tetris/core_seatwire.lua；常量/打包/座位/交接在 shared/*。
import { g } from 'genshin-ts/runtime/core'
import { str } from 'genshin-ts/runtime/value'
import { Signal } from './resources/signals.js'
import {
  BOOT_SEC, KIND_AGAIN, KIND_BACK, KIND_LEAVE, KIND_LEAVE_CANCEL, KIND_LEAVE_REJECT,
  KIND_PLAY_READY,
  MP_KIND_LEAVE_REQ, MP_KIND_SETTLE, S_COUNT, S_PLAY, S_RUN, S_SETTLE, S_VOTE, T_COUNT, T_PLAY,
  T_VOTE, TICK_SEC, TIMER_RUN_BOOT, TIMER_RUN_TICK
} from './shared/constants.js'
import { decodeFrame, pollHandoff } from './shared/handoff.js'
import { clearReady, deriveActivePairs, recomputePairs, toggleReady } from './shared/seat.js'
import { bumpVersion, writePlayerVars } from './shared/wire.js'

/** 回大厅（VOTE）的公共重置（拆图去重：again/back/leave/PLAY 超时 4 处共用一份）。 */
function resetRunToVote(f: any) {
  f.set('runStage', S_VOTE)
  f.set('mode', 0n)
  f.set('secsLeft', T_VOTE)
  f.set('seatLo', 0n)
  f.set('seatHi', 0n)
  f.set('fullPairs', 0n)
  f.set('leaveReq', 0n)
  f.set('leaveRej', 0n)
  f.set('againReq', 0n)
  f.set('leaveCount', 0n)
  f.set('leaveRejCount', 0n)
  clearReady(f)
}

const graph = g
  .server({
    id: 1073741826,
    name: '_GSTS_run',
    variables: {
      // runStage 与 A 的 stage 分开取名：两图不共享变量，名字独立便于日志/读图区分。
      runStage: 0n,      // 0=未开局；4=COUNT 5=PLAY 6=RUN 7=SETTLE；1=VOTE 表示已写回大厅字
      mode: 0n,
      players: 0n,
      secsLeft: 0n,
      version: 0n,
      seatLo: 0n,
      seatHi: 0n,
      readyLo: 0n,       // PLAY 阶段复用为「我准备好了」位（逐槽）
      readyHi: 0n,
      readyMask: 0n,
      readyCount: 0n,
      fullPairs: 0n,
      activePairs: 1n,
      active: 0n,        // 1 = 本图掌管对局；0 = 等 A 交过来的 COUNT 字
      who: 0n,
      whoSeen: 0n,
      leaveReq: 0n,      // v2.3 回大厅投票 = **同意位图**：第 (玩家号-1) 位 = 该玩家已同意（16 位）
      againReq: 0n,      // SETTLE 重开全员同意位图：第 (玩家号-1) 位 = 已同意（16 位）
      againCount: 0n,   // 当前在场玩家中已同意重开的人数
      displayCoop: 0n,  // coop wire 输出，SETTLE 有重开票时显示 againCount
      leaveRej: 0n,      // v2.3 回大厅投票 = **拒绝位图**：拒绝过半 ⇒ 请求作废（少数服从多数）
      leaveCount: 0n,    // 每拍由 tick 数出的同意人数（在场玩家范围内），下发给客户端显示「同意 X」
      leaveRejCount: 0n, // 每拍数出的拒绝人数，下发给客户端显示「拒绝 Y」
      hoState: 0n,       // 跨图交接：从玩家实体读回的 state 字（A 写的那份）
      hoSeats: 0n,
      hoSeatsHi: 0n,
    },
  })

  // 1 进关：等 3 秒再起心跳（与 A 同拍启动，各认各的定时器名）
  .on('whenEntityIsCreated', (_e: any, f: any) => {
    f.startTimer(f.getSelfEntity(), TIMER_RUN_BOOT, false, [BOOT_SEC])
  })

  // 2 定时器：boot 初始化 + 1Hz 心跳（active 分支：对局 tick / 交接轮询）
  .on('whenTimerIsTriggered', (evt: any, f: any) => {
    // ⚠ 定时器事件是实体级派发：A 的 tetris_lobby_tick、结算图的 tetris_boot 等也会进到这里。
    // 只认本图自己的两个定时器名（v1.1 首版写成 if(boot) else{tick} 就被结算图定时器抢跑过）。
    if (f.equal(evt.timerName, new str(TIMER_RUN_BOOT))) {
      // 进关=新会话：图变量会随存档持久化，必须显式清掉 active，否则上一局残留会让本图抢舞台。
      f.set('active', 0n)
      f.set('runStage', 0n)
      f.set('mode', 0n)
      f.set('players', 0n)
      f.set('secsLeft', 0n)
      f.set('version', 0n)
      f.set('seatLo', 0n)
      f.set('seatHi', 0n)
      f.set('readyLo', 0n)
      f.set('readyHi', 0n)
      f.set('readyMask', 0n)
      f.set('readyCount', 0n)
      f.set('fullPairs', 0n)
      f.set('activePairs', 1n)
      f.set('who', 0n)
      f.set('whoSeen', 0n)
      f.set('leaveReq', 0n)
      f.set('againReq', 0n)
      f.set('againCount', 0n)
      f.set('leaveRej', 0n)
      f.set('leaveCount', 0n)
      f.set('leaveRejCount', 0n)
      f.set('hoState', 0n)
      f.set('hoSeats', 0n)
      f.set('hoSeatsHi', 0n)
      f.printString('run-boot')
      f.startTimer(f.getSelfEntity(), TIMER_RUN_TICK, true, [TICK_SEC])
    }
    if (f.equal(evt.timerName, new str(TIMER_RUN_TICK))) {
      const players = f.getListOfPlayerEntitiesOnTheField()
      const nPlayers = f.getListLength(players)
      f.set('players', nPlayers)

      // ===== 交接轮询（active=0：等 A 把「全员就绪 + COUNT 3 秒」的字交过来）=====
      f.doubleBranch(f.equal(f.get('active'), 0n), () => {
        pollHandoff(f, players)
        const d = decodeFrame(f)
        f.doubleBranch(f.equal(d.stage, S_COUNT), () => {
          f.set('runStage', S_COUNT)
          f.set('mode', d.mode)
          f.set('players', d.players)
          f.set('secsLeft', d.secsLeft)
          f.set('version', d.version)
          f.set('seatLo', d.seatLo)
          f.set('seatHi', d.seatHi)
          // activePairs 推导（与 A 共用 shared/seat.ts 的 deriveActivePairs）：
          // 1v1（mode=1 且 2 人）= 2 个 solo 对；其余（合作/旧对抗，旧公式 clamp(players/2,1,1)）恒 1。
          deriveActivePairs(f)
          clearReady(f)
          f.set('leaveReq', 0n)
          f.set('againReq', 0n)
          f.set('againCount', 0n)
          f.set('active', 1n)
          f.printString('run-enter')
        }, () => {})
      }, () => {})

      // ===== 对局 tick（active=1）=====
      f.doubleBranch(f.equal(f.get('active'), 1n), () => {
        recomputePairs(f)
        // v2.3 回大厅投票（用户 2026-12-10「看到同意和拒绝的实时人数，超过半数认为同意，少数服从多数」）：
        // 两个 16 位位图各数一遍在场玩家，**同意过半 ⇒ 回大厅；拒绝过半 ⇒ 请求作废**。
        // 判据放 tick 的原因：信号里只有自报 seat，只有 tick 拿得到在场玩家列表。
        f.set('leaveCount', 0n)
        f.set('leaveRejCount', 0n)
        f.set('againCount', 0n)
        f.listIterationLoop(players, (p: any) => {
          const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
          f.doubleBranch(
            f.logicalAndOperation(f.greaterThanOrEqualTo(pid, 1n), f.lessThanOrEqualTo(pid, 16n)),
            () => {
              const bit = f.leftShiftOperation(1n, f.subtraction(pid, 1n))
              f.doubleBranch(f.equal(f.bitwiseAnd(f.get('againReq'), bit), bit), () => {
                f.set('againCount', f.addition(f.get('againCount'), 1n))
              }, () => {})
              f.doubleBranch(f.equal(f.bitwiseAnd(f.get('leaveReq'), bit), bit), () => {
                f.set('leaveCount', f.addition(f.get('leaveCount'), 1n))
              }, () => {})
              f.doubleBranch(f.equal(f.bitwiseAnd(f.get('leaveRej'), bit), bit), () => {
                f.set('leaveRejCount', f.addition(f.get('leaveRejCount'), 1n))
              }, () => {})
            },
            () => {}
          )
        })
        // coop wire 输出在 SETTLE 有重开票时显示同意人数；leaveCount 保留多数判定原值。
        f.set('displayCoop', f.get('leaveCount'))
        f.doubleBranch(f.greaterThan(f.get('againReq'), 0n), () => {
          f.set('displayCoop', f.get('againCount'))
        }, () => {})
        f.doubleBranch(
          f.logicalAndOperation(
            f.equal(f.get('runStage'), S_SETTLE),
            f.logicalAndOperation(
              f.greaterThan(f.get('players'), 0n),
              f.equal(f.get('againCount'), f.get('players')))),
          () => {
            f.set('runStage', S_PLAY)
            f.set('secsLeft', T_PLAY)
            f.set('againReq', 0n)
            f.set('leaveCount', 0n)
            clearReady(f)
            bumpVersion(f)
            f.printString('run->play-again')
          },
          () => {}
        )
        // 通过：同意人数 * 2 > 在场人数（16 人局 9 票通过；2 人局仍需 2 票）
        f.doubleBranch(
          f.logicalAndOperation(
            f.greaterThan(f.get('leaveReq'), 0n),
            f.logicalAndOperation(
              f.greaterThanOrEqualTo(f.get('players'), 2n),
              f.greaterThan(f.multiplication(f.get('leaveCount'), 2n), f.get('players')))),
          () => {
            resetRunToVote(f)
            bumpVersion(f)
            f.printString('run->vote-leave')
          },
          () => {}
        )
        // 否决：拒绝人数 * 2 > 在场人数 ⇒ 清两个位图（请求作废，面板由 leavePending 归 0 收起）
        f.doubleBranch(
          f.logicalAndOperation(
            f.greaterThan(f.get('leaveRej'), 0n),
            f.logicalAndOperation(
              f.greaterThanOrEqualTo(f.get('players'), 2n),
              f.greaterThan(f.multiplication(f.get('leaveRejCount'), 2n), f.get('players')))),
          () => {
            f.set('leaveReq', 0n)
            f.set('leaveRej', 0n)
            f.set('leaveCount', 0n)
            f.set('leaveRejCount', 0n)
            bumpVersion(f)
            f.printString('run-leave-rejected')
          },
          () => {}
        )
        const stage = f.get('runStage')
        const left = f.get('secsLeft')
        if (f.equal(stage, S_COUNT)) {
          if (f.lessThanOrEqualTo(left, 1n)) {
            f.set('runStage', S_PLAY)
            f.set('secsLeft', T_PLAY)
            clearReady(f)
            bumpVersion(f)
            f.printString('run->play')
          } else {
            f.set('secsLeft', f.subtraction(left, 1n))
          }
        }
        if (f.equal(stage, S_PLAY)) {
          // 就绪闸：全员（每对两位）在游玩界面按「我准备好了」才真正开打
          if (f.greaterThanOrEqualTo(f.get('readyCount'), f.get('activePairs'))) {
            f.set('runStage', S_RUN)
            f.set('secsLeft', 0n)
            bumpVersion(f)
            f.printString('run->run')
          } else if (f.lessThanOrEqualTo(left, 1n)) {
            // 60s 没等到 ⇒ 回大厅 VOTE（本拍写 VOTE 字后让出舞台）
            resetRunToVote(f)
            bumpVersion(f)
            f.printString('run->vote-play-timeout')
          } else {
            f.set('secsLeft', f.subtraction(left, 1n))
          }
        }
        // RUN：等中继通道的 SETTLE 上报；SETTLE：等客户端 AGAIN/BACK/LEAVE。

        // ===== 每拍写玩家变量（三个字，位布局与 A 完全同一套；waiting 位恒 0）=====
        // v2.1：leavePending（seatHi bit30）= 有未决回大厅请求。客户端面板状态由这一位单一驱动：
        //   0→1 对方弹出确认面板；1→0（自己发起过）等待面板自动收起并提示「请求已取消/被拒绝」。
        // 不另开中继 kind=23 的原因：每开一个 sendSignalToClientScript 复合实例约 +300 展开节点，
        // 而「取消」只需要一个布尔位。
        writePlayerVars(f, players, {
          stage: f.get('runStage'),
          mode: f.get('mode'),
          // v2.3：PLAY/RUN/SETTLE 阶段把大厅票数字段借给回大厅投票计数（客户端 decode 的 votes.coop/pvp）；
          // 大厅 VOTE 阶段这两个字段才是真票数，但对局阶段大厅屏已关闭，不会互串。
          coop: f.takeSmallerValue(f.get('displayCoop'), 15n),
          pvp: f.takeSmallerValue(f.get('leaveRejCount'), 15n),
          players: f.get('players'),
          readyMask: f.get('readyMask'),
          secsLeft: f.get('secsLeft'),
          version: f.get('version'),
          seatLo: f.get('seatLo'),
          againPending: f.takeSmallerValue(f.get('againReq'), 1n),
          seatHi: f.get('seatHi'),
          readyLo: f.get('readyLo'),
          readyHi: f.get('readyHi'),
          waiting: 0n,
          leavePending: f.takeSmallerValue(
            f.addition(f.get('leaveReq'), f.get('leaveRej')), 1n)
        }, false)
        f.printString('run-tick')

        // ===== 回大厅交接完成：本拍已写 VOTE 字 ⇒ 让出舞台（A 轮询到 VOTE 后接手）=====
        f.doubleBranch(f.lessThan(f.get('runStage'), S_COUNT), () => {
          f.set('active', 0n)
        }, () => {})
      }, () => {})
    }
  })

  // 3 对局动作（kind/arg/seat）——B 只处理 PLAY_READY / AGAIN / BACK / LEAVE
  .onSignal(Signal.tetris_lobby_action, (evt: any, f: any) => {
    const kind = evt.params.kind
    // 动作发送者身份（内联，不拆 helper）：客户端自报 seat（1..16）→ 反查实体 → 校验在场。
    // ⚠ 与 A 同一条约束：helper 内分支 join 会得到多条同出口入边（GSTS-DUPLICATE-EXEC-INPUT），
    // 身份解析必须内联在 handler 体（转换作用域）里。
    const seatP = evt.params.seat
    f.set('who', 0n)
    if (f.logicalAndOperation(f.greaterThan(seatP, 0n), f.lessThanOrEqualTo(seatP, 16n))) {
      if (f.queryIfEntityIsOnTheField(f.queryEntityByGuid(f.getPlayerGuidByPlayerId(seatP)))) {
        f.set('who', seatP)
        if (f.lessThan(f.get('whoSeen'), 3n)) {
          f.set('whoSeen', f.addition(f.get('whoSeen'), 1n))
          f.printString('run-who-seat')
        }
      }
    }
    const who = f.get('who')
    if (f.equal(who, 0n)) {
      // v2.1：PLAY_READY 单独一条 —— 对局屏「我准备好了」没生效时要能区分
      // 「动作没到（客户端）」与「到了但 seat 解析失败（身份）」。printString 只能常量，按 kind 分桶。
      f.doubleBranch(f.equal(kind, KIND_PLAY_READY), () => {
        f.printString('run-ready-nobody')
      }, () => {
        f.printString('run-action-nobody')
      })
    } else {
      // ---- 对局屏「我准备好了」（PLAY 阶段）----
      if (f.equal(kind, KIND_PLAY_READY)) {
        if (f.logicalAndOperation(f.equal(f.get('active'), 1n),
          f.equal(f.get('runStage'), S_PLAY))) {
          toggleReady(f, who, 'run-playready')
          bumpVersion(f)
        } else {
          f.printString('run-playready-ignored')
        }
      }
      // ---- SETTLE 重开需全员各同意一次；回主页（kind=7）仍回大厅重置。----
      if (f.equal(kind, KIND_AGAIN)) {
        if (f.logicalAndOperation(f.equal(f.get('active'), 1n),
          f.logicalAndOperation(f.equal(f.get('runStage'), S_SETTLE),
            f.logicalAndOperation(f.equal(f.get('leaveReq'), 0n),
              f.equal(f.get('leaveRej'), 0n))))) {
          const again = f.get('againReq')
          const myAgainBit = f.leftShiftOperation(1n, f.subtraction(who, 1n))
          f.doubleBranch(
            f.equal(f.bitwiseAnd(again, myAgainBit), myAgainBit),
            () => { f.printString('run-again-duplicate') },
            () => {
              f.set('againReq', f.bitwiseOr(again, myAgainBit))
              bumpVersion(f)
              f.printString('run-again-consent')
            }
          )
        } else {
          f.printString('run-again-ignored')
        }
      }
      if (f.equal(kind, KIND_BACK)) {
        if (f.logicalAndOperation(f.equal(f.get('active'), 1n),
          f.equal(f.get('runStage'), S_SETTLE))) {
          resetRunToVote(f)
          bumpVersion(f)
          f.printString('run->vote-back')
        } else {
          f.printString('run-back-ignored')
        }
      }
      // ---- 多人回大厅投票（v2.3，2026-12-10 用户「看到同意和拒绝的实时人数，超过半数认为同意，
      //      少数服从多数」）----
      // 两个 16 位位图（leaveReq=同意 / leaveRej=拒绝），第 (玩家号-1) 位 = 该玩家已表态：
      //   · KIND_LEAVE(10)        同意：置同意位；两个位图都空时这一票就是"发起"（广播 kind=22）
      //   · KIND_LEAVE_REJECT(11) 拒绝：置拒绝位（可换票：清自己的同意位）
      //   · KIND_LEAVE_CANCEL(12) 撤回：清空两个位图（请求消失）
      // 过半判据在 tick（同意*2 > players ⇒ 回 VOTE；拒绝*2 > players ⇒ 请求作废），
      // 因为只有 tick 拿得到在场玩家列表。计数经 state 的 coop/pvp 4 位字段下发（见 writePlayerVars）。
      if (f.equal(kind, KIND_LEAVE)) {
        const canLeave = f.logicalAndOperation(
          f.logicalAndOperation(f.equal(f.get('active'), 1n), f.equal(f.get('againReq'), 0n)),
          f.logicalOrOperation(
            f.logicalOrOperation(f.equal(f.get('runStage'), S_COUNT),
              f.equal(f.get('runStage'), S_PLAY)),
            f.logicalOrOperation(f.equal(f.get('runStage'), S_RUN),
              f.equal(f.get('runStage'), S_SETTLE))))
        if (canLeave) {
          const lr = f.get('leaveReq')
          const lrR = f.get('leaveRej')
          const myBit = f.leftShiftOperation(1n, f.subtraction(who, 1n))
          f.doubleBranch(
            f.equal(f.bitwiseAnd(lr, myBit), myBit),
            () => { f.printString('run-leave-ignored') },
            () => {
              // 换票：之前点过拒绝 ⇒ 先清拒绝位
              f.doubleBranch(f.equal(f.bitwiseAnd(lrR, myBit), myBit), () => {
                f.set('leaveRej', f.subtraction(lrR, myBit))
              }, () => {})
              f.set('leaveReq', f.bitwiseOr(lr, myBit))
              bumpVersion(f)
              f.doubleBranch(f.logicalAndOperation(f.equal(lr, 0n), f.equal(lrR, 0n)), () => {
                // 两个位图都空 ⇒ 这一票是"发起"：打点 + 广播 kind=22（from=发起者，客户端弹面板）
                f.printString('run-leave-req')
                f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
                  const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
                  f.doubleBranch(f.logicalNotOperation(f.equal(pid, who)), () => {
                    f.sendSignalToClientScript('tetris_mp_msg', p, who, 0n, MP_KIND_LEAVE_REQ,
                      who, 0n, 0n, 0n, 0n, 0n, 0n)
                  }, () => {})
                })
              }, () => {
                f.printString('run-leave-agree')
              })
            }
          )
        } else {
          f.printString('run-leave-ignored')
        }
      }
      // ---- 拒绝回大厅（kind=11）：少数服从多数里的"反对票" ----
      if (f.equal(kind, KIND_LEAVE_REJECT)) {
        const canLeaveR = f.logicalAndOperation(
          f.logicalAndOperation(f.equal(f.get('active'), 1n), f.equal(f.get('againReq'), 0n)),
          f.logicalOrOperation(
            f.logicalOrOperation(f.equal(f.get('runStage'), S_COUNT),
              f.equal(f.get('runStage'), S_PLAY)),
            f.logicalOrOperation(f.equal(f.get('runStage'), S_RUN),
              f.equal(f.get('runStage'), S_SETTLE))))
        if (canLeaveR) {
          const lrA = f.get('leaveReq')
          const lrR2 = f.get('leaveRej')
          const myBitR = f.leftShiftOperation(1n, f.subtraction(who, 1n))
          f.doubleBranch(
            f.logicalAndOperation(f.equal(lrA, 0n), f.equal(lrR2, 0n)),
            () => { f.printString('run-leave-reject-none') },   // 没人发起时拒绝无意义
            () => {
              f.doubleBranch(
                f.equal(f.bitwiseAnd(lrR2, myBitR), myBitR),
                () => { f.printString('run-leave-ignored') },     // 已经拒绝过
                () => {
                  // 换票：之前点过同意 ⇒ 先清同意位
                  f.doubleBranch(f.equal(f.bitwiseAnd(lrA, myBitR), myBitR), () => {
                    f.set('leaveReq', f.subtraction(lrA, myBitR))
                  }, () => {})
                  f.set('leaveRej', f.bitwiseOr(lrR2, myBitR))
                  bumpVersion(f)
                  f.printString('run-leave-reject')
                }
              )
            }
          )
        } else {
          f.printString('run-leave-ignored')
        }
      }
      // ---- 撤回回大厅请求（kind=12）：清空两个位图，两端面板由 leavePending 归 0 自动收起 ----
      if (f.equal(kind, KIND_LEAVE_CANCEL)) {
        const lrC = f.get('leaveReq')
        const lrRC = f.get('leaveRej')
        f.doubleBranch(f.greaterThan(f.get('againReq'), 0n), () => {
          f.set('againReq', 0n)
          f.set('againCount', 0n)
          bumpVersion(f)
          f.printString('run-again-cancel')
        }, () => {
          f.doubleBranch(
            f.logicalAndOperation(
              f.equal(f.get('active'), 1n),
              f.logicalNotOperation(f.equal(f.addition(lrC, lrRC), 0n))),
            () => {
              f.set('leaveReq', 0n)
              f.set('leaveRej', 0n)
              bumpVersion(f)
              f.printString('run-leave-cancel')
            },
            () => {
              f.printString('run-leave-cancel-none')
            }
          )
        })
      }
    }
  })

  // 4 联机中继：客户端 → 服务端 → 其他玩家（10 个 int 原样转发）+ kind=20 推进 SETTLE
  .onSignal(Signal.tetris_mp_msg, (evt: any, f: any) => {
    const from = evt.params.from   // 信任客户端自报的 from（仅用于转发排除与结算判定）
    const seq = evt.params.seq
    const kind = evt.params.kind
    const a = evt.params.a
    const b = evt.params.b
    const c = evt.params.c
    const d = evt.params.d
    const e = evt.params.e
    const h = evt.params.f
    const i = evt.params.g
    f.doubleBranch(
      f.logicalAndOperation(f.equal(kind, MP_KIND_SETTLE),
        f.logicalAndOperation(f.equal(f.get('active'), 1n),
          f.equal(f.get('runStage'), S_RUN))),
      () => {
        f.set('runStage', S_SETTLE)
        f.set('secsLeft', 0n)
        bumpVersion(f)
        f.printString('run->settle')
      },
      () => {}
    )
    f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
      const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
      f.doubleBranch(
        f.logicalNotOperation(f.equal(pid, from)),
        () => {
          f.sendSignalToClientScript('tetris_mp_msg', p, from, seq, kind, a, b, c, d, e, h, i)
        },
        () => {}
      )
    })
  })

export default graph
