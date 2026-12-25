// Join two verified builds to on-site simulator captures. Keep exact source metadata
// with each photo, including which player a team scene belongs to.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {join} from 'node:path'
import {createHash} from 'node:crypto'
import {auditMatrix} from '../../qxqy/quick-evidence.mjs'
import {styleTable} from '../review-batches.mjs'

const digest=x=>createHash('sha256').update(x).digest('hex')
const pack=x=>'data:image/png;base64,'+x.toString('base64')
const required=['gift','together','six']
export function referenceSet(folder,batches,sets,rebuilt=false){
  const matrix=join(folder,'sealed')
  const full=auditMatrix(matrix,{required,archived:true})
  assert.equal(full.hashed,full.suites)
  assert.equal(full.fp,batches.initial.fp,'3.0 reference changed')
  const tag=rebuilt?full.tag:batches.initial.tag
  const style=styleTable(folder,tag,full.fp)
  const rows=JSON.parse(readFileSync(join(matrix,'results.json'),'utf8')).records
  if(!rebuilt){
    assert.deepEqual(style,batches.style)
    assert.equal(full.tag,batches.full.tag)
    for(const suite of required)assert.equal(rows.find(x=>x.suite===suite).sha256,
      batches.full.byName.find(x=>x.suite===suite).sha256,'mixed matrix '+suite)
  }
  const images={},manifest={}
  function add(id,bytes,meta,sha){
    const sha256=digest(bytes)
    assert(!images[id])
    if(sha)assert.equal(sha256,sha,id+' changed')
    images[id]=pack(bytes)
    manifest[id]={...meta,width:bytes.readUInt32BE(16),height:bytes.readUInt32BE(20),sha256}
  }
  for(const name of ['title-pc','game','dual','settle']){
    const path='cur-'+name+'.png'
    const row=style.find(x=>x.file===path)
    add(name,readFileSync(join(folder,'style',path)),{fp:full.fp,tag,canvas:row.canvas,path:'style/'+path,
      command:'node qxqy/shot-style.mjs all cur --fresh --out=<dir>/style'},row.sha256)
  }
  for(const [id,suite,file] of [
    ['before','gift','60-before-mobile-16-9'],['out','gift','61-out-mobile-16-9'],['ice','gift','62-ice-1-mobile-16-9'],
    ['air','together','12-air-1-mobile-16-9'],['watch','six','08-watch-mobile-16-9']
  ]){
    const path=file+'.png'
    const {pictures}=JSON.parse(readFileSync(join(matrix,suite,'quick.json'),'utf8'))
    const receiver=pictures.find(x=>x.file===path)?.id
    assert(Number.isInteger(receiver))
    if(id!=='watch')assert.equal(receiver,1)
    add(id,readFileSync(join(matrix,suite,path)),{fp:full.fp,tag:full.tag,canvas:'mobile-16-9',receiver,
      path:suite+'/'+path,command:'node qxqy/quick-matrix.mjs <dir>/sealed --jobs=3 gift together six',
      groupSha256:rows.find(x=>x.suite===suite).sha256})
  }
  function sample(index,name){
    const id=index+'/'+name,path=name+'.png'
    if(!images[id]){
      const {out,report}=sets[index]
      const canvas=name.startsWith('browser/')?'browser':name.startsWith('native/pc-')?'pc-16-9':'mobile-16-9'
      add(id,readFileSync(join(out,path)),{fp:report.fp,tag:report.runId,canvas,path,
        command:'node frameworks/qxqy-ui/tooling/check-game.mjs <project>'},report.files[path].sha256)
    }
    return id
  }
  return {images,manifest,sample,rebuilt}
}
