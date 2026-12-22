// Offline only. Create a new evidence directory in workspace/tetris/.scratch.
// Usage: node server-v14/tools/early-exit/candidate.mjs <snapshot.gil> <new-directory>

import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { mkdirSync, readFileSync, realpathSync, writeFileSync } from 'node:fs'
import { dirname, isAbsolute, relative, resolve, sep } from 'node:path'
import { fileURLToPath } from 'node:url'

const repo = fileURLToPath(new URL('../../../../../', import.meta.url))
const scratch = realpathSync(resolve(repo, 'workspace/tetris/.scratch'))
const graphId = '1073741825'
const [input, target, mode, build] = process.argv.slice(2)
const defer = mode === '--defer'
assert(input && target && (defer ? process.argv.length <= 6 : process.argv.length === 4),
  'expected <snapshot.gil> <new-directory> [--defer [previous-build]]')
const source = realpathSync(input)
const out = resolve(target)
function inScratch(file) {
  const rel = relative(scratch, file)
  assert(!isAbsolute(rel) && rel.split(sep)[0] !== '..', 'expected a path in tetris/.scratch')
}
inScratch(source)
inScratch(realpathSync(dirname(out)))
mkdirSync(out) // Never reuse an old result or follow a pre-existing junction.
const before = resolve(out, 'before.gil')
const after = resolve(out, 'candidate.gil')
const original = readFileSync(source)
writeFileSync(before, original, { flag: 'wx' })
const sha = (bytes) => createHash('sha256').update(bytes).digest('hex')
const run = (...args) =>
  execFileSync(process.execPath, args, {
    cwd: repo,
    encoding: 'utf8',
    maxBuffer: 32 * 1024 * 1024,
    env: { ...process.env, TSX_TSCONFIG_PATH: resolve(repo, 'tsconfig.tsx.json') }
  })
const cli = (...args) => run('dist/src/cli/gsts.js', ...args)
const tool = (name, ...args) => run('--import', 'tsx', 'tools/' + name + '.ts', ...args)
const save = (name, data) => writeFileSync(resolve(out, name), data, { flag: 'wx' })
function readGraph(file, name, total = 124) {
  const text = tool(
    'parse-gil-node-graph',
    file,
    '--graph',
    graphId,
    '--max-items',
    '120',
    '--json'
  )
  save(name, text)
  const { graph, input } = JSON.parse(text)
  assert.equal(input.sha256, sha(readFileSync(file)))
  assert.equal(String(graph.id), graphId)
  assert.equal(graph.name, '_GSTS_graph')
  assert.equal(graph.nodes.length, total)
  return graph
}

// Match the two named timers and the original settlement routes before patching.
// The grace timer starts on the completion output of the boot player loop.
const expected = readGraph(before, 'before.json')
const nodes = new Map(expected.nodes.map((n) => [n.index, n]))
function param(id, pin) {
  return nodes.get(id).inputs.find((p) => p.index === pin)
}
function timer(id, label, list, seconds, repeats) {
  assert.equal(nodes.get(id).api, 'Start Timer')
  assert.equal(param(id, 1).value, label)
  assert.deepEqual(param(id, 2).value, { enum: repeats })
  assert.deepEqual(
    param(id, 3).sources.map((s) => s.node),
    [list]
  )
  assert.equal(param(list, 0).value, 1)
  assert.deepEqual(param(list, 1).value, { concrete: 4, value: seconds })
}
timer(4, 'tetris_boot', 3, 3, 0)
timer(23, 'tetris_grace', 22, defer ? 57 : 55, 1)
assert.equal(param(6, 1).value.value, 'tetris_boot')
assert.equal(param(33, 1).value.value, 'tetris_grace')
assert.equal(param(14, 1).value.enum, 1)
assert.equal(param(35, 0).value, 'armed')
assert.equal(param(35, 1).value.value.enum, 1)
assert.equal(param(50, 0).value, 'armed')
assert.equal(param(51, 0).sources[0].node, 50)
assert.equal(param(40, 1).value.enum, 4101)
assert.equal(param(54, 1).value.enum, 4101)
assert.equal(nodes.get(57).api, 'Settle Stage')
for (const [from, pin, to] of [
  [1, 0, 4],
  [5, 0, 7],
  [7, 0, 8],
  [8, 0, 11],
  [11, 0, 13],
  [13, 0, 14],
  [14, 0, 15],
  [13, 1, 20],
  [20, 0, 23],
  [7, 1, 25],
  [25, 1, 34],
  [34, 0, 35],
  [35, 0, 36],
  [36, 0, 38],
  [38, 0, 39],
  [39, 0, 40],
  [41, 0, 42],
  [42, 0, 46],
  [46, 0, 47],
  [46, 1, 48],
  [47, 0, 51],
  [48, 0, 51],
  [51, 0, 52],
  [52, 0, 53],
  [53, 0, 54],
  [52, 1, 55],
  [55, 0, 57],
  [51, 1, 56],
  [56, 0, 57]
]) {
  const edges = expected.flow.filter((e) => e.from.node === from && e.from.pin.index === pin)
  assert.deepEqual(
    edges.map((e) => e.to.node),
    [to]
  )
}
if (defer) {
  assert.deepEqual(param(15, 1).value, { enum: 4100 })
  const { deferSettlement } = await import('./defer.mjs')
  deferSettlement({ repo, scratch, source, out, before, after, original, expected,
    sha, cli, tool, save, run, readGraph, build: build || resolve(scratch, 'release1016-wall-637e') })
  process.exit(0)
}
const delay = 60 - param(3, 1).value.value
for (const [id, oldValue, newValue] of [
  [15, { enum: 4102 }, { enum: 4100 }], // Failed → TBC (未定)
  [22, { concrete: 4, value: 55 }, { concrete: 4, value: delay }]
]) {
  const pin = nodes.get(id).pins.find((p) => p.kind === 'InParam' && p.index === 1)
  for (const p of [param(id, 1), pin]) {
    assert.deepEqual(p.value, oldValue)
    p.value = newValue
  }
}
save(
  'patch.txt',
  cli(
    'assets:node-graphs',
    'patch',
    '--gil',
    before,
    '--graph',
    graphId,
    'node',
    '15',
    'param',
    '1',
    'EnumItem:4100',
    'node',
    '22',
    'param',
    '1',
    'Flt:' + delay,
    '--output',
    after
  )
)
const actual = readGraph(after, 'after.json')
assert.deepEqual(actual, expected)
const result = readFileSync(after)
assert.equal(result.length, original.length)
const offsets = []
for (let i = 0; i < original.length; i++) if (original[i] !== result[i]) offsets.push(i)
// Each constant occupies the same width and changes one byte. No header,
// template, script, achievement, or other graph may be rewritten.
assert.equal(offsets.length, 2, 'unexpected binary differences')

