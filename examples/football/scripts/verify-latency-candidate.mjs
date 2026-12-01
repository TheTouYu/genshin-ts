// @status: active (2026-12-01; independent latency-candidate readback, no game-file writes)
import assert from 'node:assert/strict'
import { readFileSync, writeFileSync, existsSync, mkdirSync } from 'node:fs'
import { createHash } from 'node:crypto'
import { resolve, join, dirname, extname } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { createRequire, isBuiltin } from 'node:module'
import { performance } from 'node:perf_hooks'
import ts from 'typescript'
import { spawnSync } from 'node:child_process'
import { isDeepStrictEqual } from 'node:util'
import { loadDocument, buildReport } from '../../../dist/tools/parse-gil-node-graph.js'
import { loadGiaProto } from '../../../dist/src/injector/proto.js'
import { parseWireMessage } from '../../../dist/src/cli/static_assembly/wire.js'
import { exportEntities } from '../../../dist/src/cli/gil_entities.js'
import {
  readEntityCustomVariables, decodeCustomVariableValue, removeEntityCustomVariableDeclarations
} from '../../../dist/src/cli/gil_custom_variables.js'
import { root12Records } from '../../../dist/src/cli/assets_global_timers.js'

const hash = bytes => createHash('sha256').update(bytes).digest('hex')
export const valueHash = value => hash(Buffer.from(JSON.stringify(value, (_, v) => typeof v === 'bigint' ? String(v) : v)))
export function same(actual, expected, message) {
  if (!isDeepStrictEqual(actual, expected)) assert.fail(message +
    ' (actual=' + valueHash(actual) + ', expected=' + valueHash(expected) + ')')
}

// Resolve the real imported files, including .js specifiers backed by TS source.
// Explicit proto roots cover protobufjs's runtime file loading.
export function dependencyFingerprint(entries) {
  const pending = entries.map(p => resolve(p)), files = {}, missing = [], seen = new Set()
  while (pending.length) {
    const path = pending.pop()
    if (seen.has(path)) continue
    seen.add(path)
    const bytes = readFileSync(path)
    files[path] = hash(bytes)
    const text = bytes.toString('utf8')
    let imports = []
    if (/\.[cm]?[jt]s$/.test(path)) imports = ts.preProcessFile(text, true, true).importedFiles.map(x => x.fileName)
    if (extname(path) === '.proto') imports = [...text.matchAll(/\bimport\s+(?:public\s+|weak\s+)?["']([^"']+)["']/g)].map(x => x[1])
    for (const specifier of imports) {
      if (isBuiltin(specifier)) continue
      let target
      if (extname(path) === '.proto') target = resolve(dirname(path), specifier)
      else if (specifier.startsWith('.')) {
        target = resolve(dirname(path), specifier)
        if (!existsSync(target) && /\.js$/.test(target) && existsSync(target.slice(0, -3) + '.ts')) target = target.slice(0, -3) + '.ts'
        else target = createRequire(path).resolve(specifier)
      } else {
        try { target = createRequire(path).resolve(specifier) }
        catch (error) {
          if (error.code !== 'MODULE_NOT_FOUND') throw error
          // Optional runtime branches (for example esbuild's pnpapi) may be absent.
          // Record that absence so installing one also changes the key.
          missing.push({importer: path, specifier})
          continue
        }
      }
      if (!existsSync(target)) throw new Error('missing verification dependency: ' + target)
      pending.push(target)
    }
  }
  const ordered = Object.fromEntries(Object.entries(files).sort(([a], [b]) => a.localeCompare(b)))
  missing.sort((a, b) => (a.importer + a.specifier).localeCompare(b.importer + b.specifier))
  return { digest: valueHash({files: ordered, missing}), files: ordered, missing }
}
export function stageKey(stage, inputs, dependencies, policy = '') {
  return valueHash({ schema: 2, stage, inputs, dependencies, policy })
}
export function cacheRecord(key, result, artifacts = []) {
  const record = { schema: 2, status: 'PASS', key, result, artifacts }
  return { ...record, integrity: valueHash(record) }
}
export function cacheRecordValid(record, key) {
  try {
    if (record?.schema !== 2 || record.status !== 'PASS' || record.key !== key ||
      !record.result || !Array.isArray(record.artifacts)) return false
    const { integrity, ...body } = record
    if (integrity !== valueHash(body)) return false
    return record.artifacts.every(a => typeof a.path === 'string' && hash(readFileSync(a.path)) === a.sha256)
  } catch { return false }
}
export function executeVerificationStage({ name, mode, key, record, force, execute }) {
  const start = performance.now()
  const cacheHit = !force && !(mode === 'actual' && name === 'structure') && cacheRecordValid(record, key)
  const result = cacheHit ? record.result : execute()
  return { result, cacheHit, durationMs: performance.now() - start }
}

