#!/usr/bin/env node
// server-v14/tools/verify-graph.mjs —— task-8 结构断言（读 IR，不跑引擎）
// 用法：cd 仓库根 && node workspace/tetris/server-v14/tools/verify-graph.mjs
// 覆盖：node 预算/信号实例、PICK 三张偏好图、START 排序算法（ord）、ord 驱动快照与桥、
//       掉线压缩不重排、三类独立出箱槽（66/64/65）、B 按 ord 推导队/角色/过滤、教学 38 归 B（单机+多人）。
import { readFileSync, existsSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { fields, prefix } from '../src/shared/fields.ts'
const here = dirname(fileURLToPath(import.meta.url))
const IR = process.argv[2] ? resolve(process.argv[2]) : join(here, '..', 'dist')
const files = { A: join(IR, 'graph.json'), B: join(IR, 'run.json'), C: join(IR, 'tick.json') }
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
  const variableDefs = e.variables || []
  const vars = variableDefs.map((v) => v.name)
  const byType = (t) => nodes.filter((n) => n.type === t)
  const ints = (n) => (n.args || []).filter((a) => a.type === 'int').map((a) => a.value)
  const strs = (n) => (n.args || []).filter((a) => a.type === 'str').map((a) => a.value)
  const conns = (n) => (n.args || []).filter((a) => a.type === 'conn').map((a) => a.value)
  const nodeById = new Map(nodes.map((n) => [n.id, n]))
  const allInts = new Set()
  for (const n of nodes) for (const v of ints(n)) allInts.add(v)
  const eqInts = new Set()
  for (const n of byType('equal')) for (const v of ints(n)) eqInts.add(v)
  const shared = nodes.filter(n => /^(get|set)_custom_variable$/.test(n.type) && strs(n)[0]?.startsWith(prefix))
  const state = new Set([...vars, ...shared.map(n => strs(n)[0].slice(prefix.length))])
  const reads = name => nodes.filter(n => n.type === 'get_node_graph_variable' && strs(n)[0] === name ||
    n.type === 'get_custom_variable' && strs(n)[0] === prefix + name)
  const writes = name => nodes.filter(n => n.type === 'set_node_graph_variable' && strs(n)[0] === name ||
    n.type === 'set_custom_variable' && strs(n)[0] === prefix + name)
  const setVarCount = re => [...state].filter(key => re.test(key)).reduce((sum, key) => sum + writes(key).length, 0)
  const setVar = (name, val) => writes(name).some(n => val === undefined || ints(n).includes(val))
  const printSet = new Set(byType('print_string').flatMap(strs))
  const sendNodes = byType('send_signal_to_client_script')
  const monNodes = byType('monitor_signal')
  return { nodes, vars, variableDefs, byType, ints, strs, conns, nodeById, allInts, eqInts, setVar, setVarCount, printSet, sendNodes, monNodes, shared, state, reads, writes, graph: e.graph || {} }
}
const A = load(files.A)
const B = load(files.B)
const C = load(files.C)