for (const edges of [actual.flow, actual.dataflow]) {
  assert.equal(edges.length, 89)
  const keys = edges.map(({ from, to }) =>
    [from.node, from.pin.index, to.node, to.pin.index].join('/')
  )
  assert.equal(new Set(keys).size, keys.length, 'duplicate edge')
  const active = new Set(),
    visited = new Set()
  function visit(i) {
    assert(nodes.has(i) && !active.has(i), 'missing node or cycle at ' + i)
    if (visited.has(i)) return
    active.add(i)
    for (const e of edges) if (e.from.node === i) visit(e.to.node)
    active.delete(i)
    visited.add(i)
  }
  for (const e of edges) visit(e.from.node)
}
const delta = JSON.parse(tool('compare-gil-node-graph', before, after, graphId))
assert.deepEqual(
  delta.nodes.changed.map((n) => n.nodeIndex),
  [15, 22]
)
const diff = JSON.parse(tool('diff-gil-files', before, after))
assert.equal(diff.graphs.unchanged, 3)
assert.equal(diff.graphs.changed.length, 1)
assert.equal(diff.composites.unchanged, diff.composites.beforeCount)
const vars = JSON.parse(tool('scan-gil-var-pins', after, '--json'))
assert.deepEqual(vars.violations, [])
const mounts = cli('assets:mounts', 'list', '--gil', after)
assert.match(
  mounts,
  /^target=1094713345 kind=entity graphs=1073741825,1073741827,1073741826,1073741828$/m
)
const validate = (file) => cli('assets:node-graphs', 'validate', '--gil', file)
const checks = validate(after)
assert.match(checks, /validate: OK/)
assert.equal(checks, validate(before), 'validation diagnostics changed')
save(
  'checks.txt',
  [
    checks,
    mounts,
    tool('check-gil-composite-refs', after),
    run('scripts/py.mjs', 'tools/gil-header-check.py', after),
    run('scripts/py.mjs', 'tools/gil-guard.py', after)
  ].join('\n')
)
save('readback.txt', tool('explain-gil-node-graph', after, '--graph', graphId, '--depth', '8'))
for (const file of [source, before]) assert(readFileSync(file).equals(original))
assert(readFileSync(after).equals(result))
const summary = {
  before: sha(original),
  candidate: sha(result),
  bytes: result.length,
  offsets,
  initialStatus: 4100,
  firstRoomGrantSeconds: 3 + delay,
  repeatSeconds: delay,
  flow: actual.flow.length,
  dataflow: actual.dataflow.length,
  variableNodes: vars.varNodes,
  diff,
  delta
}
save('summary.json', JSON.stringify(summary, null, 2) + '\n')
console.log(
  'Offline candidate',
  after,
  summary.candidate,
  'verified. See summary.json and checks.txt.'
)
