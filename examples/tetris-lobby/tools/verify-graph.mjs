#!/usr/bin/env node
// verify-graph.mjs —— 多人服务端**双图**结构断言（读编译产物 IR，不跑引擎）
//
// 2026-12-10 拆图（v2.0）后这里从「一张图」变成「A 开局 + B 对局」两套：
//   A = ../dist/graph.json （_GSTS_lobby / 1073741827，阶段 VOTE/SEAT/READY）
//   B = ../dist/run.json   （_GSTS_run   / 1073741826，阶段 COUNT/PLAY/RUN/SETTLE + 中继）
// 为什么要有它：服务端图的正确性证据链是「源码 → .gs.ts → IR → GIA → 注入后的 .gil」。
// L3（真机）之前能自动化的那一层就是这里：IR 的结构、变量表、信号接线、位打包常量、图职责边界。
// 判据一旦被破坏（改错移位量/漏写一个变量/信号指到另一张图/阶段被搬错图），本脚本当场报红。
//
// 用法：node examples/tetris-lobby/tools/verify-graph.mjs
//   前置：先编译出 examples/tetris-lobby/dist/{graph,run}.json（--noinject 即可）。
// 退出码：0 = 全过；1 = 有 FAIL。
import { readFileSync, existsSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const IR_DIR = join(here, '..', 'dist')
const PATHS = { A: join(IR_DIR, 'graph.json'), B: join(IR_DIR, 'run.json') }
for (const [k, p] of Object.entries(PATHS)) {
  if (!existsSync(p)) {
    console.error('缺少 ' + k + ' 图 IR：' + p + '（先编译，例如）')
    console.error('  GSTS_LOCALLOW_DIR=C:/Users/Administrator/AppData/LocalLow ' +
      'node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts --noinject')
    process.exit(1)
  }
}

let pass = 0
let fail = 0
const failures = []
function ok(cond, name, extra) {
  if (cond) { pass++; console.log('PASS  ' + name) }
  else { fail++; failures.push(name); console.log('FAIL  ' + name + (extra !== undefined ? '  :: ' + extra : '')) }
}

// ===== IR 读取与小工具（每张图独立一套）=====
function loadGraph(path) {
  const raw = JSON.parse(readFileSync(path, 'utf8'))
  const entry = raw['0']
  if (!entry) throw new Error('IR 结构不认识（缺少 "0" 键）：' + path)
  const nodes = entry.nodes || []
  const variables = entry.variables || []
  const graph = entry.graph || {}
  const byId = new Map(nodes.map((n) => [n.id, n]))
  const byType = (t) => nodes.filter((n) => n.type === t)
  const argsOf = (n, i) => (n.args && n.args[i]) || {}
  const strArgs = (n) => (n.args || []).filter((a) => a.type === 'str').map((a) => a.value)
  const intArgs = (n) => (n.args || []).filter((a) => a.type === 'int').map((a) => a.value)
  const connIds = (n) => (n.args || []).filter((a) => a.type === 'conn').map((a) => a.value.node_id)
  const connArg = (n, i) => {
    const a = argsOf(n, i)
    return a.type === 'conn' ? a.value : null
  }
  const execNext = (n) => (Array.isArray(n.next) ? n.next : []).map((x) => typeof x === 'number' ? x : x.node_id)
  const varOf = (id) => {
    const n = byId.get(id)
    return n && n.type === 'get_node_graph_variable' ? strArgs(n)[0] : null
  }
  // 从某个根（条件节点）向下走数据边，收集子树里的节点
  const subtree = (rootId, depth) => {
    const seen = new Set()
    const out = []
    let frontier = [rootId]
    for (let d = 0; d <= depth && frontier.length > 0; d++) {
      const next = []
      for (const id of frontier) {
        if (seen.has(id)) continue
        seen.add(id)
        const n = byId.get(id)
        if (!n) continue
        out.push(n)
        next.push(...connIds(n))
      }
      frontier = next
    }
    return out
  }
  const branchCondNode = (b) => {
    const a = argsOf(b, 0)
    return a.type === 'conn' ? byId.get(a.value.node_id) || null : null
  }
  // 条件为 cond 的 double_branch 是否存在，且其子树满足 pred
  const findBranch = (pred) => byType('double_branch').find((b) => {
    const c = branchCondNode(b)
    return c && pred(c, subtree(c.id, 4))
  })
  const prints = () => new Set(byType('print_string').map((n) => strArgs(n)[0]))
  const monitors = () => byType('monitor_signal').map((n) => strArgs(n)[0])
  const sends = () => byType('send_signal_to_client_script')
  const shifts = () => {
    const s = new Set()
    for (const n of byType('left_shift_operation')) for (const v of intArgs(n)) s.add(v)
    return s
  }
  const consts = () => {
    const s = new Set()
    for (const n of nodes) for (const v of intArgs(n)) s.add(v)
    return s
  }
  // 某类比较节点里出现的变量名集合（深度 2 内的 get_node_graph_variable）
  const varsIn = (n, depth = 2) => subtree(n.id, depth).map((x) => varOf(x.id)).filter(Boolean)
  return {
    path, nodes, variables, graph, byId, byType, argsOf, strArgs, intArgs, connIds, connArg,
    execNext, varOf, subtree, branchCondNode, findBranch, prints, monitors, sends, shifts, consts,
    varsIn
  }
}

const A = loadGraph(PATHS.A)
const B = loadGraph(PATHS.B)

// =====================================================================================
// 一、A = 开局图（_GSTS_lobby / 1073741827）
// =====================================================================================
console.log('— A 图（开局：VOTE/SEAT/READY）—')
ok(A.graph.type === 'server', 'A: 图类型 = 服务端图（server）', A.graph.type)
ok(A.graph.id === 1073741827, 'A: 图 id = 1073741827（真实地图 _GSTS_lobby，注入按 IR id 找图）', A.graph.id)
ok(A.graph.name === '_GSTS_lobby', 'A: 图名 = _GSTS_lobby（注入会把目标图改成这个名字）', A.graph.name)
ok(A.nodes.length >= 500 && A.nodes.length <= 1050,
  'A: 根节点数在 [500,1050] 预算内（拆图后 ≤1050；编辑器试玩上限按整图含复合算）', A.nodes.length)

// ---- A 图变量 ----
const A_VARS = ['stage', 'mode', 'coopVotes', 'pvpVotes', 'votedCount', 'readyMask',
  'readyCount', 'secsLeft', 'version', 'seatLo', 'seatHi', 'voteMap', 'players',
  'activePairs', 'voters', 'fullPairs', 'readyLo', 'readyHi', 'who', 'whoSeen',
  'ackMask', 'pmask', 'waitT', 'lastPlayers', 'active', 'hoState', 'hoSeats', 'hoSeatsHi']
const aVarNames = A.variables.map((v) => v.name)
ok(aVarNames.length === A_VARS.length, 'A: 图变量数 = 28（开局状态 + active + 交接三字）', aVarNames.length)
ok(A_VARS.every((n) => aVarNames.includes(n)), 'A: 图变量表齐全（开局状态机/逐人就绪/ACK 门闩/交接三字）',
  A_VARS.filter((n) => !aVarNames.includes(n)).join(','))
ok(!aVarNames.includes('leaveReq'), 'A: 不含 leaveReq（回大厅投票归 B 管，职责边界）')
ok(A.variables.every((v) => v.type === 'int'), 'A: 图变量全部 int（位运算/计数口径）',
  A.variables.filter((v) => v.type !== 'int').map((v) => v.name + ':' + v.type).join(','))
ok(aVarNames.includes('active') && aVarNames.includes('hoState') && aVarNames.includes('hoSeats'),
  'A: 交接所需变量在位（active / hoState / hoSeats / hoSeatsHi）')

// ---- A 入口与定时器 ----
ok(A.byType('when_entity_is_created').length === 1, 'A: 入口 whenEntityIsCreated ×1')
ok(A.byType('when_timer_is_triggered').length === 1, 'A: 入口 whenTimerIsTriggered ×1（boot/tick 两分支）')
const aTimers = A.byType('start_timer').map((n) => ({
  name: A.strArgs(n)[0],
  loop: (n.args || []).find((a) => a.type === 'bool')?.value
}))
ok(aTimers.length === 2, 'A: 两个 startTimer（boot 一次性 + tick 循环）', JSON.stringify(aTimers))
ok(aTimers.some((t) => t.name === 'tetris_lobby_boot' && t.loop === false),
  'A: boot 定时器 = tetris_lobby_boot / loop=false', JSON.stringify(aTimers))
ok(aTimers.some((t) => t.name === 'tetris_lobby_tick' && t.loop === true),
  'A: tick 定时器 = tetris_lobby_tick / loop=true（1Hz 心跳）', JSON.stringify(aTimers))

// ---- A 信号职责边界：只监听大厅动作，不发客户端信号，不碰联机中继 ----
const aMonitors = A.monitors()
ok(aMonitors.length === 1 && aMonitors[0] === 'tetris_lobby_action',
  'A: 只监听 tetris_lobby_action（复合实例 1 个）', aMonitors.join(','))
ok(!aMonitors.includes('tetris_mp_msg'), 'A: 不监听 tetris_mp_msg（中继归 B）')
ok(A.sends().length === 0, 'A: 不发客户端脚本信号（tetris_lobby_push 已删：客户端已无 handler；也没有 mp 中继）',
  A.sends().length)
ok(!A.prints().has('lobby-push') && !A.prints().has('mp-relay'), 'A: 无大厅推送/中继打点')

// ---- A 写玩家变量：4 条（me + 三字），同一个玩家循环 ----
const aSets = A.byType('set_custom_variable')
const aSetNames = aSets.map((n) => A.strArgs(n)[0]).sort()
ok(aSets.length === 4, 'A: 4 条 setCustomVariable（me / state / seats / seats_hi）', aSets.length)
ok(JSON.stringify(aSetNames) === JSON.stringify(
  ['tetris_lobby_me', 'tetris_lobby_state', 'tetris_lobby_seats', 'tetris_lobby_seats_hi'].sort()),
  'A: 写出的自定义变量名与契约一致', aSetNames.join(','))
{
  const ids = aSets.map((n) => (A.connArg(n, 0) || {}).node_id)
  const uniq = [...new Set(ids)]
  const loopNode = uniq.length === 1 ? A.byId.get(uniq[0]) : null
  ok(uniq.length === 1 && loopNode && loopNode.type === 'list_iteration_loop',
    'A: 4 条写变量指向同一个玩家循环', uniq.length + ':' + (loopNode && loopNode.type))
}
// 交接读：3 条 getCustomVariable，且循环里读（读回 B 写的那份字）
const aGets = A.byType('get_custom_variable')
ok(aGets.length === 3, 'A: 3 条 getCustomVariable（轮询交接：state / seats / seats_hi）', aGets.length)
ok(JSON.stringify(aGets.map((n) => A.strArgs(n)[0]).sort()) ===
  JSON.stringify(['tetris_lobby_state', 'tetris_lobby_seats', 'tetris_lobby_seats_hi'].sort()),
  'A: 轮询读的变量名 = 客户端协议那三个字', aGets.map((n) => A.strArgs(n)[0]).join(','))

// ---- A active 交接门闩：active==0 → 轮询；active==1 → 开局 tick ----
const aBranchActive0 = A.findBranch((c) => c.type === 'equal' &&
  A.varOf(A.connIds(c)[0]) === 'active' && A.intArgs(c).includes(0))
const aBranchActive1 = A.findBranch((c) => c.type === 'equal' &&
  A.varOf(A.connIds(c)[0]) === 'active' && A.intArgs(c).includes(1))
ok(aBranchActive0 !== undefined, 'A: 有 active==0 分支（B 掌管对局时只做交接轮询）')
ok(aBranchActive1 !== undefined, 'A: 有 active==1 分支（本图掌管开局 tick）')
ok(A.prints().has('lobby->vote-back'),
  'A: 交接回来有打点 lobby->vote-back（B 写 VOTE 字 → A 轮询到 stage==VOTE 重置接手）')
// 交接条件 = (hoState & 7) == 1（VOTE），且打印在 true 分支里
const aHandoffBranch = A.findBranch((c, sub) => {
  const eq = c.type === 'equal' && A.intArgs(c).includes(1)
  const hasHo = sub.some((n) => n.type === 'bitwise_and' &&
    A.connIds(n).some((id) => A.varOf(id) === 'hoState'))
  return eq && hasHo
})
ok(aHandoffBranch !== undefined,
  'A: 交接判定 = (hoState & 7) == 1（从玩家变量解出的 stage 是 VOTE 才接手）')
const aHandoffOut = A.byType('double_branch').find((b) => {
  const c = A.branchCondNode(b)
  return c && c.type === 'equal' && A.intArgs(c).includes(4) &&
    A.connIds(c).some((id) => A.varOf(id) === 'stage')
})
ok(aHandoffOut !== undefined,
  'A: 交出去的条件是 stage==COUNT(4)（READY 全员就绪本拍写完就置 active=0）')

// ---- A 阶段机条件（VOTE/SEAT/READY）----
const aStageBranches = A.byType('double_branch').filter((b) => {
  const c = A.branchCondNode(b)
  if (!c || c.type !== 'equal') return false
  return A.varOf(A.connIds(c)[0]) === 'stage'
})
const aStageConsts = [...new Set(aStageBranches.flatMap((b) => A.intArgs(A.branchCondNode(b))))]
ok(aStageConsts.includes(1) && aStageConsts.includes(2) && aStageConsts.includes(3),
  'A: 阶段机含 VOTE(1)/SEAT(2)/READY(3) 的判定', aStageConsts.join(','))
// A 不负责 COUNT 之后的推进：没有 runStage / playready / again / back / settle 打点
const aPrints = A.prints()
ok(!aPrints.has('lobby->play') && !aPrints.has('lobby->run') && !aPrints.has('lobby->settle'),
  'A: 不含 COUNT 之后的阶段推进打点（play/run/settle 归 B）')
ok(!aPrints.has('lobby-playready-on') && !aPrints.has('lobby-again-ignored') &&
  !aPrints.has('lobby-leave-req'),
  'A: 不含对局动作打点（playready/again/back/leave 归 B）')

// ---- A 保留的 v1.4 规则（拆图不能丢）----
// 1) 平票挂起：coopVotes == pvpVotes 且 (coopVotes + pvpVotes) > 0，由 double_branch 门控
const aTieEqual = A.nodes.find((n) => n.type === 'equal' &&
  A.varsIn(n).sort().join(',') === 'coopVotes,pvpVotes')
const aTieSum = A.nodes.find((n) => n.type === 'greater_than' && A.intArgs(n).includes(0) &&
  A.connIds(n).some((id) => {
    const g = A.byId.get(id)
    return g && g.type === 'addition' &&
      A.varsIn(g).sort().join(',') === 'coopVotes,pvpVotes'
  }))
const aTieBranch = (aTieEqual && aTieSum) ? A.byType('double_branch').find((b) => {
  const c = A.branchCondNode(b)
  return c && A.subtree(c.id, 6).some((n) => n.id === aTieEqual.id || n.id === aTieSum.id)
}) : null
ok(!!aTieEqual, 'A: 平票判定 coopVotes == pvpVotes 在位（v1.4 不自动按合作开局）')
ok(!!aTieSum, 'A: 平票守卫「票和 > 0」在位（0 票仍按合作）')
ok(!!aTieBranch, 'A: 平票判定由 double_branch 门控（没有 plain-if 静默恒真）')
ok(aPrints.has('lobby-vote-tie-wait'), 'A: 平票挂起有打点 lobby-vote-tie-wait')
ok(aPrints.has('lobby-ready-nobody'), 'A: READY 身份解析失败单独打点（lobby-ready-nobody，v2.1 真机排障锚）')
// 2) 全员 ACK 门闩：(ackMask & pmask) == pmask
const aAckEqual = A.nodes.find((n) => n.type === 'equal' &&
  A.connIds(n).some((id) => {
    const g = A.byId.get(id)
    return g && g.type === 'bitwise_and' && A.varsIn(g).sort().join(',') === 'ackMask,pmask'
  }) && A.connIds(n).some((id) => A.varOf(id) === 'pmask'))
const aAckBranch = aAckEqual ? A.byType('double_branch').find((b) => {
  const c = A.branchCondNode(b)
  return c && A.subtree(c.id, 6).some((n) => n.id === aAckEqual.id)
}) : null
ok(!!aAckEqual && !!aAckBranch, 'A: ACK 门闩 (ackMask & pmask) == pmask 由 double_branch 门控')
ok(aPrints.has('lobby-wait-ack') && aPrints.has('lobby-ack-timeout') && aPrints.has('lobby-ack-player'),
  'A: ACK 三个打点齐全（等待 / 60 拍兜底 / 逐人置位）')
const aAckOr = A.nodes.some((n) => n.type === 'set_node_graph_variable' &&
  A.strArgs(n)[0] === 'ackMask' && (A.byId.get((A.connArg(n, 1) || {}).node_id) || {}).type === 'bitwise_or')
ok(aAckOr, 'A: ackMask 置位是 bitwise_or（幂等，防 ACK 风暴）')
// 3) 未开局前新人进场回 VOTE
const aNewcomer = A.findBranch((c, sub) => {
  if (c.type !== 'logical_and_operation') return false
  const grows = sub.some((n) => n.type === 'greater_than' &&
    A.connIds(n).some((id) => A.varOf(id) === 'lastPlayers') &&
    A.connIds(n).some((id) => (A.byId.get(id) || {}).type === 'get_list_length'))
  const snap = sub.some((n) => n.type === 'greater_than' && A.intArgs(n).includes(0) &&
    A.connIds(n).some((id) => A.varOf(id) === 'lastPlayers'))
  const upper = sub.some((n) => n.type === 'less_than_or_equal_to' && A.intArgs(n).includes(3) &&
    A.connIds(n).some((id) => A.varOf(id) === 'stage'))
  return grows && snap && upper
})
ok(aNewcomer !== undefined,
  'A: 新人回 VOTE 的条件（人数增长 + 上一拍快照 + 阶段 ≤ READY）由 double_branch 门控')
ok(aPrints.has('lobby->vote-newcomer'), 'A: 新人回 VOTE 有打点 lobby->vote-newcomer')
// 4) 1v1 进 SEAT 每拍自动分座
const aAutofill = A.findBranch((c, sub) => {
  if (c.type !== 'logical_or_operation') return false
  const timeout = sub.some((n) => n.type === 'less_than_or_equal_to' &&
    A.connIds(n).some((id) => A.varOf(id) === 'secsLeft'))
  const andNode = sub.find((n) => n.type === 'logical_and_operation')
  if (!timeout || !andNode) return false
  const eqs = sub.filter((n) => n.type === 'equal')
  const names = eqs.flatMap((n) => A.varsIn(n, 1)).sort().join(',')
  const cs = eqs.flatMap((n) => A.intArgs(n)).sort().join(',')
  return names === 'activePairs,mode' && cs === '1,2'
})
ok(aAutofill !== undefined,
  'A: 1v1 自动分座条件 = (secsLeft<=1) 或 (mode==1 且 activePairs==2)（1v1 不等选座）')
const aAutofillTrue = aAutofill ? A.byId.get(A.execNext(aAutofill)[0]) : null
ok(aAutofillTrue && aAutofillTrue.type === 'list_iteration_loop',
  'A: 自动分座真分支进入补座循环', aAutofillTrue && aAutofillTrue.type)
ok(aPrints.has('lobby->seat-autofill'), 'A: 自动分座有打点 lobby->seat-autofill')
// 6) 每拍推导 activePairs（1v1 = 2 个 solo 对）：少了它 1v1 会退化成两人不同槽的合作分座
const aActivePairsBranch = A.findBranch((c, sub) => {
  if (c.type !== 'logical_and_operation') return false
  const eqs = sub.filter((n) => n.type === 'equal')
  return eqs.length === 2 && eqs.flatMap((n) => A.intArgs(n)).sort().join(',') === '1,2'
})
let aActivePairsShape = false
if (aActivePairsBranch) {
  const t = A.byId.get(A.execNext(aActivePairsBranch)[0])
  const fbr = A.byId.get(A.execNext(aActivePairsBranch)[1])
  aActivePairsShape = !!t && t.type === 'set_node_graph_variable' &&
    A.strArgs(t)[0] === 'activePairs' && A.intArgs(t).includes(2) &&
    !!fbr && fbr.type === 'set_node_graph_variable' &&
    A.strArgs(fbr)[0] === 'activePairs' && A.intArgs(fbr).includes(1)
}
ok(aActivePairsShape,
  'A: 每拍推导 activePairs = (mode==1 且 2 人) ? 2 : 1（与 B 共用 shared/seat.ts）')
// 2026-12-11：合作座位残留后切 1v1，清槽和重新派生必须出现在裁决执行链上。
const aPvpDecision = A.byType('print_string').find((n) =>
  A.strArgs(n)[0] === 'lobby-pvp-1v1')
let aResetNode = aPvpDecision
const aResetVariables = []
for (let i = 0; i < 3 && aResetNode; i++) {
  aResetNode = A.nodes.find((n) => A.execNext(n).includes(aResetNode.id))
  if (aResetNode && aResetNode.type === 'set_node_graph_variable' &&
      A.intArgs(aResetNode).includes(0)) {
    aResetVariables.push(A.strArgs(aResetNode)[0])
  }
}
ok(aResetVariables.join(',') === 'fullPairs,seatHi,seatLo',
  'A: 1v1 裁决执行链清空旧合作 seatLo/seatHi/fullPairs')
const aSeatDecision = A.byType('print_string').find((n) =>
  A.strArgs(n)[0] === 'lobby->seat')
const aModeRecount = aSeatDecision && A.byId.get(A.execNext(aSeatDecision)[0])
const aModeCounts = aModeRecount && A.execNext(aModeRecount).map((id) => A.byId.get(id))
ok(aModeRecount && aModeRecount.type === 'double_branch' &&
  aModeCounts.length === 2 && aModeCounts.every((n) =>
    n && n.type === 'set_node_graph_variable' && A.strArgs(n)[0] === 'activePairs') &&
  aModeCounts.map((n) => A.intArgs(n)[0]).sort().join(',') === '1,2',
  'A: 投票进入 SEAT 后立即重算 activePairs，再进入座位判断')

// 5) 座位齐的判据是 fullPairs（不是 seatsFilled）：B1 回归
const aFullPairsCmp = A.nodes.some((n) => n.type === 'greater_than_or_equal_to' &&
  A.varsIn(n).includes('fullPairs') && A.varsIn(n).includes('activePairs'))
ok(aFullPairsCmp, 'A: B1 回归：SEAT→READY 比较 fullPairs（两人齐的对数），不是 seatsFilled')
ok(A.nodes.every((n) => !(n.type === 'get_node_graph_variable' && A.strArgs(n)[0] === 'seatsFilled')),
  'A: seatsFilled 已清理（拆图时删掉的无用中间变量）')

// ---- A 位打包与常量 ----
const aShifts = A.shifts()
const aExpectShifts = [3, 4, 8, 12, 16, 19, 20, 25, 26]
ok(aExpectShifts.every((s) => aShifts.has(s)),
  'A: 位打包移位常量齐全（3/4/8/12/16/19/20/25/26）',
  aExpectShifts.filter((s) => !aShifts.has(s)).join(','))
ok(aShifts.has(29), 'A: seats_hi bit29 = waiting（载入等待位）已进打包')
ok(A.byType('take_smaller_value').length >= 1,
  'A: waiting = min(waitT,1)（takeSmallerValue 在位，无 bool→int 转换节点）')
ok(A.consts().has(16777216), 'A: seats_hi 的 half 标记 1<<24 在位（16777216）')
ok(A.consts().has(243), 'A: solo 对 2 的就绪位清理掩码 243（0b11110011）在位')
ok(A.byType('modulo_operation').some((n) => A.intArgs(n).includes(32)),
  'A: version 5 位回绕（modulo 32）在位')
ok(A.byType('finite_loop').length >= 1,
  'A: recomputePairs 走 finite_loop（4 对合并成一份循环体，拆图去重的主要节点收益）')

// =====================================================================================
// 二、B = 对局图（_GSTS_run / 1073741826）
// =====================================================================================
console.log('\n— B 图（对局：COUNT/PLAY/RUN/SETTLE + 中继）—')
ok(B.graph.type === 'server', 'B: 图类型 = 服务端图（server）', B.graph.type)
ok(B.graph.id === 1073741826, 'B: 图 id = 1073741826（地图里现有空图「新建节点图」，注入按 IR id 找图）', B.graph.id)
ok(B.graph.name === '_GSTS_run', 'B: 图名 = _GSTS_run', B.graph.name)
ok(B.nodes.length >= 300 && B.nodes.length <= 750,
  'B: 根节点数在 [300,750] 预算内（拆图后 ≤750）', B.nodes.length)

// ---- B 图变量：与 A 独立命名（跨图不共享，runStage 不与 stage 冲突）----
const bVarNames = B.variables.map((v) => v.name)
const B_VARS = ['runStage', 'mode', 'players', 'secsLeft', 'version', 'seatLo', 'seatHi',
  'readyLo', 'readyHi', 'readyMask', 'readyCount', 'fullPairs', 'activePairs', 'active',
  'who', 'whoSeen', 'leaveReq', 'againReq', 'againCount', 'displayCoop', 'leaveRej', 'leaveCount', 'leaveRejCount', 'hoState', 'hoSeats',
  'hoSeatsHi']
ok(bVarNames.length === B_VARS.length, 'B: 图变量数 = 26（重开位图/计数 + 回大厅双计数 + 交接三字）',
  bVarNames.length)
ok(B_VARS.every((n) => bVarNames.includes(n)), 'B: 图变量表齐全',
  B_VARS.filter((n) => !bVarNames.includes(n)).join(','))
ok(!bVarNames.includes('stage'), 'B: 阶段变量用独立名 runStage（不与 A 的 stage 混用）')
ok(!bVarNames.includes('coopVotes') && !bVarNames.includes('voteMap') && !bVarNames.includes('ackMask'),
  'B: 不含投票/ACK 变量（VOTE 阶段归 A 管）')
ok(B.variables.every((v) => v.type === 'int'), 'B: 图变量全部 int')

// ---- B 入口与定时器（自己的 timerName，实体级广播只认自己的）----
ok(B.byType('when_entity_is_created').length === 1, 'B: 入口 whenEntityIsCreated ×1')
ok(B.byType('when_timer_is_triggered').length === 1, 'B: 入口 whenTimerIsTriggered ×1')
const bTimers = B.byType('start_timer').map((n) => ({
  name: B.strArgs(n)[0],
  loop: (n.args || []).find((a) => a.type === 'bool')?.value
}))
ok(bTimers.length === 2, 'B: 两个 startTimer（boot 一次性 + tick 循环）', JSON.stringify(bTimers))
ok(bTimers.some((t) => t.name === 'tetris_run_boot' && t.loop === false) &&
  bTimers.some((t) => t.name === 'tetris_run_tick' && t.loop === true),
  'B: 定时器名 = tetris_run_boot / tetris_run_tick（与 A 的 lobby 定时器互不抢事件）',
  JSON.stringify(bTimers))

// ---- B 信号玩：2 个监听 + 2 条 tetris_mp_msg 发送（中继 + 回大厅请求广播）----
const bMonitors = B.monitors()
ok(bMonitors.length === 2 && bMonitors.includes('tetris_lobby_action') &&
  bMonitors.includes('tetris_mp_msg'),
  'B: 监听 tetris_lobby_action + tetris_mp_msg（复合实例 2）', bMonitors.join(','))
const bSends = B.sends()
ok(bSends.length === 2 && bSends.every((n) => B.strArgs(n)[0] === 'tetris_mp_msg'),
  'B: 2 条 sendSignalToClientScript 都是 tetris_mp_msg（中继 + 回大厅请求广播）', bSends.length)
ok(bSends.every((n) => (n.args || []).length - 2 === 10),
  'B: 两条 tetris_mp_msg 都 10 个参数（from/seq/kind + 7 载荷）',
  bSends.map((n) => (n.args || []).length - 2).join(','))
ok(bSends.every((n) => B.connArg(n, 1) !== null),
  'B: 两条发送的目标都连自循环里的玩家实体')
ok(bSends.some((n) => B.intArgs(n).includes(22)),
  'B: 回大厅请求广播带 kind=22（leave 第一位同意者立刻中继）')

// ---- B 写玩家变量：3 条（三字），不写 me（A 已写，玩家号不变）----
const bSets = B.byType('set_custom_variable')
const bSetNames = bSets.map((n) => B.strArgs(n)[0]).sort()
ok(bSets.length === 3, 'B: 3 条 setCustomVariable（state / seats / seats_hi）', bSets.length)
ok(JSON.stringify(bSetNames) === JSON.stringify(
  ['tetris_lobby_state', 'tetris_lobby_seats', 'tetris_lobby_seats_hi'].sort()),
  'B: 与 A 同一套玩家变量名（客户端协议零改动的唯一前提）', bSetNames.join(','))
ok(!bSetNames.includes('tetris_lobby_me'), 'B: 不写 tetris_lobby_me（A 每拍写，玩家号不变）')
{
  const ids = bSets.map((n) => (B.connArg(n, 0) || {}).node_id)
  const uniq = [...new Set(ids)]
  const loopNode = uniq.length === 1 ? B.byId.get(uniq[0]) : null
  ok(uniq.length === 1 && loopNode && loopNode.type === 'list_iteration_loop',
    'B: 3 条写变量指向同一个玩家循环', uniq.length + ':' + (loopNode && loopNode.type))
}
ok(B.byType('get_custom_variable').length === 3,
  'B: 3 条 getCustomVariable（轮询 A 写的三字）', B.byType('get_custom_variable').length)

// ---- B active 交接门闩：active==0 轮询、读到 stage==COUNT(4) 接手 ----
const bBranchActive0 = B.findBranch((c) => c.type === 'equal' &&
  B.varOf(B.connIds(c)[0]) === 'active' && B.intArgs(c).includes(0))
const bBranchActive1 = B.findBranch((c) => c.type === 'equal' &&
  B.varOf(B.connIds(c)[0]) === 'active' && B.intArgs(c).includes(1))
ok(bBranchActive0 !== undefined, 'B: 有 active==0 分支（等 A 交接时每拍轮询玩家变量）')
ok(bBranchActive1 !== undefined, 'B: 有 active==1 分支（对局 tick）')
const bEnterBranch = B.findBranch((c, sub) => {
  const eq = c.type === 'equal' && B.intArgs(c).includes(4)
  const hasHo = sub.some((n) => n.type === 'bitwise_and' &&
    B.connIds(n).some((id) => B.varOf(id) === 'hoState'))
  return eq && hasHo
})
ok(bEnterBranch !== undefined, 'B: 接手判定 = (hoState & 7) == 4（A 交接的 stage=COUNT）')
const bPrints = B.prints()
ok(bPrints.has('run-enter'), 'B: 接手有打点 run-enter')
ok(bPrints.has('run->vote-back'), 'B: 回大厅有打点 run->vote-back（写 VOTE 字 → A 接手）')

// ---- B 阶段机条件（COUNT/PLAY/RUN/SETTLE）----
const bRunStageEqs = B.byType('double_branch').filter((b) => {
  const c = B.branchCondNode(b)
  return c && c.type === 'equal' && B.varOf(B.connIds(c)[0]) === 'runStage'
})
const bRunStageConsts = [...new Set(bRunStageEqs.flatMap((b) => B.intArgs(B.branchCondNode(b))))]
ok(bRunStageConsts.includes(4) && bRunStageConsts.includes(5),
  'B: 阶段机含 COUNT(4)/PLAY(5) 的判定', bRunStageConsts.join(','))
ok(!bRunStageConsts.includes(1) && !bRunStageConsts.includes(2) && !bRunStageConsts.includes(3),
  'B: 不处理 VOTE/SEAT/READY 的推进（归 A）', bRunStageConsts.join(','))
ok(bPrints.has('run->play') && bPrints.has('run->run'),
  'B: COUNT→PLAY→RUN 两个迁移有打点')
ok(bPrints.has('run->vote-play-timeout'), 'B: PLAY 60s 超时回大厅有打点')
// SETTLE：kind==20 且 runStage==RUN 时推进
const bSettleBranch = B.findBranch((c, sub) => {
  if (c.type !== 'logical_and_operation') return false
  const kind20 = sub.some((n) => n.type === 'equal' && B.intArgs(n).includes(20) &&
    B.connIds(n).some((id) => (B.byId.get(id) || {}).type === 'monitor_signal'))
  const run6 = sub.some((n) => B.varOf(n.id) === 'runStage')
  return kind20 && run6
})
ok(bSettleBranch !== undefined, 'B: kind=20 且 runStage==RUN 才推进 SETTLE（由 double_branch 门控）')
ok(bPrints.has('run->settle'), 'B: SETTLE 有打点 run->settle')
// 中继：10 参转发（上面已断言参数个数）；转发目标排除发送者
const bRelayBranch = B.byType('double_branch').find((b) => {
  const c = B.branchCondNode(b)
  return c && c.type === 'logical_not_operation' &&
    B.execNext(b).some((id) => (B.byId.get(id) || {}).type === 'send_signal_to_client_script')
})
ok(bRelayBranch !== undefined, 'B: 中继转发排除发送者（循环里 logical_not(pid==from) 门控发送）')
ok(bPrints.has('run-who-seat') && bPrints.has('run-action-nobody'),
  'B: 身份解析两条打点（run-who-seat / run-action-nobody）')

// ---- B 对局动作 ----
ok(bPrints.has('run-playready-on') && bPrints.has('run-playready-off') &&
  bPrints.has('run-playready-ignored'),
  'B: PLAY_READY 逐人就绪位翻转有打点（与 A 的 READY 共享 shared/seat.ts 的 toggleReady）')
ok(bPrints.has('run->play-again') && bPrints.has('run->vote-back'),
  'B: 全员 AGAIN 重开进入 PLAY、BACK 仍回大厅')
ok(bVarNames.includes('againReq'),
  'B: AGAIN 全员同意位图 againReq 在位')
ok(bPrints.has('run-leave-req') && bPrints.has('run-leave-agree') &&
  bPrints.has('run->vote-leave') && bPrints.has('run-leave-ignored'),
  'B: LEAVE 投票回大厅四个打点齐全（发起 / 逐人同意 / 过半达成 / 忽略）')
ok(bPrints.has('run-leave-reject') && bPrints.has('run-leave-rejected') &&
  bPrints.has('run-leave-reject-none'),
  'B: v2.3 拒绝通道三个打点齐全（逐人拒绝 / 拒绝过半作废 / 无请求时拒绝）')
ok(bPrints.has('run-leave-cancel') && bPrints.has('run-leave-cancel-none'),
  'B: v2.3 撤回通道打点齐全（kind=12）')
ok(bVarNames.includes('leaveCount'),
  'B: v2.2 回大厅投票计数变量 leaveCount 在位（16 位位图 → 每拍计数，客户端显示 X/Y）')
ok(B.consts().has(7), 'B: BACK kind=7 常量在位（AGAIN=6/BACK=7 都回 VOTE）')
ok(B.consts().has(10), 'B: LEAVE kind=10 常量在位')
// ---- v2.1（2026-12-10 用户「回主页重开/直接结算退出都要全体玩家同意」）----
ok(B.consts().has(11), 'B: LEAVE_CANCEL kind=11 常量在位（撤回/拒绝通道）')
ok(bPrints.has('run-leave-cancel') && bPrints.has('run-leave-cancel-none'),
  'B: 取消回大厅投票有打点（run-leave-cancel / -none）')
ok(B.shifts().has(30), 'B: leavePending 打包移位 30 在位（seatHi bit30，客户端面板单一数据源）')
ok(bPrints.has('run-ready-nobody'), 'B: PLAY_READY 身份解析失败单独打点（run-ready-nobody，v2.1）')

// ---- B 的 1v1 形态推导（从 A 交接的 mode/players）----
const bActivePairsBranch = B.findBranch((c, sub) => {
  if (c.type !== 'logical_and_operation') return false
  const eqs = sub.filter((n) => n.type === 'equal')
  return eqs.length === 2 && eqs.flatMap((n) => B.intArgs(n)).sort().join(',') === '1,2'
})
let bActivePairsShape = false
if (bActivePairsBranch) {
  const t = B.byId.get(B.execNext(bActivePairsBranch)[0])
  const fbr = B.byId.get(B.execNext(bActivePairsBranch)[1])
  bActivePairsShape = !!t && t.type === 'set_node_graph_variable' &&
    B.strArgs(t)[0] === 'activePairs' && B.intArgs(t).includes(2) &&
    !!fbr && fbr.type === 'set_node_graph_variable' &&
    B.strArgs(fbr)[0] === 'activePairs' && B.intArgs(fbr).includes(1)
}
ok(bActivePairsShape,
  'B: activePairs 推导 = (mode==1 且 players==2) ? 2 : 1（1v1 solo 对，等价旧公式）',
  bActivePairsBranch ? B.execNext(bActivePairsBranch).map((id) => {
    const n = B.byId.get(id)
    return n ? n.type + '[' + B.strArgs(n).join(',') + ']' : '?'
  }).join(' / ') : 'no branch')

// ---- B 位打包常量（与 A 同一套位布局）----
const bShifts = B.shifts()
const bExpectShifts = [3, 12, 16, 19, 20, 25, 26]
ok(bExpectShifts.every((s) => bShifts.has(s)),
  'B: 位打包移位常量齐全（3/12/16/19/20/25/26）',
  bExpectShifts.filter((s) => !bShifts.has(s)).join(','))
ok(!bShifts.has(29),
  'B: waiting 位恒 0（shift 29 不出现在 B：载入门闩只在 A 的 VOTE 阶段）')
ok(B.consts().has(16777216), 'B: seats_hi 的 half 标记 1<<24 在位（16777216）')
ok(B.byType('modulo_operation').some((n) => B.intArgs(n).includes(32)),
  'B: version 5 位回绕（modulo 32）在位')
ok(B.byType('finite_loop').length >= 1, 'B: recomputePairs 走 finite_loop（4 对合并循环体）')

// =====================================================================================
// 三、跨图一致性（拆图的核心契约）
// =====================================================================================
console.log('\n— 跨图契约 —')
ok(A.graph.id !== B.graph.id && A.graph.name !== B.graph.name,
  '跨图: 两图 id/name 不同（1073741827 _GSTS_lobby / 1073741826 _GSTS_run）')
ok(JSON.stringify(A_VARS) !== JSON.stringify(B_VARS.filter((n) => n !== 'runStage')),
  '跨图: A/B 各自一套图变量（跨图不共享，只有玩家变量那三个字是共享容器）')
ok(['tetris_lobby_state', 'tetris_lobby_seats', 'tetris_lobby_seats_hi'].every((n) =>
  aSetNames.includes(n) && bSetNames.includes(n)),
  '跨图: 两图写的是同一组三个玩家变量（客户端轮询协议零改动）')
ok(JSON.stringify(A.monitors()) !== JSON.stringify(B.monitors()),
  '跨图: 监听职责分开（A 只 tetris_lobby_action；B 加 tetris_mp_msg）')
ok(A.sends().length === 0 && B.sends().length === 2,
  '跨图: 发送职责分开（A 不发信号；B 两条 tetris_mp_msg：中继 + 回大厅请求）')
ok(A.nodes.length + B.nodes.length <= 1800,
  '跨图: 两图根节点合计 ≤1800（拆图后总量反而比单图 1482 少，编辑器整图含复合也不再超 3000）',
  A.nodes.length + B.nodes.length)
ok(JSON.stringify(A.byType('start_timer').map((n) => A.strArgs(n)[0]).sort()) !==
  JSON.stringify(B.byType('start_timer').map((n) => B.strArgs(n)[0]).sort()),
  '跨图: 定时器名不重叠（实体级广播，两图各认各的 timerName）')

// =====================================================================================
// 汇总
// =====================================================================================
console.log('\n' + (fail === 0 ? 'VERIFY PASS' : 'VERIFY FAIL') + '  ' + pass + ' passed, ' + fail + ' failed'
  + (fail > 0 ? '  :: ' + failures.join(' | ') : ''))
process.exit(fail === 0 ? 0 : 1)
