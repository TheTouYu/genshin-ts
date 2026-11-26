// @status: active (2026-11-26; checks compiled/read-back rescue control and data flow, never writes a map)
// node --import tsx tools/parse-gil-node-graph.ts <loop.gia|candidate.gil> --graph 1082130436 --json > <graph.json>
// node examples/football/scripts/verify-carrier-follow-graph.mjs <graph.json> [before-graph.json] [expected-state-ball-guid]
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const read = (path) => JSON.parse(readFileSync(path, 'utf8').replace(/^\uFEFF/, ''))
const { graph } = read(process.argv[2])
assert.equal(graph.type, 20008)
assert.ok(graph.node_count <= 2000, 'production node budget')
const nodes = new Map(graph.nodes.map((n) => [n.index, n]))
const pin = (n, i) => {
  const p = n.inputs.find((p) => p.index === i)
  assert.ok(p, `${n.api} ${n.index} input ${i}`)
  assert.ok((p.sources?.length ?? 0) <= 1, 'ambiguous data fan-in')
  return p
}
const source = (n, i) => {
  const p = pin(n, i)
  assert.equal(p.sources?.length, 1, `${n.api} ${n.index} input ${i} must be connected`)
  return nodes.get(p.sources[0].node)
}
function literal(v) {
  if (v == null) return 0
  if (typeof v !== 'object') return v
  if ('value' in v) return literal(v.value)
  if ('enum' in v) return v.enum
  if ('id' in v) return v.id
  return v
}
const value = (n, i) => literal(pin(n, i).value)
const flow = (n, port = 0) => n.pins.filter((p) => p.kind === 'OutFlow' && p.index === port)
  .flatMap((p) => p.connections ?? []).map((c) => nodes.get(c.id))
const predecessors = (target) => graph.nodes.flatMap((n) => n.pins
  .filter((p) => p.kind === 'OutFlow').flatMap((p) => (p.connections ?? [])
    .filter((c) => c.id === target.index).map(() => n)))
const onlyPred = (n) => {
  const p = predecessors(n)
  assert.equal(p.length, 1, `${n.api} ${n.index} must have one execution predecessor`)
  return p[0]
}
const expectApi = (n, api) => { assert.equal(n.api, api); return n }

// The visible ball may be replaced while physics parameters remain on the state container.
// Resolve the actual local-variable wire instead of inferring its target from source code.
const parameterBallSources = ['fb_dt', 'fb_g'].map((name) => {
  const reads = graph.nodes.filter((n) => n.api === '获取自定义变量' && value(n, 1) === name)
  assert.equal(reads.length, 1, `one ${name} parameter read`)
  let entity = source(reads[0], 0)
  if (entity.api === '获取局部变量') {
    const setters = graph.nodes.filter((n) => n.api === '设置局部变量' && value(n, 0) === value(entity, 0))
    assert.equal(setters.length, 1, `${name} entity handle has one assignment`)
    entity = source(setters[0], 1)
  }
  expectApi(entity, '以GUID查询实体')
  assert.equal(pin(entity, 0).sources?.length ?? 0, 0, `${name} state GUID is a fixed asset reference`)
  return { name, guid: value(entity, 0) }
})
const stateBallGuid = parameterBallSources[0].guid
assert.ok(Number.isSafeInteger(stateBallGuid) && stateBallGuid > 0, 'state ball GUID must be a positive integer')
for (const parameter of parameterBallSources) assert.equal(parameter.guid, stateBallGuid, `${parameter.name} reads a different state container`)
if (process.argv[4] !== undefined) {
  const expectedStateBallGuid = Number(process.argv[4])
  assert.ok(Number.isSafeInteger(expectedStateBallGuid) && expectedStateBallGuid > 0, 'expected state ball GUID must be a positive integer')
  assert.equal(stateBallGuid, expectedStateBallGuid, 'loop reads the wrong physics state container')
}

