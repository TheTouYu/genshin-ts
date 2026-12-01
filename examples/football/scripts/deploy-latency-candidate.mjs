// @status: active (2026-12-01; SHA-locked Save/Temp deployment, explicit --write)
import assert from 'node:assert/strict'
import {readFileSync, writeFileSync, copyFileSync, mkdirSync, renameSync, existsSync} from 'node:fs'
import {join, resolve, dirname} from 'node:path'
import {createHash} from 'node:crypto'
import {spawnSync} from 'node:child_process'
import {fileURLToPath, pathToFileURL} from 'node:url'

// All mutation follows the current candidate verification and a final live SHA check.
export function withVerifiedCandidate(verify, write) {
  verify()
  return write()
}

export function main() {
const repo = fileURLToPath(new URL('../../../', import.meta.url))

const dir = resolve(process.argv[2] ?? 'examples/football/evidence/latency-20261201')
const manifest = JSON.parse(readFileSync(join(dir, 'candidate-manifest.json'), 'utf8'))
const verified = JSON.parse(readFileSync(join(dir, 'candidate-verification.json'), 'utf8'))
const sha = bytes => createHash('sha256').update(bytes).digest('hex')
assert.equal(verified.status, 'PASS')
assert.equal(verified.sha256, manifest.sha256)
const base = join(process.env.USERPROFILE, 'AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759')
const save = join(base, 'Beyond_Local_Save_Level/1073741827/1073741827.gil')
const temp = join(base, 'Temp/1073741827.gil')
const candidate = readFileSync(manifest.output)
assert.equal(sha(candidate), manifest.sha256)
for (const entry of manifest.sources) assert.equal(sha(readFileSync(entry.path)), entry.sha256)
const originals = [save, temp].map(path => ({path, bytes: readFileSync(path)}))
for (const item of originals) assert.equal(sha(item.bytes), manifest.sourceSha256,
  'Live map changed; rebuild from the current map before writing')
const stamp = new Date().toISOString().replace(/[:.]/g, '-')
const backup = join(dirname(save), '.gsts/backups/football-latency-' + stamp)
const report = {
  status: 'PREVIEW', mapId: 1073741827, save, temp, backup,
  sourceSha256: manifest.sourceSha256, candidateSha256: manifest.sha256,
  bytes: candidate.length, changes: manifest.changes,
  preserved: manifest.preserved, cadence: manifest.cadence,
  authorization: '2026-12-01 user: 完成了直接写入地图，通知我游玩测试',
  originals: originals.map(item => ({path: item.path, sha256: sha(item.bytes)})),
  gameVerified: false
}
if (!process.argv.includes('--write')) {
  console.log(JSON.stringify(report, null, 2))
  process.exit(0)
}
return withVerifiedCandidate(() => {
  const result = spawnSync(process.execPath, ['examples/football/scripts/verify-latency-candidate.mjs', dir],
    {cwd: repo, encoding: 'utf8', maxBuffer: 16e6})
  writeFileSync(join(dir, 'deployment-preflight.log'), (result.stdout ?? '') + (result.stderr ?? ''), 'utf8')
  assert.equal(result.status, 0, 'candidate dependencies or cached verification failed; game files were not written')
  assert.equal(sha(readFileSync(manifest.output)), manifest.sha256, 'candidate changed during preflight')
  assert.deepEqual(JSON.parse(readFileSync(join(dir, 'candidate-manifest.json'), 'utf8')), manifest, 'manifest changed during preflight')
  for (const item of originals) assert.equal(sha(readFileSync(item.path)), sha(item.bytes), 'Live map changed during preflight')
}, () => {
mkdirSync(backup, {recursive: true})
for (const [index, item] of originals.entries()) {
  const path = join(backup, index ? 'Temp.gil' : 'Save.gil')
  copyFileSync(item.path, path)
  assert.equal(sha(readFileSync(path)), sha(item.bytes))
}
for (const item of originals) assert.equal(sha(readFileSync(item.path)), sha(item.bytes),
  'Live map changed during backup')
writeFileSync(join(backup, 'manifest.json'), JSON.stringify(report, null, 2) + '\n', 'utf8')
for (const path of [save, temp]) {
  const staging = path + '.football-latency-' + stamp + '.staging'
  assert(!existsSync(staging))
  writeFileSync(staging, candidate)
  assert.equal(sha(readFileSync(staging)), manifest.sha256)
  renameSync(staging, path)
}
for (const path of [save, temp]) assert.equal(sha(readFileSync(path)), manifest.sha256)
report.status = 'WRITTEN-AWAITING-READBACK'
writeFileSync(join(dir, 'deployment-manifest.json'), JSON.stringify(report, null, 2) + '\n', 'utf8')
for (const [name, args] of [
  ['deployment-readback', ['examples/football/scripts/verify-latency-candidate.mjs', dir, '--actual', save, '--temp', temp]]
]) {
  const result = spawnSync(process.execPath, args, {cwd: repo, encoding: 'utf8', maxBuffer: 16e6})
  writeFileSync(join(dir, name + '.log'), (result.stdout ?? '') + (result.stderr ?? ''), 'utf8')
  assert.equal(result.status, 0, name + ' failed; backups: ' + backup)
}
report.status = 'DEPLOYED-STRUCTURE-VERIFIED'
report.requires = 'Reload map before playing or saving; input response and multiplayer visuals require playtest'
writeFileSync(join(dir, 'deployment-manifest.json'), JSON.stringify(report, null, 2) + '\n', 'utf8')
console.log(JSON.stringify(report, null, 2))
return report
})
}
if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) main()
