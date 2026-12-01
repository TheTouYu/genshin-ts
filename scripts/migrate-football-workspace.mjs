// @status: active (2026-12-02; non-destructive extraction, exact working-file hashes)
import fs from 'node:fs'
import path from 'node:path'
import {fileURLToPath} from 'node:url'
import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const target = path.resolve(process.argv[2] || path.join(root, '..', 'teyvat-football'))
if (target === root || target.startsWith(root + path.sep)) throw Error('Destination must be outside genshin-ts')
if (!fs.existsSync(path.join(target, '.agents/project.json'))) throw Error('Run bootstrap-game first')
const env = {...process.env}
for (const key of ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE']) delete env[key]
const scopes = ['examples/football', '.scratch/football-v2', 'docs/longtask',
  'docs/maintenance/retrospective-2026-12-01-football-efficiency.md',
  'docs/maintenance/retrospective-2026-11-30-football-delivery-time.md', 'PROGRESS-football-v3.md']
const files = new Set(execFileSync('git', ['ls-files', '-co', '--exclude-standard', '-z', '--', ...scopes],
  {cwd: root, env, encoding: 'utf8', maxBuffer: 20e6}).split('\0').filter(Boolean))
// Fixed candidate pipelines depend on these ignored immutable map snapshots.
for (const dir of ['examples/football/evidence/session-3560-20261201',
  'examples/football/evidence/session-3543-20261130', 'examples/football/dist-fb3']) {
  const visit = p => {
    if (!fs.existsSync(path.join(root, p))) return
    for (const entry of fs.readdirSync(path.join(root, p), {withFileTypes: true})) {
      const child = path.posix.join(p, entry.name)
      if (entry.isDirectory()) visit(child)
      else if (entry.isFile()) files.add(child)
    }
  }
  visit(dir)
}
const sha = p => createHash('sha256').update(fs.readFileSync(p)).digest('hex')
const manifest = []
for (const file of [...files].sort()) {
  const source = path.join(root, file), dest = path.join(target, file)
  if (!fs.existsSync(source) || !fs.statSync(source).isFile()) continue
  if (fs.existsSync(dest)) throw Error(`Refusing overwrite: ${dest}`)
  fs.mkdirSync(path.dirname(dest), {recursive: true})
  fs.copyFileSync(source, dest)
  const hash = sha(source)
  if (sha(dest) !== hash) throw Error(`Copy mismatch: ${file}`)
  manifest.push({path: file, bytes: fs.statSync(dest).size, sha256: hash})
}
fs.mkdirSync(path.join(target, 'docs/migration'), {recursive: true})
fs.writeFileSync(path.join(target, 'docs/migration/source-manifest.json'), JSON.stringify({
  sourceRepo: root, sourceHead: execFileSync('git', ['rev-parse', 'HEAD'], {cwd: root, env, encoding:'utf8'}).trim(),
  destination: target, copiedAt: new Date().toISOString(), files: manifest,
  verification: 'Every copied file SHA256 matched the live source working tree; source retained as archive'
}, null, 2) + '\n')
console.log(JSON.stringify({target, files: manifest.length, bytes: manifest.reduce((n,f)=>n+f.bytes,0), hashes:'PASS'}))
