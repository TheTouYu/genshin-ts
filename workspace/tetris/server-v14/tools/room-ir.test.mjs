#!/usr/bin/env node
// Replay the exported Genshin-TS JSON IR subset (no business-model reimplementation).
// Usage: node server-v14/tools/room-ir.test.mjs [distDir] [oldDistForComparison] [twoPlayerTrace.json]
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const dist = path.resolve(process.argv[2] || path.join(path.dirname(fileURLToPath(import.meta.url)), '../dist'))
const FILES = [['graph.json', 'room'], ['run.json', 'relay'], ['tick.json', 'clock']]
const DATA = new Set(['get_node_graph_variable', 'get_custom_variable', 'get_local_variable',
  'query_game_time_elapsed',
  'get_corresponding_value_from_list', 'get_list_of_player_entities_on_the_field',
  'get_player_guid_by_player_id', 'get_player_id_by_player_guid', 'get_player_nickname', 'query_entity_by_guid',
  'query_guid_by_entity', 'query_if_entity_is_on_the_field', 'query_if_achievement_is_completed',
  'get_self_entity', 'assembly_list', 'addition', 'subtraction', 'multiplication', 'division',
  'modulo_operation', 'left_shift_operation', 'right_shift_operation', 'bitwise_and', 'bitwise_or',
  'greater_than', 'greater_than_or_equal_to', 'less_than', 'less_than_or_equal_to', 'equal',
  'logical_and_operation', 'logical_or_operation', 'logical_not_operation'])
const FLOW = new Set(['when_entity_is_created', 'when_timer_is_triggered', 'monitor_signal',
  'set_player_escape_validity', 'set_player_settlement_success_status',
  'set_node_graph_variable', 'set_local_variable', 'modify_value_in_list', 'set_custom_variable',
  'print_string', 'start_timer', 'send_signal_to_client_script', 'change_achievement_progress_tally',
  'double_branch', 'multiple_branches', 'finite_loop', 'list_iteration_loop'])
const SUPPORTED = new Set([...DATA, ...FLOW])
const portOf = (e) => (typeof e === 'object' ? (e.source_index ?? 0) : 0)
const edgeTarget = (n, port) => {
  const e = (n.next || []).find((e) => portOf(e) === port)
  return e == null ? null : (typeof e === 'object' ? e.node_id : e)
}
const src = (e) => (e == null ? null : (typeof e === 'object' ? e.node_id : e))

