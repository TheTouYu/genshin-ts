// @status: experimental (2026-12-01; builds an isolated candidate, never writes game files)
import assert from 'node:assert/strict'
import {readFileSync, writeFileSync, mkdirSync, existsSync, readdirSync, openSync, closeSync, appendFileSync, statSync} from 'node:fs'
import {resolve, join, dirname, relative} from 'node:path'
import {createHash} from 'node:crypto'
import {spawnSync} from 'node:child_process'
import {isBuiltin} from 'node:module'
import {fileURLToPath, pathToFileURL} from 'node:url'
import ts from 'typescript'

export const repoRoot = fileURLToPath(new URL('../../../', import.meta.url))
export const sha = b => createHash('sha256').update(b).digest('hex')
const json = (path, value) => writeFileSync(path, JSON.stringify(value, (_, v) =>
  typeof v === 'bigint' ? String(v) : v, 2) + '\n', 'utf8')
const portable = path => path.replaceAll('\\', '/')
const namedHash = (files, root) => files.map(path => ({path: portable(relative(root, path)),
  sha256: sha(readFileSync(path))})).sort((a, b) => a.path.localeCompare(b.path))

export function compilerEnvironment(root = repoRoot, env = process.env) {
  // Keep the exact selection order of gsts-win.mjs. Its own content is included
  // in the runtime hash, so changing the wrapper also invalidates old proofs.
  let version = ''
  try { version = JSON.parse(readFileSync(join(root, 'node_modules/esbuild/package.json'), 'utf8')).version }
  catch { /* The wrapper also permits its fallback locations without this package. */ }
  const binary = env.ESBUILD_BINARY_PATH || [
    version ? join(root, 'node_modules/.cache/gsts', `esbuild-win32-x64-${version}`, 'esbuild.exe') : null,
    join(env.LOCALAPPDATA ?? '', 'Temp/genshin-ts-win-deploy/package/esbuild.exe'),
    join(root, 'node_modules/@esbuild/win32-x64/esbuild.exe')
  ].find(path => path && existsSync(path))
  assert(binary, 'gsts-win cannot find an esbuild binary')
  const esbuildPath = resolve(root, binary)
  const inherited = env.TSX_TSCONFIG_PATH ?? null
  const tsxPath = inherited ? resolve(root, inherited) : null
  return {esbuild: {path: esbuildPath, sha256: sha(readFileSync(esbuildPath)), installedVersion: version},
    tsx: {inherited, path: tsxPath, exists: tsxPath ? existsSync(tsxPath) : false,
      sha256: tsxPath && existsSync(tsxPath) ? sha(readFileSync(tsxPath)) : null}}
}

// Resolve actual imports (including re-exports/type imports), rather than guessing
// that every entry depends on every file in src-fb3. Package versions are also bound.
export function dependencyFiles(roots, root = repoRoot) {
  const configPath = join(root, 'tsconfig.json')
  const config = ts.readConfigFile(configPath, ts.sys.readFile)
  assert(!config.error, 'cannot read tsconfig.json')
  const converted = ts.convertCompilerOptionsFromJson(config.config.compilerOptions, root)
  assert.equal(converted.errors.length, 0, 'invalid compiler options')
  const files = new Set([configPath]), queue = roots.map(p => resolve(root, p))
  while (queue.length) {
    const path = queue.pop()
    if (files.has(path)) continue
    assert(existsSync(path), 'missing dependency: ' + path)
    files.add(path)
    if (!/\.[cm]?[jt]sx?$/.test(path) || portable(path).includes('/node_modules/')) continue
    const info = ts.preProcessFile(readFileSync(path, 'utf8'), true, true)
    for (const item of [...info.importedFiles, ...info.referencedFiles]) {
      if (isBuiltin(item.fileName)) continue
      const resolved = ts.resolveModuleName(item.fileName, path, converted.options, ts.sys)
        .resolvedModule?.resolvedFileName
      assert(resolved, 'unresolved dependency: ' + item.fileName + ' from ' + path)
      queue.push(resolve(resolved))
    }
  }
  return [...files].sort()
}

