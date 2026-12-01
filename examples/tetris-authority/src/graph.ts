// 俄罗斯方块「服务端权威链」节点图 —— 重建版（地图 1073741845，图 id 1073741825 _GSTS_game）
//
// 来源：**逐字移植原版 v6.64c 的权威图**（examples/tetris-settle/src/graph.ts，地图 1073741834，
//       v6.38→v6.59 全部修正链），本目录只做「目标地图 / 验证地图」两套 config 的接线，
//       图逻辑与原版逐字一致，便于用 IR 断言对齐（queries=4 / branches=4 / changes=2 / toasts=4 /
//       skip=2 / doneNow=2 / progress=2，节点 124）。
//
// 为什么搬回原版权威链（重建版旧图 102 节点只有 tetris_settle[seat,data] 一条信号）：
//   ① 成就必须由**玩法事件**逐笔挣（tetris_ach[id,delta,seat]），不能等结算按 9 int 载荷补算；
//   ② 结算必须由服务端「按进关时长盖逃跑合法性/胜负章」再 settleStage()，客户端只负责发 seat；
//   ③ 座位号走「服务端定向 push(tetris_seat) + 客户端 ack(id=98)」，成就记到正确玩家；
//   ④ 达成卡只由服务端「先查 → tally → 再查 → 刚达成」推 tetris_ach_toast(id)，避免反复弹。
//
// 编译验证分离：
//   · gsts.oracle-1834.ts → 地图 1073741834（只读）。图里 4 条信号在那边**已注册**，
//     所以 --noinject 编译/IR 断言可在**写 1845 之前**完成（本次的预部署门禁）。
//   · gsts.config.ts → 目标地图 1073741845。必须先把 4 条信号注册进 1845 才能编译（否则
//     编译期报 "signal is not registered in target map"——这不是 bug，是部署顺序闸门）。
//   · 图变量 armed:bool 由 GIA 的 graphValues 携带，注入时整条 graph record 替换即生效
//     （1845 旧图只有 settleCount:int，注入后变成 armed:bool）。
//
// 下面保留原版注释（v6.38-v6.59 的设计与踩坑记录）——它解释了每个分支为什么长这样，
// 改链前先读，尤其是「别改回房间共享」「先查→记账→再查」两段。
//
// 原版头注（地图 1073741834 语境）：
//
// v6.38（用户 2026-11-28 试玩反馈 ⑦⑧⑨）——三件事：
//   ① 玩家**直接退出**也结算胜利：官方没有「玩家离开关卡」的事件；机制是每玩家的
//      「逃跑合法性 + 结算状态」两个属性（docs/ui-tutorial/official-guide-concepts.md:7666-7678）：
//      合法性 = 否 ⇒ 一律按「逃跑状态」结算；合法性 = 是 时才看结算状态（胜利 / 失败 / 未定）。
//      中途退出时引擎按当时的值结算。所以做法 = 用户参考图那套：进关后起定时器，
//      到点把逃跑合法性设「是」、结算状态设「胜利」；不到点退出不算胜利。
//   ② 门槛 120 秒：与客户端 config.lua 的 NUM.SETTLE_MIN_T 同一个数（两处要一起改）。
//   ③ 玩家主动结算（tetris_settle 信号）时把成就进度写满，极致成就在全部普通成就完成后自动达成
//      （official-guide-concepts.md:7611）。
// v6.39（2026-11-29）——成就从「结算时一并写满」改成「玩法事件逐个挣」：
//   · 图里只留两条信号：tetris_settle（结算）+ **tetris_ach（成就上报，id + delta 两参）**；
//   · 成就的序号/名称/描述/计数/稀有度全部在编辑器的成就页配（`gsts assets:achievements apply`），
//     图只按序号做 `changeAchievementProgressTally`（累计）。加成就不用再改图、不用重新注入。
// v6.40 → v6.41 的两次失败尝试（别再走回头路）：
//   · v6.40 用实体参数 `who` + `AddEntity(PlayerSelf)`：真机 7×ach-fallback / 1×settle-fallback，
//     `who` 一次都没解析成在场玩家 ⇒ 引擎在这条链上不认「自身」符号值。
//   · v6.41 放弃身份、改「房间共享」：PC 端把移动端做的事也记到自己头上（用户复测两次都报这个）。
// v6.42/v6.43（本版）——**座位号**方案，两条腿并行：
//   · 腿①：服务端把「玩家序号」写进**玩家实体**的自定义变量 `tetris_seat`，客户端用
//     `PlayerSelf` 作用域读自己那份；真机实测**读不到**（2026-11-29 18:44 日志：ach 的 seat 参数为空），
//     所以它只是兜底。
//   · 腿②：服务端用信号内置复合「**发送客户端脚本信号**」（带 `目标玩家` 脚）把座位号**定向推**给
//     该玩家的客户端脚本（客户端 `script:RegisterServerSignalHandler('tetris_seat', …)`）。
//     这是引擎按玩家派发的，不依赖任何「自身」猜测 ⇒ 主路径。
//   · v6.43 的两处修正：① 座位号改由**独立定时器每 10 秒补盖一次**（原来只有 boot 3 秒 + grace 115 秒，
//     移动端加入时压根还没写过 ⇒ 它发 ach 时 seat 为空）；② 座位号缺失时**不再房间共享**——只有
//     场上恰好 1 人时才记给他（`ach-single`），否则只打 `ach-noseat` 不记账（宁可丢一次，也不错记给别人）。
//   · 客户端收到定向推送后会立刻用 `tetris_ach(id=98)` 回报一次 ⇒ 服务端打 `push-ack`，
//     用来证明腿②真的到达了客户端（客户端 print 不进 Beyond 日志，只能这样取证）。
//
// 与参考图的两处差别（都是因为本图挂在**静态实体**上，不是玩家实体）：
//   · 参考图挂在玩家实体上，每个玩家进关各起一个 60 秒定时器；本图只有一份实例 ⇒ 到点给
//     「场上所有玩家」盖章，并每 115 秒重复一次（晚进场的玩家最晚等一个周期）。
//   · 进关 3 秒后先给在场玩家盖「失败 + 合法退出」的底章：不满 2 分钟就走的，按普通失败算，
//     不按「逃跑」算（逃跑有单独的逃跑分数和连续逃跑惩罚）。
//
// 前置条件（编辑器里，代码做不了）：
//   · 外围系统管理 → 成就：至少配 5 个普通成就（名称 + 图标齐全）极致成就才会生效；
//     「允许房间内游玩结算成就」要勾上，否则房间组队时本图的成就节点不生效。
//   · 普通成就的序号要在**编辑器成就页里配的序号**上——图不再有 ACH_MAX：客户端发哪个序号、
//     服务端就落哪个序号（v6.38 那个 1..10 的循环已删）。
//
// 顺序依据：官方文档「关卡结算状态需要在游玩过程中动态修改，在调用结算关卡节点后，会按各玩家当前的
// 结算状态进行结算」⇒ 必须先设状态，再调结算关卡。
// 玩家实体的取法与 examples/lantern/src/game.ts:87-93 一致（getListOfPlayerEntitiesOnTheField）。
import { g } from 'genshin-ts/runtime/core'
import { str } from 'genshin-ts/runtime/value'
import { SettlementStatus } from 'genshin-ts/definitions/enum'
import { Signal } from './resources/signals.js'

