// 俄罗斯方块「多人大厅 + 联机中继」服务端节点图（地图 hl 1073741834）—— v1.1，2026-12-09
//
// 这一版是 2026-12-09 真机双人实测不合格（HANDOFF 1.13）之后的返工版。与 v1.0 的差别：
//   1) 身份通道换源（客户端侧）：动作仍带 seat 参数，但客户端现在从 tetris_lobby_me 读自己的
//      玩家号（大厅图每拍写），不再用结算图每 10s 才补盖的 tetris_seat。真机 2026-12-09 的
//      lobby-action-nobody 就是早期 seat 还读不到、动作被整条丢弃（P1 的身份面根因）。
//      服务端仍用 getPlayerGuidByPlayerId + 在场校验还原实体（这一条 v1 已验证可用）。
//   2) SEAT 超时自动补齐：30s 没坐齐时，把未就座玩家按玩家号升序填进空槽，能补就进 READY；
//      补不齐才回 VOTE。v1.0 直接回 VOTE + 座位跨轮保留 ⇒ 投票↔选座无限循环（P1 主体）。
//   3) READY 按人：逐槽就绪位（SINT 已满 31 位，放 SEAT word 的 [25,29)），一对两人都确认
//      才算该对就绪。v1.0 按对置位 ⇒ 2 人局一人按准备就开局（P3）。
//   4) PLAY=对局屏准备闸：COUNT 之后先到 PLAY（两屏已出、等每个人在游玩界面按「我准备好了」），
//      全员准备好才进 RUN(6) 正式开打；60s 超时回 VOTE。结算走 SETTLE(7)，再来一局/回主页回 VOTE。
//   5) 新增联机中继信号 tetris_mp_msg：客户端 → 服务端 → 其余玩家的 10 参 int 转发通道。
//      对局同步协议（主机权威 + 事件/增量流）在客户端侧实现，本图只做转发 + 结算上报，
//      不解析游戏数据；kind=20 视为本局结束并推进 SETTLE。
//   6) 少于 4 人强制合作：凑不出两队（每队至少 1 对），投票对抗也按合作开局（日志 lobby-force-coop）。
//
// 白盒规格 = workspace/tetris/tests-lua/mp_server_model.lua（多客户端流程仿真器用它跑全流程）。
// 两边规则必须同轮改：改这里先改模型并跑 node qxqy/run-l0.mjs flow_sim。
// 位布局唯一真源 = workspace/tetris/lua/tetris/core_seatwire.lua（M.BITS / M.STAGE / M.TIME）。
//
// 变量（图变量，随 GIA 走）：
//   stage/mode/coopVotes/pvpVotes/votedCount/readyMask/readyCount/secsLeft/version/
//   seatLo/seatHi/voteMap/seatsFilled/players/activePairs/voters/fullPairs/
//   readyLo/readyHi（逐槽就绪位；PLAY 阶段复用为「我准备好了」位）/ who（动作发送者临时位）/
//   whoSeen（身份解析成功的日志计数，只打前 3 次，避免每拍刷屏）
//
// 注意：写玩家实体的 4 个变量必须在玩家模板 1086324737 上声明过 int 自定义变量，否则真机静默失败。
import { g } from 'genshin-ts/runtime/core'
import { str } from 'genshin-ts/runtime/value'
import { Signal } from './resources/signals.js'

// ===== 常量（改数值只改这里；与 core_seatwire.M.TIME / M.STAGE 同源）=====
const BOOT_SEC = 3
const TICK_SEC = 1
const TIMER_BOOT = 'tetris_lobby_boot'
const TIMER_TICK = 'tetris_lobby_tick'

const V_STATE = 'tetris_lobby_state'
const V_SEATS = 'tetris_lobby_seats'
const V_SEATS_HI = 'tetris_lobby_seats_hi'
const V_ME = 'tetris_lobby_me'

// 阶段码 = core_seatwire.M.STAGE
const S_VOTE = 1n
const S_SEAT = 2n
const S_READY = 3n
const S_COUNT = 4n
const S_PLAY = 5n
const S_RUN = 6n
const S_SETTLE = 7n

