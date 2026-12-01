// @status: active (2026-12-01; dependency cache and stage failure regression)
import assert from 'node:assert/strict'
import {test} from 'node:test'
import {mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync, rmSync} from 'node:fs'
import {join, resolve} from 'node:path'
import {tmpdir} from 'node:os'
import {compileCached, dependencyFiles, compositeReservations, checkReservations,
  runLoggedStage, compilerEnvironment} from '../../examples/football/scripts/prepare-latency-candidate.mjs'
import {runPipeline} from '../../examples/football/scripts/run-latency-candidate.mjs'

function fixture(t) {
  const root = mkdtempSync(join(tmpdir(), 'gsts-latency-pipeline-'))
  t.after(() => {
    assert(resolve(root).startsWith(resolve(tmpdir()) + '\\') ||
      resolve(root).startsWith(resolve(tmpdir()) + '/'))
    rmSync(root, {recursive: true, force: true})
  })
  const put = (name, text) => {
    mkdirSync(join(root, name, '..'), {recursive: true})
    writeFileSync(join(root, name), text, 'utf8')
  }
  put('tsconfig.json', JSON.stringify({compilerOptions: {moduleResolution: 'bundler',
    module: 'esnext', baseUrl: '.', paths: {'fixture/*': ['./src/*']}}}))
  put('src/deep.ts', 'export const n=1\n')
  put('src/shared.ts', "export {n} from 'fixture/deep'\n")
  put('loop.ts', 'export const loop=1\n')
  for (const name of ['listen', 'render']) put(name + '.ts', "import {n} from './src/shared.js'\nexport {n}\n")
  const entries = ['loop', 'listen', 'render'].map((name, i) => {
    put(name + '.config.ts', 'export default {}\n')
    return {name, id: i + 1, entry: join(root, name + '.ts'),
      config: join(root, name + '.config.ts'), output: join(root, name + '.gia')}
  })
  let generation = 0
  const calls = [], compile = entry => {
    calls.push(entry.name)
    put(entry.name + '.gia', 'graph:' + entry.name + ':' + ++generation)
  }
  const run = (extra = {}) => compileCached({entries, dir: root, root,
    common: {runtime: 'v1', signalMap: 'map1'}, compile,
    validate: entry => assert(readFileSync(entry.output, 'utf8').startsWith('graph:')), ...extra})
  return {root, put, entries, calls, compile, run}
}

test('unchanged inputs reuse; recursive alias/export dependency only rebuilds consumers', t => {
  const f = fixture(t)
  assert(dependencyFiles([f.entries[1].entry], f.root).includes(join(f.root, 'src/deep.ts')))
  assert.deepEqual(f.run().map(x => x.status), ['COMPILED', 'COMPILED', 'COMPILED'])
  f.calls.length = 0
  assert.deepEqual(f.run().map(x => x.status), ['REUSED', 'REUSED', 'REUSED'])
  assert.deepEqual(f.calls, [])
  f.put('src/deep.ts', 'export const n=2\n')
  assert.deepEqual(f.run().map(x => x.status), ['REUSED', 'COMPILED', 'COMPILED'])
  assert.deepEqual(f.calls, ['listen', 'render'])
  f.calls.length = 0
  f.put('loop.config.ts', 'export default {changed:true}\n')
  f.run()
  assert.deepEqual(f.calls, ['loop'])
})

test('runtime/signal versions invalidate all entries; corrupt GIA rebuilds only its owner', t => {
  const f = fixture(t)
  f.run(); f.calls.length = 0
  f.put('listen.gia', 'corrupt')
  f.run()
  assert.deepEqual(f.calls, ['listen'])
  f.calls.length = 0
  f.run({common: {runtime: 'v2', signalMap: 'map1'}})
  assert.deepEqual(f.calls, ['loop', 'listen', 'render'])
  f.calls.length = 0
  f.run({common: {runtime: 'v2', signalMap: 'map2'}})
  assert.deepEqual(f.calls, ['loop', 'listen', 'render'])
  f.calls.length = 0
  f.run({common: {runtime: 'v2', signalMap: 'map2'}, force: true})
  assert.deepEqual(f.calls, ['loop', 'listen', 'render'])
})

test('entry failure preserves earlier success; unchanged stale output is never promoted', t => {
  const f = fixture(t)
  assert.throws(() => f.run({compile: entry => {
    if (entry.name === 'listen') throw Error('expected compiler failure')
    f.compile(entry)
  }}), /expected compiler failure/)
  const cache = JSON.parse(readFileSync(join(f.root, 'compile-cache.json')))
  assert.deepEqual(Object.keys(cache.entries), ['loop'])
  f.calls.length = 0
  f.run()
  assert.deepEqual(f.calls, ['listen', 'render'])
  f.put('loop.ts', 'export const loop=2\n')
  assert.throws(() => f.run({compile: () => {}}), /did not refresh GIA/)
})

test('input mutation during compilation rejects the proof', t => {
  const f = fixture(t)
  assert.throws(() => f.run({compile: entry => {
    f.compile(entry); f.put('loop.ts', 'export const loop=99\n')
  }}), /dependencies changed during compilation/)
  assert.equal(existsSync(join(f.root, 'compile-cache.json')), false)
})

