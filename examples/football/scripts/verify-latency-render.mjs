// @status: active (2026-12-01; execute decoded candidate composites, no game writes)
// node examples/football/scripts/verify-latency-render.mjs <candidate.gil|gia> [report.json]
// This is an offline device model: it proves decoded control/data flow and bounded
// commands, not network delay, engine replacement semantics or observed screen latency.
import assert from 'node:assert/strict'
import { readFileSync, writeFileSync } from 'node:fs'
import { createHash } from 'node:crypto'
import { resolve } from 'node:path'
import { loadDocument, buildReport } from '../../../dist/tools/parse-gil-node-graph.js'

assert(process.argv[2], 'provide an isolated candidate .gil or compiled .gia')
const path = resolve(process.argv[2])
const doc = loadDocument(path)
const reports = new Map(['fb_latency_render', 'fb_drive_ball'].map(name => [name,
  buildReport(doc, { composite: name, depth: 0, maxItems: 9999, maxPins: 0 })
]))
const render = reports.get('fb_latency_render')
assert.equal(render.target.definition_id, 1610700056)
assert.deepEqual(render.target.interface.inputs.map(p => [p.name, p.type]),
  [['ball', 'Entity'], ['rball', 'Entity'], ['trigger', 'Integer']])
assert.deepEqual(render.target.interface.outflows.map(p => p.name), ['done'])
const parsed = new Map()
for (const [name, report] of reports) {
  assert(report.graph.node_count < 2000, `${name}: node budget`)
  const nodes = new Map(report.graph.nodes.map(n => [n.index, n]))
  const boundary = report.graph.boundary
  const inputs = new Map(boundary.filter(b => b.outer.kind === 3)
    .map(b => [`${b.inner_node}:${b.inner.index}`, b.outer.index]))
  const entries = boundary.filter(b => b.outer.kind === 1 && b.outer.index === 0)
  const exits = new Set(boundary.filter(b => b.outer.kind === 2 && b.outer.index === 0)
    .map(b => `${b.inner_node}:${b.inner.index}`))
  assert.equal(entries.length, 1, `${name}: one execution entry`)
  assert.equal(exits.size, 1, `${name}: one execution exit`)
  const visiting = new Set(), done = new Set()
  function walk(id) {
    if (done.has(id)) return
    assert(!visiting.has(id), `${name}: execution cycle ${id}`)
    visiting.add(id)
    for (const p of nodes.get(id).pins.filter(p => p.kind === 'OutFlow')) {
      assert((p.connections?.length ?? 0) <= 1, `${name}: execution fan-out ${id}`)
      for (const c of p.connections ?? []) walk(c.id)
    }
    visiting.delete(id)
    done.add(id)
  }
  for (const id of nodes.keys()) walk(id)
  parsed.set(name, { nodes, inputs, entry: entries[0].inner_node, exits })
}

const lit = v => v == null ? 0 : typeof v !== 'object' ? v :
  'value' in v ? lit(v.value) : 'enum' in v ? v.enum : 'id' in v ? v.id :
  'x' in v ? [v.x, v.y, v.z] : v.empty ? 0 : assert.fail('unknown literal')
const copy = v => Array.isArray(v) ? [...v] : v
const plus = (a, b) => a.map((x, i) => x + b[i])
const minus = (a, b) => a.map((x, i) => x - b[i])
const scale = (a, k) => a.map(x => x * k)
const norm = a => Math.hypot(...a)
const near = (a, b, eps = 1e-5) => assert(Math.abs(a - b) < eps, `${a} != ${b}`)
const nearVec = (a, b, eps = 1e-5) => a.forEach((v, i) => near(v, b[i], eps))

