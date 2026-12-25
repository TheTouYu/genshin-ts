import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { RootType } from '../src/cli/client_ui/proto.js'
import { applyGiaPackage, decodeGia, mountGuidsIn, checkRoot9Invariants } from '../src/cli/sim_import.js'
import { parseScriptRegistry } from '../src/cli/gil_scripts.js'
import { parseRoot9 } from '../ui/src/record.js'

const fixture = readFileSync('tests/fixtures/sim-import/container.gia')
const base = readFileSync('evidence/2026-10-29-server-control-group/raw/r3-layout.gil')
const startId = 1073742500
// Add synthetic script units without re-encoding the original UI wire or dropping unknown fields.
function bundle(paths: string[], duplicateId = false) {
  const graph = paths.map((filePath, i) => ({
    which: 69,
    script: { mapping: {
      id: duplicateId ? 1073742108 : 1073742200 + i,
      name: 'module' + i,
      filePath,
      source: 'local TPL_GUIDS = { prim = {1073742105, 1073742999} }\n-- prim = 1073742105\nreturn TPL_GUIDS'
    } }
  }))
  const units = RootType.encode(RootType.fromObject({ graph })).finish()
  const bytes = Buffer.concat([fixture.subarray(0, 20), units, fixture.subarray(20)])
  bytes.writeUInt32BE(bytes.length - 4, 0)
  bytes.writeUInt32BE(bytes.length - 24, 16)
  return bytes
}
const paths = ['lua/game-a/ui/panel.lua', 'lua/game-b/ui/panel.lua', 'lua\\other\\lib.lua']
const data = bundle(paths)
assert.equal(decodeGia(data).scripts[0].path, paths[0])
const out = applyGiaPackage(data, base, { startId })
assert.equal(out.scripts.length, 4)
assert.equal(out.script?.filePath, 'default_import_file/lua/main.lua')
assert.equal(new Set(out.scripts.map(s => s.guid)).size, 4)
assert.deepEqual(out.scripts.map(s => s.filePath), [...paths, 'lua/main.lua'].map(p =>
  'default_import_file/' + p.replace(/\\/g, '/')))
const registered = parseScriptRegistry(out.bytes.slice(20, -4))
for (const script of out.scripts) {
  const entry = registered.find(s => s.guid === script.guid)
  assert.equal(entry?.source, script.source)
  assert.equal(entry?.filePath, script.filePath)
}
assert.deepEqual(checkRoot9Invariants(out.bytes), [])
const node = parseRoot9(out.bytes).recordsById.get(out.nodeId)!
assert.deepEqual(mountGuidsIn(node.raw), [out.script!.guid], 'mount follows main, even when main is last')
assert.equal(out.remaps.length, 6)
assert.ok(out.scripts[0].source.includes('{1073742502, 1073742999}'))
assert.ok(out.scripts[0].source.includes('-- prim = 1073742105'))
assert.equal(applyGiaPackage(data, base, { startId, remapScript: false }).remaps.length, 0)
for (const path of ['../oops.lua', 'C:/oops.lua', '/oops.lua', 'NUL.lua', 'lua/Main.lua']) {
  assert.throws(() => applyGiaPackage(bundle([path]), base), /path/i)
}
assert.throws(() => applyGiaPackage(bundle(['lib.lua'], true), base), /duplicate script GUID/)
console.log('CLI sim:import multi-script registry, paths, mounts and template references passed')
