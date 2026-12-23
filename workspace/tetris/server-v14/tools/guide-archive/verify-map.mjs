// Read only. Run against a prepared map and the *same build* that was injected into it.
// node --import tsx server-v14/tools/guide-archive/verify-map.mjs <save.gil> <temp.gil> <guide-build>

import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

import { readStructDefs } from '../../../../../dist/src/cli/gil_structs.js'
import { readFieldBytes, readFieldMessages } from '../../../../../dist/src/injector/binary.js'
import { loadGiaProto } from '../../../../../dist/src/injector/proto.js'
import { fields, prefix } from '../../src/shared/fields.ts'

const repo = fileURLToPath(new URL('../../../../../', import.meta.url))
const build = resolve(process.argv[4])
const gil = resolve(process.argv[2])
assert(readFileSync(gil).equals(readFileSync(process.argv[3])), 'Save and Temp differ')
runArchiveChecks()
function runArchiveChecks() {
  const bytes = readFileSync(gil)
  const structs = readStructDefs(bytes).filter((s) => s.name === 'guide' && s.archived)
  assert.equal(structs.length, 1)
  const id = structs[0].id
  assert.deepEqual(
    structs[0].members.map((m) => [m.name, m.typeCode]),
    ['flags', 'found', 'read', 'order'].map((k) => [k, 3])
  )
  const proto = loadGiaProto()
  const section = readFieldBytes(bytes.subarray(20, -4), 10)
  const graph = readFieldMessages(section, 1)
    .map((w) => proto.nodeGraphMessage.decode(readFieldBytes(w, 1)))
    .find((g) => Number(g.id.id) === 1073741826)
  const [ir] = JSON.parse(readFileSync(resolve(build, 'run.json'), 'utf8'))
  const special = graph.nodes.filter((n) =>
    n.usingStruct?.some((x) => Number(x.structId?.structId) === id)
  )
  const signature = special.map((n) => Number(n.genericId.nodeId)).sort((a, b) => a - b)
  assert.deepEqual(
    signature,
    ir.nodes.length >= 397
      ? [22, 22, 50, 50, 128, 128, 142, 169, 169]
      : [22, 50, 50, 128, 128, 169]
  )
  const pin = (n, k, i) => n.pins.find((p) => p.i1.kind === k && Number(p.i1.index ?? 0) === i)
  for (const n of special) {
    const kind = Number(n.genericId.nodeId)
    const variable = kind === 22 || kind === 50
    assert.equal(
      n.concreteId ?? null,
      null,
      'generic concreteId cannot override a struct specialization'
    )
    assert.equal(Number(n.usingStruct[0].typeXxx), variable ? 175 : 10)
    const slots = {
      22: [[3, 2, 26]],
      50: [[4, 0, 26]],
      169: [
        [3, 1, 25],
        [4, 0, 26]
      ],
      142: [[3, 0, 26]],
      128: [
        [3, 0, 26],
        [4, 0, 25]
      ]
    }[kind]
    for (const [k, i, type] of slots) {
      const p = pin(n, k, i)
      assert.equal(p.type, type)
      if (k === 3) assert.equal(p.connects.length, 1)
      const val = p.value.bConcreteValue
      assert.equal(val.indexOfConcrete, variable ? 22 : 10)
      const server = val.value.itemType.type_server
      assert.equal(Number(server.item.structId), id)
      const { type: name, kind: element } = server.toJSON()
      assert.equal(name, type === 26 ? 'StructList' : 'Struct')
      assert.equal(element, 'Struct')
      const wrapper = val.structs.inner.wrapper
      // On editor save only ArrayBase loses its redundant item. The typed
      // list and node specialization still identify the exact guide struct.
      const expected = { class: type === 26 ? 'ArrayBase' : 'StructBase' }
      if (type !== 26 || wrapper.item != null) expected.item = { structId: String(id) }
      assert.deepEqual(wrapper.toJSON(), expected)
    }
    if (variable) assert.equal(pin(n, 3, 1).value.bString.val, '1_chip_1')
    if (kind === 169) assert.equal(Number(pin(n, 3, 0).value.bInt.val), 1)
  }
  for (const [kind, count] of [
    ['assemble', ir.nodes.length >= 397 ? 2 : 1],
    ['split', 2]
  ]) {
    const def = ir.compositeDefs.find((d) => d.kind === kind && d.structId === id)
    assert(def)
    const cmp = proto.root.lookupType('CompositeDef')
    const matching = readFieldMessages(section, 2)
      .map((w) => cmp.decode(readFieldBytes(w, 1)))
      .filter((d) => Number(d.id?.genericId?.id) === def.id)
    assert.equal(matching.length, 1)
    assert.equal(Number(matching[0].type[kind].id), id)
    assert.equal(graph.nodes.filter((n) => Number(n.genericId.nodeId) === def.id).length, count)
  }
  console.log('Guide archive: specialized native nodes, splits, assembles, 1_chip_1')
}
const run = (...args) =>
  execFileSync(process.execPath, args, {
    cwd: repo,
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
    env: { ...process.env, TSX_TSCONFIG_PATH: resolve(repo, 'tsconfig.tsx.json') }
  })