function world() {
  const ball = 1001, rball = 2002
  const vars = new Map([[ball, {
    fb_lr_tick: 0, fb_lr_time: 0, fb_lr_reset: 0, fb_render_active: 0,
    fb_rtick: 0, fb_rtrecv: 1, fb_rdur: 0.22, fb_reset_tick: 0,
    fb_rpx: 0, fb_rpy: 0.25, fb_rpz: 0,
    fb_rvx: 0, fb_rvy: 0, fb_rvz: 0, fb_rsx: 0, fb_rsy: 0, fb_rsz: 0
  }]])
  const w = { ball, rball, vars, now: 1, pos: [0, 0.25, 0], rotation: [0, 0, 0],
    commands: [], spins: [], teleports: [], starts: [], writes: [], calls: [],
    nextTimer: null, device: null, maxExec: 0, maxDataReads: 0 }
  w.state = vars.get(ball)
  function execute(name, args, stats) {
    const graph = parsed.get(name), locals = new Map()
    let exits = 0
    const input = (n, i) => {
      const boundaryKey = `${n.index}:${i}`
      if (graph.inputs.has(boundaryKey)) return copy(args[graph.inputs.get(boundaryKey)])
      const p = n.inputs.find(p => p.index === i)
      assert(p, `${name}/${n.api} ${n.index}: missing input ${i}`)
      assert((p.sources?.length ?? 0) <= 1, `${name}/${n.index}: multiple data inputs`)
      return p.sources?.length ? ev(graph.nodes.get(p.sources[0].node), p.sources[0].pin.index) : lit(p.value)
    }
    function ev(n, out = 0) {
      assert(++stats.data < 10000, 'per-call data evaluation budget')
      const a = i => input(n, i)
      switch (n.generic_id) {
        case 18: return out === 0 ? n.index : copy(locals.has(n.index) ? locals.get(n.index) : a(0))
        case 50: assert(vars.has(a(0)), 'unknown state entity'); return vars.get(a(0))[a(1)] ?? 0
        case 310: assert.equal(a(0), ball); assert.equal(a(1), 'fb_clk'); return w.now
        case 99: assert.equal(a(0), rball); return copy(out === 0 ? w.pos : w.rotation)
        case 225: return [a(0), a(1), a(2)]
        case 9: return a(0)[out]
        case 10: return plus(a(0), a(1))
        case 11: return minus(a(0), a(1))
        case 12: return scale(a(0), a(1))
        case 220: return norm(a(0))
        case 74: { const v = a(0), l = norm(v); assert(l > 0); return scale(v, 1 / l) }
        case 474: {
          // Server input order is Euler rotation then vector (the client API
          // reverses these inputs). Rotation is R=Ry*Rx*Rz.
          const v = a(1), r = a(0).map(x => x * Math.PI / 180)
          const cz = Math.cos(r[2]), sz = Math.sin(r[2])
          const z = [v[0] * cz - v[1] * sz, v[0] * sz + v[1] * cz, v[2]]
          const cx = Math.cos(r[0]), sx = Math.sin(r[0])
          const x = [z[0], z[1] * cx - z[2] * sx, z[1] * sx + z[2] * cx]
          const cy = Math.cos(r[1]), sy = Math.sin(r[1])
          return [x[0] * cy + x[2] * sy, x[1], -x[0] * sy + x[2] * cy]
        }
        case 200: return a(0) + a(1)
        case 202: return a(0) - a(1)
        case 204: return a(0) * a(1)
        case 206: return a(0) / a(1)
        case 14: return a(0) === a(1)
        case 230: return a(0) < a(1)
        case 231: return a(0) <= a(1)
        case 232: return a(0) > a(1)
        case 233: return a(0) >= a(1)
        case 226: return Boolean(a(0) && a(1))
        case 227: return Boolean(a(0) || a(1))
        case 229: return !a(0)
        default: assert.fail(`unsupported data node ${n.generic_id} ${n.api}`)
      }
    }
    function exec(id) {
      const n = graph.nodes.get(id), a = i => input(n, i)
      assert(++stats.exec < 1000, 'per-call execution budget')
      let port = 0
      switch (n.generic_id) {
        case 2: port = a(0) ? 0 : 1; break
        case 19: locals.set(a(0), copy(a(1))); break
        case 22: {
          const entity = a(0), key = a(1), value = a(2)
          assert.equal(entity, ball, 'shared render state must be owned by state ball')
          vars.get(entity)[key] = value
          w.writes.push({ time: w.now, key, value })
          break
        }
        case 311:
          assert.equal(a(0), ball); assert.equal(a(1), 'fb_rtick')
          w.nextTimer = w.now + 0.18
          w.starts.push(w.now)
          break
        case 775: {
          assert.equal(a(0), rball); assert.equal(a(2), 5500, 'instant reset movement')
          w.pos = copy(a(4)); w.device = null
          assert(w.pos[1] >= 0.25, 'reset below ground')
          w.teleports.push({ time: w.now, pos: copy(w.pos), duration: a(8) })
          break
        }
        case 84: {
          const entity = a(0), duration = a(2), velocity = copy(a(3))
          assert.equal(entity, rball); assert(velocity.every(Number.isFinite), 'nonfinite velocity')
          assert(norm(velocity) <= 45.00001, 'render speed cap')
          w.device = { until: w.now + duration, velocity }
          w.commands.push({ time: w.now, entity, duration, velocity })
          break
        }
        case 85: {
          const command = { time: w.now, entity: a(0), duration: a(2), angle: a(3), axis: copy(a(4)) }
          const linear = w.commands.at(-1)
          assert(linear, 'rotation must follow linear movement')
          assert.equal(command.entity, linear.entity); near(command.time, linear.time)
          near(command.duration, linear.duration)
          assert(Number.isFinite(command.angle) && command.axis.every(Number.isFinite), 'nonfinite spin')
          w.spins.push(command)
          break
        }
        case 1610700050: execute('fb_drive_ball', [a(0), a(1), a(2), a(3), a(4)], stats); break
        default: assert.fail(`unsupported execution node ${n.generic_id} ${n.api}`)
      }
      if (graph.exits.has(`${id}:${port}`)) { exits++; return }
      for (const c of n.pins.find(p => p.kind === 'OutFlow' && p.index === port)?.connections ?? []) exec(c.id)
    }
    exec(graph.entry)
    assert.equal(exits, 1, `${name}: execution must return exactly once`)
  }
  w.invoke = trigger => {
    const stats = { exec: 0, data: 0 }, before = w.commands.length
    execute('fb_latency_render', [ball, rball, trigger], stats)
    w.calls.push({ time: w.now, trigger, commands: w.commands.length - before, ...stats })
    w.maxExec = Math.max(w.maxExec, stats.exec)
    w.maxDataReads = Math.max(w.maxDataReads, stats.data)
  }
  w.timer = () => { w.nextTimer = null; w.invoke(1) }
  const integrate = to => {
    assert(to >= w.now - 1e-9, 'time reversed')
    if (w.device) {
      const dt = Math.max(0, Math.min(to, w.device.until) - w.now)
      w.pos = plus(w.pos, scale(w.device.velocity, dt))
    }
    w.now = to
  }
  w.advance = (to, timers = true) => {
    let count = 0
    while (timers && w.nextTimer !== null && w.nextTimer <= to + 1e-10) {
      assert(++count < 1000, 'timer failed to settle')
      integrate(Math.max(w.now, w.nextTimer)); w.timer()
    }
    integrate(to)
  }
  w.packet = (tick, pos, vel, spin = [0, 0, 0], reset = 0) => {
    Object.assign(w.state, { fb_rtick: tick, fb_rtrecv: w.now, fb_reset_tick: reset,
      fb_rpx: pos[0], fb_rpy: pos[1], fb_rpz: pos[2],
      fb_rvx: vel[0], fb_rvy: vel[1], fb_rvz: vel[2],
      fb_rsx: spin[0], fb_rsy: spin[1], fb_rsz: spin[2] })
    w.invoke(0)
  }
  return w
}