test('actual esbuild selection and inherited TSX content invalidate compile proofs', t => {
  const f = fixture(t)
  f.put('node_modules/esbuild/package.json', JSON.stringify({version: '1.2.3'}))
  f.put('node_modules/.cache/gsts/esbuild-win32-x64-1.2.3/esbuild.exe', 'default-binary')
  f.put('alternate-esbuild.exe', 'alternate-binary')
  f.put('override-tsconfig.json', '{}')
  const base = compilerEnvironment(f.root, {})
  assert.match(base.esbuild.path, /esbuild-win32-x64-1\.2\.3/)
  const env = {ESBUILD_BINARY_PATH: join(f.root, 'alternate-esbuild.exe'),
    TSX_TSCONFIG_PATH: 'override-tsconfig.json'}
  const override = compilerEnvironment(f.root, env)
  assert.notEqual(override.esbuild.sha256, base.esbuild.sha256)
  const run = environment => f.run({common: {runtime: 'v1', environment}})
  run(base); f.calls.length = 0
  run(override)
  assert.deepEqual(f.calls, ['loop', 'listen', 'render'])
  f.calls.length = 0
  f.put('override-tsconfig.json', '{"compilerOptions":{"strict":true}}')
  run(compilerEnvironment(f.root, env))
  assert.deepEqual(f.calls, ['loop', 'listen', 'render'])
  f.calls.length = 0
  f.put('alternate-esbuild.exe', 'same-path-changed-compiler')
  run(compilerEnvironment(f.root, env))
  assert.deepEqual(f.calls, ['loop', 'listen', 'render'])
})

test('source composite ID colliding with an existing signal fails before compilation', t => {
  const f = fixture(t)
  f.put('new.ts', "export const c=g.defineComposite('fb_latency_render',{id:1610700053,build:()=>{}})\n")
  const reservation = compositeReservations([join(f.root, 'new.ts')], 10000)
  const doc = {defsById: new Map([[1610700053, {name: '发送信号'}]]),
    implGraphsById: new Map(), graphsById: new Map()}
  assert.throws(() => checkReservations(doc, reservation), /composite\/signal ID collision: 1610700053/)
  f.put('new.ts', "export const c=g.defineComposite('fb_latency_render',{id:1610700056,build:()=>{}})\n")
  assert.equal(checkReservations(doc, compositeReservations([join(f.root, 'new.ts')], 10000)).length, 1)
})

test('real stage logs are complete, failure is recorded, and soft timeout only flags', t => {
  const f = fixture(t), stages = [], times = [1000, 1020]
  runLoggedStage({name: 'large-log', cwd: f.root, args: ['-e', "process.stdout.write('x'.repeat(65536))"],
    stages, logPath: join(f.root, 'large.log'), targetMs: 10, now: () => times.shift()})
  assert.equal(readFileSync(join(f.root, 'large.log')).length, 65536)
  assert.equal(stages[0].softTimeoutExceeded, true)
  assert.equal(stages[0].status, 'PASS')
  assert.throws(() => runLoggedStage({name: 'expected-failure', cwd: f.root,
    args: ['-e', "console.error('failure-detail');process.exit(17)"], stages,
    logPath: join(f.root, 'failed.log')}), /expected-failure failed/)
  assert.equal(stages[1].exitCode, 17)
  assert.match(readFileSync(join(f.root, 'failed.log'), 'utf8'), /failure-detail/)
})

test('one-command order starts build before preparation; stage failure blocks all later work', t => {
  const f = fixture(t), calls = []
  const execute = ({name, stages}) => {
    calls.push(name); stages.push({name, status: 'PASS'})
    if (name === 'prepare') f.put('candidate-manifest.json', JSON.stringify({sha256: 'fixture', bytes: 42}))
    if (name === 'verify') f.put('candidate-verification.json', JSON.stringify({status: 'PASS'}))
  }
  const report = runPipeline({dir: f.root, build: true, execute})
  assert.deepEqual(calls, ['build', 'prepare', 'verify'])
  assert.equal(report.status, 'CANDIDATE-VERIFIED')
  calls.length = 0
  assert.throws(() => runPipeline({dir: f.root, build: true, execute: ({name}) => {
    calls.push(name); throw Error('build rejected')
  }}), /build rejected/)
  assert.deepEqual(calls, ['build'])
  assert.equal(JSON.parse(readFileSync(join(f.root, 'pipeline-report.json'))).status, 'FAIL')
  assert.throws(() => runPipeline({dir: f.root, writeDocs: true, execute}), /requires --write/)
})

test('deployment rejects missing or malformed release context before any stages', t => {
  const f = fixture(t), calls = []
  const dir = join(f.root, 'evidence')
  const execute = ({name}) => calls.push(name)
  assert.throws(() => runPipeline({dir, root: f.root, write: true, execute}), /release-context/)
  assert.deepEqual(calls, [])
  f.put('evidence/release-context.json', '{}')
  assert.throws(() => runPipeline({dir, root: f.root, write: true, execute}), /ticket/i)
  assert.deepEqual(calls, [])
})