const tool = (name, ...args) => JSON.parse(run('--import', 'tsx', `tools/${name}.ts`, ...args))
const cli = (...args) => run('dist/src/cli/gsts.js', ...args, '--gil', gil)
const mounts = cli('assets:mounts', 'list').match(
  /^target=1094713345 kind=entity graphs=([\d,]+)$/m
)
assert.deepEqual(mounts?.[1].split(',').sort(), [
  '1073741825',
  '1073741826',
  '1073741827',
  '1073741828'
])
const vars = JSON.parse(
  cli('assets:level-variables', 'list', '--entity', '1094713345', '--format', 'json')
).variables
const shared = vars.filter((v) => v.name.startsWith(prefix))
assert.equal(shared.length, fields.length)
for (const key of fields)
  assert(
    shared.some((v) => v.name === prefix + key && v.type === 'int' && v.value === 0),
    key
  )
const scan = tool('scan-gil-var-pins', gil, '--json')
assert.deepEqual(scan.violations, [])
console.log('Variable names:', scan.varNodes, 'nodes;', shared.length, 'shared fields')

const key = (e) => [e.from.node, e.from.pin.index, e.to.node, e.to.pin.index].join(':')
function checkEdges(label, expected, edges) {
  const actual = edges.map(key)
  assert.equal(new Set(actual).size, actual.length, 'duplicate ' + label)
  assert.deepEqual(actual.sort(), expected.sort(), label)
  const next = new Map(),
    active = new Set(),
    visited = new Set()
  for (const { from, to } of edges) {
    if (!next.has(from.node)) next.set(from.node, [])
    next.get(from.node).push(to.node)
  }
  function visit(id) {
    assert(!active.has(id), `${label}: cycle at #${id}`)
    if (visited.has(id)) return
    active.add(id)
    for (const child of next.get(id) || []) visit(child)
    active.delete(id)
    visited.add(id)
  }
  for (const id of next.keys()) visit(id)
}
let writes = 0,
  zeros = 0
