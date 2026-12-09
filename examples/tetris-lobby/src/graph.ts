// 俄罗斯方块「多人大厅」服务端节点图（地图 hl 1073741834）—— v1.0，2026-12-07
//
// 职责（契约见 workspace/tetris/docs/multiplayer-server-data.md）：
//   1) 1Hz 轮询 getListOfPlayerEntitiesOnTheField()，把大厅状态压成 3 个 int
//      （tetris_lobby_state / _seats / _seats_hi）+ 1 个身份 int（tetris_lobby_me）
//      写进**每个玩家实体**的自定义变量；同时用「发送客户端脚本信号」定向推一拍。
//   2) 收客户端动作信号 tetris_lobby_action(kind, arg, seat)，改状态；版本号每次状态变化 +1。
//   3) 阶段机：VOTE(20s) → SEAT(30s) → READY(60s) → COUNT(3s) → PLAY（N1–N6，见契约 §5）。
//      2026-12-08 改：投票窗口 15s→20s，且 allVoted 用「开局快照的投票人集合」而不是每拍动态人数。
//
// 为什么写进玩家实体 + 定向推信号（而不是房间级变量）：客户端没有玩家列表、没有"谁进来了"、
// PlayerSelf 读自定义变量在真机**读不到**（v6.42 否定）——身份与状态只能服务端按人写、按人推。
// 这条通道是 v6.42/v6.43 真机验证过的（tetris_seat），本图只是换了变量名与参数表。
//
// v1 的三处**有意的实现偏差**（契约文档仍是设计口径，偏差写在这里并在 docs 里同步）：
//   a) 逻辑玩家号 = 引擎玩家序号（getPlayerIdByPlayerGuid），沿用 tetris_seat 已验证的取值；
//      契约 §1 说"座位号是服务端自己编的逻辑号 1..8"，v1 先不管，等真机确认序号范围再收紧。
//      代价：座位表每个槽 4 位，要求引擎序号 ≤15（实测样例 5/1 满足）。
//   b) 不写 tetris_assign（定向分配）：客户端能从广播的座位表 + 自己的 tetris_lobby_me 本地推出
//      对/角色/队伍/队友（core_seatwire.M.assignFor 就是干这个的）。少一个变量、少 8 次定向写。
//   c) 随机分配不由服务端做：客户端从座位表里自己挑空槽发 claim，服务端先到先得（N3/N4 不变）。
//
// 变量（全部是**图变量**，随 GIA 走，不需要在 .gil 里单独声明；写进玩家实体的才是 .gil 资产）：
//   stage/mode/coopVotes/pvpVotes/votedCount/readyMask/readyCount/secsLeft/version/
//   seatLo/seatHi/voteMap/seatsFilled/players/activePairs
//
// ⚠ 写玩家实体的 4 个变量必须在玩家模板（1086324737）上声明过 int 自定义变量，
//   否则真机 setCustomVariable 静默失败（编辑器/资产侧操作，见 docs 的待办）。
import { g } from 'genshin-ts/runtime/core'
import { str } from 'genshin-ts/runtime/value'
import { Signal } from './resources/signals.js'

// ===== 常量（改数值只改这里；与客户端 core_seatwire.M.TIME / M.STAGE 同源）=====
const BOOT_SEC = 3
const TICK_SEC = 1
const TIMER_BOOT = 'tetris_lobby_boot'
const TIMER_TICK = 'tetris_lobby_tick'

const V_STATE = 'tetris_lobby_state'
const V_SEATS = 'tetris_lobby_seats'
const V_SEATS_HI = 'tetris_lobby_seats_hi'
const V_ME = 'tetris_lobby_me'

// 阶段码 = core_seatwire.M.STAGE（0=未开局 1=VOTE 2=SEAT 3=READY 4=COUNT 5=PLAY）
const S_VOTE = 1n
const S_SEAT = 2n
const S_READY = 3n
const S_COUNT = 4n
const S_PLAY = 5n
// 各阶段时限（秒）= core_seatwire.M.TIME
// 2026-12-08 用户口径：投票窗口 15s → **20s**，且窗口最多等 20s、**不等设备**——
// 晚于窗口才加载进来的设备不参与本局投票（他们进局时已过 VOTE，只能选座/观战）。
// 判据已从「每拍动态人数」改成「开局定一次的投票人集合」= 图变量 voters（见 tick 段）。
const T_VOTE = 20n
const T_SEAT = 30n
const T_READY = 60n
const T_COUNT = 3n
// 版本只有 5 位（0..31 回绕）——倒计时**不进**版本，只有状态变化才 +1（契约 §4.3）
const V_MASK = 32n

