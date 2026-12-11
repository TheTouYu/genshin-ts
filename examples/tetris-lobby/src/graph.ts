// 俄罗斯方块「多人大厅」服务端节点图 **A = 开局图**（地图 hl 1073741834，v2.0 拆分，2026-12-10）
//
// 为什么拆成两张图（单图版本 _GSTS_lobby 1482 根节点 + 5 个内置复合实例 ≈ 3039 节点，
// 编辑器试玩校验报「节点图节点数超标 3039，最大值 3000」）：
//   A = graph.ts（本文件，g.server id 1073741827 / name _GSTS_lobby，挂关卡实体 1094713345）
//       只负责**开局**：阶段 VOTE(1)/SEAT(2)/READY(3)；动作 vote/claim/ready/force/ack。
//   B = run.ts（g.server id 1073741826 / name _GSTS_run，挂同一关卡实体）
//       只负责**对局**：阶段 COUNT(4)/PLAY(5)/RUN(6)/SETTLE(7)；动作 playready/again/back/leave；
//       监听 tetris_mp_msg 做中继 + 结算。
// 两图**不共享图变量**（图变量是每张图私有的），跨图事实一律走玩家实体自定义变量
//   tetris_lobby_state / _seats / _seats_hi（== 客户端本来就在轮询的三个字，协议零改动）。
//   交接协议见 src/shared/handoff.ts：A 每拍写 → B 轮询接手（stage==COUNT）→ B 回写 VOTE → A 接手。
//
// A 的阶段机（B 不再处理这些阶段）：
//   VOTE → SEAT（投票裁决：平票挂起，见下）→ READY（逐人就绪位）→ COUNT（交接给 B）
//   SEAT/READY 超时或掉座 → 回 VOTE；未开局（VOTE..READY）前新人进场 → 整局重置回 VOTE。
// 「全员就绪」当拍：stage=COUNT、secsLeft=3、clearReady、bumpVersion、print 'lobby->count'，
//   本拍写一次 COUNT 状态（客户端据此看到倒计时 3 秒），然后 active=0 —— 之后 A 每拍只做交接轮询，
//   把舞台交给 B（不再写玩家变量，避免和 B 抢同一份字）。
// A 的 tick 心跳保持 1Hz（active=0 时不干活，只轮询玩家变量）。
//
// 保留的关键规则（与白盒模型 workspace/tetris/tests-lua/mp_server_model.lua 同源，改一边必须改另一边）：
//   · 平票不自动开局：coopVotes==pvpVotes 且票和>0 ⇒ VOTE 不裁决；到点只重置倒计时 + print
//     'lobby-vote-tie-wait'，票保留可改。
//   · 全员 ACK 才开投票倒计时：ackMask 覆盖本拍 pmask 且人数>=2；等 ACK 时 secsLeft 冻结、
//     waitT 累加（第 1 拍 'lobby-wait-ack'），60 拍兜底（'lobby-ack-timeout'）。
//   · 1v1（2 人投对抗）：进 SEAT 每拍自动分座（对 = 队，同一玩家双填一对自己两槽），不等选座。
//   · 未用槽每拍清零（图变量随存档持久化，上一局的幽灵座会让 fullPairs 顶到 4）。
//   · 逐人就绪位放 seats 字的 [25,29)；seatHi bit29 = waiting（等客户端载入）。
//
// 位布局唯一真源 = workspace/tetris/lua/tetris/core_seatwire.lua（M.BITS / M.STAGE / M.TIME）。
// 常量/打包/座位/交接全部收在 src/shared/*（constants / wire / seat / handoff），A/B 共用。
//
// 注意：写玩家实体的 3+1 个变量必须在玩家模板 1086324737 上声明过 int 自定义变量，否则真机静默失败。
import { g } from 'genshin-ts/runtime/core'
import { str } from 'genshin-ts/runtime/value'
import { Signal } from './resources/signals.js'
import {
  BOOT_SEC, FORCED_COOP_ODD, KIND_ACK, KIND_CLAIM, KIND_FORCE, KIND_READY, KIND_VOTE,
  MIN_PVP_PLAYERS, S_COUNT, S_READY, S_SEAT, S_VOTE, SOLO_PAIRS, T_COUNT, T_READY,
  T_SEAT, T_VOTE, TICK_SEC, TIMER_LOBBY_BOOT, TIMER_LOBBY_TICK
} from './shared/constants.js'
import { decodeFrame, pollHandoff } from './shared/handoff.js'
import {
  clearReady, deriveActivePairs, isSolo, recomputePairs, slotsOf, toggleReady
} from './shared/seat.js'
import { bumpVersion, writePlayerVars } from './shared/wire.js'