class Graph {
  constructor(ir, sim, label) {
    this.ir = ir; this.sim = sim; this.label = label
    this.nodes = new Map(ir.nodes.map((n) => [n.id, n]))
    this.vars = new Map((ir.variables || []).map((v) => [v.name, Array.isArray(v.value) ? v.value.slice() : v.value]))
    this.locals = new Map(); this.loops = []; this.steps = 0; this.sig = null; this.timerName = null
  }
  val(a) { return a.type === 'conn' ? this.read(a.value) : a.value }
  read({ node_id: id, index: idx }) {
    this.reads++
    const n = this.nodes.get(id)
    const a = n.args || []
    const v = (i) => this.val(a[i])
    switch (n.type) {
      case 'get_node_graph_variable': return this.vars.get(v(0))
      case 'get_custom_variable': return this.sim.custom.get(`${v(0)}:${v(1)}`)
      case 'get_local_variable': return idx === 0 ? { local: id } : (this.locals.get(id) ?? v(0))
      case 'get_corresponding_value_from_list': return (v(0) || [])[v(1)]
      case 'get_list_of_player_entities_on_the_field': return this.sim.players.slice()
      case 'get_player_nickname': return this.sim.nicknames.get(v(0))
      case 'get_self_entity': return 'self'
      case 'query_game_time_elapsed': return this.sim.seconds
      case 'get_player_guid_by_player_id': case 'query_guid_by_entity':
        return this.sim.guid.get(v(0)) ?? v(0)
      case 'query_entity_by_guid': case 'get_player_id_by_player_guid':
        return [...this.sim.guid].find(([, guid]) => guid === v(0))?.[0] ?? v(0)
      case 'query_if_entity_is_on_the_field': return this.sim.onField.has(v(0))
      case 'query_if_achievement_is_completed': return this.sim.ach.has(`${v(0)}:${v(1)}`)
      case 'assembly_list': return a.map((x) => this.val(x))
      case 'finite_loop': case 'list_iteration_loop':
        for (let k = this.loops.length - 1; k >= 0; k--) if (this.loops[k].has(id)) return this.loops[k].get(id)
        return 0
      case 'monitor_signal': {
        const key = ['', '', '', 'from', 'seq', 'kind', 'a', 'b', 'c', 'd', 'e', 'f', 'g'][idx]
        return this.sig?.[key] ?? 0
      }
      case 'when_timer_is_triggered': return idx === 2 ? this.timerName : undefined
      default: return this.ops(n, v)
    }
  }
  ops(n, v) {
    const a = v(0), b = n.args[1] ? v(1) : undefined
    const I = (x) => BigInt(Math.trunc(Number(x)))
    switch (n.type) {
      case 'addition': return a + b
      case 'subtraction': return a - b
      case 'multiplication': return a * b
      case 'division': return Math.trunc(a / b)
      case 'modulo_operation': return a % b
      case 'left_shift_operation': return Number(I(a) << I(b))
      case 'right_shift_operation': return Number(I(a) >> I(b))
      case 'bitwise_and': return Number(I(a) & I(b))
      case 'bitwise_or': return Number(I(a) | I(b))
      case 'greater_than': return a > b
      case 'greater_than_or_equal_to': return a >= b
      case 'less_than': return a < b
      case 'less_than_or_equal_to': return a <= b
      case 'equal': return a === b
      case 'logical_and_operation': return !!a && !!b
      case 'logical_or_operation': return !!a || !!b
      case 'logical_not_operation': return !a
      default: throw new Error(`${this.label} unsupported data node #${n.id} ${n.type}`)
    }
  }
  run(id) {
    if (id == null) return
    const n = this.nodes.get(id)
    if (!n) throw new Error(`${this.label} missing node #${id}`)
    if (++this.steps > 2_000_000) throw new Error(`${this.label} step budget exceeded at #${id}`)
    if (this.exec(n)) return
    const next = edgeTarget(n, 0)
    if (next != null) this.run(next)
  }
  exec(n) {
    const v = (i) => this.val(n.args[i])
    if (DATA.has(n.type)) return false
    switch (n.type) {
      case 'double_branch': this.run(edgeTarget(n, v(0) ? 0 : 1)); return true
      case 'multiple_branches': {
        const want = v(0); let port = 0
        for (let k = 1; k < n.args.length; k++) if (v(k) === want) { port = k; break }
        this.run(edgeTarget(n, port)); return true
      }
      case 'finite_loop': {
        const end = v(1)
        for (let i = v(0); i <= end; i++) {
          this.loops.push(new Map([[n.id, i]])); this.run(edgeTarget(n, 0)); this.loops.pop()
        }
        this.run(edgeTarget(n, 1)); return true
      }
      case 'list_iteration_loop': {
        for (const item of (v(0) || []).slice()) {
          this.loops.push(new Map([[n.id, item]])); this.run(edgeTarget(n, 0)); this.loops.pop()
        }
        this.run(edgeTarget(n, 1)); return true
      }
      case 'set_node_graph_variable': this.vars.set(v(0), v(1)); return false
      case 'set_local_variable': {
        const h = v(0); if (!h || h.local == null) throw new Error(`${this.label} #${n.id} bad local handle`)
        this.locals.set(h.local, v(1)); return false
      }
      case 'modify_value_in_list': { const l = v(0); if (!Array.isArray(l)) throw new Error(`${this.label} #${n.id} not a list`); l[v(1)] = v(2); return false }
      case 'set_custom_variable': this.sim.custom.set(`${v(0)}:${v(1)}`, v(2)); return false
      case 'start_timer': this.sim.timers.push({ graph: this.label, name: v(1), repeat: v(2), intervals: v(3) }); return false
      case 'set_player_escape_validity': case 'set_player_settlement_success_status':
        this.sim.verdicts.push([this.sim.seconds, v(0), v(1)]); return false
      case 'send_signal_to_client_script': {
        const name = v(0)
        const keys = name === 'tetris_mp_msg' ? ['from', 'seq', 'kind', 'a', 'b', 'c', 'd', 'e', 'f', 'g']
          : name === 'tetris_lobby_name' ? ['pid', 'nickname'] : null
        assert(keys && n.args.length === keys.length + 2, `unexpected send #${n.id}: ${name}`)
        const params = Object.fromEntries(keys.map((k, i) => [k, v(i + 2)]))
        this.sim.out.push({ graph: this.label, pid: v(1), name, params }); return false
      }
      case 'print_string': this.sim.prints.push({ graph: this.label, text: v(0) }); return false
      case 'change_achievement_progress_tally': this.sim.ach.add(`${v(0)}:${v(1)}`); return false
      case 'when_entity_is_created': case 'when_timer_is_triggered': case 'monitor_signal': return false
      default: throw new Error(`${this.label} unsupported flow node #${n.id} ${n.type}`)
    }
  }
  fire(kind, match, run) {
    for (const n of this.ir.nodes) if (n.type === kind && match(n)) {
      // Each handler invocation owns one local frame, shared by its loop iterations only.
      this.locals.clear(); this.steps = 0; this.reads = 0; run(n)
      // Proxy only: one flow visit or data pin evaluation, not an engine frame or logged f6.
      this.sim.work[this.label] = this.steps + this.reads
    }
  }
  created() { this.fire('when_entity_is_created', () => true, (n) => this.run(src((n.next || [])[0]))) }
  timer(name) {
    this.fire('when_timer_is_triggered', () => true, (n) => { this.timerName = name; this.run(src((n.next || [])[0])) })
  }
  signal(name, p) {
    this.fire('monitor_signal', (n) => n.args?.[0]?.value === name, (n) => { this.sig = p; this.run(src((n.next || [])[0])) })
  }
}

