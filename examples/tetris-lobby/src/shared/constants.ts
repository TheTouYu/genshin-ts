// 俄罗斯方块多人**服务端双图**的常量唯一真源（v2.0 拆分，2026-12-10）。
//
// 拆图背景：单图 _GSTS_lobby 1482 根节点 + 5 个内置复合实例 ≈ 3039 节点，超编辑器试玩
// 校验上限 3000（2026-12-10）。按职责拆成两张图挂同一关卡实体 1094713345：
//   A = graph.ts（_GSTS_lobby / 1073741827）只做开局：VOTE/SEAT/READY；
//   B = run.ts  （_GSTS_run   / 1073741826）只做对局：COUNT/PLAY/RUN/SETTLE + 中继。
// 两图**不共享图变量**，唯一共享的是「玩家自定义变量」三个字（客户端轮询）与定时器/信号名。
//
// 本文件所有数值口径必须与客户端 workspace/tetris/lua/tetris/core_seatwire.lua 的
// M.STAGE / M.TIME / M.BITS 一一对应：位布局与阶段码是跨端契约，改这里等于改协议。

// ===== 定时器（A/B 各自名字，互不抢事件：定时器事件按实体广播，各图只认自己的名字）=====
export const BOOT_SEC = 3
export const TICK_SEC = 1
export const TIMER_LOBBY_BOOT = 'tetris_lobby_boot'
export const TIMER_LOBBY_TICK = 'tetris_lobby_tick'
export const TIMER_RUN_BOOT = 'tetris_run_boot'
export const TIMER_RUN_TICK = 'tetris_run_tick'

// ===== 玩家实体自定义变量（客户端 PlayerSelf 轮询；位布局见 wire.ts）=====
export const V_STATE = 'tetris_lobby_state'
export const V_SEATS = 'tetris_lobby_seats'
export const V_SEATS_HI = 'tetris_lobby_seats_hi'
export const V_ME = 'tetris_lobby_me'

// ===== 阶段码 = core_seatwire.M.STAGE（1..7）=====
export const S_VOTE = 1n
export const S_SEAT = 2n
export const S_READY = 3n
export const S_COUNT = 4n
export const S_PLAY = 5n
export const S_RUN = 6n
export const S_SETTLE = 7n

// ===== 各阶段时限（秒）= core_seatwire.M.TIME =====
// 注意：PLAY 闸不能设 120s —— SINT 的 secondsLeft 只有 6 位（0..63），120 打包越界会让客户端
// 整体读变量失败（2026-12-09 仿真器抓到）。60s 与 READY 同长。
export const T_VOTE = 20n
export const T_SEAT = 30n
export const T_READY = 60n
export const T_COUNT = 3n
export const T_PLAY = 60n

// ===== 位打包参数（wire.ts 使用；与 core_seatwire.M.BITS 字面一致）=====
export const V_MASK = 32n
export const BIT_STAGE = 0n
export const BIT_MODE = 3n
export const BIT_COOP = 4n
export const BIT_PVP = 8n
export const BIT_PLAYERS = 12n
export const BIT_READY_MASK = 16n
export const BIT_SECS_LEFT = 20n
export const BIT_VERSION = 26n
export const BIT_SEAT_STAGE = 16n
export const BIT_SEAT_VERSION = 19n
export const BIT_HALF = 24n
export const BIT_READY_LO = 25n
export const BIT_WAITING = 29n
export const BIT_AGAIN_PENDING = 30n // seatLo bit30 = SETTLE 重开协商未决
// v2.1（2026-12-10「回主页要全体同意」）：seatHi bit30 = 有未决的回大厅请求（0/1）。
// 为什么塞位而不是新开一个中继 kind：客户端只能轮询三个玩家变量，没有「请求已撤销」的可见通道；
// 把 pending 放进每拍的 seatHi，客户端面板状态就由**变量单一驱动**（发起方等待/对方确认/被拒绝消失
// 全部由这一位变化解释），不需要再为「取消」加一个 sendSignalToClientScript 复合实例（约 300 展开节点）。
export const BIT_LEAVE_PENDING = 30n
export const SLOT_MASK = 15n
export const LO_MASK = 65535n
export const LOW_HALF_MASK = 255n

// ===== 人数/对局形态规则（v1.2 用户裁决：1v1 每人对等一块盘）=====
export const MAX_PAIRS = 1n        // 合作模式 clamp 上限（本机只开 1 对 = 2 人合作）
export const SOLO_PAIRS = 2n       // 1v1：两个 solo 对（对 = 队；同一玩家双填一对两槽）
export const MIN_PVP_PLAYERS = 2n  // 1v1 对抗合法人数下限
export const FORCED_COOP_ODD = 3n  // 3 人凑不齐两队 ⇒ 强制合作

// ===== 客户端动作 kind（tetris_lobby_action 的第 1 个参数）=====
// A（开局）只处理 VOTE/CLAIM/READY/FORCE/ACK；B（对局）只处理 PLAY_READY/AGAIN/BACK/LEAVE。
export const KIND_VOTE = 1n
export const KIND_CLAIM = 2n
export const KIND_READY = 3n
export const KIND_PLAY_READY = 4n
export const KIND_FORCE = 5n
export const KIND_AGAIN = 6n
export const KIND_BACK = 7n
export const KIND_ACK = 9n
export const KIND_LEAVE = 10n
// v2.3（2026-12-10 用户「超过半数认为同意，少数服从多数」）：投票拆成三态动作
//   · KIND_LEAVE(10)       = 我同意（第一票即发起，广播 kind=22 让别人弹面板）
//   · KIND_LEAVE_REJECT(11)= 我拒绝（少数服从多数：拒绝过半 ⇒ 请求作废）
//   · KIND_LEAVE_CANCEL(12)= 发起方撤回（清空两个位图，请求消失）
export const KIND_LEAVE_REJECT = 11n
export const KIND_LEAVE_CANCEL = 12n

// ===== 中继通道 tetris_mp_msg 的 kind（客户端 core_mp.M.KIND）=====
export const MP_KIND_SETTLE = 20n  // 本局结束上报：B 收到且处于 RUN ⇒ SETTLE
export const MP_KIND_LEAVE_REQ = 22n // B 的「回大厅请求」广播（kind=22）
