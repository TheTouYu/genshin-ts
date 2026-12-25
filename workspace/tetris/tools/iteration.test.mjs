// Structural guards only. Runtime behaviour and device evidence are separate.
import test from 'node:test'
import assert from 'node:assert/strict'
import {copyFileSync,mkdirSync,mkdtempSync,writeFileSync} from 'node:fs'
import {join} from 'node:path'
import {fileURLToPath} from 'node:url'
import {tmpdir} from 'node:os'
import {spawnSync} from 'node:child_process'
import {areas,plan,checkRoutes} from './iteration.mjs'
import {auditMatrix,checkPictures} from '../qxqy/quick-evidence.mjs'
import {quickSuites} from '../qxqy/quick-play.mjs'
const root=fileURLToPath(new URL('../',import.meta.url))
test('one owner per suite and a union with no duplicates',()=>{
  assert.equal(checkRoutes().l1,quickSuites.length)
  assert.throws(()=>checkRoutes(areas.slice(1)),/one primary/)
  assert.throws(()=>checkRoutes([...areas,areas[0]]),/invalid area/)
  assert.throws(()=>checkRoutes(areas,new Set()),/untracked/)
  const both=plan(['room','pair','room'])
  assert.deepEqual(both,plan(['room','pair']))
  assert.equal(both.l0.length,new Set(both.l0).size)
  assert.deepEqual(plan(['pair']).l1,['together','multi'])
  assert.throws(()=>plan(['mystery']),/Unknown/)
})
test('explicit L0 names cannot silently run a smaller suite',()=>{
  for(const arg of ['','hp_trail_test,bad','hp_trail_test,hp_trail_test']){
    const r=spawnSync(process.execPath,['qxqy/run-l0.mjs','--only='+arg],
      {cwd:root,encoding:'utf8',windowsHide:true})
    assert.equal(r.status,1)
    assert.match(r.stderr,/unknown or duplicate/)
  }
})
test('partial, stale, duplicate, cropped, tampered and unsealed evidence',()=>{
  const folder=mkdtempSync(join(tmpdir(),'lantern-proof-'))
  const sub=join(folder,'multi')
  mkdirSync(sub)
  const fp='12345678',tag='test build',opts={required:['multi'],fp,tag}
  const write=(f,obj)=>writeFileSync(join(folder,f),JSON.stringify(obj))
  const pic={file:'screen.png',fp,controls:600,clipped:[],chat:{w:2,h:2,pixels:4,hits:[]}}
  const put=(pictures=[pic])=>write('multi/quick.json',{fp,pictures})
  copyFileSync(join(root,'../../frameworks/qxqy-ui/art/sea.png'),join(sub,pic.file))
  put()
  const row={suite:'multi',status:0,args:['--quick','--suite=multi'],...checkPictures(sub,fp,'multi')}
  const result={fp,tag,total:1,completed:1,records:[row],errors:0,pictures:1,peak:600}
  write('inventory.json',{fp,tag,suites:['multi']})
  write('results.json',result)
  const audit=(extra={})=>auditMatrix(folder,{...opts,...extra})
  assert.equal(audit().hashed,1)
  assert.throws(()=>audit({required:quickSuites}),/missing requested/)
  assert.throws(()=>audit({fp:'abcdefab'}),/stale Lua/)
  assert.throws(()=>audit({tag:'later'}),/stale build/)
  assert(audit({tag:'later',archived:true}).archived)
  put([pic,pic]);assert.throws(()=>audit(),/duplicate/)
  put([{...pic,clipped:['a']}]);assert.throws(()=>audit())
  put([{...pic,chat:{...pic.chat,hits:['a']}}]);assert.throws(()=>audit())
  put([{...pic,file:'../screen.png'}]);assert.throws(()=>audit())
  put([{...pic,id:9}]);assert.throws(()=>audit(),/changed evidence/)
  put()
  delete row.sha256
  write('results.json',result)
  assert.throws(()=>audit(),/no picture hash/)
  assert.equal(audit({archived:true}).hashed,0)
  write('results.json',{...result,records:[]})
  assert.throws(()=>audit({archived:true}),/incomplete runs/)
})
