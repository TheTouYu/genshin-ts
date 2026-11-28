// @status: active (2026-11-29; offline candidate only, preserve source identity)
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {resolve} from 'node:path'
import {createInjector} from '../../../dist/src/injector/index.js'
import {buildFile} from '../../../dist/src/injector/binary.js'
import {parseScriptRegistry,parseScriptMounts,updateScriptInPayload} from '../../../dist/src/cli/gil_scripts.js'
import {parseWireMessage} from '../../../dist/src/cli/static_assembly/wire.js'
const directory=resolve(process.argv[2]??'examples/football/evidence/retest-20261128')
const hash=b=>createHash('sha256').update(b).digest('hex')
const original=readFileSync(resolve(directory,'current.gil'))
assert.equal(hash(original),'8e79ca322dae60c57d47d378234cd1d03df10fb6eac96deb779dc1b64b2bd97b')
let bytes=readFileSync(resolve(directory,'03-hide-state-timer.gil'))
const injector=createInjector({lang:'en'}), graphs=[]
for(const [id,name] of [[1082130436,'kit-loop'],[1073741826,'kit-listen'],[1073741828,'kit-render'],[1073741835,'zz-force-kit'],[1073741834,'zz-aim-panel']]){
 const path=resolve('examples/football/dist-fb3/src-fb3',name+'.gia'), gia=readFileSync(path)
 bytes=Buffer.from(injector.injectBytes({gilBytes:bytes,giaBytes:gia,targetId:id}).bytes)
 graphs.push({id,path,sha256:hash(gia)})
}
const source=readFileSync('examples/football/lua/fb-input.lua','utf8').replace(/^\uFEFF/,'')
assert(source.includes('onstart v5.20261128.coop'))
const before=bytes, result=updateScriptInPayload(bytes.subarray(20,-4),{guid:1073741825,source})
const header={schema:bytes.readUInt32BE(4),headTag:bytes.readUInt32BE(8),fileType:bytes.readUInt32BE(12),tailTag:bytes.readUInt32BE(bytes.length-4)}
bytes=Buffer.from(buildFile(result.payload,header))
const scripts=parseScriptRegistry(bytes.subarray(20,-4))
assert.equal(scripts.length,1)
assert.equal(scripts[0].source,source)
assert.equal(parseScriptMounts(bytes.subarray(20,-4)).length,parseScriptMounts(original.subarray(20,-4)).length)
// Top-level byte differences are enumerated, rather than trusting the writer's success message.
const fields=b=>parseWireMessage(b.subarray(20,-4))
const roots=b=>{const m=new Map();for(const f of fields(b)){const old=m.get(f.number)??[];old.push(f.wire===2?Buffer.from(f.value).toString('hex'):String(f.value));m.set(f.number,old)}return m}
const a=roots(original),b=roots(bytes),changed=[...new Set([...a.keys(),...b.keys()])].filter(k=>JSON.stringify(a.get(k))!==JSON.stringify(b.get(k)))
for(const k of changed)assert([4,5,9,10,12,15,50].includes(k),'unexpected changed root '+k)
const output=resolve(directory,'04-coop-final.candidate.gil')
writeFileSync(output,bytes)
const manifest={source:resolve(directory,'current.gil'),sourceSha256:hash(original),output,sha256:hash(bytes),bytes:bytes.length,graphs,script:{guid:scripts[0].guid,filePath:scripts[0].filePath,sha256:hash(Buffer.from(source)),externalSha256:hash(Buffer.from('\uFEFF'+source))},changedRoots:changed,verified:'offline injection and script identity only; independent read-back required'}
writeFileSync(resolve(directory,'candidate-manifest.json'),JSON.stringify(manifest,null,2)+'\n')
console.log(JSON.stringify(manifest,null,2))