const KIND_VOTE = 1n
const KIND_CLAIM = 2n
const KIND_READY = 3n
const KIND_FORCE = 5n
const KIND_ACK = 9n

function bumpVersion(f: any) {
  f.set('version', f.moduloOperation(f.addition(f.get('version'), 1n), V_MASK))
}

const graph = g
  .server({
    // 批量注入（gsts --config，非单文件）**忽略 config.inject.nodeGraphId**，直接用 GIA 内的
    // graph id 找目标图（gsts.ts 注释：批量模式忽略配置 id、用 GIA 内 id 推断）。所以这里必须
    // 写**沙箱/真实地图里那张图的真实 id**：沙箱副本 2026-12-07 创建 = 1073741827。
    id: 1073741827,
    // 注入会把目标图**改名**成这里的 name（2026-12-07 沙箱实测：省略 name 时图被改成
    // "_GSTS_graph"，与关卡图上已有的真结算图同名）。显式给 name 才能保住 _GSTS_lobby。
    name: '_GSTS_lobby',
    variables: {
      stage: 1n,          // 进关即 VOTE（合同 §5：进关 3s 后第一拍全量）
      mode: 0n,
      coopVotes: 0n,
      pvpVotes: 0n,
      votedCount: 0n,
      readyMask: 0n,
      readyCount: 0n,
      secsLeft: T_VOTE,
      version: 1n,
      seatLo: 0n,         // 槽1..4（低 16 位）；高 16+ 是阶段/版本，推流时重打包
      seatHi: 0n,         // 槽5..8
      voteMap: 0n,        // 每个玩家 2 位：0=未投 1=合作 2=对抗（键 = 引擎序号-1）
      seatsFilled: 0n,    // 已占槽数（避免每拍扫 8 个槽）
      players: 0n,
      activePairs: 1n,
      // 本局**投票人集合**（人数快照）。用户 2026-12-08 口径：窗口不等设备。
      // 规则：第一票落下之前跟随实时人数（慢加载的队友还来得及被算进来）；
      // 第一票一落下就冻结 —— 之后才进来的不参与本局投票，allVoted 也不会被他们拖长。
      voters: 0n,
      // 每拍重算的"两人齐的对数"（2026-12-07 复核 B1 修：SEAT→READY 的判据必须是它，
      // 不能拿 seatsFilled=已占槽数——两人各占不同对的旋转手槽也会让 seatsFilled 达标）。
      fullPairs: 0n,
    },
  })

  // ① 进关：等 3 秒再起轮询（实体创建落在批量创建期，太早起定时器可能注册失败——同 settle 图）
  .on('whenEntityIsCreated', (_e: any, f: any) => {
    f.startTimer(f.getSelfEntity(), TIMER_BOOT, false, [BOOT_SEC])
  })

  // ② 定时器：boot 初始化 + 起 1Hz 心跳；tick 推状态机 + 写变量 + 定向推送
  .on('whenTimerIsTriggered', (evt: any, f: any) => {
    if (f.equal(evt.timerName, new str(TIMER_BOOT))) {
      f.printString('lobby-boot')
      f.set('stage', S_VOTE)
      f.set('secsLeft', T_VOTE)
      f.set('voters', 0n)          // 投票人集合在 VOTE 的第一拍重新快照
      f.set('version', 1n)
      f.startTimer(f.getSelfEntity(), TIMER_TICK, true, [TICK_SEC])
    } else {
      // ===== 每拍：人数 / 对数 =====
      const nPlayers = f.getListLength(f.getListOfPlayerEntitiesOnTheField())
      f.set('players', nPlayers)
      if (f.equal(nPlayers, 0n)) {
        f.set('activePairs', 1n)
      } else {
        // B2 修（2026-12-07 复核）：奇数人按 **floor(n/2)** 配对，落单者由客户端 assignFor
        // 自动判观战（N5）。原来用 ceil(n/2) ⇒ need=2*ceil > n，奇数人永远坐不满，
        // SEAT 30s 超时回 VOTE，大厅死循环（reviewer 用 200 拍模拟复现：无一次 READY）。
        const ap = f.division(nPlayers, 2n)
        if (f.lessThan(ap, 1n)) {
          f.set('activePairs', 1n)
        } else if (f.greaterThan(ap, 4n)) {
          f.set('activePairs', 4n)
        } else {
          f.set('activePairs', ap)
        }
      }
      // ===== 每拍：重算"两人齐"的对数（B1 修）=====
      // 槽序唯一口径（契约 §3.2）：slot1/2=对1（奇=旋转手、偶=行动手），slot3/4=对2，5/6=对3，7/8=对4。
      // 对 k 齐 = 该对两个槽的 4 位玩家号都 > 0。先用 0 覆盖，再逐对 +1（不扫表、不用循环）。
      f.set('fullPairs', 0n)
      if (f.greaterThan(f.bitwiseAnd(f.get('seatLo'), 15n), 0n)) {
        if (f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 4n), 15n), 0n)) {
          f.set('fullPairs', f.addition(f.get('fullPairs'), 1n))
        }
      }
      if (f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 8n), 15n), 0n)) {
        if (f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 12n), 15n), 0n)) {
          f.set('fullPairs', f.addition(f.get('fullPairs'), 1n))
        }
      }
      if (f.greaterThan(f.bitwiseAnd(f.get('seatHi'), 15n), 0n)) {
        if (f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(f.get('seatHi'), 4n), 15n), 0n)) {
          f.set('fullPairs', f.addition(f.get('fullPairs'), 1n))
        }
      }
      if (f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(f.get('seatHi'), 8n), 15n), 0n)) {
        if (f.greaterThan(f.bitwiseAnd(f.rightShiftOperation(f.get('seatHi'), 12n), 15n), 0n)) {
          f.set('fullPairs', f.addition(f.get('fullPairs'), 1n))
        }
      }
      // ===== 每拍：投票人集合快照（用户 2026-12-08 口径：窗口最多等 20s、不等设备）=====
      // 为什么不是"每拍用 players"：动态人数会让 allVoted 抖 —— 有人掉线则 votedCount 永远追不上，
      // 有人晚加载则窗口被悄悄拉长。改为：**第一票落下之前** voters 跟随实时人数（慢加载的队友
      // 还来得及被算进来）；**第一票一落下就冻结**，之后才进来的设备不参与本局投票。
      if (f.equal(f.get('stage'), S_VOTE)) {
        if (f.equal(f.get('votedCount'), 0n)) {
          if (f.lessThan(f.get('voters'), nPlayers)) {
            f.set('voters', nPlayers)
          }
        }
      }
      // ===== 每拍：阶段机（先判"能不能进"，再看倒计时）=====
      const stage = f.get('stage')
      const left = f.get('secsLeft')
      if (f.equal(stage, S_VOTE)) {
        // 全员投完 → 立刻进 SEAT；否则 15s 到也进（0 票/平票 → 合作，N1/N2）
        const allVoted = f.logicalAndOperation(
          f.greaterThan(f.get('voters'), 0n),
          f.greaterThanOrEqualTo(f.get('votedCount'), f.get('voters'))
        )
        if (f.logicalOrOperation(allVoted, f.lessThanOrEqualTo(left, 1n))) {
          if (f.greaterThan(f.get('pvpVotes'), f.get('coopVotes'))) {
            f.set('mode', 1n)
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
        // B1 修：判据 = "两人齐的对数" ≥ 本局对数（不是已占槽数）。
        if (f.greaterThanOrEqualTo(f.get('fullPairs'), f.get('activePairs'))) {
          f.set('stage', S_READY)
          f.set('secsLeft', T_READY)
          bumpVersion(f)
          f.printString('lobby->ready')
        } else if (f.lessThanOrEqualTo(left, 1n)) {
          // 30s 没坐齐 → 回投票（座位保留：玩家已经选好的槽不因超时清空）
          f.set('coopVotes', 0n)
          f.set('pvpVotes', 0n)
          f.set('votedCount', 0n)
          f.set('voteMap', 0n)
          f.set('stage', S_VOTE)
          f.set('secsLeft', T_VOTE)
          f.set('voters', 0n)
          bumpVersion(f)
          f.printString('lobby->vote-timeout')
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
          // 60s 没全准备 → 回投票（N6：房主也可 forceStart，见动作 kind=5）
          f.set('readyMask', 0n)
          f.set('readyCount', 0n)
          f.set('coopVotes', 0n)
          f.set('pvpVotes', 0n)
          f.set('votedCount', 0n)
          f.set('voteMap', 0n)
          f.set('stage', S_VOTE)
          f.set('secsLeft', T_VOTE)
          f.set('voters', 0n)
          bumpVersion(f)
          f.printString('lobby->vote-ready-timeout')
        } else {
          f.set('secsLeft', f.subtraction(left, 1n))
        }
      }
      if (f.equal(stage, S_COUNT)) {
        if (f.lessThanOrEqualTo(left, 1n)) {
          f.set('stage', S_PLAY)
          f.set('secsLeft', 0n)
          bumpVersion(f)
          f.printString('lobby->play')
        } else {
          f.set('secsLeft', f.subtraction(left, 1n))
        }
      }
      // ===== 每拍：写变量 + 定向推送（打包公式与 core_seatwire.M.BITS 字面一致）=====
      f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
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
          f.bitwiseOr(f.bitwiseAnd(f.get('seatLo'), 65535n), f.leftShiftOperation(stageNow, 16n)),
          f.leftShiftOperation(verNow, 19n)
        )
        const seatHiInt = f.bitwiseOr(
          f.bitwiseOr(
            f.bitwiseOr(f.bitwiseAnd(f.get('seatHi'), 65535n), f.leftShiftOperation(stageNow, 16n)),
            f.leftShiftOperation(verNow, 19n)
          ),
          f.leftShiftOperation(1n, 24n)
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

  // ③ 客户端动作（身份靠 seat 自报 + 服务端还原实体；见 signals.ts 头注）
  .onSignal(Signal.tetris_lobby_action, (evt: any, f: any) => {
    const kind = evt.params.kind
    const arg = evt.params.arg
    const seat = evt.params.seat
    const who = f.queryEntityByGuid(f.getPlayerGuidByPlayerId(seat))
    if (f.logicalNotOperation(f.queryIfEntityIsOnTheField(who))) {
      f.printString('lobby-action-nobody')
    } else {
      const seatOk = f.logicalAndOperation(f.greaterThanOrEqualTo(seat, 1n), f.lessThanOrEqualTo(seat, 8n))
      // ---- 投票：arg 0=合作 1=对抗；可改票（先减旧再记新） ----
      if (f.equal(kind, KIND_VOTE)) {
        const inVote = f.logicalAndOperation(
          f.equal(f.get('stage'), S_VOTE),
          f.logicalAndOperation(
            f.logicalOrOperation(f.equal(arg, 0n), f.equal(arg, 1n)),
            seatOk
          )
        )
        if (inVote) {
          const shift = f.multiplication(f.subtraction(seat, 1n), 2n)
          const old = f.bitwiseAnd(f.rightShiftOperation(f.get('voteMap'), shift), 3n)
          if (f.logicalNotOperation(f.equal(old, 0n))) {
            if (f.equal(old, 1n)) {
              f.set('coopVotes', f.subtraction(f.get('coopVotes'), 1n))
            } else {
              f.set('pvpVotes', f.subtraction(f.get('pvpVotes'), 1n))
            }
            f.set('votedCount', f.subtraction(f.get('votedCount'), 1n))
          }
          if (f.equal(arg, 0n)) {
            f.set('coopVotes', f.addition(f.get('coopVotes'), 1n))
          } else {
            f.set('pvpVotes', f.addition(f.get('pvpVotes'), 1n))
          }
          f.set('votedCount', f.addition(f.get('votedCount'), 1n))
          f.set(
            'voteMap',
            f.addition(
              f.subtraction(f.get('voteMap'), f.leftShiftOperation(old, shift)),
              f.leftShiftOperation(f.addition(arg, 1n), shift)
            )
          )
          bumpVersion(f)
          f.printString('lobby-vote')
        } else {
          f.printString('lobby-vote-ignored')
        }
      }
      // ---- 认领座位：arg 1..8 = 槽序（奇数=旋转手，偶数=行动手；槽序唯一口径见契约 §3.2）----
      if (f.equal(kind, KIND_CLAIM)) {
        // I1 修（2026-12-07 复核）：三重守卫
        //   ① 槽号 ≤ activePairs*2（2 人局不能去坐对3/对4 的空槽）；
        //   ② seat 掩到 4 位并拒绝 0（引擎序号 >15 时左移会串进相邻槽）；
        //   ③ 同一玩家不能占第二个槽（否则 seatsFilled 虚高、tag 变 P11、队友判成自己）。
        const seatMasked = f.bitwiseAnd(seat, 15n)
        const dupAny = f.logicalOrOperation(
          f.logicalOrOperation(
            f.logicalOrOperation(
              f.equal(f.bitwiseAnd(f.get('seatLo'), 15n), seatMasked),
              f.equal(f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 4n), 15n), seatMasked)
            ),
            f.logicalOrOperation(
              f.equal(f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 8n), 15n), seatMasked),
              f.equal(f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), 12n), 15n), seatMasked)
            )
          ),
          f.logicalOrOperation(
            f.logicalOrOperation(
              f.equal(f.bitwiseAnd(f.get('seatHi'), 15n), seatMasked),
              f.equal(f.bitwiseAnd(f.rightShiftOperation(f.get('seatHi'), 4n), 15n), seatMasked)
            ),
            f.logicalOrOperation(
              f.equal(f.bitwiseAnd(f.rightShiftOperation(f.get('seatHi'), 8n), 15n), seatMasked),
              f.equal(f.bitwiseAnd(f.rightShiftOperation(f.get('seatHi'), 12n), 15n), seatMasked)
            )
          )
        )
        const inSeat = f.logicalAndOperation(
          f.equal(f.get('stage'), S_SEAT),
          f.logicalAndOperation(
            f.greaterThanOrEqualTo(arg, 1n),
            f.lessThanOrEqualTo(arg, f.multiplication(f.get('activePairs'), 2n))
          )
        )
        if (f.logicalAndOperation(
          inSeat,
          f.logicalAndOperation(f.greaterThan(seatMasked, 0n), f.logicalNotOperation(dupAny))
        )) {
          const idx = f.subtraction(arg, 1n)
          const off = f.multiplication(f.moduloOperation(idx, 4n), 4n)
          if (f.equal(f.division(idx, 4n), 0n)) {
            const cur = f.bitwiseAnd(f.rightShiftOperation(f.get('seatLo'), off), 15n)
            if (f.equal(cur, 0n)) {
              f.set(
                'seatLo',
                f.addition(
                  f.subtraction(f.get('seatLo'), f.leftShiftOperation(cur, off)),
                  f.leftShiftOperation(seatMasked, off)
                )
              )
              f.set('seatsFilled', f.addition(f.get('seatsFilled'), 1n))
              bumpVersion(f)
              f.printString('lobby-claim')
            } else {
              f.printString('lobby-claim-busy')
            }
          } else {
            const cur = f.bitwiseAnd(f.rightShiftOperation(f.get('seatHi'), off), 15n)
            if (f.equal(cur, 0n)) {
              f.set(
                'seatHi',
                f.addition(
                  f.subtraction(f.get('seatHi'), f.leftShiftOperation(cur, off)),
                  f.leftShiftOperation(seatMasked, off)
                )
              )
              f.set('seatsFilled', f.addition(f.get('seatsFilled'), 1n))
              bumpVersion(f)
              f.printString('lobby-claim')
            } else {
              f.printString('lobby-claim-busy')
            }
          }
        } else {
          f.printString('lobby-claim-ignored')
        }
      }
      // ---- 准备开关：arg 1..4 = 对号（每对一个就绪位；两人任一人可开关）----
      if (f.equal(kind, KIND_READY)) {
        // I2 修（2026-12-07 复核）：arg 必须 ≤ activePairs。原来允许 1..4，4 人局（2 对）时
        // 空对 bit 也进 readyCount ⇒ 真实对没人准备也进 COUNT，且客户端只统计 i≤activePairs
        // ⇒ 服务端判全就绪、屏显 0/2。v1 不校验"seat 必须属于该对"（身份本就可自报，见 I4）。
        const inReady = f.logicalAndOperation(
          f.equal(f.get('stage'), S_READY),
          f.logicalAndOperation(
            f.greaterThanOrEqualTo(arg, 1n),
            f.lessThanOrEqualTo(arg, f.get('activePairs'))
          )
        )
        if (inReady) {
          const bit = f.leftShiftOperation(1n, f.subtraction(arg, 1n))
          const mask = f.get('readyMask')
          if (f.equal(f.bitwiseAnd(mask, bit), 0n)) {
            f.set('readyMask', f.addition(mask, bit))
            f.set('readyCount', f.addition(f.get('readyCount'), 1n))
            f.printString('lobby-ready-on')
          } else {
            f.set('readyMask', f.subtraction(mask, bit))
            f.set('readyCount', f.subtraction(f.get('readyCount'), 1n))
            f.printString('lobby-ready-off')
          }
          bumpVersion(f)
        } else {
          f.printString('lobby-ready-ignored')
        }
      }
      // ---- 房主强制开始（N6）：READY 阶段直接进 3 秒倒计时 ----
      // I3 修（2026-12-07 复核）：只允许 READY（N6 语义是"一直不准备"）；SEAT 未坐满就强开
      // 会进入没有有效对的 PLAY。房主判定（O3）仍缺 —— 这个通道身份可自报，v1 不做权限。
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
      // ---- ACK：客户端回执（v1 只打点，不做重推；重推留给 v2，见契约 §4.4）----
      if (f.equal(kind, KIND_ACK)) {
        f.printString('lobby-ack')
      }
    }
  })

export default graph
