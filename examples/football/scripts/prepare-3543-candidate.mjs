// @status: active (2026-11-30; isolated candidate only, never writes game files)
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve,join} from 'node:path'
import {createHash} from 'node:crypto'
import {createInjector} from '../../../dist/src/injector/index.js'
import {applyEntityCustomVariableUpdates} from '../../../dist/src/cli/gil_custom_variables.js'
import {parseWireMessage} from '../../../dist/src/cli/static_assembly/wire.js'
import {loadDocument,buildReport} from '../../../dist/tools/parse-gil-node-graph.js'

const dir=resolve(process.argv[2]??'examples/football/evidence/session-3543-20261130')
const source=join(dir,'Save.gil'),output=join(dir,'optimized.candidate.gil')
const hash=b=>createHash('sha256').update(b).digest('hex')
const json=(n,v)=>writeFileSync(join(dir,n+'.json'),JSON.stringify(v,null,2)+'\n')
const original=readFileSync(source)
assert.equal(hash(original),'04aa2ac93cdc32b4df2f570406f4766889fd4347ac266806110afd8e0db4aa9b')
let bytes=original
const inputs=[]
for(const [id,name] of [[1073741826,'kit-listen'],[1073741828,'kit-render'],[1073741835,'zz-force-kit'],[1073741834,'zz-aim-panel']]){
 const path=resolve('examples/football/dist-fb3/src-fb3',name+'.gia'),gia=readFileSync(path)
 bytes=Buffer.from(createInjector({lang:'en'}).injectBytes({gilBytes:bytes,giaBytes:gia,targetId:id}).bytes)
 inputs.push({id,path,sha256:hash(gia)})
}
writeFileSync(output,bytes)
// The user intended g=9.8; logs prove the state ball supplied 4. This explicit
// candidate parameter change is recorded separately from the measured optimization.
bytes=applyEntityCustomVariableUpdates({gilPath:output,entityId:1077936163,updates:[{name:'fb_g',type:'float',initialValue:9.8}]}).bytes
writeFileSync(output,bytes)
const roots=b=>{const m=new Map();for(const f of parseWireMessage(b.subarray(20,-4))){const a=m.get(f.number)??[];a.push(f);m.set(f.number,a)}return m}
const a=roots(original),b=roots(bytes)
const stringify=x=>JSON.stringify(x,(_,v)=>typeof v==='bigint'?String(v):v)
const changedRoots=[...new Set([...a.keys(),...b.keys()])].filter(k=>stringify(a.get(k))!==stringify(b.get(k)))
assert(changedRoots.every(k=>[5,10].includes(k)))
const doc=loadDocument(output)
for(const [id,name] of [[1082130436,'loop'],[1073741826,'listen'],[1073741828,'render'],[1073741835,'force'],[1073741834,'panel']]){
 const report=buildReport(doc,{graph:String(id),depth:0,maxItems:9999,maxPins:0})
 assert(report.graph.node_count<=2000)
 json('candidate-'+name,report)
}
json('candidate-drive',buildReport(doc,{composite:'fb_drive_ball',depth:0,maxItems:9999,maxPins:0}))
json('candidate-manifest',{source,sourceSha256:hash(original),output,sha256:hash(bytes),bytes:bytes.length,inputs,changedRoots,
 cadence:{physics:1/15,send:.18,render:.18,duration:.22,skillSlots:40},
 gravity:{observed:4,candidate:9.8,reason:'user intended 9.8; all three logs cached 4 from the state ball'},
 structuralOnly:true,deployed:false})
console.log(JSON.stringify({output,sha256:hash(bytes),bytes:bytes.length,changedRoots}))