console.log('— 公共门禁 —')
const bridge = ['tetris_lobby_state', 'tetris_lobby_seats', 'tetris_lobby_seats_hi', 'tetris_lobby_me']
for (const [label, g] of Object.entries({ A, B, C })) {
  const gets = g.byType('get_local_variable'), sets = g.byType('set_local_variable')
  console.log(`${label} roots=${g.nodes.length} vars=${g.vars.length} local=${gets.length}/${sets.length} shared=${g.shared.length}`)
  ok(g.nodes.length > 0 && g.nodes.length <= 900 && g.vars.length <= 100, `${label}: 根节点与图变量预算`)
  ok(g.nodes.filter(n => /^(get|set)_node_graph_variable$/.test(n.type)).every(n =>
    g.vars.includes(n.args[0]?.value) && (!n.type.startsWith('set') || n.args[1]?.value != null)), `${label}: 图变量均声明且写入有值`)
  ok(sets.every(n => n.args[0]?.value.index === 0 && gets.some(x => x.id === n.args[0].value.node_id) && n.args[1]?.value != null) &&
    gets.every(x => sets.some(n => n.args[0]?.value.node_id === x.id)), `${label}: 局部身份线完整且均有写入`)
  ok(g.nodes.filter(n => /^(get|set)_custom_variable$/.test(n.type)).every(n =>
    n.args[1]?.type === 'str' && (bridge.includes(n.args[1].value) || g.shared.includes(n))), `${label}: 自定义变量名须在白名单`)
  const names = new Set(g.shared.map(n => n.args[1].value))
  const required = g === B ? ['stage', 'mode', 'matchId', 'round', 'host', 'timeout', 'partMask',
    'specMask', 'soloMask', 'ordLo', 'ordHi', 'nPlayers'] : fields
  ok(names.size === required.length && required.every(k => names.has(prefix + k) && !g.vars.includes(k)), `${label}: 共享字段一致、无私有镜像`, required.filter(k => !names.has(prefix + k)))
  const selfIds = new Set(g.shared.map(n => n.args[0].value.node_id))
  ok(selfIds.size === 1 && g.nodeById.get([...selfIds][0])?.type === 'get_self_entity' &&
    g.shared.every(n => n.type !== 'set_custom_variable' || (n.args[3]?.value === false && (n.args[2]?.value?.type ?? n.args[2]?.type) === 'int')),
    `${label}: 共享读写复用同一个 self，写 int 不发事件`)
  if (g === B) {
    ok(g.shared.every(n => n.type === 'get_custom_variable') && !g.byType('set_custom_variable').length,
      'B: 仅可读取同实体路由字段，不得变更房间')
    continue
  }
  const lookup = g.variableDefs.find(v => v.name === 'pidByBit')
  ok(lookup?.type === 'int_list' && lookup.value[0] === 0 && lookup.value.length === 19 &&
    Array.from({ length: 16 }, (_, k) => lookup.value[(1 << k) % 19] === k + 1).every(Boolean) &&
    !g.writes('pidByBit').length && g.reads('pidByBit').every(n => !g.byType('modify_value_in_list')
      .some(u => u.args[0].value.node_id === n.id)), `${label}: 只读最小 pid 表 0 及所有 16 个单比特映射`)
  const timer = g.byType('when_timer_is_triggered')
  ok(timer.length === 1 && ['tetris_room_boot', 'tetris_room_tick'].every(t => g.byType('equal').some(n =>
    g.strs(n).includes(t) && g.conns(n).some(c => c.node_id === timer[0].id && c.index === 2))), `${label}: 精确匹配两种房间时钟`)
}
ok(A.byType('start_timer').length === 0 && C.byType('start_timer').length === 2, '只有 C 启动 boot/tick')
ok(A.sendNodes.length === 0 && C.monNodes.length === 0, 'A 不发送，C 不监听信号')
ok(C.graph.type === 'server' && C.graph.id === 1073741828 && C.graph.name === '_GSTS_room_tick', 'C: server / 1073741828 / _GSTS_room_tick')

console.log('— A 房间、分队、邀请；C 时钟、快照、出箱 —')
ok(A.graph.type === 'server' && A.graph.id === 1073741827 && A.graph.name === '_GSTS_lobby', 'A: server / 1073741827 / _GSTS_lobby', A.graph)
ok(C.sendNodes.length === 7 && C.sendNodes.every((n) => C.strs(n)[0] === 'tetris_mp_msg'),
  'C: 七个 TICK send 均为 tetris_mp_msg')
ok(A.monNodes.length === 1 && A.strs(A.monNodes[0])[0] === 'tetris_mp_msg', 'A: 唯一 monitor = tetris_mp_msg')
const dispatches = A.byType('multiple_branches')
const dispatchCases = (node) => (node.args || []).slice(1).map((arg) => arg.value)
const roomKinds = new Set(dispatches.flatMap(dispatchCases))
for (const k of [41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 20]) ok(roomKinds.has(k), 'A: 分支 kind=' + k)
ok(dispatches.length === 2 && dispatches.every((n) => dispatchCases(n).length <= 10),
  'A: 两个分派各不超过 10 个命名 case')
ok(dispatches.some((n) => JSON.stringify(dispatchCases(n)) === '[41,42,43,44,45,46,47,48,49,50]') &&
  dispatches.some((n) => JSON.stringify(dispatchCases(n)) === '[20,51,52]'),
  'A: 分派保留 10+3 分组')