// 各阶段时限（秒）= core_seatwire.M.TIME
// 注意：PLAY 闸不能设 120s —— SINT 的 secondsLeft 只有 6 位（0..63），120 打包越界会让客户端
// 整体读变量失败（2026-12-09 仿真器第一次跑就抓到）。60s 与 READY 同长。
const T_VOTE = 20n
const T_SEAT = 30n
const T_READY = 60n
const T_COUNT = 3n
const T_PLAY = 60n

const V_MASK = 32n
const MAX_PAIRS = 1n        // v1.1 本机正式对局只开 1 对（2 人）；其余玩家进观战席
const MIN_PVP_PLAYERS = 4n  // 少于 4 人凑不出两队 ⇒ 强制合作

const KIND_VOTE = 1n
const KIND_CLAIM = 2n
const KIND_READY = 3n       // 逐人：只改发送者自己那一槽
const KIND_PLAY_READY = 4n  // 对局屏「我准备好了」
const KIND_FORCE = 5n
const KIND_AGAIN = 6n       // 结算后：再来一局（回 VOTE）
const KIND_BACK = 7n        // 结算后：回主页 = 回本局大厅 VOTE（设计 14.5）
const KIND_ACK = 9n
const MP_KIND_SETTLE = 20n  // 中继通道里的本局结束上报（主机 → 服务端 → 全房间）

function bumpVersion(f: any) {
  f.set('version', f.moduloOperation(f.addition(f.get('version'), 1n), V_MASK))
}

// 清空逐槽就绪位（进入 SEAT/PLAY/VOTE 时用）
function clearReady(f: any) {
  f.set('readyLo', 0n)
  f.set('readyHi', 0n)
  f.set('readyMask', 0n)
  f.set('readyCount', 0n)
}

// 重算 fullPairs（两人齐的对数）与 readyMask/readyCount（两人都确认的对数）。
// ⚠ 2026-12-09 真机第二轮实证：**helper 里的普通 if 不会被 TS→GS 做语句级转换**（只有 gstsServer*
// 函数体、事件 handler 体、f.doubleBranch/fork 的箭头参数会转）；而 gs_to_ir 是执行 gs 代码建图，
// plain if 的条件拿到的是 IR 句柄对象（恒 truthy）⇒ 只物化 then 分支、条件整棵丢失。
// 真机表现：fullPairs 恒 4、coopVotes 恒 +1、VOTE 一秒跳 SEAT、COUNT 立刻出现（20:32 日志实锤）。
// ⇒ helper 内分支一律写显式 f.doubleBranch(cond, onTrue, onFalse)；f.listIterationLoop 回调同理。
function recomputePairs(f: any) {
  f.set('fullPairs', 0n)
  f.set('readyMask', 0n)
  f.set('readyCount', 0n)
  const lo = f.get('seatLo')
  const hi = f.get('seatHi')
  const rl = f.get('readyLo')
  const rh = f.get('readyHi')
  // 对 1
  f.doubleBranch(
    f.logicalAndOperation(
      f.logicalAndOperation(f.greaterThan(f.bitwiseAnd(lo, 15n), 0n),
        f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(lo, 4n), 15n), 0n)),
      f.logicalAndOperation(f.equal(f.bitwiseAnd(rl, 1n), 1n), f.equal(f.bitwiseAnd(rl, 2n), 2n))),
    () => {
      f.set('readyMask', f.addition(f.get('readyMask'), 1n))
      f.set('readyCount', f.addition(f.get('readyCount'), 1n))
    },
    () => {}
  )
  f.doubleBranch(
    f.logicalAndOperation(f.greaterThan(f.bitwiseAnd(lo, 15n), 0n),
      f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(lo, 4n), 15n), 0n)),
    () => {
      f.set('fullPairs', f.addition(f.get('fullPairs'), 1n))
    },
    () => {}
  )
  // 对 2
  f.doubleBranch(
    f.logicalAndOperation(
      f.logicalAndOperation(f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(lo, 8n), 15n), 0n),
        f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(lo, 12n), 15n), 0n)),
      f.logicalAndOperation(f.equal(f.bitwiseAnd(rl, 4n), 4n), f.equal(f.bitwiseAnd(rl, 8n), 8n))),
    () => {
      f.set('readyMask', f.addition(f.get('readyMask'), 2n))
      f.set('readyCount', f.addition(f.get('readyCount'), 1n))
    },
    () => {}
  )
  f.doubleBranch(
    f.logicalAndOperation(f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(lo, 8n), 15n), 0n),
      f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(lo, 12n), 15n), 0n)),
    () => {
      f.set('fullPairs', f.addition(f.get('fullPairs'), 1n))
    },
    () => {}
  )
  // 对 3
  f.doubleBranch(
    f.logicalAndOperation(
      f.logicalAndOperation(f.greaterThan(f.bitwiseAnd(hi, 15n), 0n),
        f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(hi, 4n), 15n), 0n)),
      f.logicalAndOperation(f.equal(f.bitwiseAnd(rh, 1n), 1n), f.equal(f.bitwiseAnd(rh, 2n), 2n))),
    () => {
      f.set('readyMask', f.addition(f.get('readyMask'), 4n))
      f.set('readyCount', f.addition(f.get('readyCount'), 1n))
    },
    () => {}
  )
  f.doubleBranch(
    f.logicalAndOperation(f.greaterThan(f.bitwiseAnd(hi, 15n), 0n),
      f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(hi, 4n), 15n), 0n)),
    () => {
      f.set('fullPairs', f.addition(f.get('fullPairs'), 1n))
    },
    () => {}
  )
  // 对 4
  f.doubleBranch(
    f.logicalAndOperation(
      f.logicalAndOperation(f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(hi, 8n), 15n), 0n),
        f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(hi, 12n), 15n), 0n)),
      f.logicalAndOperation(f.equal(f.bitwiseAnd(rh, 4n), 4n), f.equal(f.bitwiseAnd(rh, 8n), 8n))),
    () => {
      f.set('readyMask', f.addition(f.get('readyMask'), 8n))
      f.set('readyCount', f.addition(f.get('readyCount'), 1n))
    },
    () => {}
  )
  f.doubleBranch(
    f.logicalAndOperation(f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(hi, 8n), 15n), 0n),
      f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(hi, 12n), 15n), 0n)),
    () => {
      f.set('fullPairs', f.addition(f.get('fullPairs'), 1n))
    },
    () => {}
  )
}

