// A saved matrix and an in-flight worker use the same picture contract.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {join} from 'node:path'
import {createHash} from 'node:crypto'
import {quickSuites} from './quick-play.mjs'

const json=file=>JSON.parse(readFileSync(file,'utf8'))
const png='89504e470d0a1a0a'
export function checkPictures(folder,fp,suite) {
  const raw=readFileSync(join(folder,'quick.json'))
  const data=JSON.parse(raw)
  assert.equal(data.fp,fp,suite+' source')
  assert(Array.isArray(data.pictures)&&data.pictures.length,suite+' missing pictures')
  const seen=new Set()
  const hash=createHash('sha256').update(raw)
  for(const p of data.pictures){
    assert.match(p.file,/^[\w.-]+\.png$/i)
    assert(!seen.has(p.file),suite+' duplicate '+p.file)
    seen.add(p.file)
    assert.equal(p.fp,fp,p.file)
    assert.deepEqual(p.clipped,[],p.file)
    assert(Number.isSafeInteger(p.controls)&&p.controls>0,p.file)
    assert(p.chat.w>0&&p.chat.h>0&&p.chat.pixels===p.chat.w*p.chat.h,p.file)
    assert.deepEqual(p.chat.hits,[],p.file)
    const bytes=readFileSync(join(folder,p.file))
    assert(bytes.length>3000&&bytes.subarray(0,8).toString('hex')===png,p.file+' empty or non-PNG')
    assert(bytes.readUInt32BE(16)>0&&bytes.readUInt32BE(20)>0,p.file+' invalid canvas')
    assert.equal(bytes.subarray(-8,-4).toString(),'IEND',p.file+' truncated')
    hash.update(p.file).update(bytes)
  }
  return {n:data.pictures.length,peak:Math.max(...data.pictures.map(p=>p.controls)),sha256:hash.digest('hex')}
}

export function auditMatrix(folder,{required=quickSuites,fp,tag,archived=false}={}) {
  const inventory=json(join(folder,'inventory.json'))
  const result=json(join(folder,'results.json'))
  const {suites}=inventory
  assert.match(inventory.fp,/^[0-9a-f]{8}$/)
  assert(inventory.tag&&inventory.tag===result.tag,'mixed tags')
  assert.equal(result.fp,inventory.fp,'mixed fingerprints')
  if(!archived){
    assert.equal(result.fp,fp,'stale Lua')
    assert.equal(result.tag,tag,'stale build tag. Use --archive only to inspect old evidence')
  }
  assert(suites.length&&new Set(suites).size===suites.length,'empty or duplicate suites')
  assert(suites.every(s=>quickSuites.includes(s)),'unregistered suite')
  assert(required.every(s=>suites.includes(s)),'missing requested suites')
  assert.equal(result.errors,0)
  assert.equal(result.completed,suites.length)
  assert.equal(result.total,suites.length)
  assert.deepEqual(result.records.map(r=>r.suite).sort(),[...suites].sort(),'incomplete runs')
  let pictures=0,peak=0,signed=0
  for(const row of result.records){
    assert.equal(row.status,0,row.suite)
    assert(!row.error,row.suite)
    assert(row.args.includes('--suite='+row.suite)&&row.args.includes('--quick'),row.suite+' wrong command')
    const check=checkPictures(join(folder,row.suite),result.fp,row.suite)
    assert.equal(row.n,check.n,row.suite+' count')
    assert.equal(row.peak,check.peak,row.suite+' peak')
    if(row.sha256){
      assert.equal(row.sha256,check.sha256,row.suite+' changed evidence')
      signed++
    } else assert(archived,'old evidence has no picture hash')
    pictures+=check.n
    peak=Math.max(peak,check.peak)
  }
  assert.equal(result.pictures,pictures)
  assert.equal(result.peak,peak)
  return {archived,tag:result.tag,fp:result.fp,suites:suites.length,pictures,peak,hashed:signed}
}