class Sim {
  constructor(dir) {
    this.guid = new Map()
    this.seconds = 0
    this.verdicts = []
    this.nicknames = new Map()
    Object.assign(this, { custom: new Map(), ach: new Set(), onField: new Set(), players: [], out: [], prints: [], timers: [], graphs: [], work: {} })
    for (const [file, label] of FILES) {
      const p = path.join(dir, file); if (!fs.existsSync(p)) continue
      this.graphs.push(new Graph(JSON.parse(fs.readFileSync(p, 'utf8'))[0], this, label))
    }
    if (this.graphs.length < 2 || !this.graphs.find((g) => g.label === 'relay')) throw new Error(`missing graph.json/run.json in ${dir}`)
  }
  online(...pids) { this.players = [...pids]; this.onField = new Set(pids); return this }
  boot() {
    this.out = []; this.prints = []
    for (const g of this.graphs) g.created()
    for (const g of this.graphs) g.timer('tetris_room_boot')
    return this.out
  }
  tick() {
    this.work = {}
    this.out = []; this.prints = []
    for (const g of this.graphs) g.timer('tetris_room_tick')
    return this.out
  }
  send(from, kind, f = {}) {
    this.work = {}
    this.out = []
    const p = { from, seq: 0, a: 0, b: 0, c: 0, d: 0, e: 0, f: 0, g: 0, ...f, kind }
    for (const g of this.graphs) g.signal('tetris_mp_msg', p)
    return this.out
  }
}

const results = []
const check = (ok, msg) => { if (!ok) throw new Error(msg) }
const eq = (a, b, msg) => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${msg}: expected ${JSON.stringify(b)}, got ${JSON.stringify(a)}`) }
const eqArr = (a, b, msg) => eq([...a].sort((x, y) => x - y), [...b].sort((x, y) => x - y), msg)
const recipients = (out, kind) => out.filter((p) => p.params.kind === kind).map((p) => p.pid)
const only = (out, kind) => out.filter((p) => p.params.kind === kind)
const tickPrints = (s) => s.prints.filter((p) => p.text === 'room-tick').length
const meta = (out) => {
  const p = only(out, 60)[0]; if (!p) throw new Error('no 60 snapshot')
  const b = p.params.b, c = p.params.c
  return { matchId: b & 31, round: (b >>> 5) & 31, stage: (b >>> 10) & 7, mode: (b >>> 13) & 1, host: (b >>> 14) & 31, left: (b >>> 19) & 63, timeout: (b >>> 25) & 3, coop: c & 15, pvp: (c >>> 4) & 15, nPlayers: (c >>> 8) & 15, nSpec: (c >>> 12) & 31 }
}
const test = (name, fn) => {
  try { fn(); results.push([name, true]); console.log(`PASS ${name}`) }
  catch (e) { results.push([name, false]); console.log(`FAIL ${name}: ${e.message}`); if (process.env.DEBUG) console.log(e.stack) }
}
const fresh = (...pids) => new Sim(dist).online(...pids)

test('关卡内每位玩家单独满 61 秒才写入结果，离场、同座换人及重进重新计时', () => {
  const s = fresh(1, 16)
  const clock = s.graphs.find(g => g.label === 'clock')
  assert(clock.vars.has('graceMask'))
  clock.vars.set('graceMask', 65535)
  clock.vars.get('graceDue').fill(1)
  s.boot()
  const at = sec => { s.seconds = sec; s.tick() }
  const grant = (t, pid) => [[t, pid, true], [t, pid, 'settlement_status_victory']]
  at(4)
  for (let i = 0; i < 70; i++) at(5)
  s.online(1, 16, 3); at(12)
  s.online(1, 3); at(30)
  s.online(1, 3, 16); at(31)
  at(59); at(60)
  assert.deepEqual(s.verdicts, [])
  at(61); at(61); at(72)
  assert.deepEqual(s.verdicts, grant(61, 1))
  at(73); at(91)
  assert.deepEqual(s.verdicts, [...grant(61, 1), ...grant(73, 3)])
  s.guid.set(16, 16001); at(92); at(152)
  assert.deepEqual(s.verdicts, [...grant(61, 1), ...grant(73, 3)])
  at(153); at(181)
  assert.deepEqual(s.verdicts, [...grant(61, 1), ...grant(73, 3), ...grant(153, 16)])
  s.seconds = 0; s.verdicts = []; s.online(1); s.boot()
  at(60)
  assert.deepEqual(s.verdicts, [])
  at(61)
  assert.deepEqual(s.verdicts, grant(61, 1))
})

test('IR 形状：支持的子集、monitor_signal、B 名单和常规转发双出口', () => {
  const s = new Sim(dist)
  for (const g of s.graphs) {
    for (const n of g.ir.nodes) check(SUPPORTED.has(n.type), `${g.label} #${n.id} unsupported ${n.type}`)
    for (const n of g.ir.nodes.filter((n) => /signal/.test(n.type))) {
      check(['monitor_signal', 'send_signal_to_client_script'].includes(n.type), `${g.label} #${n.id} signal entry must be monitor_signal/send: ${n.type}`)
    }
  }
  for (const label of ['room', 'relay']) {
    const g = s.graphs.find((x) => x.label === label)
    check(g.ir.nodes.some((n) => n.type === 'monitor_signal' && n.args?.[0]?.value === 'tetris_mp_msg'), `${label} monitor_signal tetris_mp_msg`)
  }
  const sends = s.graphs.find(g => g.label === 'relay').ir.nodes.filter(n => n.type === 'send_signal_to_client_script')
  eq(sends.map(n => n.args[0].value).sort(), ['tetris_lobby_name', 'tetris_mp_msg'], 'relay signals')
})

