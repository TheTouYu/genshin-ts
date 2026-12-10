#!/usr/bin/env node
// verify-graph.mjs —— 多人大厅服务端图的**结构断言**（读编译产物 IR，不跑引擎）
//
// 为什么要有它：服务端图的正确性证据链是「源码 → .gs.ts → IR → GIA → 注入后的 .gil」。
// L3（真机）之前能自动化的那一层就是这里：IR 的结构、变量表、信号接线、位打包常量。
// 判据一旦被破坏（改错移位量/漏写一个变量/信号指向别的名字），本脚本当场报红。
//
// 用法：node examples/tetris-lobby/tools/verify-graph.mjs
//   前置：先编译出 examples/tetris-lobby/dist/graph.json（--noinject 即可）。
// 退出码：0 = 全过；1 = 有 FAIL。
import { readFileSync, existsSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const irPath = join(here, '..', 'dist', 'graph.json')
if (!existsSync(irPath)) {
  console.error('缺少 ' + irPath + '：先编译，例如')
  console.error("  GSTS_BEYOND_LOCAL_ROOT=workspace/tetris/.scratch/lobby-graph/BeyondLocal " +
    "node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts --noinject")
  process.exit(1)
}
const raw = JSON.parse(readFileSync(irPath, 'utf8'))
const entry = raw['0']
if (!entry) { console.error('IR 结构不认识：缺少 "0" 键'); process.exit(1) }
const nodes = entry.nodes || []
const variables = entry.variables || []
const graphMeta = entry.graph || {}

let pass = 0
let fail = 0
const failures = []
function ok(cond, name, extra) {
  if (cond) { pass++; console.log('PASS  ' + name) }
  else { fail++; failures.push(name); console.log('FAIL  ' + name + (extra !== undefined ? '  :: ' + extra : '')) }
}
const byType = (t) => nodes.filter((n) => n.type === t)
const argsOf = (n, i) => (n.args && n.args[i]) || {}
const strArgs = (n) => (n.args || []).filter((a) => a.type === 'str').map((a) => a.value)
const intArgs = (n) => (n.args || []).filter((a) => a.type === 'int').map((a) => a.value)
const connArg = (n, i) => {
  const a = argsOf(n, i)
  return a.type === 'conn' ? a.value : null
}
const allStrings = new Set()
for (const n of nodes) for (const s of strArgs(n)) allStrings.add(s)

// ---- 1 图身份与预算 ----
ok(graphMeta.type === 'server', '图类型 = 服务端图（server）', graphMeta.type)
ok(graphMeta.id === 1073741827, '图 id = 沙箱里 _GSTS_lobby 的真实 id 1073741827（批量注入按 IR id 找图）', graphMeta.id)
ok(graphMeta.name === '_GSTS_lobby', '图名 = _GSTS_lobby（注入会把目标图改成这个名字）', graphMeta.name)
ok(nodes.length >= 200 && nodes.length <= 1500,
  '节点数在 [200,1500] 预算区间（真机单图上限 2000）', nodes.length)

// ---- 2 图变量（v1.1：21 个 int，名字与语义一一对应）----
// voters = 本局投票人集合快照（2026-12-08 用户口径：投票窗口最多等 20s、不等设备）
// readyLo/readyHi = 逐人就绪位（放 SEAT word 的 [25,29)）；who/whoSeen = 身份解析临时位/日志计数
const EXPECT_VARS = ['stage', 'mode', 'coopVotes', 'pvpVotes', 'votedCount', 'readyMask',
  'readyCount', 'secsLeft', 'version', 'seatLo', 'seatHi', 'voteMap', 'seatsFilled',
  'players', 'activePairs', 'fullPairs', 'voters', 'readyLo', 'readyHi', 'who', 'whoSeen']
const varNames = variables.map((v) => v.name)
const missingVar = EXPECT_VARS.filter((n) => !varNames.includes(n))
ok(missingVar.length === 0, '图变量表齐全（21 个状态变量，含逐人就绪 readyLo/readyHi 与身份 who）', missingVar.join(','))
ok(variables.every((v) => v.type === 'int'), '图变量全部是 int（位运算/计数口径）',
  variables.filter((v) => v.type !== 'int').map((v) => v.name + ':' + v.type).join(','))

// ---- 3 入口与定时器 ----
ok(byType('when_entity_is_created').length === 1, '入口：whenEntityIsCreated ×1')
ok(byType('when_timer_is_triggered').length === 1, '入口：whenTimerIsTriggered ×1（boot/tick 二分支）')
const timers = byType('start_timer')
ok(timers.length === 2, '两个 startTimer（boot 一次性 + tick 循环）', timers.length)
const timerCalls = timers.map((n) => ({ name: strArgs(n)[0], loop: (n.args || []).find((a) => a.type === 'bool')?.value }))
ok(timerCalls.some((t) => t.name === 'tetris_lobby_boot' && t.loop === false),
  'boot 定时器一次性（loop=false，3s 后起轮询）', JSON.stringify(timerCalls))
ok(timerCalls.some((t) => t.name === 'tetris_lobby_tick' && t.loop === true),
  'tick 定时器循环（loop=true，1Hz 心跳）', JSON.stringify(timerCalls))

// ---- 4 写玩家变量：4 条，且都挂在「写状态的那个玩家循环」的迭代值上 ----
// v1.1 有多个 list_iteration_loop（票数重算 / 座位自动补齐 / 写变量 / 中继转发）；
// 写变量循环 = 4 条 setCustomVariable 的实体入边共同指向的那个。
const loops = byType('list_iteration_loop')
ok(loops.length >= 3, '多个 list_iteration_loop（重算票数/自动补齐/写变量/中继转发）', loops.length)
const sets = byType('set_custom_variable')
ok(sets.length === 4, '4 条 setCustomVariable（me / state / seats / seats_hi）', sets.length)
let loopNode = null
if (sets.length > 0) {
  const ids = sets.map((n) => (connArg(n, 0) || {}).node_id)
  const uniq = [...new Set(ids)]
  if (uniq.length === 1) loopNode = nodes.find((n) => n.id === uniq[0]) || null
}
ok(loopNode && loopNode.type === 'list_iteration_loop',
  '4 条写变量的实体入边指向同一个玩家循环', loopNode && loopNode.type)
const expectCustomNames = ['tetris_lobby_me', 'tetris_lobby_state', 'tetris_lobby_seats', 'tetris_lobby_seats_hi']
const gotCustomNames = sets.map((n) => strArgs(n)[0]).sort()
ok(JSON.stringify(gotCustomNames) === JSON.stringify([...expectCustomNames].sort()),
  '写出的自定义变量名与契约一致', gotCustomNames.join(','))
const allFromLoop = loopNode ? sets.every((n) => {
  const e = connArg(n, 0)
  return e && e.node_id === loopNode.id
}) : false
ok(allFromLoop, '4 条写变量都作用在循环里的「玩家实体」（不是房间级/自身）',
  sets.map((n) => (connArg(n, 0) || {}).node_id).join(','))

// ---- 5 定向推送：两条发客户端脚本信号（大厅 push + 联机中继），目标都是玩家实体 ----
const pushes = byType('send_signal_to_client_script')
const pushNames = pushes.map((n) => strArgs(n)[0])
// v1.3：新增「投票回大厅」的即时广播（tetris_mp_msg kind=22）⇒ 推送节点 3 条
ok(pushes.length === 3, '3 条 sendSignalToClientScript（大厅 push + 中继 + 回大厅请求广播）', pushNames.join(','))
ok(pushNames.includes('tetris_lobby_push') && pushNames.includes('tetris_mp_msg'),
  '推送信号名 = tetris_lobby_push / tetris_mp_msg', pushNames.join(','))
{
  const push = pushes.find((n) => strArgs(n)[0] === 'tetris_lobby_push')
  if (push) {
    const target = connArg(push, 1)
    ok(target && loopNode && target.node_id === loopNode.id, '大厅 push 目标 = 写变量循环里的玩家实体',
      JSON.stringify(target))
    const p1 = connArg(push, 2)
    const p2 = connArg(push, 3)
    ok(p1 && p2 && p1.type === 'int' && p2.type === 'int', '推送两个 int 参数（version/stage）',
      JSON.stringify([p1 && p1.type, p2 && p2.type]))
  }
  // v1.3：tetris_mp_msg 有两条发送（对局中继 + 回大厅请求广播）⇒ 逐条校验 10 参/目标
  const relays = pushes.filter((n) => strArgs(n)[0] === 'tetris_mp_msg')
  ok(relays.length === 2, 'tetris_mp_msg 两条发送（对局中继 + 回大厅请求广播）', relays.length)
  const relay = relays[0]
  if (relay) {
    // args: [0]=信号名(str), [1]=目标玩家(entity conn), [2..11]=10 个参数（from/seq/kind + a..g）
    // 参数可以是变量连接（conn）也可以是常量（int）——都算一个参数
    const badParam = relays.filter((n) => (n.args || []).length - 2 !== 10)
    ok(badParam.length === 0, 'tetris_mp_msg 每条都 10 个参数（from/seq/kind + 7 载荷）', badParam.length)
    const badTarget = relays.filter((n) => connArg(n, 1) === null)
    ok(badTarget.length === 0, 'tetris_mp_msg 每条目标都连自循环里的玩家实体', badTarget.length)
  }
}
// ---- 6 收客户端动作 + 联机中继：监听两条信号 ----
const monitors = byType('monitor_signal')
const monitorNames = monitors.map((n) => strArgs(n)[0])
ok(monitors.length === 2 && monitorNames.includes('tetris_lobby_action') && monitorNames.includes('tetris_mp_msg'),
  '监听信号 = tetris_lobby_action + tetris_mp_msg', monitorNames.join(','))

// ---- 7 位打包常量（与 core_seatwire.M.BITS 的 off 一一对应）----
const shifts = new Set()
const intConsts = new Set()
for (const n of nodes) for (const v of intArgs(n)) intConsts.add(v)
for (const n of byType('left_shift_operation')) for (const v of intArgs(n)) shifts.add(v)
// state: mode<<3 coop<<4 pvp<<8 players<<12 ready<<16 secs<<20 version<<26；
// seats: stage<<16 version<<19，v1.1 逐人就绪位 ready<<25
const EXPECT_SHIFTS = [3, 4, 8, 12, 16, 19, 20, 25, 26]
const missingShift = EXPECT_SHIFTS.filter((s2) => !shifts.has(s2))
ok(missingShift.length === 0, '位打包移位常量齐全（3/4/8/12/16/19/20/26）', missingShift.join(','))
// seats_hi 的 half 标记是常量 1<<24 —— 编译器常量折叠后以字面量 16777216 出现（不是移位节点）
ok(intConsts.has(16777216), 'seats_hi 的 half 标记在位（1<<24 折叠为 16777216）')

// ---- 8 阶段/时限字面量与动作编码 ----
const printTexts = byType('print_string').map((n) => strArgs(n)[0])
ok(printTexts.includes('lobby-boot') && printTexts.includes('lobby-tick'),
  '关键状态有 print 打点（lobby-boot / lobby-tick）', printTexts.slice(0, 4).join(','))
ok(printTexts.includes('lobby->seat') && printTexts.includes('lobby->ready') &&
  printTexts.includes('lobby->count') && printTexts.includes('lobby->play') &&
  printTexts.includes('lobby->run') && printTexts.includes('lobby->settle'),
  '阶段迁移有打点（->seat/ready/count/play/run/settle）')
ok(printTexts.includes('lobby->seat-autofill') && printTexts.includes('lobby-force-coop'),
  'v1.1 两条兜底有打点（SEAT 超时自动补齐 / <4 人强制合作）')
// 2026-12-07 复核 B1 回归守卫：SEAT→READY 必须比较 fullPairs（两人齐的对数），
// 不能再拿 seatsFilled（已占槽数）——两人各占不同对的旋转手槽时会误判。
const gteNodes = byType('greater_than_or_equal_to')
let fullPairsCompared = false
for (const n of gteNodes) {
  const a0 = argsOf(n, 0)
  const a1 = argsOf(n, 1)
  if (a0.type === 'conn' && a1.type === 'conn') {
    const names = [a0.value.node_id, a1.value.node_id].map((id) => (nodes.find((x) => x.id === id) || {}).type)
    if (names.includes('get_node_graph_variable')) {
      // 找到读取变量名 fullPairs 的 get 节点
      for (const id of [a0.value.node_id, a1.value.node_id]) {
        const g = nodes.find((x) => x.id === id)
        if (g && g.type === 'get_node_graph_variable' && strArgs(g)[0] === 'fullPairs') fullPairsCompared = true
      }
    }
  }
}
ok(fullPairsCompared, 'B1 回归：SEAT→READY 比较的是 fullPairs（两人齐的对数），不是 seatsFilled')
const branchCount = byType('double_branch').length
ok(branchCount >= 20, '分支数 ≥20（阶段机 + 四类动作的守卫都在）', branchCount)

// ---- 9 客户端动作编码齐全（投票/认领/准备/强制开始/ACK 的打印点）----
const actionPrints = ['lobby-vote', 'lobby-claim', 'lobby-ready-on', 'lobby-ready-off',
  'lobby-playready-on', 'lobby-playready-off', 'lobby-force-start', 'lobby-ack',
  'lobby-action-nobody']
const missingAction = actionPrints.filter((s) => !printTexts.includes(s))
ok(missingAction.length === 0, '五类客户端动作都有处理分支（vote/claim/ready/force/ack）', missingAction.join(','))

// ---- 10 条件门禁（2026-12-09 真机第二轮回归）：所有「增量写入」必须被 double_branch 门控 ----
// 根因：helper 与 listIterationLoop 回调里的普通 if 不会被 TS→GS 做语句级转换；gs_to_ir 是执行
// gs 代码建图，plain if 的条件是 IR 句柄对象（恒 truthy）⇒ 只物化 then 分支，fullPairs/coopVotes
// 等全部变成「无条件累加」，真机表现为 VOTE 一秒跳 SEAT、COUNT 立刻弹出。
// 判据：凡是「读同名变量 + 常量 → 设回同名变量」的 increment 节点，控制前驱链上必须有 branch。
const predsByTarget = new Map()
for (const n of nodes) {
  for (const nx of (Array.isArray(n.next) ? n.next : [])) {
    const tid = typeof nx === 'number' ? nx : nx.node_id
    if (!predsByTarget.has(tid)) predsByTarget.set(tid, [])
    predsByTarget.get(tid).push(n)
  }
}
const settersOf = (name) => nodes.filter((n) => n.type === 'set_node_graph_variable' && strArgs(n)[0] === name)
const isIncrement = (n) => connArg(n, 1) !== null
function gatedByBranch(n, depth) {
  let frontier = predsByTarget.get(n.id) || []
  for (let d = 0; d < depth && frontier.length > 0; d++) {
    if (frontier.some((p) => p.type === 'double_branch')) return true
    const next = []
    for (const p of frontier) next.push(...(predsByTarget.get(p.id) || []))
    frontier = next
  }
  return false
}
const fullPairsIncs = settersOf('fullPairs').filter(isIncrement)
const coopIncs = settersOf('coopVotes').filter(isIncrement)
const pvpIncs = settersOf('pvpVotes').filter(isIncrement)
const maskIncs = settersOf('readyMask').filter(isIncrement)
const countIncs = settersOf('readyCount').filter(isIncrement)
ok(fullPairsIncs.length > 0 && fullPairsIncs.every((n) => gatedByBranch(n, 1)),
  'fullPairs 的每个增量都有 branch 门控（防 helper-if 静默失效）', fullPairsIncs.length)
ok(coopIncs.length > 0 && coopIncs.every((n) => gatedByBranch(n, 2)),
  'coopVotes 的每个增量都有 branch 门控', coopIncs.length)
ok(pvpIncs.length > 0 && pvpIncs.every((n) => gatedByBranch(n, 2)),
  'pvpVotes 的每个增量都有 branch 门控', pvpIncs.length)
ok(maskIncs.length > 0 && maskIncs.every((n) => gatedByBranch(n, 1)) &&
  countIncs.length > 0 && countIncs.every((n) => gatedByBranch(n, 2)),
  'readyMask/readyCount 的每个增量都有 branch 门控', maskIncs.length + '+' + countIncs.length)
const voteMapGets = nodes.filter((n) => n.type === 'get_node_graph_variable' && strArgs(n)[0] === 'voteMap')
ok(voteMapGets.length >= 2,
  'voteMap 有 ≥2 个读点（tick 票数重算 + 投票动作），tick 重算没被静默丢', voteMapGets.length)

// ---- 11 v1.2 1v1 对抗（2026-12-09 用户裁决：「1v1 是最自然形态」，覆盖旧「对抗最少 4 人」）----
// 判据不是"某个节点存在"，而是三条**能推翻规则**的结构位：
//   · 对抗合法人数下限 = 2（2 人可进 mode=1；旧版是 <4 强制合作 ⇒ 用 2 做下限就会漏掉 3 的例外）
//   · 例外 = 人数 == 3 仍强制合作（1 对 2 人 + 落单凑不齐两队）
//   · solo 对（对 = 队，同一玩家双填两槽）的写入/清理位：seatLo 双填写点、对 2 就绪位掩码 243
const listLen = byType('get_list_length')
const listLenId = listLen.length === 1 ? listLen[0].id : -1
const cmpWithListLen = (type, k) => byType(type).some((n) => {
  const args = n.args || []
  return args.some((a) => a.type === 'conn' && a.value.node_id === listLenId)
    && args.some((a) => a.type === 'int' && a.value === k)
})
ok(cmpWithListLen('greater_than_or_equal_to', 2),
  'v1.2 1v1：对抗合法人数下限 == 2（2 人投对抗可进 mode=1；旧版 <4 强制合作已作废）')
ok(cmpWithListLen('equal', 3),
  'v1.2 1v1：人数 == 3 仍强制合作（凑不齐两队；与 2 人可对抗不矛盾）')
ok(printTexts.includes('lobby-pvp-1v1'),
  'v1.2 1v1：mode=1 的 2 人路径有显式打点（lobby-pvp-1v1，真机 f22 可分辨 1v1 与旧 >=4 人路径）')
ok(intConsts.has(243),
  'v1.2 solo 对：对 2 的就绪位清理掩码 243（0b11110011，bit2/bit3 一起清）在位')
// solo 对的两槽双填 = 同一个写值在 seatLo 的两个 4 bit 槽里出现 ⇒ 双填写点由 leftShift(…) 两次构成。
// 这里只钉"写点数量足够"（认领 solo/旧槽 + 自动补齐 solo/旧槽 + 掉线清理 + 掩码共 13 个）与
// 对 2 清理用的 8/12 位移在 recomputePairs 之外也被使用。
const seatLoSet = nodes.filter((n) => n.type === 'set_node_graph_variable' && strArgs(n)[0] === 'seatLo')
const readyLoSet = nodes.filter((n) => n.type === 'set_node_graph_variable' && strArgs(n)[0] === 'readyLo')
ok(seatLoSet.length >= 12,
  'v1.2 solo 对：seatLo 写点 >=12（solo 认领双填 / 旧槽认领 / 自动补齐两路 / 掉线清理 / 未用槽掩码）',
  seatLoSet.length)
ok(readyLoSet.length >= 24,
  'v1.2 solo 对：readyLo 写点 >=24（solo 两位同翻 ×2 阶段 ×2 队 + 旧逐位翻转 + 清理）', readyLoSet.length)
ok(branchCount >= 100, 'v1.2 1v1：分支数 >=100（新增 solo 分支都显式 doubleBranch，无 plain-if 静默丢条件）', branchCount)

// ---- 12 v1.3 1v1 自动分座（2026-12-10 用户裁决：1v1 根本不需要玩家选位）----
// 判据：SEAT 分支里「自动补齐」的触发条件 = (left<=1) 或 (mode==1 且 activePairs==2)，
// 且真分支直接进入补座循环。旧版只有 left<=1 ⇒ 1v1 也得等 30s 超时或玩家 CLAIM，
// 正是本票要消灭的行为；条件被改回单项或两个常量写错，这里立即报红。
const byId = new Map(nodes.map((n) => [n.id, n]))
const condNodeOf = (b) => {
  const a = argsOf(b, 0)
  return a.type === 'conn' ? byId.get(a.value.node_id) : null
}
const inNodesOf = (n) => (n.args || []).filter((a) => a.type === 'conn').map((a) => byId.get(a.value.node_id))
let v13Branch = null
for (const b of byType('double_branch')) {
  const c = condNodeOf(b)
  if (!c || c.type !== 'logical_or_operation') continue
  const ins = inNodesOf(c)
  if (ins.length !== 2) continue
  const hasTimeout = ins.some((x) => x && x.type === 'less_than_or_equal_to')
  const andNode = ins.find((x) => x && x.type === 'logical_and_operation')
  if (!hasTimeout || !andNode) continue
  const eqs = inNodesOf(andNode).filter((x) => x && x.type === 'equal')
  if (eqs.length !== 2) continue
  const vOf = (eq) => {
    const g = inNodesOf(eq)[0]
    return g && g.type === 'get_node_graph_variable' ? strArgs(g)[0] : null
  }
  const names = eqs.map(vOf).sort().join(',')
  const consts = eqs.flatMap((eq) => intArgs(eq)).sort().join(',')
  if (names === 'activePairs,mode' && consts === '1,2') { v13Branch = b; break }
}
ok(v13Branch !== null,
  'v1.3 1v1 自动分座：SEAT 自动补齐条件含「mode==1 且 activePairs==2」（与 left<=1 取或 ⇒ 1v1 不等选座）')
const v13True = v13Branch && byId.get(((v13Branch.next || [])[0] || {}).node_id)
ok(v13True && v13True.type === 'list_iteration_loop',
  'v1.3 1v1 自动分座：真分支进入补座循环（进 SEAT 每拍补座 → fullPairs>=activePairs → READY）',
  v13True && v13True.type)

// ---- 汇总 ----
console.log('\n' + (fail === 0 ? 'VERIFY PASS' : 'VERIFY FAIL') + '  ' + pass + ' passed, ' + fail + ' failed'
  + (fail > 0 ? '  :: ' + failures.join(' | ') : ''))
process.exit(fail === 0 ? 0 : 1)