/**
 * 回 VOTE 的公共重置（拆图去重第 1 条：原先 3 块复制粘贴的「回 VOTE 重置」）。
 * clearSeats=false 用于 SEAT/READY 超时（旧图保留座位，下一拍按在场性清理）；
 * clearSeats=true 用于新人进场 / 跨图交接回来（整局作废，座位一起清）。
 * 构建期 JS 布尔分支，不会生成运行时节点。
 */
function resetLobbyToVote(f: any, clearSeats: boolean) {
  f.set('stage', S_VOTE)
  f.set('secsLeft', T_VOTE)
  f.set('coopVotes', 0n)
  f.set('pvpVotes', 0n)
  f.set('votedCount', 0n)
  f.set('voteMap', 0n)
  f.set('voters', 0n)
  clearReady(f)
  if (clearSeats) {
    f.set('seatLo', 0n)
    f.set('seatHi', 0n)
    f.set('fullPairs', 0n)
  }
}

/** 进关 = 新会话：整张图全清（原有行为，跨局保留由交接/重开逻辑负责，不跨进关）。 */
function bootResetLobby(f: any) {
  f.set('stage', S_VOTE)
  f.set('mode', 0n)
  f.set('coopVotes', 0n)
  f.set('pvpVotes', 0n)
  f.set('votedCount', 0n)
  f.set('voteMap', 0n)
  f.set('voters', 0n)
  f.set('seatLo', 0n)
  f.set('seatHi', 0n)
  f.set('fullPairs', 0n)
  f.set('readyLo', 0n)
  f.set('readyHi', 0n)
  f.set('readyMask', 0n)
  f.set('readyCount', 0n)
  f.set('who', 0n)
  f.set('whoSeen', 0n)
  f.set('ackMask', 0n)
  f.set('pmask', 0n)
  f.set('waitT', 0n)
  f.set('lastPlayers', 0n)
  f.set('players', 0n)
  f.set('activePairs', 1n)
  f.set('secsLeft', T_VOTE)
  f.set('version', 1n)
  f.set('active', 1n)
  f.set('hoState', 0n)
  f.set('hoSeats', 0n)
  f.set('hoSeatsHi', 0n)
}

