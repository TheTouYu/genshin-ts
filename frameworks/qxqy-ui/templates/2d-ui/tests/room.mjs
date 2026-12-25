// Follows the actual loopback wire with independent seat credentials.
import assert from 'node:assert/strict'
import {spawn} from 'node:child_process'
import {once} from 'node:events'
import {fileURLToPath} from 'node:url'
import {createInterface} from 'node:readline'

const child=spawn(process.execPath,[fileURLToPath(new URL('../room.cjs',import.meta.url))],
  {windowsHide:true,stdio:['ignore','pipe','pipe']})
const exit=once(child,'exit')
let stderr=''
child.stderr.on('data',v=>stderr+=v)
try{
  const lines=createInterface({input:child.stdout})
  const address=await Promise.race([once(lines,'line').then(([l])=>l),
    exit.then(()=>{throw Error('Host failed to start '+stderr.slice(-800))}),
    new Promise((_,reject)=>{setTimeout(()=>reject(Error('No local host')),15000).unref()})])
  assert.match(address,/^http:\/\/127\.0\.0\.1:\d+\/$/)
  const post=async(path,body)=>{
    const result=await fetch(address+path,{method:'POST',body:JSON.stringify(body),signal:AbortSignal.timeout(8000)})
    assert.equal(result.status,200)
    return result.json()
  }
  const join=id=>post('join',{id})
  const current=s=>post('poll',{...s,from:0})
  const creds=({token,id,p})=>({token,id,p})
  const a=creds(await join())
  const others=await Promise.all(Array.from({length:7},()=>join(a.id)))
  const group=[a,...others.map(creds)].sort((x,y)=>x.p-y.p)
  assert.deepEqual(group.map(p=>p.p),[1,2,3,4,5,6,7,8])
  assert.match((await join(a.id)).error,/满/)
  const move=(s,op,rev,spoof)=>post('move',{...s,p:spoof||s.p,op,rev,from:rev})
  assert((await move({...a,token:'expired'},'coop',8)).gone)
  let rev=8
  for(const s of group){
    const res=await move(s,s.p===8?'watch':'coop',rev)
    assert(!res.error);rev++
  }
  assert.match((await move(group[1],'start',rev,1)).error,/房主/)
  assert(!(await move(a,'start',rev)).error);rev++
  assert.match((await move(group[7],'tile1',rev,1)).error,/观战/)
  assert.match((await move(group[1],'tile1',rev,1)).error,/等待/)
  const result=await Promise.all([move(a,'tile1',rev),move(a,'tile1',rev)])
  assert.equal(result.filter(r=>!r.error).length,1)
  assert.equal(result.filter(r=>r.error?.includes('更新')).length,1)
  rev++
  await post('leave',group[7]);rev++
  const late=creds(await join(a.id));rev++
  assert.equal(late.p,8)
  assert.match((await move(late,'tile1',rev)).error,/观战/)
  assert((await current(group[7])).gone)
  await post('leave',a);rev++
  assert(!(await move(group[1],'tile1',rev)).error);rev++
  const all=(await current(late)).events
  assert.equal(all.length,rev)
  for(const seat of group.slice(1,7))assert.deepEqual((await current(seat)).events,all)
  for(const seat of group.slice(1,7))await post('leave',seat)
  await post('leave',late)
  assert((await join(a.id)).gone)
  const x=creds(await join())
  const y=creds(await join(x.id))
  let seq=2
  for(const [s,op] of [[x,'race'],[y,'race'],[x,'start']])
    assert(!(await move(s,op,seq++)).error)
  await post('leave',x);seq++
  assert.match((await move(y,'next',seq)).error,/完成/)
  assert(!(await move(y,'again',seq)).error)
  assert(!stderr,stderr)
  console.log('PASS loopback 8 seats, 9th denied, stale, double click, spoof, watch, leave, migration, rejoin, incomplete, reset')
}finally{
  if(child.exitCode===null&&child.signalCode===null)child.kill()
  await exit
}
