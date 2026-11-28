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
// v6.41（2026-11-29，用户复测：移动端结算仍落到 PC）——**放弃按发送者归属**，改「各按自己的状态 + 房间共享」：
//   · 结算：不再按 who 覆盖任何人的状态，只 `settleStage()`；每人的胜利/失败由 ①② 按「进关时长」定。
//   · 成就：场上每个玩家都加同一份增量（房间共享），保证两边设备都真的涨。弹窗留给本机 Lua 通知系统。
//   · 取证：05:5x 与 06:0x 两批真机日志里 who 一次都没解析成玩家实体（7×ach-fallback、1×settle-fallback）；
//     客户端 Lua 的 print 不进 Beyond_Debug_Log，所以客户端侧只能靠「信号带回服务端再打点」观测。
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
// 再起每 115 秒重复一次的宽限定时器；第一次到点 ≈ 进关 118 秒。
// v6.41：宽限期从 120 收到 **115**，是为了和客户端的 120 秒闸对齐——客户端闸从「脚本起来」算，
// 服务端从「进关 3 秒后」才开始计时，留 2 秒余量，避免玩家在 120 秒刚到就按结算却拿到「未到点」的失败章。
const BOOT_SEC = 3
const GRACE_SEC = 115
const TIMER_BOOT = 'tetris_boot'
const TIMER_GRACE = 'tetris_grace'
// v6.42：玩家实体上的 int 自定义变量名（玩家模板 1086324737 已声明，默认 0）。
// 服务端写「玩家序号」，客户端用 PlayerSelf 作用域读出来，随信号发回 ⇒ 服务端据此还原玩家实体。
const SEAT_VAR = 'tetris_seat'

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
          // v6.42：把「座位号」写进该玩家实体的自定义变量 tetris_seat
          //（玩家模板 1086324737 上已声明 int 变量；客户端用 PlayerSelf 作用域读自己那份）
          const seatId = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
          f.setCustomVariable(p, new str(SEAT_VAR), seatId, true)
          // v6.42b（路线②）：再走「发送客户端脚本信号」把座位号**定向**推给该玩家的客户端脚本
          //（这条复合带 `目标玩家` 脚，引擎按玩家派发 ⇒ 客户端拿到的就是自己的座位号）
          // 路线②：把座位号定向推给该玩家的客户端脚本（目标玩家 = p，参数 = 玩家序号）
          f.sendSignalToClientScript('tetris_seat', p, seatId)
        })
        f.printString('seat-stamp')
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
              // 晚进场的玩家也要拿到座位号（每 115 秒补盖一次）
              const seatId = f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p))
          f.setCustomVariable(p, new str(SEAT_VAR), seatId, true)
          // 路线②：晚进场的玩家也补推一次座位号（seatId 与上面那次写入同一个值）
          f.sendSignalToClientScript('tetris_seat', p, f.getPlayerIdByPlayerGuid(f.queryGuidByEntity(p)))
            })
          },
          () => {}
        )
      }
    )
  })
  // ③ 主动结算：客户端满 2 分钟（v6.41 起 = 从进关卡起算，看菜单也算）后才发信号。
  //    **不再按发送者覆盖任何人的结算状态**（v6.41）：每玩家的结算状态在 ①② 里已经按「进关时长」
  //    写好了（不到 120 秒 = 失败 + 合法退出；到点 = 胜利），这里只把**关卡**结算掉。
  //    为什么不按 who 写：引擎在「客户端脚本 → 服务器信号」这条链上不提供发送者身份（见 v6.40 注释，
  //    2026-11-29 05:5x 与 06:0x 两批真机日志：7×ach-fallback / 1×settle-fallback，who 全部非法）；
  //    而 `结算关卡` 本身就是**房间级**动作（没有「让单个玩家离开关卡」的节点）⇒ 谁按都结束这一局。
  //    ⚠ v6.39：这里**不再**把成就写满（v6.38 是 1..ACH_MAX 各写 999999）——成就改由玩法事件
  //    在 tetris_ach 通道里逐个挣（见 ④）。图里读不到目标计数，所以只做加法、由引擎判完成。
  .onSignal(Signal.tetris_settle, (evt: any, f: any) => {
    f.printString('settle-recv')
    // v6.42：座位号 → 玩家实体（只用于判定/取证，结算本身是房间级动作）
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
  // ④ 成就上报（v6.39）：客户端在玩法事件点发 tetris_ach（id + delta），这里转成正式的
  //    changeAchievementProgressTally（**累计**语义）。目标计数/名称/图标都在编辑器的成就页配，
  //    图里只知道序号 ⇒ 客户端负责「哪个序号、加多少」，服务端只负责落账。
  //    一次性成就（目标 1）传 delta=1；计数型（累计 10 行、累计 50 块）传本局增量。
  //    **v6.41：按房间共享记账**——场上每个玩家都加同一份增量。理由与代价写在这里，别当 bug 改回去：
  //      · 想按「谁做的」记，就必须知道发送者；引擎这条链上没有身份（见 ③ 注释的三条取证）；
  //      · 房间共享的代价 = 队友也会同步完成（本作是「同一房间一起玩」，成就页看到的是同一个进度）；
  //      · 收益 = 移动端玩家自己也一定拿到（v6.40 的实测是移动端全落空、PC 独吞）；
  //      · 「弹窗弹在谁屏幕上」不靠这条链——v6.42 的通知系统在本机 Lua 里触发，谁做谁自己的屏幕弹。
  .onSignal(Signal.tetris_ach, (evt: any, f: any) => {
    const achId = evt.params.id
    const achDelta = evt.params.delta
    // v6.42：按座位号把账落到「真正做这件事的那个玩家」身上。
    const who = f.queryEntityByGuid(f.getPlayerGuidByPlayerId(evt.params.seat))
    f.doubleBranch(
      f.queryIfEntityIsOnTheField(who),
      () => {
        f.changeAchievementProgressTally(who, achId, achDelta)
        f.printString('ach-seat')
      },
      () => {
        // 座位号没读到（或不在场）⇒ 回落 v6.41 的房间共享，保证成就不会静默丢失
        const players = f.getListOfPlayerEntitiesOnTheField()
        f.doubleBranch(
          f.getListLength(players) > 0n,
          () => {
            f.listIterationLoop(players, (p: any) => {
              f.changeAchievementProgressTally(p, achId, achDelta)
            })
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