test('39 名单仅回给在场请求者，姓名和编号随当前实体同步', () => {
  const s = fresh(16, 3, 1)
  s.nicknames = new Map([[1, '白昼'], [3, '夜航'], [16, '晚风']])
  s.boot()
  const roster = target => s.players.map(pid => ({
    graph: 'relay', pid: target, name: 'tetris_lobby_name', params: { pid, nickname: s.nicknames.get(pid) }
  }))
  assert.deepEqual(s.send(16, 39, { a: 3, b: 1 }), roster(16))
  s.online(1, 3)
  s.nicknames.set(3, '新昵称')
  assert.deepEqual(s.send(1, 39), roster(1))
  assert.deepEqual(s.send(16, 39), [], 'offline requester')
  // Exercise the numeric guard independently of the on-field check.
  for (const pid of [0, 17]) {
    s.onField.add(pid)
    assert.deepEqual(s.send(pid, 39), [], 'requester outside 1..16')
  }
  assert(!s.tick().some(p => p.name === 'tetris_lobby_name'), 'no roster broadcast on tick')
})

test('boot/tick 广播、每拍一次 room-tick、空房', () => {
  const s = fresh(1, 2, 3); s.boot()
  eq(s.timers.map(t => [t.name, t.repeat]), [['tetris_room_boot', false], ['tetris_room_tick', true]], 'unique timers')
  eq(s.timers[1].intervals, [1], 'one second interval')
  const out = s.tick()
  for (const k of [60, 61, 62, 63]) eqArr(recipients(out, k), [1, 2, 3], `broadcast kind ${k}`)
  eq(new Set(out.map(p => p.params.a)).size, 1, 'one version per frame')
  check(out.every((p) => p.name === 'tetris_mp_msg'), 'all S2C use tetris_mp_msg')
  eq(tickPrints(s), 1, 'room-tick exactly once per tick')
  const empty = fresh(); empty.boot()
  eq(empty.tick().length, 0, 'empty room sends nothing')
  eq(tickPrints(empty), 1, 'empty room still ticks once')
})