ok(dispatches.every((n) => Array.from({ length: n.args.length }, (_, i) => i)
  .every((index) => n.next.some((edge) => edge.source_index === index))),
  'A: 每个命名 case 和 default 均有执行出口')
ok([38, 40, 53, 54, 58].every(k => !A.eqInts.has(k) && !roomKinds.has(k)) &&
  !roomKinds.has(59) && A.eqInts.has(59), 'A: 只处理 41–52/20，59 仅补首次身份，不走业务分派')
for (const k of [60, 61, 62, 63, 64, 65, 66]) ok(C.sendNodes.filter(n => n.args[4]?.value === k).length === 1, 'C: send payload kind=' + k)
const playersSend = C.sendNodes.find(n => n.args[4]?.value === 61)
for (const [i, key] of ['ordLo', 'ordHi'].entries()) {
  ok(C.reads(key).some(n => n.id === playersSend?.args[6 + i]?.value.node_id), 'C: PLAYERS 直接读 ' + key)
}
ok([A, C].every(g => !g.state.has('playB') && !g.state.has('playC')), 'A/C: 无重复打包变量')
// PICK：三张偏好图 + 排序
for (const v of ['modeLo', 'modeHi', 'teamLo', 'teamHi', 'roleLo', 'roleHi']) ok(A.state.has(v), 'A: 偏好变量 ' + v)
ok(A.setVarCount(/^teamLo$/) >= 2 && A.setVarCount(/^roleLo$/) >= 2, 'A: PICK 写入 teamLo/roleLo（setPicks）', [A.setVarCount(/^teamLo$/), A.setVarCount(/^roleLo$/)])
const highPickVars = ['modeHi', 'teamHi', 'roleHi']
for (const name of highPickVars) {
  const writesPid16Value = A.writes(name).some((n) => {
    const arg = n.args[n.type === 'set_custom_variable' ? 2 : 1]
    return arg.type === 'conn' && arg.value.index === 1 && A.nodeById.get(arg.value.node_id)?.type === 'get_local_variable'
  })
  const reader = name === 'modeHi' ? C : A
  const reads = reader.reads(name)
  const readsOnlyLowTwoBits = reads.length > 0 && reads.every((n) => {
    const users = reader.nodes.filter((user) => reader.conns(user).some((c) => c.node_id === n.id))
    const decoded = users.filter(u => u.type === 'bitwise_and' && reader.ints(u).includes(3))
    if (name !== 'modeHi') return decoded.length === 1 && users.length === 1
    // C 额外只允许原样校验、保存缓存键。解码仍必须掩掉高位。
    return decoded.length === 1 && users.length === 3 && users.some(u => reader.writes('lastHi').includes(u)) &&
      users.some(u => u.type === 'equal' && reader.conns(u).some(c => reader.reads('lastHi').includes(reader.nodeById.get(c.node_id))))
  })
  ok(writesPid16Value && readsOnlyLowTwoBits, 'A: pid16 偏好 hi 槽 raw 2bit ' + name)
}
const pid15Bounds = [A, C].flatMap(g => g.byType('less_than_or_equal_to').filter((n) => {
  const source = n.args?.[0]?.type === 'conn' && g.nodeById.get(n.args[0].value.node_id)
  return g.ints(n).includes(15) && source?.type === 'finite_loop' && g.ints(source).join(',') === '1,16'
}))
ok(pid15Bounds.length >= 3, 'A/C: pid1..15 使用 30bit low 偏好槽', pid15Bounds.length)
for (const v of ['ordLo', 'ordHi']) ok(A.state.has(v), 'A: 排序状态变量 ' + v)
for (const v of ['n1v', 'n2v', 't1', 't2', 'c1', 'c2', 'placedMask', 'rV', 'tmV', 'mV', 'anyOk', 'slotPref', 'selPid', 'selRank', 'candRank']) ok(!A.vars.includes(v), 'A: 排序 scratch 使用局部生命周期 ' + v)
ok(A.setVarCount(/^ordLo$/) >= 2 && A.setVarCount(/^ordHi$/) >= 2, 'A: START 写 ordLo/ordHi（arrangePlayers）', [A.setVarCount(/^ordLo$/), A.setVarCount(/^ordHi$/)])
ok(A.byType('get_local_variable').length + C.byType('get_local_variable').length >= 41, 'A/C: 事件临时量使用局部变量')
ok(A.byType('finite_loop').length + C.byType('finite_loop').length >= 9, 'A/C: 掉线/计数/排序/队伍/邀请循环')
ok(C.printSet.has('room-boot') && C.printSet.has('room-tick') && A.printSet.has('room->play-again') && A.printSet.has('run-end-ok') && A.printSet.has('run-end-ignored'), 'A/C: 关键日志锚')
ok(A.printSet.has('room->play') === false && A.printSet.has('room-invite') === false, 'A: 非关键 print 已裁（省节点）')
// 掉线/离场：按当拍离场掩码一次压缩 ord；保留其余成员相对顺序。
ok(!C.vars.includes('tmpOrdLo') && !C.vars.includes('tmpOrdHi') && !C.vars.includes('tmpOrdN'), 'C: ordRemove 压缩累加量使用局部变量')
ok(['ordLo', 'ordHi'].every(k => C.writes(k).some(n => n.args[2]?.type === 'conn')), 'C: ord 压缩结果写回共享状态')
// 邀请三字段列表：前三项为槽位，非零第四项作为长度哨兵。
const inviteNames = ['invPack', 'invTgt', 'invTtl']
const inviteDefs = new Map(A.variableDefs.filter(v => inviteNames.includes(v.name)).map(v => [v.name, v]))
ok(inviteNames.every(name => A.vars.includes(name)) && !A.vars.some(name => /^inv(?:[0-2]|Tgt[0-2]|Ttl[0-2])$/.test(name)),
  'A: 邀请三字段列表替代旧标量槽')
