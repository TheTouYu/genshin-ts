// 俄罗斯方块「真结算」服务端节点图（地图 hl 1073741834，地图内图名 _GSTS_graph）
// ⚠ 地图里这张图的实际 id 是 1073741825（首次 create 自动分配，2026-11-29 读图实测）；下面 g.server 的 id
//   只是编写期的值，注入（replace 模式）时会被替换成目标图 id。挂在关卡实体 1094713345 上。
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
// v6.40（2026-11-29，用户试玩反馈：双设备时成就/结算全落到 PC 身上）——**按发送者归属**：
//   · 两条信号各加一个实体参数 `who`：客户端发信号时 `AddEntity(Enum.CustomVariableEntityType.PlayerSelf)`
//     （官方 Lua 文档 `ServerSignal:AddEntity(entityValue: integer)`，客户端拿不到实体 id，能填的就是这种自身符号值）；
//   · 服务端优先用 `who` 落账；`who` 不合法（不在场/空）时回落到 v6.39 的「场上玩家列表第 0 个」并打
//     `ach-fallback` / `settle-fallback`，保证单机路径不会因为新参数坏掉。
//   判定依据（真实日志 2026-11-29 04:40 批次）：34/34 条「监听信号」记录的三出参恒为关卡实体（1），
//   拿不到发送者；而 `Increase Achievement Progress Tally` 的 IN0 全是实体 2 —— 即 `players[0]` 的硬编码。
//
// 与参考图的两处差别（都是因为本图挂在**静态实体**上，不是玩家实体）：
//   · 参考图挂在玩家实体上，每个玩家进关各起一个 60 秒定时器；本图只有一份实例 ⇒ 到点给
//     「场上所有玩家」盖章，并每 120 秒重复一次（晚进场的玩家最晚等一个周期）。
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
// 再起每 120 秒重复一次的宽限定时器；第一次到点 ≈ 进关 123 秒。
const BOOT_SEC = 3
const GRACE_SEC = 120
const TIMER_BOOT = 'tetris_boot'
const TIMER_GRACE = 'tetris_grace'

const graph = g
  .server({ id: 1082130480, variables: { armed: false } })
  // ① 进关：先起一个 3 秒的一次性定时器（真正的初始化放到它的回调里）
  .on('whenEntityIsCreated', (_e: any, f: any) => {
    f.startTimer(f.getSelfEntity(), TIMER_BOOT, false, [BOOT_SEC])
  })
  // ② 定时器：boot = 盖底章 + 起宽限定时器；grace = 到点盖「胜利」章（每 120 秒重复）
  .on('whenTimerIsTriggered', (evt: any, f: any) => {
    f.doubleBranch(
      f.equal(evt.timerName, new str(TIMER_BOOT)),
      () => {
        f.printString('tetris-boot')
        f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
          f.setPlayerEscapeValidity(p, true)
          f.setPlayerSettlementSuccessStatus(p, SettlementStatus.Defeat)
        })
        f.startTimer(f.getSelfEntity(), TIMER_GRACE, true, f.assemblyList([GRACE_SEC], 'float'))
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
  })
  // ③ 主动结算：客户端满 2 分钟后才发信号，带 `who`（发送者玩家实体）。
  //    这里再核一次 armed（服务端自己的时钟），没到点就按「未定」结算（不给胜利也不给失败）；到点 = 胜利。
  //    ⚠ v6.39：这里**不再**把成就写满（v6.38 是 1..ACH_MAX 各写 999999）——成就改由玩法事件
  //    在 tetris_ach 通道里逐个挣（见 ④）。图里读不到目标计数，所以只做加法、由引擎判完成。
  .onSignal(Signal.tetris_settle, (evt: any, f: any) => {
    f.printString('settle-recv')
    const who = evt.params.who
    const settleTarget = (target: any) => {
      f.setPlayerEscapeValidity(target, true)
      f.doubleBranch(
        f.get('armed'),
        () => {
          f.setPlayerSettlementSuccessStatus(target, SettlementStatus.Victory)
          f.printString('settle-victory')
        },
        () => {
          f.setPlayerSettlementSuccessStatus(target, SettlementStatus.Undefined)
          f.printString('settle-early')
        }
      )
    }
    f.doubleBranch(
      f.queryIfEntityIsOnTheField(who),
      () => {
        f.printString('settle-who')
        settleTarget(who)
      },
      () => {
        const players = f.getListOfPlayerEntitiesOnTheField()
        f.doubleBranch(
          f.getListLength(players) > 0n,
          () => {
            f.printString('settle-fallback')
            settleTarget(f.getCorrespondingValueFromList(players, 0n))
          },
          () => {
            f.printString('settle-noplayer')
          }
        )
      }
    )
    f.settleStage()
    f.printString('settle-stage')
  })
  // ④ 成就上报（v6.39）：客户端在玩法事件点发 tetris_ach（id + delta + who），这里转成正式的
  //    changeAchievementProgressTally（**累计**语义）。目标计数/名称/图标都在编辑器的成就页配，
  //    图里只知道序号 ⇒ 客户端负责「哪个序号、加多少」，服务端只负责落账。
  //    一次性成就（目标 1）传 delta=1；计数型（累计 10 行、累计 50 块）传本局增量。
  //    v6.40：优先落给发送者 who；who 不在场 ⇒ 回落「场上玩家列表第 0 个」（单机老路径）。
  .onSignal(Signal.tetris_ach, (evt: any, f: any) => {
    const who = evt.params.who
    f.doubleBranch(
      f.queryIfEntityIsOnTheField(who),
      () => {
        f.changeAchievementProgressTally(who, evt.params.id, evt.params.delta)
        f.printString('ach-who')
      },
      () => {
        const players = f.getListOfPlayerEntitiesOnTheField()
        f.doubleBranch(
          f.getListLength(players) > 0n,
          () => {
            f.changeAchievementProgressTally(
              f.getCorrespondingValueFromList(players, 0n),
              evt.params.id,
              evt.params.delta
            )
            f.printString('ach-fallback')
          },
          () => {
            f.printString('ach-noplayer')
          }
        )
      }
    )
  })

export default graph
