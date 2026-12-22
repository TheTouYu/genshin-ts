// Only operate on an existing isolated copy in workspace/tetris/.scratch.
// Usage: node server-v14/tools/prepare-room.mjs <copy/BeyondLocal> <expected-sha256>
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { readFileSync, realpathSync, statSync } from 'node:fs'
import { join, resolve, sep } from 'node:path'
import { fileURLToPath } from 'node:url'
import { fields, prefix } from '../src/shared/fields.ts'

const workspace = fileURLToPath(new URL('../../', import.meta.url))
const scratch = realpathSync(join(workspace, '.scratch'))
const root = realpathSync(process.argv[2])
const entity = '1094713345'
const gil = join(root, '110170759/Beyond_Local_Save_Level/1073741834/1073741834.gil')
const temp = join(root, '110170759/Temp/1073741834.gil')
for (const p of [gil, temp]) {
  assert(root.startsWith(scratch + sep) && realpathSync(p) === p && statSync(p).nlink === 1,
    'Expected private, non-linked Save and Temp copies below .scratch')
}
assert(readFileSync(gil).equals(readFileSync(temp)), 'Save and Temp differ before migration')
const hash = () => createHash('sha256').update(readFileSync(gil)).digest('hex')
assert.equal(hash(), process.argv[3], 'candidate has changed')
const cli = (...args) => execFileSync(process.execPath,
  [resolve(workspace, '../../dist/src/cli/gsts.js'), ...args, '--gil', gil],
  { encoding: 'utf8', env: { ...process.env, GSTS_BEYOND_LOCAL_ROOT: root } })
const vars = () => JSON.parse(cli('assets:level-variables', 'list', '--format', 'json')).variables
const mounts = () => cli('assets:mounts', 'list')
const before = mounts()
for (const [id, name] of [[1073741825, 'graph'], [1073741826, 'run'], [1073741827, 'lobby']]) {
  assert(before.split(/\r?\n/).includes(`graph=${id} name=_GSTS_${name}`))
}
const line = text => text.split(/\r?\n/).find(s => s.startsWith(`target=${entity} kind=entity graphs=`))
assert.equal(line(before), `target=${entity} kind=entity graphs=1073741825,1073741827,1073741826`)
assert(!before.includes('1073741828') && !before.includes('_GSTS_room_tick'))
const existing = vars()
assert(!existing.some(v => v.name.startsWith(prefix)), 'tr14_* already exists; do not overwrite')
const create = ['assets:node-graphs', 'create', '--name', '_GSTS_room_tick']
assert.match(cli(...create), /graphId=1073741828 name=_GSTS_room_tick /)
assert.equal(hash(), process.argv[3])
cli(...create, '--write')
assert.match(mounts(), /graph=1073741828 name=_GSTS_room_tick\s/)
cli('assets:custom-variables', '--config', join(workspace, 'server-v14/gsts.config.ts'), '--entity', entity, '--vars',
  fields.map(key => `${prefix}${key}:int=0`).join(';'), '--write')
const after = vars()
assert.equal(after.length, existing.length + fields.length)
for (const v of existing) assert.deepEqual(after.find(x => x.name === v.name), v)
for (const key of fields) {
  const v = after.find(x => x.name === prefix + key)
  assert(v?.type === 'int' && v.value === 0, key)
}
cli('assets:mounts', 'attach', entity, '--graph', '1073741828', '--write')
assert.equal(line(mounts()), line(before) + ',1073741828')
console.log(`Isolated copy: mounted _GSTS_room_tick, added ${fields.length} int fields, sha256=${hash()}`)