const graph = g
  .server({
    id: 1073741827,
    name: '_GSTS_lobby',
    variables: {
      stage: 1n,
      mode: 0n,
      coopVotes: 0n,
      pvpVotes: 0n,
      votedCount: 0n,
      readyMask: 0n,
      readyCount: 0n,
      secsLeft: T_VOTE,
      version: 1n,
      seatLo: 0n,
      seatHi: 0n,
      voteMap: 0n,
      players: 0n,
      activePairs: 1n,
      voters: 0n,
      fullPairs: 0n,
      readyLo: 0n,
      readyHi: 0n,
      who: 0n,
      whoSeen: 0n,
      ackMask: 0n,       // 载入回执位图：第 (玩家号-1) 位 = 该玩家客户端已载入完成
      pmask: 0n,         // 本拍在场玩家位图（每拍由玩家列表重算）
      waitT: 0n,         // 等全员 ACK 的拍数（1..60，到 60 兜底放行）
      lastPlayers: 0n,   // 上一拍人数快照（新人进场检测；0 = 还没拿到快照）
      active: 1n,        // 1 = 本图此刻掌管开局阶段；0 = 已交接给 B，只做交接轮询
      hoState: 0n,       // 跨图交接：从玩家实体读回的 state 字（B 写的那份）
      hoSeats: 0n,       // 跨图交接：seats 字
      hoSeatsHi: 0n,     // 跨图交接：seats_hi 字
    },
  })

  // 1 进关：等 3 秒再起轮询
  .on('whenEntityIsCreated', (_e: any, f: any) => {
    f.startTimer(f.getSelfEntity(), TIMER_LOBBY_BOOT, false, [BOOT_SEC])
  })

  // 2 定时器：boot 初始化 + 1Hz 心跳（active 分支：开局 tick / 交接轮询）
  .on('whenTimerIsTriggered', (evt: any, f: any) => {
    // ⚠ 定时器事件是**实体级派发**：同一关卡实体上还挂着 B（_GSTS_run）与结算图，
    // 它们的定时器事件也会进到这里。只认本图自己的两个定时器名，其它一律不处理。
    if (f.equal(evt.timerName, new str(TIMER_LOBBY_BOOT))) {
      // 进关=新会话：全清 + 起心跳
      bootResetLobby(f)
      f.printString('lobby-boot')
      f.startTimer(f.getSelfEntity(), TIMER_LOBBY_TICK, true, [TICK_SEC])
    }
    if (f.equal(evt.timerName, new str(TIMER_LOBBY_TICK))) {
      const players = f.getListOfPlayerEntitiesOnTheField()
      const nPlayers = f.getListLength(players)
      f.set('players', nPlayers)
      // 本拍对局形态（1v1 = 2 个 solo 对；其余 1 对）。与旧图同一位置：在阶段机之前算，
      // 这样 VOTE 裁决 mode 的下一拍 SEAT 就能按 solo 形态自动分座。
      deriveActivePairs(f)

      // ===== 交接轮询（active=0：B 掌管对局，A 只读玩家变量等它把 VOTE 交回来）=====
      // 若读回 stage==VOTE(1) ⇒ B 已回大厅：整局重置（票/座位/就绪/ackMask/waitT 全清）、
      // version 接着 B 那支继续（客户端版本栅栏不乱序）、active=1，本拍即按正常开局写状态。
      f.doubleBranch(f.equal(f.get('active'), 0n), () => {
        pollHandoff(f, players)
        const d = decodeFrame(f)
        f.doubleBranch(f.equal(d.stage, S_VOTE), () => {
          f.set('mode', 0n)
          resetLobbyToVote(f, true)
          f.set('ackMask', 0n)
          f.set('waitT', 0n)
          f.set('lastPlayers', 0n)
          f.set('version', d.version)
          bumpVersion(f)
          f.set('active', 1n)
          f.printString('lobby->vote-back')
        }, () => {})
      }, () => {})

      // ===== 正常开局 tick（active=1）=====
      f.doubleBranch(f.equal(f.get('active'), 1n), () => {
        // v1.4 本拍在场玩家位掩码 pmask（ACK 门闩用）。循环回调里必须显式 f.doubleBranch。
        f.set('pmask', 0n)
        f.listIterationLoop(players, (p: any) => {
          const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
          f.doubleBranch(
            f.logicalAndOperation(f.greaterThanOrEqualTo(pid, 1n),
              f.lessThanOrEqualTo(pid, 16n)),
            () => {
              f.set('pmask', f.addition(f.get('pmask'),
                f.leftShiftOperation(1n, f.subtraction(pid, 1n))))
            },
            () => {}
          )
        })

        // ===== 新人进场回 VOTE（未开局前）=====
        // 判据 = 本拍人数 > 上一拍人数；lastPlayers>0 才有快照（会话首拍不判，否则会清掉已投的票）。
        // 拆图后 A 只在 VOTE..READY 活跃（COUNT 起舞台交给 B），所以阶段上界是 S_READY。
        const stagePre = f.get('stage')
        f.doubleBranch(
          f.logicalAndOperation(
            f.logicalAndOperation(
              f.greaterThan(nPlayers, f.get('lastPlayers')),
              f.greaterThan(f.get('lastPlayers'), 0n)),
            f.logicalAndOperation(
              f.greaterThanOrEqualTo(stagePre, S_VOTE),
              f.lessThanOrEqualTo(stagePre, S_READY))),
          () => {
            f.set('mode', 0n)
            resetLobbyToVote(f, true)
            f.set('ackMask', 0n)
            f.set('waitT', 0n)
            bumpVersion(f)
            f.printString('lobby->vote-newcomer')
          },
          () => {}
        )

        // ===== 未用槽清零 =====
        // 为什么必须每拍清：图变量随关卡存档持久化，上一局留下的 seatHi/高半槽会被
        // recomputePairs 算成满对 ⇒ fullPairs 顶到 4（真机日志实测过）。
        // activePairs>=2（1v1）时对 2 = 红队 solo 对是合法的 ⇒ seatLo 保留 16 位；其余只留低 8 位。
        f.set('seatHi', 0n)
        f.doubleBranch(
          f.greaterThan(f.get('activePairs'), 1n),
          () => {
            f.set('seatLo', f.bitwiseAnd(f.get('seatLo'), 65535n))
          },
          () => {
            f.set('seatLo', f.bitwiseAnd(f.get('seatLo'), 255n))
          }
        )
        // ===== 座位存在性清理：座上的玩家不在场 → 腾槽 + 清该槽就绪位 =====
        const p1 = f.bitwiseAnd(f.get('seatLo'), 15n)
        if (f.greaterThan(p1, 0n)) {
          if (f.logicalNotOperation(f.queryIfEntityIsOnTheField(
            f.queryEntityByGuid(f.getPlayerGuidByPlayerId(p1))))) {
            f.set('seatLo', f.subtraction(f.get('seatLo'), p1))
            f.set('readyLo', f.bitwiseAnd(f.get('readyLo'), 14n))
            f.printString('lobby-seat-drop')
          }
        }
        const p2 = f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 4n), 15n)
        if (f.greaterThan(p2, 0n)) {
          if (f.logicalNotOperation(f.queryIfEntityIsOnTheField(
            f.queryEntityByGuid(f.getPlayerGuidByPlayerId(p2))))) {
            f.set('seatLo', f.subtraction(f.get('seatLo'), f.leftShiftOperation(p2, 4n)))
            f.set('readyLo', f.bitwiseAnd(f.get('readyLo'), 13n))
            f.printString('lobby-seat-drop')
          }
        }
        // 对 2 的 solo 对（1v1 红队）：两槽是同一玩家 ⇒ 一起腾、一起清就绪位。
        // readyLo 掩码 243 = 0b11110011（清 bit2/bit3 = 对 2 的两个就绪位）。
        f.doubleBranch(f.greaterThan(f.get('activePairs'), 1n), () => {
          const p3 = f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 8n), 15n)
          const p4 = f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 12n), 15n)
          const p34 = f.bitwiseOr(p3, p4)
          f.doubleBranch(f.greaterThan(p34, 0n), () => {
            f.doubleBranch(f.logicalNotOperation(f.queryIfEntityIsOnTheField(
              f.queryEntityByGuid(f.getPlayerGuidByPlayerId(p34)))), () => {
              f.set('seatLo', f.bitwiseAnd(f.get('seatLo'), 255n))
              f.set('readyLo', f.bitwiseAnd(f.get('readyLo'), 243n))
              f.printString('lobby-seat-drop')
            }, () => {})
          }, () => {})
        }, () => {})

        // ===== 票数重算：voteMap 按玩家号 2 位一格；不在场的人自然不计票 =====
        f.set('coopVotes', 0n)
        f.set('pvpVotes', 0n)
        f.listIterationLoop(players, (p: any) => {
          const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
          f.doubleBranch(
            f.logicalAndOperation(f.greaterThanOrEqualTo(pid, 1n),
              f.lessThanOrEqualTo(pid, 16n)),
            () => {
              const sh = f.multiplication(f.subtraction(pid, 1n), 2n)
              const v = f.bitwiseAnd(f.rightShiftOperation(f.get('voteMap'), sh), 3n)
              f.doubleBranch(
                f.equal(v, 1n),
                () => {
                  f.set('coopVotes', f.addition(f.get('coopVotes'), 1n))
                },
                () => {
                  f.doubleBranch(
                    f.equal(v, 2n),
                    () => {
                      f.set('pvpVotes', f.addition(f.get('pvpVotes'), 1n))
                    },
                    () => {}
                  )
                }
              )
            },
            () => {}
          )
        })
        f.set('votedCount', f.addition(f.get('coopVotes'), f.get('pvpVotes')))

        // ===== 投票人集合快照（第一票落下前跟随实时人数，落下即冻结）=====
        if (f.equal(f.get('stage'), S_VOTE)) {
          if (f.equal(f.get('votedCount'), 0n)) {
            if (f.lessThan(f.get('voters'), nPlayers)) {
              f.set('voters', nPlayers)
            }
          } else if (f.equal(f.get('voters'), 0n)) {
            if (f.greaterThan(nPlayers, f.get('votedCount'))) {
              f.set('voters', nPlayers)
            } else {
              f.set('voters', f.get('votedCount'))
            }
          }
        }

        // ===== 每拍重算「两人齐」/「两人都准备」的对数 =====
        recomputePairs(f)

        // ===== 阶段不变量：READY/COUNT 里座位表若不满（掉线/持久化残留）→ 退回 SEAT =====
        if (f.logicalAndOperation(
          f.logicalOrOperation(f.equal(f.get('stage'), S_READY),
            f.equal(f.get('stage'), S_COUNT)),
          f.lessThan(f.get('fullPairs'), f.get('activePairs')))) {
          f.set('stage', S_SEAT)
          f.set('secsLeft', T_SEAT)
          clearReady(f)
          bumpVersion(f)
          f.printString('lobby-seats-lost->seat')
        }

        // ===== 阶段机（先判能不能进，再看倒计时）=====
        const stage = f.get('stage')
        const left = f.get('secsLeft')
        if (f.equal(stage, S_VOTE)) {
          // v1.4 门闩：全员 ACK 才开投票倒计时（移动端载入 20~40s，旧版窗口走完才进厅）
          const gateMask = f.get('pmask')
          if (f.lessThan(nPlayers, 2n)) {
            // 单人房：倒计时原地等（不计 waitT、不打点，避免每拍刷屏）
            f.set('secsLeft', T_VOTE)
          } else {
            if (f.logicalNotOperation(
              f.equal(f.bitwiseAnd(f.get('ackMask'), gateMask), gateMask))) {
              if (f.lessThan(f.get('waitT'), 60n)) {
                f.set('waitT', f.addition(f.get('waitT'), 1n))
                f.set('secsLeft', T_VOTE)
                f.doubleBranch(f.equal(f.get('waitT'), 1n),
                  () => { f.printString('lobby-wait-ack') }, () => {})
              } else {
                // 60 拍仍未齐：视为到齐（防一端永不 ACK 把大厅卡死），同拍继续正常裁决
                f.set('ackMask', gateMask)
                f.printString('lobby-ack-timeout')
              }
            }
            if (f.equal(f.bitwiseAnd(f.get('ackMask'), gateMask), gateMask)) {
              f.set('waitT', 0n)
              const allVoted = f.logicalAndOperation(
                f.greaterThan(f.get('voters'), 0n),
                f.greaterThanOrEqualTo(f.get('votedCount'), f.get('voters'))
              )
              // 平票：coopVotes==pvpVotes 且票和>0 ⇒ 不裁决（票保留，等改票/掉线破平）
              const tie = f.logicalAndOperation(
                f.equal(f.get('coopVotes'), f.get('pvpVotes')),
                f.greaterThan(f.addition(f.get('coopVotes'), f.get('pvpVotes')), 0n))
              if (f.logicalOrOperation(allVoted, f.lessThanOrEqualTo(left, 1n))) {
                if (tie) {
                  f.doubleBranch(f.lessThanOrEqualTo(left, 1n), () => {
                    f.set('secsLeft', T_VOTE)
                    bumpVersion(f)
                    f.printString('lobby-vote-tie-wait')
                  }, () => {
                    f.set('secsLeft', f.subtraction(left, 1n))
                  })
                } else {
                  if (f.greaterThan(f.get('pvpVotes'), f.get('coopVotes'))) {
                    // 对抗合法人数：1v1（2 人）或 >=4 人（旧规则）；1/3 人凑不齐两队 ⇒ 强制合作
                    const pvpOk = f.logicalAndOperation(
                      f.greaterThanOrEqualTo(nPlayers, MIN_PVP_PLAYERS),
                      f.logicalNotOperation(f.equal(nPlayers, FORCED_COOP_ODD)))
                    if (f.logicalNotOperation(pvpOk)) {
                      f.set('mode', 0n)
                      f.printString('lobby-force-coop')
                    } else {
                      f.set('mode', 1n)
                      f.doubleBranch(f.equal(nPlayers, 2n),
                        () => {
                          // 合作座位不能直接复用于 1v1：1v1 要把每位玩家双填进独立 solo 对。
                          // 清掉旧合作槽，让本拍/下一拍的自动分座循环按两队重排。
                          f.set('seatLo', 0n)
                          f.set('seatHi', 0n)
                          f.set('fullPairs', 0n)
                          f.printString('lobby-pvp-1v1')
                        },
                        () => {})
                    }
                  } else {
                    f.set('mode', 0n)
                  }
                  f.set('stage', S_SEAT)
                  f.set('secsLeft', T_SEAT)
                  bumpVersion(f)
                  f.printString('lobby->seat')
                }
              } else {
                f.set('secsLeft', f.subtraction(left, 1n))
              }
            }
          }
        }
        // VOTE 分支可能在本拍刚把 mode 从合作裁决为 1v1 对抗。
        // 立即同步 activePairs，避免下面同拍 SEAT→READY 用旧的 1 对判据放行；
        // 下一拍的不变量会看到 activePairs=2、fullPairs=1，再把局面错误退回。
        deriveActivePairs(f)

        if (f.equal(stage, S_SEAT)) {
          if (f.greaterThanOrEqualTo(f.get('fullPairs'), f.get('activePairs'))) {
            f.set('stage', S_READY)
            f.set('secsLeft', T_READY)
            clearReady(f)
            bumpVersion(f)
            f.printString('lobby->ready')
          } else if (f.logicalOrOperation(
            f.lessThanOrEqualTo(left, 1n),
            // v1.3 用户裁决：2 人 1v1 每人各控一块盘，玩家根本不需要选座 ——
            // 进 SEAT 后**每拍**把未就座玩家填进空的 solo 对（补满即进 READY）。
            f.logicalAndOperation(f.equal(f.get('mode'), 1n),
              f.equal(f.get('activePairs'), SOLO_PAIRS))
          )) {
            // 服务端兜底：未就座玩家按玩家号升序填空槽，能补则进 READY
            f.listIterationLoop(players, (p: any) => {
              const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
              f.doubleBranch(
                f.logicalAndOperation(f.greaterThanOrEqualTo(pid, 1n),
                  f.lessThanOrEqualTo(pid, 15n)),
                () => {
                  // 1v1 solo 对（对 = 队，同一玩家双填两槽）→ 找第一个两槽都空的 solo 对；
                  // 合作 / 旧对抗仍按「先空槽」口径逐槽填。
                  f.doubleBranch(isSolo(f), () => {
                    const sl = slotsOf(f)
                    const taken = f.logicalOrOperation(
                      f.logicalOrOperation(f.equal(pid, sl.s1), f.equal(pid, sl.s2)),
                      f.logicalOrOperation(f.equal(pid, sl.s3), f.equal(pid, sl.s4)))
                    f.doubleBranch(f.logicalNotOperation(taken), () => {
                      f.doubleBranch(
                        f.logicalAndOperation(f.equal(sl.s1, 0n), f.equal(sl.s2, 0n)),
                        () => {
                          f.set('seatLo', f.addition(f.get('seatLo'),
                            f.addition(pid, f.leftShiftOperation(pid, 4n))))
                        },
                        () => {
                          f.doubleBranch(
                            f.logicalAndOperation(f.equal(sl.s3, 0n), f.equal(sl.s4, 0n)),
                            () => {
                              f.set('seatLo', f.addition(f.get('seatLo'),
                                f.addition(f.leftShiftOperation(pid, 8n),
                                  f.leftShiftOperation(pid, 12n))))
                            },
                            () => {}
                          )
                        }
                      )
                    }, () => {})
                  }, () => {
                    const sl = slotsOf(f)
                    f.doubleBranch(
                      f.logicalNotOperation(f.logicalOrOperation(f.equal(pid, sl.s1),
                        f.equal(pid, sl.s2))),
                      () => {
                        f.doubleBranch(f.equal(sl.s1, 0n), () => {
                          f.set('seatLo', f.addition(f.get('seatLo'), pid))
                        }, () => {
                          f.doubleBranch(f.equal(sl.s2, 0n), () => {
                            f.set('seatLo', f.addition(f.get('seatLo'),
                              f.leftShiftOperation(pid, 4n)))
                          }, () => {})
                        })
                      },
                      () => {}
                    )
                  })
                },
                () => {}
              )
            })
            recomputePairs(f)
            if (f.greaterThanOrEqualTo(f.get('fullPairs'), f.get('activePairs'))) {
              f.set('stage', S_READY)
              f.set('secsLeft', T_READY)
              clearReady(f)
              bumpVersion(f)
              f.printString('lobby->seat-autofill')
            } else {
              resetLobbyToVote(f, false)
              bumpVersion(f)
              f.printString('lobby->vote-timeout')
            }
          } else {
            f.set('secsLeft', f.subtraction(left, 1n))
          }
        }
        if (f.equal(stage, S_READY)) {
          if (f.greaterThanOrEqualTo(f.get('readyCount'), f.get('activePairs'))) {
            // 全员就绪：本拍写一次 COUNT 状态（客户端看到 3 秒倒计时），然后交接给 B。
            f.set('stage', S_COUNT)
            f.set('secsLeft', T_COUNT)
            clearReady(f)
            bumpVersion(f)
            f.printString('lobby->count')
          } else if (f.lessThanOrEqualTo(left, 1n)) {
            resetLobbyToVote(f, false)
            bumpVersion(f)
            f.printString('lobby->vote-ready-timeout')
          } else {
            f.set('secsLeft', f.subtraction(left, 1n))
          }
        }
        // VOTE..READY 之外的阶段（COUNT 起）由 B 掌管；A active=0 时不会走到这里。

        // ===== 每拍：写玩家变量（打包公式与 core_seatwire.M.BITS 字面一致）=====
        // v1.4：seatHi bit29 = waiting（服务端在等在场玩家客户端载入），min(waitT,1) 取 0/1。
        const waitFlag = f.takeSmallerValue(f.get('waitT'), 1n)
        writePlayerVars(f, players, {
          stage: f.get('stage'),
          mode: f.get('mode'),
          coop: f.get('coopVotes'),
          pvp: f.get('pvpVotes'),
          players: f.get('players'),
          readyMask: f.get('readyMask'),
          secsLeft: f.get('secsLeft'),
          version: f.get('version'),
          seatLo: f.get('seatLo'),
          seatHi: f.get('seatHi'),
          readyLo: f.get('readyLo'),
          readyHi: f.get('readyHi'),
          waiting: waitFlag,
          // v2.1：回大厅投票位只在 B（对局图）产生；A 阶段恒 0（否则 SEAT 屏会误显示「有人请求回大厅」）。
          leavePending: 0n
        }, true)
        // 每拍末尾存人数快照：下一拍据此判「新人进场」
        f.set('lastPlayers', nPlayers)
        f.printString('lobby-tick')

        // ===== 交接：本拍已写 COUNT 状态 ⇒ 让出舞台（之后只做交接轮询）=====
        f.doubleBranch(f.equal(f.get('stage'), S_COUNT), () => {
          f.set('active', 0n)
        }, () => {})
      }, () => {})
    }
  })

  // 3 客户端大厅动作（kind/arg/seat）——A 只处理开局阶段的动作
  .onSignal(Signal.tetris_lobby_action, (evt: any, f: any) => {
    const kind = evt.params.kind
    const arg = evt.params.arg
    // 动作发送者身份（内联，不拆 helper）：客户端自报 seat（1..16 引擎玩家号）→ 反查实体 → 校验在场。
    // 不用 monitorSignal 的 signalSourceEntity：当前编译链没给 monitor_signal 物化事件级出参 pin。
    // ⚠ 必须内联在 handler 里（不在 helper 里）：helper 内分支的 join 会在调用点得到多条同出口入边
    // （GSTS-DUPLICATE-EXEC-INPUT 告警）；handler 体是转换作用域，join 由编译器生成，干净。
    const seatP = evt.params.seat
    f.set('who', 0n)
    if (f.logicalAndOperation(f.greaterThan(seatP, 0n), f.lessThanOrEqualTo(seatP, 16n))) {
      if (f.queryIfEntityIsOnTheField(f.queryEntityByGuid(f.getPlayerGuidByPlayerId(seatP)))) {
        f.set('who', seatP)
        if (f.lessThan(f.get('whoSeen'), 3n)) {
          f.set('whoSeen', f.addition(f.get('whoSeen'), 1n))
          f.printString('lobby-who-seat')
        }
      }
    }
    const who = f.get('who')
    if (f.equal(who, 0n)) {
      // ACK 是「客户端载入完成」回执，身份没解析出来时单独打点（不算普通动作丢弃）
      // v2.1 真机诊断（2026-12-10「移动端点准备没反应」）：READY 单独一条 —— 排障必须能区分
      // 「动作根本没到服务端（客户端问题）」与「动作到了但 seat 解析失败（身份问题）」，
      // 否则一个多端房间只能靠猜。printString 只能打常量，所以按 kind 分桶而不是拼变量。
      f.doubleBranch(f.equal(kind, KIND_ACK), () => {
        f.printString('lobby-ack-nobody')
      }, () => {
        f.doubleBranch(f.equal(kind, KIND_READY), () => {
          f.printString('lobby-ready-nobody')
        }, () => {
          f.printString('lobby-action-nobody')
        })
      })
    } else {
      // ---- 投票 ----
      if (f.equal(kind, KIND_VOTE)) {
        if (f.logicalAndOperation(f.equal(f.get('stage'), S_VOTE),
          f.logicalOrOperation(f.equal(arg, 0n), f.equal(arg, 1n)))) {
          const sh = f.multiplication(f.subtraction(who, 1n), 2n)
          const old = f.bitwiseAnd(f.rightShiftOperation(f.get('voteMap'), sh), 3n)
          f.set('voteMap',
            f.addition(
              f.subtraction(f.get('voteMap'), f.leftShiftOperation(old, sh)),
              f.leftShiftOperation(f.addition(arg, 1n), sh)
            ))
          bumpVersion(f)
          f.printString('lobby-vote')
        } else {
          f.printString('lobby-vote-ignored')
        }
      }
      // ---- 认领座位（arg = 槽序 1..activePairs*2）----
      // 合作 / 旧对抗：一个槽 = 一个玩家；1v1 solo（mode=1 且 activePairs=2）：对 = 一队，
      // arg 1..4 的 team = (arg-1)//2，认领 = 同一玩家号同时写进该对两个槽。
      if (f.equal(kind, KIND_CLAIM)) {
        const sl = slotsOf(f)
        const dup = f.logicalOrOperation(
          f.logicalOrOperation(f.equal(who, sl.s1), f.equal(who, sl.s2)),
          f.logicalOrOperation(f.equal(who, sl.s3), f.equal(who, sl.s4)))
        const okBase = f.logicalAndOperation(
          f.equal(f.get('stage'), S_SEAT),
          f.logicalAndOperation(
            f.logicalAndOperation(f.greaterThanOrEqualTo(arg, 1n),
              f.lessThanOrEqualTo(arg, f.multiplication(f.get('activePairs'), 2n))),
            f.lessThanOrEqualTo(who, 15n)
          )
        )
        const ok = f.logicalAndOperation(okBase, f.logicalNotOperation(dup))
        f.doubleBranch(isSolo(f), () => {
          const teamBase = f.multiplication(f.division(f.subtraction(arg, 1n), 2n), 8n)
          const aVal = f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), teamBase), 15n)
          const bVal = f.bitwiseAnd(
            f.rightShiftOperation(f.get('seatLo'), f.addition(teamBase, 4n)), 15n)
          if (f.logicalAndOperation(ok,
            f.logicalAndOperation(f.equal(aVal, 0n), f.equal(bVal, 0n)))) {
            f.set('seatLo', f.addition(f.get('seatLo'), f.addition(
              f.leftShiftOperation(who, teamBase),
              f.leftShiftOperation(who, f.addition(teamBase, 4n)))))
            bumpVersion(f)
            f.printString('lobby-claim')
          } else {
            f.printString('lobby-claim-ignored')
          }
        }, () => {
          // 非 solo：activePairs 恒 1（MAX_PAIRS=1）⇒ arg 只能 1..2，只落 seatLo
          const off = f.multiplication(f.moduloOperation(f.subtraction(arg, 1n), 4n), 4n)
          if (f.logicalAndOperation(ok,
            f.equal(f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), off), 15n), 0n))) {
            f.set('seatLo', f.addition(f.get('seatLo'), f.leftShiftOperation(who, off)))
            bumpVersion(f)
            f.printString('lobby-claim')
          } else {
            f.printString('lobby-claim-ignored')
          }
        })
      }
      // ---- 逐人准备（READY 阶段）：只改发送者自己那一/两位 ----
      if (f.equal(kind, KIND_READY)) {
        if (f.equal(f.get('stage'), S_READY)) {
          toggleReady(f, who, 'lobby-ready')
          bumpVersion(f)
        } else {
          f.printString('lobby-ready-ignored')
        }
      }
      // ---- 房主强制开始：READY 阶段直接进 3 秒倒计时（不校验房主身份）----
      if (f.equal(kind, KIND_FORCE)) {
        if (f.equal(f.get('stage'), S_READY)) {
          f.set('stage', S_COUNT)
          f.set('secsLeft', T_COUNT)
          bumpVersion(f)
          f.printString('lobby-force-start')
        } else {
          f.printString('lobby-force-ignored')
        }
      }
      // ---- ACK：客户端载入完成回执（全员到齐门闩）----
      // 幂等：已置位不 bump（否则「版本变化→ACK→bump→版本变化」会形成 ACK 风暴）。
      // 拆图后 A 只认 VOTE/SEAT/READY（COUNT 起舞台交给 B，ACK 在那里无意义）。
      if (f.equal(kind, KIND_ACK)) {
        if (f.logicalAndOperation(
          f.greaterThanOrEqualTo(f.get('stage'), S_VOTE),
          f.lessThanOrEqualTo(f.get('stage'), S_READY))) {
          const ackBit = f.leftShiftOperation(1n, f.subtraction(who, 1n))
          if (f.logicalNotOperation(f.equal(f.bitwiseAnd(f.get('ackMask'), ackBit), ackBit))) {
            f.set('ackMask', f.bitwiseOr(f.get('ackMask'), ackBit))
            bumpVersion(f)
            f.printString('lobby-ack-player')
          }
        }
      }
    }
  })

export default graph
