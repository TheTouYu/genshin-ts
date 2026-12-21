import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

import {
  readStructDefs,
  readStructFolderEntries,
  rebuildGil
} from '../../../../../dist/src/cli/gil_structs.js'
import {
  emitWireMessage as emit,
  parseWireMessage as read
} from '../../../../../dist/src/cli/static_assembly/wire.js'

const here = path.dirname(fileURLToPath(import.meta.url)),
  root = path.resolve(here, '../../../../..'),
  scratch = path.resolve(here, '../../../.scratch')
const ref = path.join(
  root,
  '.scratch/editor-incremental-evidence/2026-09-16-struct16/raw/save-enabled.gil'
)
const digest = (b) => createHash('sha256').update(b).digest('hex')
const all = (items, num) => items.filter((x) => x.number === num)
function single(items, num) {
  const a = all(items, num)
  assert.equal(a.length, 1, 'field ' + num)
  return a[0]
}
function sub(items, num) {
  return read(single(items, num).value)
}
const vi = (items, num) => single(items, num).value
function unpack(b) {
  assert.equal(b.readUInt32BE(0), b.length - 4)
  assert.equal(b.readUInt32BE(16), b.length - 24)
  return read(b.subarray(20, -4))
}
const fixture = fs.readFileSync(ref)
assert.equal(digest(fixture), '1ff8d0767da59b964c66d03ea5fac702347576da46d050c1adc2afef827ff95d')
const golden = unpack(fixture)
const fields = [
  ['flags', 'int', 3],
  ['found', 'int', 3],
  ['read', 'int', 3],
  ['order', 'int', 3]
]
const chip = '1_chip_1'
const templates = (top) => all(sub(top, 31), 1)
const folder = (top, n) => {
  const recs = all(sub(top, 6), 1).filter((r) =>
    read(r.value).some((x) => x.number === 1 && x.value === n)
  )
  assert.equal(recs.length, 1)
  return recs[0]
}
const tab = (top, n) => sub(read(folder(top, n).value), 3)
const template = templates(golden)[0]
const templateId = vi(read(template.value), 1)
const donorType = vi(sub(sub(sub(read(template.value), 2), 2), 2), 2)
assert.equal(templateId, 1073741825)
assert.equal(donorType, 1077936132)
function replace(items, n, children) {
  single(items, n).value = emit(children)
}
function change(items, n, fn) {
  const s = sub(items, n)
  fn(s)
  replace(items, n, s)
}
function entry(type) {
  const it = read(template.value)
  change(it, 2, (p) => change(p, 2, (q) => change(q, 2, (k) => (single(k, 2).value = type))))
  return { ...template, value: emit(it) }
}
const sig = (arr) => digest(emit(arr))
function verify(data) {
  const top = unpack(data)
  const defs = readStructDefs(data).filter((d) => d.name === 'guide')
  assert.equal(defs.length, 1)
  const d = defs[0]
  assert(d.archived)
  assert.deepEqual(
    d.members.map((x) => [x.name, x.typeCode]),
    fields.map(([k, _, i]) => [k, i])
  )
  const folderEnt = readStructFolderEntries(data).filter((x) => x.structId === d.id)
  assert.equal(folderEnt.length, 1)
  assert.equal(folderEnt[0].folderId, 33)
  assert.equal(folderEnt[0].typeValue, 4600)
  const def = all(sub(top, 10), 6)
    .map((i) => read(i.value))
    .find((a) => vi(sub(a, 1), 1) === d.id)
  assert.equal(vi(sub(def, 1), 2), 2)
  assert.equal(sig(sub(def, 1)), sig(sub(def, 2)))
  assert.equal(sig(templates(top)), sig([entry(d.id)]))
  assert.equal(sig(tab(top, 31)), sig(tab(golden, 31)))
  const t = sub(read(templates(top)[0].value), 2)
  assert.equal(vi(t, 1), 1)
  assert.equal(Buffer.from(vi(sub(t, 2), 4)).toString(), chip)
  assert.equal(vi(sub(t, 2), 3), 1)
  const mats = all(sub(top, 10), 2).filter((y) => Buffer.from(y.value).includes('guide'))
  assert.equal(mats.length, 9, 'materialized structure definitions')
  return {
    id: d.id,
    archived: d.archived,
    fields,
    templateId,
    chip,
    enabled: true,
    composites: mats.length,
    bytes: data.length,
    sha256: digest(data)
  }
}
function safe(f, exists = true) {
  const p = path.resolve(f)
  assert(
    p.endsWith('.gil') && p.toLowerCase().startsWith(scratch.toLowerCase() + path.sep),
    'scratch only'
  )
  const check = exists ? p : path.dirname(p)
  assert.equal(fs.realpathSync.native(check).toLowerCase(), check.toLowerCase())
  if (exists) assert.equal(fs.lstatSync(check).nlink, 1)
  else assert(!fs.existsSync(p))
  return p
}
function make(from, to) {
  const input = safe(from),
    target = safe(to, false)
  const original = fs.readFileSync(input),
    old = unpack(original)
  assert.equal(readStructDefs(original).length, 0, 'preserve existing structures')
  assert.equal(templates(old).length, 0, 'preserve old templates')
  assert.equal(all(tab(old, 31), 5).length, 0)
  const tmp = fs.mkdtempSync(path.join(scratch, 'guide-stage-')),
    cliOut = path.join(tmp, '1073741834.gil')
  const args = [
    'assets:structs',
    'create',
    '--archived',
    '--name',
    'guide',
    ...fields.flatMap(([k, t]) => ['--member', k + ':' + t]),
    '--gil',
    input,
    '--output',
    cliOut
  ]
  const run = (...args) =>
    execFileSync(process.execPath, [path.join(root, 'dist/src/cli/gsts.js'), ...args], {
      cwd: tmp,
      encoding: 'utf8'
    })
  fs.writeFileSync(path.join(tmp, 'cli.log'), run(...args), { flag: 'wx' })
  const created = fs.readFileSync(cliOut),
    top = unpack(created)
  const type = readStructDefs(created)[0].id
  change(top, 10, (items) => {
    const def = sub(items, 6)
    for (const n of [1, 2])
      change(def, n, (block) => {
        assert.equal(vi(block, 1), type)
        if (!all(block, 2).length) block.splice(1, 0, { number: 2, wire: 0, value: 2 })
        assert.equal(vi(block, 2), 2)
      })
    replace(items, 6, def)
    items.sort((a, b) => a.number - b.number)
  })
  const dest = folder(top, 31),
    src = folder(golden, 31)
  const clean = read(src.value)
  change(clean, 3, (t) => {
    const idx = t.findIndex((x) => x.number === 5)
    assert(idx >= 0)
    t.splice(idx, 1)
  })
  assert.equal(sig(read(dest.value)), sig(clean))
  change(top, 6, (entries) => {
    const s = entries.find(
      (x) => x.number === 1 && read(x.value).some((y) => y.number === 1 && y.value === 31)
    )
    s.value = src.value
  })
  change(top, 31, (items) => items.unshift(entry(type)))
  assert.equal(
    sig(top.filter((x) => ![6, 10, 31].includes(x.number))),
    sig(old.filter((x) => ![6, 10, 31].includes(x.number)))
  )
  assert.equal(sig(sub(top, 31).slice(1)), sig(sub(old, 31)))
  const appended = sub(top, 10)
  for (const k of new Set(sub(old, 10).map((x) => x.number))) {
    const expected = all(sub(old, 10), k)
    assert.equal(sig(all(appended, k).slice(0, expected.length)), sig(expected))
  }
  const built = Buffer.from(rebuildGil(original, emit(top)))
  verify(built)
  assert.equal(digest(original), digest(fs.readFileSync(input)))
  fs.writeFileSync(target, built, { flag: 'wx' })
  const report = verify(fs.readFileSync(target))
  const inspect = JSON.parse(
    run('assets:structs', 'inspect', '--name', 'guide', '--json', '--gil', target)
  )
  assert(inspect.archived)
  return { input: digest(original), output: target, changed: [6, 10, 31], ...report }
}
const [a, b] = process.argv.slice(2)
console.log(JSON.stringify(a === 'verify' ? verify(fs.readFileSync(b)) : make(a, b), null, 2))