function treeFiles(path) {
  if (!existsSync(path)) return []
  return readdirSync(path, {withFileTypes: true}).flatMap(item => item.isDirectory()
    ? treeFiles(join(path, item.name)) : [join(path, item.name)])
}

export function compositeReservations(files, offset) {
  const reservations = []
  for (const path of files.filter(p => /\.tsx?$/.test(p) && !portable(p).includes('/node_modules/'))) {
    const file = ts.createSourceFile(path, readFileSync(path, 'utf8'), ts.ScriptTarget.Latest, true)
    const visit = node => {
      if (ts.isCallExpression(node) && ts.isPropertyAccessExpression(node.expression) &&
          node.expression.name.text === 'defineComposite') {
        const [name, options] = node.arguments
        assert(name && ts.isStringLiteral(name) && options && ts.isObjectLiteralExpression(options),
          'composite preflight requires literal name/options: ' + path)
        const id = options.properties.find(p => ts.isPropertyAssignment(p) && p.name.getText(file) === 'id')
        assert(id && ts.isNumericLiteral(id.initializer), 'composite preflight requires literal id: ' + path)
        const definitionId = Number(id.initializer.text)
        reservations.push({name: name.text, definitionId, implementationId: definitionId + offset, path})
      }
      ts.forEachChild(node, visit)
    }
    visit(file)
  }
  return reservations
}

export function checkReservations(doc, reservations) {
  const seen = new Map()
  for (const item of reservations) for (const [id, kind] of
    [[item.definitionId, 'definition'], [item.implementationId, 'implementation']]) {
    assert(!seen.has(id), 'duplicate source composite ID: ' + id)
    seen.set(id, item.name)
    const def = doc.defsById.get(id), impl = doc.implGraphsById.get(id)
    // Existing composites may be reused by name. A signal occupies the same def
    // namespace, so the former ID53 fb_force collision fails here before compiling.
    const linked = doc.defsByGraphId?.get(item.implementationId)?.name === item.name
    const reusable = kind === 'definition' ? def?.name === item.name && !impl && linked &&
      doc.implGraphsById.has(item.implementationId) :
      impl && doc.defsById.get(item.definitionId)?.name === item.name && linked && !def
    assert(!doc.graphsById.has(id) && ((!def && !impl) || reusable),
      'source composite/signal ID collision: ' + id + ' for ' + item.name)
  }
  return reservations
}

// Logs go directly to disk: no human-log regex, maxBuffer truncation, or full
// compiler output in the normal conversation. Soft limits flag slow work, never skip it.
export function runLoggedStage({name, command = process.execPath, args, cwd = repoRoot,
  logPath, stages, targetMs = 600000, run = spawnSync, now = Date.now}) {
  mkdirSync(dirname(logPath), {recursive: true})
  const started = now(), fd = openSync(logPath, 'w')
  let result
  try { result = run(command, args, {cwd, stdio: ['ignore', fd, fd]}) }
  catch (error) { result = {status: null, error} }
  finally { closeSync(fd) }
  const durationMs = now() - started
  const stage = {name, startedAt: new Date(started).toISOString(), durationMs,
    status: result.status === 0 && !result.error ? 'PASS' : 'FAIL', exitCode: result.status,
    targetMs, overTarget: durationMs > targetMs, softTimeoutExceeded: durationMs > targetMs,
    logPath, command: [command, ...args]}
  if (result.error) { stage.error = result.error.message; appendFileSync(logPath, '\n' + stage.error) }
  stages.push(stage)
  assert.equal(stage.status, 'PASS', name + ' failed; full log: ' + logPath)
  return stage
}

