import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'
import { parseScriptRegistry } from '../../../dist/src/cli/gil_scripts.js'
import { readAchievements } from '../../../dist/src/cli/gil_achievements.js'
const root=resolve(dirname(fileURLToPath(import.meta.url)),'..')
const [candidate, actual, mirror, pkg] = process.argv.slice(2)
const sha=x=>createHash('sha256').update(x).digest('hex')
const cli=(path, ...args)=>execFileSync(process.execPath,[resolve(root,'../../dist/src/cli/gsts.js'),...args,'--gil',path],{encoding:'utf8',maxBuffer:64*1024*1024})
const read = (file,id) => cli(file,'assets:node-graphs','read','--graph',String(id))
  .replace(/ pos=\([^)]*\)/g,'').replaceAll('\r','')
for(const id of [1073741827,1073741826,1073741828]) {
  const graph = read(actual,id)
  if (candidate!==actual) assert.equal(sha(graph),sha(read(candidate,id)),`logic ${id}`)
  const nodes = new Set([...graph.matchAll(/^n=(\d+) /gm)].map(m=>m[1]))
  const flows = new Map(), links = new Set(), seen = new Set(), visiting = new Set()
  let n, data=0
  for(const line of graph.split('\n')) {
    const head=line.match(/^n=(\d+) /)
    if(head) n=head[1]
    for (const m of line.matchAll(/→ n(\d+) (InFlow|OutParam)\[(\d+)\]/g)) {
      assert(nodes.has(m[1]),'dangling '+line)
      if(m[2]==='OutParam'){ data++; continue }
      const key=n+':'+line.trim()
      assert(!links.has(key),'duplicate edge '+key)
      links.add(key)
      if (!flows.has(n)) flows.set(n,[])
      flows.get(n).push(m[1])
    }
  }
  function visit(id){
    assert(!visiting.has(id),'execution cycle '+id)
    if(seen.has(id))return
    visiting.add(id)
    for(const next of flows.get(id)||[]) visit(next)
    visiting.delete(id)
    seen.add(id)
  }
  for(const n of nodes) visit(n)
  assert(nodes.size>300 && nodes.size<=2000 && links.size>50 && data>100)
  assert.match(cli(actual,'assets:node-graphs','validate','--graph',String(id)),/validate: OK/)
  console.log(id,{nodes:nodes.size,flow:links.size,data,logicalHash:sha(graph)})
}
const map = readFileSync(actual)
assert.equal(sha(map),sha(readFileSync(mirror)))
const ach=readAchievements(map)
assert.deepEqual(ach,readAchievements(readFileSync(candidate)))
// This map already uses all five ordinary achievements; never restore role IDs 7–9.
assert.deepEqual(ach.normal.map(v=>v.id),[2,3,4,5,6])
const registry = parseScriptRegistry(map.subarray(20,map.length-4))
const scripts = new Map(registry.map(r=>[r.name,r]))
assert.equal(scripts.size,registry.length)
const ref=readFileSync(candidate)
const original=parseScriptRegistry(ref.subarray(20,ref.length-4))
assert.deepEqual(scripts.get('main'), original.find(e=>e.name==='main'))
for(const entry of scripts.values()){
  if(entry.name==='main')continue
  const stem = /^main_/.test(entry.name)?'main':entry.name.slice(7)
  const source=readFileSync(join(pkg,'inject-'+stem+'.lua'),'utf8')
  assert.equal(sha(source),sha(entry.source),entry.name)
  assert.equal(sha(readFileSync(join(dirname(actual),'external_lua_file',entry.filePath),'utf8').replace(/^\uFEFF/,'')),sha(source),entry.filePath)
}
assert(scripts.get('main_1').source === scripts.get('main_2').source)
const mounts=cli(actual,'assets:mounts','list')
const level = mounts.split('\n').find(line=>line.startsWith('target=1094713345 kind=entity graphs='))
assert(level, 'missing live level entity')
assert.deepEqual(level.split('graphs=')[1].trim().split(',').sort(),['1073741825','1073741826','1073741827','1073741828'])
console.log('Scripts',scripts.size-1,'plus baseline, Save/Temp',sha(map),scripts.get('main_2').source.match(/^BUILD_TAG = .*$/m)[0])