ok(inviteNames.every(name => { const v = inviteDefs.get(name); return v?.type === 'int_list' && Array.isArray(v.value) && v.value.length === 4 && v.value[3] !== 0 }),
  'A: 邀请列表含非零第四项哨兵')
const inviteLoops = A.byType('finite_loop').filter(n => A.ints(n)[0] === 0 && A.ints(n)[1] === 2)
ok(inviteLoops.length >= 4, 'A: 邀请槽循环和 boot 重置均限定 0..2', inviteLoops.length)
const inviteListUses = new Set(A.byType('get_corresponding_value_from_list').concat(A.byType('modify_value_in_list'))
  .flatMap(n => { const arg = n.args?.[0]; return arg?.type === 'conn' ? [arg.value.node_id] : [] }))
const inviteReads = A.byType('get_node_graph_variable').filter(n => inviteNames.includes(A.strs(n)[0]))
ok(inviteReads.length >= 3 && inviteReads.every(n => inviteListUses.has(n.id)),
  'A: 邀请图变量读取用于索引/修改列表', inviteReads.length)
const inviteModifies = A.byType('modify_value_in_list').filter(n => {
  const src = A.nodeById.get(A.conns(n)[0]?.node_id)
  return src?.type === 'get_node_graph_variable' && inviteNames.includes(A.strs(src)[0])
})
ok(inviteModifies.length >= 9 && !inviteModifies.some(n => n.args?.[1]?.type === 'int' && n.args[1].value === 3),
  'A: 邀请列表写入保持前三槽及 TTL 初始化', inviteModifies.length)
ok(!A.byType('set_node_graph_variable').some(n => inviteNames.includes(A.strs(n)[0])),
  'A: 邀请列表以实时引用修改')