export function compileCached({entries, dir, common, root = repoRoot, force = false,
  compile = (entry, stages) => runLoggedStage({name: 'compile-' + entry.name,
    args: ['examples/football/gsts-win.mjs', '--config', entry.config, '--noinject'],
    cwd: root, logPath: join(dir, 'compile-' + entry.name + '.log'), stages}),
  validate, stages = []}) {
  const cachePath = join(dir, 'compile-cache.json')
  let cache = {version: 1, entries: {}}
  if (existsSync(cachePath)) {
    try { cache = JSON.parse(readFileSync(cachePath, 'utf8')) } catch { /* corrupt cache is a cold miss */ }
  }
  if (cache.version !== 1 || !cache.entries) cache = {version: 1, entries: {}}
  const results = []
  for (const entry of entries) {
    const dependencies = namedHash(dependencyFiles([entry.entry, entry.config], root), root)
    const fingerprint = sha(JSON.stringify({version: 1, id: entry.id, common, dependencies}))
    const old = cache.entries[entry.name]
    const reusable = !force && old?.fingerprint === fingerprint && existsSync(entry.output) &&
      sha(readFileSync(entry.output)) === old.giaSha256
    if (!reusable) {
      const before = existsSync(entry.output) ? statSync(entry.output, {bigint: true}) : undefined
      compile(entry, stages)
      assert(existsSync(entry.output), 'compiler produced no GIA: ' + entry.name)
      const after = statSync(entry.output, {bigint: true})
      assert(!before || before.mtimeNs !== after.mtimeNs || before.ctimeNs !== after.ctimeNs,
        'compiler did not refresh GIA: ' + entry.name)
      validate(entry)
      // Refuse to promote a proof if an input changed while the compiler ran.
      assert.deepEqual(namedHash(dependencyFiles([entry.entry, entry.config], root), root), dependencies,
        'dependencies changed during compilation: ' + entry.name)
      cache.entries[entry.name] = {fingerprint, giaSha256: sha(readFileSync(entry.output)),
        dependencies, compiledAt: new Date().toISOString()}
      json(cachePath, cache) // Keep successful earlier entries if a later entry fails.
    }
    results.push({id: entry.id, name: entry.name, status: reusable ? 'REUSED' : 'COMPILED',
      fingerprint, giaSha256: cache.entries[entry.name].giaSha256, dependencies})
  }
  return results
}

