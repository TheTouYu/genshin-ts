// @status: active (2026-11-26, evaluates the compiled force-panel graph; never writes a map)
// Usage: node scripts/py.mjs .../gia_log.py ... (capture evidence separately)
// node --import tsx tools/parse-gil-node-graph.ts <force.gia|candidate.gil> --graph 1073741835 --json > <graph.json>
// node examples/football/scripts/verify-force-kit-graph.mjs <graph.json> [expected-ball-guid]
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const parsed = JSON.parse(readFileSync(process.argv[2], 'utf8').replace(/^\uFEFF/, ''))
const nodes = new Map(parsed.graph.nodes.map((n) => [n.index, n]))
const listener = [...nodes.values()].find((n) => n.api === '复合:监听信号')
assert.ok(listener, 'signal listener must be present')
assert.ok(parsed.graph.node_count <= 2000, 'graph exceeds the production node budget')

function literal(v) {
  if (v == null) return 0
  if (typeof v !== 'object') return v
  if (Array.isArray(v)) return v.map(literal)
  if ('value' in v) return literal(v.value)
  if ('id' in v) return v.id
  if ('enum' in v) return v.enum
  if ('array' in v) return v.array.map(literal)
  if (v.empty && v.type === 'Entity') return 0
  throw new Error(`Unsupported literal: ${JSON.stringify(v)}`)
}

// Numeric simulation alone could pass while every read still targets the retired ball.
// Follow the actual entity wire for all ball inputs, then optionally lock it to the asset manifest.
const ballSources = ['fb_rpx', 'fb_rpz', 'fb_dt'].flatMap((name) => {
  const reads = [...nodes.values()].filter((n) => n.api === 'Get Custom Variable' &&
    literal(n.inputs.find((p) => p.index === 1)?.value) === name)
  assert.ok(reads.length >= 1, `expected ball reads for ${name}`)
  return reads.map(read => {
  const entityPin = read.inputs.find((p) => p.index === 0)
  assert.equal(entityPin?.sources?.length, 1, `${name} must have one entity source`)
  const query = nodes.get(entityPin.sources[0].node)
  assert.equal(query?.api, 'Query Entity by GUID', `${name} must read the selected ball`)
  const guidPin = query.inputs.find((p) => p.index === 0)
  assert.equal(guidPin?.sources?.length ?? 0, 0, `${name} ball GUID must be a fixed asset reference`)
  return { name, guid: literal(guidPin.value) }
  })
})
const ballGuid = ballSources[0].guid
assert.ok(Number.isSafeInteger(ballGuid) && ballGuid > 0, 'ball GUID must be a positive integer')
for (const source of ballSources) assert.equal(source.guid, ballGuid, `${source.name} reads a different ball`)
if (process.argv[3] !== undefined) {
  const expectedBallGuid = Number(process.argv[3])
  assert.ok(Number.isSafeInteger(expectedBallGuid) && expectedBallGuid > 0, 'expected ball GUID must be a positive integer')
  assert.equal(ballGuid, expectedBallGuid, 'force graph reads the wrong ball asset')
}

