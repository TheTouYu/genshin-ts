// Re-run the two Lua experiments at assembly time. Do not hand-copy results into HTML.
import {execFileSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'

export function choices(){
  const root=fileURLToPath(new URL('../../',import.meta.url))
  const lua=process.env.LUA_BIN||(process.platform==='win32'?'lua53':'lua5.3')
  const run=(...argv)=>execFileSync(lua,argv,{cwd:root,windowsHide:true,encoding:'utf8'})
  assert.match(run('tools/tide-p0/causes.lua'),/PASS causes:/)
  const data=run('tools/tide-p0/counterplay.lua','--choices')
  assert.match(data,/PASS terminal decisions/)
  const rows=data.split(/\r?\n/).filter(s=>s.startsWith('CHOICE\t')).map(line=>{
    const values=line.split('\t')
    assert.equal(values.length,24,line)
    const [,seed,turn,key,index,at,hp,stars,energy,after,aim,target,drop,free,cols,suffix,status,life,
      reason,source,outcome,pieces,remaining,saved]=values
    const space=free.split(',').map(Number),footprint=cols.split(',').map(Number)
    assert.equal(space.length,10)
    assert(space.every(x=>Number.isInteger(x)&&x>=0&&x<=20))
    assert(footprint.every(x=>Number.isInteger(x)&&x>=1&&x<=10))
    return {seed:+seed,turn:+turn,key,index:+index,at:+at,hp:+hp,stars:+stars,energy:+energy,
      after:+after,aim:+aim,target:+target,drop:+drop,space,footprint,suffix,status,life:+life,
      reason,source,outcome,pieces:+pieces,remaining:+remaining,saved:+saved}
  })
  assert.deepEqual(rows.map(x=>x.seed+'/'+x.key),[5,6].flatMap(s=>['wait','Q','D','W'].map(k=>s+'/'+k)))
  assert.deepEqual(rows.filter(r=>r.status==='play').map(x=>x.key),['Q','D'])
  return {command:'lua53 tools/tide-p0/counterplay.lua --choices',delaySeconds:0.1,rows}
}