test('同拍多槽：先拒绝+邀请+应答，ACK 不清；靠后玩家仍收 64/65；下一拍不复发', () => {
  const s = fresh(1, 2, 3, 4); s.boot(); s.tick()
  s.send(1, 42, { a: 0 })                         // OPEN, then snapshot its matchId
  const mid = meta(s.tick()).matchId
  s.send(4, 42, { a: 0 })                         // reject 66 -> P4 (after P1/P2/P3)
  s.send(3, 45, { a: 0, c: mid, e: 5 })           // invite 64 scope0 -> P1,P2,P4
  s.send(4, 46, { a: 5, b: 1, c: mid })           // accept -> 65 to P3,P4 (both after first player)
  s.send(1, 58, {})                               // ACK must not clear queued R/I/E slots
  const out = s.tick()
  eqArr(recipients(out, 66), [4], '66 recipient')
  eqArr(recipients(out, 64), [1, 2, 4], '64 recipients incl. two after first')
  eqArr(recipients(out, 65), [3, 4], '65 recipients after first')
  eq(out.filter(p => p.pid === 4).map(p => p.params.kind), [60, 61, 62, 63, 66, 64, 65], 'ordered delivery')
  eq(tickPrints(s), 1, 'room-tick once')
  const next = s.tick()
  for (const k of [64, 65, 66]) eq(recipients(next, k).length, 0, `kind ${k} not repeated next tick`)
  eq(tickPrints(s), 1, 'room-tick once on next tick')
})

test('OPEN JOIN START READY END + B 40/53/54/普通转发/多人 38 验收', () => {
  const s = fresh(1, 2, 3, 4); s.boot(); s.tick()
  s.send(1, 42, { a: 0 })
  let out = s.tick(), m = meta(out)
  const mid = m.matchId
  eq([m.matchId, m.round, m.stage, m.host, m.nPlayers], [1, 1, 1, 1, 1], 'OPEN -> VOTE')
  s.send(2, 43, { a: mid }); s.send(3, 43, { a: mid }); s.send(4, 43, { a: mid, b: 1 })
  s.send(2, 47, { a: mid, b: 0, c: 1, d: 1, e: m.round })  // PICK coop/team1/action
  out = s.tick(); m = meta(out)
  eq([m.stage, m.nPlayers, m.nSpec, m.coop], [1, 3, 1, 1], 'JOIN -> VOTE with 3 players + 1 spectator')
  s.send(1, 49, { a: mid })
  out = s.tick(); m = meta(out)
  check(m.stage === 2 && m.mode === 0 && m.host === 1 && m.left > 0 && m.left <= 60, `START -> PLAY(60s): ${JSON.stringify(m)}`)
  for (const pid of [1, 2, 3]) s.send(pid, 48, { a: mid, b: 1, c: m.round })
  out = s.tick(); m = meta(out)
  eq([m.stage, m.left], [3, 0], 'READY all -> RUN')
  eqArr(recipients(out, 60), [1, 2, 3, 4], '60 broadcast reaches participants and spectator')

  // B: 40 HELLO -> 68 to all other online; 53 MARK -> 69 same-team mates; 54 EMOTE -> 70 all other online.
  let r = s.send(2, 40, { a: 11, b: 12, c: 13, d: 14, e: 15, f: 16, g: 17 })
  eqArr(recipients(r, 68), [1, 3, 4], '40 -> 68 recipients')
  eq(only(r, 68)[0].params, { from: 2, seq: 0, kind: 68, a: 11, b: 12, c: 13, d: 14, e: 15, f: 16, g: 17 }, '68 payload')
  r = s.send(2, 53, { a: 21, b: 22, c: 23, d: 24, e: 1 })
  eqArr(recipients(r, 69), [1, 3], '53 -> 69 team1 mates')
  eq(only(r, 69)[0].params, { from: 2, seq: 0, kind: 69, a: 2, b: 21, c: 22, d: 23, e: 24, f: 0, g: 0 }, '69 payload')
  r = s.send(2, 54, { a: 31, b: 32, c: 33 })
  eqArr(recipients(r, 70), [1, 3, 4], '54 -> 70 all other online')
  eq(only(r, 70)[0].params, { from: 2, seq: 0, kind: 70, a: 2, b: 31, c: 32, d: 0, e: 0, f: 0, g: 0 }, '70 payload')

  // B ordinary forwarding: non-host match packets -> host only; host packets -> participants + spectators.
  r = s.send(2, 30, { seq: 7, a: mid, b: 1, c: 41, d: 42, e: 43, f: 44, g: 45 })
  eqArr(recipients(r, 30), [1], '30 non-host -> host')
  eq(only(r, 30)[0].params, { from: 2, seq: 7, kind: 30, a: mid, b: 1, c: 41, d: 42, e: 43, f: 44, g: 45 }, '30 payload')
  r = s.send(4, 31, { seq: 8, a: mid, b: 1, c: 51 })
  eqArr(recipients(r, 31), [1], '31 spectator -> host')
  eq([only(r, 31)[0].params.from, only(r, 31)[0].params.seq], [4, 8], '31 from/seq')
  eq(s.send(2, 32, { a: mid, b: 1 }).length, 0, '32 non-host dropped')
  r = s.send(1, 32, { seq: 9, a: mid, b: 1, c: 61, d: 62, e: 63, f: 64, g: 65 })
  eqArr(recipients(r, 32), [2, 3, 4], '32 host -> others')
  eq([only(r, 32)[0].params.seq, only(r, 32)[0].params.c, only(r, 32)[0].params.g], [9, 61, 65], '32 payload')
  for (const kind of [33, 36]) {
    const fields = { seq: 17, a: mid, b: 1, c: 91, d: 92, e: 93, f: 94, g: 95 }
    r = s.send(1, kind, fields)
    eqArr(recipients(r, kind), [2, 3, 4], `${kind} host -> others`)
    eq(only(r, kind)[0].params, { from: 1, seq: 17, kind, ...fields }, `${kind} unchanged payload`)
  }
  eq(s.send(0, 54).length, 0, 'no replay on invalid sender')
  eq(s.send(1, 34).length, 0, 'no replay on unused kind')
  eq(s.send(2, 53, { e: 2 }).length, 0, 'no replay on wrong round')
  const short = s.send(2, 54, { seq: 18, a: 9, b: 8, c: 7, d: 6, e: 5, f: 4, g: 3 })
  eq(only(short, 70)[0].params, { from: 2, seq: 0, kind: 70, a: 2, b: 9, c: 8, d: 0, e: 0, f: 0, g: 0 }, 'short packet after long packet')

  // Host END 20: B relays to others and A enters SETTLE.
  r = s.send(1, 20, { a: mid, b: 1, c: 99, d: 98, e: 97, f: 96, g: 95 })
  eqArr(recipients(r, 20), [2, 3, 4], '20 host -> others')
  eq([only(r, 20)[0].params.a, only(r, 20)[0].params.c, only(r, 20)[0].params.g], [mid, 99, 95], '20 payload')
  out = s.tick(); m = meta(out)
  eq([m.stage, m.round, m.timeout], [4, 1, 0], 'END -> SETTLE, timeout=0')

  // B multiplayer GUIDE_DONE 38: P2 pick rolePref=action => coop ord=[2,1,3], roles P2=2, P1=4, P3=1.
  s.send(2, 38, { a: 2, c: 1 }); s.send(1, 38, { a: 4, c: 1 }); s.send(3, 38, { a: 1, c: 1 })
  for (const k of ['2:8', '1:9', '3:7']) check(s.ach.has(k), `38 granted achievement ${k}`)
})

