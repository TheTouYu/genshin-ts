#!/usr/bin/env node
// server-v14/tools/verify-graph.mjs —— task-8 结构断言（读 IR，不跑引擎）
// 用法：cd 仓库根 && node workspace/tetris/server-v14/tools/verify-graph.mjs
// 覆盖：node 预算/信号实例、PICK 三张偏好图、START 排序算法（ord）、ord 驱动快照与桥、
//       掉线压缩不重排、三类独立出箱槽（66/64/65）、B 按 ord 推导队/角色/过滤、教学 38 归 B（单机+多人）。
import { readFileSync, existsSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
const here = dirname(fileURLToPath(import.meta.url))
const IR = process.argv[2] ? resolve(process.argv[2]) : join(here, '..', 'dist')
const files = { A: join(IR, 'graph.json'), B: join(IR, 'run.json') }
for (const [k, p] of Object.entries(files)) {
  if (!existsSync(p)) { console.error('缺少 ' + k + ' IR: ' + p); process.exit(1) }
}
let pass = 0, fail = 0
const fails = []
const ok = (cond, name, extra) => {
  if (cond) { pass++; console.log('PASS  ' + name) }
  else { fail++; fails.push(name); console.log('FAIL  ' + name + (extra !== undefined ? '  :: ' + extra : '')) }
}
function load(path) {
  const raw = JSON.parse(readFileSync(path, 'utf8'))
  const e = raw['0'] || raw[0]
  const nodes = e.nodes || []
  const vars = (e.variables || []).map((v) => v.name)
  const byType = (t) => nodes.filter((n) => n.type === t)
  const ints = (n) => (n.args || []).filter((a) => a.type === 'int').map((a) => a.value)
  const strs = (n) => (n.args || []).filter((a) => a.type === 'str').map((a) => a.value)
  const conns = (n) => (n.args || []).filter((a) => a.type === 'conn').map((a) => a.value)
  const nodeById = new Map(nodes.map((n) => [n.id, n]))
  const allInts = new Set()
  for (const n of nodes) for (const v of ints(n)) allInts.add(v)
  const eqInts = new Set()
  for (const n of byType('equal')) for (const v of ints(n)) eqInts.add(v)
  const setVarCount = (re) => nodes.filter((n) => n.type === 'set_node_graph_variable' && re.test(strs(n)[0] || '')).length
  const setVar = (name, val) => nodes.some((n) => n.type === 'set_node_graph_variable' && strs(n)[0] === name && (val === undefined || ints(n).includes(val)))
  const printSet = new Set(byType('print_string').flatMap(strs))
  const sendNodes = byType('send_signal_to_client_script')
  const monNodes = byType('monitor_signal')
  return { nodes, vars, byType, ints, strs, conns, nodeById, allInts, eqInts, setVar, setVarCount, printSet, sendNodes, monNodes, graph: e.graph || {} }
}
const A = load(files.A)
const B = load(files.B)

console.log('— 公共门禁 —')
ok(A.nodes.length < 2000, 'A: IR 根节点数 < 2000', A.nodes.length)
ok(B.nodes.length < 2000, 'B: IR 根节点数 < 2000', B.nodes.length)
ok(A.vars.length <= 100, 'A: 图变量数 ≤100（游戏校验器上限）', A.vars.length)
ok(B.vars.length <= 100, 'B: 图变量数 ≤100（游戏校验器上限）', B.vars.length)
const localGets = A.byType('get_local_variable').length
const localSets = A.byType('set_local_variable').length
ok(localGets >= 33 && localSets >= 33, 'A: 事件临时量生成局部变量 Get/Set 节点', [localGets, localSets])
const instA = A.sendNodes.length + A.monNodes.length
const instB = B.sendNodes.length + B.monNodes.length
ok(instA === 2, 'A: 信号复合实例 = 2（1 monitor + 1 send）', instA)
ok(instB === 2, 'B: 信号复合实例 = 2（1 monitor + 1 send）', instB)
console.log('  读数: A root=' + A.nodes.length + ' vars=' + A.vars.length + ' inst=' + instA +
  ' | B root=' + B.nodes.length + ' vars=' + B.vars.length + ' inst=' + instB)

console.log('— A = _GSTS_lobby / 1073741827（房间/选队选职责/快照/出箱）—')
ok(A.graph.type === 'server' && A.graph.id === 1073741827 && A.graph.name === '_GSTS_lobby', 'A: server / 1073741827 / _GSTS_lobby', A.graph)
ok(A.sendNodes.length === 1 && A.strs(A.sendNodes[0])[0] === 'tetris_mp_msg', 'A: 唯一 send = tetris_mp_msg')
ok(A.monNodes.length === 1 && A.strs(A.monNodes[0])[0] === 'tetris_mp_msg', 'A: 唯一 monitor = tetris_mp_msg')
for (const k of [41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 20]) ok(A.eqInts.has(k), 'A: 分支 kind=' + k)
ok(!A.eqInts.has(38) && !A.eqInts.has(40) && !A.eqInts.has(53) && !A.eqInts.has(54), 'A: 不处理 38/40/53/54（38 单机也归 B；A 只留 41-52/58/59/20）')
for (const k of [60, 61, 62, 63]) ok(A.nodes.some((n) => n.type === 'set_node_graph_variable' && A.strs(n)[0] === 'sKind' && A.ints(n).includes(k)), 'A: 快照 kind=' + k)
// PICK：三张偏好图 + 排序
for (const v of ['modeLo', 'modeHi', 'teamLo', 'teamHi', 'roleLo', 'roleHi']) ok(A.vars.includes(v), 'A: 偏好图变量 ' + v)
ok(A.setVarCount(/^teamLo$/) >= 2 && A.setVarCount(/^roleLo$/) >= 2, 'A: PICK 写入 teamLo/roleLo（setPicks）', [A.setVarCount(/^teamLo$/), A.setVarCount(/^roleLo$/)])
for (const v of ['ordLo', 'ordHi', 'n1v', 'n2v', 't1', 't2', 'c1', 'c2', 'placedMask', 'selPid', 'selRank', 'slotPref', 'anyOk', 'tmV', 'mV']) ok(A.vars.includes(v), 'A: 排序变量 ' + v)
ok(A.setVarCount(/^ordLo$/) >= 2 && A.setVarCount(/^ordHi$/) >= 2, 'A: START 写 ordLo/ordHi（arrangePlayers）', [A.setVarCount(/^ordLo$/), A.setVarCount(/^ordHi$/)])
ok(A.setVarCount(/^t1$/) >= 2 && A.setVarCount(/^t2$/) >= 2, 'A: 分队 t1/t2 写入', [A.setVarCount(/^t1$/), A.setVarCount(/^t2$/)])
ok(A.setVarCount(/^selPid$/) >= 2, 'A: 角色槽选人 selPid')
ok(A.byType('finite_loop').length >= 9, 'A: 循环数 ≥9（掉线/计数/排序/队伍/邀请等）', A.byType('finite_loop').length)
ok(A.printSet.has('room-boot') && A.printSet.has('room-tick') && A.printSet.has('room->play-again') && A.printSet.has('run-end-ok') && A.printSet.has('run-end-ignored'), 'A: 关键日志锚')
ok(A.printSet.has('room->play') === false && A.printSet.has('room-invite') === false, 'A: 非关键 print 已裁（省节点）')
// 掉线/离场：只移除本人并压缩 ord（ordRemove 在 leaveParticipant 内）；不重排
ok(A.vars.includes('tmpOrdLo') && A.vars.includes('tmpOrdHi') && A.vars.includes('tmpOrdN'), 'A: ordRemove 压缩变量（保留其余人相对座次）')
ok(A.setVarCount(/^tmpOrdLo$/) >= 2, 'A: ord 压缩实现存在')
// 邀请 3 槽 + 待回应 mask
ok(A.vars.includes('inv0') && A.vars.includes('inv1') && A.vars.includes('inv2') && !A.vars.includes('inv3'), 'A: 邀请 3 槽（inv0..2）')
ok(A.vars.includes('invTgt0') && A.vars.includes('invTgt1') && A.vars.includes('invTgt2'), 'A: 邀请待回应 mask invTgt0..2')
// 本局后加入不得抢占仍在 soloMask 中的玩家；已验证候选路径应为 !hasBit(soloMask, who) → pendingJoinMask。
const reachesVar = (start, name) => {
  const todo = [start], seen = new Set()
  while (todo.length) {
    const id = todo.pop()
    if (seen.has(id)) continue
    seen.add(id)
    const n = A.nodeById.get(id)
    if (!n) continue
    if (n.type === 'set_node_graph_variable' && A.strs(n)[0] === name) return true
    todo.push(...(n.next || []).map(e => e.node_id))
  }
  return false
}
const soloReservationBranch = A.byType('double_branch').find(branch => {
  const cond = branch.args?.[0]?.type === 'conn' && A.nodeById.get(branch.args[0].value.node_id)
  if (cond?.type !== 'logical_not_operation') return false
  const eqArg = cond.args?.[0]?.type === 'conn' && A.nodeById.get(cond.args[0].value.node_id)
  const andArg = eqArg?.type === 'equal' && eqArg.args?.[0]?.type === 'conn'
    && A.nodeById.get(eqArg.args[0].value.node_id)
  const soloRead = andArg?.type === 'bitwise_and' && andArg.args?.some(arg => arg.type === 'conn'
    && A.nodeById.get(arg.value.node_id)?.type === 'get_node_graph_variable'
    && A.strs(A.nodeById.get(arg.value.node_id))[0] === 'soloMask')
  return soloRead && reachesVar(branch.next?.[0]?.node_id, 'pendingJoinMask')
})
ok(!!soloReservationBranch, 'A: 本局后加入排除仍在单机的玩家')
ok(A.setVarCount(/^invTgt[0-2]$/) >= 6, 'A: invTgt* 写入（建/逐人移除/清）', A.setVarCount(/^invTgt[0-2]$/))
// 出箱：三类独立槽
for (const v of ['oRSend', 'oISend', 'oESend', 'oRMask', 'oIMask', 'oEMask']) ok(A.vars.includes(v), 'A: 出箱独立槽变量 ' + v)
ok(A.allInts.has(66) && A.allInts.has(64) && A.allInts.has(65), 'A: 66/64/65 三类出箱 kind 常量齐备')
ok(A.setVar('oRSend', 1) && A.setVar('oISend', 1) && A.setVar('oESend', 1), 'A: 三类出箱均会置位（互不覆盖）')
ok(A.vars.includes('oRA') && A.vars.includes('oRFrom') === false && A.vars.includes('oIId') && A.vars.includes('oEStatus'), 'A: 出箱字段紧凑（不存固定常量）')
// 桥：ord + spec + solo + 真实 me
const setCv = A.byType('set_custom_variable')
for (const nm of ['tetris_lobby_state', 'tetris_lobby_seats', 'tetris_lobby_seats_hi', 'tetris_lobby_me']) {
  ok(setCv.some((n) => A.strs(n).includes(nm)), 'A: 写桥变量 ' + nm)
}
const meSet = setCv.find((n) => A.strs(n).includes('tetris_lobby_me'))
const meSrc = meSet && A.conns(meSet)[1] && A.nodeById.get(A.conns(meSet)[1].node_id)
ok(meSrc && meSrc.type === 'get_player_id_by_player_guid', 'A: tetris_lobby_me 仍写真实玩家号', meSrc && meSrc.type)
ok(A.allInts.has(21) && A.allInts.has(30) && A.allInts.has(26), 'A: 桥位布局含 soloMask 分片（21/30/26 移位）')
// 教学/成就：A 只剩 AUX.e 三次查询（38 验收全在 B）
ok(A.byType('query_if_achievement_is_completed').length === 3, 'A: 仅 3 次成就查询（AUX.e 按收件人）', A.byType('query_if_achievement_is_completed').length)
ok(A.byType('change_achievement_progress_tally').length === 0, 'A: 无成就写入（教学验收归 B）')
// 第二场拒绝
ok(A.eqInts.has(42) && A.setVar('oRA', 42) && A.setVar('oRB', 1), 'A: OPEN 第二场 → 66 REJECT(a=42,b=1)')
ok(A.vars.includes('pendingBack') && A.setVar('pendingBack', 1), 'A: 51 BACK 过半 → pendingBack → tick 解散（RUN 亦可回厅）')

console.log('— B = _GSTS_run / 1073741826（按 ord 路由/过滤 + 教学多人验收）—')
ok(B.graph.type === 'server' && B.graph.id === 1073741826 && B.graph.name === '_GSTS_run', 'B: server / 1073741826 / _GSTS_run', B.graph)
ok(B.sendNodes.length === 1 && B.strs(B.sendNodes[0])[0] === 'tetris_mp_msg', 'B: 唯一 send = tetris_mp_msg')
ok(B.monNodes.length === 1 && B.strs(B.monNodes[0])[0] === 'tetris_mp_msg', 'B: 唯一 monitor = tetris_mp_msg')
ok(B.byType('start_timer').length === 0 && B.byType('when_timer_is_triggered').length === 0, 'B: 无定时器（纯事件驱动）')
for (const k of [30, 31, 32, 33, 36, 20, 53, 54, 40, 38]) ok(B.eqInts.has(k), 'B: 处理 kind=' + k)
for (const k of [69, 70, 68]) ok(B.nodes.some((n) => n.type === 'set_node_graph_variable' && B.strs(n)[0] === 'oKind' && B.ints(n).includes(k)), 'B: 输出 kind=' + k)
for (const v of ['bState', 'bSeats', 'bSeatsHi', 'bSolo', 'bSpec', 'bPart', 'bTeam1', 'bOnline', 'bN1', 'bRank', 'bRk2', 'bWhoRank', 'bMode', 'bHost', 'bStage', 'bRound', 'bTimeout']) ok(B.vars.includes(v), 'B: 桥/路由变量 ' + v)
const getCv = B.byType('get_custom_variable')
for (const nm of ['tetris_lobby_state', 'tetris_lobby_seats', 'tetris_lobby_seats_hi']) ok(getCv.some((n) => B.strs(n).includes(nm)), 'B: 读桥变量 ' + nm)
ok(!getCv.some((n) => B.strs(n).includes('tetris_lobby_me')), 'B: 不以 _me 参与路由')
// ord 解码：两段循环（计数/part/rank + team1）+ 非零槽过滤
ok(B.byType('finite_loop').length >= 2, 'B: ord 解码循环 ≥2（pass1 计数/rank + pass2 team1）', B.byType('finite_loop').length)
ok(B.setVarCount(/^bTeam1$/) >= 2, 'B: team1 由 ord 前 n1 项现算（非玩家号升序假设）')
ok(B.byType('division').length >= 1, 'B: n1=floor(n/2) 计算存在')
ok(B.setVarCount(/^bWhoRank$/) >= 2, 'B: 记录发送者在 ord 的 rank（角色/过滤）')
ok(B.byType('modulo_operation').length >= 2, 'B: 角色奇偶/尾位判定（modulo）')
// 教学 38 在 B：单机(a=1&solo) + 多人(SETTLE+timeout=0+角色匹配)
ok(B.allInts.has(7) && B.allInts.has(8) && B.allInts.has(9), 'B: 成就 id 7/8/9')
ok(B.byType('change_achievement_progress_tally').length === 4, 'B: 成就写入 4 处（单机全控 + 多人全控/行动/旋转）', B.byType('change_achievement_progress_tally').length)
ok(B.byType('query_if_achievement_is_completed').length >= 4, 'B: 写前查询 ≥4', B.byType('query_if_achievement_is_completed').length)
ok(B.vars.includes('bSolo') && B.setVarCount(/^bSolo$/) >= 1, 'B: 单机 38 读 solo 位')
ok(B.vars.includes('bTimeout') && B.allInts.has(0), 'B: 多人 38 要求 timeout==0（非断线中止）')
ok(B.printSet.has('guide-ok-solo') && B.printSet.has('guide-ok-match'), 'B: 教学日志锚')
// 53/54/30-36/20 路由
const sendB = B.sendNodes[0]
const fromArg = (sendB.args || [])[2]
const fromSrc = fromArg && fromArg.type === 'conn' && B.nodeById.get(fromArg.value.node_id)
ok(fromSrc && fromSrc.type === 'get_node_graph_variable' && B.strs(fromSrc)[0] === 'oFrom', 'B: send from 取 oFrom（真实 pid）')
ok(B.vars.includes('oMask') && B.setVarCount(/^oMask$/) >= 5, 'B: 路由目标掩码 oMask 写入', B.setVarCount(/^oMask$/))
ok(B.byType('equal').length >= 25, 'B: 判定节点数 ≥25', B.byType('equal').length)

console.log('\n' + (fail === 0 ? 'ALL PASS' : 'FAILED') + ': ' + pass + ' passed, ' + fail + ' failed')
if (fail) { console.log('失败项: ' + fails.join(' | ')); process.exit(1) }