// 进关后先等 3 秒（实体创建落在批量创建期，太早起定时器可能注册失败），
// 再起每 55 秒重复一次的宽限定时器；第一次到点 ≈ 进关 58 秒。
// v6.41：宽限期从 120 收到 **115**，和当时客户端的 120 秒闸对齐——客户端闸从「脚本起来」算，
// 服务端从「进关 3 秒后」才开始计时，留 2 秒余量，避免玩家刚满闸就按结算却拿到「未到点」的失败章。
// v6.45（用户 2026-11-29）：客户端闸 120 → **60**（不要让玩家自己算），服务端同步收到 **55**
// （60 − 3 秒起步 − 2 秒余量）。两处一起改，只改一边就会出现「客户端说能结算、服务端给失败章」。
const BOOT_SEC = 3
const GRACE_SEC = 55
const TIMER_BOOT = 'tetris_boot'
const TIMER_GRACE = 'tetris_grace'
// v6.43：座位号补盖定时器（每 10 秒一次）。
// 起因（2026-11-29 18:44 真机日志）：座位号只在 boot（进关 3 秒）与 grace（115 秒）各写一次，
// 移动端加入时压根还没写过 ⇒ 它发 ach 时 seat 为空，服务端只能走房间共享。晚进场的玩家
// 最晚要等一个宽限周期（v6.45 起 55 秒）才拿到座位号，这期间它的成就必然错记给别人。
const TIMER_SEAT = 'tetris_seat_stamp'
const SEAT_STAMP_SEC = 10
// v6.42：玩家实体上的 int 自定义变量名（玩家模板 1086324737 已声明，默认 0）。
// 服务端写「玩家序号」，客户端用 PlayerSelf 作用域读出来，随信号发回 ⇒ 服务端据此还原玩家实体。
const SEAT_VAR = 'tetris_seat'
// v6.43：客户端收到定向推送后用它回报（tetris_ach 的 id 参数取这个值），服务端只打点不记账。
// 目的：证明「发送客户端脚本信号」真的到达了该玩家的客户端（客户端 print 不进 Beyond 日志）。
const SEAT_ACK_ID = 98n