test('非房间时钟不推进邀请；第 20 拍过期；重启清待发；PID16 定向投递', () => {
  const s = fresh(1, 16); s.boot(); s.tick()
  s.send(1, 45, { a: 1, b: 16, e: 7 })
  const room = s.graphs.find(g => g.label === 'room')
  for (const g of s.graphs) g.timer('tetris_boot')
  eq(room.vars.get('invTtl'), [20, 0, 0, 1], 'foreign timer ignored')
  eq(recipients(s.tick(), 64), [16], 'pid16 delivery')
  for (let i = 1; i < 19; i++) s.tick()
  eq(room.vars.get('invTtl'), [1, 0, 0, 1], 'TTL before expiry')
  s.tick(); s.send(16, 46, { a: 7, b: 1 })
  const rejected = only(s.tick(), 66)[0]
  eq([rejected.pid, rejected.params.a, rejected.params.b], [16, 46, 7], 'expired response')
  s.send(1, 45, { a: 1, b: 16, e: 8 }); s.boot()
  eq(room.vars.get('invTtl'), [0, 0, 0, 1], 'boot reset')
  eq(recipients(s.tick(), 64), [], 'no stale delivery')
})

test('八人分队、掉线回收、过半 BACK；反转同实体事件顺序', () => {
  const pids = [1, 2, 3, 4, 5, 6, 7, 16]
  const s = fresh(...pids); s.graphs.reverse(); s.boot(); s.tick()
  s.send(1, 42, { a: 1 })
  for (const p of pids.slice(1)) s.send(p, 43, { a: 1 })
  s.send(1, 49, { a: 1 })
  for (const p of pids) s.send(p, 48, { a: 1, b: 1, c: 1 })
  const frame = s.tick(), snap = meta(frame)
  eq([snap.stage, snap.nPlayers, snap.mode], [3, 8, 1], 'eight in RUN')
  eq(only(frame, 61)[0].params.c, 7 + (16 << 5), 'high seats')
  s.online(...pids.slice(1))
  const after = meta(s.tick())
  eq([after.stage, after.host, after.nPlayers, after.timeout], [4, 2, 7, 2], 'host left')
  for (const p of [2, 3, 4, 5]) s.send(p, 51, { a: 1, b: 1, c: 1 })
  const back = meta(s.tick())
  eq([back.stage, back.matchId, back.nPlayers, back.coop, back.pvp], [0, 0, 0, 0, 0], 'back to lobby')
})

