// @status: active (2026-11-30; independent isolated-GIL readback and focused replays)
import assert from 'node:assert/strict'
import {readFileSync, writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {resolve, join} from 'node:path'
import {spawnSync} from 'node:child_process'
import {loadDocument, buildReport} from '../../../dist/tools/parse-gil-node-graph.js'
import {parseWireMessage} from '../../../dist/src/cli/static_assembly/wire.js'
import {exportEntities} from '../../../dist/src/cli/gil_entities.js'
import {readEntityCustomVariables, decodeCustomVariableValue} from '../../../dist/src/cli/gil_custom_variables.js'

const dir = resolve(process.argv[2] ?? 'examples/football/evidence/session-3543-20261130')
const manifest = JSON.parse(readFileSync(join(dir, 'candidate-manifest.json'), 'utf8'))
const path = resolve(process.argv[3] ?? manifest.output)
const actual = process.argv.includes('--actual')
const sha = bytes => createHash('sha256').update(bytes).digest('hex')
const bytes = readFileSync(path), source = readFileSync(manifest.source)
assert.equal(sha(bytes), manifest.sha256)
assert.equal(sha(source), manifest.sourceSha256)
for (const entry of manifest.inputs) assert.equal(sha(readFileSync(entry.path)), entry.sha256)
const fields = b => parseWireMessage(b.subarray(20, -4))
for (const field of fields(source)) if (![5, 10].includes(field.number)) {
  assert.deepEqual(fields(bytes).filter(f => f.number === field.number),
    fields(source).filter(f => f.number === field.number), `unrelated root ${field.number}`)
}
assert.deepEqual(exportEntities(bytes), exportEntities(source), 'preserve all models, mounts and transforms')
const oldEntities = exportEntities(source)
for (const entity of oldEntities) {
  const oldVars = readEntityCustomVariables({gilPath:manifest.source, entityId:entity.id}).variables
  const newVars = readEntityCustomVariables({gilPath:path, entityId:entity.id}).variables
  assert.deepEqual(newVars.map(v=>v.name), oldVars.map(v=>v.name))
  for (const oldVar of oldVars) {
    const value = decodeCustomVariableValue(newVars.find(v=>v.name === oldVar.name))
    if (entity.id === 1077936163 && oldVar.name === 'fb_g') {
      assert(Math.abs(Number(value) - 9.8) < 1e-6)
    } else assert.deepEqual(value, decodeCustomVariableValue(oldVar), `${entity.id}:${oldVar.name}`)
  }
}
const doc = loadDocument(path), oldDoc = loadDocument(manifest.source), graphs = {}
const reports = []
for (const [id, name] of [[1082130436,'loop'],[1073741826,'listen'],[1073741828,'render'],[1073741835,'force'],[1073741834,'panel']]) {
  const report = buildReport(doc,{graph:String(id),depth:0,maxItems:9999,maxPins:0})
  writeFileSync(join(dir,'candidate-'+name+'.json'),JSON.stringify(report,null,2)+'\n')
  graphs[name] = report.graph.node_count
  assert(graphs[name] <= 2000)
  if (name === 'loop') assert.deepEqual(report.graph,
    buildReport(oldDoc,{graph:String(id),depth:0,maxItems:9999,maxPins:0}).graph, 'physics graph untouched')
  for (const n of report.graph.nodes) if (n.api === 'Query Entity by GUID') {
    const p = n.inputs.find(p=>p.index===0)
    if (!p.sources?.length) assert(Number(p.value?.id ?? p.value?.value?.id ?? p.value?.value) > 0,
      `empty GUID query ${name}:${n.index}`)
  }
  if (name === 'render') assert(!report.graph.nodes.some(n=>n.api === '复合:监听信号'))
  reports.push(report)
}
const drive = buildReport(doc,{composite:'fb_drive_ball',depth:0,maxItems:9999,maxPins:0})
writeFileSync(join(dir,'candidate-drive.json'),JSON.stringify(drive,null,2)+'\n')
assert.deepEqual(drive.target.interface.outflows.map(v=>v.name), ['done'])
reports.push(drive)
let edges = 0
for (const report of reports) {
  const ns = new Map(report.graph.nodes.map(n=>[n.index,n])), visiting = new Set(), done = new Set()
  function visit(id) {
    if (done.has(id)) return
    assert(!visiting.has(id), `execution cycle ${report.graph.id}:${id}`)
    visiting.add(id)
    const n = ns.get(id); assert(n)
    for (const p of n.pins.filter(p=>p.kind==='OutFlow')) {
      assert((p.connections?.length??0) <= 1, `duplicate successor ${report.graph.id}:${id}`)
      for (const c of p.connections??[]) { edges++; visit(c.id) }
    }
    for (const p of n.inputs) assert((p.sources?.length??0) <= 1, `multiple data sources ${id}`)
    visiting.delete(id); done.add(id)
  }
  for (const n of ns.values()) visit(n.index)
}
const checks = []
function run(name, args) {
  const r = spawnSync(process.execPath,args,{encoding:'utf8',maxBuffer:12e6})
  writeFileSync(join(dir,(actual?'actual-verified-':'verified-')+name+'.log'),(r.stdout??'')+(r.stderr??''))
  assert.equal(r.status,0, `${name} failed: ${(r.stderr||r.stdout||String(r.error)).slice(-1800)}`)
  checks.push(name)
}
run('header',['scripts/py.mjs','tools/gil-header-check.py',path])
run('guard',['scripts/py.mjs','tools/gil-guard.py',path])
run('var-pins',['dist/tools/scan-gil-var-pins.js',path,'--json'])
for (const entry of manifest.inputs) run('refs-'+entry.id,['dist/tools/check-gil-composite-refs.js',path,'--incoming',entry.path])
run('kernel',['examples/football/scripts/verify-coop-kernel.mjs',join(dir,'candidate-loop.json'),'--cadence'])
run('roster',['examples/football/scripts/verify-roster-server.mjs',dir])
run('force',['examples/football/scripts/verify-force-kit-graph.mjs',join(dir,'candidate-force.json'),'1077936163'])
run('render',['examples/football/scripts/verify-render-snapshots.mjs',dir])
const result = {status:'PASS',path,sha256:sha(bytes),bytes:bytes.length,graphs,
  executionEdges:edges,checks,physicsUnchanged:true,gravity:9.8,
  preserved:'all models/transforms/mounts/other entity variables; roots outside 5/10 byte-identical',
  evidence:actual?'actual GIL structure and offline replay; game behavior pending':'candidate structure and offline replay only',
  deployed:actual,gameVerified:false}
writeFileSync(join(dir,actual?'actual-verification.json':'candidate-verification.json'),JSON.stringify(result,null,2)+'\n')
console.log(JSON.stringify(result,null,2))