// 逐人准备位翻转：bit 是 2^n；置位/清位都写同一个变量。recomputePairs 由调用方收尾。
function toggleReadyBit(f: any, cur: any, bit: any, varName: string, onLog: string, offLog: string) {
  f.doubleBranch(
    f.equal(f.bitwiseAnd(cur, bit), bit),
    () => {
      f.set(varName, f.subtraction(cur, bit))
      f.printString(offLog)
    },
    () => {}
  )
  f.doubleBranch(
    f.logicalNotOperation(f.equal(f.bitwiseAnd(cur, bit), bit)),
    () => {
      f.set(varName, f.addition(cur, bit))
      f.printString(onLog)
    },
    () => {}
  )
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
      seatsFilled: 0n,
      players: 0n,
      activePairs: 1n,
      voters: 0n,
      fullPairs: 0n,
      readyLo: 0n,
      readyHi: 0n,
      who: 0n,
      whoSeen: 0n,
    },
  })

  // 1 进关：等 3 秒再起轮询
  .on('whenEntityIsCreated', (_e: any, f: any) => {
    f.startTimer(f.getSelfEntity(), TIMER_BOOT, false, [BOOT_SEC])
  })

  // 2 定时器：boot 初始化 + 1Hz 心跳；tick 推阶段机 + 写变量 + 定向推送
  .on('whenTimerIsTriggered', (evt: any, f: any) => {
    // ⚠ 定时器事件是**实体级派发**：同实体上还挂着结算图（tetris_boot / tetris_seat_stamp / tetris_grace），
    // 它的定时器事件也会进到这里。v1.1 首版写成 if(boot) else{tick}，于是启动 3 秒的 boot 之前，
    // 结算图的定时器就把 tick 分支跑起来，用上一局残留的满座状态直接跳票/坐满（真机 2026-12-09 17:0x
    // 日志铁证：rec230 的 timerName=tetris_boot 却执行了 tick，fullPairs 读到旧值 4 → 一跳 ready）。
    // 现在只认**本图自己的两个定时器名**，其它名字一律不处理。
    if (f.equal(evt.timerName, new str(TIMER_BOOT))) {
      // 进关=新会话：座位/准备/投票全部清零（跨局保留由切局逻辑处理，不跨进关）
      f.set('stage', S_VOTE)
      f.set('mode', 0n)
      f.set('coopVotes', 0n)
      f.set('pvpVotes', 0n)
      f.set('votedCount', 0n)
      f.set('voteMap', 0n)
      f.set('voters', 0n)
      f.set('seatLo', 0n)
      f.set('seatHi', 0n)
      f.set('seatsFilled', 0n)
      f.set('fullPairs', 0n)
      f.set('readyLo', 0n)
      f.set('readyHi', 0n)
      f.set('readyMask', 0n)
      f.set('readyCount', 0n)
      f.set('whoSeen', 0n)
      f.set('secsLeft', T_VOTE)
      f.set('version', 1n)
      f.printString('lobby-boot')
      f.startTimer(f.getSelfEntity(), TIMER_TICK, true, [TICK_SEC])
    }
    if (f.equal(evt.timerName, new str(TIMER_TICK))) {
      const players = f.getListOfPlayerEntitiesOnTheField()
      const nPlayers = f.getListLength(players)
      f.set('players', nPlayers)
      // v1.1：正式对局只开 1 对（其余玩家观战）；公式保留 clamp，将来放大时改 MAX_PAIRS。
      if (f.lessThan(nPlayers, 2n)) {
        f.set('activePairs', 1n)
      } else {
        const ap = f.division(nPlayers, 2n)
        if (f.lessThan(ap, 1n)) {
          f.set('activePairs', 1n)
        } else if (f.greaterThan(ap, MAX_PAIRS)) {
          f.set('activePairs', MAX_PAIRS)
        } else {
          f.set('activePairs', ap)
        }
      }

      // ===== 未用槽清零（v1.1：MAX_PAIRS=1，槽 3..8 永不放人）=====
      // 为什么必须每拍清：图变量会随关卡存档持久化，上一版 8 人测试留下的 seatHi/高半槽会
      // 让 recomputePairs 把这些"幽灵座"算成满对 ⇒ fullPairs 直接顶到 4（真机日志实测过）。
      f.set('seatHi', 0n)
      f.set('seatLo', f.bitwiseAnd(f.get('seatLo'), 255n))
      // ===== 座位存在性清理：座上的玩家不在场 → 腾槽 + 清就绪位 =====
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

      // ===== 票数重算：voteMap 按玩家号 2 位一格；不在场的人自然不计票 =====
      f.set('coopVotes', 0n)
      f.set('pvpVotes', 0n)
      f.listIterationLoop(players, (p: any) => {
        // 循环回调体不做语句级 if 转换 ⇒ 显式 f.doubleBranch（否则判定恒真，见 recomputePairs 头注）
        const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
        f.doubleBranch(
          f.logicalAndOperation(f.greaterThanOrEqualTo(pid, 1n), f.lessThanOrEqualTo(pid, 16n)),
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
        f.logicalOrOperation(f.equal(f.get('stage'), S_READY), f.equal(f.get('stage'), S_COUNT)),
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
        const allVoted = f.logicalAndOperation(
          f.greaterThan(f.get('voters'), 0n),
          f.greaterThanOrEqualTo(f.get('votedCount'), f.get('voters'))
        )
        if (f.logicalOrOperation(allVoted, f.lessThanOrEqualTo(left, 1n))) {
          if (f.greaterThan(f.get('pvpVotes'), f.get('coopVotes'))) {
            if (f.logicalAndOperation(f.greaterThan(nPlayers, 0n),
              f.lessThan(nPlayers, MIN_PVP_PLAYERS))) {
              f.set('mode', 0n)
              f.printString('lobby-force-coop')
            } else {
              f.set('mode', 1n)
            }
          } else {
            f.set('mode', 0n)
          }
          f.set('stage', S_SEAT)
          f.set('secsLeft', T_SEAT)
          bumpVersion(f)
          f.printString('lobby->seat')
        } else {
          f.set('secsLeft', f.subtraction(left, 1n))
        }
      }
      if (f.equal(stage, S_SEAT)) {
        if (f.greaterThanOrEqualTo(f.get('fullPairs'), f.get('activePairs'))) {
          f.set('stage', S_READY)
          f.set('secsLeft', T_READY)
          clearReady(f)
          bumpVersion(f)
          f.printString('lobby->ready')
        } else if (f.lessThanOrEqualTo(left, 1n)) {
          // v1.1：N3 的服务端兜底 —— 未就座玩家按玩家号升序填空槽，能补则进 READY
          f.listIterationLoop(players, (p: any) => {
            const pid = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
            f.doubleBranch(
              f.logicalAndOperation(f.greaterThanOrEqualTo(pid, 1n), f.lessThanOrEqualTo(pid, 15n)),
              () => {
                const s1 = f.bitwiseAnd(f.get('seatLo'), 15n)
                const s2 = f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 4n), 15n)
                f.doubleBranch(
                  f.logicalNotOperation(f.logicalOrOperation(f.equal(pid, s1), f.equal(pid, s2))),
                  () => {
                    f.doubleBranch(
                      f.equal(f.bitwiseAnd(f.get('seatLo'), 15n), 0n),
                      () => {
                        f.set('seatLo', f.addition(f.get('seatLo'), pid))
                      },
                      () => {
                        f.doubleBranch(
                          f.equal(f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 4n), 15n), 0n),
                          () => {
                            f.set('seatLo', f.addition(f.get('seatLo'), f.leftShiftOperation(pid, 4n)))
                          },
                          () => {}
                        )
                      }
                    )
                  },
                  () => {}
                )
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
            f.set('coopVotes', 0n)
            f.set('pvpVotes', 0n)
            f.set('votedCount', 0n)
            f.set('voteMap', 0n)
            f.set('stage', S_VOTE)
            f.set('secsLeft', T_VOTE)
            f.set('voters', 0n)
            clearReady(f)
            bumpVersion(f)
            f.printString('lobby->vote-timeout')
          }
        } else {
          f.set('secsLeft', f.subtraction(left, 1n))
        }
      }
      if (f.equal(stage, S_READY)) {
        if (f.greaterThanOrEqualTo(f.get('readyCount'), f.get('activePairs'))) {
          f.set('stage', S_COUNT)
          f.set('secsLeft', T_COUNT)
          bumpVersion(f)
          f.printString('lobby->count')
        } else if (f.lessThanOrEqualTo(left, 1n)) {
          f.set('coopVotes', 0n)
          f.set('pvpVotes', 0n)
          f.set('votedCount', 0n)
          f.set('voteMap', 0n)
          f.set('stage', S_VOTE)
          f.set('secsLeft', T_VOTE)
          f.set('voters', 0n)
          clearReady(f)
          bumpVersion(f)
          f.printString('lobby->vote-ready-timeout')
        } else {
          f.set('secsLeft', f.subtraction(left, 1n))
        }
      }
      if (f.equal(stage, S_COUNT)) {
        if (f.lessThanOrEqualTo(left, 1n)) {
          f.set('stage', S_PLAY)
          f.set('secsLeft', T_PLAY)
          clearReady(f)
          bumpVersion(f)
          f.printString('lobby->play')
        } else {
          f.set('secsLeft', f.subtraction(left, 1n))
        }
      }
      if (f.equal(stage, S_PLAY)) {
        if (f.greaterThanOrEqualTo(f.get('readyCount'), f.get('activePairs'))) {
          f.set('stage', S_RUN)
          f.set('secsLeft', 0n)
          bumpVersion(f)
          f.printString('lobby->run')
        } else if (f.lessThanOrEqualTo(left, 1n)) {
          f.set('coopVotes', 0n)
          f.set('pvpVotes', 0n)
          f.set('votedCount', 0n)
          f.set('voteMap', 0n)
          f.set('stage', S_VOTE)
          f.set('secsLeft', T_VOTE)
          f.set('voters', 0n)
          clearReady(f)
          bumpVersion(f)
          f.printString('lobby->vote-play-timeout')
        } else {
          f.set('secsLeft', f.subtraction(left, 1n))
        }
      }
      // RUN：等中继通道的 SETTLE 上报；SETTLE：等客户端 AGAIN/BACK。

      // ===== 每拍：写变量 + 定向推送（打包公式与 core_seatwire.M.BITS 字面一致）=====
      f.listIterationLoop(players, (p: any) => {
        const stageNow = f.get('stage')
        const verNow = f.get('version')
        const stateInt = f.addition(
          f.addition(
            f.addition(
              f.addition(
                f.addition(
                  f.addition(
                    f.addition(stageNow, f.leftShiftOperation(f.get('mode'), 3n)),
                    f.leftShiftOperation(f.get('coopVotes'), 4n)
                  ),
                  f.leftShiftOperation(f.get('pvpVotes'), 8n)
                ),
                f.leftShiftOperation(f.get('players'), 12n)
              ),
              f.leftShiftOperation(f.get('readyMask'), 16n)
            ),
            f.leftShiftOperation(f.get('secsLeft'), 20n)
          ),
          f.leftShiftOperation(verNow, 26n)
        )
        const seatLoInt = f.bitwiseOr(
          f.bitwiseOr(
            f.bitwiseOr(f.bitwiseAnd(f.get('seatLo'), 65535n),
              f.leftShiftOperation(stageNow, 16n)),
            f.leftShiftOperation(verNow, 19n)
          ),
          f.leftShiftOperation(f.bitwiseAnd(f.get('readyLo'), 15n), 25n)
        )
        const seatHiInt = f.bitwiseOr(
          f.bitwiseOr(
            f.bitwiseOr(
              f.bitwiseOr(f.bitwiseAnd(f.get('seatHi'), 65535n),
                f.leftShiftOperation(stageNow, 16n)),
              f.leftShiftOperation(verNow, 19n)
            ),
            f.leftShiftOperation(1n, 24n)
          ),
          f.leftShiftOperation(f.bitwiseAnd(f.get('readyHi'), 15n), 25n)
        )
        f.setCustomVariable(p, new str(V_ME), f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p)), true)
        f.setCustomVariable(p, new str(V_STATE), stateInt, true)
        f.setCustomVariable(p, new str(V_SEATS), seatLoInt, true)
        f.setCustomVariable(p, new str(V_SEATS_HI), seatHiInt, true)
        f.sendSignalToClientScript('tetris_lobby_push', p, verNow, stageNow)
      })
      f.printString('lobby-tick')
    }
  })

  // 3 客户端大厅动作（kind/arg/seat）
  .onSignal(Signal.tetris_lobby_action, (evt: any, f: any) => {
    const kind = evt.params.kind
    const arg = evt.params.arg
    // 动作发送者身份（原 resolveWho 内联）：客户端自报 seat（1..15 引擎玩家号）→ 反查实体 → 校验在场。
    // 为什么不用 monitorSignal 的 signalSourceEntity 事件字段：当前编译链没有给 monitor_signal 物化
    // 事件级出参 pin（IR 里该 pin 不存在，ir_to_gia 直接报 ordinary data edge pin missing；2026-12-09 实测）。
    // 身份链仍走 seat —— 但 v1.1 让客户端从 tetris_lobby_me 读自己的号（大厅图每拍写，与大厅帧同源）。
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
      f.printString('lobby-action-nobody')
    } else {
      // ---- 投票 ----
      if (f.equal(kind, KIND_VOTE)) {
        if (f.logicalAndOperation(f.equal(f.get('stage'), S_VOTE),
          f.logicalAndOperation(
            f.logicalOrOperation(f.equal(arg, 0n), f.equal(arg, 1n)),
            f.logicalAndOperation(f.greaterThanOrEqualTo(who, 1n), f.lessThanOrEqualTo(who, 16n))
          ))) {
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
      // ---- 认领座位（arg 1..8 槽序；v1.1 只开 1 对=2 槽）----
      if (f.equal(kind, KIND_CLAIM)) {
        const s1 = f.bitwiseAnd(f.get('seatLo'), 15n)
        const s2 = f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 4n), 15n)
        const dup = f.logicalOrOperation(f.equal(who, s1), f.equal(who, s2))
        const okBase = f.logicalAndOperation(
          f.equal(f.get('stage'), S_SEAT),
          f.logicalAndOperation(
            f.logicalAndOperation(f.greaterThanOrEqualTo(arg, 1n),
              f.lessThanOrEqualTo(arg, f.multiplication(f.get('activePairs'), 2n))),
            f.logicalAndOperation(f.greaterThan(who, 0n), f.lessThanOrEqualTo(who, 15n))
          )
        )
        const ok = f.logicalAndOperation(okBase, f.logicalNotOperation(dup))
        if (f.lessThanOrEqualTo(arg, 4n)) {
          const off = f.multiplication(f.moduloOperation(f.subtraction(arg, 1n), 4n), 4n)
          if (f.logicalAndOperation(ok,
            f.equal(f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), off), 15n), 0n))) {
            f.set('seatLo', f.addition(f.get('seatLo'), f.leftShiftOperation(who, off)))
            bumpVersion(f)
            f.printString('lobby-claim')
          } else {
            f.printString('lobby-claim-ignored')
          }
        } else {
          const off = f.multiplication(f.moduloOperation(f.subtraction(arg, 1n), 4n), 4n)
          if (f.logicalAndOperation(ok,
            f.equal(f.bitwiseAnd(f.rightShiftOperation(f.get('seatHi'), off), 15n), 0n))) {
            f.set('seatHi', f.addition(f.get('seatHi'), f.leftShiftOperation(who, off)))
            bumpVersion(f)
            f.printString('lobby-claim')
          } else {
            f.printString('lobby-claim-ignored')
          }
        }
      }
      // ---- 逐人准备（READY）：只改发送者自己那一槽 ----
      if (f.equal(kind, KIND_READY)) {
        if (f.equal(f.get('stage'), S_READY)) {
          const s1 = f.bitwiseAnd(f.get('seatLo'), 15n)
          const s2 = f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 4n), 15n)
          if (f.equal(who, s1)) {
            toggleReadyBit(f, f.get('readyLo'), 1n, 'readyLo', 'lobby-ready-on', 'lobby-ready-off')
          } else if (f.equal(who, s2)) {
            toggleReadyBit(f, f.get('readyLo'), 2n, 'readyLo', 'lobby-ready-on', 'lobby-ready-off')
          } else {
            f.printString('lobby-ready-ignored')
          }
          bumpVersion(f)
        } else {
          f.printString('lobby-ready-ignored')
        }
      }
      // ---- 对局屏「我准备好了」（PLAY）：复用 readyLo/Hi 的逐槽位 ----
      if (f.equal(kind, KIND_PLAY_READY)) {
        if (f.equal(f.get('stage'), S_PLAY)) {
          const s1 = f.bitwiseAnd(f.get('seatLo'), 15n)
          const s2 = f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 4n), 15n)
          if (f.equal(who, s1)) {
            toggleReadyBit(f, f.get('readyLo'), 1n, 'readyLo', 'lobby-playready-on', 'lobby-playready-off')
          } else if (f.equal(who, s2)) {
            toggleReadyBit(f, f.get('readyLo'), 2n, 'readyLo', 'lobby-playready-on', 'lobby-playready-off')
          } else {
            f.printString('lobby-playready-ignored')
          }
          bumpVersion(f)
        } else {
          f.printString('lobby-playready-ignored')
        }
      }
      // ---- 房主强制开始（N6）：READY 阶段直接进 3 秒倒计时（v1 不校验房主身份）----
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
      // ---- 结算后：再来一局 / 回主页（设计 14.5：都回本局大厅 VOTE，座位重置）----
      if (f.logicalOrOperation(f.equal(kind, KIND_AGAIN), f.equal(kind, KIND_BACK))) {
        if (f.equal(f.get('stage'), S_SETTLE)) {
          f.set('stage', S_VOTE)
          f.set('mode', 0n)
          f.set('coopVotes', 0n)
          f.set('pvpVotes', 0n)
          f.set('votedCount', 0n)
          f.set('voteMap', 0n)
          f.set('voters', 0n)
          f.set('seatLo', 0n)
          f.set('seatHi', 0n)
          f.set('seatsFilled', 0n)
          f.set('fullPairs', 0n)
          f.set('readyLo', 0n)
          f.set('readyHi', 0n)
          f.set('readyMask', 0n)
          f.set('readyCount', 0n)
          f.set('secsLeft', T_VOTE)
          bumpVersion(f)
          f.printString('lobby->vote-rematch')
        } else {
          f.printString('lobby-again-ignored')
        }
      }
      // ---- ACK：只打点（v1 不做重推）----
      if (f.equal(kind, KIND_ACK)) {
        f.printString('lobby-ack')
      }
      // 动作全部处理完后统一重算一次（座位/就绪位可能被改动）；tick 每拍还会再算一次。
      recomputePairs(f)
    }
  })

  // 4 联机中继：客户端 → 服务端 → 其他玩家（10 个 int 原样转发）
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
    if (f.logicalAndOperation(f.equal(kind, MP_KIND_SETTLE),
      f.equal(f.get('stage'), S_RUN))) {
      f.set('stage', S_SETTLE)
      f.set('secsLeft', 0n)
      bumpVersion(f)
      f.printString('lobby->settle')
    }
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
