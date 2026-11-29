// @status: active (2026-11-29; offline source-locked candidate, never writes game saves)
import assert from 'node:assert/strict'
import {readFileSync, writeFileSync, mkdirSync} from 'node:fs'
import {resolve, dirname} from 'node:path'
import {createHash} from 'node:crypto'
import {registerSignalInGil} from '../../../dist/src/cli/gil_signal_registrations.js'
import {applyCustomPrefabInitialCustomVariableDeclarations as prefab, syncPlayerCustomVariableDeclarations as sync, applyEntityCustomVariableDeclarations as entity} from '../../../dist/src/cli/gil_custom_variables.js'
import {createInjector} from '../../../dist/src/injector/index.js'
import {buildFile} from '../../../dist/src/injector/binary.js'
import {parseScriptRegistry, updateScriptInPayload} from '../../../dist/src/cli/gil_scripts.js'
import {parseWireMessage} from '../../../dist/src/cli/static_assembly/wire.js'

const dir=resolve('examples/football/evidence/coop-20261129')
const sha=b=>createHash('sha256').update(b).digest('hex')
const source=resolve(dir,'before.gil'), original=readFileSync(source)
assert.equal(sha(original),'46ed0e2a5397ba0f52b45eff33574550103ca60b0c041b3db76679d4445ca367')
const isolatedRoot=resolve(dir,'compile-save')
const assets=resolve(isolatedRoot,'110170759/Beyond_Local_Save_Level/1073741827/1073741827.gil')
mkdirSync(dirname(assets),{recursive:true})
if(process.argv[2]==='assets'){
  const registered=registerSignalInGil({bytes:original,signal:{name:'fb_force',params:[
    {name:'seat',type:'int'},{name:'x',type:'float'},{name:'y',type:'float'},
    {name:'z',type:'float'},{name:'scale',type:'float'},{name:'request',type:'int'}
  ]}})
  writeFileSync(assets,registered.bytes)
  const declarations=['fb_force_req','fb_force_ok'].map(name=>({name,type:'int',initialValue:0n}))
  writeFileSync(assets,prefab({gilPath:assets,prefabId:1086324737,declarations}).bytes)
  writeFileSync(assets,sync({gilPath:assets,playerPrefabId:1086324737,declarations}).bytes)
  writeFileSync(assets,entity({gilPath:assets,entityId:1082130445,declarations:[{name:'fb_follow_char',type:'entity',initialValue:0}]}).bytes)
  writeFileSync(resolve(dir,'signal-registration.json'),JSON.stringify(registered.signal,null,2)+'\n')
  console.log(JSON.stringify({isolatedRoot,assets,sha256:sha(readFileSync(assets)),signal:registered.signal},null,2))
}else{
  let bytes=readFileSync(assets)
  const injector=createInjector({lang:'en'}), graphs=[]
  for(const [id,name] of [[1082130436,'kit-loop'],[1073741826,'kit-listen'],[1073741828,'kit-render'],[1073741835,'zz-force-kit'],[1073741834,'zz-aim-panel']]){
    const path=resolve('examples/football/dist-fb3/src-fb3',name+'.gia'), gia=readFileSync(path)
    bytes=Buffer.from(injector.injectBytes({gilBytes:bytes,giaBytes:gia,targetId:id}).bytes)
    graphs.push({id,path,sha256:sha(gia)})
  }
  const lua=readFileSync('examples/football/lua/fb-input.lua','utf8').replace(/^\uFEFF/,'')
  const result=updateScriptInPayload(bytes.subarray(20,-4),{guid:1073741825,source:lua})
  bytes=Buffer.from(buildFile(result.payload,{schema:bytes.readUInt32BE(4),headTag:bytes.readUInt32BE(8),fileType:bytes.readUInt32BE(12),tailTag:bytes.readUInt32BE(bytes.length-4)}))
  const roots=b=>{const m=new Map();for(const f of parseWireMessage(b.subarray(20,-4))){const a=m.get(f.number)??[];a.push(f.wire===2?Buffer.from(f.value).toString('hex'):String(f.value));m.set(f.number,a)}return m}
  const a=roots(original),b=roots(bytes),changed=[...new Set([...a.keys(),...b.keys()])].filter(k=>JSON.stringify(a.get(k))!==JSON.stringify(b.get(k)))
  for(const k of changed)assert([4,5,10,15,50].includes(k),'unexpected changed root '+k)
  const script=parseScriptRegistry(bytes.subarray(20,-4));assert.equal(script[0].source,lua)
  const output=resolve(dir,'roster-force.candidate.gil');writeFileSync(output,bytes)
  const manifest={source,sourceSha256:sha(original),output,sha256:sha(bytes),bytes:bytes.length,graphs,script:{guid:script[0].guid,filePath:script[0].filePath,sha256:sha(Buffer.from(lua)),externalSha256:sha(Buffer.from('\uFEFF'+lua))},changedRoots:changed,structuralOnly:true}
  writeFileSync(resolve(dir,'candidate-manifest.json'),JSON.stringify(manifest,null,2)+'\n')
  console.log(JSON.stringify(manifest,null,2))
}
