// Reproduce the release-review inventory and matched single-player experiments.
// Read-only unless --out names a new JSON file. No simulator, deployed state or secrets.
import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {parseArgs} from 'node:util'
import assert from 'node:assert/strict'

const root=fileURLToPath(new URL('../',import.meta.url))
const baseline='bfd0b55c'
const path=f=>resolve(root,f)
const load=f=>JSON.parse(readFileSync(path('docs/review-3.0/'+f),'utf8'))
const run=(bin,...args)=>execFileSync(bin,args,{cwd:root,windowsHide:true,encoding:'utf8',maxBuffer:16*1024*1024})
const digest=data=>createHash('sha256').update(data).digest('hex')
const rows=s=>s.trim().split(/\r?\n/).filter(line=>/^\d+\t/.test(line)).map(line=>line.split('\t'))
const modes=['plain','ice','roots','team','stripped','timed']

export function inventory(){
  const files=run('git','ls-tree','-r','-z',baseline,'--','.').split('\0').filter(Boolean)
  const groups={},retros=[]
  for(const row of files){
    const name=row.slice(row.indexOf('\t')+1)
    const dir=name.includes('/')?name.split('/')[0]:'.'
    ;(groups[dir]??=[]).push(row)
    if(/^docs\/(retro-[^/]+|v2-feedback-retro)\.md$/.test(name))retros.push(name)
  }
  const commits=run('git','log','--format=%as',baseline,'--','.').trim().split(/\r?\n/)
  const months={}
  for(const day of commits)months[day.slice(0,7)]=(months[day.slice(0,7)]||0)+1
  const assets=Object.fromEntries(Object.entries(groups).map(([dir,list])=>[dir,{files:list.length,tree:digest(list.join('\0'))}]))
  return {baseline,commits:commits.length,months,files:files.length,assets,retros}
}
export function summarize(p0,school,strikes){
  const input=rows(p0),teaching=rows(school)
  assert.equal(input.length,12*modes.length)
  const result={}
  const index=new Map()
  for(const name of modes){
    const chosen=input.filter(a=>a[1]===name)
    assert.deepEqual(chosen.map(v=>+v[0]),Array.from({length:12},(_,i)=>i+1),name+' seeds')
    for(const v of chosen){
      assert(['win','loss'].includes(v[2])&&v.length>=9&&v.slice(3).every(x=>Number.isFinite(+x)),v.join(' '))
      index.set(v[0]+name,v)
    }
    const wins=chosen.filter(v=>v[2]==='win')
    result[name]={wins:wins.map(v=>+v[0]),piecesOnWins:wins.reduce((n,v)=>n+Number(v[3]),0),stars:chosen.reduce((n,v)=>n+Number(v[4]),0)}
  }
  const agreement={sharedWins:0,teamFaster:0,rootsFaster:0,ties:0,deltaPieces:0,clockSensitiveSeeds:[]}
  for(let i=1;i<=12;i++){
    const r=index.get(i+'roots'),t=index.get(i+'team')
    if(r[2]==='win'&&t[2]==='win'){
      agreement.sharedWins++
      const d=Number(r[3])-Number(t[3])
      agreement.deltaPieces+=d
      agreement[d>0?'teamFaster':d<0?'rootsFaster':'ties']++
    }
    if(index.get(i+'stripped').slice(2).join()!==index.get(i+'timed').slice(2).join())agreement.clockSensitiveSeeds.push(i)
  }
  assert.equal(teaching.length,10)
  const lessons=teaching.map(([i,title,status,goal,pieces,...negative],k)=>{
    assert.equal(+i,k+1)
    assert.equal(status,'win')
    assert.equal(negative.length,5)
    for(const res of negative)assert.match(res,/^(play|win|loss)\/\d+$/)
    return {lv:+i,title,goal:+goal,pieces:+pieces,remaining:negative.map(x=>Number(x.split('/')[1]))}
  })
  const weapons=[...new Set(Array.from(strikes.matchAll(/^blade\/hit w=(\d+)/gm),v=>+v[1]))].sort()
  assert.deepEqual(weapons,[1,2,3,4,5])
  assert.match(strikes,/PASS reach, misses/)
  return {result,agreement,lessons,weapons}
}
export function history(h){
  assert.equal(h.results.length,11)
  assert.equal(new Set(h.results.map(x=>x.sha256)).size,11)
  for(const k of ['sources','users','afterFirstComplete','complete','aborted','unclosed','commands','nonzero','compactions'])
    assert.equal(h.total[k],h.results.reduce((n,row)=>n+row[k],0),k)
  const {activeMs,machineMs,compactionMs,remainingMs}=h.total
  const compactionOnlyMs=activeMs-remainingMs-machineMs
  assert(compactionOnlyMs>=0&&compactionOnlyMs<=compactionMs,'impossible compaction overlap')
  return {roots:h.results.length,...h.total,compactionOnlyMs,machineDuringCompactionMs:compactionMs-compactionOnlyMs}
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  const {values}=parseArgs({options:{out:{type:'string'},check:{type:'boolean'},inventory:{type:'boolean'}}})
  const sample={inventory:inventory(),history:history(load('history.json'))}
  if(!values.inventory){
    const lua=process.env.LUA_BIN||(process.platform==='win32'?'lua53':'lua5.3')
    const probe=(file,...args)=>run(lua,'tools/tide-p0/'+file+'.lua',...args)
    sample.experiments=summarize(probe('checks','--sweep'),probe('school/checks'),probe('school/strike-check'))
    const counter=probe('counterplay','--choices')
    assert.equal(counter.split(/\r?\n/).filter(row=>row.startsWith('CHOICE\t')).length,8)
    assert.match(probe('causes'),/PASS causes:/)
    assert.match(counter,/PASS terminal decisions/)
    if(!values.out&&!values.check)console.error(counter.trim())
  }
  if(values.check){
    const pinned=load('measurements.json')
    if(values.inventory)delete pinned.experiments
    assert.deepEqual(sample,pinned,'The reviewed sample changed. Compare inputs before publishing new conclusions.')
  }
  if(values.out)writeFileSync(resolve(values.out),JSON.stringify(sample,null,2)+'\n',{flag:'wx'})
  if(!values.out&&!values.check)console.log(JSON.stringify(sample,null,2))
  else console.log('PASS',sample.inventory.files,'files',sample.history.sources,'sessions',sample.experiments?.agreement??'inventory only')
}