const results = []
function scenario(name, body) {
  const w = world(), metrics = body(w) ?? {}
  results.push({ name, ...metrics, commands: w.commands.length, timerStarts: w.starts.length,
    teleports: w.teleports.length, maxExec: w.maxExec, maxDataReads: w.maxDataReads })
}
scenario('constant velocity has no controller chase lag', w => {
  let maxError = 0
  w.packet(1, [0, 0.25, 0], [3, 0, 0])
  for (let i = 1; i <= 40; i++) {
    w.advance(1 + i * 0.18)
    w.packet(i + 1, [3 * i * 0.18, 0.25, 0], [3, 0, 0])
    maxError = Math.max(maxError, Math.abs(w.pos[0] - 3 * i * 0.18))
  }
  assert(maxError < 1e-4)
  return { maxPositionError: maxError, remainingSourceNetworkAgeModelled: false }
})
scenario('new direction drives in the packet call', w => {
  w.packet(1, [0, 0.25, 0], [6, 0, 0]); w.advance(1.18, false)
  const before = w.commands.length
  w.packet(2, [1.08, 0.25, 0], [-6, 0, 0])
  assert.equal(w.commands.length, before + 1); near(w.commands.at(-1).velocity[0], -6)
  w.advance(1.28, false); near(w.pos[0], 0.48)
})
scenario('stop packet converges and sleeps', w => {
  w.packet(1, [0, 0.25, 0], [6, 0, 0]); w.advance(1.15, false)
  w.packet(2, [0.9, 0.25, 0], [0, 0, 0]); nearVec(w.commands.at(-1).velocity, [0, 0, 0])
  assert.equal(w.state.fb_render_active, 0)
  const count = w.commands.length
  w.advance(2); assert.equal(w.commands.length, count); near(w.pos[0], 0.9)
})
scenario('dropout freezes target, removes spin and eventually sleeps', w => {
  w.packet(1, [0, 0.25, 0], [6, 0, 0], [0, 5, 0])
  w.advance(3)
  assert.equal(w.state.fb_render_active, 0, 'stale stream must sleep')
  assert.equal(w.nextTimer, null, 'stale stream must stop scheduling')
  assert(Math.abs(w.pos[0] - 2.7) < 0.25, 'stale target fixed at .45s')
  assert(w.spins.filter(s => s.time > 1.45).every(s => s.angle === 0), 'stale spin is zero')
  const frozen = [...w.pos], count = w.commands.length
  w.advance(5); nearVec(w.pos, frozen); assert.equal(w.commands.length, count)
  return { frozenTarget: [2.7, 0.25, 0], settledPosition: w.pos }
})
scenario('dropout segment endpoints never overrun the frozen prediction', w => {
  w.packet(1, [0, 0.25, 0], [6, 0, 0])
  let maxExcess = 0
  for (let i = 1; i <= 300; i++) {
    w.advance(1 + i * 0.01)
    maxExcess = Math.max(maxExcess, w.pos[0] - 2.7)
  }
  assert(maxExcess < 1e-5, 'last fresh segment crossed the frozen prediction')
  near(w.pos[0], 2.7, 0.02)
  assert.equal(w.state.fb_render_active, 0)
  return { frozenTargetX: 2.7, maximumExcessBeyondTarget: maxExcess }
})
for (const initialX of [-2, 4, 100]) {
  scenario(`dropout with initial position error ${initialX} stays within convergence bound`, w => {
    w.pos[0] = initialX
    w.packet(1, [0, 0.25, 0], [6, 0, 0])
    let maxExcess = Math.max(0, initialX - 2.7)
    const allowedExcess = maxExcess
    for (let i = 1; i <= 600; i++) {
      w.advance(1 + i * 0.01)
      maxExcess = Math.max(maxExcess, w.pos[0] - 2.7)
      assert(w.pos[0] <= 2.7 + allowedExcess + 1e-5, 'increased initial overrun')
      assert(w.pos[0] >= Math.min(initialX, 0) - 1e-5, 'reversed past initial lower bound')
    }
    near(w.pos[0], 2.7, 0.02)
    assert.equal(w.state.fb_render_active, 0)
    return { initialX, allowedExcess, maximumExcessBeyondTarget: maxExcess, settledX: w.pos[0] }
  })
}
scenario('reset is idempotent across both entry points', w => {
  w.packet(1, [10, 0.25, 4], [0, 0, 0], [0, 0, 0], 1)
  nearVec(w.pos, [10, 0.25, 4]); assert.equal(w.teleports.length, 1)
  const stamp = w.state.fb_lr_time
  w.invoke(1); w.invoke(0); assert.equal(w.teleports.length, 1)
  near(w.state.fb_lr_time, stamp)
  w.advance(1.06, false); w.packet(2, [10, 0.25, 4], [0, 0, 0], [0, 0, 0], 1)
  assert.equal(w.teleports.length, 1)
  w.advance(1.12, false); w.packet(3, [12, 0.25, 4], [0, 0, 0], [0, 0, 0], 3)
  assert.equal(w.teleports.length, 2)
})
scenario('an unconsumed same-tick reset bypasses near-frame deduplication', w => {
  w.packet(1, [0, 0.25, 0], [0, 0, 0])
  w.state.fb_rpx = 10
  w.state.fb_reset_tick = 1
  w.invoke(0)
  assert.equal(w.teleports.length, 1)
  near(w.pos[0], 10)
  assert.equal(w.state.fb_lr_reset, 1)
  w.invoke(0); w.invoke(1)
  assert.equal(w.teleports.length, 1)
})
scenario('packet then same-frame timer deduplicates and renews', w => {
  w.packet(1, [0, 0.25, 0], [3, 0, 0]); w.advance(1.18, false)
  w.packet(2, [0.54, 0.25, 0], [3, 0, 0])
  const count = w.commands.length, stamp = w.state.fb_lr_time, starts = w.starts.length
  w.timer(); assert.equal(w.commands.length, count); near(w.state.fb_lr_time, stamp)
  assert.equal(w.starts.length, starts + 1); near(w.nextTimer, 1.36)
})
scenario('timer then new packet consumes new source immediately', w => {
  w.packet(1, [0, 0.25, 0], [3, 0, 0]); w.advance(1.18)
  const count = w.commands.length
  w.packet(2, [0.54, 0.25, 0], [-3, 0, 0])
  assert.equal(w.commands.length, count + 1); near(w.commands.at(-1).velocity[0], -3)
  assert.equal(w.state.fb_lr_tick, 2)
})
scenario('same source after duplicate window still supplies fallback', w => {
  w.packet(1, [0, 0.25, 0], [3, 0, 0])
  w.advance(1.02, false); const stamp = w.state.fb_lr_time, count = w.commands.length
  w.invoke(0); assert.equal(w.commands.length, count); near(w.state.fb_lr_time, stamp)
  w.advance(1.18, false); w.timer(); assert.equal(w.commands.length, count + 1)
})
scenario('sleep ignores expired timer and fresh motion wakes once', w => {
  w.packet(1, [0, 0.25, 0], [0, 0, 0]); assert.equal(w.state.fb_render_active, 0)
  const count = w.commands.length, stamp = w.state.fb_lr_time
  w.advance(1.18, false); w.timer(); assert.equal(w.commands.length, count)
  near(w.state.fb_lr_time, stamp); assert.equal(w.starts.length, 0)
  w.packet(2, [0, 0.25, 0], [3, 0, 0]); assert.equal(w.state.fb_render_active, 1)
  assert.equal(w.starts.length, 1)
  w.advance(1.24, false); w.packet(3, [0.18, 0.25, 0], [3, 0, 0])
  assert.equal(w.starts.length, 1, 'packet must not starve active timer')
})
scenario('old source tick cannot drive or rewrite consumed clock', w => {
  w.packet(10, [0, 0.25, 0], [3, 0, 0]); w.advance(1.1, false)
  const count = w.commands.length, stamp = w.state.fb_lr_time
  w.packet(9, [90, 0.25, 0], [-30, 0, 0])
  assert.equal(w.commands.length, count); near(w.state.fb_lr_time, stamp)
  assert.equal(w.state.fb_lr_tick, 10)
})
scenario('one cap snapshot scales all velocity components', w => {
  w.packet(1, [100, 20, -80], [30, 40, -20])
  const cmd = w.commands.at(-1).velocity
  near(norm(cmd), 45, 1e-4)
  const raw = plus([30, 40, -20], scale(minus([100, 20, -80], [0, 0.25, 0]), 1 / 0.22))
  nearVec(cmd, scale(raw, 45 / norm(raw)), 1e-4)
  return { commandSpeed: norm(cmd) }
})
scenario('ground clamp also removes downward feed-forward', w => {
  w.packet(1, [0, 0.25, 0], [3, -10, 0]); nearVec(w.commands.at(-1).velocity, [3, 0, 0])
  w.advance(1.18); assert(w.pos[1] >= 0.25)
})
scenario('airborne display cannot cross ground while mirror has landed', w => {
  w.pos = [0, 1.25, 0]
  w.packet(1, [0, 0.25, 0], [0, -10, 0])
  const command = w.commands.at(-1)
  near(command.velocity[1], -1 / command.duration, 1e-5)
  w.advance(1.18, false); assert(w.pos[1] >= 0.25, 'crossed ground before fallback')
  w.advance(1 + command.duration, false)
  near(w.pos[1], 0.25, 1e-5)
  return { commandY: command.velocity[1], segmentEndpointY: w.pos[1] }
})
scenario('rotation retains a unit local axis and shared duration', w => {
  w.rotation = [20, 35, -10]
  w.packet(1, [0, 0.25, 0], [3, 0, 0], [1, 3, 4])
  near(norm(w.spins.at(-1).axis), 1, 1e-5)
  near(w.spins.at(-1).angle, Math.sqrt(26) * 180 / Math.PI, 1e-3)
  near(w.spins.at(-1).duration, w.commands.at(-1).duration)
})
scenario('future receive time clamps age to zero', w => {
  w.packet(1, [0, 0.25, 0], [3, 0, 0]); w.state.fb_rtrecv = 2
  w.advance(1.06, false); w.invoke(0)
  near(w.commands.at(-1).velocity[0], 3 - 0.18 / 0.22, 1e-4)
})
scenario('invalid segment duration uses .22 fallback', w => {
  w.state.fb_rdur = 0; w.packet(1, [1, 0.25, 0], [0, 0, 0])
  near(w.commands.at(-1).duration, 0.22); near(w.commands.at(-1).velocity[0], 1 / 0.22, 1e-4)
})
scenario('short configured durations cannot undercut fallback coverage', w => {
  const rejectedDurations = [0.041, 0.05, 0.1, 0.18, 0.219]
  for (const [i, duration] of rejectedDurations.entries()) {
    w.state.fb_rdur = duration
    w.packet(i + 1, [...w.pos], [3, 0, 0])
    const command = w.commands.at(-1)
    near(command.duration, 0.22, 1e-6)
    const startX = w.pos[0]
    w.advance(w.now + 0.21, false)
    near(w.pos[0] - startX, 0.63, 1e-5)
  }
  return { rejectedDurations, effectiveDuration: w.commands.at(-1).duration }
})

const result = { status: 'PASS', path,
  sha256: createHash('sha256').update(readFileSync(path)).digest('hex'),
  proof: 'decoded candidate composites executed in offline device model',
  gameBehaviourVerified: false, networkOrScreenLatencyMeasured: false,
  graphs: Object.fromEntries([...reports].map(([name, r]) => [name, r.graph.node_count])),
  scenarios: results.length, results }
if (process.argv[3]) writeFileSync(resolve(process.argv[3]), JSON.stringify(result, null, 2) + '\n')
console.log(JSON.stringify(result, null, 2))
