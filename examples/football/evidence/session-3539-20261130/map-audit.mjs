import {readFileSync,writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {exportEntities} from '../../../../dist/src/cli/gil_entities.js'
import {readEntityCustomVariables,decodeCustomVariableValue} from '../../../../dist/src/cli/gil_custom_variables.js'
import {root12Records} from '../../../../dist/src/cli/assets_global_timers.js'
import {parseWireMessage} from '../../../../dist/src/cli/static_assembly/wire.js'
import {parseScriptRegistry} from '../../../../dist/src/cli/gil_scripts.js'
const base=new URL('./',import.meta.url), path=new URL('actual.gil',base).pathname.replace(/^\/(.:\/)/,'$1'), bytes=readFileSync(path)
const j=name=>JSON.parse(readFileSync(new URL(name,base),'utf8'))
const value=x=>x==null?null:JSON.parse(JSON.stringify(x))
const sort=a=>a.sort((a,b)=>JSON.stringify(a).localeCompare(JSON.stringify(b)))
const norm=n=>({id:n.index,gid:n.generic_id,cid:n.concrete_id,inputs:sort(n.inputs.map(p=>({index:p.index,value:p.sources?.length?null:value(p.value),sources:sort((p.sources??[]).map(x=>({node:x.node,index:x.pin.index,kind:x.pin.kind})))}))),flow:sort(n.pins.filter(p=>p.kind==='OutFlow').map(p=>({index:p.index,to:sort((p.connections??[]).map(x=>({id:x.id,index:x.connect?.index,kind:x.connect?.kind})))})))})
const graphDiff={}
for(const name of ['loop','listen','render']){
 const cur=j('parsed-'+name+'.json').graph,old=JSON.parse(readFileSync(new URL('../coop-20261129/candidate-'+name+'.json',base),'utf8')).graph
 graphDiff[name]={nodes:cur.node_count,changed:cur.nodes.filter(n=>JSON.stringify(norm(n))!==JSON.stringify(norm(old.nodes.find(o=>o.index===n.index)??{inputs:[],pins:[]})) ).map(n=>n.index)}
}
const entities=exportEntities(bytes).filter(e=>[1077936163,1077936168,1082130445].includes(e.id))
const vars=readEntityCustomVariables({gilPath:path,entityId:1077936163}).variables.filter(x=>/fb_(dt|rdur|rfreq|maxv|drib|g$|rtrecv)/.test(x.name)).map(x=>({name:x.name,value:decodeCustomVariableValue(x)}))
const timer=root12Records(bytes.subarray(20,-4)).map(r=>({name:r.fields.find(f=>f.number===1)?.value,duration:r.fields.find(f=>f.number===2&&f.wire===5)?.value})).map(r=>({name:Buffer.from(r.name??[]).toString(),duration:r.duration?Buffer.from(r.duration).readFloatLE():null}))
const scripts=parseScriptRegistry(bytes.subarray(20,-4)).map(x=>({id:x.id,sha256:createHash('sha256').update(x.source??'').digest('hex'),bytes:(x.source??'').length}))
const out={graphDiff,entities,vars,timer,scripts}
writeFileSync(new URL('map-audit.json',base),JSON.stringify(out,null,2)+'\n')
console.log(JSON.stringify({graphDiff,vars,timer,scripts,entities:entities.map(e=>({id:e.id,definitionId:e.definitionId,components:e.components}))},null,2))