// 本局后加入不得抢占仍在 soloMask 中的玩家；已验证候选路径应为 !hasBit(soloMask, who) → pendingJoinMask。
const reachesVar = (start, name) => {
  const todo = [start], seen = new Set()
  while (todo.length) {
    const id = todo.pop()
    if (seen.has(id)) continue
    seen.add(id)
    const n = A.nodeById.get(id)
    if (!n) continue
    if (A.writes(name).includes(n)) return true
    todo.push(...(n.next || []).map(e => e.node_id ?? e))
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
    && A.reads('soloMask').includes(A.nodeById.get(arg.value.node_id)))
  return soloRead && reachesVar(branch.next?.find(e => e.source_index === 0)?.node_id, 'pendingJoinMask')
})
ok(!!soloReservationBranch, 'A: 本局后加入排除仍在单机的玩家')
// 出箱：三类独立槽
for (const v of ['oRMask', 'oIMask', 'oEMask']) {
  ok(A.writes(v).length && A.writes(v).every(n => n.args[2]?.type === 'conn'), 'A: 只写收件人，不清 ' + v)
  ok(C.reads(v).length && C.writes(v).length === 2 && C.writes(v).every(n => n.args[2]?.value === 0),
    'C: 只在启动与广播结束清 ' + v)
}
ok(['oRSend', 'oISend', 'oESend', 'oRFrom', 'oRD', 'tmpSlotFound'].every(v => !A.state.has(v) && !C.state.has(v)), '无重复旗标或固定字段')
const rejectSend = C.sendNodes.find(n => n.args[4]?.value === 66)
ok(rejectSend?.args[8]?.type === 'int' && rejectSend.args[8].value === 0, 'C: reject d 固定为 0')
// 桥：ord + spec + solo + 真实 me
for (const [label, g] of Object.entries({ A, C })) {
  const writes = g.byType('set_custom_variable').filter(n => !g.shared.includes(n))
  for (const key of bridge) ok(writes.filter(n => g.strs(n).includes(key)).length === 1, `${label}: 写桥变量 ${key}`)
  const me = writes.find(n => g.strs(n).includes('tetris_lobby_me'))
  ok(g.nodeById.get(me?.args[2]?.value.node_id)?.type === 'get_player_id_by_player_guid', `${label}: me 写真实玩家号`)
  ok([21, 30, 26].every(v => g.allInts.has(v)), `${label}: 桥位布局含 soloMask 分片`)
  ok(!g.byType('change_achievement_progress_tally').length, `${label}: 无成就写入`)
}
ok(!A.byType('query_if_achievement_is_completed').length && C.byType('query_if_achievement_is_completed').length === 3, 'C: 仅 3 次成就查询（AUX.e 按收件人）')
// 第二场拒绝
ok(roomKinds.has(42) && A.setVar('oRA', 42) && A.setVar('oRB', 1), 'A: OPEN 第二场 → 66 REJECT(a=42,b=1)')
ok(C.reads('pendingBack').length && A.setVar('pendingBack', 1), 'A: 51 BACK 过半 → pendingBack → tick 解散（RUN 亦可回厅）')

console.log('— B = _GSTS_run / 1073741826（按 ord 路由/过滤 + 教学多人验收）—')
ok(B.graph.type === 'server' && B.graph.id === 1073741826 && B.graph.name === '_GSTS_run', 'B: server / 1073741826 / _GSTS_run', B.graph)
const sendB = B.sendNodes.find(n => n.args[0]?.value === 'tetris_mp_msg')
const roster = B.sendNodes.find(n => n.args[0]?.value === 'tetris_lobby_name')
ok(B.sendNodes.length === 2 && sendB?.args.length === 12 && roster?.args.length === 4,
  'B: tetris_mp_msg 十整数、tetris_lobby_name 编号与昵称各一处发送')
ok(B.monNodes.length === 1 && B.strs(B.monNodes[0])[0] === 'tetris_mp_msg', 'B: 唯一 monitor = tetris_mp_msg')
ok(B.byType('start_timer').length === 0 && B.byType('when_timer_is_triggered').length === 0, 'B: 无定时器（纯事件驱动）')
for (const k of [30, 31, 32, 33, 36, 20, 53, 54, 40, 38, 39]) ok(B.eqInts.has(k), 'B: 处理 kind=' + k)
const localWrites = arg => B.byType('set_local_variable').filter(n =>
  arg?.type === 'conn' && arg.value.index === 1 && n.args[0].value.node_id === arg.value.node_id)
const kindWrites = localWrites(sendB?.args[4])
for (const k of [69, 70, 68]) ok(kindWrites.some(n => n.args[1].value === k), 'B: 输出 kind=' + k)
for (const v of ['bTeam1', 'bN1', 'bWhoRank', 'bM', 'bR', 'bRole']) ok(B.vars.includes(v), 'B: 座次与角色变量 ' + v)
ok(B.byType('get_custom_variable').length === B.shared.length, 'B: 不读玩家桥或 _me')
// The nickname loop supplies the subject, while its recipient comes from the
// monitor's 'from' pin. The ordinary relay loop instead supplies its recipient.
const input = (n, i, pin=0) => {
  const arg = n?.args?.[i]
  if (arg?.type === 'conn' && arg.value.index === pin) return B.nodeById.get(arg.value.node_id)
}
const nickname = input(roster, 3), subject = input(nickname, 0), recipient = input(sendB, 1)
const playerId = input(roster, 2), subjectGuid = input(playerId, 0)
const target = input(roster, 1), targetGuid = input(target, 0)
ok(B.byType('list_iteration_loop').length === 2 && subject !== recipient &&
  [subject, recipient].every(n => n?.type === 'list_iteration_loop' && input(n, 0)?.type === 'get_list_of_player_entities_on_the_field'),
  'B: 名单和常规转发各遍历一次在线列表')