export async function prepareCandidate(args = process.argv.slice(2)) {
assert(!args.includes('--build'), 'Use run-latency-candidate.mjs --build so build precedes all dist reads')
const {createInjector} = await import('../../../dist/src/injector/index.js')
const {loadGiaProto} = await import('../../../dist/src/injector/proto.js')
const {applyEntityCustomVariableDeclarations} = await import('../../../dist/src/cli/gil_custom_variables.js')
const {parseWireMessage, emitWireMessage} = await import('../../../dist/src/cli/static_assembly/wire.js')
const {buildGilFile} = await import('../../../dist/src/cli/assets_skill_variables.js')
const {loadDocument, buildReport} = await import('../../../dist/tools/parse-gil-node-graph.js')
const {DEFAULT_IMPL_GRAPH_ID_OFFSET} = await import('../../../dist/src/compiler/ir_to_gia_transform/build_composite_definition.js')

const dir = resolve(args.find(a => !a.startsWith('--')) ?? 'examples/football/evidence/latency-20261201')
const source = resolve('examples/football/evidence/session-3560-20261201/Save.gil')
const sourceSha256 = 'd15672e6748b0d57edc334db5ed60808c7f15db5784cd3aaf760224fa35ab218'
const output = join(dir, 'latency.candidate.gil')
mkdirSync(dir, {recursive: true})
const original = readFileSync(source)
assert.equal(sha(original), sourceSha256, '3560 immutable map snapshot changed')
const entries = [[1082130436, 'kit-loop'], [1073741826, 'kit-listen'], [1073741828, 'kit-render']]
const descriptors = entries.map(([id, name]) => ({id, name,
  entry: resolve('examples/football/src-fb3', name + '.ts'),
  output: resolve('examples/football/dist-fb3/src-fb3', name + '.gia'),
  config: resolve(`examples/football/gsts.kit3-${name.slice(4)}-inject.config.ts`)}))
const stages = [], started = Date.now()
let failure
try {
  const allDependencies = [...new Set(descriptors.flatMap(e => dependencyFiles([e.entry, e.config])))]
  const reservations = checkReservations(loadDocument(source),
    compositeReservations(allDependencies.filter(p => portable(p).includes('/examples/')), DEFAULT_IMPL_GRAPH_ID_OFFSET))
  json(join(dir, 'precompile-inventory.json'), {status: 'PASS', source, sourceSha256, reservations,
    scope: 'all source main graph / composite definition / implementation IDs, including signal definitions'})
  stages.push({name: 'precompile-inventory', status: 'PASS', durationMs: Date.now() - started})
  const liveMap = join(process.env.GSTS_LOCALLOW_DIR ?? join(process.env.USERPROFILE, 'AppData/LocalLow'),
    'miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741827/1073741827.gil')
  const runtime = namedHash([...treeFiles(resolve('dist/src')),
    ...['package.json', 'package-lock.json', 'bin/gsts.mjs', 'examples/football/gsts-win.mjs',
      'examples/football/scripts/prepare-latency-candidate.mjs',
      'tsconfig.tsx.json', 'dist/tools/parse-gil-node-graph.js'].map(p => resolve(p))], repoRoot)
  const common = {node: process.version, platform: process.platform, arch: process.arch,
    sourceSha256, signalMapSha256: sha(readFileSync(liveMap)), runtimeSha256: sha(JSON.stringify(runtime)),
    environment: compilerEnvironment()}
  const validate = entry => {
    const report = buildReport(loadDocument(entry.output), {graph: String(entry.id), depth: 0, maxItems: 0, maxPins: 0})
    assert.equal(report.status, 'parsed', 'compiled GIA missing target: ' + entry.name)
    assert(report.graph.node_count > 0 && report.graph.node_count < 2000, 'compiled GIA node budget: ' + entry.name)
  }
  // --compile is retained for compatibility; all preparation now validates an
  // incremental compilation proof, including direct calls without that flag.
  const compileResults = compileCached({entries: descriptors, dir, common,
    force: args.includes('--force'), validate, stages})
  assert.equal(sha(readFileSync(liveMap)), common.signalMapSha256, 'compiler signal map changed during preparation')
  assert.deepEqual(namedHash(runtime.map(item => resolve(repoRoot, item.path)), repoRoot), runtime,
    'compiler runtime changed during preparation; finish build before compiling')
  assert.deepEqual(compilerEnvironment(), common.environment, 'compiler environment changed during preparation')
  json(join(dir, 'compile-inputs.json'), {common, runtime, entries: compileResults})
const assemblyStarted = Date.now()
let bytes = original
const inputs = []
for (const [id, name] of entries) {
  const path = resolve('examples/football/dist-fb3/src-fb3', name + '.gia')
  const gia = readFileSync(path)
  bytes = Buffer.from(createInjector({lang: 'en'}).injectBytes({gilBytes: bytes, giaBytes: gia, targetId: id}).bytes)
  inputs.push({id, path, sha256: sha(gia)})
}
// The injector imports each GIA's dependencies too. Retain every existing
// composite wrapper verbatim, including editor-normalized default pins. Only the
// new latency composite and the three explicit main graphs belong to this change.
const proto = loadGiaProto(), defMessage = proto.root.lookupType('CompositeDef')
const fields = b => { const f = parseWireMessage(b); assert(f); return f }
function wrapperKey(field) {
  if (![2, 4].includes(field.number) || field.wire !== 2) return null
  const inner = fields(field.value).find(f => f.number === 1 && f.wire === 2)
  assert(inner, 'composite wrapper missing body')
  const msg = field.number === 2 ? defMessage.decode(inner.value) : proto.nodeGraphMessage.decode(inner.value)
  const id = field.number === 2 ? Number(msg.id?.genericId?.id ?? msg.id?.concreteId?.id) : Number(msg.id?.id)
  assert(Number.isFinite(id))
  return field.number + ':' + id
}
const retained = new Map()
for (const root of fields(original.subarray(20, -4)).filter(f => f.number === 10)) {
  for (const f of fields(root.value)) {
    const key = wrapperKey(f)
    if (key) { assert(!retained.has(key), 'duplicate source wrapper: ' + key); retained.set(key, f) }
  }
}
const nextRoots = fields(bytes.subarray(20, -4)).map(root => root.number !== 10 ? root : {
  ...root, value: emitWireMessage(fields(root.value).map(f => retained.get(wrapperKey(f)) ?? f))
})
bytes = Buffer.from(buildGilFile(original, emitWireMessage(nextRoots)))
writeFileSync(output, bytes)
const variables = [
  {name: 'fb_lr_tick', type: 'int', initialValue: 0n},
  {name: 'fb_lr_time', type: 'float', initialValue: -1},
  {name: 'fb_lr_reset', type: 'int', initialValue: 0n}
]
bytes = Buffer.from(applyEntityCustomVariableDeclarations({gilPath: output, entityId: 1077936163, declarations: variables}).bytes)
writeFileSync(output, bytes)
const roots = b => {
  const m = new Map()
  for (const f of parseWireMessage(b.subarray(20, -4))) {
    const a = m.get(f.number) ?? []; a.push(f); m.set(f.number, a)
  }
  return m
}
const a = roots(original), b = roots(bytes)
const stringify = x => JSON.stringify(x, (_, v) => typeof v === 'bigint' ? String(v) : v)
const changedRoots = [...new Set([...a.keys(), ...b.keys()])].filter(k => stringify(a.get(k)) !== stringify(b.get(k)))
assert(changedRoots.every(k => [5, 10].includes(k)), 'unrelated root changed')
const sources = ['kit-loop.ts', 'kit-listen.ts', 'kit-render.ts', 'latency-render.ts', 'fb-composites.ts']
  .map(name => { const path = resolve('examples/football/src-fb3', name); return {path, sha256: sha(readFileSync(path))} })
const manifest = {source, sourceSha256, output, sha256: sha(bytes), bytes: bytes.length, inputs, sources, variables,
  changedRoots, cadence: {physics: 1 / 15, regularSend: .18, fallbackRender: .18, duration: .22},
  changes: ['interaction states publish in the applying step', 'accepted packets render immediately',
    'bounded velocity feed-forward and shared packet/timer deduplication'],
  preserved: 'physics parameters, force/panel graphs, models, mounts, UI/Lua and root12 timers',
  structuralOnly: true, deployed: false, gameVerified: false}
writeFileSync(join(dir, 'candidate-manifest.json'), JSON.stringify(manifest, (_, v) => typeof v === 'bigint' ? String(v) : v, 2) + '\n', 'utf8')
stages.push({name: 'assemble-candidate', status: 'PASS', durationMs: Date.now() - assemblyStarted})
console.log(JSON.stringify({status: 'PREPARED', output, sha256: manifest.sha256, bytes: bytes.length,
  entries: compileResults.map(({name, status}) => ({name, status})), changedRoots}))
return manifest
} catch (error) {
  failure = error.message
  throw error
} finally {
  const durationMs = Date.now() - started
  json(join(dir, 'prepare-stages.json'), {status: failure ? 'FAIL' : 'PASS', error: failure,
    durationMs, targetMs: 600000,
    overTarget: durationMs > 600000, softTimeoutExceeded: durationMs > 600000, stages})
}
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  process.chdir(repoRoot)
  prepareCandidate().catch(error => { console.error(error.message); process.exitCode = 1 })
}