test('无业务的 58/59 不遍历全房；换成员、投票、掉线与重启使成员数据立即刷新', () => {
  const s = fresh(16, 5, 1); s.boot()
  eq(s.send(5, 59), [], 'first resync initializes identity only')
  eq(s.custom.get('5:tetris_lobby_me'), 5, 'identity before first tick')
  const cold = s.tick(), cost = s.work.clock
  const members = out => only(out, 62)[0].params.b
  const packed = 1 + (5 << 7) + (16 << 14)
  eq(members(cold), packed, 'sorted, not engine list order')
  const steady = s.tick()
  eq(members(steady), packed, 'steady members')
  check(s.work.clock < cost, 'stable tick must skip rebuild')
  const orig = s.custom.set
  s.custom.set = () => { throw new Error('unexpected write during ACK/RESYNC') }
  for (const k of [58, 59]) {
    eq(s.send(5, k, { a: 2 }), [], 'no immediate packet')
    check(s.work.room < 40, 'no roster work on ACK/RESYNC')
  }
  s.custom.set = orig
  s.send(16, 41, { a: 1 }); eq(members(s.tick()), packed + (32 << 14), 'solo activity')
  s.send(16, 42); s.send(1, 43); s.send(5, 43, { b: 1 })
  const roster = s.tick()
  eq(members(roster), packed + 64 + (96 << 7) + (64 << 14), 'players and spec')
  eq(meta(roster).nSpec, 1, 'spectator count')
  for (const p of [1, 16]) s.send(p, 47, { a: 1, b: 1, e: 1 })
  const vote = meta(s.tick()); eq([vote.coop, vote.pvp, vote.mode], [0, 2, 1], 'two high/low votes')
  s.send(16, 47, { a: 1, b: 0, e: 1 }); eq(meta(s.tick()).mode, 0, 'changed pid16 only')
  s.send(1, 47, { a: 1, b: 0, e: 1 }); eq(meta(s.tick()).coop, 2, 'changed low only')
  s.custom.set('self:tr14_nPlayers', 7); eq(meta(s.tick()).nPlayers, 2, 'repair shared count')
  s.send(1, 44); s.online(16, 1, 8)
  const leave = s.tick(); eq(members(leave), 1 + (8 << 7) + (80 << 14), 'leave+offline at same size')
  eq(meta(leave).nSpec, 0, 'offline spectator')
  eq(s.custom.get('8:tetris_lobby_me'), 8, 'new player identity')
  s.boot(); eq(members(s.tick()), 1 + (8 << 7) + (16 << 14), 'restart clears old membership')
})

if (process.argv[3]) test('逐事件对拍旧新编译结果（输出、共享状态、桥、邀请槽及成就）', () => {
  const costs = new Map()
  const row = (label, old, cur) => {
    const pair = costs.get(label) ?? [0, 0, 0]
    pair[0]++; pair[1] += old; pair[2] += cur; costs.set(label, pair)
  }
  let events = 0
  for (const size of [2, 8, 16]) for (const reverse of [false, true]) for (const mode of [0, 1]) {
    const ids = [1, 5, 16, 2, 12, 7, 3, 14, 9, 13, 11, 4, 6, 8, 15, 10].slice(0, size)
    const players = ids.slice(0, 8)
    const sims = [new Sim(path.resolve(process.argv[3])), fresh()]
    for (const s of sims) { if (reverse) s.graphs.reverse(); s.online(...ids); s.boot() }
    const sample = (label, ...args) => {
      const states = sims.map(s => {
        s.prints = []
        const out = args.length ? s.send(...args) : s.tick()
        const vars = s.graphs.find(g => g.label === 'room').vars
        return [out, s.custom, s.ach, s.prints, ...['invPack', 'invTgt', 'invTtl'].map(k => vars.get(k))]
      })
      assert.deepEqual(states[1], states[0], `event ${++events} n=${size} ${label} ${JSON.stringify(args)}`)
      const work = sims.map(s => Object.values(s.work).reduce((a, b) => a + b, 0))
      row(`${size}p ${label}`, ...work)
      return states[1][0]
    }
    const tick = label => sample(label)
    const send = (pid, k, p) => sample(`k${k}`, pid, k, p)
    tick('cold'); tick('idle'); send(1, 42, { a: mode }); tick('open')
    send(1, 45, { a: 1, b: 5, c: 1, e: 9 }); send(1, 58, { a: 2 }); send(5, 59); tick('invite')
    send(5, 46, { a: 9, b: 1 }); tick('accept')
    for (const p of ids.slice(2)) send(p, 43, { a: 1, b: Number(!players.includes(p)) })
    for (const p of players) send(p, 47, { a: 1, b: mode, c: p % 3, d: (p + 1) % 3, e: 1 })
    tick('vote'); tick('steady vote'); send(1, 49, { a: 1 }); tick('play')
    for (const p of players) send(p, 48, { a: 1, b: 1, c: 1 })
    eq(meta(tick('run')).stage, 3, 'RUN')
    for (const p of ids) for (const k of [30, 31, 32, 33, 34, 35, 36, 40, 53, 54, 58, 59]) send(p, k, { a: 1, b: 1, e: 1 })
    send(1, 20, { a: 1, b: 1 }); tick('settle')
    for (const p of ids) for (const a of [1, 2, 3]) send(p, 38, { a, c: 1 })
    for (const p of players) send(p, 50, { a: 1, b: 1, c: 1 })
    tick('restart')
    for (const p of players) send(p, 48, { a: 1, b: 1, c: 2 })
    for (const s of sims) s.online(...ids.slice(1))
    tick('host left')
    for (const s of sims) s.online()
    tick('disconnect'); tick('empty')
  }
  console.log(`Compared ${events} events. Mean flow + data evaluations (both handlers; NOT f6):`)
  for (const [label, [n, before, after]] of costs) {
    if (label.startsWith('2p ') || / (idle|cold|k49|host left|disconnect)$/.test(label)) {
      console.log(`${label}: ${Math.round(before / n)} -> ${Math.round(after / n)}`)
    }
  }
})