ok(nickname?.type === 'get_player_nickname' && playerId?.type === 'get_player_id_by_player_guid' &&
  subjectGuid?.type === 'query_guid_by_entity' && input(subjectGuid, 0) === subject,
  'B: 昵称和编号来自同一名单实体')
ok(target?.type === 'query_entity_by_guid' && targetGuid?.type === 'get_player_guid_by_player_id' &&
  input(targetGuid, 0, 3) === B.monNodes[0] && B.byType('query_if_entity_is_on_the_field').some(n => input(n, 0) === target),
  'B: 39 回包目标取自请求者并检查在场')
ok(B.byType('finite_loop').length === 1 && B.ints(B.byType('finite_loop')[0]).join(',') === '0,7',
  'B: 仅 38/53 解码一次 ord 0..7，不再双扫')
ok(B.setVarCount(/^bTeam1$/) >= 2, 'B: team1 由 ord 前 n1 项现算（非玩家号升序假设）')
ok(B.byType('division').length >= 1, 'B: n1=floor(n/2) 计算存在')
ok(B.setVarCount(/^bWhoRank$/) >= 2, 'B: 记录发送者在 ord 的 rank（角色/过滤）')
ok(B.byType('modulo_operation').length >= 2, 'B: 角色奇偶/尾位判定（modulo）')
// 教学 38 在 B：单机(a=1&solo) + 多人(SETTLE+timeout=0+角色匹配)
ok(B.allInts.has(7) && B.allInts.has(8) && B.allInts.has(9), 'B: 成就 id 7/8/9')
ok(B.byType('change_achievement_progress_tally').length === 4, 'B: 成就写入 4 处（单机全控 + 多人全控/行动/旋转）', B.byType('change_achievement_progress_tally').length)
ok(B.byType('query_if_achievement_is_completed').length >= 4, 'B: 写前查询 ≥4', B.byType('query_if_achievement_is_completed').length)
ok(B.reads('soloMask').length === 1, 'B: 单机 38 读 solo 位')
ok(B.byType('equal').some(n => B.ints(n).includes(0) && B.conns(n).some(c => B.reads('timeout').includes(B.nodeById.get(c.node_id)))), 'B: 多人 38 要求 timeout==0（非断线中止）')
ok(B.printSet.has('guide-ok-solo') && B.printSet.has('guide-ok-match'), 'B: 教学日志锚')
// 53/54/30-36/20 路由
const fromSrc = input(sendB, 2)
ok(B.reads('who').includes(fromSrc) && !B.state.has('oFrom') && !B.state.has('oSend'), 'B: send from 直接用 who，无冗余旗标')
ok(!B.vars.some(k => /^o[A-Z]/.test(k)) && B.byType('set_local_variable').every(n => n.args[1].value !== 0),
  'B: 出箱仅用事件局部量，无重复清零')
ok([3, 4, 5, 6, 7, 8, 9, 10, 11].every((i, j) => localWrites(sendB?.args[i]).length === [1, 4, 2, 2, 2, 2, 2, 1, 1][j]),
  'B: 序号和长包尾部仅写一次，短包共用 A/B/C，四种 kind 共用单发送口')
ok(B.byType('greater_than').some(n => n.args[1]?.value === 0 && localWrites(n.args[0]).length === 7),
  'B: 七处收件人路由共享非零 mask 闸')
ok(B.byType('equal').length >= 25, 'B: 判定节点数 ≥25', B.byType('equal').length)

console.log('\n' + (fail === 0 ? 'ALL PASS' : 'FAILED') + ': ' + pass + ' passed, ' + fail + ' failed')
if (fail) { console.log('失败项: ' + fails.join(' | ')); process.exit(1) }