function run(key, overrides = {}, state = 1, characterPresent = true) {
  const vars = {
    fb_rpx: 0, fb_rpz: 2, fbvx: 0, fbvz: 0,
    fb_kx: 1, fb_ky: 0, fb_kz: 0, fb_ks: 1, fb_kstep: 1,
    fb_dt: 0.13330000638961792, fb_g: 4, fb_f_seq: 0,
    ...overrides
  }
  const locals = new Map()
  const graphVars = new Map()
  const players = { 1: {...vars}, 2: {...vars} }
  players[state] = vars
  const otherBefore = {...players[state === 1 ? 2 : 1]}
  const writes = []
  let executed = 0
  const input = (n, index) => {
    const p = n.inputs.find((p) => p.index === index)
    assert.ok(p, `${n.api} n${n.index} missing input ${index}`)
    assert.ok((p.sources?.length ?? 0) <= 1, 'unexpected multiple data sources')
    return p.sources?.length ? evaluate(nodes.get(p.sources[0].node), p.sources[0].pin.index) : literal(p.value)
  }
  function evaluate(n, out = 0) {
    const a = (i) => input(n, i)
    switch (n.api) {
      case '复合:监听信号': return out === 3 ? key : state
      case 'Query Entity by GUID': assert(a(0) > 0, 'GUID=0 is not an empty entity'); return a(0)
      case 'Get Player GUID by Player ID': return a(0)
      case 'Get Node Graph Variable': return graphVars.get(a(0)) ?? 0
      case 'Get Custom Variable': return (a(0) === ballGuid ? vars : a(0)===1082130445?{fb_player1_e:1,fb_player2_e:2}:players[a(0)] ?? {})[a(1)] ?? 0
      case 'Query If Entity Is on the Field': return a(0)===1||a(0)===2
      case 'Get All Character Entities of Specified Player': return characterPresent ? [a(0) + 100] : []
      case 'Get List Length': return a(0).length
      case 'Get Corresponding Value From List': { const list=a(0), i=a(1); assert(i < list.length, 'unguarded character lookup'); return list[i] }
      case 'Get Entity Location and Rotation': return [overrides.playerX ?? 0, 0, overrides.playerZ ?? 0]
      case 'Split 3D Vector': return a(0)[out]
      case 'Get Local Variable': return out === 0 ? n.index : (locals.get(n.index) ?? a(0))
      case 'Create 3D Vector': return [a(0), a(1), a(2)]
      case '3D Vector Modulo Operation': return Math.hypot(...a(0))
      case 'Addition': return a(0) + a(1)
      case 'Subtraction': return a(0) - a(1)
      case 'Multiplication': return a(0) * a(1)
      case 'Division': return a(0) / a(1)
      case 'Less Than': return a(0) < a(1)
      case 'Greater Than': return a(0) > a(1)
      case 'Equal': return a(0) === a(1)
      case 'Logical AND Operation': return Boolean(a(0) && a(1))
      default: throw new Error(`Unsupported data node ${n.api} n${n.index}`)
    }
  }
  function execute(n) {
    assert.ok(++executed < 500, 'execution did not terminate')
    let branch = 0
    if (n.api === 'Double Branch') branch = input(n, 0) ? 0 : 1
    else if (n.api === 'Multiple Branches') {
      const cases = input(n, 1)
      branch = cases.indexOf(input(n, 0)) + 1
      // The read tool truncates long display arrays. All tested keys precede the truncation.
    } else if (n.api === 'Set Local Variable') locals.set(input(n, 0), input(n, 1))
    else if (n.api === 'Set Node Graph Variable') graphVars.set(input(n, 0), input(n, 1))
    else if (n.api === 'Set Custom Variable') {
      const target = input(n, 0)
      assert.equal(target, state, 'write must target the sending player')
      const name = input(n, 1)
      const value = input(n, 2)
      vars[name] = value
      writes.push({ name, value })
    } else assert.equal(n.index, listener.index, `unexpected execution node ${n.api}`)
    const flow = n.pins.find((p) => p.kind === 'OutFlow' && p.index === branch)
    for (const connection of flow?.connections ?? []) execute(nodes.get(connection.id))
  }
  execute(listener)
  assert.deepEqual(players[state === 1 ? 2 : 1], otherBefore, 'other player parameters must stay isolated')
  return { vars, writes, executed }
}

const near = (actual, expected, label) => assert.ok(
  Math.abs(actual - expected) < 0.0001,
  `${label}: expected ${expected}, got ${actual}`
)
const results = []
for (const rawDt of [0.13330000638961792, 1 / 15, 0, -0.1, 0.02, 0.2, 0.3].map(Math.fround)) {
  const dt = rawDt > Math.fround(0.02) && rawDt < Math.fround(0.2) ? rawDt : Math.fround(1 / 15)
  for (const state of [1, 2]) {
    const { vars, writes } = run(7, {
      fb_dt: rawDt, fb_kx: 1, fb_ky: 0.25, fb_kz: 0.7, fb_ks: 1.4
    }, state)
    // Along +Z, panel +side is -X. Measure the compiled graph's acceleration integral.
    near(vars.fb_fx * 3 * dt, -9.8, 'side delta-v')
    near(vars.fb_fy * 3 * dt, 1.75, 'net vertical delta-v; shared kernel handles gravity once')
    near(vars.fb_fz * 3 * dt, 14, 'forward delta-v')
    assert.equal(vars.fb_f_seq, 1, 'one input must create one pulse')
    assert.deepEqual(writes.map((w) => w.name), ['fb_fx', 'fb_fy', 'fb_fz', 'fb_f_seq'])
    results.push({ rawDt, state, fx: vars.fb_fx, fy: vars.fb_fy, fz: vars.fb_fz })
  }
}
assert.equal(run(7, { fb_rpz: 0 }).writes.length, 0, 'coincident player/ball must not divide by zero')
assert.equal(run(7, {}, 2, false).writes.length, 0, 'no character must not index an empty list')
const rotated = run(7, {fb_rpx: 2, fb_rpz: 2, playerX: 2, playerZ: 0}, 2)
near(rotated.vars.fb_fx, 0, 'player-relative direction, not world origin')
assert.equal(run(32, { fb_kx: 99.8 }).vars.fb_kx, 100, 'axis clamp')
near(run(37, { fb_ks: 0.2 }).vars.fb_ks, 0.1, 'scale clamp')
assert.equal(run(39, { fb_kstep: 2 }).vars.fb_kstep, 0, 'step wrap')
assert.equal(run(39, { fb_kstep: 1 }).vars.fb_kstep, 2, 'step advance')
const reset = run(9, { fb_kx: -8, fb_ky: 7, fb_kz: 4, fb_ks: 8, fb_kstep: 0 })
assert.deepEqual(
  ['fb_kx', 'fb_ky', 'fb_kz', 'fb_ks', 'fb_kstep'].map((name) => reset.vars[name]),
  [1, 0, 0, 1, 1]
)
console.log(JSON.stringify({ status: 'PASS', graph: parsed.graph.id, nodes: parsed.graph.node_count, ballGuid,
  numericCases: results.length, behaviorCases: 6, results }, null, 2))