export function main() {
const started = performance.now()
const repo = fileURLToPath(new URL('../../../', import.meta.url))
const args = process.argv.slice(2), dir = resolve(args.shift() ?? 'examples/football/evidence/latency-20261201')
const option = name => { const i = args.indexOf(name); assert(i < 0 || args[i + 1] && !args[i + 1].startsWith('--'), name + ' requires a path'); return i < 0 ? undefined : args[i + 1] }
const actualArgument = option('--actual') ?? (args[0] && !args[0].startsWith('--') ? args[0] : undefined)
const actualMode = Boolean(actualArgument), details = args.includes('--details'), force = args.includes('--force')
const temp = option('--temp')
assert(!temp || actualMode, '--temp requires --actual')
const reportPrefix = actualMode ? 'actual' : 'candidate'
const manifestBytes = readFileSync(join(dir, 'candidate-manifest.json'))
const manifest = JSON.parse(manifestBytes.toString('utf8'))
const sourcePath = resolve(manifest.source), path = resolve(actualArgument ?? manifest.output)
const source = readFileSync(sourcePath), bytes = readFileSync(path)
const targets = new Set([1082130436, 1073741826, 1073741828])
const added = new Map([
  ['fb_lr_tick', { type: 'int', value: 0 }],
  ['fb_lr_time', { type: 'float', value: -1 }],
  ['fb_lr_reset', { type: 'int', value: 0 }]
])
const ballId = 1077936163, displayId = 1077936168
const json = (name, value) => writeFileSync(join(dir, name + '.json'), JSON.stringify(value, (_, v) => typeof v === 'bigint' ? String(v) : v, 2) + '\n')
const fingerprint = value => hash(Buffer.from(JSON.stringify(value, (_, v) => typeof v === 'bigint' ? String(v) : v)))
const timings = [], commandTimings = []
const onFailure = error => json(reportPrefix + '-verification', { status: 'FAIL', path, sha256: hash(bytes), source: sourcePath,
  sourceSha256: hash(source), error: error.message, mode: reportPrefix, actualReadback: actualMode, timings, commandTimings, gameVerified: false })
process.on('uncaughtExceptionMonitor', onFailure)
function verifyInputs() {
  assert.equal(hash(readFileSync(sourcePath)), manifest.sourceSha256, 'source SHA mismatch')
  assert.equal(hash(readFileSync(path)), manifest.sha256, 'candidate SHA mismatch')
  for (const entry of manifest.inputs) assert.equal(hash(readFileSync(entry.path)), entry.sha256, 'input SHA mismatch: ' + entry.id)
  for (const entry of manifest.sources ?? []) assert.equal(hash(readFileSync(entry.path)), entry.sha256, 'source-file SHA mismatch: ' + entry.path)
  assert.equal(hash(readFileSync(join(dir, 'candidate-manifest.json'))), hash(manifestBytes), 'manifest changed during verification')
}
verifyInputs()
assert.deepEqual(manifest.inputs.map(x => x.id).sort(), [...targets].sort(), 'exactly the three reviewed main graphs may be replaced')
const cachePath = join(dir, 'verification-cache.json')
let cache = {schema: 2, stages: {}}, cacheRead = 'missing'
try { const loaded = JSON.parse(readFileSync(cachePath, 'utf8')); if (loaded.schema === 2 && loaded.stages && typeof loaded.stages === 'object') { cache = loaded; cacheRead = 'loaded' } else cacheRead = 'invalid-schema' } catch (error) { if (error.code !== 'ENOENT') cacheRead = 'invalid-json' }
const commonFiles = ['package.json', 'package-lock.json', 'tsconfig.tsx.json',
  'src/thirdparty/Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack/protobuf/gia.proto',
  'dist/src/thirdparty/Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack/protobuf/gia.proto']
const structuralEntries = ['dist/tools/parse-gil-node-graph.js', 'dist/src/cli/gil_entities.js', 'dist/src/cli/gil_custom_variables.js',
  'dist/src/cli/assets_global_timers.js', 'tools/scan-gil-var-pins.ts', 'tools/check-gil-composite-refs.ts',
  'scripts/py.mjs', 'tools/gil-header-check.py', 'tools/gil-guard.py', createRequire(import.meta.url).resolve('tsx'),
  ...(process.env.ESBUILD_BINARY_PATH ? [process.env.ESBUILD_BINARY_PATH] : [])]
const dependencyStart = performance.now()
const deps = Object.fromEntries(Object.entries({structure: structuralEntries,
  kernel: ['examples/football/scripts/verify-coop-kernel.mjs', 'dist/tools/parse-gil-node-graph.js'],
  render: ['examples/football/scripts/verify-latency-render.mjs']}).map(([name, entries]) =>
  [name, dependencyFingerprint([...commonFiles, ...entries].map(p => resolve(repo, p)))]))
const identities = {sourceSha256: hash(source), candidateSha256: hash(bytes),
  inputs: manifest.inputs.map(({id, sha256}) => ({id, sha256})), sources: manifest.sources?.map(({path, sha256}) => ({path, sha256})),
  runtime: {node: process.version, execPath: process.execPath}}
const stageKeys = {
  structure: stageKey('structure', {...identities, details, targets: [...targets], added: Object.fromEntries(added), ballId, displayId,
    environment: {python: process.env.GSTS_PYTHON, esbuild: process.env.ESBUILD_BINARY_PATH, tsxConfig: 'tsconfig.tsx.json'}}, deps.structure.digest,
    valueHash(checkStructure.toString() + same.toString() + runStructuralCommands.toString() + run.toString())),
  kernel: stageKey('kernel', identities, deps.kernel.digest),
  render: stageKey('render', identities, deps.render.digest)
}
timings.push({name: 'inputs-and-dependencies', durationMs: performance.now() - started,
  dependencyScanMs: performance.now() - dependencyStart, dependencyFiles: Object.fromEntries(Object.entries(deps).map(([n, d]) => [n, Object.keys(d.files).length]))})
if (actualMode) {
  const proof = JSON.parse(readFileSync(join(dir, 'candidate-verification.json'), 'utf8'))
  const {integrity, ...body} = proof
  assert.equal(integrity, valueHash(body), 'offline candidate proof is corrupt')
  assert.equal(proof.status, 'PASS', 'offline candidate has not passed')
  assert.equal(proof.sha256, hash(bytes), 'offline candidate proof SHA mismatch')
  assert.equal(proof.sourceSha256, hash(source), 'offline source proof SHA mismatch')
  for (const name of ['kernel', 'render']) assert.equal(proof.stageKeys?.[name], stageKeys[name], 'offline ' + name + ' dependencies changed; reverify candidate')
  for (const name of ['kernel', 'render']) assert(cacheRecordValid(cache.stages[name], stageKeys[name]), 'offline ' + name + ' cached PASS is corrupt or missing')
}
function checkStructure() {
const fields = data => {
  const result = parseWireMessage(data)
  assert(result, 'invalid wire message')
  return result
}
const roots = data => fields(data.subarray(20, -4))
const beforeRoots = roots(source), afterRoots = roots(bytes)
const rootNumbers = new Set([...beforeRoots, ...afterRoots].map(f => f.number))
for (const number of rootNumbers) if (![5, 10].includes(number)) {
  same(afterRoots.filter(f => f.number === number),
    beforeRoots.filter(f => f.number === number), 'unrelated root changed: ' + number)
}

// Removing only the three permitted additions must recover root5 byte-for-byte.
// This also covers entities that exportEntities does not classify as models.
const oldBall = readEntityCustomVariables({ gilPath: sourcePath, entityId: ballId }).variables
const ball = readEntityCustomVariables({ gilPath: path, entityId: ballId }).variables
for (const name of added.keys()) assert(!oldBall.some(v => v.name === name),
  'new state already exists in source: ' + name)
assert.equal(ball.length, oldBall.length + added.size, 'unexpected state-ball declarations')
for (const [name, expected] of added) {
  const matches = ball.filter(v => v.name === name)
  assert.equal(matches.length, 1, 'missing/duplicate new variable: ' + name)
  assert.equal(matches[0].type, expected.type, 'new variable type: ' + name)
  assert.equal(Number(decodeCustomVariableValue(matches[0])), expected.value,
    'new variable initial value: ' + name)
}
for (const previous of oldBall) same(ball.find(v => v.name === previous.name),
  previous, 'existing state-ball variable changed: ' + previous.name)
const stripped = removeEntityCustomVariableDeclarations({
  gilPath: path, entityId: ballId, names: [...added.keys()]
})
assert.deepEqual([...stripped.removed].sort(), [...added.keys()].sort())
same(roots(Buffer.from(stripped.bytes)).filter(f => f.number === 5),
  beforeRoots.filter(f => f.number === 5), 'root5 changed beyond the three declarations')
same(exportEntities(bytes), exportEntities(source),
  'preserve all entity models, mounts, components and transforms')

const doc = loadDocument(path), oldDoc = loadDocument(sourcePath)
const options = { depth: 0, maxItems: 9999, maxPins: 0 }
const reports = {}
for (const [id, name] of [[1082130436, 'loop'], [1073741826, 'listen'],
  [1073741828, 'render'], [1073741835, 'force'], [1073741834, 'panel']]) {
  const report = buildReport(doc, { ...options, graph: String(id) })
  assert.equal(report.status, 'parsed', 'main graph not parsed: ' + name)
  assert.equal(report.graph.id, id)
  assert(report.graph.node_count > 0 && report.graph.node_count < 2000,
    'node budget: ' + name)
  reports[name] = report
  if (details || (!actualMode && name === 'loop')) json(reportPrefix + '-' + name, report)
}
const latency = buildReport(doc, { ...options, composite: 'fb_latency_render' })
const drive = buildReport(doc, { ...options, composite: 'fb_drive_ball' })
if (details) json(reportPrefix + '-latency-render', latency)
if (details) json(reportPrefix + '-drive', drive)
for (const report of [latency, drive]) {
  assert.equal(report.status, 'parsed', 'composite not parsed: ' + report.target.name)
  assert.deepEqual(report.target.interface.outflows.map(p => p.name), ['done'])
  assert(report.graph.node_count > 0 && report.graph.node_count < 2000,
    'composite node budget: ' + report.target.name)
}
const latencyId = latency.target.definition_id, latencyGraphId = latency.target.graph_id
for (const id of [latencyId, latencyGraphId]) {
  assert(!oldDoc.defsById.has(id) && !oldDoc.implGraphsById.has(id) &&
    !oldDoc.graphsById.has(id), 'new composite ID collides with source: ' + id)
}
assert.deepEqual([...doc.graphsById.keys()].sort(), [...oldDoc.graphsById.keys()].sort(),
  'main graph inventory changed')
assert.deepEqual([...doc.defsById.keys()].sort(), [...oldDoc.defsById.keys(), latencyId].sort(),
  'only the latency composite definition may be added')
assert.deepEqual([...doc.implGraphsById.keys()].sort(),
  [...oldDoc.implGraphsById.keys(), latencyGraphId].sort(),
  'only the latency implementation may be added')

// Compare the actual wrappers, including editor-preserved pins and metadata.
// A whitelist of changed root numbers alone would miss changes to old force/UI graphs.
const proto = loadGiaProto(), definitionMessage = proto.root.lookupType('CompositeDef')
function retainedGraphRoot(data, candidate) {
  return roots(data).filter(f => f.number === 10).map(root => fields(root.value).filter(field => {
    if (![1, 2, 4].includes(field.number) || field.wire !== 2) return true
    const inner = fields(field.value).find(f => f.number === 1 && f.wire === 2)
    assert(inner, 'graph wrapper missing inner message')
    if (field.number === 2) {
      const d = definitionMessage.decode(inner.value)
      const id = Number(d.id?.genericId?.id ?? d.id?.concreteId?.id)
      return !(candidate && id === latencyId)
    }
    const g = proto.nodeGraphMessage.decode(inner.value), id = Number(g.id?.id)
    if (field.number === 1 && targets.has(id)) return false
    return !(candidate && field.number === 4 && id === latencyGraphId)
  }))
}
const retained = retainedGraphRoot(bytes, true), oldRetained = retainedGraphRoot(source, false)
const changedWrappers = []
for (let r = 0; r < Math.max(retained.length, oldRetained.length); r++) {
  const actual = retained[r] ?? [], previous = oldRetained[r] ?? []
  for (let i = 0; i < Math.max(actual.length, previous.length); i++) {
    if (isDeepStrictEqual(actual[i], previous[i])) continue
    const field = actual[i] ?? previous[i]
    let key = 'field' + field.number + '[' + i + ']'
    if ([1, 2, 4].includes(field.number) && field.wire === 2) {
      const inner = fields(field.value).find(f => f.number === 1 && f.wire === 2)
      const value = field.number === 2 ? definitionMessage.decode(inner.value) :
        proto.nodeGraphMessage.decode(inner.value)
      key += ':id=' + Number(field.number === 2 ?
        value.id?.genericId?.id ?? value.id?.concreteId?.id : value.id?.id)
    }
    changedWrappers.push({ key: 'root10[' + r + '].' + key,
      actual: fingerprint(actual[i] ?? null), expected: fingerprint(previous[i] ?? null) })
  }
}
json(actualMode ? 'actual-preservation-differences' : 'preservation-differences',
  { sourceSha256: hash(source), candidateSha256: hash(bytes),
  differences: changedWrappers })
same(retained, oldRetained, 'unreviewed root10 wrapper/metadata changed: ' +
  changedWrappers.map(x => x.key).join(', '))
for (const [id, graph] of oldDoc.graphsById) if (!targets.has(id)) {
  same(doc.graphsById.get(id), graph, 'untouched graph changed: ' + id)
}
for (const [id, definition] of oldDoc.defsById) {
  same(doc.defsById.get(id), definition, 'existing composite/signal changed: ' + id)
}
for (const [id, graph] of oldDoc.implGraphsById) {
  same(doc.implGraphsById.get(id), graph, 'existing composite implementation changed: ' + id)
}

const literal = value => value == null ? 0 : typeof value !== 'object' ? value :
  'value' in value ? literal(value.value) : 'id' in value ? value.id :
    'enum' in value ? value.enum : value.empty ? 0 : value
const input = (node, index) => {
  const p = node.inputs.find(p => p.index === index)
  assert(p, 'missing input ' + node.index + ':' + index)
  return p
}
let executionEdges = 0
for (const report of [...Object.values(reports), latency, drive]) {
  const graph = report.graph, nodes = new Map(graph.nodes.map(n => [n.index, n]))
  const visiting = new Set(), done = new Set()
  function visit(id) {
    if (done.has(id)) return
    assert(!visiting.has(id), 'execution cycle ' + graph.id + ':' + id)
    visiting.add(id)
    const node = nodes.get(id)
    assert(node, 'missing execution target ' + graph.id + ':' + id)
    for (const p of node.pins.filter(p => p.kind === 'OutFlow')) {
      assert((p.connections?.length ?? 0) <= 1,
        'multiple successors ' + graph.id + ':' + id + ':' + p.index)
      for (const c of p.connections ?? []) { executionEdges++; visit(c.id) }
    }
    for (const p of node.inputs) assert((p.sources?.length ?? 0) <= 1,
      'multiple data sources ' + graph.id + ':' + id + ':' + p.index)
    visiting.delete(id)
    done.add(id)
  }
  for (const node of nodes.values()) visit(node.index)
  for (const node of nodes.values()) {
    if (['Query Entity by GUID', '以GUID查询实体'].includes(node.api)) {
      const p = input(node, 0)
      if (!p.sources?.length) assert(Number(literal(p.value)) > 0,
        'GUID=0 query ' + graph.id + ':' + node.index)
    }
    if (/Node Graph Variable/.test(node.api) || /节点图变量/.test(node.api)) {
      assert(!node.inputs.some(p => added.has(literal(p.value))),
        'latency state must use entity custom variables: ' + node.index)
    }
  }
  assert(!(graph.variables ?? []).some(v => added.has(v.name)),
    'latency state declared as graph variable: ' + graph.id)
}

// Check shared state ownership and the entry-point connection contract in decoded graphs.
const latencyInputs = new Map(latency.target.interface.inputs.map(p => [p.name, p.index]))
for (const name of ['ball', 'rball', 'trigger']) assert(latencyInputs.has(name))
function entityInput(graph, node, index, expected) {
  const p = input(node, index)
  assert.equal(p.sources?.length, 1, 'entity argument must be connected')
  const sourceNode = graph.nodes.find(n => n.index === p.sources[0].node)
  assert(sourceNode)
  if (expected === 'self') assert.equal(sourceNode.api, 'Get Self Entity')
  else {
    assert.equal(sourceNode.api, 'Query Entity by GUID')
    assert.equal(Number(literal(input(sourceNode, 0).value)), expected)
  }
}
const listen = reports.listen.graph, render = reports.render.graph
const calls = graph => graph.nodes.filter(n => n.api === '复合:fb_latency_render')
assert.equal(calls(listen).length, 1, 'listener must render each accepted packet once')
assert.equal(calls(render).length, 1, 'countdown must use the same renderer once')
for (const [graph, trigger, owner] of [[listen, 0, ballId], [render, 1, 'self']]) {
  const call = calls(graph)[0], p = input(call, latencyInputs.get('trigger'))
  assert(!p.sources?.length, 'trigger must be explicit literal')
  assert.equal(Number(literal(p.value)), trigger)
  entityInput(graph, call, latencyInputs.get('ball'), owner)
  entityInput(graph, call, latencyInputs.get('rball'), displayId)
}
const mirrors = listen.nodes.filter(n => n.api === '复合:fb_mirror_ball')
assert.equal(mirrors.length, 1, 'accepted packet has one mirror commit')
const mirror = mirrors[0].index, call = calls(listen)[0].index
const next = node => node.pins.filter(p => p.kind === 'OutFlow')
  .flatMap(p => (p.connections ?? []).map(c => c.id))
const nodeMap = new Map(listen.nodes.map(n => [n.index, n]))
function reachable(start, target, blocked) {
  const seen = new Set(), pending = [start]
  while (pending.length) {
    const id = pending.pop()
    if (id === blocked || seen.has(id)) continue
    if (id === target) return true
    seen.add(id)
    pending.push(...next(nodeMap.get(id)))
  }
  return false
}
assert(reachable(mirror, call), 'render call must follow mirror commit')
const incoming = new Set(listen.nodes.flatMap(next))
for (const entry of listen.nodes.filter(n => next(n).length && !incoming.has(n.index))) {
  assert(!reachable(entry.index, call, mirror), 'render can bypass mirror commit: ' + entry.index)
}
for (const name of added.keys()) {
  const read = latency.graph.nodes.filter(n => n.api === 'Get Custom Variable' &&
    n.inputs.some(p => literal(p.value) === name))
  const written = latency.graph.nodes.filter(n => n.api === 'Set Custom Variable' &&
    n.inputs.some(p => literal(p.value) === name))
  assert(read.length && written.length, 'entity-owned latency state is not read/written: ' + name)
  for (const node of [...read, ...written]) {
    input(node, 0)
    assert(latency.graph.boundary.some(b => b.outer.kind === 3 &&
      b.outer.index === latencyInputs.get('ball') && b.inner_node === node.index &&
      b.inner.index === 0), 'latency state must target the supplied state ball: ' + name)
  }
}
const variable = name => decodeCustomVariableValue(ball.find(v => v.name === name))
for (const [name, expected] of [['fb_dt', 1 / 15], ['fb_g', 9.8], ['fb_rfreq', .18], ['fb_rdur', .22]]) {
  assert(Math.abs(Number(variable(name)) - expected) < 1e-6, 'preserved physical/timer value: ' + name)
}
const timer = root12Records(bytes.subarray(20, -4)).find(r => r.fields.some(f =>
  f.number === 1 && Buffer.from(f.value).toString() === 'fb_rtick'))
assert(timer, 'missing real fallback countdown')
const timerDuration = Buffer.from(timer.fields.find(f => f.number === 2 && f.wire === 5).value).readFloatLE()
assert(Math.abs(timerDuration - .18) < 1e-7, 'real root12 countdown must remain .18s')


return {
  graphs: Object.fromEntries(Object.entries(reports).map(([name, r]) => [name, r.graph.node_count])),
  composites: {latency: {id: latencyId, graphId: latencyGraphId, nodes: latency.graph.node_count}, drive: {id: drive.target.definition_id, nodes: drive.graph.node_count}},
  executionEdges, timerDuration,
  preserved: {unrelatedRoots: [...rootNumbers].filter(n => ![5,10].includes(n)).sort((a,b) => a-b), root5ExceptThreeDeclarations: true,
    allModelsMountsTransforms: true, unchangedMainGraphs: [...oldDoc.graphsById.keys()].filter(id => !targets.has(id)),
    oldCompositeDefinitions: oldDoc.defsById.size, oldCompositeImplementations: oldDoc.implGraphsById.size,
    oldGraphWrappersAndMetadata: true, currentForceChanges: true}
}
}

const checks = []
function run(name, args) {
  const start = performance.now()
  const result = spawnSync(process.execPath, args, {cwd: repo, encoding: 'utf8', maxBuffer: 32e6,
    env: {...process.env, TSX_TSCONFIG_PATH: 'tsconfig.tsx.json'}})
  commandTimings.push({name, durationMs: performance.now() - start, exitCode: result.status})
  writeFileSync(join(dir, (actualMode ? 'verified-actual-' : 'verified-') + name + '.log'), (result.stdout ?? '') + (result.stderr ?? ''))
  assert.equal(result.status, 0, name + ': ' + (result.stderr || result.stdout || String(result.error)).slice(-2400))
  checks.push(name)
}
function runStructuralCommands() {
  run('header', ['scripts/py.mjs', 'tools/gil-header-check.py', path])
  run('guard', ['scripts/py.mjs', 'tools/gil-guard.py', path, ...(temp ? ['--temp', resolve(temp)] : [])])
  run('var-pins', ['--import', 'tsx', 'tools/scan-gil-var-pins.ts', path, '--json'])
  for (const entry of manifest.inputs) run('refs-' + entry.id, ['--import', 'tsx', 'tools/check-gil-composite-refs.ts', path, '--incoming', resolve(entry.path)])
}
function stage(name, execute, artifacts = []) {
  const item = executeVerificationStage({name, mode: reportPrefix, key: stageKeys[name], record: cache.stages[name], force, execute})
  timings.push({name, durationMs: item.durationMs, cacheHit: item.cacheHit})
  if (!actualMode && !item.cacheHit) {
    cache.stages[name] = cacheRecord(stageKeys[name], item.result, artifacts.map(path => ({path, sha256: hash(readFileSync(path))})))
    json('verification-cache', cache)
  }
  return item
}
const structural = stage('structure', () => {const result = checkStructure(); runStructuralCommands(); return result},
  actualMode ? [] : (details ? ['loop', 'listen', 'render', 'force', 'panel', 'latency-render', 'drive'] : ['loop'])
    .map(name => join(dir, 'candidate-' + name + '.json')))
if (!actualMode) {
  stage('kernel', () => {run('kernel', ['examples/football/scripts/verify-coop-kernel.mjs', join(dir, 'candidate-loop.json'), '--cadence', '--latency']); return {passed: true}})
  stage('render', () => {run('latency-render', ['examples/football/scripts/verify-latency-render.mjs', path, join(dir, 'latency-render-verification.json')]); return JSON.parse(readFileSync(join(dir, 'latency-render-verification.json'), 'utf8'))},
    [join(dir, 'latency-render-verification.json')])
}
const finalStart = performance.now()
verifyInputs()
for (const dependency of Object.values(deps)) for (const [path, sha256] of Object.entries(dependency.files)) assert.equal(hash(readFileSync(path)), sha256, 'checker dependency changed during verification: ' + path)
for (const dependency of Object.values(deps)) for (const {importer, specifier} of dependency.missing) {
  let found = false
  try { createRequire(importer).resolve(specifier); found = true } catch (error) { if (error.code !== 'MODULE_NOT_FOUND') throw error }
  assert(!found, 'optional checker dependency appeared during verification: ' + specifier)
}
if (temp) assert.equal(hash(readFileSync(resolve(temp))), hash(bytes), 'actual Temp SHA mismatch')
timings.push({name: 'final-fingerprints', durationMs: performance.now() - finalStart})
const summary = {
  status: 'PASS', source: sourcePath, sourceSha256: manifest.sourceSha256, path, sha256: hash(bytes), bytes: bytes.length,
  mode: reportPrefix, actualReadback: actualMode, temp: temp ? resolve(temp) : undefined,
  ...structural.result, stageKeys, verificationFingerprint: {manifestSha256: hash(manifestBytes),
    dependencies: Object.fromEntries(Object.entries(deps).map(([name, d]) => [name, d.digest]))},
  checks, reusedChecks: timings.filter(t => t.cacheHit).map(t => t.name),
  reusedOfflineChecks: actualMode ? ['kernel', 'latency-render'] : [],
  additions: Object.fromEntries(added), timings, commandTimings, totalMs: performance.now() - started,
  cacheRead, details, evidence: actualMode ? 'actual file readback; structure checked again; identical candidate offline proof reused' : 'isolated candidate structure and decoded-graph offline behavior only',
  deployed: actualMode && path !== resolve(manifest.output), gameVerified: false
}
summary.integrity = valueHash(summary)
json(reportPrefix + '-verification', summary)
process.removeListener('uncaughtExceptionMonitor', onFailure)
console.log(JSON.stringify(summary, null, 2))
return summary
}
if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) main()
