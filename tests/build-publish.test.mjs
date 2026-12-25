import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import ts from 'typescript'
import { explicitFiles, publish, renameWithRetry } from '../scripts/build-publish.mjs'
import { checkPaths } from '../scripts/check-windows-paths.mjs'

test('Windows rejects alias, directory, file, device and stream collisions', () => {
  for (const paths of [['a/J.as', 'a/j.as'], ['A/q', 'a/r'], ['a', 'A/r'], ['17-4:3'], ['CON.txt'], ['x.']]) {
    assert.ok(checkPaths(paths).length)
  }
  assert.deepEqual(checkPaths(['a/upper-J.as', 'a/lower-j.as', '17-4x3.json']), [])
})

test('TS18003 explicit inputs equal the JSONC compiler config, including excludes', async () => {
  const root = process.cwd()
  const config = path.join(root, 'tsconfig.json')
  const normal = ts.getParsedCommandLineOfConfigFile(config, {}, {
    ...ts.sys, onUnRecoverableConfigFileDiagnostic: e => assert.fail(e.messageText)
  })
  const fallback = await explicitFiles(root)
  const list = files => files.map(f => path.resolve(f)).sort()
  assert.deepEqual(list(fallback), list(normal.fileNames))
  assert.ok(fallback.length > 100)
})

test('transient Windows sharing violation is retried', () => {
  let tries = 0
  renameWithRetry('stage', 'published', () => {
    if (++tries === 1) throw Object.assign(new Error('locked'), { code: 'EBUSY' })
  })
  assert.equal(tries, 2)
})

for (const failAt of ['locked', 'sentinel', 'publish', 'cache', 'success']) {
  test('build publication: ' + failAt, t => {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'gsts-publish-'))
    t.after(() => fs.rmSync(root, { recursive: true, force: true }))
    const dist = path.join(root, 'dist'), tmp = path.join(root, 'dist.tmp')
    const committed = path.join(root, 'info'), staged = path.join(root, 'info.tmp')
    const file = 'src/cli/gsts.js'
    for (const dir of [dist, tmp]) {
      fs.mkdirSync(path.join(dir, 'src/cli/client_ui'), { recursive: true })
      fs.writeFileSync(path.join(dir, file), dir === dist ? 'old' : 'new')
      if (dir === dist || failAt !== 'sentinel') fs.writeFileSync(path.join(dir, 'src/cli/client_ui/gia_proto.proto'), 'schema')
    }
    fs.writeFileSync(committed, 'old')
    fs.writeFileSync(staged, 'new')
    const run = () => publish({ dist, tmp, committed, staged }, (a, b) => {
      if ((a === dist && failAt === 'locked') || (a === tmp && failAt === 'publish') ||
          (a === staged && failAt === 'cache')) throw new Error('blocked')
      fs.renameSync(a, b)
    })
    if (failAt === 'success') run()
    else assert.throws(run, /blocked|ENOENT/)
    const expected = failAt === 'success' ? 'new' : 'old'
    assert.equal(fs.readFileSync(path.join(dist, file), 'utf8'), expected)
    if (fs.existsSync(committed)) assert.equal(fs.readFileSync(committed, 'utf8'), expected)
    assert.ok(!fs.existsSync(dist + '.previous'))
  })
}