// 双人 3743：A 每条 monitor 只取一次；C 取每次房间 tick 的所有发送，不能按秒合并。
// 现场记录未携带 pid → 对实际负载字段做多重集比对；新旧 IR 额外比较收件人、顺序与每一步状态。
if (process.argv[4]) test('现场双人输入逐条回放：新旧图等价，真实十整数包不缺不重', () => {
  const traces = JSON.parse(fs.readFileSync(process.argv[4], 'utf8'))
  assert(traces.length > 0)
  const keys = ['from', 'seq', 'kind', 'a', 'b', 'c', 'd', 'e', 'f', 'g']
  const bag = packets => packets.map(p => p.join(',')).sort()
  let compared = 0, packets = 0, ticks = 0
  for (const { file, session, events } of traces) {
    const sims = [new Sim(path.resolve(process.argv[3])), fresh()]
    for (const s of sims) { s.online(1, 5); s.boot() }
    const work = [0, 0], bySecond = new Map()
    let prev = -1, frames = 0
    for (const e of events) {
      const at = `${file}/${session} rec ${e.rec} sec ${e.sec}`
      assert(e.rec > prev && ['tick', 'signal'].includes(e.kind), at)
      prev = e.rec
      const second = bySecond.get(e.sec) ?? [0, 0]
      const states = sims.map((s, i) => {
        const out = e.kind === 'tick' ? s.tick() : s.send(e.payload[0], e.payload[2],
          Object.fromEntries(keys.map((key, j) => [key, e.payload[j]])))
        const ops = Object.values(s.work).reduce((a, b) => a + b, 0)
        work[i] += ops; second[i] += ops
        const room = s.graphs.find(g => g.label === 'room').vars
        return [out, s.custom, s.ach, s.prints, room.get('invPack'), room.get('invTgt'), room.get('invTtl')]
      })
      if (Number.isInteger(e.sec)) bySecond.set(e.sec, second)
      assert.deepEqual(states[1], states[0], at + ' IR mismatch')
      compared++
      if (e.kind === 'tick') {
        const actual = states[1][0].map(p => keys.map(key => p.params[key]))
        eq(bag(actual), bag(e.packets), at + ' real payload')
        packets += actual.length; ticks++; frames++
      }
    }
    assert(frames > 0 && work[1] < work[0])
    const peak = [0, 1].map(i => Math.max(...[...bySecond.values()].map(pair => pair[i])))
    console.log(`${file}/${session}: ${events.length} events; ${frames} ticks; IR work ${work.join(' -> ')}, max/s ${peak.join(' -> ')}`)
  }
  console.log(`${compared} events; ${ticks} ticks; ${packets} live payloads (IR work is not f6)`)
})

const failed = results.filter(([, ok]) => !ok)
console.log(`\n${results.length - failed.length}/${results.length} passed (${dist})`)
process.exitCode = failed.length ? 1 : 0