const graph = g
  .server({ id: 1082130480, variables: { armed: false } })
  // ① 进关：先起一个 3 秒的一次性定时器（真正的初始化放到它的回调里）
  .on('whenEntityIsCreated', (_e: any, f: any) => {
    f.startTimer(f.getSelfEntity(), TIMER_BOOT, false, [BOOT_SEC])
  })
  // ② 定时器：boot = 盖底章 + 起座位号/宽限定时器；seat = 补盖座位号；grace = 盖「胜利」章
  .on('whenTimerIsTriggered', (evt: any, f: any) => {
    f.doubleBranch(
      f.equal(evt.timerName, new str(TIMER_BOOT)),
      () => {
        f.printString('tetris-boot')
        // v6.43：座位号 10 秒一次补盖（与 115 秒宽限期解耦）
        f.startTimer(f.getSelfEntity(), TIMER_SEAT, true, f.assemblyList([SEAT_STAMP_SEC], 'float'))
        f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
          f.setPlayerEscapeValidity(p, true)
          f.setPlayerSettlementSuccessStatus(p, SettlementStatus.Defeat)
          // 座位号：写进该玩家实体的自定义变量（腿①的兜底数据源）+ 定向推给它的客户端脚本（腿②）
          const seatId = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
          f.setCustomVariable(p, new str(SEAT_VAR), seatId, true)
          f.sendSignalToClientScript('tetris_seat', p, seatId)
        })
        f.printString('seat-stamp')
        f.startTimer(f.getSelfEntity(), TIMER_GRACE, true, f.assemblyList([GRACE_SEC], 'float'))
      },
      () => {
        f.doubleBranch(
          f.equal(evt.timerName, new str(TIMER_SEAT)),
          () => {
            // 每 10 秒给场上每个玩家补一次座位号（晚进场的最多等 10 秒）
            f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
              const seatId = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
              f.setCustomVariable(p, new str(SEAT_VAR), seatId, true)
              f.sendSignalToClientScript('tetris_seat', p, seatId)
            })
            f.printString('seat-tick')
          },
          () => {
            f.doubleBranch(
              f.equal(evt.timerName, new str(TIMER_GRACE)),
              () => {
                f.set('armed', true)
                f.printString('tetris-grace-victory')
                f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
                  f.setPlayerEscapeValidity(p, true)
                  f.setPlayerSettlementSuccessStatus(p, SettlementStatus.Victory)
                })
              },
              () => {}
            )
          }
        )
      }
    )
  })
  // ③ 主动结算：客户端满 2 分钟（v6.41 起 = 从进关卡起算，看菜单也算）后才发信号。
  //    **不按发送者覆盖任何人的结算状态**：每人的结算状态在 ①② 里已经按「进关时长」写好了
  //    （不到 120 秒 = 失败 + 合法退出；到点 = 胜利），这里只把**关卡**结算掉。
  //    `结算关卡` 本身就是**房间级**动作（没有「让单个玩家离开关卡」的节点）⇒ 谁按都结束这一局。
  .onSignal(Signal.tetris_settle, (evt: any, f: any) => {
    f.printString('settle-recv')
    // v6.42：座位号 → 玩家实体（只用于取证：这条链能不能拿到发送者）
    const who = f.queryEntityByGuid(f.getPlayerGuidByPlayerId(evt.params.seat))
    f.doubleBranch(
      f.queryIfEntityIsOnTheField(who),
      () => {
        f.printString('settle-seat')
      },
      () => {
        f.printString('settle-noseat')
      }
    )
    // 安全网：服务端自己的时钟说「还没到宽限期」时，不要把人判成胜利（客户端 120 秒闸是唯一的正常入口，
    // 这里只在极端情况下兜底）。到了宽限期 ⇒ 场上每人补盖「胜利」，防晚进场的人被 120 秒周期漏掉。
    const players = f.getListOfPlayerEntitiesOnTheField()
    f.doubleBranch(
      f.get('armed'),
      () => {
        f.listIterationLoop(players, (p: any) => {
          f.setPlayerEscapeValidity(p, true)
          f.setPlayerSettlementSuccessStatus(p, SettlementStatus.Victory)
        })
        f.printString('settle-victory')
      },
      () => {
        f.printString('settle-early')
      }
    )
    f.settleStage()
    f.printString('settle-stage')
  })
  // ④ 成就上报（v6.39）：客户端在玩法事件点发 tetris_ach（id + delta + seat），这里转成正式的
  //    changeAchievementProgressTally（**累计**语义）。目标计数/名称/图标都在编辑器的成就页配，
  //    图里只知道序号 ⇒ 客户端负责「哪个序号、加多少」，服务端只负责落账。
  //    v6.43 的记账规则（三条，别改回房间共享）：
  //      1. id == 98 ⇒ 客户端收到座位号定向推送的回报，只打 `push-ack`；
  //      2. 座位号能还原成在场的玩家实体 ⇒ 只记给他（`ach-seat`）；
  //      3. 座位号缺失 ⇒ 场上恰好 1 人才记（`ach-single`），多人时**不记账**只打 `ach-noseat`
  //         （宁可丢一次，也不错记给队友——v6.41 的房间共享被用户复测否掉两次）。
  //    v6.51（用户 2026-11-30「有一个成就反复被触发」）：上面两条记账路径都先查
  //    `queryIfAchievementIsCompleted(who, achId)`——已完成 ⇒ 不累计、不推 `tetris_ach_toast`，
  //    只打 `ach-done-skip` / `ach-single-done`。
  //    v6.59（用户复测「积少成多还是反复弹出」）：v6.51 的**先查后写**只挡住了「已经完成之后的增量」，
  //    完成那一局里 1..9 行的每一笔仍然会推卡（日志实证 `ach-seat` 与 `ach-q` 前查全 false）。
  //    改成 **先查（跳过已完成）→ 记账 → 再查（是否刚好达成）**：只有第二查为 true 才推卡，
  //    其余增量只打 `ach-progress-only` / `ach-single-progress`。这一次同时把「记账后同拍能否读到新值」
  //    变成可观测事实（true ⇒ `ach-done-now`；永远 false ⇒ 日志里只有 progress-only，回退方案另行选）。
  .onSignal(Signal.tetris_ach, (evt: any, f: any) => {
    const achId = evt.params.id
    const achDelta = evt.params.delta
    f.doubleBranch(
      f.equal(achId, SEAT_ACK_ID),
      () => {
        f.printString('push-ack')
        // v6.44 诊断：ack 的 delta 现在携带**客户端缓存的座位号**（v6.43 传的是常数 1）。
        // 判据：两个 ack 的 delta 不同（如 d5 与 d1）⇒ 每个客户端只收到「发给自己」的推送；
        //       两个 delta 相同 ⇒ 推送被广播给所有客户端，大家缓存到的是同一个座位号（那就是串号的根因）。
        f.doubleBranch(
          f.equal(achDelta, 5n),
          () => {
            f.printString('ack-d5')
          },
          () => {
            f.doubleBranch(
              f.equal(achDelta, 1n),
              () => {
                f.printString('ack-d1')
              },
              () => {
                f.printString('ack-dx')
              }
            )
          }
        )
      },
      () => {
        const who = f.queryEntityByGuid(f.getPlayerGuidByPlayerId(evt.params.seat))
        f.doubleBranch(
          f.queryIfEntityIsOnTheField(who),
          () => {
            // v6.51 去重（用户 2026-11-30 反馈「有一个成就反复被触发」）：
            // 进度是**累计持久**的，但 v6.49 每次收到增量都会推一张「达成」卡 ⇒ 成就完成之后，
            // 每局前 10 次消行仍会各弹一次（客户端 10 行封顶只在单次脚本生命内有效）。
            // 已完成 ⇒ 不累计、不推卡，只打 `ach-done-skip`。**先查后写**，不依赖「写完当拍能否读到」。
            f.doubleBranch(
              f.queryIfAchievementIsCompleted(who, achId),
              () => {
                f.printString('ach-done-skip')
              },
              () => {
                f.changeAchievementProgressTally(who, achId, achDelta)
                // v6.59：记账后再查一次——只有「这一笔刚好把成就做满」才推卡。
                // 旧版 v6.49 每笔增量都推一张「达成」卡，用户看到的就是「积少成多反复弹出」。
                f.doubleBranch(
                  f.queryIfAchievementIsCompleted(who, achId),
                  () => {
                    f.sendSignalToClientScript('tetris_ach_toast', who, achId)
                    f.printString('ach-done-now')
                    f.printString('toast-who')
                  },
                  () => {
                    f.printString('ach-progress-only')
                  }
                )
                f.printString('ach-seat')
              }
            )
            // v6.44 诊断：把「哪个成就」与「记到了哪个座位」拆成两条独立打点，文本日志就能还原。
            // 先打成就序号（ach2..ach6 = 该篇成就表里的序号；1 是极致成就，不发）；
            // 再打座位（p5 = PC 端玩家序号 5，p1 = 移动端 1；来自 2026-11-29 18:44 日志实测）。
            f.doubleBranch(
              f.equal(achId, 2n),
              () => {
                f.printString('ach2')
              },
              () => {
                f.doubleBranch(
                  f.equal(achId, 3n),
                  () => {
                    f.printString('ach3')
                  },
                  () => {
                    f.doubleBranch(
                      f.equal(achId, 4n),
                      () => {
                        f.printString('ach4')
                      },
                      () => {
                        f.doubleBranch(
                          f.equal(achId, 5n),
                          () => {
                            f.printString('ach5')
                          },
                          () => {
                            f.doubleBranch(
                              f.equal(achId, 6n),
                              () => {
                                f.printString('ach6')
                              },
                              () => {
                                f.printString('ach?')
                              }
                            )
                          }
                        )
                      }
                    )
                  }
                )
              }
            )
            f.doubleBranch(
              f.equal(evt.params.seat, 5n),
              () => {
                f.printString('p5')
              },
              () => {
                f.doubleBranch(
                  f.equal(evt.params.seat, 1n),
                  () => {
                    f.printString('p1')
                  },
                  () => {
                    f.printString('p?')
                  }
                )
              }
            )
          },
          () => {
            const players = f.getListOfPlayerEntitiesOnTheField()
            f.doubleBranch(
              f.equal(f.getListLength(players), 1n),
              () => {
                f.listIterationLoop(players, (p: any) => {
                  // v6.51：同样先查完成，已完成就不再累计/推卡（单人也走这条，避免跨局重弹）。
                  f.doubleBranch(
                    f.queryIfAchievementIsCompleted(p, achId),
                    () => {
                      f.printString('ach-single-done')
                    },
                    () => {
                      f.changeAchievementProgressTally(p, achId, achDelta)
                      // v6.59：同座位分支——记账后复查，只有刚好达成才推卡。
                      f.doubleBranch(
                        f.queryIfAchievementIsCompleted(p, achId),
                        () => {
                          f.sendSignalToClientScript('tetris_ach_toast', p, achId)
                          f.printString('ach-single-done-now')
                          f.printString('toast-single')
                        },
                        () => {
                          f.printString('ach-single-progress')
                        }
                      )
                      f.printString('ach-single')
                    }
                  )
                })
              },
              () => {
                f.printString('ach-noseat')
              }
            )
          }
        )
      }
    )
  })

export default graph
