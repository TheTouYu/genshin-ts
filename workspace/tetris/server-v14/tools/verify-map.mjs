// Read only. Run against a prepared map and the *same build* that was injected into it.
// node server-v14/tools/verify-map.mjs <save.gil> <temp.gil> [dist]
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { fields, prefix } from '../src/shared/fields.ts'

const repo = fileURLToPath(new URL('../../../../', import.meta.url))
const build = resolve(process.argv[4] || fileURLToPath(new URL('../dist', import.meta.url)))
const gil = resolve(process.argv[2])
assert(readFileSync(gil).equals(readFileSync(process.argv[3])), 'Save and Temp differ')
const run = (...args) => execFileSync(process.execPath, args, {
  cwd: repo, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024,
  env: { ...process.env, TSX_TSCONFIG_PATH: resolve(repo, 'tsconfig.tsx.json') }
})
const tool = (name, ...args) => JSON.parse(run('--import', 'tsx', `tools/${name}.ts`, ...args))
const cli = (...args) => run('dist/src/cli/gsts.js', ...args, '--gil', gil)
const mounts = cli('assets:mounts', 'list').match(/^target=1094713345 kind=entity graphs=([\d,]+)$/m)
assert.deepEqual(mounts?.[1].split(',').sort(), ['1073741825', '1073741826', '1073741827', '1073741828'])
const vars = JSON.parse(cli('assets:level-variables', 'list', '--entity', '1094713345', '--format', 'json')).variables
const shared = vars.filter(v => v.name.startsWith(prefix))
assert.equal(shared.length, fields.length)
for (const key of fields) assert(shared.some(v => v.name === prefix + key && v.type === 'int' && v.value === 0), key)
const scan = tool('scan-gil-var-pins', gil, '--json')
assert.deepEqual(scan.violations, [])
console.log('Variable names:', scan.varNodes, 'nodes;', shared.length, 'shared fields')

const key = e => [e.from.node, e.from.pin.index, e.to.node, e.to.pin.index].join(':')
function checkEdges(label, expected, edges) {
  const actual = edges.map(key)
  assert.equal(new Set(actual).size, actual.length, 'duplicate ' + label)
  assert.deepEqual(actual.sort(), expected.sort(), label)
  const next = new Map(), active = new Set(), visited = new Set()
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
let writes = 0, zeros = 0
for (const [file, graphId] of [['graph', 1073741827], ['run', 1073741826], ['tick', 1073741828]]) {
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
  const maxItems = Math.max(16, ...ir.variables.map(v => Array.isArray(v.value) ? v.value.length : 0))
  const g = tool('parse-gil-node-graph', gil, '--graph', id, '--max-items', String(maxItems), '--json').graph
  assert.equal(g.name, ir.graph.name)
  assert.equal(g.nodes.length, ir.nodes.length)
  assert.equal(g.variables.length, ir.variables.length)
  for (const v of ir.variables) {
    const found = g.variables.find(x => x.name === v.name)
    assert.equal(found?.type, { int_list: 'IntegerList', guid_list: 'GUIDList', int: 'Integer' }[v.type], v.name)
    const expected = v.type === 'guid_list' ? v.value.map(id => ({ id })) : v.value
    assert.deepEqual(found.value, expected, v.name)
  }
  const flow = [], data = []
  const byId = new Map(g.nodes.map(n => [n.index, n]))
  for (const n of ir.nodes) {
    const actual = byId.get(n.id)
    assert(actual, `missing ${file} #${n.id}`)
    if (n.type === 'get_local_variable') assert.equal(actual.inputs[0]?.value?.value, n.args[0].value)
    for (const e of n.next || []) flow.push([n.id, e.source_index ?? 0, e.node_id ?? e, 0].join(':'))
    // The signal name selects the composite definition. It is not input zero of the instance.
    const send = n.type === 'send_signal_to_client_script'
    for (const [i, a] of (n.args || []).entries()) {
      const pin = i - Number(send)
      if (a.type === 'conn') data.push([a.value.node_id, a.value.index, n.id, pin].join(':'))
      if (send && a.type === 'int') assert.equal(actual.inputs[pin].value, a.value)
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
  console.log(`${g.name}: ${g.nodes.length} nodes, ${g.variables.length} variables, ${flow.length} flow, ${data.length} data`)
}
console.log(`All three business graphs: ${writes} Set nodes, ${zeros} literal zero writes`)
