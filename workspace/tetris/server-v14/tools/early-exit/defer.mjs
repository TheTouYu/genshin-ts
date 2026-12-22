// Offline only. candidate.mjs checks the source, clocks and old branches before calling us.

import assert from 'node:assert/strict'
import { copyFileSync, cpSync, mkdirSync, readFileSync, realpathSync } from 'node:fs'
import { isAbsolute, relative, resolve, sep } from 'node:path'
import { isDeepStrictEqual } from 'node:util'

import {
  emitWireMessage as emit,
  parseWireMessage as parse
} from '../../../../../dist/src/cli/static_assembly/wire.js'
import { injectGilBytes } from '../../../../../dist/src/injector/index.js'

const settleId = '1073741825',
  clockId = 1073741828
const removed = [14, 15, 37, 38, 39, 40, 49, 52, 53, 54]
const edge = (e) => [e.from.node, e.from.pin.index, e.to.node, e.to.pin.index].join('/')
function checkSettlement(old, graph) {
  const nodes = new Map(graph.nodes.map((n) => [n.index, n]))
  const input = (node, pin) => nodes.get(node).inputs.find((p) => p.index === pin).value
  assert.deepEqual(graph.variables, old.variables)
  assert.deepEqual(
    old.nodes.filter((n) => !nodes.has(n.index)).map((n) => n.index),
    removed
  )
  const oldNodes = new Map(old.nodes.map((n) => [n.index, n]))
  const changed = graph.nodes.filter((n) => !isDeepStrictEqual(oldNodes.get(n.index), n))
  assert.deepEqual(
    changed.map((n) => n.index),
    [1, 13, 22, 23, 36, 51, 55, 56, 125]
  )
  assert.equal(nodes.get(125).api, 'Set Node Graph Variable')
  assert.equal(input(125, 0), 'armed')
  assert.deepEqual(input(125, 1), { concrete: 2, value: { enum: 0 } })
  assert.deepEqual(input(22, 1), { concrete: 4, value: 58 })
  assert.deepEqual(input(23, 2), { enum: 0 })
  assert.equal(input(36, 0), 'tetris-grace-open')
  assert.equal(input(55, 0), 'settle-accepted')
  assert.equal(input(56, 0), 'settle-early')
  assert(!graph.nodes.some((n) => /Set Player (Escape|Settlement)/.test(n.api)))
  for (const field of ['flow', 'dataflow']) {
    const expected = old[field]
      .filter((e) => nodes.has(e.from.node) && nodes.has(e.to.node))
      .map(edge)
    if (field === 'flow') {
      for (const name of ['1/0/4/0', '56/0/57/0']) {
        assert(expected.includes(name))
        expected.splice(expected.indexOf(name), 1)
      }
      expected.push('1/0/125/0', '125/0/4/0', '13/0/18/0', '51/0/55/0')
    }
    const actual = graph[field].map(edge)
    assert.equal(actual.length, 81)
    assert.equal(new Set(actual).size, actual.length)
    assert.deepEqual(actual.sort(), expected.sort())
    const active = new Set(),
      done = new Set()
    function visit(id) {
      assert(nodes.has(id) && !active.has(id), 'missing or cyclic node ' + id)
      if (done.has(id)) return
      active.add(id)
      for (const e of graph[field]) if (e.from.node === id) visit(e.to.node)
      active.delete(id)
      done.add(id)
    }
    for (const id of nodes.keys()) visit(id)
  }
}

// Require byte equality of all sections except the two identified graph records.
function checkContents(original, result) {
  const sections = (bytes) => parse(bytes.subarray(20, -4))
  const outside = (bytes) => emit(sections(bytes).filter((x) => x.number !== 10))
  assert.deepEqual(outside(original), outside(result))
  const graphs = (bytes) => parse(sections(bytes).find((x) => x.number === 10).value)
  const a = graphs(original),
    b = graphs(result)
  assert.equal(a.length, b.length)
  const changed = a.filter((field, i) => !isDeepStrictEqual(field, b[i]))
  assert.equal(changed.length, 2)
  assert(changed.every((x) => x.number === 1))
}