const teleports = graph.nodes.filter((n) => n.api === '复杂造物瞬移')
assert.equal(teleports.length, 1, 'one rescue action')
const teleport = teleports[0]
const distanceGate = expectApi(onlyPred(teleport), '双分支')
const snapshotSet = expectApi(onlyPred(distanceGate), '设置局部变量')
const rescueGate = expectApi(onlyPred(snapshotSet), '双分支')
const distanceTest = expectApi(source(distanceGate, 0), '是否大于')
assert.equal(value(distanceTest, 2), 2, '2m is a tunable rescue threshold')
const sourceTest = expectApi(source(rescueGate, 0), '是否相等')
assert.equal(value(sourceTest, 2), 1, 'only current character location may rescue')
const sourceFlag = expectApi(source(sourceTest, 1), '获取局部变量')
const sourceFlagName = value(sourceFlag, 0)
const flagsOfOne = graph.nodes.filter((n) => n.api === '设置局部变量'
  && value(n, 0) === sourceFlagName && !pin(n, 1).sources?.length && value(n, 1) === 1)
assert.equal(flagsOfOne.length, 1, 'one authoritative character-position source')
const flagSet = flagsOfOne[0]
const playerZSet = expectApi(onlyPred(flagSet), '设置局部变量')
const playerXSet = expectApi(onlyPred(playerZSet), '设置局部变量')
const characterGate = expectApi(onlyPred(playerXSet), '双分支')
const charPresent = expectApi(source(characterGate, 0), '查询实体是否在场')
const charHandle = expectApi(source(charPresent, 0), '获取自定义变量')
assert.equal(value(charHandle, 1), 'fbc_e')
assert.equal(flow(characterGate, 0)[0].index, playerXSet.index)
const playerSplit = expectApi(source(playerXSet, 1), '拆分三维向量')
const playerLocation = expectApi(source(playerSplit, 0), '获取实体位置')
assert.equal(source(playerLocation, 0).index, charHandle.index)
assert.equal(source(playerZSet, 1).index, playerSplit.index)
assert.equal(pin(playerXSet, 1).sources[0].pin.index, 0)
assert.equal(pin(playerZSet, 1).sources[0].pin.index, 2)

const target = expectApi(source(teleport, 0), '创建三维向量')
const targetX = expectApi(source(target, 0), '加法运算')
assert.ok(Math.abs(value(targetX, 2) - 0.8) < 0.000001)
assert.equal(value(source(targetX, 1), 0), value(playerXSet, 0))
assert.equal(value(source(target, 2), 0), value(playerZSet, 0))
const carrierSplit = expectApi(source(target, 1), '拆分三维向量')
assert.equal(pin(target, 1).sources[0].pin.index, 1, 'preserve current height')
const carrierSnapshot = expectApi(source(carrierSplit, 0), '获取局部变量')
assert.equal(value(carrierSnapshot, 0), value(snapshotSet, 0))
const carrierLocation = expectApi(source(snapshotSet, 1), '获取实体位置')
expectApi(source(carrierLocation, 0), '获取自身实体')
const rotation = expectApi(source(teleport, 1), '获取实体旋转')
expectApi(source(rotation, 0), '获取自身实体')
assert.equal(flow(teleport).length, 0, 'rescue must end the tick')

const stateSends = graph.nodes.filter((n) => n.api === '复合:向服务器节点图发送信号')
const bSend = stateSends.find((n) => value(n, 0) === 'B')
const gSend = stateSends.find((n) => value(n, 0) === 'G')
assert.ok(bSend && gSend, 'both existing state channels retained')
assert.deepEqual(flow(bSend).map((n) => n.index), [rescueGate.index], 'send B before rescue')
const bGate = expectApi(onlyPred(bSend), '双分支')
assert.deepEqual(flow(bGate, 1).map((n) => n.index), [rescueGate.index], 'rest skip still reaches rescue')
const gGate = expectApi(onlyPred(gSend), '双分支')
assert.deepEqual(flow(gSend).map((n) => n.index), [bGate.index], 'G then B then rescue')
assert.deepEqual(flow(gGate, 1).map((n) => n.index), [bGate.index])