for (const [file, graphId] of [
  ['graph', 1073741827],
  ['run', 1073741826],
  ['tick', 1073741828]
]) {
  const [ir] = JSON.parse(readFileSync(resolve(build, file + '.json'), 'utf8'))
  const gia = resolve(build, file + '.gia')
  const decoded = tool('decode-gia', '--check-header', '-c', gia).graph
  assert.equal(ir.graph.id, graphId)
  assert.equal(decoded.id.id, graphId)
  assert.equal(decoded.name, ir.graph.name)
  assert.equal(decoded.graph.inner.graph.nodes.length, ir.nodes.length)
  const refs = tool('check-gil-composite-refs', gil, '--incoming', gia, '--json')
  assert.deepEqual(refs.errors, [])
  assert.equal(refs.residueWarn, 0)
  const id = String(graphId)
  assert.match(cli('assets:node-graphs', 'validate', '--graph', id), /validate: OK/)
  // The default 16-item preview truncates pidByBit (19 entries). Compare every item.
  const maxItems = Math.max(
    16,
    ...ir.variables.map((v) => (Array.isArray(v.value) ? v.value.length : 0))
  )
  const g = tool(
    'parse-gil-node-graph',
    gil,
    '--graph',
    id,
    '--max-items',
    String(maxItems),
    '--json'
  ).graph
  assert.equal(g.name, ir.graph.name)
  assert.equal(g.nodes.length, ir.nodes.length)
  assert.equal(g.variables.length, ir.variables.length)
  for (const v of ir.variables) {
    const found = g.variables.find((x) => x.name === v.name)
    assert.equal(found?.type, { int_list: 'IntegerList', guid_list: 'GUIDList', int: 'Integer' }[v.type], v.name)
    const expected = v.type === 'guid_list' ? v.value.map(id => ({ id })) : v.value
    assert.deepEqual(found.value, expected, v.name)
  }
  const flow = [],
    data = []
  const byId = new Map(g.nodes.map((n) => [n.index, n]))
  for (const n of ir.nodes) {
    const actual = byId.get(n.id)
    assert(actual, `missing ${file} #${n.id}`)
    if (n.type === 'get_local_variable')
      assert.equal(actual.inputs[0]?.value?.value, n.args[0].value)
    for (const e of n.next || [])
      flow.push([n.id, e.source_index ?? 0, e.node_id ?? e, 0].join(':'))
    // The signal name selects the composite definition. It is not input zero of the instance.
    const send = n.type === 'send_signal_to_client_script'
    for (const [i, a] of (n.args || []).entries()) {
      const pin =
        i - Number(send || n.type === '__composite_call__') + Number(n.type === 'assembly_list')
      if (a.type === 'conn') data.push([a.value.node_id, a.value.index, n.id, pin].join(':'))
      if (send && a.type === 'int') assert.equal(actual.inputs[pin].value, a.value)
      if (ir.graph.id === 1073741826 && ir.nodes.length > 397 &&
          (n.id > 397 || [353,355,357,359,370,371,372,381,382,383,384].includes(n.id)) && a.type !== 'conn') {
        const input = actual.inputs[pin]
        const label = `profile/music #${n.id} input ${pin}`
        assert(input?.present, label)
        const literal = input.value?.value ?? input.value?.enum ?? input.value
        if (a.type === 'float') assert(Math.abs(literal - a.value) < .0001, label)
        else assert.equal(literal, Number(a.value), label)
      }
    }
    if (/^(get|set)_(node_graph|custom)_variable$/.test(n.type)) {
      const i = Number(n.type.includes('custom'))
      const name = n.args[i].value
      assert.equal(actual.inputs[i].value, name)
      if (name.startsWith(prefix)) {
        assert.equal(actual.variant, 'S<T:Int>')
        if (n.type === 'set_custom_variable') assert.equal(actual.inputs[4].value.enum, 0)
      }
    }
    if (/^set_(node_graph|custom|local)_variable$/.test(n.type)) {
      const i = n.type === 'set_custom_variable' ? 2 : 1
      const input = actual.inputs[i]
      assert(input.present, `missing value ${file} #${n.id}`)
      writes++
      if (n.args[i].type === 'int') {
        assert.equal(input.value.value, n.args[i].value, `literal ${file} #${n.id}`)
        if (n.args[i].value === 0) zeros++
      }
    }
  }
  checkEdges(file + ' flow', flow, g.flow)
  checkEdges(file + ' data', data, g.dataflow)
  console.log(
    `${g.name}: ${g.nodes.length} nodes, ${g.variables.length} variables, ${flow.length} flow, ${data.length} data`
  )
}
console.log(`All three business graphs: ${writes} Set nodes, ${zeros} literal zero writes`)