export function deferSettlement({
  repo,
  scratch,
  source,
  out,
  before,
  after,
  original,
  expected,
  sha,
  cli,
  tool,
  save,
  run,
  readGraph,
  build
}) {
  const server = resolve(repo, 'workspace/tetris/server-v14')
  const prior = realpathSync(build)
  const rel = relative(scratch, prior)
  assert(!isAbsolute(rel) && rel.split(sep)[0] !== '..')
  const low = resolve(out, 'LocalLow')
  const beyond = resolve(low, 'miHoYo/原神/BeyondLocal')
  const area = resolve(beyond, '110170759/Beyond_Local_Save_Level/1073741834')
  mkdirSync(area, { recursive: true })
  copyFileSync(before, resolve(area, '1073741834.gil'))
  // Only build in a new sandbox. Neither the live map nor the shared dist is a target.
  Object.assign(process.env, {
    GSTS_BEYOND_LOCAL_ROOT: beyond,
    GSTS_LOCALLOW_DIR: low,
    APPDATA: out,
    TEMP: out,
    TMP: out
  })
  cpSync(resolve(server, 'src'), resolve(out, 'src'), { recursive: true, dereference: true })
  const config = readFileSync(resolve(server, 'gsts.config.ts'), 'utf8')
  const typeFile = relative(out, resolve(repo, 'src/compiler/gsts_config.js')).split(sep).join('/')
  save('gsts.config.ts', config.replace('../../../src/compiler/gsts_config.js', typeFile))
  save('build.txt', cli('--config', resolve(out, 'gsts.config.ts'), '--noinject'))
  const dist = resolve(out, 'dist')
  save(
    'ir-tests.txt',
    run(resolve(server, 'tools/room-ir.test.mjs'), dist) +
      run(resolve(server, 'tools/check-budget.mjs'), dist)
  )
  for (const name of ['graph', 'run', 'tick']) {
    for (const ext of ['gia', 'json']) {
      const file = name + '.' + ext
      save(file, readFileSync(resolve(name === 'tick' ? dist : prior, file)))
    }
  }
  // Preserve ID numbers and the entire achievement chain. Drop unconditional boot
  // writes and both bulk-victory loops. Close the premature signal path, explicitly
  // clear the saved armed flag before scheduling, and open once at 3 + 58 seconds.
  const patched = resolve(out, 'settle-only.gil')
  const ops = [
    'node 1 flow-rm 0 4',
    'node 13 flow-rm 0 14',
    'node 13 flow 0 18',
    'node 36 flow-rm 0 38',
    'node 51 flow-rm 0 52',
    'node 51 flow 0 55',
    'node 56 flow-rm 0 57',
    ...[14, 15, 40, 39, 38, 37, 54, 53, 52, 49].map((id) => 'node-del ' + id),
    'node-copy 35 401 1',
    'node 125 flow-rm 0 36',
    'node 125 param 1 Bol:false',
    'node 1 flow 0 125',
    'node 125 flow 0 4',
    'node 22 param 1 Flt:58',
    'node 23 param 2 Bol:false',
    'node 36 param 0 Str:tetris-grace-open',
    'node 55 param 0 Str:settle-accepted'
  ].flatMap((s) => s.split(' '))
  save(
    'patch.txt',
    cli(
      'assets:node-graphs',
      'patch',
      '--gil',
      before,
      '--graph',
      settleId,
      ...ops,
      '--output',
      patched
    )
  )
  const bytes = Buffer.from(
    injectGilBytes({
      gilBytes: readFileSync(patched),
      giaBytes: readFileSync(resolve(out, 'tick.gia')),
      targetId: clockId,
      skipNonEmptyCheck: true
    }).bytes
  )
  save('candidate.gil', bytes)
  checkContents(original, bytes)
  const actual = readGraph(after, 'after.json', 115)
  checkSettlement(expected, actual)
  const diff = JSON.parse(tool('diff-gil-files', before, after))
  assert.equal(diff.graphs.unchanged, 2)
  assert.deepEqual(diff.graphs.changed.map((g) => g.after.id.low).sort(), [
    Number(settleId),
    clockId
  ])
  assert.equal(diff.composites.unchanged, 41)
  const validate = (file) => cli('assets:node-graphs', 'validate', '--gil', file)
  const checks = validate(after)
  assert.match(checks, /validate: OK/)
  assert.equal(checks, validate(before))
  const readback = run(
    '--import',
    'tsx',
    resolve(server, 'tools/guide-archive/verify-map.mjs'),
    after,
    after,
    out
  )
  save(
    'checks.txt',
    [
      checks,
      readback,
      tool('check-gil-composite-refs', after),
      run('scripts/py.mjs', 'tools/gil-header-check.py', after),
      run('scripts/py.mjs', 'tools/gil-guard.py', after)
    ].join('\n')
  )
  save('readback.txt', tool('explain-gil-node-graph', after, '--graph', settleId, '--depth', '8'))
  save(
    'clock.json',
    tool('parse-gil-node-graph', after, '--graph', String(clockId), '--max-items', '20', '--json')
  )
  const clock = JSON.parse(readFileSync(resolve(out, 'clock.json'), 'utf8')).graph
  for (const [api, value] of [
    ['Set Player Escape Validity', 1],
    ['Set Player Settlement Success Status', 4101]
  ]) {
    const hits = clock.nodes.filter((n) => n.api === api)
    assert.equal(hits.length, 1)
    assert.deepEqual(hits[0].inputs[1].value, { enum: value })
  }
  for (const file of [source, before]) assert(readFileSync(file).equals(original))
  assert(readFileSync(after).equals(bytes))
  const summary = {
    before: sha(original),
    candidate: sha(bytes),
    bytes: bytes.length,
    diff,
    opensAt: 61,
    perPlayerSeconds: 61,
    settlementNodes: actual.nodes.length,
    flow: actual.flow.length,
    dataflow: actual.dataflow.length,
    clockNodes: clock.nodes.length,
    readback
  }
  save('summary.json', JSON.stringify(summary, null, 2) + '\n')
  console.log('Verified isolated settlement and C', after, summary.candidate, readback)
}