// Execute the decoded tail with materialized position/source values as its boundary. The physics
// kernel is intentionally outside this check; warmup/idle send decisions are covered on both exits.
function run({ player, carrier, sourceFlagValue = 1, sendB = false, sendG = false }) {
  const locals = new Map([[sourceFlagName, sourceFlagValue],
    [value(playerXSet, 0), player[0]], [value(playerZSet, 0), player[2]]])
  const rotationValue = [17, 43, -9]
  const events = []
  let executed = 0
  const input = (n, i) => {
    const p = pin(n, i)
    return p.sources?.length ? evaluate(nodes.get(p.sources[0].node), p.sources[0].pin.index) : literal(p.value)
  }
  function evaluate(n, out = 0) {
    const a = (i) => input(n, i)
    switch (n.api) {
      case '获取局部变量': return locals.get(a(0)) ?? 0
      case '获取自身实体': return 'self'
      case '获取实体位置': assert.equal(a(0), 'self'); return carrier
      case '获取实体旋转': assert.equal(a(0), 'self'); return rotationValue
      case '创建三维向量': return [a(0), a(1), a(2)]
      case '拆分三维向量': return a(0)[out]
      case '三维向量模运算': return Math.hypot(...a(0))
      case '加法运算': return a(1) + a(2)
      case '减法运算': return a(1) - a(2)
      case '是否相等': return a(1) === a(2)
      case '是否大于': return a(1) > a(2)
      default: throw new Error(`unexpected rescue data node ${n.api} ${n.index}`)
    }
  }
  function execute(n) {
    assert.ok(++executed < 20, 'rescue tail must terminate')
    let branch = 0
    if (n.api === '双分支') branch = (n.index === bGate.index ? sendB
      : n.index === gGate.index ? sendG : input(n, 0)) ? 0 : 1
    else if (n.api === '设置局部变量') locals.set(input(n, 0), input(n, 1))
    else if (n.api === '复合:向服务器节点图发送信号') events.push({ kind: value(n, 0) })
    else if (n.api === '复杂造物瞬移') events.push({ kind: 'teleport', position: input(n, 0), rotation: input(n, 1) })
    else throw new Error(`unexpected rescue exec ${n.api}`)
    for (const next of flow(n, branch)) execute(next)
  }
  execute(gGate)
  return events
}
let cases = 0
for (const sendB of [false, true]) for (const sendG of [false, true]) {
  for (const [player, carrier, sourceFlagValue, expected] of [
    [[0, 9, 0], [0, -3.25, 0], 1, false],
    [[0, 9, 0], [2, -3.25, 0], 1, false],
    [[0, 9, 0], [2.0001, -3.25, 0], 1, true],
    [[0, 0, 0], [-3, 8, 0], 1, true],
    [[12, 0, -8], [12, 3.5, -11], 1, true],
    [[12, 0, -8], [8, -4, -8], 0, false],
    [[12, 0, -8], [8, -4, -8], 2, false]
  ]) {
    const events = run({ player, carrier, sourceFlagValue, sendB, sendG })
    const rescue = events.find((e) => e.kind === 'teleport')
    assert.equal(Boolean(rescue), expected)
    assert.deepEqual(events.map((e) => e.kind), [
      ...(sendG ? ['G'] : []), ...(sendB ? ['B'] : []), ...(expected ? ['teleport'] : [])
    ])
    if (rescue) {
      assert.ok(Math.abs(rescue.position[0] - player[0] - 0.8) < 0.000001)
      assert.equal(rescue.position[1], carrier[1])
      assert.equal(rescue.position[2], player[2])
      assert.deepEqual(rescue.rotation, [17, 43, -9])
    }
    cases++
  }
}
const skillIds = (g) => [...new Set(g.nodes.filter((n) => ['设置技能变量', '查询技能变量对应值'].includes(n.api))
  .map((n) => literal(n.inputs.find((p) => p.index === 0).value)))].sort((a, b) => a - b)
if (process.argv[3]) assert.deepEqual(skillIds(graph), skillIds(read(process.argv[3]).graph), 'no new skill slots')
console.log(JSON.stringify({ status: 'PASS', graph: graph.id, nodes: graph.node_count,
  stateBallGuid,
  rescueCases: cases, preservedSkillSlots: process.argv[3] ? skillIds(graph).length : 'baseline not supplied',
  proof: 'compiled/read-back structure; gameplay cadence and interruption remain unverified' }, null, 2))
